// SPDX-License-Identifier: MPL-2.0
import Foundation

// Someone you share costs with. Household members have a number in the plan.
// People you only know from an event don't, until you settle up or split with them.
struct TabPerson: Identifiable, Equatable {
  let id: UUID
  var name: String
  var member: Int?
  // Chosen by the book, so it stays the same between launches.
  var color: Int?
  var tint: Int { color ?? member ?? Int(id.uuid.0) }
  // Say the direction in words everywhere a balance appears.
  func standing(_ balance: Int) -> String {
    balance == 0 ? "Settled up" : balance > 0 ? "Owes you \(balance.usd)" : "You owe \((-balance).usd)"
  }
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
  // Amounts that cancel out are neither a cost nor money someone paid.
  enum Kind { case cost, payment, evened }
  enum Paid: Equatable { case you, them, none }
  let source: Source
  var kind = Kind.cost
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
}

// Everything between you and each person: purchases, bills they paid, payments
// and events. Each item lives in one place and is counted once. One book answers
// for a whole page, so it works out each part once and remembers it.
final class TabBook {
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

  private lazy var me = plan.members[0].sharingID
  private lazy var allocations = plan.charges.map(\.allocations)
  private lazy var receivables = plan.receivables
  private lazy var events = Dictionary(
    ledgers.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
  // Home, then each event in order.
  private lazy var places = [Part(scope: .home)] + ledgers.map { Part(scope: .event($0.id)) }

  // Identity decides who is who. The numbers inside an event are its own.
  func number(of person: UUID, in ledger: Ledger) -> Int? {
    ledger.people.first { $0.sharingID == person }?.id
  }
  func you(in ledger: Ledger) -> Int? { number(of: me, in: ledger) }
  // An event restored from an older backup can't tell which person is you.
  var unlinked: [Ledger] { ledgers.filter { you(in: $0) == nil } }

  // Your people, then anyone from an event who still has something open.
  private(set) lazy var people = everyone.filter { $0.member != nil || balance($0) != 0 }
  private lazy var everyone =
    plan.members.dropFirst().map { TabPerson(id: $0.sharingID, name: $0.name, member: $0.id) }
    + guests
  private(set) lazy var guests: [TabPerson] = {
    var seen = Set(plan.members.map(\.sharingID))
    // A guest takes a badge color nobody has, in the order they joined. With all six
    // taken, the name picks one. A random id must not, or it changes on every launch.
    var used = Set(plan.members.map { $0.id % 6 })
    var result = [TabPerson]()
    for ledger in ledgers where you(in: ledger) != nil {
      for person in ledger.people where seen.insert(person.sharingID).inserted {
        let color =
          (0..<6).first { !used.contains($0) }
          ?? person.name.unicodeScalars.reduce(0) { $0 + Int($1.value) } % 6
        used.insert(color)
        result.append(TabPerson(id: person.sharingID, name: person.name, color: color))
      }
    }
    return result
  }()
  func person(_ id: UUID) -> TabPerson? { everyone.first { $0.id == id } }
  // Look here before adding a name, so nobody ends up on two tabs.
  func person(named name: String) -> TabPerson? {
    let name = Member.plain(name)
    return everyone.first { Member.plain($0.name) == name }
  }

  private lazy var evened = ledgers.map(\.evened)
  // Every balance comes from here: purchases, bills and payments from the plan, and
  // each event's own entries.
  private lazy var open: [UUID: [Part]] = {
    let ids = Dictionary(uniqueKeysWithValues: plan.members.map { ($0.id, $0.sharingID) })
    var result = [UUID: [Part]]()
    func add(_ cents: Int, to event: UUID?, for member: Int) {
      guard cents != 0, member != Member.owner, let person = ids[member] else { return }
      let place = event.flatMap { events[$0] }.map { $0 + 1 } ?? 0
      result[person, default: places][place].plan += cents
    }
    for member in plan.members.dropFirst() {
      add(plan.openingTab(for: member.id), to: nil, for: member.id)
    }
    for (charge, shares) in zip(plan.charges, allocations) {
      for (member, cents) in shares { add(cents, to: charge.event, for: member) }
    }
    for bill in plan.expenses { add(-bill.mine, to: bill.event, for: bill.payer) }
    for payment in plan.settlements {
      add(-payment.home, to: nil, for: payment.member)
      for (event, cents) in payment.events ?? [:] { add(-cents, to: event, for: payment.member) }
      guard let person = ids[payment.member] else { continue }
      for (event, cents) in payment.entries ?? [:] {
        if let i = events[event] { result[person, default: places][i + 1].entries -= cents }
      }
    }
    for (i, ledger) in ledgers.enumerated() {
      guard let mine = you(in: ledger) else { continue }
      // Only the event's own entries can even out here. A purchase or a bill also
      // counts in your budget, so it stays open until you clear it.
      let owed = Ledger.owed(to: mine, in: ledger.entries.dropLast(evened[i].count))
      for person in ledger.people {
        guard let cents = owed[person.id], cents != 0 else { continue }
        result[person.sharingID, default: places][i + 1].entries += cents
      }
    }
    return result
  }()

  // Home first, then each event, so a partial payment covers Home before events.
  func parts(_ person: TabPerson) -> [Part] { open[person.id] ?? places }
  func part(_ person: TabPerson, in scope: TabScope) -> Part {
    parts(person).first { $0.scope == scope } ?? Part(scope: scope)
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

  // MARK: Events

  // The event as people see it: its own entries plus purchases and payments that
  // carry its label. Nothing here is saved back.
  func view(_ ledger: Ledger) -> Ledger { events[ledger.id].map { views[$0] } ?? ledger }
  private lazy var views = ledgers.map { ledger -> Ledger in
    var result = ledger
    var numbers = [Int: Int]()
    for i in result.people.indices {
      if let known = plan.members.first(where: { $0.sharingID == result.people[i].sharingID }) {
        result.people[i].name = known.id == Member.owner ? "You" : known.name
        numbers[known.id] = result.people[i].id
      }
    }
    func number(_ member: Int) -> Int {
      if let id = numbers[member] { return id }
      let known = plan.members.first { $0.id == member }
      let id = (result.people.map(\.id).max() ?? 0) + 1
      result.people.append(
        Member(id: id, name: known?.name ?? "Someone", sharingID: known?.sharingID ?? UUID()))
      numbers[member] = id
      return id
    }
    var added = [Entry]()
    for (charge, shares) in zip(plan.charges, allocations) where charge.event == ledger.id {
      added.append(
        Entry(
          id: charge.id, date: charge.purchaseDate, name: charge.name,
          kind: charge.amount < 0 ? .refund : .charge, payer: number(Member.owner),
          amount: abs(charge.amount),
          exact: Dictionary(shares.map { (number($0.key), $0.value) }, uniquingKeysWith: +)))
    }
    for bill in plan.expenses where bill.event == ledger.id {
      added.append(
        Entry(
          id: bill.id, date: bill.date, name: bill.name, payer: number(bill.payer),
          amount: bill.amount,
          exact: Dictionary(bill.shares.map { (number($0.key), $0.value) }, uniquingKeysWith: +)))
    }
    // Evening out the group changes nobody's place in it, so it isn't a payment here.
    for payment in plan.settlements where payment.method != .group {
      let amount = payment.covered(in: ledger.id)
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
  private lazy var groupBalances = views.map(\.balances)

  // Your position in an event. Positive means the group owes you.
  func position(_ ledger: Ledger) -> Int? {
    guard let i = events[ledger.id], let mine = you(in: ledger) else { return nil }
    return groupBalances[i][mine] ?? 0
  }
  func isEven(_ ledger: Ledger) -> Bool {
    events[ledger.id].map { groupBalances[$0].values.allSatisfy { $0 == 0 } } ?? true
  }
  // What stands between you and each person in one event. It is the same amount as on
  // that person's page, and together they add up to your position.
  func pairs(_ ledger: Ledger) -> [(person: TabPerson, amount: Int)] {
    guard you(in: ledger) != nil else { return [] }
    return everyone.compactMap { person in
      let amount = part(person, in: .event(ledger.id)).total
      return amount == 0 ? nil : (person, amount)
    }
  }
  // What the others still owe each other.
  func between(_ ledger: Ledger) -> [Entry] {
    let view = view(ledger)
    let pairs = pairs(ledger).compactMap { pair in
      number(of: pair.person.id, in: view).map { ($0, pair.amount) }
    }
    return view.suggestions(besides: Dictionary(uniqueKeysWithValues: pairs), with: you(in: view))
  }

  // The next date that matches the direction of the whole balance. A date for money
  // coming to you makes no sense beside "You owe".
  func nextDue(_ person: TabPerson) -> Receivable? {
    guard let member = person.member else { return nil }
    let net = balance(person).signum()
    return receivables.first { $0.member == member && $0.amount.signum() == net }
  }

  // MARK: History

  // Oldest first, with a running balance. A filter restarts the balance for that place.
  func rows(_ person: TabPerson, in filter: TabScope? = nil) -> [TabRow] {
    var rows = [TabRow]()
    func add(_ row: TabRow, event: UUID? = nil) {
      guard row.effect != 0 else { return }
      var row = row
      if let ledger = event.flatMap({ events[$0] }).map({ ledgers[$0] }) {
        row.scope = .event(ledger.id)
        row.event = ledger.name
      }
      if filter == nil || filter == row.scope { rows.append(row) }
    }
    if let member = person.member {
      let opening = plan.openingTab(for: member)
      add(
        TabRow(
          source: .opening, date: plan.isDemo ? snapshot : plan.periodStart, name: "Earlier balance",
          total: opening, paid: .none, effect: opening))
      for (charge, shares) in zip(plan.charges, allocations).reversed() {
        guard let share = shares[member] else { continue }
        add(
          TabRow(
            source: .charge(charge.id), date: charge.purchaseDate, name: charge.name,
            total: charge.amount, paid: .you, effect: share, pending: charge.pending,
            note: charge.note), event: charge.event)
      }
      for bill in plan.expenses.reversed() where bill.payer == member {
        add(
          TabRow(
            source: .expense(bill.id), date: bill.date, name: bill.name, total: bill.amount,
            paid: .them, effect: -bill.mine, note: bill.note), event: bill.event)
      }
    }
    for (ledger, evened) in zip(ledgers, evened) {
      guard let mine = you(in: ledger), let theirs = number(of: person.id, in: ledger) else {
        continue
      }
      for entry in ledger.entries.reversed() {
        add(
          TabRow(
            source: .entry(ledger.id, entry.id), kind: entry.kind == .transfer ? .payment : .cost,
            date: entry.date, name: entry.name, total: entry.total,
            paid: entry.payer == mine ? .you : .them, effect: entry.effect(on: theirs, with: mine)),
          event: ledger.id)
      }
      // The rest of the group evened this out between them.
      add(
        TabRow(
          source: .evened(ledger.id), kind: .evened,
          date: evened.map(\.date).max() ?? plan.today,
          name: "\(ledger.name) is settled for everyone", total: 0, paid: .none,
          effect: -(Ledger.owed(to: mine, in: evened)[theirs] ?? 0)), event: ledger.id)
    }
    if let member = person.member {
      for payment in plan.settlements where payment.member == member {
        // Leave out the part that covered an event you've since deleted.
        var used = [TabScope: Int]()
        used[.home] = payment.home
        for (event, cents) in payment.events ?? [:] {
          used[events[event] == nil ? .home : .event(event), default: 0] += cents
        }
        for (event, cents) in payment.entries ?? [:] where events[event] != nil {
          used[.event(event), default: 0] += cents
        }
        used = used.filter { $0.value != 0 }
        let amount = filter.map { used[$0] ?? 0 } ?? used.values.reduce(0, +)
        guard amount != 0 || (payment.amount == 0 && filter == nil) else { continue }
        let moved = payment.amount != 0 && payment.method != .group
        var row = TabRow(
          source: .payment(payment.id), kind: moved ? .payment : .evened, date: payment.date,
          name: payment.method == .group
            ? "Evened out with the group"
            : !moved
              ? "Evened out"
              : payment.amount > 0 ? "\(person.name) paid you" : "You paid \(person.name)",
          total: abs(payment.amount), paid: !moved ? .none : payment.amount > 0 ? .them : .you,
          effect: -amount, note: payment.note)
        if used.count == 1, case .event(let id)? = used.keys.first, let i = events[id] {
          row.scope = .event(id)
          row.event = ledgers[i].name
        }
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
    rows = rows.enumerated().map {
      (day: cal.startOfDay(for: $0.element.date), order: order($0.element), at: $0.offset)
    }.sorted { ($0.day, $0.order, $0.at) < ($1.day, $1.order, $1.at) }.map { rows[$0.at] }
    var running = 0
    for i in rows.indices {
      running += rows[i].effect
      rows[i].running = running
    }
    return rows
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
    let earlier = recent.dropLast(shown.count).filter { $0.kind != .payment }
      .reduce(0) { $0 + $1.effect }
    if earlier != 0 { lines.append("Earlier items: \(earlier.usd).") }
    for row in shown where row.kind != .payment && row.effect != 0 {
      let label =
        "\(row.name), \(row.date.brief)" + (row.event.map { " (\($0))" } ?? "")
        + (row.pending ? ", not final yet" : "")
      switch (row.source, row.paid) {
      case (.opening, _): lines.append("Earlier balance: \(row.effect.usd).")
      case (_, .none):
        let side = row.effect < 0 ? "you owe" : "I owe"
        lines.append("\(row.name): \(abs(row.effect).usd) off what \(side).")
      case (_, .you) where row.effect > 0:
        lines.append("\(label): your share \(row.effect.usd) of \(row.total.usd).")
      case (_, .you): lines.append("\(label): \((-row.effect).usd) back to you.")
      case (_, .them) where row.effect < 0:
        lines.append("\(label): my share \((-row.effect).usd) of \(row.total.usd). You paid.")
      default: lines.append("\(label): \(row.effect.usd) back to me.")
      }
    }
    let payments = recent.filter { $0.kind == .payment }
    let received = -payments.filter { $0.effect < 0 }.reduce(0) { $0 + $1.effect }
    let sent = payments.filter { $0.effect > 0 }.reduce(0) { $0 + $1.effect }
    if balance > 0 || received > 0 { lines.append("Paid so far: \(received.usd).") }
    if sent > 0 { lines.append("I’ve paid you \(sent.usd).") }
    return lines.joined(separator: "\n")
  }
}

extension Plan {
  // Payments can go around a group until everyone is even, while a purchase or a bill
  // in your budget still says you and someone aren't. Clear those amounts with each
  // person. Together they come to zero, and no money moves.
  mutating func evenOut(_ ledger: Ledger, in ledgers: [Ledger]) {
    let book = TabBook(self, ledgers)
    guard book.isEven(ledger) else { return }
    for (person, amount) in book.pairs(ledger) {
      let part = book.part(person, in: .event(ledger.id))
      settle(
        Settlement(
          date: today, toChecking: false, member: join(person.id, name: person.name),
          amount: amount, method: .group,
          note: Limits.note("Everyone in \(ledger.name) was even, so no money moved."),
          events: part.plan == 0 ? nil : [ledger.id: part.plan],
          entries: part.entries == 0 ? nil : [ledger.id: part.entries]))
    }
  }
}
