// SPDX-License-Identifier: MPL-2.0
import Foundation

@main struct TodayChecks {
  static func main() throws {
    lateDecemberRent()
    spentToday()
    blankBudget()
    reopeningBalance()
    try nextPayday()
    figuresAgree()
    availableBalance()
    recentAndSearch()
    deleting()
    searchingBankWords()
    cardNames()
    repeats()
    print("Today checks passed")
  }

  static func plan(on date: Date) -> Plan {
    var p = Plan.personal(on: date)
    p.checking = 500_000
    p.balanceEntered = true
    p.schedules = [
      CashSchedule(rule: Rule(name: "Pay", amount: 300_000, start: day(12, 31), until: p.limit))
    ]
    return p
  }

  // Rent due just after the period isn't in this period's bills, so Today says where it is.
  static func lateDecemberRent() {
    var p = plan(on: day(12, 23))
    precondition(p.billJustAfterPeriod() == nil)
    p.schedules.append(
      CashSchedule(
        rule: Rule(
          name: "Rent", amount: -180_000, start: day(1, 1), frequency: .monthly, until: p.limit)))
    precondition(p.automaticBudget!.bills == 0)
    precondition(p.billJustAfterPeriod()?.name == "Rent")
    precondition(p.upcoming(4).map(\.name) == ["Pay", "Rent"])
    precondition(p.upcoming(1).count == 1)
  }

  static func spentToday() {
    var p = plan(on: day(12, 23))
    let before = p.automaticBudget!
    precondition(before.spentToday == 0 && before.todayLimit == before.today)
    p.record(p.newCharge(on: .checking, name: "Lunch", amount: 1_200))
    let after = p.automaticBudget!
    precondition(after.spentToday == 1_200 && after.todayLimit == before.today)
    precondition(after.today == before.today - 1_200)

    // Going over today's amount keeps it as the comparison.
    p.record(p.newCharge(on: .checking, name: "Shoes", amount: 200_000))
    let over = p.automaticBudget!
    precondition(over.todayLimit == before.today && over.spentToday == 201_200 && over.today == 0)
  }

  static func blankBudget() {
    var p = Plan.personal(on: day(12, 23))
    precondition(p.isBlank && !p.hasBalance && !p.hasPay && !p.hasBills)
    precondition(!Plan.demo.isBlank)
    // Zero is a real answer once it has been typed.
    p.balanceEntered = true
    precondition(p.hasBalance && !p.isBlank)
    p.balanceEntered = nil
    p.schedules = [
      CashSchedule(rule: Rule(name: "Rent", amount: -1, start: p.today, until: p.limit))
    ]
    precondition(p.isBlank && p.hasBills)
    p.schedules.append(
      CashSchedule(rule: Rule(name: "Pay", amount: 1, start: p.today, until: p.limit)))
    precondition(!p.isBlank)
    precondition(plan(on: day(12, 23)).checkingNote.hasPrefix("Balance you entered"))
  }

  // Saving the setup balance again, unchanged, must not take today's purchases off twice.
  static func reopeningBalance() {
    var p = Plan.personal(on: day(12, 23))
    p.checking = 100_000
    p.checkingDate = day(12, 20)
    p.balanceEntered = true
    var older = p.newCharge(on: .checking, name: "Gas", amount: 3_000)
    older.purchaseDate = day(12, 21)
    p.record(older)
    p.record(p.newCharge(on: .checking, name: "Coffee", amount: 1_000))
    precondition(p.currentChecking == 96_000 && p.checkingBeforeToday == 97_000)
    p.checking = p.checkingBeforeToday
    p.checkingDate = p.today
    precondition(p.currentChecking == 96_000)
  }

