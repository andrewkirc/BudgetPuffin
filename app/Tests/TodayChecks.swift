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
}
