// SPDX-License-Identifier: MPL-2.0
import Foundation

// Someone you share costs with. Household members have a number in the plan.
// People you only know from an event don't, until you settle up or split with them.
struct TabPerson: Identifiable, Equatable {
  let id: UUID
  var name: String
  var member: Int?
  // A steady color for the badge.
  var tint: Int { member ?? Int(id.uuid.0) }
}

enum TabScope: Hashable {
  case home
  case event(UUID)
}

// One line of a person's history. Effect and running are what they owe you.
struct TabRow: Identifiable, Equatable {
  enum Source: Equatable {
    case opening
    case charge(UUID)
    case expense(UUID)
    case entry(UUID, UUID)
    case payment(UUID)
    case evened(UUID)
  }
  enum Paid: Equatable { case you, them, none }
  let source: Source
  var date: Date
  var name: String
  var total: Int
  var paid: Paid
  var effect: Int
  var scope: TabScope = .home
  var event: String?
  var pending = false
  var note: String?
  var running = 0
  var id: String { "\(source)" }
  var isPayment: Bool {
    if case .payment = source { return true }
    return false
  }
}

// Everything between you and each person: purchases, bills they paid, payments
// and events. Each item lives in one place and is counted once.
struct TabBook {
  let plan: Plan
  let ledgers: [Ledger]

  // What is open in one place. An event can hold purchases from the plan and its
  // own entries, and a payment has to know which of the two it covered.
  struct Part: Equatable {
    let scope: TabScope
    var plan = 0
    var entries = 0
    var total: Int { plan + entries }
  }

  init(_ plan: Plan, _ ledgers: [Ledger]) {
    self.plan = plan
    self.ledgers = ledgers
  }

  private var me: UUID { plan.members[0].sharingID }
  private var eventIDs: Set<UUID> { Set(ledgers.map(\.id)) }

  // Identity decides who is who. The numbers inside an event are its own.
  func number(of person: UUID, in ledger: Ledger) -> Int? {
    ledger.people.first { $0.sharingID == person }?.id
  }
  func you(in ledger: Ledger) -> Int? { number(of: me, in: ledger) }
  // An event restored from an older backup can't tell which person is you.
  var unlinked: [Ledger] { ledgers.filter { you(in: $0) == nil } }

  // Your people, then anyone from an event who still has something open.
  var people: [TabPerson] {
    let known = plan.members.dropFirst().map {
      TabPerson(id: $0.sharingID, name: $0.name, member: $0.id)
    }
    return known + guests.filter { balance($0) != 0 }
  }
  var guests: [TabPerson] {
    var seen = Set(plan.members.map(\.sharingID))
    var result = [TabPerson]()
    for ledger in ledgers where you(in: ledger) != nil {
      for person in ledger.people where seen.insert(person.sharingID).inserted {
        result.append(TabPerson(id: person.sharingID, name: person.name))
      }
    }
    return result
  }
  func person(_ id: UUID) -> TabPerson? {
    if let member = plan.members.dropFirst().first(where: { $0.sharingID == id }) {
      return TabPerson(id: id, name: member.name, member: member.id)
    }
    return guests.first { $0.id == id }
  }

  private func scope(_ event: UUID?) -> TabScope {
    event.flatMap { eventIDs.contains($0) ? TabScope.event($0) : nil } ?? .home
  }

  // Home first, then each event, so a partial payment covers Home before events.
  func parts(_ person: TabPerson) -> [Part] {
    var home = Part(scope: .home)
    var events = ledgers.map { Part(scope: .event($0.id)) }
    func add(_ amount: Int, to event: UUID?) {
      if let i = ledgers.firstIndex(where: { $0.id == event }) {
        events[i].plan += amount
      } else {
        home.plan += amount
      }
    }
    if let member = person.member {
      home.plan += plan.openingTab(for: member)
      for charge in plan.charges { add(charge.allocations[member] ?? 0, to: charge.event) }
      for bill in plan.expenses where bill.payer == member { add(-bill.mine, to: bill.event) }
      for payment in plan.settlements where payment.member == member {
        home.plan -= payment.home
        for (event, amount) in payment.events ?? [:] { add(-amount, to: event) }
        for (event, amount) in payment.entries ?? [:] {
          if let i = ledgers.firstIndex(where: { $0.id == event }) { events[i].entries -= amount }
        }
      }
    }
    for (i, ledger) in ledgers.enumerated() {
      guard let mine = you(in: ledger), let theirs = number(of: person.id, in: ledger) else {
        continue
      }
      events[i].entries += ledger.owed(to: mine, by: theirs)
      if settled(ledger) { events[i].entries -= events[i].total }
    }
    return [home] + events
  }