  // Setup asks for the next payday, which is often next month. This month still had pay.
  static func nextPayday() throws {
    func budget() -> Plan {
      var p = Plan.personal(on: day(12, 23))
      p.checking = 400_000
      p.balanceEntered = true
      p.minimumChecking = 50_000
      return p
    }
    var p = budget()
    let pay = Rule(
      name: "Pay", amount: 250_000, start: day(1, 1), frequency: .biweekly, until: p.limit)
    let rent = Rule(
      name: "Rent", amount: -150_000, start: day(1, 1), frequency: .monthly, until: p.limit)
    precondition(p.earlierDates(pay) == [day(12, 4), day(12, 18)])
    precondition(p.earlierDates(rent) == [day(12, 1)])
    p.addSchedule(CashSchedule(rule: pay), countingEarlier: true)
    p.addSchedule(CashSchedule(rule: rent), countingEarlier: true)
    let estimate = p.automaticBudget!
    precondition(estimate.income == 500_000 && estimate.bills == 150_000)
    precondition(estimate.available == 350_000 && estimate.today > 0)
    precondition(p.currentChecking == 400_000, "The balance already includes them")
    precondition(p.upcoming(2).map(\.date) == [day(1, 1), day(1, 1)] && p.overdueCash.isEmpty)

    // Nothing is recorded that would outlive a change, so totals follow the schedule.
    precondition(p.cashHistory.isEmpty && p.cleared.isEmpty)
    var smaller = p
    smaller.schedules[0].rule.amount = 200_000
    precondition(smaller.automaticBudget!.income == 400_000)
    smaller.schedules[0].rule.active = false
    precondition(smaller.automaticBudget!.income == 0)

    // The full setup screens reach the same answer.
    var setup = budget()
    setup.applyReviewedPayments([pay, rent].map {
      PaymentSuggestion(
        kind: $0.amount > 0 ? .income : .bill, name: $0.name, amount: abs($0.amount),
        date: $0.start, frequency: $0.frequency, countsEarlier: true)
    })
    precondition(setup.automaticBudget == estimate && setup.currentChecking == 400_000)

    // Saying no leaves only what's ahead.
    var fresh = budget()
    fresh.addSchedule(CashSchedule(rule: pay), countingEarlier: false)
    precondition(fresh.automaticBudget!.income == 0 && fresh.cashHistory.isEmpty)

    // Nothing earlier fits a one-time payment, a skipped payday or a linked account.
    var once = pay
    once.frequency = .once
    var later = pay
    later.start = day(1, 15)
    precondition(p.earlierDates(once).isEmpty && p.earlierDates(later).isEmpty)
    p.feed.linked = true
    p.feed.mapping = ["a": .checking]
    precondition(p.earlierDates(pay).isEmpty)

    // The last day of a shorter month still counts, and later ones stay on the 31st.
    var custom = Plan.personal(on: day(3, 10))
    custom.monthly = false
    custom.periodStart = day(2, 15)
    custom.end = day(3, 14)
    let monthEnd = Rule(
      name: "Pay", amount: 100_000, start: day(3, 31), frequency: .monthly, until: custom.limit)
    precondition(custom.earlierDates(monthEnd) == [day(2, 28)])
    custom.addSchedule(CashSchedule(rule: monthEnd), countingEarlier: true)
    precondition(
      custom.schedules[0].dates(through: day(5, 31))
        == [day(2, 28), day(3, 31), day(4, 30), day(5, 31)])

    // Pay that arrived after the balance was entered does move it.
    var stale = budget()
    stale.checkingDate = day(12, 10)
    stale.addSchedule(CashSchedule(rule: pay), countingEarlier: true)
    precondition(stale.currentChecking == 650_000)
  }

  // "Left today" is always today's share less what was spent, and never a contradiction.
  static func figuresAgree() {
    func check(_ p: Plan) {
      let estimate = p.automaticBudget!
      precondition(estimate.today == max(0, estimate.todayLimit - estimate.spentToday))
      precondition(
        estimate.remaining
          == estimate.income + estimate.otherIncome - estimate.bills - estimate.spending
          - estimate.transfers - estimate.planned)
    }
    for date in [day(12, 23), day(12, 26), day(12, 31), day(12, 1)] {
      for card in [Card.checking, .cash, .primary] {
        for amount in [500, 9_000, 400_000] {
          var p = plan(on: date)
          p.minimumChecking = 50_000
          p.record(p.newCharge(on: card, name: "Shop", amount: amount))
          check(p)
          precondition(p.refund(p.charges[0].id))
          precondition(p.automaticBudget!.spentToday <= 0 && p.spent == 0)
        }
      }
    }
    // A card credit hides behind a larger checking purchase.
    var tight = plan(on: day(12, 23))
    tight.checking = 55_000
    tight.minimumChecking = 50_000
    tight.schedules[0].rule.start = day(12, 24)
    tight.record(tight.newCharge(on: .checking, name: "Market", amount: 4_500))
    tight.record(tight.newCharge(on: .primary, name: "Store credit", amount: -2_000))
    check(tight)
  }

  static func availableBalance() {
    var p = plan(on: day(12, 23))
    p.feed.linked = true
    p.feed.accounts = [
      BankAccount(
        id: "a", name: "Checking", currency: "USD", balance: 100_000, available: 40_000,
        updated: p.today)
    ]
    precondition(p.mapBank(["a": .checking]))
    precondition(p.shownChecking == 100_000 && p.checkingNote.hasPrefix("Bank balance"))
    p.useAvailable = true
    precondition(p.shownChecking == 40_000 && p.checkingNote.hasPrefix("Available balance"))
    precondition(p.flows.first?.amount == p.shownChecking, "Today and the forecast agree")

    // Disconnecting from an empty account doesn't restart setup.
    p.checking = 0
    p.balanceEntered = nil
    p.unlinkBank()
    precondition(p.checking == 0 && p.hasBalance && !p.isBlank)
  }

  static func recentAndSearch() {
    var p = plan(on: day(12, 23))
    p.record(p.newCharge(on: .cash, name: "Market", amount: 1_200))
    p.record(p.newCharge(on: .checking, name: "Coffee", amount: 450))
    p.record(p.newCharge(on: .checking, name: "market", amount: 12_050))
    var banked = p.newCharge(on: .primary, name: "SQ *SHOP", amount: 999)
    banked.source = "SimpleFIN"
    p.record(banked)
    let recent = p.recentPurchases(5)
    precondition(recent.map(\.name) == ["market", "Coffee"], "One chip a name, newest first")
    precondition(recent[0].card == .checking, "It restores what paid last time")
    precondition(p.purchases(matching: "MARK").count == 2)
    precondition(p.purchases(matching: "$12").map(\.amount).sorted() == [1_200])
    precondition(p.purchases(matching: "120.5").map(\.amount) == [12_050])
    precondition(p.purchases(matching: "4.50").map(\.name) == ["Coffee"])
    precondition(p.purchases(matching: "", on: .cash).count == 1)
    precondition(p.purchases(matching: "zzz").isEmpty)
  }

