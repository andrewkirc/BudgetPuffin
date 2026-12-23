// SPDX-License-Identifier: MPL-2.0
import Foundation

@main struct TabsChecks {
  static let priya = Member(id: 1, name: "Priya")
  static let sam = Member(id: 2, name: "Sam")

  static func main() throws {
    someoneElsePaid()
    linkedBank()
    bankEntriesThatBelongElsewhere()
    netting()
    methods()
    events()
    evenedOut()
    randomBooks()
    drafts()
    editing()
    messages()
    try statements()
    try backups()
    sample()
    inTheLedger()
    print("Tabs, shared bills, events, payments, messages and restored identities passed")
  }

  static func plan() -> Plan {
    var p = Plan.personal(on: day(1, 4))
    p.checking = 200_000
    p.schedules = [
      CashSchedule(rule: Rule(name: "Pay", amount: 300_000, start: day(1, 15), until: p.limit))
    ]
    p.setHousehold([p.members[0], priya, sam])
    return p
  }

  static func bill(
    _ name: String, _ amount: Int, by payer: Int, _ shares: Amounts, on date: Date = day(1, 4),
    due: Date? = nil, event: UUID? = nil
  ) -> SharedExpense {
    SharedExpense(
      date: date, name: name, payer: payer, amount: amount, shares: shares, due: due, event: event)
  }

  // A bill someone else paid is your spending, never card debt or a withdrawal.
  static func someoneElsePaid() {
    var p = plan()
    let before = p.automaticBudget!
    p.expenses = [
      bill("Groceries", 6_000, by: 1, [0: 2_000, 1: 2_000, 2: 2_000], due: day(1, 21))
    ]
    let after = p.automaticBudget!
    precondition(p.spent == 2_000 && after.spending == before.spending + 2_000)
    precondition(after.remaining == before.remaining - 2_000)
    precondition(after.today == before.today - 2_000, "Only today's amount changes")
    precondition(after.weekday == before.weekday && after.weekend == before.weekend)
    precondition(p.currentChecking == 200_000 && p.cards.allSatisfy { p.posted($0) == 0 })
    precondition(p.balance(for: 1) == -2_000 && p.balance(for: 2) == 0 && p.tab == -2_000)
    let owed = p.flows.filter { $0.name == "Priya · Groceries" }
    precondition(owed.count == 1 && owed[0].amount == -2_000 && owed[0].date == day(1, 21))

    // Paying it back moves cash once and is not spending again.
    p.settlements = [Settlement(date: p.today, member: 1, amount: -2_000)]
    precondition(p.balance(for: 1) == 0 && p.currentChecking == 198_000 && p.receivables.isEmpty)
    precondition(p.spent == 2_000 && p.automaticBudget!.spending == after.spending)
    precondition(p.automaticBudget!.remaining == after.remaining)

    // Bills outside this period keep the balance and leave this month's spending alone.
    var old = plan()
    old.expenses = [bill("Trip", 9_000, by: 2, [0: 9_000], on: day(12, 20))]
    precondition(old.spent == 0 && old.automaticBudget!.spending == before.spending)
    precondition(old.balance(for: 2) == -9_000)
    precondition(old.flows.contains { $0.name == "Sam · Trip" && $0.amount == -9_000 })
    // You can't drop someone who still has a bill with you.
    old.setHousehold([old.members[0], priya])
    precondition(old.members.count == 3)
  }

  static func link(_ p: inout Plan, balance: Int) {
    p.feed.linked = true
    p.feed.accounts = [
      BankAccount(
        id: "a", name: "Checking", currency: "USD", balance: balance, available: nil,
        updated: p.today)
    ]
    precondition(p.mapBank(["a": .checking]))
  }
  static func post(
    _ p: inout Plan, _ id: String, _ cents: Int, _ date: Date? = nil, pending: Bool = false
  ) {
    p.receiveTransactions(
      [
        BankTransaction(
          id: id, account: "a", date: date ?? p.today, name: "ZELLE", amount: cents,
          pending: pending)
      ], for: .checking)
  }
  static func waiting(_ p: Plan) -> [Int] {
    p.flows.filter { $0.name == "Waiting for bank · Priya" }.map(\.amount)
  }