  func balance(_ person: TabPerson) -> Int { parts(person).reduce(0) { $0 + $1.total } }

  // Even overall, but only because one place cancels another. Until that is recorded,
  // the forecast still expects the purchases on their due dates.
  func offsets(_ person: TabPerson) -> Bool {
    let parts = parts(person)
    return parts.reduce(0) { $0 + $1.total } == 0
      && parts.contains { $0.plan != 0 || $0.entries != 0 }
  }

  var totals: (owed: Int, owing: Int) {
    people.reduce(into: (0, 0)) {
      let amount = balance($1)
      if amount > 0 { $0.0 += amount } else { $0.1 -= amount }
    }
  }

  // A group can settle by passing money through each other. When everyone in an
  // event is even, nobody owes anybody there, whoever paid whom.
  private func settled(_ ledger: Ledger) -> Bool {
    !ledger.entries.isEmpty && view(ledger).balances.values.allSatisfy { $0 == 0 }
  }

  // The event as people see it: its own entries plus purchases and payments that
  // carry its label. Nothing here is saved back.
  func view(_ ledger: Ledger) -> Ledger {
    var result = ledger
    func number(_ member: Int) -> Int {
      let known = plan.members.first { $0.id == member }
      if let known, let id = result.people.first(where: { $0.sharingID == known.sharingID })?.id {
        return id
      }
      let id = (result.people.map(\.id).max() ?? 0) + 1
      result.people.append(
        Member(id: id, name: known?.name ?? "Someone", sharingID: known?.sharingID ?? UUID()))
      return id
    }
    for i in result.people.indices {
      if let known = plan.members.first(where: { $0.sharingID == result.people[i].sharingID }) {
        result.people[i].name = known.id == Member.owner ? "You" : known.name
      }
    }
    var added = [Entry]()
    for charge in plan.charges where charge.event == ledger.id {
      let shares = Dictionary(
        charge.allocations.map { (number($0.key), $0.value) }, uniquingKeysWith: +)
      added.append(
        Entry(
          id: charge.id, date: charge.purchaseDate, name: charge.name,
          kind: charge.amount < 0 ? .refund : .charge, payer: number(Member.owner),
          amount: abs(charge.amount), exact: shares))
    }
    for bill in plan.expenses where bill.event == ledger.id {
      added.append(
        Entry(
          id: bill.id, date: bill.date, name: bill.name, payer: number(bill.payer),
          amount: bill.amount,
          exact: Dictionary(bill.shares.map { (number($0.key), $0.value) }, uniquingKeysWith: +)))
    }
    for payment in plan.settlements {
      let amount =
        (payment.events?[ledger.id] ?? 0) + (payment.entries?[ledger.id] ?? 0)
      guard amount != 0 else { continue }
      let you = number(Member.owner)
      let them = number(payment.member)
      added.append(
        Entry(
          id: payment.id, date: payment.date, name: "Payment", kind: .transfer,
          payer: amount > 0 ? them : you, recipient: amount > 0 ? you : them, amount: abs(amount)))
    }
    result.entries = (added + result.entries).sorted { $0.date > $1.date }
    return result
  }

  // Your position in an event. Positive means the group owes you.
  func position(_ ledger: Ledger) -> Int? {
    guard let mine = you(in: ledger) else { return nil }
    return view(ledger).balances[mine] ?? 0
  }

