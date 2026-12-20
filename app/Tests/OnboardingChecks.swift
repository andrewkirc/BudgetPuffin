// SPDX-License-Identifier: MPL-2.0
import Foundation

// Run the same sequence as setup. Only this month's activity belongs to the book.
@main struct OnboardingChecks {
  static func main() throws {
    var book = BudgetBook.personal(on: snapshot)
    var plan = book.plan
    let checking = BankAccount(
      id: "checking", name: "Everyday", currency: "USD", balance: 550_000, available: nil,
      updated: snapshot)
    plan.feed.linked = true
    plan.feed.accounts = [checking]
    precondition(plan.mapBank(["checking": .checking]))
    func transaction(_ month: Int, _ date: Int, _ name: String, _ amount: Int) -> BankTransaction {
      BankTransaction(
        id: "\(name)-\(month)", account: checking.id,
        date: cal.date(from: DateComponents(year: 2026, month: month, day: date))!,
        name: name, amount: amount, pending: false)
    }
    let history = [
      transaction(10, 1, "Payroll", 200_000), transaction(11, 1, "Payroll", 200_000),
      transaction(12, 1, "Payroll", 200_000), transaction(10, 20, "Rent", -85_000),
      transaction(11, 20, "Rent", -85_000), transaction(12, 15, "Coffee", -1_200),
    ]
    let batch = BankBatch(
      accounts: [checking], transactions: history.filter { $0.date >= plan.periodStart })
    let window = DateInterval(start: plan.periodStart, end: snapshot)
    plan.receiveBank(batch, window: window, now: snapshot)
    let detected = plan.paymentSuggestions(from: history)
    guard var salary = detected.first(where: { $0.kind == .income }),
      var rent = detected.first(where: { $0.kind == .bill })
    else { fatalError("Expected income and rent in the review") }
    precondition(plan.schedules.isEmpty && plan.rules.isEmpty && plan.feed.records.count == 2)
    salary.included = true
    salary.uncertain = false
    rent.included = true
    rent.uncertain = false
    rent.amount = 86_000
    let extra = PaymentSuggestion(
      kind: .reserve, name: "Trip", amount: 13_500, date: day(12, 24), frequency: .once)
    let ignored = PaymentSuggestion(
      kind: .bill, name: "Cancelled", amount: 12_000, date: day(12, 21), frequency: .once,
      included: false)
    plan.minimumChecking = 50_000
    plan.weekendPercent = 50
    plan.applyReviewedPayments([salary, rent, extra, ignored])
    plan.receiveBank(batch, window: window, now: snapshot)
    precondition(plan.currentChecking == 550_000 && plan.feed.records.count == 2)
    precondition(plan.schedules.count == 2 && plan.rules.count == 1)
    let result = plan.automaticBudget!
    precondition(result.income == 200_000 && result.planned == 13_500)
    precondition(result.remaining == 99_300 && result.available == 99_300)
    precondition(result.weekday == plan.weekday && result.weekend == plan.weekend)
    precondition(result.average == plan.average && result.today > 0)
    book.plan = plan
    let backup = try BudgetBackup(book: book)
    let copy = try BudgetBackup.open(backup.file, code: backup.code)
    precondition(!copy.plan.feed.linked && copy.plan.minimumChecking == 50_000)
    precondition(copy.plan.automaticBudget?.remaining == result.remaining)
    plan.rules[0].active = false
    precondition(plan.automaticBudget?.remaining == 112_800)

    var manual = Plan.personal(on: snapshot)
    manual.checking = 300_000
    manual.applyReviewedPayments([
      PaymentSuggestion(
        kind: .income, name: "Pay", amount: 120_000, date: snapshot, frequency: .once),
      PaymentSuggestion(
        kind: .bill, name: "Rent", amount: 80_000, date: snapshot.plus(2), frequency: .once),
    ])
    precondition(manual.automaticBudget?.available == 40_000)
    precondition(manual.feed.records.isEmpty && !manual.feed.linked)
    print("Bank and manual onboarding, review, estimate, replay and encrypted transfer passed")
  }
}
