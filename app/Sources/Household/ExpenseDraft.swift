// SPDX-License-Identifier: MPL-2.0
import Foundation

// What "Split an expense" collects before anything is saved. People are identified
// by who they are, not by number, so an event guest works like anyone else.
struct ExpenseDraft {
  enum Mode: String, CaseIterable, Identifiable {
    case equal = "Equal"
    case amounts = "Amounts"
    case percent = "Percent"
    case shares = "Shares"
    var id: String { rawValue }
  }

  var id = UUID()
  var name = ""
  var amount = 0
  var currency = "USD" { didSet { if fromBank { currency = oldValue } } }
  var rate = 10000
  var date: Date { didSet { if fromBank { date = oldValue } } }
  var due: Date
  var payer: UUID { didSet { if fromBank { payer = oldValue } } }
  var card: Card
  var people: Set<UUID>
  var mode = Mode.equal
  // Cents, hundredths of a percent, or whole shares, depending on the mode.
  var values = [UUID: Int]()
  var event: UUID?
  var note = ""
  // The bank's own copy of a purchase paid from linked checking.
  var bankEntry: String?
  // A planned event cost that this expense takes the place of.
  var planned: UUID?
  // Names typed into the form. They join your people when the expense is saved.
  var added = [TabPerson]()
  private(set) var original: Charge?
  private(set) var existing = false
  // It started from something the bank has, so who paid, how, how much and when are settled.
  // Changing any of them would let go of the bank's copy and count the money twice.
  private(set) var fromBank = false
  let you: UUID

  init(_ plan: Plan, with person: UUID? = nil, event: Ledger? = nil) {
    you = plan.members[0].sharingID
    payer = you
    card = plan.usualSource
    date = plan.today
    due = Self.usualDue(plan, card: plan.usualSource, date: plan.today)
    self.event = event?.id
    let others = plan.members.dropFirst().map(\.sharingID)
    people = [you]
    if let event {
      people = Set(event.people.map(\.sharingID))
    } else if let person {
      people.insert(person)
    } else if others.count == 1 {
      people.formUnion(others)
    } else if let last = Self.recentGroup(plan) {
      people.formUnion(last)
    } else {
      people.formUnion(others)
    }
  }

  // Start with whoever shared the last bill. A household of four may only split
  // most things two ways.
  private static func recentGroup(_ plan: Plan) -> Set<UUID>? {
    let charge = plan.charges.first { $0.owed != 0 && $0.reversalOf == nil }
    let bill = plan.expenses.first
    var ids = Set<Int>()
    if let bill, bill.date >= charge?.purchaseDate ?? .distantPast {
      ids = Set(bill.shares.keys).union([bill.payer])
    } else if let charge {
      ids = Set(charge.allocations.filter { $0.value != 0 }.keys)
    }
    ids.remove(Member.owner)
    guard !ids.isEmpty else { return nil }
    return Set(plan.members.filter { ids.contains($0.id) }.map(\.sharingID))
  }

  static func usualDue(_ plan: Plan, card: Card, date: Date) -> Date {
    max(date, plan.isDemo ? day(1, 21) : plan.nextPayment(for: card))
  }

  var foreign: ForeignAmount? {
    currency.uppercased() == "USD"
      ? nil : ForeignAmount(currency: currency.uppercased(), amount: amount, rate: rate)
  }
  var total: Int { foreign?.usd ?? amount }

  // What's still unassigned, in cents of the bill's currency or hundredths of a percent.
  var left: Int {
    let given = people.reduce(0) { $0 + values[$1, default: 0] }
    switch mode {
    case .amounts: return amount - given
    case .percent: return 10_000 - given
    case .equal, .shares: return 0
    }
  }

  func weight(_ person: UUID) -> Int {
    guard people.contains(person) else { return 0 }
    return mode == .equal ? 1 : values[person, default: 0]
  }

  var payerIsYou: Bool { payer == you }

  // Everyone the form can offer, starting with you.
  func roster(_ book: TabBook) -> [TabPerson] {
    var result = [TabPerson(id: you, name: "You", member: Member.owner)]
    func add(_ people: [TabPerson]) {
      for person in people where !result.contains(where: { $0.id == person.id }) {
        result.append(person)
      }
    }
    add(book.people)
    if let ledger = book.ledgers.first(where: { $0.id == event }) {
      add(ledger.people.map { book.person($0.sharingID) ?? TabPerson(id: $0.sharingID, name: $0.name) })
    }
    add(added)
    add(people.union([payer]).compactMap(book.person))
    return result
  }