  // Your share was spending once. The bank's copy of paying it back never is.
  static func linkedBank() {
    func shared() -> Plan {
      var p = plan()
      p.expenses = [bill("Dinner", 4_000, by: 1, [0: 2_000, 1: 2_000])]
      return p
    }
    let paid = Settlement(date: day(1, 4), member: 1, amount: -2_000, method: .checking)

    // Record first. The amount is held until the bank lists it.
    var p = shared()
    link(&p, balance: 200_000)
    let owed = p.automaticBudget!
    precondition(owed.spending == 2_000)
    p.settle(paid)
    precondition(p.currentChecking == 200_000 && waiting(p) == [-2_000] && p.receivables.isEmpty)
    precondition(p.automaticBudget!.remaining == owed.remaining)
    let held = p.automaticBudget!
    // Disconnecting before it posts still takes it out of the balance, once.
    var early = p
    early.unlinkBank()
    precondition(early.currentChecking == 198_000 && early.automaticBudget == held)
    p.checking = 198_000
    post(&p, "z", -2_000, pending: true)
    precondition(waiting(p).isEmpty && p.settlements[0].bankEntry == "z")
    precondition(p.flows.contains { $0.name == "Pending · Priya" && $0.amount == -2_000 })
    post(&p, "z", -2_000)
    precondition(p.automaticBudget!.spending == 2_000 && p.flows.first?.amount == 198_000)
    // Disconnecting afterwards leaves the balance alone, and later edits count once.
    p.unlinkBank()
    precondition(p.currentChecking == 198_000 && p.automaticBudget!.spending == 2_000)
    var edited = p.settlements[0]
    edited.amount = -2_500
    p.settle(edited)
    precondition(p.currentChecking == 197_500 && p.automaticBudget!.spending == 2_000)
    link(&p, balance: 198_000)
    precondition(waiting(p).isEmpty && p.automaticBudget!.spending == 2_000)

    // The bank lists it first. Recording it takes it back out of spending.
    var q = shared()
    link(&q, balance: 198_000)
    post(&q, "z", -2_000, day(1, 3))
    precondition(q.automaticBudget!.spending == 4_000)
    precondition(q.bankMatch(for: paid)?.id == "z")
    q.settle(paid)
    precondition(q.automaticBudget!.spending == 2_000 && waiting(q).isEmpty)
    // Two payments never share one bank entry, and a purchase can't take it either.
    q.settle(Settlement(date: q.today, member: 1, amount: -2_000, method: .checking))
    precondition(q.settlements[1].bankEntry == nil && waiting(q) == [-2_000])
    q.record(q.newCharge(on: .checking, name: "Zelle", amount: 2_000))
    precondition(q.charges[0].bankEntry == nil)
    // Cash you handed over can't explain a bank withdrawal.
    var cash = q.settlements[0]
    cash.method = .cash
    cash.toChecking = false
    q.settlements = []
    q.charges = []
    q.settle(cash)
    precondition(q.settlements[0].bankEntry == nil && q.automaticBudget!.spending == 4_000)

    // Recorded by hand, then the bank is connected.
    for (method, posted) in [
      (Settlement.Method.checking, true), (.checking, false), (.bank, true), (.bank, false),
    ] {
      var m = shared()
      var payment = paid
      payment.method = method
      payment.toChecking = method == .checking
      m.settle(payment)
      precondition(m.currentChecking == (method == .checking ? 198_000 : 200_000))
      link(&m, balance: posted ? 198_000 : 200_000)
      if posted { post(&m, "z", -2_000) }
      precondition(m.automaticBudget!.spending == 2_000)
      // "Already out of my bank balance" has nothing left to wait for.
      precondition(waiting(m) == (method == .checking && !posted ? [-2_000] : []))
      let before = m.automaticBudget
      m.unlinkBank()
      precondition(m.automaticBudget == before, "Disconnecting never changes what you can spend")
    }

    // Money they send you is never income, and isn't counted before the bank has it.
    var r = plan()
    var lunch = r.newCharge(on: .cash, name: "Lunch", amount: 4_000)
    lunch.overrideShare = Split(people: [0, 1])
    r.record(lunch)
    link(&r, balance: 200_000)
    let income = r.automaticBudget!.income
    r.settle(Settlement(date: r.today, member: 1, amount: 2_000, method: .checking))
    precondition(waiting(r).isEmpty && r.flows.first?.amount == 200_000)
    let expected = r.automaticBudget
    r.unlinkBank()
    precondition(r.automaticBudget == expected && r.currentChecking == 200_000)
    link(&r, balance: 202_000)
    post(&r, "in", 2_000)
    precondition(r.settlements[0].bankEntry == "in" && r.automaticBudget!.income == income)
    precondition(r.flows.first?.amount == 202_000)
  }

