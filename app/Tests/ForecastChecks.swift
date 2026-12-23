// SPDX-License-Identifier: MPL-2.0
import Foundation

@main struct ForecastChecks {
  static func main() {
    var p = Plan.demo
    precondition(p.weekday == 1329 && p.weekend == 19800 && p.average == 3791)
    precondition(p.days.first == snapshot && p.days.last == horizon)
    precondition(p.remaining == 739200 && p.daily.first { $0.balance < 0 }?.date == day(6, 21))
    precondition(p.daily.last?.balance == 141500 && p.daily.map(\.balance).min() == -51000)
    p.buffer = 51000
    precondition(p.daily.map(\.balance).min() == 0 && p.remaining == 739200)
    p.buffer = 0
    p.allowanceStart = snapshot.plus(1)
    precondition(p.weekday == 1339 && p.average == 3810)
    p.end = day(1, 21)
    precondition(p.days.last == p.end && p.flows.last?.date == p.end)
    p.checking = 0
    p.transfer = false
    precondition(p.daily.first?.date == snapshot && p.daily.first?.balance == 0)
    p.allowanceStart = p.end
    precondition(p.days.count == 1 && p.weekday == p.remaining)
    p = .demo
    let final = p.flows.last!.balance
    let pay = p.schedules.first { $0.rule.name == "Paycheck" }!
    let key = pay.key(pay.rule.start)
    p.cleared.insert(key)
    precondition(p.flows.last!.balance == final)
    precondition(p.flows.first { $0.schedule == pay.id }!.cleared)
    p.skipped.insert(key)
    precondition(p.flows.last!.balance == final - BudgetSeed.paycheck)
    p.skipped.removeAll()
    p.carryDecember = true
    precondition(p.receivables.first?.date == day(1, 21))
    precondition(p.flows.last!.balance == final)
    p.carryDecember = false
    p.settlements.append(Settlement(member: 1, amount: 4800))
    precondition(p.tab == 1_015_200 && p.balance(for: 1) == p.tab)
    precondition(p.receivables.first?.amount == 205200)
    precondition(p.flows.last!.balance == final && p.remaining == 739200)
    p.early = false
    precondition(p.flows.last!.balance == final)
    _ = p.sync()
    precondition(p.suggestions.isEmpty)
    _ = p.sync()
    precondition(p.suggestions.isEmpty, "One dinner isn't a habit")
    p.charges[0].dueDate = day(2, 21)
    precondition(p.receivables.first { $0.name.contains("Dinner") }?.date == day(2, 21))
    precondition(p.flows.first { $0.name == "Shared card spending" }?.date == day(1, 21))
    p.settlements.append(Settlement(member: 1, amount: p.tab))
    precondition(p.tab == 0 && p.receivables.isEmpty)
    precondition(p.refund(p.meal))
    precondition(p.tab == -4800 && p.receivables.first?.amount == -4800)
    precondition(p.flows.last!.balance == final && p.suggestions.isEmpty)
    p = .demo
    p.end = snapshot.plus(60)
    var recurring = p.newCharge(name: "Dinner", amount: 8000)
    recurring.purchaseDate = snapshot.plus(-30)
    p.charges = [recurring]
    recurring.id = UUID()
    recurring.purchaseDate = snapshot
    p.charges.append(recurring)
    let suggestion = p.suggestions.first!
    precondition(suggestion.frequency == .monthly && suggestion.start > snapshot.plus(27))
    p.rules.append(suggestion)
    precondition(p.suggestions.isEmpty)
    p.end = snapshot.plus(1)
    precondition(p.flows.last!.date <= p.end && p.days.count == 2)
    print("Allowance, forecast, carryover, partial settlement, credits and split timing passed")
  }
}
