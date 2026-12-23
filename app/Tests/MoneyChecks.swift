// SPDX-License-Identifier: MPL-2.0
import Foundation

@main struct MoneyChecks {
  static func main() throws {
    typing()
    paidFromChecking()
    paidWithCash()
    linkedChecking()
    try olderBudgetOpens()
    print("Money checks passed")
  }

  static func typing() {
    let accepted: [(String, Int)] = [
      ("1200", 120_000), ("$1,200", 120_000), ("1,200.50", 120_050), (" 19.95 ", 1_995),
      ("1,234,567.89", 123_456_789), ("-40", -4_000), ("\u{2212}40", -4_000), ("0", 0),
      ("12.", 1_200), ("$ 5", 500),
    ]
    for (text, cents) in accepted {
      precondition(parse(text, decimalComma: false) == cents, "\(text) should be \(cents)")
    }
    for text in ["", "abc", "1,20", "12,3456", "1.234", "12345678", "1e5", "--4", ".", "1.2.3"] {
      precondition(parse(text, decimalComma: false) == nil, "\(text) should not parse")
    }
    precondition(parse("12,50", decimalComma: true) == 1_250)
    precondition(parse("1,200", decimalComma: true) == 120_000)
    precondition(parse(raw(120_050)) == 120_050 && raw(0).isEmpty)
    precondition(plural(1, "payment") == "1 payment" && plural(0, "payment") == "0 payments")
    precondition(plural(2, "entry", "entries") == "2 entries")
    precondition(495_475_944.wholeUSD == "$4,954,759" && 495_475_944.compactUSD == "$4.95M")
    precondition(1_250.signedUSD == "+$12.50" && (-1_250).signedUSD == "-$12.50")
  }

  static func plan() -> Plan {
    var p = Plan.personal(on: day(1, 4))
    p.checking = 200_000
    p.schedules = [
      CashSchedule(rule: Rule(name: "Pay", amount: 300_000, start: day(1, 15), until: p.limit))
    ]
    return p
  }

  static func paidFromChecking() {
    var p = plan()
    let before = p.automaticBudget!
    p.record(p.newCharge(on: .checking, name: "Coffee", amount: 1_200))
    let after = p.automaticBudget!
    precondition(p.currentChecking == 198_800 && p.spent == 1_200)
    precondition(p.cards.allSatisfy { p.posted($0) == 0 }, "A debit purchase is never card debt")
    precondition(!p.flows.contains { $0.name.contains("estimated payment") })
    precondition(p.flows.first?.amount == 198_800)
    precondition(after.remaining == before.remaining - 1_200)
    precondition(after.today == before.today - 1_200, "Only today's amount changes")
    precondition(after.weekday == before.weekday && after.weekend == before.weekend)
    precondition(p.hasValidCards && p.usualSource == .checking)

    // Editing the amount or card moves the money once.
    var edited = p.charges[0]
    edited.post(2_000)
    p.record(edited)
    precondition(p.charges.count == 1 && p.currentChecking == 198_000)
    edited.card = .primary
    p.record(edited)
    precondition(p.currentChecking == 200_000 && p.posted(.primary) == 2_000)
    edited.card = .checking
    p.record(edited)
    precondition(p.currentChecking == 198_000 && p.posted(.primary) == 0)
    precondition(p.refund(edited.id))
    precondition(p.currentChecking == 200_000 && p.spent == 0)

    // Sharing a debit purchase leaves the full amount out of checking until repaid.
    var shared = plan()
    shared.setHousehold(shared.members + [Member(id: 1, name: "Riley")])
    var groceries = shared.newCharge(on: .checking, name: "Groceries", amount: 6_001)
    groceries.overrideShare = shared.everyone
    shared.record(groceries)
    precondition(shared.currentChecking == 193_999)
    precondition(shared.charges[0].mine + shared.balance(for: 1) == 6_001)
  }

  static func paidWithCash() {
    var p = plan()
    let before = p.automaticBudget!
    p.record(p.newCharge(on: .cash, name: "Market", amount: 1_500))
    precondition(p.currentChecking == 200_000 && p.spent == 1_500)
    precondition(p.automaticBudget!.remaining == before.remaining - 1_500)
    precondition(p.flows.first?.amount == 200_000 && p.posted(.primary) == 0)
  }

  static func linkedChecking() {
    var p = plan()
    p.feed.linked = true
    p.feed.accounts = [
      BankAccount(
        id: "a", name: "Checking", currency: "USD", balance: 200_000, available: nil,
        updated: p.today)
    ]
    precondition(p.mapBank(["a": .checking]))
    p.record(p.newCharge(on: .checking, name: "Coffee", amount: 1_200))
    precondition(p.currentChecking == 200_000, "The bank balance is the source of truth")
    precondition(p.flows.contains { $0.name == "Waiting for bank · Coffee" && $0.amount == -1_200 })
    let spending = p.automaticBudget!.spending
    precondition(spending == 1_200)

    // The bank entry replaces the wait. Neither the purchase nor the cash counts twice.
    p.checking = 198_800
    p.receiveTransactions(
      [
        BankTransaction(
          id: "t", account: "a", date: p.today, name: "SQ *COFFEE", amount: -1_200, pending: false)
      ], for: .checking)
    precondition(!p.flows.contains { $0.name.hasPrefix("Waiting for bank") })
    precondition(p.automaticBudget!.spending == spending && p.flows.first?.amount == 198_800)
  }

  // A budget saved by 0.5.0 must open unchanged. New saved fields need to be optional.
  static func olderBudgetOpens() throws {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .appendingPathComponent("Fixtures/budget-0.5.0.plist")
    let book = try PropertyListDecoder().decode(BudgetBook.self, from: Data(contentsOf: url))
    let p = book.plan
    precondition(!p.isDemo && p.hasValidCards && p.members.map(\.name) == ["You", "Riley", "Sam"])
    precondition(p.currentChecking == 257_500 && p.spent == 1_200 && p.tab == 7_101)
    precondition(p.schedules.count == 3 && p.cleared.count == 1 && p.skipped.count == 1)
    precondition(p.charges.count == 2 && p.charges.allSatisfy { $0.debitsChecking == nil })
    precondition(book.finances.summary(p, owner: nil).worth == 1_739_199)
    precondition(book.ledgers.count == 3 && book.ledgers.allSatisfy(\.valid))
    let again = try PropertyListDecoder().decode(
      BudgetBook.self, from: PropertyListEncoder().encode(book))
    precondition(again.plan.tab == p.tab && again.plan.currentChecking == p.currentChecking)
  }
}