  // Payments follow the same rules as purchases when they look for their bank entry.
  static func bankEntriesThatBelongElsewhere() {
    func owing() -> Plan {
      var p = plan()
      p.expenses = [bill("Dinner", 4_000, by: 1, [0: 2_000, 1: 2_000], on: day(1, 2))]
      return p
    }
    func row(
      _ id: String, _ name: String, _ cents: Int, _ date: Date, account: String = "a",
      pending: Bool = false
    ) -> BankTransaction {
      BankTransaction(
        id: id, account: account, date: date, name: name, amount: cents, pending: pending)
    }
    func paid(_ date: Date = day(1, 4)) -> Settlement {
      Settlement(date: date, member: 1, amount: -2_000, method: .checking)
    }
    func sync(_ p: inout Plan, balance: Int, _ rows: [BankTransaction], at now: Date) {
      let account = BankAccount(
        id: "a", name: "Checking", currency: "USD", balance: balance, available: nil, updated: now)
      p.receiveBank(
        BankBatch(accounts: [account], transactions: rows),
        window: DateInterval(start: day(1, 1), end: now), now: now)
    }

    // A hold that posts under a new ID is still one payment.
    var p = owing()
    link(&p, balance: 200_000)
    p.settle(paid())
    sync(&p, balance: 200_000, [row("hold", "ZELLE", -2_000, day(1, 4), pending: true)], at: day(1, 4))
    precondition(p.settlements[0].bankEntry == "hold")
    p.advance(to: day(1, 5))
    sync(&p, balance: 198_000, [row("final", "ZELLE", -2_000, day(1, 5))], at: day(1, 5))
    precondition(p.settlements[0].bankEntry == "final")
    precondition(p.feed.records["hold"]?.status == .superseded && waiting(p).isEmpty)
    precondition(p.automaticBudget!.spending == 2_000, "Only your share of dinner")
    precondition(!p.flows.contains { $0.name.hasPrefix("Pending") })

    // A bill or a card payment for the same amount is left alone, unless it names them.
    var q = owing()
    q.schedules.append(
      CashSchedule(rule: Rule(name: "Gym", amount: -2_000, start: q.today, until: q.limit)))
    link(&q, balance: 200_000)
    q.settle(paid())
    q.receiveTransactions([row("gym", "GYM CLUB", -2_000, q.today)], for: .checking)
    precondition(q.settlements[0].bankEntry == nil && waiting(q) == [-2_000])
    q.payments = [CardPayment(card: .primary, amount: 2_000, date: q.today, fromChecking: true)]
    q.receiveTransactions([row("visa", "VISA EPAY", -2_000, q.today)], for: .checking)
    precondition(q.settlements[0].bankEntry == nil && waiting(q) == [-2_000])
    q.receiveTransactions([row("z", "ZELLE TO PRIYA", -2_000, q.today)], for: .checking)
    precondition(q.settlements[0].bankEntry == "z" && waiting(q).isEmpty)

    // Moving money between your own accounts never pays anyone back.
    var t = owing()
    t.feed.linked = true
    t.feed.accounts = ["a", "b"].map {
      BankAccount(
        id: $0, name: $0, currency: "USD", balance: 100_000, available: nil, updated: t.today)
    }
    precondition(t.mapBank(["a": .checking, "b": .checking]))
    t.settle(paid())
    t.receiveTransactions(
      [
        row("out", "ONLINE MOVE", -2_000, t.today),
        row("in", "TRANSFER FROM CHECKING", 2_000, t.today, account: "b"),
      ], for: .checking)
    precondition(t.settlements[0].bankEntry == nil && waiting(t) == [-2_000])

    // Taking an entry back for a bill leaves the payment looking for its own.
    var b = owing()
    b.schedules.append(
      CashSchedule(rule: Rule(name: "Club dues", amount: -2_000, start: b.today, until: b.limit)))
    link(&b, balance: 200_000)
    b.settle(paid())
    b.receiveTransactions([row("dues", "NORTHSIDE LLC", -2_000, b.today)], for: .checking)
    precondition(b.settlements[0].bankEntry == "dues")
    let dues = b.bankOccurrences(for: b.feed.records["dues"]!.transaction).first!
    precondition(b.matchChecking("dues", occurrence: dues))
    precondition(b.settlements[0].bankEntry == nil && waiting(b) == [-2_000])
    post(&b, "z", -2_000)
    precondition(b.settlements[0].bankEntry == "z" && b.automaticBudget!.spending == 2_000)

    // Removing a payment, or moving it to a day it can't match, frees its entry.
    var r = owing()
    link(&r, balance: 198_000)
    r.settle(paid())
    r.settle(paid())
    post(&r, "z", -2_000)
    r.removeSettlement(r.settlements.first { $0.bankEntry == "z" }!.id)
    precondition(r.settlements.map(\.bankEntry) == ["z"] && waiting(r).isEmpty)
    var moved = r.settlements[0]
    moved.date = day(12, 5)
    r.settle(moved)
    precondition(r.settlements[0].bankEntry == nil)
    // What the payment left behind is spending again, or a purchase can take it.
    precondition(r.automaticBudget!.spending == 4_000)
    r.record(r.newCharge(on: .checking, name: "Lamp", amount: 2_000))
    precondition(r.charges[0].bankEntry == "z" && r.automaticBudget!.spending == 4_000)

    // An earlier payment the bank never reported can still change after disconnecting.
    var d = owing()
    link(&d, balance: 200_000)
    d.settle(paid(day(1, 3)))
    d.unlinkBank()
    precondition(d.currentChecking == 198_000)
    var edited = d.settlements[0]
    edited.amount = -1_500
    d.settle(edited)
    precondition(d.checkingDate == d.today && d.currentChecking == 198_500)
    // Cash that came in earlier was already in the bank's balance.
    var gift = paid(day(1, 3))
    gift.amount = 700
    d.settle(gift)
    precondition(d.currentChecking == 198_500)
    d.removeSettlement(gift.id)
    // Typing a balance says what is in checking now, so the wait is over.
    var typed = d
    typed.setChecking(150_000, on: typed.today)
    precondition(typed.currentChecking == 150_000)
    d.removeSettlement(edited.id)
    precondition(d.currentChecking == 200_000 && d.balance(for: 1) == -2_000)
  }

  static func netting() {
    var p = plan()
    var lunch = p.newCharge(on: .checking, name: "Lunch", amount: 4_000)
    lunch.overrideShare = Split(people: [1])
    lunch.dueDate = day(1, 10)
    var tickets = p.newCharge(on: .cash, name: "Tickets", amount: 3_000)
    tickets.overrideShare = Split(people: [1])
    tickets.dueDate = day(1, 20)
    p.record(lunch)
    p.record(tickets)
    p.expenses = [bill("Taxi", 5_000, by: 1, [0: 5_000], due: day(1, 12))]
    precondition(p.balance(for: 1) == 2_000)
    precondition(p.receivables.map(\.amount) == [2_000] && p.receivables[0].date == day(1, 20))
    p.expenses[0].amount = 9_000
    p.expenses[0].shares = [0: 9_000]
    precondition(p.receivables.map(\.amount) == [-2_000] && p.receivables[0].name == "Priya · Taxi")
    p.settlements = [Settlement(date: p.today, member: 1, amount: -2_500)]
    precondition(p.balance(for: 1) == 500 && p.receivables.map(\.amount) == [500])
    precondition(p.receivables[0].name == "Priya · Tickets", "The newest share stays open")
    p.settlements = [Settlement(date: p.today, member: 1, amount: 500)]
    precondition(p.receivables.reduce(0) { $0 + $1.amount } == -2_500)
    // Late shares can move to next month in either direction.
    p.settlements = []
    p.expenses[0].due = day(1, 1)
    p.carry(1)
    precondition(p.expenses[0].due == day(2, 4) && p.balance(for: 1) == -2_000)
  }

  static func methods() {
    var p = plan()
    var dinner = p.newCharge(on: .checking, name: "Dinner", amount: 6_000)
    dinner.overrideShare = Split(people: [0, 1])
    p.record(dinner)
    precondition(p.currentChecking == 194_000 && p.balance(for: 1) == 3_000)
    for (method, checking) in [
      (Settlement.Method.checking, 197_000), (.cash, 194_000), (.bank, 194_000),
    ] {
      p.settlements = [
        Settlement(
          date: p.today, toChecking: method == .checking, member: 1, amount: 3_000, method: method)
      ]
      precondition(p.currentChecking == checking && p.balance(for: 1) == 0)
      precondition(p.spent == 3_000 && p.receivables.isEmpty)
    }
    // An overpayment becomes a credit on the day it was made.
    p.settlements[0].amount = 3_500
    precondition(p.balance(for: 1) == -500 && p.receivables.map(\.amount) == [-500])
  }

