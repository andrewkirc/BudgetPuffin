// SPDX-License-Identifier: MPL-2.0
import Foundation

@main struct TabsChecks {
  static let priya = Member(id: 1, name: "Priya")
  static let sam = Member(id: 2, name: "Sam")

  static func main() throws {
    someoneElsePaid()
    linkedBank()
    bankEntriesThatBelongElsewhere()
    competingForOneEntry()
    changedPayments()
    netting()
    methods()
    events()
    evenedOut()
    circles()
    try randomBooks()
    try savedBooksBackUp()
    drafts()
    editing()
    editingPayments()
    names()
    guestColors()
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
    // With only a hold, disconnecting takes it out once and leaves nothing pending.
    var onHold = p
    onHold.unlinkBank()
    precondition(onHold.currentChecking == 196_000)
    precondition(!onHold.flows.contains { $0.name.hasPrefix("Pending") })
    precondition(onHold.automaticBudget!.spending == 2_000)
    onHold.advance(to: onHold.today.plus(6))
    precondition(onHold.currentChecking == 196_000 && onHold.flows.first?.amount == 196_000)
    post(&p, "z", -2_000)
    precondition(p.automaticBudget!.spending == 2_000 && p.flows.first?.amount == 198_000)
    // Disconnecting afterwards leaves the balance alone.
    p.unlinkBank()
    precondition(p.currentChecking == 198_000 && p.automaticBudget!.spending == 2_000)
    var edited = p.settlements[0]
    edited.amount = -2_500
    p.settle(edited)
    // The bank listed $20, so $25 is another payment that hasn't left yet.
    precondition(p.settlements[0].bankEntry == nil && p.automaticBudget!.spending == 4_000)
    precondition(p.currentChecking == 195_500)
    link(&p, balance: 198_000)
    precondition(waiting(p) == [-2_500] && p.automaticBudget!.spending == 4_000)

    // The bank lists it first. Recording it takes it back out of spending.
    var q = shared()
    link(&q, balance: 198_000)
    post(&q, "z", -2_000, day(1, 3))
    precondition(q.automaticBudget!.spending == 4_000)
    q.settle(paid)
    precondition(q.settlements[0].bankEntry == "z")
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
      // "Already out of my bank" has nothing left to wait for.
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

  static func row(_ id: String, _ name: String, _ cents: Int, _ date: Date = day(1, 4))
    -> BankTransaction
  {
    BankTransaction(id: id, account: "a", date: date, name: name, amount: cents, pending: false)
  }

  // Purchases and payments look for the bank's entries together. The best name wins,
  // then the closest day, whatever was entered first.
  static func competingForOneEntry() {
    func owing() -> Plan {
      var p = plan()
      p.expenses = [
        bill("Dinner", 60_000, by: 1, [0: 50_000, 1: 10_000], on: day(1, 2)),
        bill("Taxi", 4_000, by: 2, [0: 2_000, 2: 2_000], on: day(1, 2)),
      ]
      link(&p, balance: 200_000)
      return p
    }
    func paid(_ member: Int, _ amount: Int = -2_000, on date: Date = day(1, 4)) -> Settlement {
      Settlement(date: date, member: member, amount: amount, method: .checking)
    }

    // The entry names Priya, so a purchase for the same amount leaves it alone.
    var p = owing()
    p.record(p.newCharge(on: .checking, name: "Coffee Shop", amount: 2_000))
    p.settle(paid(1))
    p.receiveTransactions([row("z", "ZELLE TO PRIYA", -2_000)], for: .checking)
    precondition(p.settlements[0].bankEntry == "z" && p.charges[0].bankEntry == nil)
    p.receiveTransactions([row("c", "COFFEE SHOP 12", -2_000)], for: .checking)
    precondition(p.settlements[0].bankEntry == "z" && p.charges[0].bankEntry == "c")
    // It works the other way around too.
    var c = owing()
    c.settle(paid(1))
    c.record(c.newCharge(on: .checking, name: "Coffee Shop", amount: 2_000))
    c.receiveTransactions([row("c", "COFFEE SHOP 12", -2_000)], for: .checking)
    precondition(c.settlements[0].bankEntry == nil && c.charges[0].bankEntry == "c")

    // Two payments for the same amount. The one it names takes it.
    var q = owing()
    q.settle(paid(1))
    q.settle(paid(2))
    q.receiveTransactions([row("s", "ZELLE TO SAM", -2_000)], for: .checking)
    precondition(q.settlements.map(\.bankEntry) == [nil, "s"])
    // Without a name, the closest day takes it.
    var days = owing()
    days.settle(paid(1, on: day(1, 1)))
    days.settle(paid(2, on: day(1, 3)))
    days.receiveTransactions([row("s", "P2P 4411", -2_000)], for: .checking)
    precondition(days.settlements.map(\.bankEntry) == [nil, "s"])

    // Without a name, a payment app is more likely a payback than a purchase.
    var zelle = owing()
    zelle.record(zelle.newCharge(on: .checking, name: "Coffee Shop", amount: 2_000))
    zelle.settle(paid(1))
    zelle.receiveTransactions([row("z", "ZELLE 4411", -2_000)], for: .checking)
    precondition(zelle.settlements[0].bankEntry == "z" && zelle.charges[0].bankEntry == nil)

    // Moving money between your own accounts never pays anyone back, unless it names them.
    var t = owing()
    t.settle(paid(1, -50_000))
    t.receiveTransactions(
      [row("save", "TRANSFER FROM CHECKING TO SAVINGS", -50_000)], for: .checking)
    precondition(t.settlements[0].bankEntry == nil && t.unreportedSettlements.count == 1)
    t.receiveTransactions([row("v", "VENMO TRANSFER", -50_000)], for: .checking)
    precondition(t.settlements[0].bankEntry == nil)
    t.receiveTransactions([row("p", "ONLINE TRANSFER TO PRIYA", -50_000)], for: .checking)
    precondition(t.settlements[0].bankEntry == "p" && t.unreportedSettlements.isEmpty)

    // Recorded while disconnected. The entry was already here when you reconnect.
    for method in [Settlement.Method.checking, .bank] {
      var r = plan()
      r.expenses = [bill("Dinner", 4_000, by: 1, [0: 2_000, 1: 2_000], on: day(1, 2))]
      link(&r, balance: 198_000)
      r.receiveTransactions([row("z", "ZELLE TO PRIYA", -2_000)], for: .checking)
      r.unlinkBank()
      var payment = paid(1)
      payment.method = method
      payment.toChecking = method == .checking
      r.settle(payment)
      precondition(r.settlements[0].bankEntry == nil)
      link(&r, balance: 198_000)
      precondition(r.settlements[0].bankEntry == "z" && waiting(r).isEmpty)
      precondition(r.automaticBudget!.spending == 2_000 && r.flows.first?.amount == 198_000)
    }
  }

  // A payment that changes lets go of an entry it no longer fits, and whatever is
  // waiting gets a chance at it.
  static func changedPayments() {
    var p = plan()
    p.expenses = [bill("Dinner", 4_000, by: 1, [0: 2_000, 1: 2_000], on: day(1, 2))]
    link(&p, balance: 198_000)
    p.settle(Settlement(date: day(1, 4), member: 1, amount: -2_000, method: .checking))
    p.receiveTransactions([row("z", "ZELLE", -2_000)], for: .checking)
    precondition(p.settlements[0].bankEntry == "z" && p.automaticBudget!.spending == 2_000)
    let matched = p
    func change(_ plan: Plan, _ edit: (inout Settlement) -> Void) -> Plan {
      var plan = plan
      var payment = plan.settlements[0]
      edit(&payment)
      plan.settle(payment)
      return plan
    }
    let larger: (inout Settlement) -> Void = { $0.amount = -5_000 }
    let cash: (inout Settlement) -> Void = {
      $0.method = .cash
      $0.toChecking = false
    }
    let other = change(p, larger)
    precondition(other.settlements[0].bankEntry == nil && waiting(other) == [-5_000])
    precondition(other.automaticBudget!.spending == 4_000, "The bank's $20 is unexplained again")
    let back = change(other) { $0.amount = -2_000 }
    precondition(back.settlements[0].bankEntry == "z" && back.automaticBudget == p.automaticBudget)

    // A purchase for the same amount was waiting for it.
    p.record(p.newCharge(on: .checking, name: "Lamp", amount: 2_000))
    precondition(p.charges[0].bankEntry == nil && p.automaticBudget!.spending == 4_000)
    for edit in [larger, cash] {
      let freed = change(p, edit)
      precondition(freed.charges[0].bankEntry == "z" && freed.settlements[0].bankEntry == nil)
      precondition(freed.automaticBudget!.spending == 4_000, "Your share and the lamp, once each")
    }

    // Changing or removing it gives the same totals before and after disconnecting.
    let elsewhere: (inout Settlement) -> Void = {
      $0.method = .bank
      $0.toChecking = false
    }
    for edit in [
      larger, cash, elsewhere, { $0.date = day(12, 1) }, { $0.date = day(1, 3) },
      { $0.note = "Thanks" },
    ] {
      var before = change(matched, edit)
      before.unlinkBank()
      var after = matched
      after.unlinkBank()
      after = change(after, edit)
      precondition(before.currentChecking == after.currentChecking)
      precondition(before.automaticBudget == after.automaticBudget)
    }
    // The other way around: it left checking all along, so saying so changes nothing.
    for start in [elsewhere, { $0.date = day(1, 3) }] {
      var p = change(matched, start)
      p.unlinkBank()
      let left = p.currentChecking
      p = change(p) {
        $0.method = .checking
        $0.toChecking = true
        $0.date = day(1, 4)
      }
      precondition(left == 198_000 && p.currentChecking == left)
      precondition(p.settlements[0].bankEntry == "z")
    }

    // A hold from before you recorded it posts under a new ID on its own day.
    var late = plan()
    late.expenses = [bill("Dinner", 4_000, by: 1, [0: 2_000, 1: 2_000], on: day(1, 2))]
    link(&late, balance: 200_000)
    post(&late, "h1", -2_000, day(1, 2), pending: true)
    late.settle(Settlement(date: day(1, 4), member: 1, amount: -2_000, method: .checking))
    precondition(late.settlements[0].bankEntry == "h1")
    var same = late
    late.feed.records["h1"]?.missingSince = late.today
    post(&late, "p1", -2_000, day(1, 2))
    precondition(late.settlements[0].bankEntry == "p1" && late.automaticBudget!.spending == 2_000)
    precondition(!late.flows.contains { $0.name.hasPrefix("Pending") })
    // Or under the same ID for more. It's the same payment, so it follows the bank.
    post(&same, "h1", -2_500, day(1, 2))
    precondition(same.settlements[0].bankEntry == "h1" && same.settlements[0].amount == -2_500)
    precondition(same.unreportedSettlements.isEmpty && same.automaticBudget!.spending == 2_000)

    var before = matched
    before.removeSettlement(matched.settlements[0].id)
    before.unlinkBank()
    var after = matched
    after.unlinkBank()
    after.removeSettlement(matched.settlements[0].id)
    precondition(before.currentChecking == 198_000 && after.currentChecking == 198_000)
    precondition(before.automaticBudget == after.automaticBudget)

    // Only a hold when you disconnected. Removing the payment leaves one hold behind.
    var held = plan()
    held.expenses = [bill("Dinner", 4_000, by: 1, [0: 2_000, 1: 2_000], on: day(1, 2))]
    link(&held, balance: 100_000)
    held.settle(Settlement(date: held.today, member: 1, amount: -2_000, method: .checking))
    post(&held, "h", -2_000, pending: true)
    precondition(held.settlements[0].bankEntry == "h")
    held.unlinkBank()
    precondition(held.currentChecking == 98_000)
    func low(_ p: Plan) -> Int { p.flows.map { $0.balance }.min()! }
    let projected = low(held)
    held.removeSettlement(held.settlements[0].id)
    precondition(held.currentChecking == 100_000 && low(held) == projected)

    // Money on its way to you wasn't in the balance, so nothing changes without it.
    var coming = plan()
    var dinner = coming.newCharge(on: .cash, name: "Dinner", amount: 4_000)
    dinner.overrideShare = Split(people: [0, 1])
    coming.record(dinner)
    link(&coming, balance: 100_000)
    coming.settle(Settlement(date: coming.today, member: 1, amount: 2_000, method: .checking))
    post(&coming, "in", 2_000, pending: true)
    precondition(coming.settlements[0].bankEntry == "in")
    coming.unlinkBank()
    precondition(coming.currentChecking == 100_000)
    var earlier = coming.settlements[0]
    earlier.date = day(1, 3)
    var moved = coming
    moved.settle(earlier)
    precondition(moved.currentChecking == 100_000)
    coming.removeSettlement(coming.settlements[0].id)
    precondition(coming.currentChecking == 100_000)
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

    // Only what is late and still open moves. What you already settled stays put.
    var late = plan()
    late.charges = [day(12, 15), day(1, 2), day(1, 20)].map {
      var c = late.newCharge(on: .cash, name: "Bill", amount: 5_000)
      c.overrideShare = Split(people: [1])
      c.dueDate = $0
      return c
    }
    late.settlements = [Settlement(date: day(1, 1), member: 1, amount: 5_000)]
    late.carry(1)
    precondition(late.charges.map(\.dueDate) == [day(12, 15), day(2, 4), day(1, 20)])
    precondition(late.receivables.map(\.date) == [day(1, 20), day(2, 4)])
    precondition(late.receivables.map(\.amount) == [5_000, 5_000])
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
        let known = p.members.first { $0.id == member }!
        let statement = MemberStatement.make(from: p, for: known)
        precondition(
          statement.map { $0.balance + MemberStatement.outside(book, for: known) }
            ?? book.balance(person) == book.balance(person), "\(label): statement")
      }
    }
    // The event page, each person's page and Tabs show the same amounts.
    for ledger in ledgers {
      let pairs = book.pairs(ledger)
      for pair in pairs {
        precondition(book.part(pair.person, in: .event(ledger.id)).total == pair.amount, label)
      }
      precondition(
        pairs.reduce(0) { $0 + $1.amount } == book.position(ledger), "\(label): your position")
      // Whatever is left after your own amounts is between the others.
      var rest = book.view(ledger)
      let numbers = Dictionary(uniqueKeysWithValues: rest.people.map { ($0.sharingID, $0.id) })
      guard let mine = book.you(in: ledger) else { continue }
      for pair in pairs {
        guard let them = numbers[pair.person.id] else { continue }
        rest.entries.append(
          Entry(
            name: "Pay", kind: .transfer, payer: pair.amount > 0 ? them : mine,
            recipient: pair.amount > 0 ? mine : them, amount: abs(pair.amount)))
      }
      let others = book.between(ledger)
      precondition(others.allSatisfy { $0.payer != mine && $0.recipient != mine }, label)
      rest.entries += others
      precondition(rest.balances.values.allSatisfy { $0 == 0 }, "\(label): then all are even")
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
    precondition(event.suggestions().count == 1)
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

  // Money can go around a group through purchases and bills in the plan, the event's own
  // entries, or both. Every page has to say the same thing before and after.
  static func circles() {
    func amounts(_ p: Plan, _ event: Ledger) -> [Int] {
      let book = TabBook(p, [event])
      check(p, [event], "circle")
      return [priya, sam].map { member in book.balance(book.people.first { $0.name == member.name }!) }
    }
    func coffee(_ event: Ledger) -> Ledger {
      var event = event
      event.save(Entry(name: "Coffee", payer: 0, amount: 1_000, weights: [0: 1, 1: 1]))
      return event
    }
    for mixed in [false, true] {
      var p = plan()
      var event = Ledger(name: "Cabin", kind: .travel, people: p.members)
      var cabin = p.newCharge(on: .cash, name: "Cabin", amount: 3_000)
      cabin.overrideShare = Split(people: [1])
      cabin.event = event.id
      p.record(cabin)
      p.expenses = [bill("Food", 3_000, by: 2, [0: 3_000], due: day(1, 10), event: event.id)]
      if mixed {
        event.save(Entry(name: "Direct", kind: .transfer, payer: 1, recipient: 2, amount: 3_000))
      } else {
        p.expenses.append(bill("Boat", 3_000, by: 1, [2: 3_000], event: event.id))
      }
      let checking = p.currentChecking
      // The group is even. Your budget still expects both amounts, and every page says so.
      precondition(TabBook(p, [event]).isEven(event) && TabBook(p, [event]).position(event) == 0)
      precondition(amounts(p, event) == [3_000, -3_000])
      precondition(p.receivables.map(\.amount).sorted() == [-3_000, 3_000])
      // A later cost only adds itself, whether or not you cleared the circle first.
      precondition(amounts(p, coffee(event)) == [3_500, -3_000])
      let open = p
      p.evenOut(coffee(event), in: [coffee(event)])
      precondition(p.settlements.isEmpty, "Only an even group can be evened out")
      p.evenOut(event, in: [event])
      precondition(p.settlements.map(\.amount).sorted() == [-3_000, 3_000])
      precondition(p.settlements.allSatisfy { $0.note!.contains("Cabin") && !$0.toChecking })
      precondition(amounts(p, event) == [0, 0] && p.receivables.isEmpty)
      precondition(p.currentChecking == checking && p.spent == open.spent)
      precondition(TabBook(p, [event]).isEven(event) && TabBook(p, [event]).pairs(event).isEmpty)
      precondition(amounts(p, coffee(event)) == [500, 0], "A later cost only adds itself")
      precondition(TabBook(p, [coffee(event)]).between(coffee(event)).isEmpty)
      p.evenOut(event, in: [event])
      precondition(p.settlements.count == 2, "Nothing is left to clear")
      // It shows in both histories, and never as money someone paid.
      let book = TabBook(p, [event])
      for person in book.people {
        let row = book.rows(person).last!
        precondition(row.kind == .evened && row.paid == .none && row.running == 0)
        precondition(row.event == "Cabin" && row.note != nil)
      }
      // Linked checking has nothing to wait for or match.
      var linked = p
      link(&linked, balance: 200_000)
      post(&linked, "z", -3_000)
      precondition(linked.settlements.allSatisfy { $0.bankEntry == nil } && waiting(linked) == [])
      precondition(linked.unreportedSettlements.isEmpty)
      // Removing one opens the circle again for everyone.
      var removed = p
      removed.removeSettlement(p.settlements[0].id)
      precondition(removed.settlements.isEmpty && amounts(removed, event) == [3_000, -3_000])
      // Deleting the event keeps what was cleared. Then each amount stands alone.
      p.forgetEvent(event.id)
      check(p, [], "circle deleted")
      precondition([1, 2].map(p.balance) == [0, 0] && p.receivables.isEmpty)
      p.removeSettlement(p.settlements.first { $0.member == 1 }!.id)
      precondition([1, 2].map(p.balance) == [3_000, 0])
    }

    // The event's own entries even out by themselves, and a later cost starts again.
    let p = plan()
    var own = Ledger(name: "Boat", kind: .travel, people: p.members)
    own.save(Entry(name: "Fuel", payer: 0, amount: 3_000, weights: [1: 1]))
    own.save(Entry(name: "Food", payer: 2, amount: 3_000, weights: [0: 1]))
    precondition(own.evened.isEmpty && amounts(p, own) == [3_000, -3_000])
    own.save(Entry(name: "Direct", kind: .transfer, payer: 1, recipient: 2, amount: 3_000))
    precondition(own.evened.count == 3 && amounts(p, own) == [0, 0])
    precondition(amounts(p, coffee(own)) == [500, 0])
    // A purchase with the event's label can't undo that or join in.
    var q = p
    q.expenses = [bill("Snacks", 1_000, by: 2, [0: 1_000], event: own.id)]
    precondition(amounts(q, own) == [0, -1_000] && q.receivables.map(\.amount) == [-1_000])

    // Someone you only know from the event joins your people when you clear a circle.
    var r = plan()
    let noor = Member(id: 5, name: "Noor")
    var trip = Ledger(name: "Trip", kind: .travel, people: r.members + [noor])
    r.expenses = [bill("Food", 3_000, by: 2, [0: 3_000], event: trip.id)]
    trip.save(Entry(name: "Hotel", payer: 0, amount: 3_000, weights: [5: 1]))
    trip.save(Entry(name: "Direct", kind: .transfer, payer: 5, recipient: 2, amount: 3_000))
    precondition(TabBook(r, [trip]).isEven(trip) && TabBook(r, [trip]).pairs(trip).count == 2)
    r.evenOut(trip, in: [trip])
    precondition(r.members.last!.name == "Noor" && r.settlements.count == 2)
    precondition(TabBook(r, [trip]).totals == (0, 0) && r.receivables.isEmpty)
    check(r, [trip], "circle with a guest")
  }

  // Any mix of purchases, bills, events and payments has to agree everywhere, and
  // the app can never save a book that a backup refuses.
  static func randomBooks() throws {
    var dice = Dice(state: 41)
    func n(_ range: ClosedRange<Int>) -> Int { Int.random(in: range, using: &dice) }
    var done = [String: Int]()
    for round in 0..<150 {
      var book = BudgetBook.personal(on: day(1, 4))
      var p = plan()
      var ledgers = [trip(p), trip(p)]
      ledgers[1].people[0].sharingID = ledgers[0].people[0].sharingID
      let noor = ledgers[0].people[0].sharingID
      let me = p.members[0].sharingID
      func event() -> UUID? { ([nil] + ledgers.map(\.id))[n(0...ledgers.count)] }
      func save(_ draft: ExpenseDraft) {
        guard draft.problem == nil else { return }
        let preview = draft.shares(p)
        let paid = draft.payerIsYou
        draft.save(to: &p, &ledgers)
        let saved =
          paid
          ? p.charges.first { $0.id == draft.id }!.allocations
          : p.expenses.first { $0.id == draft.id }!.shares
        for member in p.members {
          precondition(saved[member.id] ?? 0 == preview[member.sharingID] ?? 0, "Preview is exact")
        }
      }
      for step in 0..<n(6...14) {
        let people = TabBook(p, ledgers).people
        let person = people[n(0...people.count - 1)]
        let edit: String
        switch n(0...15) {
        case 0...4:
          edit = "expense"
          var d = ExpenseDraft(p, with: person.id)
          d.name = "Bill \(step)"
          d.note = step == 2 ? String(repeating: "é", count: 3_000) : "Note"
          d.amount = n(1...20_000)
          d.payer = [me, me, priya.sharingID, sam.sharingID, noor][n(0...4)]
          d.card = [.checking, .cash, .primary][n(0...2)]
          d.people = [me, person.id, [priya.sharingID, sam.sharingID, noor][n(0...2)]]
          d.event = event()
          d.due = day(1, n(4...28))
          if n(0...3) == 0 {
            d.currency = "EUR"
            d.rate = n(5_000...30_000)
          }
          if n(0...1) == 0 {
            d.change(to: ExpenseDraft.Mode.allCases[n(1...3)])
            if d.mode == .shares { for id in d.people { d.values[id] = n(0...3) } }
          }
          save(d)
        case 5:
          edit = "change expense"
          if let charge = p.charges.first(where: p.canEditAsSplit), n(0...1) == 0 {
            var d = ExpenseDraft(p, editing: charge)
            d.payer = n(0...1) == 0 ? me : person.id
            if d.mode == .equal { d.amount = n(1...9_000) }
            save(d)
          } else if let bill = p.expenses.first {
            var d = ExpenseDraft(p, editing: bill)
            if d.mode == .equal { d.people.formSymmetricDifference([person.id]) }
            save(d)
          }
        case 6:
          edit = "refund"
          if let charge = p.charges.first(where: { $0.amount > 0 && !p.hasRefund($0) }) {
            precondition(p.refund(charge.id))
          }
        case 7...8:
          edit = "settle"
          // Part, all or more than the balance, everywhere or in one place.
          let place: TabScope? = n(0...2) == 0 ? event().map { .event($0) } : nil
          let terms = SettleTerms(p, ledgers, with: person, in: place)
          guard terms.owed != 0 else { continue }
          let part = max(1, abs(terms.owed) * n(1...6) / 4) * terms.owed.signum()
          let method = [Settlement.Method.checking, .cash, .bank][n(0...2)]
          let left = terms.left(after: part)
          terms.save(
            Settlement(
              date: day(1, n(1...4)), toChecking: method == .checking, member: 0, amount: part,
              method: method), to: &p)
          let after = TabBook(p, ledgers)
          precondition(after.balance(person) == left.total, "A payment counts once")
          if let place { precondition(after.part(person, in: place).total == left.here) }
        case 9:
          edit = "change payment"
          if let payment = p.settlements.first(where: { $0.amount != 0 && $0.method != .group }) {
            let member = p.members.first { $0.id == payment.member }!
            let person = TabBook(p, ledgers).person(member.sharingID)!
            let terms = SettleTerms(p, ledgers, with: person, editing: payment)
            var changed = payment
            if n(0...2) > 0 { changed.amount = n(1...9_000) * payment.amount.signum() }
            changed.method = [.checking, .cash][n(0...1)]
            changed.toChecking = changed.method == .checking
            let left = terms.left(after: changed.amount)
            terms.save(changed, to: &p)
            precondition(TabBook(p, ledgers).balance(person) == left.total, "Edits count once")
          }
        case 10:
          edit = "remove payment"
          if let payment = p.settlements.first { p.removeSettlement(payment.id) }
        case 11:
          edit = "clear"
          let tabs = TabBook(p, ledgers)
          if let person = tabs.people.first(where: tabs.offsets) {
            SettleTerms(p, ledgers, with: person).save(
              Settlement(date: p.today, toChecking: false, member: 0, amount: 0), to: &p)
            precondition(!TabBook(p, ledgers).offsets(person))
          }
          for ledger in ledgers { p.evenOut(ledger, in: ledgers) }
        case 12:
          edit = "carry"
          p.carry(n(1...2))
        case 13:
          edit = "card split"
          p.cardSplits[.primary] = Split(people: [0, 1, 2], custom: [0: 50, 1: 30, 2: 20])
            .toggling(n(1...2))
        case 14:
          edit = "bank"
          if p.feed.linked { p.unlinkBank() } else { link(&p, balance: 200_000) }
          let row = p.settlements.last?.amount ?? -2_000
          if p.feed.linked && row != 0 { post(&p, "r\(step)", row, day(1, 4)) }
        default:
          edit = "people"
          let guest = n(0...1) == 0 ? noor : UUID()
          p.join(guest, name: "Guest")
          p.setHousehold(p.members.filter { $0.id != n(1...4) })
        }
        done[edit, default: 0] += 1
        check(p, ledgers, "round \(round), \(edit)")
        book.plan = p
        book.ledgers = ledgers
        book.finances.reconcile(p.members.map(\.id))
        do { _ = try BudgetBackup.prepare(book) } catch {
          preconditionFailure("round \(round): a backup refused the book after: \(edit)")
        }
      }
      for person in TabBook(p, ledgers).people {
        let terms = SettleTerms(p, ledgers, with: person)
        guard terms.owed != 0 || TabBook(p, ledgers).offsets(person) else { continue }
        terms.save(Settlement(date: p.today, member: 0, amount: terms.owed, method: .cash), to: &p)
      }
      check(p, ledgers, "round \(round) settled")
      let tabs = TabBook(p, ledgers)
      precondition(tabs.totals == (0, 0) && p.receivables.isEmpty, "Paid in full is settled")
      for ledger in ledgers {
        precondition(tabs.position(ledger) == 0, "Paying in full settles each event with you")
      }
      while let ledger = ledgers.popLast() {
        p.forgetEvent(ledger.id)
        check(p, ledgers, "round \(round) deleted")
        book.plan = p
        book.ledgers = ledgers
        book.finances.reconcile(p.members.map(\.id))
        _ = try BudgetBackup.prepare(book)
      }
    }
    precondition(done.count == 11 && done.values.allSatisfy { $0 > 40 }, "\(done)")
  }

  // Three edits that used to leave a book no backup would accept.
  static func savedBooksBackUp() throws {
    var book = BudgetBook.personal(on: day(1, 4))
    func check(_ p: Plan, _ ledgers: [Ledger] = []) throws {
      book.plan = p
      book.ledgers = ledgers
      book.finances.reconcile(p.members.map(\.id))
      _ = try BudgetBackup.prepare(book)
    }
    // Changing who shares a card split starts an even split again.
    var p = plan()
    let custom = Split(people: [0, 1, 2], custom: [0: 50, 1: 30, 2: 20])
    precondition(custom.toggling(2) == Split(people: [0, 1]))
    precondition(Split(people: [0, 1], custom: [0: 50, 1: 50]).toggling(2).custom == nil)
    precondition(Split(people: [0, 1], otherPercent: 30).toggling(2).otherPercent == nil)
    p.cardSplits[.primary] = custom.toggling(2)
    let charge = p.newCharge(on: .primary, name: "Lamp", amount: 9_000)
    p.record(charge)
    precondition(p.charges[0].allocations == [0: 4_500, 1: 4_500])
    try check(p)

    // Clear Home against an event, then delete the event.
    p = plan()
    let trip = Ledger(name: "Trip", kind: .travel, people: p.members)
    p.expenses = [bill("Snacks", 2_000, by: 1, [0: 2_000])]
    var fuel = p.newCharge(on: .cash, name: "Fuel", amount: 2_000)
    fuel.overrideShare = Split(people: [1])
    fuel.event = trip.id
    p.record(fuel)
    let person = TabBook(p, [trip]).people[0]
    precondition(TabBook(p, [trip]).offsets(person))
    SettleTerms(p, [trip], with: person).save(
      Settlement(date: p.today, toChecking: false, member: 0, amount: 0), to: &p)
    precondition(p.settlements.count == 1 && p.settlements[0].events == [trip.id: 2_000])
    precondition(p.settlements[0].entries == nil && !TabBook(p, [trip]).offsets(person))
    try check(p, [trip])
    p.forgetEvent(trip.id)
    precondition(p.settlements.isEmpty && p.balance(for: 1) == 0)
    try check(p)

    // A rate can't turn a valid amount into dollars the app can't hold.
    var gold = ExpenseDraft(p, with: priya.sharingID)
    gold.name = "Gold"
    gold.amount = 999_999_999
    gold.currency = "XAU"
    gold.rate = 2_000_000
    precondition(gold.foreign!.valid && gold.problem == .currency)
    gold.rate = 10_000
    precondition(gold.problem == nil)
    // Long notes keep whole characters.
    gold.note = String(repeating: "👩‍👩‍👧", count: 1_000)
    for payer in [gold.you, priya.sharingID] {
      var q = p
      var none = [Ledger]()
      gold.payer = payer
      gold.save(to: &q, &none)
      let note = payer == gold.you ? q.charges[0].note! : q.expenses[0].note!
      precondition(note.utf8.count > 4_000 && note.allSatisfy { $0 == "👩‍👩‍👧" })
      try check(q)
    }
    // An event refuses what a backup would.
    var event = trip
    event.save(Entry(name: "Yacht", payer: 0, amount: 1_000_000_000, weights: [1: 1]))
    event.save(Entry(date: .distantPast, name: "Old", payer: 0, amount: 1, weights: [1: 1]))
    precondition(event.entries.isEmpty)
    p.settle(Settlement(date: p.today, member: 1, amount: 0))
    p.settle(Settlement(date: p.today, member: 9, amount: 100))
    precondition(p.settlements.isEmpty, "A payment has to say something about someone you know")
  }

  // Changing a payment keeps what it was for.
  static func editingPayments() {
    var p = plan()
    var home = p.newCharge(on: .cash, name: "Groceries", amount: 5_000)
    home.overrideShare = Split(people: [1])
    p.record(home)
    var trip = Ledger(name: "Trip", kind: .travel, people: p.members)
    trip.save(Entry(name: "Hotel", payer: 0, amount: 7_000, weights: [1: 1]))
    let person = TabBook(p, [trip]).people[0]
    func parts(_ p: Plan, _ ledgers: [Ledger]) -> [Int] {
      TabBook(p, ledgers).parts(person).map(\.total)
    }
    precondition(parts(p, [trip]) == [5_000, 7_000])

    // Paid for the trip, then changed from your list of payments.
    let terms = SettleTerms(p, [trip], with: person, in: .event(trip.id))
    precondition(terms.owed == 7_000 && terms.event == "Trip")
    precondition(terms.result(7_000) == "That settles Trip. Owes you $50.00 in all.")
    precondition(terms.result(6_000) == "Priya will still owe you $10.00 for Trip.")
    var q = p
    terms.save(Settlement(date: q.today, member: 0, amount: 7_000, method: .cash), to: &q)
    precondition(parts(q, [trip]) == [5_000, 0])
    var edit = SettleTerms(q, [trip], with: person, editing: q.settlements[0])
    precondition(edit.scope == .event(trip.id) && edit.owed == 7_000)
    var smaller = q.settlements[0]
    smaller.amount = 6_000
    edit.save(smaller, to: &q)
    precondition(parts(q, [trip]) == [5_000, 1_000] && q.settlements.count == 1)
    var larger = q.settlements[0]
    larger.amount = 8_000
    SettleTerms(q, [trip], with: person, editing: q.settlements[0]).save(larger, to: &q)
    precondition(parts(q, [trip]) == [5_000, -1_000], "Extra is a credit in the same event")

    // Paid for everything, then the event is deleted. Its share stays covered.
    q = p
    let all = SettleTerms(q, [trip], with: person)
    precondition(all.owed == 12_000 && all.scope == nil)
    precondition(all.result(12_000) == "That settles everything between you.")
    all.save(Settlement(date: q.today, member: 0, amount: 12_000, method: .cash), to: &q)
    q.forgetEvent(trip.id)
    precondition(parts(q, []) == [0])
    edit = SettleTerms(q, [], with: person, editing: q.settlements[0])
    precondition(edit.owed == 12_000 && edit.result(12_000) == "That settles everything between you.")
    precondition(edit.result(11_900) == "Priya will still owe you $1.00.")
    smaller = q.settlements[0]
    smaller.amount = 11_900
    edit.save(smaller, to: &q)
    precondition(parts(q, []) == [100] && q.settlements[0].entries == [trip.id: 7_000])
    // A payment smaller than the deleted share never invents a balance.
    smaller = q.settlements[0]
    smaller.amount = 3_000
    edit.save(smaller, to: &q)
    precondition(parts(q, []) == [5_000] && q.settlements[0].entries == [trip.id: 3_000])
    // Changing only the note leaves everything else alone.
    var noted = q.settlements[0]
    noted.note = "Cash at the airport"
    SettleTerms(q, [], with: person, editing: noted).save(noted, to: &q)
    precondition(q.settlements[0].entries == [trip.id: 3_000] && q.settlements[0].note != nil)
  }

  // One person, one tab, wherever you type their name.
  static func names() {
    var p = plan()
    let trip = trip(p)
    let noor = trip.people[0].sharingID
    let book = TabBook(p, [trip])
    precondition(book.person(named: " noor ")?.id == noor && book.person(named: "Noor")?.member == nil)
    precondition(book.person(named: "PRIYA")?.member == 1 && book.person(named: "Lee") == nil)
    // A stray space doesn't make a new name, in an event or at home.
    var spaced = trip
    spaced.people[0].name = "Noor "
    precondition(spaced.valid && TabBook(p, [spaced]).person(named: "Noor")?.id == noor)
    spaced.join(Member(id: 0, name: "noor", sharingID: UUID()))
    precondition(spaced.people.last!.name == "noor 2" && spaced.valid)
    var home = p
    home.members[1].name = "Priya "
    precondition(home.uniqueName("priya") == "priya 2")
    let known = book.person(named: "Noor")!
    p.join(known.id, name: known.name)
    let after = TabBook(p, [trip])
    precondition(after.people.filter { $0.name == "Noor" }.count == 1 && after.guests.isEmpty)
    precondition(after.balance(after.person(noor)!) == 10_000)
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
    let preview = d.shares(p)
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
    precondition(quick.quick == .you && quick.shares(p) == [me: 700])
    quick.theyOweAll()
    precondition(quick.quick == .other || quick.people.isEmpty)
    quick.people = [priya.sharingID]
    precondition(quick.quick == .they && quick.shares(p) == [priya.sharingID: 700])
    quick.splitEqually()
    precondition(quick.people == [me, priya.sharingID])
    precondition(quick.sentence(TabBook(p, ledgers)) == "Priya owes you $3.50.")
    quick.payer = priya.sharingID
    precondition(quick.sentence(TabBook(p, ledgers)) == "You owe Priya $3.50.")
    quick.people = [priya.sharingID]
    precondition(quick.problem == .nobody && quick.sentence(TabBook(p, ledgers)).contains("nothing changes"))
    quick.payer = me
    quick.people = [me]
    precondition(quick.problem == .nobody)
    quick.people = [me, priya.sharingID, sam.sharingID]
    quick.amount = 900
    precondition(quick.sentence(TabBook(p, ledgers)) == "Priya and Sam each owe you $3.00.")
    quick.change(to: .amounts)
    quick.values[me] = 100
    precondition(quick.sentence(TabBook(p, ledgers)) == "$2.00 left to assign")
    quick.values[me] = 0
    quick.values[sam.sharingID] = 600
    precondition(
      quick.sentence(TabBook(p, ledgers)) == "Priya owes you $3.00 and Sam owes you $6.00.")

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
    precondition(party.people.count == 4 && party.roster(TabBook(p, ledgers)).count == 4)
    party.added = [lee]
    party.name = "Party"
    party.amount = 9_000
    party.people = [me, noor.sharingID, lee.id]
    party.payer = noor.sharingID
    precondition(party.shares(p).count == 3 && p.members.count == 3)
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
    // The estimate is split in its own currency. A few cents can't show it was even.
    for amount in [100, 1_000] {
      var yen = Entry(
        name: "Tea", kind: .estimate, payer: 2, amount: amount, currency: "JPY", exchange: 67,
        weights: [2: 100, 7: 100])
      let even = ExpenseDraft(p, paying: yen, in: ledgers[0])
      precondition(even.quick == .equal && even.people == [me, priya.sharingID])
      yen.treat = amount / 5
      yen.weights = [2: 100, 7: 300]
      let treated = ExpenseDraft(p, paying: yen, in: ledgers[0])
      precondition(treated.mode == .amounts && treated.left == 0)
      precondition(treated.values[priya.sharingID] == amount * 3 / 5)
    }
  }

  // What the bank brought in can be shared as it is, before anyone else exists.
  static func splittingImports() {
    var p = Plan.personal(on: day(1, 20))
    var ledgers = [Ledger]()
    var bought = p.newCharge(on: .primary, name: "Trattoria", amount: 8_000)
    bought.source = "SimpleFIN"
    bought.purchaseDate = day(1, 12)
    p.record(bought)
    precondition(p.splittable(5).map(\.name) == ["Trattoria"])
    // Typing the same amount days later is probably the same dinner.
    var typed = ExpenseDraft(p)
    typed.name = "Dinner out"
    typed.amount = 8_000
    precondition(typed.twin(p)?.charge?.id == bought.id)
    typed.date = day(2, 20)
    precondition(typed.twin(p) == nil)

    var split = ExpenseDraft(p, splitting: bought)
    precondition(split.fromBank && !split.existing && split.twin(p) == nil)
    let friend = TabPerson(id: UUID(), name: "Lee")
    split.added = [friend]
    split.people.insert(friend.id)
    insist(&split, friend.id)
    split.save(to: &p, &ledgers)
    precondition(p.expenses.isEmpty && p.charges[0].foreign == nil, "The bank says you paid")
    precondition(p.charges.count == 1 && p.charges[0].source == "SimpleFIN")
    precondition(p.charges[0].mine == 4_000 && p.charges[0].owed == 4_000)
    precondition(p.splittable(5).isEmpty && !p.canSplit(p.charges[0]))
  }

  // Try everything that would make a bank purchase something else.
  static func insist(_ draft: inout ExpenseDraft, _ other: UUID) {
    let (people, date) = (draft.people, draft.date)
    draft.youOweAll(other)
    precondition(draft.people == people, "Nothing changes, not even who shares it")
    draft.payer = other
    draft.currency = "EUR"
    draft.rate = 12_000
    draft.date = date.plus(-20)
    precondition(draft.payerIsYou && draft.foreign == nil && draft.date == date)
  }

  // One checking entry is one purchase, however the split is changed before it's saved.
  static func splittingChecking() {
    var p = plan()
    var none = [Ledger]()
    link(&p, balance: 200_000)
    p.receiveTransactions([row("m", "CORNER MARKET", -6_000, day(1, 2))], for: .checking)
    let entry = p.feed.records["m"]!.transaction
    let spent = p.automaticBudget!.spending
    precondition(spent == 6_000 && p.splittable(5).map(\.id) == ["m"])
    var split = ExpenseDraft(p, splitting: entry, with: priya.sharingID)
    precondition(split.fromBank && !split.isBlank)
    insist(&split, priya.sharingID)
    split.splitEqually()
    var saved = p
    split.save(to: &saved, &none)
    precondition(saved.charges.map(\.bankEntry) == ["m"] && saved.expenses.isEmpty)
    precondition(saved.automaticBudget!.spending == 3_000 && saved.balance(for: 1) == 3_000)
    precondition(saved.splittable(5).isEmpty && saved.use(of: entry) == .other)

    // An entry chosen by hand can still be changed or taken back.
    var typed = ExpenseDraft(p, with: priya.sharingID)
    precondition(typed.isBlank)
    typed.name = "Groceries"
    typed.amount = 6_000
    typed.bankEntry = "m"
    precondition(!typed.fromBank && typed.unmatched(p) == nil)
    // When the rest no longer fits it, say so. Saved like this, both count.
    for change in [
      { $0.youOweAll(priya.sharingID) }, { $0.card = .cash }, { $0.date = day(12, 10) },
      { $0.currency = "EUR" },
    ] as [(inout ExpenseDraft) -> Void] {
      var other = typed
      change(&other)
      precondition(other.unmatched(p)?.id == "m")
      var both = p
      other.save(to: &both, &none)
      precondition(both.openEntries().map(\.id) == ["m"])
    }
    typed.bankEntry = ""
    typed.youOweAll(priya.sharingID)
    precondition(typed.payer == priya.sharingID && typed.unmatched(p) == nil)
    // Editing it later follows the same rule.
    var edit = ExpenseDraft(saved, editing: saved.charges[0])
    precondition(!edit.fromBank && edit.unmatched(saved) == nil)
    edit.youOweAll(priya.sharingID)
    precondition(edit.unmatched(saved)?.id == "m")

    // Splitting the bank's copy of a planned cost still replaces the plan.
    var trip = Ledger(name: "Trip", kind: .travel, people: p.members)
    trip.entries = [
      Entry(name: "Hotel", kind: .estimate, payer: 0, amount: 20_000, weights: [0: 100, 1: 100])
    ]
    var hotel = p.newCharge(on: .primary, name: "HOTEL", amount: 20_000)
    hotel.source = "SimpleFIN"
    p.record(hotel)
    var trips = [trip]
    let paying = ExpenseDraft(p, paying: trip.entries[0], in: trip)
    let instead = paying.replaced(by: ExpenseDraft(p, splitting: paying.twin(p)!.charge!))
    precondition(instead.fromBank && instead.event == trip.id && instead.people == paying.people)
    instead.save(to: &p, &trips)
    precondition(trips[0].entries.isEmpty && TabBook(p, trips).view(trips[0]).planned == 0)
    precondition(p.charges.count == 1 && p.charges[0].event == trip.id)
  }

  // A guest's badge color doesn't come from their random id.
  static func guestColors() {
    var p = plan()
    let guest = Member(id: 9, name: "Noor", sharingID: UUID())
    let ledger = Ledger(name: "Trip", kind: .travel, people: [p.members[0], guest])
    let color = TabBook(p, [ledger]).guests.first?.tint
    precondition(color == 3, "You, Priya and Sam have the first three")
    p.setHousehold([p.members[0], priya])
    precondition(TabBook(p, [ledger]).guests.first?.tint == 2)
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
    // Nobody shares this one, and the split form can't save without someone.
    let own = p.newCharge(on: .checking, name: "Lunch", amount: 900)
    precondition(!p.canEditAsSplit(own) && ExpenseDraft(p, editing: own).problem == .nobody)

    precondition(d.duplicate(p) == "Dinner" && ExpenseDraft(p, editing: p.charges[0]).duplicate(p) == nil)
    splittingImports()
    splittingChecking()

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

    // One cent can't be shared, but both people are still on the bill.
    for payer in [me, priya.sharingID] {
      var cent = ExpenseDraft(p, with: priya.sharingID)
      cent.name = "Penny"
      cent.amount = 1
      cent.payer = payer
      cent.save(to: &p, &ledgers)
      var more =
        payer == me
        ? ExpenseDraft(p, editing: p.charges[0]) : ExpenseDraft(p, editing: p.expenses[0])
      precondition(more.people == [me, priya.sharingID] && more.quick == .equal)
      more.amount = 1_000
      precondition(more.shares(p) == [me: 500, priya.sharingID: 500])
    }

    // An entry you chose in dollars doesn't follow a purchase into another currency.
    link(&p, balance: 200_000)
    p.receiveTransactions([row("b", "HARDWARE", -5_000)], for: .checking)
    var abroad = ExpenseDraft(p, with: priya.sharingID)
    abroad.name = "Museum"
    abroad.amount = 4_800
    abroad.card = .checking
    abroad.bankEntry = "b"
    var home = p
    abroad.save(to: &home, &ledgers)
    precondition(home.charges[0].bankEntry == "b")
    abroad.currency = "EUR"
    abroad.rate = 12_000
    abroad.save(to: &p, &ledgers)
    precondition(p.charges[0].amount == 5_760 && p.charges[0].bankEntry == nil)
    p.receiveTransactions([row("m", "MUSEUM PARIS", -5_760)], for: .checking)
    precondition(p.charges[0].bankEntry == "m")
    ExpenseDraft(p, editing: p.charges[0]).save(to: &p, &ledgers)
    precondition(p.charges[0].bankEntry == "m", "Saving again keeps the match")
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

    // A repayment inside an event is a payment, not a bill you share.
    p.charges = []
    var trip = Ledger(name: "Trip", kind: .travel, people: p.members)
    trip.save(Entry(date: day(1, 2), name: "Hotel", payer: 0, amount: 7_500, weights: [1: 1]))
    trip.save(
      Entry(
        date: day(1, 3), name: "Paid back", kind: .transfer, payer: 1, recipient: 0, amount: 2_500))
    precondition(
      TabBook(p, [trip]).summary(person)
        == "Hi P, you owe $50.00.\nHotel, Jan 2 (Trip): your share $75.00 of $75.00.\nPaid so far: $25.00."
    )
    // Amounts that cancelled out aren't money anyone paid.
    p.settlements = [
      Settlement(
        date: day(1, 3), toChecking: false, member: 1, amount: 1_000, method: .group,
        entries: [trip.id: 1_000])
    ]
    let evened = TabBook(p, [trip]).summary(person)
    precondition(evened.contains("Evened out with the group: $10.00 off what you owe."))
    precondition(evened.contains("you owe $40.00") && evened.contains("Paid so far: $25.00."))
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
    // The app's own file is a property list, and it has to keep every new field.
    let file = PropertyListEncoder()
    file.outputFormat = .binary
    let saved = try PropertyListDecoder().decode(BudgetBook.self, from: file.encode(book))
    precondition(saved.plan.settlements[0].events == [trip.id: 1_000])
    precondition(saved.plan.settlements[0].entries == [trip.id: 1_500])
    precondition(saved.plan.expenses == book.plan.expenses && saved.plan.charges == book.plan.charges)
    let reopened = TabBook(saved.plan, saved.ledgers)
    precondition(reopened.people.map(reopened.balance) == before.people.map(before.balance))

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
