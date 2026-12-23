// SPDX-License-Identifier: MPL-2.0
import Foundation

// What a payment between you and one person would cover. Balances leave out the
// payment being edited, so changing it never counts it twice.
struct SettleTerms {
  let person: TabPerson
  let existing: Settlement?
  let scope: TabScope?
  let owed: Int
  private let book: TabBook
  // What it covered in an event you've since deleted. Nothing there can be open again.
  private let kept: [UUID: Int]

  init(
    _ plan: Plan, _ ledgers: [Ledger], with person: TabPerson, in scope: TabScope? = nil,
    editing existing: Settlement? = nil
  ) {
    var plan = plan
    var scope = scope
    var kept = [UUID: Int]()
    if let existing {
      plan.settlements.removeAll { $0.id == existing.id }
      let events = Set(ledgers.map(\.id))
      kept = (existing.entries ?? [:]).filter { !events.contains($0.key) }
      // A payment for one event stays with that event, wherever you opened it.
      let places = existing.places.intersection(events)
      scope = existing.home == 0 && places.count == 1 ? .event(places.first!) : nil
    }
    let book = TabBook(plan, ledgers)
    self.person = person
    self.existing = existing
    self.scope = scope
    self.kept = kept
    self.book = book
    owed =
      (scope.map { book.part(person, in: $0).total } ?? book.balance(person))
      + kept.values.reduce(0, +)
  }

  // A payment keeps its direction when something else has since changed the balance.
  var paysYou: Bool { existing.map { $0.amount > 0 } ?? (owed >= 0) }
  // The name of the one event it's for.
  var event: String? {
    guard case .event(let id)? = scope else { return nil }
    return book.ledgers.first { $0.id == id }?.name
  }

  func cover(_ amount: Int) -> (events: [UUID: Int], entries: [UUID: Int]) {
    // Changing only the date, the method or the note leaves what it covered alone.
    if let existing, existing.amount == amount {
      return (existing.events ?? [:], existing.entries ?? [:])
    }
    let (still, rest) = keep(amount)
    var covered = book.cover(rest, with: person, in: scope)
    covered.entries.merge(still, uniquingKeysWith: +)
    return covered
  }

  // Deleted events first. A smaller payment lets go of what it no longer reaches.
  private func keep(_ amount: Int) -> (still: [UUID: Int], rest: Int) {
    var rest = amount
    var still = [UUID: Int]()
    for (event, cents) in kept.sorted(by: { $0.key.uuidString < $1.key.uuidString }) {
      let same = cents.signum() == amount.signum()
      let used = same ? min(abs(cents), max(0, rest * cents.signum())) * cents.signum() : cents
      if used != 0 { still[event] = used }
      rest -= used
    }
    return (still, rest)
  }

  // What stays open afterwards, where it was paid and in total.
  func left(after amount: Int) -> (here: Int, total: Int) {
    let paid = keep(amount).rest
    let here = scope.map { book.part(person, in: $0).total } ?? book.balance(person)
    return (here - paid, book.balance(person) - paid)
  }

  // One plain sentence about the balance once this is saved.
  func result(_ amount: Int) -> String {
    let (left, total) = left(after: amount)
    let place = event.map { " for \($0)" } ?? ""
    if left == 0 {
      return total == 0
        ? "That settles everything between you."
        : "That settles \(event ?? "this part"). \(person.standing(total)) in all."
    }
    if paysYou {
      return left > 0
        ? "\(person.name) will still owe you \(left.usd)\(place)."
        : "\(person.name) will have a \((-left).usd) credit\(place)."
    }
    return left < 0
      ? "You’ll still owe \(person.name) \((-left).usd)\(place)."
      : "You’ll have a \(left.usd) credit with \(person.name)\(place)."
  }

  // Record it. The preview runs this on a copy, so it can't disagree with the result.
  func save(_ payment: Settlement, to plan: inout Plan) {
    var payment = payment
    let covered = cover(payment.amount)
    payment.member = plan.join(person.id, name: person.name)
    payment.events = covered.events.isEmpty ? nil : covered.events
    payment.entries = covered.entries.isEmpty ? nil : covered.entries
    plan.settle(payment)
  }
}