  // Numbers inside an event are its own. Only identity connects people.
  static func trip(_ p: Plan) -> Ledger {
    let guest = Member(id: 0, name: "Noor")
    let people = [
      guest, Member(id: 1, name: "S", sharingID: p.members[2].sharingID),
      Member(id: 2, name: "Me", sharingID: p.members[0].sharingID),
      Member(id: 7, name: "P", sharingID: p.members[1].sharingID),
    ]
    return Ledger(
      name: "Trip", kind: .other, people: people,
      entries: [
        Entry(name: "Hotel", payer: 2, amount: 40_000, weights: [0: 1, 1: 1, 2: 1, 7: 1]),
        Entry(name: "Boat", payer: 7, amount: 9_001, weights: [0: 1, 2: 1, 7: 1]),
        Entry(name: "Later", kind: .estimate, payer: 7, amount: 5_000, weights: [2: 1]),
        Entry(name: "Skip", payer: 1, amount: 5_000, weights: [2: 1], included: false),
        Entry(name: "Theirs", kind: .transfer, payer: 0, recipient: 7, amount: 1_000),
        Entry(name: "Back", kind: .transfer, payer: 1, recipient: 2, amount: 2_500),
      ])
  }

  static func check(_ p: Plan, _ ledgers: [Ledger], _ label: String) {
    let book = TabBook(p, ledgers)
    for ledger in ledgers {
      for event in [ledger, book.view(ledger)] {
        guard let mine = book.you(in: event) else { continue }
        let pairs = event.people.map { event.owed(to: mine, by: $0.id) }.reduce(0, +)
        precondition(pairs == event.balances[mine], "\(label): pairs add up to your balance")
        precondition(event.balances.values.reduce(0, +) == 0, "\(label): an event is closed")
      }
    }
    var all = book.people + book.guests
    all = all.filter { person in all.first { $0.id == person.id } == person }
    for person in all {
      let parts = book.parts(person)
      precondition(parts.reduce(0) { $0 + $1.total } == book.balance(person))
      precondition((book.rows(person).last?.running ?? 0) == book.balance(person), label)
      for part in parts {
        precondition(
          (book.rows(person, in: part.scope).last?.running ?? 0) == part.total, "\(label): filter")
      }
      if let member = person.member {
        let open = p.receivables.filter { $0.member == member }.reduce(0) { $0 + $1.amount }
        precondition(open == p.balance(for: member), "\(label): forecast agrees with the tab")
      }
    }
    let totals = book.totals
    precondition(
      totals.owed - totals.owing == book.people.reduce(0) { $0 + book.balance($1) }, label)
  }

  static func events() {
    var p = plan()
    var trip = trip(p)
    precondition(trip.valid)
    check(p, [trip], "event")
    var book = TabBook(p, [trip])
    let noor = book.people.first { $0.name == "Noor" }!
    precondition(noor.member == nil && book.balance(noor) == 10_000)
    precondition(book.balance(book.people[0]) == 10_000 - 3_000)
    precondition(book.balance(book.people[1]) == 7_500, "An event repayment to you counts")
    precondition(book.position(trip) == 24_500)

    // The same purchase with an event label is in both places and counts once.
    var fuel = p.newCharge(on: .checking, name: "Fuel", amount: 3_000)
    fuel.overrideShare = p.everyone
    fuel.event = trip.id
    p.record(fuel)
    p.expenses = [
      bill("Museum", 2_400, by: 2, [0: 800, 1: 800, 2: 800], event: trip.id)
    ]
    check(p, [trip], "labels")
    book = TabBook(p, [trip])
    precondition(book.view(trip).spent == trip.spent + 5_400)
    precondition(book.balance(book.people[0]) == 8_000 && p.balance(for: 1) == 1_000)
    precondition(book.balance(book.people[1]) == 7_500 + 1_000 - 800)
    precondition(p.spent == 1_800, "Entries kept in the event stay out of daily spending")

    // Paying in full clears the event and Home together, from one payment.
    let person = book.people[0]
    let full = book.cover(8_000, with: person)
    precondition(full.events == [trip.id: 1_000] && full.entries == [trip.id: 7_000])
    p.settlements = [
      Settlement(
        date: p.today, member: 1, amount: 8_000, events: full.events, entries: full.entries)
    ]
    check(p, [trip], "paid")
    book = TabBook(p, [trip])
    precondition(book.balance(book.person(priya.sharingID)!) == 0 && p.balance(for: 1) == 0)
    precondition(p.currentChecking == 200_000 - 3_000 + 8_000)
    let view = book.view(trip)
    precondition(view.owed(to: 2, by: 7) == 0 && view.entries.contains { $0.name == "Payment" })

    // Deleting the event drops its own entries and moves labeled purchases Home.
    p.forgetEvent(trip.id)
    check(p, [], "deleted")
    precondition(p.balance(for: 1) == 0 && p.balance(for: 2) == 200)
    precondition(TabBook(p, []).guests.isEmpty && p.currentChecking == 205_000)

    // Someone met on the trip keeps their identity when they join your people.
    var q = plan()
    q.members[0] = p.members[0]
    let id = q.join(noor.id, name: "Priya")
    precondition(id == 3 && q.members.last!.name == "Priya 2" && q.join(noor.id, name: "x") == 3)
    let met = TabBook(q, [trip]).person(noor.id)!
    precondition(met.member == 3 && TabBook(q, [trip]).balance(met) == 10_000)
    // Without a link, an event can't guess who you are.
    trip.people[2].sharingID = UUID()
    let lost = TabBook(q, [trip])
    precondition(lost.unlinked.count == 1 && lost.position(trip) == nil && lost.totals.owed == 0)
  }

