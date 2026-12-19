import Foundation

// Earlier card activity, used to spot charges that repeat. Sample data only.
struct PastCharge {
  var merchant: String
  var amount: Int
  var date: Date
}
struct Suggestion: Identifiable, Equatable {
  enum Kind: Equatable {
    case new
    case priceChange(from: Int)
  }
  var id: String
  var name: String
  var amount: Int
  var frequency: Frequency
  var next: Date
  var seen: [Date]
  var kind = Kind.new
}
enum History {
  static func date(_ month: Int, _ day: Int) -> Date {
    cal.date(from: DateComponents(year: 2026, month: month, day: day))!
  }
  static var sample: [PastCharge] {
    [
      PastCharge(merchant: "Streamline+", amount: 1599, date: date(9, 18)),
      PastCharge(merchant: "Streamline+", amount: 1599, date: date(10, 18)),
      PastCharge(merchant: "Streamline+", amount: 1599, date: date(11, 18)),
      PastCharge(merchant: "Gym", amount: 4500, date: date(10, 3)),
      PastCharge(merchant: "Gym", amount: 4500, date: date(11, 3)),
      PastCharge(merchant: "Gym", amount: 4500, date: date(12, 3)),
      PastCharge(merchant: "Phone", amount: 6500, date: date(10, 1)),
      PastCharge(merchant: "Phone", amount: 6500, date: date(11, 1)),
      PastCharge(merchant: "Phone", amount: 6800, date: date(12, 1)),
      PastCharge(merchant: "Coffee cart", amount: 450, date: date(10, 2)),
      PastCharge(merchant: "Coffee cart", amount: 525, date: date(10, 9)),
      PastCharge(merchant: "Coffee cart", amount: 475, date: date(11, 20)),
    ]
  }
  static func key(_ merchant: String) -> String { words(merchant).sorted().joined(separator: " ") }
  static func step(_ date: Date, _ frequency: Frequency) -> Date {
    switch frequency {
    case .once: date
    case .weekly: date.plus(7)
    case .biweekly: date.plus(14)
    case .five: date.plus(35)
    case .monthly: cal.date(byAdding: .month, value: 1, to: date)!
    }
  }
  // A merchant seen at least three times at a steady interval is a candidate.
  // One that already has a plan is offered only as a price change.
  static func detect(_ history: [PastCharge], rules: [Rule], after: Date) -> [Suggestion] {
    var result = [Suggestion]()
    for (key, group) in Dictionary(grouping: history, by: { key($0.merchant) }) where !key.isEmpty {
      let rows = group.sorted { $0.date < $1.date }
      guard rows.count >= 3, let last = rows.last else { continue }
      let gaps = zip(rows, rows.dropFirst()).map {
        cal.dateComponents([.day], from: $0.date, to: $1.date).day ?? 0
      }
      let frequency: Frequency
      if gaps.allSatisfy({ (27...32).contains($0) }) {
        frequency = .monthly
      } else if gaps.allSatisfy({ (6...8).contains($0) }) {
        frequency = .weekly
      } else if gaps.allSatisfy({ (13...15).contains($0) }) {
        frequency = .biweekly
      } else if gaps.allSatisfy({ (33...37).contains($0) }) {
        frequency = .five
      } else {
        continue
      }
      var next = step(last.date, frequency)
      while next <= after { next = step(next, frequency) }
      var suggestion = Suggestion(
        id: key, name: last.merchant, amount: last.amount, frequency: frequency, next: next,
        seen: rows.map(\.date))
      if let rule = rules.first(where: { similar($0.name, last.merchant) }) {
        // Already planned. Only a steady price that moved is worth raising.
        guard rule.amount != last.amount, rows.dropLast().allSatisfy({ $0.amount == rule.amount })
        else { continue }
        suggestion.name = rule.name
        suggestion.kind = .priceChange(from: rule.amount)
      }
      result.append(suggestion)
    }
    return result.sorted { $0.name < $1.name }
  }
}

extension Plan {
  var suggestions: [Suggestion] {
    let recent = charges.filter { !$0.pending && $0.amount > 0 && $0.refundOf == nil }.map {
      PastCharge(merchant: $0.name, amount: $0.amount, date: $0.date)
    }
    return History.detect(History.sample + recent, rules: rules, after: snapshot)
      .filter { !dismissed.contains($0.id) }
  }
  // How much more the plan would reserve through the end date.
  func impact(of s: Suggestion) -> Int {
    switch s.kind {
    case .new:
      return Rule(name: s.name, amount: s.amount, start: s.next, frequency: s.frequency)
        .dates(through: end).count * s.amount
    case .priceChange(let from):
      guard let rule = rules.first(where: { similar($0.name, s.name) }) else { return 0 }
      return bookings.filter { $0.id == rule.id }.count * (s.amount - from)
    }
  }
  // Accepting never creates a second rule for the same expense.
  mutating func accept(_ s: Suggestion) {
    if let i = rules.firstIndex(where: { similar($0.name, s.name) }) {
      rules[i].amount = s.amount
    } else {
      rules.append(Rule(name: s.name, amount: s.amount, start: s.next, frequency: s.frequency))
    }
  }
  mutating func dismiss(_ s: Suggestion) { dismissed.insert(s.id) }
}