  // One plain sentence about what saving will do.
  func sentence(_ book: TabBook) -> String {
    let roster = roster(book)
    func called(_ id: UUID) -> String { roster.first { $0.id == id }?.name ?? "Someone" }
    switch problem {
    case .amount: return "Enter the amount."
    case .currency: return "Enter a three-letter currency code and its value in dollars."
    case .people: return "Choose who shares this."
    case .shares: return "Give at least one person a share."
    case .nobody:
      return payerIsYou
        ? "Choose someone to share this with."
        : "You’re not part of this bill, so nothing changes between you and \(called(payer))."
    case .left:
      let size = abs(left)
      let text =
        mode == .percent
        ? String(format: size % 100 == 0 ? "%.0f%%" : "%.2f%%", Double(size) / 100)
        : foreign.map { "\($0.currency) " + String(format: "%.2f", Double(size) / 100) } ?? size.usd
      return left > 0 ? "\(text) left to assign" : "\(text) too much assigned"
    case .name, nil: break
    }
    let shares = shares(book.plan)
    if !payerIsYou {
      let mine = shares[you] ?? 0
      return mine > 0
        ? "You owe \(called(payer)) \(mine.usd)."
        : "The others settle this one. You don’t owe anything."
    }
    let owing = roster.filter { $0.id != you && (shares[$0.id] ?? 0) > 0 }
    guard let first = owing.first else { return "Your own cost. Nobody owes you for it." }
    let amounts = Set(owing.map { shares[$0.id]! })
    if owing.count == 1 { return "\(first.name) owes you \(shares[first.id]!.usd)." }
    if amounts.count == 1 {
      return "\(owing.map(\.name).formatted(.list(type: .and))) each owe you \(amounts.first!.usd)."
    }
    return owing.map { "\($0.name) owes you \(shares[$0.id]!.usd)" }
      .formatted(.list(type: .and)) + "."
  }

  // The same bill entered twice is the usual way a tab goes wrong. Banks date a purchase
  // days apart from when you remember it, so look two weeks each way. Nearest first.
  struct Twin: Equatable {
    let name: String
    let date: Date
    // A purchase that isn't shared yet, so it can be split instead.
    var charge: Charge?
  }

  func twin(_ plan: Plan) -> Twin? {
    guard !existing, original == nil, total > 0 else { return nil }
    func apart(_ other: Date) -> Int {
      abs(
        cal.dateComponents(
          [.day], from: cal.startOfDay(for: other), to: cal.startOfDay(for: date)
        ).day ?? .max)
    }
    if payerIsYou {
      return plan.charges.filter {
        $0.amount == total && apart($0.purchaseDate) <= 14 && !plan.hasRefund($0)
      }.min { apart($0.purchaseDate) < apart($1.purchaseDate) }.map {
        Twin(name: $0.name, date: $0.purchaseDate, charge: plan.canSplit($0) ? $0 : nil)
      }
    }
    let member = plan.members.first { $0.sharingID == payer }?.id
    return plan.expenses.filter {
      $0.amount == total && $0.payer == member && apart($0.date) <= 14
    }.min { apart($0.date) < apart($1.date) }.map { Twin(name: $0.name, date: $0.date) }
  }

  func duplicate(_ plan: Plan) -> String? { twin(plan)?.name }

  // Nothing typed or chosen yet.
  var isBlank: Bool {
    !existing && original == nil && bankEntry == nil && amount == 0 && name.isEmpty && payerIsYou
  }

  // The bank lists dollars, so an entry you chose before switching isn't this one.
  private var switched: Bool {
    foreign != nil && original?.foreign == nil && bankEntry != ""
  }

  // The bank entry you matched, when this no longer fits it. Saved like this, both count.
  func unmatched(_ plan: Plan) -> BankTransaction? {
    guard let record = bankEntry.flatMap({ plan.feed.records[$0] }), record.status == .checking
    else { return nil }
    let fits = payerIsYou && card == .checking && !switched && plan.keepsBankEntry(purchase)
    return fits ? nil : record.transaction
  }