  // Three friends can settle in a circle. Nobody should be asked to pay again.
  static func evenedOut() {
    var q = plan()
    let boat = Ledger(
      name: "Boat", kind: .travel, people: q.members,
      entries: [Entry(name: "Fuel", payer: 0, amount: 2_000, weights: [1: 1])])
    q.expenses = [bill("Snacks", 2_000, by: 1, [0: 2_000])]
    let mixed = TabBook(q, [boat])
    precondition(mixed.balance(mixed.people[0]) == 0 && mixed.offsets(mixed.people[0]))
    precondition(!mixed.offsets(mixed.people[1]) && q.receivables.map(\.amount) == [-2_000])
    let clear = mixed.cover(0, with: mixed.people[0])
    q.settlements = [
      Settlement(date: q.today, member: 1, amount: 0, events: clear.events, entries: clear.entries)
    ]
    check(q, [boat], "cleared")
    let cleared = TabBook(q, [boat])
    precondition(!cleared.offsets(cleared.people[0]) && cleared.position(boat) == 0)
    precondition(q.receivables.isEmpty && q.currentChecking == 200_000)

    let p = plan()
    var event = Ledger(
      name: "Cabin", kind: .travel, people: p.members,
      entries: [
        Entry(name: "Cabin", payer: 0, amount: 3_000, weights: [1: 1]),
        Entry(name: "Food", payer: 2, amount: 3_000, weights: [0: 1]),
      ])
    precondition(event.suggestions.count == 2)
    event.entries.append(
      Entry(name: "Direct", kind: .transfer, payer: 1, recipient: 2, amount: 3_000))
    check(p, [event], "circle")
    let book = TabBook(p, [event])
    precondition(book.people.allSatisfy { book.balance($0) == 0 })
    precondition(book.rows(book.people[0]).contains { $0.source == .evened(event.id) })
  }