  // The next date that matches the direction of the whole balance. A date for money
  // coming to you makes no sense beside "You owe".
  func nextDue(_ person: TabPerson) -> Receivable? {
    guard let member = person.member else { return nil }
    let net = balance(person).signum()
    return plan.receivables.first { $0.member == member && $0.amount.signum() == net }
  }

  // Oldest first, with a running balance. A filter restarts the balance for that place.
  func rows(_ person: TabPerson, in filter: TabScope? = nil) -> [TabRow] {
    var rows = [TabRow]()
    let names = Dictionary(ledgers.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
    func add(_ row: TabRow, event: UUID?) {
      guard row.effect != 0 else { return }
      var row = row
      row.scope = scope(event)
      row.event = event.flatMap { names[$0] }
      if filter == nil || filter == row.scope { rows.append(row) }
    }
    if let member = person.member {
      let opening = plan.openingTab(for: member)
      add(
        TabRow(
          source: .opening, date: plan.isDemo ? snapshot : plan.periodStart, name: "Earlier balance",
          total: opening, paid: .none, effect: opening), event: nil)
      for charge in plan.charges.reversed() {
        add(
          TabRow(
            source: .charge(charge.id), date: charge.purchaseDate, name: charge.name,
            total: charge.amount, paid: .you, effect: charge.allocations[member] ?? 0,
            pending: charge.pending, note: charge.note), event: charge.event)
      }
      for bill in plan.expenses.reversed() where bill.payer == member {
        add(
          TabRow(
            source: .expense(bill.id), date: bill.date, name: bill.name, total: bill.amount,
            paid: .them, effect: -bill.mine, note: bill.note), event: bill.event)
      }
    }
    for ledger in ledgers {
      guard let mine = you(in: ledger), let theirs = number(of: person.id, in: ledger) else {
        continue
      }
      for entry in ledger.entries.reversed() {
        add(
          TabRow(
            source: .entry(ledger.id, entry.id), date: entry.date, name: entry.name,
            total: entry.total, paid: entry.payer == mine ? .you : .them,
            effect: entry.effect(on: theirs, with: mine)), event: ledger.id)
      }
    }
    if let member = person.member {
      for payment in plan.settlements where payment.member == member {
        // Leave out the part that covered an event you've since deleted.
        var places = [TabScope: Int]()
        places[.home] = payment.home
        for (event, amount) in payment.events ?? [:] { places[scope(event), default: 0] += amount }
        for (event, amount) in payment.entries ?? [:] where eventIDs.contains(event) {
          places[.event(event), default: 0] += amount
        }
        let used = places.filter { $0.value != 0 }
        let amount = filter.map { used[$0] ?? 0 } ?? used.values.reduce(0, +)
        guard amount != 0 || (payment.amount == 0 && filter == nil) else { continue }
        let only = used.count == 1 ? used.keys.first! : .home
        var row = TabRow(
          source: .payment(payment.id), date: payment.date,
          name: payment.amount == 0
            ? "Evened out" : payment.amount > 0 ? "\(person.name) paid you" : "You paid \(person.name)",
          total: abs(payment.amount), paid: payment.amount > 0 ? .them : .you, effect: -amount,
          scope: only, note: payment.note)
        if case .event(let id) = only { row.event = names[id] }
        rows.append(row)
      }
    }
    func order(_ row: TabRow) -> Int {
      switch row.source {
      case .opening: 0
      case .payment: 2
      case .evened: 3
      default: 1
      }
    }
    for ledger in ledgers
    where you(in: ledger) != nil && settled(ledger)
      && (filter == nil || filter == .event(ledger.id))
    {
      // The rest of the group evened this out between them.
      let shown = rowsTotal(person, ledger)
      guard shown != 0 else { continue }
      rows.append(
        TabRow(
          source: .evened(ledger.id), date: ledger.entries.map(\.date).max() ?? plan.today,
          name: "\(ledger.name) is settled for everyone", total: 0, paid: .none, effect: -shown,
          scope: .event(ledger.id), event: ledger.name))
    }
    rows = rows.enumerated().sorted {
      (cal.startOfDay(for: $0.element.date), order($0.element), $0.offset)
        < (cal.startOfDay(for: $1.element.date), order($1.element), $1.offset)
    }.map(\.element)
    var running = 0
    for i in rows.indices {
      running += rows[i].effect
      rows[i].running = running
    }
    return rows
  }

  // What stands between you two in one event before treating it as settled.
  private func rowsTotal(_ person: TabPerson, _ ledger: Ledger) -> Int {
    let view = view(ledger)
    guard let mine = you(in: view), let theirs = number(of: person.id, in: view) else { return 0 }
    return view.owed(to: mine, by: theirs)
  }

  // Divide a payment between Home and events. Paying in full clears every place,
  // even when one of them runs the other way. A smaller amount covers Home first.
  func cover(_ amount: Int, with person: TabPerson, in only: TabScope? = nil) -> (
    events: [UUID: Int], entries: [UUID: Int]
  ) {
    let open = parts(person).filter { only == nil || $0.scope == only }
    let balance = open.reduce(0) { $0 + $1.total }
    var events = [UUID: Int]()
    var entries = [UUID: Int]()
    let full = amount.signum() == balance.signum() && abs(amount) >= abs(balance)
    var left = amount
    for part in open {
      func use(_ value: Int) -> Int {
        if full { return value }
        guard value.signum() == left.signum() else { return 0 }
        return min(abs(value), abs(left)) * left.signum()
      }
      let plan = use(part.plan)
      left -= plan
      let own = use(part.entries)
      left -= own
      if case .event(let id) = part.scope {
        if plan != 0 { events[id] = plan }
        if own != 0 { entries[id] = own }
      }
    }
    // Anything extra becomes a credit where the payment was made.
    if left != 0, case .event(let id)? = only { events[id, default: 0] += left }
    return (events, entries)
  }

  // A message the other person can check line by line. Purchase names and totals
  // only: never the card you used, your notes or anyone else's share.
  func summary(_ person: TabPerson) -> String {
    let all = rows(person)
    let balance = all.last?.running ?? 0
    guard balance != 0 else { return "Hi \(person.name), we’re settled up." }
    // Start after the last time you were even.
    let start = all.lastIndex { $0.running == 0 }.map { $0 + 1 } ?? 0
    let recent = Array(all[start...])
    let shown = recent.suffix(25)
    var lines = [
      "Hi \(person.name), "
        + (balance > 0 ? "you owe \(balance.usd)." : "I owe you \((-balance).usd).")
    ]
    let earlier = recent.dropLast(shown.count).filter { !$0.isPayment }.reduce(0) { $0 + $1.effect }
    if earlier != 0 { lines.append("Earlier items: \(earlier.usd).") }
    for row in shown where !row.isPayment {
      let label =
        "\(row.name), \(row.date.brief)" + (row.event.map { " (\($0))" } ?? "")
        + (row.pending ? ", not final yet" : "")
      switch (row.source, row.paid) {
      case (.opening, _): lines.append("Earlier balance: \(row.effect.usd).")
      case (.evened, _): lines.append("\(row.name).")
      case (_, .you) where row.effect > 0:
        lines.append("\(label): your share \(row.effect.usd) of \(row.total.usd).")
      case (_, .you): lines.append("\(label): \((-row.effect).usd) back to you.")
      case (_, .them) where row.effect < 0:
        lines.append("\(label): my share \((-row.effect).usd) of \(row.total.usd). You paid.")
      default: lines.append("\(label): \(row.effect.usd) back to me.")
      }
    }
    let payments = recent.filter(\.isPayment)
    let received = -payments.filter { $0.effect < 0 }.reduce(0) { $0 + $1.effect }
    let sent = payments.filter { $0.effect > 0 }.reduce(0) { $0 + $1.effect }
    if balance > 0 || received > 0 { lines.append("Paid so far: \(received.usd).") }
    if sent > 0 { lines.append("I’ve paid you \(sent.usd).") }
    return lines.joined(separator: "\n")
  }
}