  enum Problem: Equatable { case amount, currency, people, left, shares, name, nobody }
  var problem: Problem? {
    if !Limits.entry.contains(amount) { return .amount }
    if foreign?.valid == false || !Limits.entry.contains(total) { return .currency }
    if people.isEmpty { return .people }
    if left != 0 { return .left }
    if !people.contains(where: { weight($0) > 0 }) { return .shares }
    let sharing = people.filter { weight($0) > 0 }
    // Outside an event, a bill has to change something between you and someone else.
    if event == nil && (payerIsYou ? sharing == [you] : !sharing.contains(you)) { return .nobody }
    if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .name }
    return nil
  }

  // Split the unassigned part between people with nothing yet, or everyone.
  mutating func assignRest() {
    guard left != 0 else { return }
    let blank = people.filter { values[$0, default: 0] == 0 }
    let targets = (blank.isEmpty ? people : blank).sorted { $0.uuidString < $1.uuidString }
    let parts = apportion(
      left, weights: Dictionary(uniqueKeysWithValues: targets.indices.map { ($0, 1) }))
    for (i, person) in targets.enumerated() {
      values[person] = max(0, values[person, default: 0] + parts[i, default: 0])
    }
  }

  // Keep the same split when switching between ways of typing it.
  mutating func change(to next: Mode) {
    guard next != mode else { return }
    let ids = people.sorted { $0.uuidString < $1.uuidString }
    let current = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($0, weight($1)) })
    let even = Dictionary(uniqueKeysWithValues: ids.indices.map { ($0, 1) })
    let weights = left == 0 && current.values.contains { $0 > 0 } ? current : even
    switch next {
    case .equal: values = [:]
    case .shares: values = Dictionary(uniqueKeysWithValues: ids.map { ($0, 1) })
    case .amounts, .percent:
      let parts = apportion(next == .amounts ? amount : 10_000, weights: weights)
      values = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($1, parts[$0] ?? 0) })
    }
    mode = next
  }

  mutating func splitEqually() {
    people.insert(you)
    if !payerIsYou { people.insert(payer) }
    mode = .equal
    values = [:]
  }
  // You paid for them, or they paid for you.
  mutating func theyOweAll() {
    payer = you
    people.remove(you)
    mode = .equal
    values = [:]
  }
  mutating func youOweAll(_ person: UUID) {
    guard !fromBank else { return }
    if payerIsYou { payer = person }
    people = [you]
    mode = .equal
    values = [:]
  }
  enum Quick: Equatable { case equal, they, you, other }
  var quick: Quick {
    guard mode == .equal else { return .other }
    if payerIsYou && !people.isEmpty && !people.contains(you) { return .they }
    if !payerIsYou && people == [you] { return .you }
    return people.contains(you) && (payerIsYou || people.contains(payer)) && people.count > 1
      ? .equal : .other
  }

  // New people get the next numbers in this order, and `shares` counts on it: the
  // number decides who pays the last cent.
  private var order: [UUID] { people.sorted { $0.uuidString < $1.uuidString } }

  func save(to plan: inout Plan, _ ledgers: inout [Ledger]) {
    guard problem == nil || problem == .name else { return }
    let known = TabBook(plan, ledgers)
    func number(_ person: UUID) -> Int {
      plan.join(
        person,
        name: added.first { $0.id == person }?.name ?? known.person(person)?.name
          ?? eventName(person, ledgers))
    }
    let weights = Amounts(
      uniqueKeysWithValues: order.map { (number($0), weight($0)) }.filter { $0.1 > 0 })
    let from = number(payer)
    let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
    if payerIsYou {
      var charge = original ?? plan.newCharge(on: card, id: id)
      charge.name = title
      charge.amount = total
      charge.card = card
      charge.overrideShare = Split(
        people: Set(weights.keys), custom: mode == .equal ? nil : weights)
      charge.purchaseDate = date
      charge.dueDate = max(date, due)
      charge.event = event
      charge.note = Limits.note(note)
      charge.foreign = foreign
      charge.bankEntry = switched ? nil : bankEntry
      plan.expenses.removeAll { $0.id == id }
      plan.record(charge)
    } else {
      let bill = SharedExpense(
        id: id, date: date, name: title, payer: from, amount: total,
        shares: apportion(total, weights: weights), due: max(date, due), event: event,
        note: Limits.note(note), foreign: foreign)
      if original != nil { plan.removeActivity(id) }
      if let i = plan.expenses.firstIndex(where: { $0.id == id }) {
        plan.expenses[i] = bill
      } else {
        plan.expenses.insert(bill, at: 0)
      }
    }
    if let i = ledgers.firstIndex(where: { $0.id == event }) {
      // Everyone on the bill belongs to the event it's part of.
      for member in plan.members
      where (weights[member.id] != nil || member.id == from)
        && !ledgers[i].people.contains(where: { $0.sharingID == member.sharingID })
      {
        ledgers[i].join(member)
      }
      if let planned { ledgers[i].entries.removeAll { $0.id == planned } }
    }
  }

  private func eventName(_ person: UUID, _ ledgers: [Ledger]) -> String {
    ledgers.lazy.flatMap(\.people).first { $0.sharingID == person }?.name ?? "Guest"
  }

  // Enough of the purchase to look for its bank entry before it's saved.
  var purchase: Charge {
    var charge =
      original ?? Charge(name: name, amount: total, card: card)
    charge.id = id
    charge.name = name
    charge.amount = total
    charge.card = card
    charge.purchaseDate = date
    charge.bankEntry = bankEntry
    return charge
  }

  // The bill's exact shares once saved, by person.
  func shares(_ plan: Plan) -> [UUID: Int] {
    var ids = Dictionary(uniqueKeysWithValues: plan.members.map { ($0.sharingID, $0.id) })
    var last = ids.values.max() ?? 0
    for person in order where ids[person] == nil {
      last += 1
      ids[person] = last
    }
    let weights = Amounts(uniqueKeysWithValues: order.map { (ids[$0]!, weight($0)) })
    let parts = apportion(total, weights: weights)
    return Dictionary(
      uniqueKeysWithValues: order.compactMap { person in
        parts[ids[person]!].map { (person, $0) }
      })
  }

  // MARK: Splitting what the bank already has

  // A purchase nobody shares yet. Saving shares that purchase, so nothing is added twice.
  init(_ plan: Plan, splitting charge: Charge, with person: UUID? = nil) {
    self.init(plan, with: person)
    original = charge
    id = charge.id
    name = charge.name
    amount = charge.amount
    card = charge.card
    date = charge.purchaseDate
    due = max(charge.purchaseDate, Self.usualDue(plan, card: charge.card, date: charge.purchaseDate))
    event = charge.event
    note = charge.note ?? ""
    bankEntry = charge.bankEntry
    fromBank = charge.source != nil || charge.bankEntry?.isEmpty == false
  }

  // A checking entry that isn't listed as a purchase yet.
  init(_ plan: Plan, splitting row: BankTransaction, with person: UUID? = nil) {
    self.init(plan, with: person)
    name = row.purchaseName
    amount = -row.amount
    card = .checking
    date = min(plan.today, cal.startOfDay(for: row.date))
    due = Self.usualDue(plan, card: .checking, date: date)
    bankEntry = row.id
    fromBank = true
  }

  // Start over from something the bank has, keeping who it's split with and what it's for.
  func replaced(by next: ExpenseDraft) -> ExpenseDraft {
    var next = next
    next.people = people
    next.added = added
    next.event = event
    next.planned = planned
    return next
  }

  // MARK: Editing

  init(_ plan: Plan, editing charge: Charge) {
    self.init(plan)
    original = charge
    existing = true
    id = charge.id
    name = charge.name
    card = charge.card
    date = charge.purchaseDate
    due = charge.dueDate
    event = charge.event
    note = charge.note ?? ""
    bankEntry = charge.bankEntry
    if charge.foreign?.usd == charge.amount { restore(charge.foreign) }
    if currency == "USD" { amount = charge.amount }
    if let percents = charge.overrideShare?.percents, charge.amount != 10_000 {
      load(percents, plan.members, as: .percent)
    } else {
      load(charge.allocations, plan.members, as: .amounts)
    }
    fromBank = charge.source != nil
  }

  init(_ plan: Plan, editing bill: SharedExpense) {
    self.init(plan)
    existing = true
    id = bill.id
    name = bill.name
    payer = plan.members.first { $0.id == bill.payer }?.sharingID ?? you
    date = bill.date
    due = bill.due ?? bill.date
    event = bill.event
    note = bill.note ?? ""
    if bill.foreign?.usd == bill.amount { restore(bill.foreign) }
    if currency == "USD" { amount = bill.amount }
    load(bill.shares, plan.members, as: .amounts)
  }

  // Record a planned event cost now that it has been paid.
  init(_ plan: Plan, paying entry: Entry, in ledger: Ledger) {
    self.init(plan, event: ledger)
    planned = entry.id
    name = entry.name
    if entry.currency.uppercased() != "USD" {
      restore(
        ForeignAmount(
          currency: entry.currency.uppercased(), amount: entry.amount, rate: entry.exchange))
    }
    amount = entry.amount
    payer = ledger.people.first { $0.id == entry.payer }?.sharingID ?? you
    // Split it again in its own currency, because a few cents can't show it was even.
    let treat = min(entry.treat, amount)
    var shares = apportion(amount - treat, weights: entry.weights)
    if treat > 0 { shares[entry.payer, default: 0] += treat }
    load(shares, ledger.people, as: .amounts)
  }

  private mutating func restore(_ foreign: ForeignAmount?) {
    guard let foreign else { return }
    currency = foreign.currency
    rate = foreign.rate
    amount = foreign.amount
  }

  // Everyone on the bill stays on it, even when it was too small to give them a cent.
  // Look for an even split before converting, because rounding would hide it.
  private mutating func load(_ shares: Amounts, _ people: [Member], as kind: Mode) {
    let ids = Dictionary(uniqueKeysWithValues: people.map { ($0.id, $0.sharingID) })
    self.people = Set(shares.keys.compactMap { ids[$0] })
    let even = apportion(shares.values.reduce(0, +), weights: shares.mapValues { _ in 1 })
    if kind == .amounts && shares == even { return }
    let parts = kind == .percent ? shares : apportion(amount, weights: shares)
    values = Dictionary(
      uniqueKeysWithValues: shares.keys.compactMap { id in ids[id].map { ($0, parts[id] ?? 0) } })
    mode = kind
  }
}