  // Swipe and menu delete use removeActivity: checking gets the money back once.
  static func deleting() {
    var p = plan(on: day(12, 23))
    p.record(p.newCharge(on: .checking, name: "Lunch", amount: 1_200))
    precondition(p.currentChecking == 498_800)
    p.removeActivity(p.charges[0].id)
    precondition(p.charges.isEmpty && p.currentChecking == 500_000)
  }

  // Search finds what the bank wrote, the amount and a typed date.
  static func searchingBankWords() {
    var p = plan(on: day(12, 23))
    var bought = p.newCharge(on: .primary, name: "Corner Bakery", amount: 1_850)
    bought.source = "SimpleFIN"
    bought.purchaseDate = day(12, 1)
    p.record(bought)
    p.feed.records["t1"] = BankRecord(
      transaction: BankTransaction(
        id: "t1", account: "c", date: day(12, 1), name: "SQ *CRNR BKRY 0417", amount: -1_850,
        pending: false, payee: "Corner Bakery"),
      destination: .card(.primary), status: .charge(bought.id))
    for query in ["corner", "CRNR", "18.50", "Dec 1", "December 1", "dec", "12/1", "2026-12-01"] {
      precondition(p.purchases(matching: query).count == 1, "\(query)")
    }
    for query in ["Dec 2", "Nov", "1/1", "185"] {
      precondition(p.purchases(matching: query).isEmpty, "\(query)")
    }
    precondition(!foundDate("Jan 1", day(1, 15)) && foundDate("jan", day(1, 15)))
    // The newest by date, whatever order they arrived in.
    var older = bought
    older.id = UUID()
    older.purchaseDate = day(12, 1).plus(-30)
    p.charges.insert(older, at: 0)
    precondition(p.newestPurchase?.id == bought.id)
  }

  // Short enough for a phone, and never two cards that read the same.
  static func cardNames() {
    precondition(AccountName.saved("Big Bank · Big Bank Gold Card (51003)") == "Gold Card ·1003")
    precondition(AccountName.saved("Big Bank · CREDIT CARD (7781)") == "Big Bank Credit Card ·7781")
    precondition(AccountName.saved("Harbor · Rewards Visa Signature ...2210") == "Harbor Rewards Visa Signature ·2210")
    precondition(AccountName.saved("Big Bank · Credit Card - 7781 (7781)") == "Big Bank Credit Card ·7781")
    precondition(AccountName.saved("Big Bank · 7781 (7781)") == "Big Bank Account ·7781")
    precondition(AccountName.saved("Card 1") == "Card 1" && AccountName.saved("Blue card") == "Blue card")
    var p = plan(on: day(12, 23))
    let one = p.saveCard(name: "North Bank · Cash Back (1111)")!
    let two = p.saveCard(name: "South Bank · Cash Back (1111)")!
    precondition(p.shortCardName(one) == p.cardName(one) && p.shortCardName(two) == p.cardName(two))
    let three = p.saveCard(name: "North Bank · Travel (2222)")!
    precondition(p.shortCardName(three) == "Travel ·2222")
    // Filters list only what paid for something. New purchases offer the last ones used.
    precondition(p.usedSources.isEmpty)
    p.record(p.newCharge(on: three, name: "Taxi", amount: 900))
    precondition(p.usedSources == [three] && p.recentCards(2) == [three, .primary])
  }

  // Only purchases that really repeat are offered, and at most three.
  static func repeats() {
    var p = plan(on: day(12, 23))
    func ago(_ days: Int) -> Date { day(12, 23).plus(-days) }
    func buy(_ name: String, _ amount: Int, _ date: Date) {
      var charge = p.newCharge(on: .primary, name: name, amount: amount)
      charge.purchaseDate = date
      p.record(charge)
    }
    buy("Market", 5_000, ago(52))
    buy("Market", 8_200, ago(33))
    buy("Market", 5_000, ago(22))  // Same price a month apart, with another trip between.
    buy("Orders", 2_300, ago(15))
    buy("Orders", 2_300, ago(8))  // A week apart.
    buy("Once", 9_900, ago(13))
    buy("Old club", 1_000, ago(140))
    buy("Old club", 1_000, ago(110))  // Stopped.
    precondition(p.suggestions.isEmpty)
    for (i, name) in ["Stream", "Music", "Gym", "News"].enumerated() {
      buy(name, 1_000 + i * 500, ago(43))
      buy(name, 1_000 + i * 500, ago(13))
    }
    precondition(p.suggestions.map(\.name) == ["News", "Gym", "Music"])
    precondition(p.suggestions.allSatisfy { $0.frequency == .monthly && $0.start > p.today })
  }
}
