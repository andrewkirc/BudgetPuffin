import Foundation

// A dated movement in checking: a paycheck, a bill, a card payment or a
// transfer. Positive amounts arrive, negative amounts leave.
struct Schedule: Identifiable, Equatable {
  var id = UUID()
  var name: String
  var amount: Int
  var start: Date
  var frequency = Frequency.monthly
  var until = horizon
  var active = true
  // Individual dates the user chose to leave out, such as a prepaid month.
  var skipped = Set<Date>()
  var isIncome: Bool { amount > 0 }
  var allDates: [Date] {
    Rule(name: name, amount: amount, start: start, frequency: frequency, until: until)
      .dates(through: horizon)
  }
  func dates(through end: Date) -> [Date] {
    guard active else { return [] }
    return Rule(name: name, amount: amount, start: start, frequency: frequency, until: until)
      .dates(through: end).filter { !skipped.contains($0) }
  }
  // The sample checking sheet, expressed as editable schedules.
  static var sample: [Schedule] {
    [
      Schedule(name: "Paycheck", amount: BudgetSeed.paycheck, start: day(12, 26), frequency: .biweekly),
      Schedule(
        name: "Reimbursements", amount: BudgetSeed.reimbursements, start: day(1, 3)),
      Schedule(
        name: "Investments", amount: -BudgetSeed.investment, start: day(12, 26),
        frequency: .biweekly),
      Schedule(name: "Mortgage", amount: -BudgetSeed.mortgage, start: day(1, 1)),
      Schedule(
        name: "HOA", amount: -BudgetSeed.association, start: day(1, 5), skipped: [day(4, 5)]),
      Schedule(name: "Auto loan 1", amount: -BudgetSeed.auto1, start: day(1, 7)),
      Schedule(name: "Gas and water", amount: -BudgetSeed.utilities, start: day(1, 9)),
      Schedule(name: "Student loan", amount: -BudgetSeed.student, start: day(1, 10)),
      Schedule(name: "Auto loan 2", amount: -BudgetSeed.auto2, start: day(1, 13)),
      Schedule(name: "Electricity", amount: -BudgetSeed.electricity, start: day(12, 26)),
      Schedule(
        name: "Amex payments (grouped)", amount: -BudgetSeed.amexPayment, start: day(12, 21),
        frequency: .once),
      Schedule(
        name: "U.S. Bank payment", amount: -BudgetSeed.bankPayment, start: day(12, 23),
        frequency: .once),
      Schedule(
        name: "Chase payment", amount: -BudgetSeed.chasePayment, start: day(12, 25),
        frequency: .once),
      Schedule(
        name: "Apple Card payment", amount: -BudgetSeed.applePayment, start: day(12, 31),
        frequency: .once),
    ]
  }
}

extension Plan {
  var income: [Schedule] { schedules.filter { $0.isIncome } }
  var bills: [Schedule] { schedules.filter { !$0.isIncome } }
  // Total a schedule moves within the plan window.
  func total(_ item: Schedule) -> Int { item.dates(through: end).count * item.amount }
  func next(_ item: Schedule) -> Date? { item.dates(through: end).first { $0 >= snapshot } }
  mutating func save(_ item: Schedule) {
    if let i = schedules.firstIndex(where: { $0.id == item.id }) {
      schedules[i] = item
    } else {
      schedules.append(item)
    }
  }
  mutating func toggleSkip(_ id: UUID, on date: Date) {
    guard let i = schedules.firstIndex(where: { $0.id == id }) else { return }
    if schedules[i].skipped.contains(date) {
      schedules[i].skipped.remove(date)
    } else {
      schedules[i].skipped.insert(date)
    }
  }
}
