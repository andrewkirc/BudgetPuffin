// SPDX-License-Identifier: MPL-2.0
import Foundation

@main struct MoneyChecks {
  static func main() throws {
    typing()
    paidFromChecking()
    paidWithCash()
    linkedChecking()
    connectingLater()
    disconnecting()
    choosingTheBankEntry()
    pendingTotalChanges()
    try backups()
    try olderBudgetOpens()
    print("Money checks passed")
  }

  static func typing() {
    let accepted: [(String, Int)] = [
      ("1200", 120_000), ("$1,200", 120_000), ("1,200.50", 120_050), (" 19.95 ", 1_995),
      ("1,234,567.89", 123_456_789), ("-40", -4_000), ("\u{2212}40", -4_000), ("0", 0),
      ("12.", 1_200), ("$ 5", 500), ("1,200.", 120_000), ("1 200", 120_000), ("-$40", -4_000),
      ("$-40", -4_000),
    ]
    for (text, cents) in accepted {
      precondition(parse(text, decimalComma: false) == cents, "\(text) should be \(cents)")
    }
    for text in ["", "abc", "1,20", "12,3456", "1.234", "12345678", "1e5", "--4", ".", "1.2.3", "1$2", "12 34", "$$5"] {
      precondition(parse(text, decimalComma: false) == nil, "\(text) should not parse")
    }
    precondition(parse("12,50", decimalComma: true) == 1_250)
    precondition(parse("12,", decimalComma: true) == 1_200)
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

  static func link(_ p: inout Plan, balance: Int) {
    p.feed.linked = true
    p.feed.accounts = [
      BankAccount(
        id: "a", name: "Checking", currency: "USD", balance: balance, available: nil,
        updated: p.today)
    ]
    precondition(p.mapBank(["a": .checking]))
  }

  static func debit(
    _ p: inout Plan, _ id: String, _ name: String, _ cents: Int, _ date: Date,
    pending: Bool = false
  ) {
    p.receiveTransactions(
      [
        BankTransaction(
          id: id, account: "a", date: date, name: name, amount: -cents, pending: pending)
      ], for: .checking)
  }

  static func waiting(_ p: Plan) -> [Flow] {
    p.flows.filter { $0.name.hasPrefix("Waiting for bank") }
  }

  static func linkedChecking() {
    var p = plan()
    link(&p, balance: 200_000)
    let before = p.automaticBudget!
    p.record(p.newCharge(on: .checking, name: "Coffee", amount: 1_200))
    precondition(p.currentChecking == 200_000, "The bank balance is the source of truth")
    precondition(waiting(p).map(\.amount) == [-1_200])
    let after = p.automaticBudget!
    precondition(after.spending == 1_200 && after.today == before.today - 1_200)

    // The bank entry replaces the wait. Neither the purchase nor the cash counts twice.
    p.checking = 198_800
    debit(&p, "t", "SQ *BLUE BOTTLE", 1_200, p.today)
    precondition(waiting(p).isEmpty && p.charges[0].bankEntry == "t")
    precondition(p.automaticBudget!.spending == 1_200 && p.flows.first?.amount == 198_800)

    // A purchase dated tomorrow leaves checking tomorrow, linked or not.
    for linked in [true, false] {
      var later = plan()
      if linked { link(&later, balance: 200_000) }
      var chair = later.newCharge(on: .checking, name: "Chair", amount: 50_000)
      chair.purchaseDate = later.today.plus(1)
      later.record(chair)
      precondition(later.currentChecking == 200_000)
      let row = later.flows.first { $0.name == "Chair" }
      precondition(row?.amount == -50_000 && row?.date == later.today.plus(1))
    }
  }

  // Entered by hand first, then the bank is connected.
  static func connectingLater() {
    var posted = plan()
    posted.record(posted.newCharge(on: .checking, name: "Coffee", amount: 1_200))
    var unposted = posted
    link(&posted, balance: 198_800)
    debit(&posted, "t", "SQ *COFFEE", 1_200, posted.today)
    precondition(posted.automaticBudget!.spending == 1_200 && waiting(posted).isEmpty)
    link(&unposted, balance: 200_000)
    precondition(unposted.currentChecking == 200_000 && waiting(unposted).count == 1)
  }

  static func disconnecting() {
    // Not at the bank yet: the money still has to leave the balance.
    var p = plan()
    link(&p, balance: 50_000)
    p.record(p.newCharge(on: .checking, name: "Shoes", amount: 10_000))
    let held = p.automaticBudget!
    p.unlinkBank()
    precondition(p.currentChecking == 40_000 && waiting(p).isEmpty)
    precondition(p.automaticBudget == held, "Disconnecting never changes what you can spend")

    // Already at the bank: the balance holds, and later edits still count once.
    var q = plan()
    link(&q, balance: 200_000)
    q.record(q.newCharge(on: .checking, name: "Dinner", amount: 10_000))
    q.checking = 190_000
    debit(&q, "d", "BISTRO", 10_000, q.today)
    q.unlinkBank()
    precondition(q.currentChecking == 190_000 && q.automaticBudget!.spending == 10_000)
    var edited = q.charges[0]
    edited.post(12_000)
    q.record(edited)
    precondition(q.currentChecking == 188_000 && q.automaticBudget!.spending == 12_000)
    edited.post(10_000)
    q.record(edited)
    precondition(q.refund(edited.id))
    precondition(q.currentChecking == 200_000 && q.automaticBudget!.spending == 0)
  }

  static func choosingTheBankEntry() {
    // An earlier debit of the same size under another name is a different purchase.
    var p = plan()
    link(&p, balance: 200_000)
    debit(&p, "target", "TARGET #1234", 1_200, day(1, 2))
    p.record(p.newCharge(on: .checking, name: "Coffee", amount: 1_200))
    precondition(p.automaticBudget!.spending == 2_400 && waiting(p).count == 1)

    // A refunded purchase never claims someone else's entry.
    var q = plan()
    link(&q, balance: 200_000)
    q.record(q.newCharge(on: .checking, name: "Coffee", amount: 1_200))
    precondition(q.refund(q.charges[0].id))
    debit(&q, "deli", "DELI LUNCH", 1_200, q.today)
    precondition(q.automaticBudget!.spending == 1_200 && waiting(q).isEmpty)

    // The nearest purchase wins, whatever order they were entered in.
    var r = plan()
    link(&r, balance: 200_000)
    var old = r.newCharge(on: .checking, name: "Coffee", amount: 1_200)
    old.purchaseDate = day(1, 1)
    let new = r.newCharge(on: .checking, name: "Coffee", amount: 1_200)
    r.charges = [old, new]
    debit(&r, "c", "COFFEE SHOP", 1_200, r.today)
    precondition(r.charges[0].bankEntry == nil && r.charges[1].bankEntry == "c")

    // A different total or a late entry can be matched by hand, and stays matched.
    debit(&p, "tip", "BISTRO 22", 5_200, p.today)
    var dinner = p.newCharge(on: .checking, name: "Dinner", amount: 5_000)
    p.record(dinner)
    precondition(p.charges[0].bankEntry == nil)
    precondition(p.bankEntryChoices(for: p.charges[0]).first?.id == "tip")
    dinner.post(5_200)
    dinner.bankEntry = "tip"
    p.record(dinner)
    precondition(p.automaticBudget!.spending == 1_200 + 1_200 + 5_200)
    // Saying "not there yet" is remembered.
    dinner.bankEntry = ""
    p.record(dinner)
    precondition(p.charges[0].bankEntry == "")
    precondition(p.bankEntryChoices(for: p.charges[0]).contains { $0.id == "tip" })
  }

  static func pendingTotalChanges() {
    var p = plan()
    link(&p, balance: 200_000)
    p.record(p.newCharge(on: .checking, name: "Bistro", amount: 5_000))
    debit(&p, "b", "BISTRO 22", 5_000, p.today, pending: true)
    precondition(p.flows.contains { $0.name == "Pending · Bistro" && $0.amount == -5_000 })
    debit(&p, "b", "BISTRO 22", 6_000, p.today)
    precondition(p.charges[0].amount == 6_000 && p.automaticBudget!.spending == 6_000)
  }

  static func backups() throws {
    var book = BudgetBook.personal(on: day(1, 4))
    book.plan = plan()
    link(&book.plan, balance: 200_000)
    book.plan.record(book.plan.newCharge(on: .checking, name: "Shoes", amount: 10_000))
    book.plan.record(book.plan.newCharge(on: .cash, name: "Market", amount: 1_500))
    let held = book.plan.automaticBudget
    let backup = try BudgetBackup(book: book)
    let restored = try BudgetBackup.open(backup.file, code: backup.code)
    precondition(restored.plan.currentChecking == 190_000)
    precondition(restored.plan.automaticBudget == held)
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
    precondition(p.charges.count == 2 && p.charges.allSatisfy { $0.bankEntry == nil })
    precondition(book.finances.summary(p, owner: nil).worth == 1_739_199)
    precondition(book.ledgers.count == 3 && book.ledgers.allSatisfy(\.valid))
    let again = try PropertyListDecoder().decode(
      BudgetBook.self, from: PropertyListEncoder().encode(book))
    precondition(again.plan.tab == p.tab && again.plan.currentChecking == p.currentChecking)
  }
}
