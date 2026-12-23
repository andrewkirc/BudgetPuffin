// SPDX-License-Identifier: MPL-2.0
import Foundation

enum EventKind: String, CaseIterable, Codable {
  case travel = "Travel"
  case wedding = "Wedding"
  case family = "Family"
  case home = "Home"
  case other = "Other"
  var icon: String {
    switch self {
    case .home: "house"
    case .other: "square.grid.2x2"
    case .travel: "airplane"
    case .wedding: "heart"
    case .family: "person.3"
    }
  }
}
enum EntryKind: String, CaseIterable, Codable {
  case charge = "Expense"
  case estimate = "Planned"
  case refund = "Refund"
  case transfer = "Repayment"
}
struct Entry: Identifiable, Codable {
  var id = UUID()
  var date = snapshot
  var name: String
  var kind: EntryKind = .charge
  var payer: Int
  var recipient: Int = 1
  var amount: Int
  var currency = "USD"
  var exchange = 10000  // USD per unit, to 4 places
  var treat = 0
  var weights: Amounts = [:]  // hundredths of a share
  var included = true
  // Exact cents by person, for an item shown here but stored in the plan. A receipt
  // can leave one person with a credit, which share weights can't express.
  var exact: Amounts?
  func usd(_ value: Int) -> Int {
    Int((Double(value) * Double(exchange) / 10000).rounded())
  }
  var total: Int { usd(amount) * (kind == .refund ? -1 : 1) }
  var allocation: Amounts {
    if kind == .transfer { return [recipient: total] }
    if let exact { return exact }
    let gift = kind == .refund ? 0 : usd(treat)
    var split = apportion(total - gift, weights: weights)
    split[payer, default: 0] += gift
    return split
  }
  // How this entry changes what `other` owes `person`. Someone else's payment is
  // between them and whoever they covered.
  func effect(on other: Int, with person: Int) -> Int {
    guard included, kind != .estimate, person != other else { return 0 }
    if payer == person { return allocation[other] ?? 0 }
    return payer == other ? -(allocation[person] ?? 0) : 0
  }
  func valid(_ ids: Set<Int>) -> Bool {
    guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      Limits.entry.contains(amount), Limits.rate.contains(exchange), total != 0,
      Limits.holds(date), (0...Limits.entry.upperBound).contains(treat),
      weights.values.allSatisfy({ (0...100_000).contains($0) }),
      (exact ?? [:]).values.allSatisfy(Limits.money.contains), ids.contains(payer),
      currency.count == 3, currency.allSatisfy({ $0.isASCII && $0.isLetter }),
      currency.uppercased() != "USD" || exchange == 10000
    else { return false }
    if kind == .transfer { return payer != recipient && ids.contains(recipient) }
    if let exact { return ids.isSuperset(of: exact.keys) && exact.values.reduce(0, +) == total }
    return (kind == .refund || (0...amount).contains(treat))
      && weights.keys.allSatisfy(ids.contains) && weights.values.contains(where: { $0 > 0 })
  }
}
struct Ledger: Identifiable, Codable {
  var id = UUID()
  var name: String
  var kind: EventKind
  var people: [Member]
  var budget = 0
  var guests = 0
  var entries: [Entry] = []
  var ids: Set<Int> { Set(people.map(\.id)) }
  var valid: Bool {
    let names = people.map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
    return !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && people.count >= 2
      && !names.contains("") && Set(names).count == people.count
      && entries.allSatisfy { $0.valid(ids) }
  }
  func person(_ id: Int) -> String { people.first { $0.id == id }?.name ?? "Guest" }
  func newEntry() -> Entry {
    Entry(
      name: "", payer: people[0].id, recipient: people[1].id, amount: 0,
      weights: Dictionary(uniqueKeysWithValues: people.map { ($0.id, 100) }))
  }
  var spent: Int {
    entries.filter { $0.included && ($0.kind == .charge || $0.kind == .refund) }.reduce(0) {
      $0 + $1.total
    }
  }
  var planned: Int {
    entries.filter { $0.included && $0.kind == .estimate }.reduce(0) { $0 + $1.total }
  }
  var balances: Amounts {
    var result = people.reduce(into: Amounts()) { $0[$1.id] = 0 }
    for entry in entries where entry.included && entry.kind != .estimate {
      result[entry.payer, default: 0] += entry.total
      for (id, cents) in entry.allocation { result[id, default: 0] -= cents }
    }
    return result
  }
  // What each other person owes `person` directly. Costs and repayments between
  // other people don't change what stands between two of you.
  static func owed(to person: Int, in entries: some Sequence<Entry>) -> Amounts {
    var result = Amounts()
    for entry in entries where entry.included && entry.kind != .estimate {
      let split = entry.allocation
      if entry.payer != person {
        result[entry.payer, default: 0] -= split[person] ?? 0
      } else {
        for (other, cents) in split where other != person { result[other, default: 0] += cents }
      }
    }
    return result
  }
  func owed(to person: Int, by other: Int) -> Int {
    Self.owed(to: person, in: entries)[other] ?? 0
  }
  // Friends can settle by passing money around. Once everyone is even, nobody owes
  // anybody for what came before, and the next cost starts a new count. New entries
  // go first in the list, so the oldest are last.
  var evened: ArraySlice<Entry> {
    var totals = Amounts()
    var count = 0
    for (i, entry) in entries.reversed().enumerated()
    where entry.included && entry.kind != .estimate {
      totals[entry.payer, default: 0] += entry.total
      for (id, cents) in entry.allocation { totals[id, default: 0] -= cents }
      if totals.values.allSatisfy({ $0 == 0 }) { count = i + 1 }
    }
    return entries.suffix(count)
  }
  // A few payments that make everyone even. Leave out what is already listed
  // between one person and each of the others.
  func suggestions(besides pairs: Amounts = [:], with person: Int? = nil) -> [Entry] {
    var left = balances
    if let person { left[person] = nil }
    for (id, cents) in pairs { left[id, default: 0] += cents }
    var owing = left.filter { $0.value < 0 }.sorted { $0.key < $1.key }
    var transfers = [Entry]()
    for (id, cents) in left.sorted(by: { $0.key < $1.key }) where cents > 0 {
      var open = cents
      while open > 0, let first = owing.first {
        let amount = min(open, -first.value)
        transfers.append(
          Entry(
            name: "Settlement", kind: .transfer, payer: first.key, recipient: id, amount: amount))
        open -= amount
        owing[0].value += amount
        if owing[0].value == 0 { owing.removeFirst() }
      }
    }
    return transfers
  }
  mutating func save(_ entry: Entry) {
    guard entry.valid(ids) else { return }
    if let index = entries.firstIndex(where: { $0.id == entry.id }) {
      entries[index] = entry
    } else {
      entries.insert(entry, at: 0)
    }
  }
  func reuse() -> Ledger {
    Ledger(name: name + " copy", kind: kind, people: people, budget: budget, guests: guests)
  }
  static func samples() -> [Ledger] {
    let group = Member.sample + [Member(id: 2, name: "Guest")]
    return [
      Ledger(
        name: "Weekend away", kind: .travel, people: group, budget: 120000,
        entries: [
          Entry(
            name: "Train", payer: 0, amount: 15000, currency: "EUR", exchange: 11000,
            weights: [0: 100, 1: 100, 2: 100]),
          Entry(
            name: "Dinner", payer: 2, amount: 9800, treat: 2000, weights: [0: 100, 1: 100, 2: 100]),
        ]),
      Ledger(
        name: "Wedding", kind: .wedding, people: Member.sample, budget: 2_000_000, guests: 80,
        entries: [
          Entry(name: "Venue deposit", payer: 1, amount: 200000, weights: [0: 100, 1: 100]),
          Entry(
            name: "Catering", kind: .estimate, payer: 0, amount: 840000, weights: [0: 100, 1: 100]),
          Entry(
            name: "Flowers", kind: .estimate, payer: 0, amount: 75000, weights: [0: 100, 1: 100],
            included: false),
        ]),
      Ledger(
        name: "Family gathering", kind: .family, people: group, budget: 50000,
        entries: [
          Entry(
            name: "Lunch", payer: 0, amount: 16000, treat: 1000, weights: [0: 100, 1: 100, 2: 50]),
          Entry(name: "Paid back", kind: .transfer, payer: 1, recipient: 0, amount: 2500),
        ]),
    ]
  }
}
