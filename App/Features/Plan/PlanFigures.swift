import Foundation

// Figures the Plan page shows for one rule, computed once per render.
struct PlanRuleFigures: Identifiable {
  let rule: Rule
  // Dates still reserved in the window.
  let count: Int
  let next: Date?
  // What the rule holds back now. Zero when paused.
  var total: Int { count * rule.amount }
  // What it would hold if it were switched on. Shown on a paused plan.
  let released: Int
  var id: UUID { rule.id }
  var credit: Bool { rule.amount < 0 }
  var repeating: Bool { rule.frequency != .once }
}

// A charge that paid for a planned date, with the plan it replaced.
struct PlanMatchFigures: Identifiable {
  let charge: Charge
  let rule: Rule?
  let date: Date?
  var id: UUID { charge.id }
  var planned: Int? { rule?.amount }
  // Positive when the charge came in under the plan.
  var freed: Int? { planned.map { $0 - charge.amount } }
}

extension Plan {
  func planRuleFigures() -> [PlanRuleFigures] {
    let taken = Set(charges.compactMap(\.match))
    let booked = Dictionary(grouping: bookings, by: \.id)
    return rules.map { rule in
      let mine = booked[rule.id] ?? []
      var on = rule
      on.active = true
      let possible = on.dates(through: end).filter {
        !taken.contains(Booking(id: rule.id, date: $0, name: rule.name, amount: rule.amount).key)
      }
      return PlanRuleFigures(
        rule: rule, count: mine.count, next: mine.first?.date,
        released: rule.active ? 0 : possible.count * rule.amount)
    }
  }
  // Match keys are "<rule UUID>-<seconds since 1970>". The UUID itself has
  // hyphens, so read its fixed 36 characters rather than splitting.
  func planMatches() -> [PlanMatchFigures] {
    charges.compactMap { charge in
      guard let key = charge.match else { return nil }
      let id = UUID(uuidString: String(key.prefix(36)))
      let rule = rules.first { $0.id == id }
      let seconds = key.count > 37 ? Double(key.dropFirst(37)) : nil
      return PlanMatchFigures(
        charge: charge, rule: rule, date: seconds.map { Date(timeIntervalSince1970: $0) })
    }
  }
}