extension Ledger {
  // Add someone to an event under their own identity, with a name nobody else has.
  mutating func join(_ person: Member) {
    guard !people.contains(where: { $0.sharingID == person.sharingID }) else { return }
    let taken = Set(people.map(\.plainName))
    let name =
      ([person.name] + (2...600).map { "\(person.name) \($0)" }).first {
        !taken.contains(Member.plain($0))
      } ?? person.name
    people.append(
      Member(id: (people.map(\.id).max() ?? 0) + 1, name: name, sharingID: person.sharingID))
  }
}

extension Plan {
  // A purchase that can still be shared with someone without typing it again.
  func canSplit(_ charge: Charge) -> Bool {
    charge.amount > 0 && charge.owed == 0 && charge.event == nil && charge.items.isEmpty
      && charge.reversalOf == nil && !hasRefund(charge) && charge.id != meal
  }

  // What the bank brought in lately that you might want to share, newest first.
  struct Splittable: Identifiable {
    let id: String
    let name: String
    let amount: Int
    let date: Date
    var charge: Charge?
    var row: BankTransaction?
  }

  func splittable(_ limit: Int) -> [Splittable] {
    let since = today.plus(-30)
    var found = charges.filter { $0.source != nil && $0.purchaseDate >= since && canSplit($0) }.map {
      Splittable(
        id: $0.id.uuidString, name: $0.name, amount: $0.amount, date: $0.purchaseDate, charge: $0)
    }
    // Bills and card payments aren't things you split at the table. The forecast knows some
    // by their amount alone.
    let explained = paymentStatus.explained
    found += openEntries().filter {
      $0.amount < 0 && !$0.pending && $0.date >= since && !explained.contains($0.id)
        && !paysSchedule($0) && !paysCard($0)
    }.map { Splittable(id: $0.id, name: $0.title, amount: -$0.amount, date: $0.date, row: $0) }
    return Array(found.sorted { ($0.date, $1.id) > ($1.date, $0.id) }.prefix(limit))
  }

  // A purchase you typed and shared opens in the same form that made it. Personal
  // purchases, bank entries, holds, receipts and refunds keep the full purchase editor.
  func canEditAsSplit(_ charge: Charge) -> Bool {
    (charge.owed != 0 || charge.event != nil) && charge.source == nil && charge.items.isEmpty && !charge.pending && charge.amount > 0
      && charge.reversalOf == nil && !hasRefund(charge) && charge.id != meal
      && !feed.records.values.contains { $0.chargeID == charge.id }
  }
}
