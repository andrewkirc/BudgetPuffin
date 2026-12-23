// SPDX-License-Identifier: MPL-2.0
import Foundation

@main struct TodayChecks {
  static func main() {
    lateDecemberRent()
    spentToday()
    blankBudget()
    reopeningBalance()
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
    precondition(p.billJustAfterPeriod == nil)
    p.schedules.append(
      CashSchedule(
        rule: Rule(
          name: "Rent", amount: -180_000, start: day(1, 1), frequency: .monthly, until: p.limit)))
    precondition(p.automaticBudget!.bills == 0)
    precondition(p.billJustAfterPeriod?.name == "Rent")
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