  struct Dice: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
      state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
      return state ^ (state >> 29)
    }
  }

  // Any mix of purchases, bills, events and payments has to agree everywhere.
  static func randomBooks() {
    var dice = Dice(state: 41)
    func n(_ range: ClosedRange<Int>) -> Int { Int.random(in: range, using: &dice) }
    for round in 0..<150 {
      var p = plan()
      var ledgers = [trip(p), trip(p)]
      ledgers[1].people[0].sharingID = ledgers[0].people[0].sharingID
      func event() -> UUID? { [nil, ledgers[0].id, ledgers[1].id][n(0...2)] }
      for i in 0..<n(1...6) {
        let amount = n(1...20_000)
        let weights: Amounts = [0: n(0...3), 1: n(1...3), 2: n(0...3)]
        let when = day(1, n(1...28))
        if n(0...1) == 0 {
          var c = p.newCharge(
            on: [.checking, .cash, .primary][n(0...2)], name: "C\(i)", amount: amount)
          c.overrideShare = Split(people: [0, 1, 2], custom: weights)
          c.dueDate = when
          c.event = event()
          p.record(c)
          if n(0...4) == 0 { precondition(p.refund(c.id)) }
        } else {
          p.expenses.append(
            bill(
              "B\(i)", amount, by: n(1...2), apportion(amount, weights: weights), due: when,
              event: event()))
        }
        check(p, ledgers, "round \(round)")
        let book = TabBook(p, ledgers)
        let person = book.people[n(0...1)]
        let owed = book.balance(person)
        guard owed != 0, n(0...2) == 0 else { continue }
        // Part, all or more than the balance, everywhere or in one place.
        let scope: TabScope? = n(0...3) == 0 ? .event(ledgers[n(0...1)].id) : nil
        let part = max(1, abs(owed) * n(1...6) / 4) * owed.signum()
        let covered = book.cover(part, with: person, in: scope)
        p.settlements.append(
          Settlement(
            date: p.today, member: person.member!, amount: part, events: covered.events,
            entries: covered.entries))
        precondition(TabBook(p, ledgers).balance(person) == owed - part, "A payment counts once")
      }
      check(p, ledgers, "round \(round) paid")
      var book = TabBook(p, ledgers)
      for person in book.people where book.balance(person) != 0 || book.offsets(person) {
        let amount = book.balance(person)
        let covered = book.cover(amount, with: person)
        let member = p.join(person.id, name: person.name)
        p.settlements.append(
          Settlement(
            date: p.today, member: member, amount: amount, events: covered.events,
            entries: covered.entries))
      }
      check(p, ledgers, "round \(round) settled")
      book = TabBook(p, ledgers)
      precondition(book.totals == (0, 0) && p.receivables.isEmpty, "Paid in full is settled")
      for ledger in ledgers {
        precondition(book.position(ledger) == 0, "Paying in full settles each event with you")
      }
      p.forgetEvent(ledgers[0].id)
      check(p, [ledgers[1]], "round \(round) deleted")
    }
  }

  static func drafts() {
    var p = plan()
    var ledgers = [trip(p)]
    let me = p.members[0].sharingID
    var d = ExpenseDraft(p, with: priya.sharingID)
    d.name = "Rent"
    d.amount = 100_001
    d.people = [me, priya.sharingID, sam.sharingID]
    d.change(to: .percent)
    precondition(d.left == 0)
    d.values = [me: 5_000, priya.sharingID: 3_000, sam.sharingID: 1_500]
    precondition(d.left == 500 && d.problem == .left)
    d.assignRest()
    precondition(d.left == 0 && d.problem == nil)
    d.values = [me: 5_000, priya.sharingID: 3_000, sam.sharingID: 2_000]
    let preview = d.shares(in: p, ledgers)
    precondition(p.charges.isEmpty, "A preview saves nothing")
    d.save(to: &p, &ledgers)
    precondition(p.charges[0].allocations.values.reduce(0, +) == 100_001)
    precondition(p.charges[0].allocations[1] == preview[priya.sharingID])
    precondition(
      p.charges[0].allocations == apportion(100_001, weights: [0: 50, 1: 30, 2: 20]))
    precondition(p.charges[0].overrideShare!.title(p.members) == "You 50% · Priya 30% · Sam 20%")
    precondition(p.currentChecking == 200_000 - 100_001)

    // Typed amounts are kept to the cent, and a hold that grows keeps its proportions.
    var exact = ExpenseDraft(p, with: priya.sharingID)
    exact.name = "Market"
    exact.amount = 5_000
    exact.change(to: .amounts)
    precondition(exact.values.values.reduce(0, +) == 5_000)
    exact.values = [me: 1_234, priya.sharingID: 3_766]
    exact.card = .primary
    exact.save(to: &p, &ledgers)
    precondition(p.charges[0].allocations == [0: 1_234, 1: 3_766])
    var tip = p.charges[0]
    tip.post(6_000)
    precondition(tip.allocations.values.reduce(0, +) == 6_000 && tip.allocations[1]! > 4_500)

    // Quick choices set who paid and who owes in one tap.
    var quick = ExpenseDraft(p, with: priya.sharingID)
    quick.name = "Coffee"
    quick.amount = 700
    precondition(quick.quick == .equal && quick.problem == nil)
    quick.youOweAll(priya.sharingID)
    precondition(quick.quick == .you && quick.shares(in: p, ledgers) == [me: 700])
    quick.theyOweAll()
    precondition(quick.quick == .other || quick.people.isEmpty)
    quick.people = [priya.sharingID]
    precondition(quick.quick == .they && quick.shares(in: p, ledgers) == [priya.sharingID: 700])
    quick.splitEqually()
    precondition(quick.people == [me, priya.sharingID])
    precondition(quick.sentence(p, ledgers) == "Priya owes you $3.50.")
    quick.payer = priya.sharingID
    precondition(quick.sentence(p, ledgers) == "You owe Priya $3.50.")
    quick.people = [priya.sharingID]
    precondition(quick.problem == .nobody && quick.sentence(p, ledgers).contains("nothing changes"))
    quick.payer = me
    quick.people = [me]
    precondition(quick.problem == .nobody)
    quick.people = [me, priya.sharingID, sam.sharingID]
    quick.amount = 900
    precondition(quick.sentence(p, ledgers) == "Priya and Sam each owe you $3.00.")
    quick.change(to: .amounts)
    quick.values[me] = 100
    precondition(quick.sentence(p, ledgers) == "$2.00 left to assign")
    quick.values[me] = 0
    quick.values[sam.sharingID] = 600
    precondition(
      quick.sentence(p, ledgers) == "Priya owes you $3.00 and Sam owes you $6.00.")

    // Another currency converts once. The split still adds up to the dollars.
    var euros = ExpenseDraft(p, with: priya.sharingID)
    euros.name = "Hotel"
    euros.amount = 10_001
    euros.currency = "eur"
    euros.rate = 11_000
    euros.payer = priya.sharingID
    euros.change(to: .amounts)
    euros.save(to: &p, &ledgers)
    precondition(p.expenses[0].amount == 11_001 && p.expenses[0].foreign?.currency == "EUR")
    precondition(p.expenses[0].valid([0, 1, 2]))

    // A new name and an event guest both join when the bill is saved, not before.
    var party = ExpenseDraft(p, event: ledgers[0])
    let noor = ledgers[0].people[0]
    let lee = TabPerson(id: UUID(), name: "Lee")
    precondition(party.people.count == 4 && party.roster(p, ledgers).count == 4)
    party.added = [lee]
    party.name = "Party"
    party.amount = 9_000
    party.people = [me, noor.sharingID, lee.id]
    party.payer = noor.sharingID
    precondition(party.shares(in: p, ledgers).count == 3 && p.members.count == 3)
    party.save(to: &p, &ledgers)
    precondition(p.members.map(\.name).suffix(2).sorted() == ["Lee", "Noor"])
    precondition(ledgers[0].people.contains { $0.sharingID == lee.id } && ledgers[0].valid)
    precondition(Set(ledgers[0].people.map(\.id)).count == ledgers[0].people.count)
    check(p, ledgers, "party")
    let book = TabBook(p, ledgers)
    precondition(book.balance(book.person(noor.sharingID)!) == 10_000 - 3_000)

    // Paying a planned cost replaces the estimate.
    let estimate = ledgers[0].entries.first { $0.kind == .estimate }!
    let paid = ExpenseDraft(p, paying: estimate, in: ledgers[0])
    precondition(paid.payer == priya.sharingID && paid.people == [me] && paid.amount == 5_000)
    paid.save(to: &p, &ledgers)
    precondition(TabBook(p, ledgers).view(ledgers[0]).planned == 0)
    precondition(!ledgers[0].entries.contains { $0.id == estimate.id })
  }

  static func editing() {
    var p = plan()
    var ledgers = [Ledger]()
    let me = p.members[0].sharingID
    var d = ExpenseDraft(p, with: priya.sharingID)
    d.name = "Dinner"
    d.amount = 6_001
    d.save(to: &p, &ledgers)
    precondition(p.canEditAsSplit(p.charges[0]) && p.currentChecking == 193_999)

    precondition(d.duplicate(p) == "Dinner" && ExpenseDraft(p, editing: p.charges[0]).duplicate(p) == nil)

    // Change who paid. Checking gets its money back and nothing is counted twice.
    var edit = ExpenseDraft(p, editing: p.charges[0])
    precondition(edit.mode == .equal && edit.quick == .equal && edit.existing)
    edit.payer = priya.sharingID
    edit.save(to: &p, &ledgers)
    precondition(p.charges.isEmpty && p.expenses.count == 1 && p.currentChecking == 200_000)
    precondition(p.spent == p.expenses[0].mine && p.balance(for: 1) == -p.expenses[0].mine)
    var back = ExpenseDraft(p, editing: p.expenses[0])
    precondition(back.payer == priya.sharingID && back.people == [me, priya.sharingID])
    back.payer = me
    back.card = .checking
    back.change(to: .amounts)
    back.values = [me: 1, priya.sharingID: 6_000]
    back.save(to: &p, &ledgers)
    precondition(p.expenses.isEmpty && p.charges.count == 1 && p.currentChecking == 193_999)
    precondition(p.charges[0].id == d.id && p.balance(for: 1) == 6_000 && p.spent == 1)
    let again = ExpenseDraft(p, editing: p.charges[0])
    precondition(again.mode == .amounts && again.values == [me: 1, priya.sharingID: 6_000])
    again.save(to: &p, &ledgers)
    again.save(to: &p, &ledgers)
    precondition(p.charges.count == 1 && p.currentChecking == 193_999)
    precondition(p.refund(p.charges[0].id) && !p.canEditAsSplit(p.charges[1]))
  }

  static func messages() {
    var p = plan()
    p.saveCard(.primary, name: "Secret card")
    var groceries = p.newCharge(on: .primary, name: "Groceries", amount: 6_000)
    groceries.purchaseDate = day(12, 23)
    groceries.overrideShare = Split(people: [0, 1, 2])
    groceries.note = "Private note"
    p.record(groceries)
    var person = TabBook(p, []).people[0]
    precondition(
      TabBook(p, []).summary(person)
        == "Hi Priya, you owe $20.00.\nGroceries, Dec 23: your share $20.00 of $60.00.\nPaid so far: $0.00."
    )
    p.settlements = [Settlement(date: day(1, 2), member: 1, amount: 2_000)]
    precondition(TabBook(p, []).summary(person) == "Hi Priya, we’re settled up.")
    p.expenses = [bill("Taxi", 9_000, by: 1, [0: 3_000, 1: 1_111, 2: 4_889])]
    let owing = TabBook(p, []).summary(person)
    precondition(
      owing == "Hi Priya, I owe you $30.00.\nTaxi, Jan 4: my share $30.00 of $90.00. You paid.",
      "Start again after you were last even")
    for secret in ["Secret card", "Private note", "Sam", "$48.89", "$11.11", "Groceries"] {
      precondition(!owing.contains(secret))
    }
    person.name = "P"
    // A long history still adds up.
    p.settlements = []
    p.expenses = []
    p.charges = (1...40).map {
      var c = p.newCharge(on: .cash, name: "Item \($0)", amount: $0 * 100)
      c.overrideShare = Split(people: [1])
      return c
    }
    let long = TabBook(p, []).summary(person)
    precondition(long.contains("you owe $820.00") && long.contains("Earlier items: "))
    precondition(long.split(separator: "\n").count == 28)
  }

  static func statements() throws {
    var p = plan()
    var lunch = p.newCharge(on: .cash, name: "Lunch", amount: 4_000)
    lunch.overrideShare = Split(people: [0, 1])
    p.record(lunch)
    p.expenses = [
      bill("Taxi", 9_000, by: 1, [0: 3_000, 1: 1_111, 2: 4_889]),
      bill("Sam only", 5_000, by: 2, [0: 2_500, 1: 2_500]),
    ]
    let trip = trip(p)
    p.settlements = [
      Settlement(date: p.today, member: 1, amount: 7_500, entries: [trip.id: 7_000])
    ]
    let statement = MemberStatement.make(from: p, for: p.members[1])!
    precondition(statement.balance == p.balance(for: 1) && statement.balance == -1_500)
    precondition(statement.rows.map(\.share) == [2_000, -3_000] && statement.paid == 500)
    precondition(statement.rows[1].paidByMember == true && statement.rows[0].paidByMember == nil)
    let file = try StatementArchive(statement).encoded()
    let opened = try StatementArchive.decode(file)
    precondition(opened.statement == statement)
    let text = String(decoding: file, as: UTF8.self)
    for secret in ["Sam only", "4889", "9000", "Trip", "7000"] {
      precondition(!text.contains(secret))
    }
    let book = TabBook(p, [trip])
    precondition(
      statement.balance + MemberStatement.outside(book, for: p.members[1])
        == book.balance(book.people[0]))
  }

  static func backups() throws {
    var book = BudgetBook.personal(on: day(1, 4))
    book.plan = plan()
    let trip = trip(book.plan)
    var other = trip
    other.id = UUID()
    book.ledgers = [trip, other]
    var fuel = book.plan.newCharge(on: .checking, name: "Fuel", amount: 3_000)
    fuel.overrideShare = Split(people: [0, 1], custom: [0: 1_000, 1: 2_000])
    fuel.event = trip.id
    fuel.note = "Shell"
    fuel.foreign = ForeignAmount(currency: "EUR", amount: 2_500, rate: 12_000)
    book.plan.record(fuel)
    book.plan.expenses = [
      bill("Museum", 2_400, by: 2, [0: 800, 1: 800, 2: 800], event: trip.id)
    ]
    book.finances.reconcile([0, 1, 2])
    link(&book.plan, balance: 200_000)
    book.plan.settle(Settlement(date: book.plan.today, member: 2, amount: -900, method: .checking))
    let held = book.plan.automaticBudget
    let live = try BudgetBackup(book: book)
    let copy = try BudgetBackup.open(live.file, code: live.code)
    precondition(copy.plan.currentChecking == 200_000 - 3_000 - 900)
    precondition(copy.plan.automaticBudget == held, "A backup keeps money that is on its way out")
    book.plan.unlinkBank()
    book.plan.settlements = [
      Settlement(
        date: book.plan.today, member: 1, amount: 3_000, method: .cash, note: "Thanks",
        events: [trip.id: 1_000], entries: [trip.id: 1_500])
    ]
    book.finances.reconcile([0, 1, 2])
    let backup = try BudgetBackup(book: book)
    let restored = try BudgetBackup.open(backup.file, code: backup.code)
    let before = TabBook(book.plan, book.ledgers)
    let after = TabBook(restored.plan, restored.ledgers)
    check(restored.plan, restored.ledgers, "restored")
    precondition(after.people.map(\.name) == before.people.map(\.name) && after.unlinked.isEmpty)
    precondition(zip(after.people, before.people).allSatisfy { $0.id != $1.id })
    precondition(after.people.map(after.balance) == before.people.map(before.balance))
    precondition(after.totals == before.totals && after.guests.count == before.guests.count)
    precondition(restored.plan.charges == book.plan.charges)
    precondition(restored.plan.settlements[0].note == "Thanks")

    // A damaged or hostile file is refused before any arithmetic runs.
    func reject(_ change: (inout BudgetBook) -> Void) {
      var bad = book
      change(&bad)
      precondition((try? BudgetBackup(book: bad)) == nil)
    }
    reject { $0.plan.expenses[0].shares[0] = 801 }
    reject { $0.plan.expenses[0].shares[0] = .min }
    reject { $0.plan.expenses[0].payer = 0 }
    reject { $0.plan.expenses[0].payer = 9 }
    reject { $0.plan.expenses[0].amount = .max }
    reject { $0.plan.expenses.append($0.plan.expenses[0]) }
    reject { $0.plan.charges[0].overrideShare?.custom = [0: .max, 1: .max] }
    reject { $0.plan.charges[0].overrideShare?.custom = [5: 1] }
    reject { $0.plan.charges[0].foreign?.rate = .max }
    reject { $0.plan.settlements[0].entries = [trip.id: .max] }
    reject { $0.plan.settlements = [Settlement(date: day(1, 4), member: 1, amount: 0)] }
    reject { $0.ledgers[0].entries[0].exact = [0: .max, 1: .max] }
  }

  // The sample keeps its published numbers, and new items don't bend its forecast.
  static func sample() {
    var p = Plan.demo
    let ledgers = Ledger.samples()
    let book = TabBook(p, ledgers)
    check(p, ledgers, "sample")
    precondition(p.tab == 1_020_000 && p.flows.last!.balance == 141_500)
    precondition(book.people.count == 2 && book.balance(book.people[0]) == 929_000)
    precondition(book.balance(book.people[1]) == 5_900 && book.people[1].name == "Guest")
    p.expenses = [
      SharedExpense(
        date: snapshot, name: "Taxi", payer: 1, amount: 4_000, shares: [0: 2_000, 1: 2_000],
        due: day(1, 21))
    ]
    precondition(p.remaining == 737_200 && p.flows.last!.balance == 141_500)
    p.settlements = [Settlement(toChecking: false, member: 1, amount: 5_000, method: .cash)]
    precondition(p.flows.last!.balance == 141_500 - 5_000, "Cash never reaches checking")
  }

  // The Ledger shows each payment once, with the person's name, and opens it.
  static func inTheLedger() {
    func rows(_ p: Plan) -> [LedgerEntry] {
      let r = Register(p)
      precondition(r.past.filter(\.counts).reduce(r.opening) { $0 + $1.amount } == r.current)
      let ids = (r.past + r.ahead).map(\.id)
      precondition(Set(ids).count == ids.count && r.current == p.currentChecking)
      return r.past + r.ahead
    }
    func paybacks(_ p: Plan) -> [LedgerEntry] {
      rows(p).filter { if case .payback = $0.source { return true } else { return false } }
    }
    var p = plan()
    // A share due after the budget's own forecast still shows further ahead.
    p.expenses = [
      bill("Dinner", 4_000, by: 1, [0: 2_000, 1: 2_000]),
      bill("Cabin", 90_000, by: 2, [0: 45_000, 2: 45_000], due: day(3, 20)),
    ]
    let later = rows(p).filter { $0.source == .person(2) }
    precondition(later.map(\.amount) == [-45_000] && later[0].date == day(3, 20))
    precondition(later[0].note == "You owe Sam")
    precondition(!p.flows.contains { $0.amount == -45_000 }, "Today's own window is unchanged")

    // By hand it moves checking the day you record it.
    let paid = Settlement(date: day(1, 4), member: 1, amount: -2_000, method: .checking)
    var hand = p
    hand.settle(paid)
    precondition(paybacks(hand).map(\.state) == [.cleared] && paybacks(hand)[0].name == "Priya")
    precondition(hand.currentChecking == 198_000)

    // On a linked account it waits, then becomes the bank's row under the same name.
    link(&p, balance: 200_000)
    p.settle(paid)
    var row = paybacks(p)
    precondition(row.count == 1 && row[0].state == .expected && row[0].note == "Waiting for your bank")
    precondition(row[0].amount == -2_000 && row[0].name == "Priya")
    var early = p
    early.unlinkBank()
    precondition(paybacks(early).count == 1 && early.currentChecking == 198_000)
    post(&p, "z", -2_000, pending: true)
    row = paybacks(p)
    precondition(row.count == 1 && row[0].note == "Pending at your bank")
    p.checking = 198_000
    post(&p, "z", -2_000)
    row = paybacks(p)
    precondition(row.count == 1 && row[0].state == .posted && row[0].kind == .bill)
    precondition(row[0].name == "Priya" && row[0].source == .payback(paid.id))
    p.unlinkBank()
    precondition(paybacks(p).count == 1 && p.currentChecking == 198_000)

    // Money sent to you stays in view without counting until the bank has it.
    var q = plan()
    link(&q, balance: 200_000)
    q.settle(Settlement(date: q.today, member: 1, amount: 1_500, method: .checking))
    row = paybacks(q)
    precondition(row.count == 1 && !row[0].counts && q.currentChecking == 200_000)
    q.checking = 201_500
    post(&q, "in", 1_500)
    row = paybacks(q)
    precondition(row.count == 1 && row[0].counts && row[0].state == .posted)
  }
}
