// SPDX-License-Identifier: MPL-2.0
import Foundation

@main struct MoneyChecks {
  static func main() throws {
    typing()
    paidFromChecking()
    paidWithCash()
    linkedChecking()
    connectingLater()
    disconnecting()
    choosingTheBankEntry()
    pendingTotalChanges()
    holdPostsUnderNewID()
    holdsThatChange()
    entriesThatBelongElsewhere()
    disconnectingLate()
    movingAndRemoving()
    try backups()
    try olderBudgetOpens()
    print("Money checks passed")
  }

  static func typing() {
    precondition(grouped(123_456_789, decimalComma: false) == "1,234,567.89")
    precondition(grouped(-929_005, decimalComma: false) == "-9,290.05")
    precondition(grouped(99_999, decimalComma: false) == "999.99" && grouped(0) == "")
    precondition(parse(grouped(929_000, decimalComma: false), decimalComma: false) == 929_000)
    let accepted: [(String, Int)] = [
      ("1200", 120_000), ("$1,200", 120_000), ("1,200.50", 120_050), (" 19.95 ", 1_995),
      ("1,234,567.89", 123_456_789), ("-40", -4_000), ("\u{2212}40", -4_000), ("0", 0),
      ("12.", 1_200), ("$ 5", 500), ("1,200.", 120_000), ("1 200", 120_000), ("-$40", -4_000),
      ("$-40", -4_000),
    ]
    for (text, cents) in accepted {
      precondition(parse(text, decimalComma: false) == cents, "\(text) should be \(cents)")
    }
    for text in ["", "abc", "1,20", "12,3456", "1.234", "12345678", "1e5", "--4", ".", "1.2.3", "1$2", "12 34", "$$5"] {
      precondition(parse(text, decimalComma: false) == nil, "\(text) should not parse")
    }
    precondition(parse("12,50", decimalComma: true) == 1_250)
    precondition(parse("12,", decimalComma: true) == 1_200)
    precondition(parse("1,200", decimalComma: true) == 120_000)
    precondition(parse(raw(120_050)) == 120_050 && raw(0).isEmpty)
    precondition(plural(1, "payment") == "1 payment" && plural(0, "payment") == "0 payments")
    precondition(plural(2, "entry", "entries") == "2 entries")
    precondition(495_475_944.wholeUSD == "$4,954,759" && 495_475_944.compactUSD == "$4.95M")
    precondition(1_250.signedUSD == "+$12.50" && (-1_250).signedUSD == "-$12.50")
  }

  static func plan() -> Plan {
    var p = Plan.personal(on: day(1, 4))
    p.checking = 200_000
    p.schedules = [
      CashSchedule(rule: Rule(name: "Pay", amount: 300_000, start: day(1, 15), until: p.limit))
    ]
    return p
  }

  static func paidFromChecking() {
    var p = plan()
    let before = p.automaticBudget!
    p.record(p.newCharge(on: .checking, name: "Coffee", amount: 1_200))
    let after = p.automaticBudget!
    precondition(p.currentChecking == 198_800 && p.spent == 1_200)
    precondition(p.cards.allSatisfy { p.posted($0) == 0 }, "A debit purchase is never card debt")
    precondition(!p.flows.contains { $0.name.contains("estimated payment") })
    precondition(p.flows.first?.amount == 198_800)
    precondition(after.remaining == before.remaining - 1_200)
    precondition(after.today == before.today - 1_200, "Only today's amount changes")
    precondition(after.weekday == before.weekday && after.weekend == before.weekend)
    precondition(p.hasValidCards && p.usualSource == .checking)

    // Editing the amount or card moves the money once.
    var edited = p.charges[0]
    edited.post(2_000)
    p.record(edited)
    precondition(p.charges.count == 1 && p.currentChecking == 198_000)
    edited.card = .primary
    p.record(edited)
    precondition(p.currentChecking == 200_000 && p.posted(.primary) == 2_000)
    edited.card = .checking
    p.record(edited)
    precondition(p.currentChecking == 198_000 && p.posted(.primary) == 0)
    precondition(p.refund(edited.id))
    precondition(p.currentChecking == 200_000 && p.spent == 0)

    // Sharing a debit purchase leaves the full amount out of checking until repaid.
    var shared = plan()
    shared.setHousehold(shared.members + [Member(id: 1, name: "Riley")])
    var groceries = shared.newCharge(on: .checking, name: "Groceries", amount: 6_001)
    groceries.overrideShare = shared.everyone
    shared.record(groceries)
    precondition(shared.currentChecking == 193_999)
    precondition(shared.charges[0].mine + shared.balance(for: 1) == 6_001)
  }

  static func paidWithCash() {
    var p = plan()
    let before = p.automaticBudget!
    p.record(p.newCharge(on: .cash, name: "Market", amount: 1_500))
    precondition(p.currentChecking == 200_000 && p.spent == 1_500)
    precondition(p.automaticBudget!.remaining == before.remaining - 1_500)
    precondition(p.flows.first?.amount == 200_000 && p.posted(.primary) == 0)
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

  static func debit(
    _ p: inout Plan, _ id: String, _ name: String, _ cents: Int, _ date: Date,
    pending: Bool = false
  ) {
    p.receiveTransactions(
      [
        BankTransaction(
          id: id, account: "a", date: date, name: name, amount: -cents, pending: pending)
      ], for: .checking)
  }

  static func waiting(_ p: Plan) -> [Flow] {
    p.flows.filter { $0.name.hasPrefix("Waiting for bank") }
  }

  static func linkedChecking() {
    var p = plan()
    link(&p, balance: 200_000)
    let before = p.automaticBudget!
    p.record(p.newCharge(on: .checking, name: "Coffee", amount: 1_200))
    precondition(p.currentChecking == 200_000, "The bank balance is the source of truth")
    precondition(waiting(p).map(\.amount) == [-1_200])
    let after = p.automaticBudget!
    precondition(after.spending == 1_200 && after.today == before.today - 1_200)

    // The bank entry replaces the wait. Neither the purchase nor the cash counts twice.
    p.checking = 198_800
    debit(&p, "t", "SQ *BLUE BOTTLE", 1_200, p.today)
    precondition(waiting(p).isEmpty && p.charges[0].bankEntry == "t")
    precondition(p.automaticBudget!.spending == 1_200 && p.flows.first?.amount == 198_800)

    // When the bank reports its refund, the purchase no longer counts as spending.
    // Recording the refund here too changes nothing more.
    for (name, cents) in [("SQ *BLUE BOTTLE", 1_200), ("SQ *BLUE BOTTLE", 1_100), ("OTHER", 1_200)] {
      var back = p
      back.checking = 198_800 + cents
      debit(&back, "r", name, -cents, back.today)
      let full = name != "OTHER" && cents == 1_200
      precondition(back.automaticBudget!.spending == (full ? 0 : 1_200), "\(name) \(cents)")
      precondition(!full || back.automaticBudget!.today >= before.today)
      precondition(back.refund(back.charges[0].id) && back.automaticBudget!.spending == 0)
    }

    // The refund belongs to this period's purchase, whichever day the bank posted each.
    var turn = Plan.personal(on: day(1, 1).plus(-1))
    link(&turn, balance: 200_000)
    debit(&turn, "new", "BLUE BOTTLE", 1_200, turn.today)
    turn.advance(to: day(1, 15))
    debit(&turn, "old", "BLUE BOTTLE", 1_200, day(1, 2))
    for (id, bought) in [("old", day(1, 1).plus(-2)), ("new", day(1, 1))] {
      var charge = turn.newCharge(on: .checking, name: "Coffee", amount: 1_200)
      charge.purchaseDate = bought
      charge.bankEntry = id
      turn.charges.append(charge)
    }
    precondition(turn.periodCharges.count == 1 && turn.automaticBudget!.spending == 1_200)
    debit(&turn, "back", "BLUE BOTTLE", -1_200, day(1, 5))
    precondition(turn.automaticBudget!.spending == 0)

    // A purchase dated tomorrow leaves checking tomorrow, linked or not.
    for linked in [true, false] {
      var later = plan()
      if linked { link(&later, balance: 200_000) }
      var chair = later.newCharge(on: .checking, name: "Chair", amount: 50_000)
      chair.purchaseDate = later.today.plus(1)
      later.record(chair)
      precondition(later.currentChecking == 200_000)
      let row = later.flows.first { $0.name == "Chair" }
      precondition(row?.amount == -50_000 && row?.date == later.today.plus(1))
    }
  }

  // Entered by hand first, then the bank is connected.
  static func connectingLater() {
    var posted = plan()
    posted.record(posted.newCharge(on: .checking, name: "Coffee", amount: 1_200))
    var unposted = posted
    link(&posted, balance: 198_800)
    debit(&posted, "t", "SQ *COFFEE", 1_200, posted.today)
    precondition(posted.automaticBudget!.spending == 1_200 && waiting(posted).isEmpty)
    link(&unposted, balance: 200_000)
    precondition(unposted.currentChecking == 200_000 && waiting(unposted).count == 1)
  }

  static func disconnecting() {
    // Not at the bank yet: the money still has to leave the balance.
    var p = plan()
    link(&p, balance: 50_000)
    p.record(p.newCharge(on: .checking, name: "Shoes", amount: 10_000))
    let held = p.automaticBudget!
    p.unlinkBank()
    precondition(p.currentChecking == 40_000 && waiting(p).isEmpty)
    precondition(p.automaticBudget == held, "Disconnecting never changes what you can spend")

    // Only a hold so far: it leaves the balance once and never waits for a bank that's gone.
    for bought in [day(1, 4), day(1, 2)] {
      var h = plan()
      link(&h, balance: 50_000)
      var coffee = h.newCharge(on: .checking, name: "Coffee", amount: 1_200)
      coffee.purchaseDate = bought
      h.record(coffee)
      debit(&h, "p", "SQ *COFFEE", 1_200, bought, pending: true)
      precondition(h.charges[0].bankEntry == "p" && h.flows.contains { $0.amount == -1_200 })
      let before = h.automaticBudget!
      var linked = h
      h.unlinkBank()
      precondition(h.currentChecking == 48_800 && h.automaticBudget == before)
      h.advance(to: h.today.plus(5))
      precondition(h.currentChecking == 48_800 && !h.flows.contains { $0.amount == -1_200 })
      // Connected again, the bank's balance and its hold are back.
      h = linked
      h.unlinkBank()
      link(&h, balance: 50_000)
      precondition(h.currentChecking == 50_000 && h.flows.contains { $0.amount == -1_200 })
      debit(&h, "p", "SQ *COFFEE", 1_200, bought)
      precondition(h.automaticBudget!.spending == 1_200)
      // A refunded one is even already.
      precondition(linked.refund(linked.charges[0].id))
      linked.unlinkBank()
      precondition(linked.currentChecking == 50_000)
    }

    // Already at the bank: the balance holds, and later edits still count once.
    var q = plan()
    link(&q, balance: 200_000)
    q.record(q.newCharge(on: .checking, name: "Dinner", amount: 10_000))
    q.checking = 190_000
    debit(&q, "d", "BISTRO", 10_000, q.today)
    q.unlinkBank()
    precondition(q.currentChecking == 190_000 && q.automaticBudget!.spending == 10_000)
    var edited = q.charges[0]
    edited.post(12_000)
    q.record(edited)
    precondition(q.currentChecking == 188_000 && q.automaticBudget!.spending == 12_000)
    edited.post(10_000)
    q.record(edited)
    precondition(q.refund(edited.id))
    precondition(q.currentChecking == 200_000 && q.automaticBudget!.spending == 0)
  }

  static func choosingTheBankEntry() {
    // An earlier debit of the same size under another name is a different purchase.
    var p = plan()
    link(&p, balance: 200_000)
    debit(&p, "target", "TARGET #1234", 1_200, day(1, 2))
    p.record(p.newCharge(on: .checking, name: "Coffee", amount: 1_200))
    precondition(p.automaticBudget!.spending == 2_400 && waiting(p).count == 1)

    // A refunded purchase never claims someone else's entry.
    var q = plan()
    link(&q, balance: 200_000)
    q.record(q.newCharge(on: .checking, name: "Coffee", amount: 1_200))
    precondition(q.refund(q.charges[0].id))
    debit(&q, "deli", "DELI LUNCH", 1_200, q.today)
    precondition(q.automaticBudget!.spending == 1_200 && waiting(q).isEmpty)

    // The nearest purchase wins, whatever order they were entered in.
    var r = plan()
    link(&r, balance: 200_000)
    var old = r.newCharge(on: .checking, name: "Coffee", amount: 1_200)
    old.purchaseDate = day(1, 1)
    let new = r.newCharge(on: .checking, name: "Coffee", amount: 1_200)
    r.charges = [old, new]
    debit(&r, "c", "COFFEE SHOP", 1_200, r.today)
    precondition(r.charges[0].bankEntry == nil && r.charges[1].bankEntry == "c")

    // A different total or a late entry can be matched by hand, and stays matched.
    debit(&p, "tip", "BISTRO 22", 5_200, p.today)
    var dinner = p.newCharge(on: .checking, name: "Dinner", amount: 5_000)
    p.record(dinner)
    precondition(p.charges[0].bankEntry == nil)
    precondition(p.bankEntryChoices(for: p.charges[0]).first?.id == "tip")
    dinner.post(5_200)
    dinner.bankEntry = "tip"
    p.record(dinner)
    precondition(p.automaticBudget!.spending == 1_200 + 1_200 + 5_200)
    // Saying "not there yet" is remembered.
    dinner.bankEntry = ""
    p.record(dinner)
    precondition(p.charges[0].bankEntry == "")
    precondition(p.bankEntryChoices(for: p.charges[0]).contains { $0.id == "tip" })
  }

  static func pendingTotalChanges() {
    var p = plan()
    link(&p, balance: 200_000)
    p.record(p.newCharge(on: .checking, name: "Bistro", amount: 5_000))
    debit(&p, "b", "BISTRO 22", 5_000, p.today, pending: true)
    precondition(p.flows.contains { $0.name == "Pending · Bistro" && $0.amount == -5_000 })
    debit(&p, "b", "BISTRO 22", 6_000, p.today)
    precondition(p.charges[0].amount == 6_000 && p.automaticBudget!.spending == 6_000)
  }

  static func sync(_ p: inout Plan, balance: Int, _ rows: [BankTransaction], at now: Date) {
    let account = BankAccount(
      id: "a", name: "Checking", currency: "USD", balance: balance, available: nil, updated: now)
    p.receiveBank(
      BankBatch(accounts: [account], transactions: rows),
      window: DateInterval(start: day(1, 1), end: now), now: now)
  }

  // Many banks drop a hold and post it under another ID in the same update.
  static func holdPostsUnderNewID() {
    var p = plan()
    link(&p, balance: 200_000)
    p.record(p.newCharge(on: .checking, name: "Bistro", amount: 5_000))
    func row(_ id: String, _ date: Date, pending: Bool) -> BankTransaction {
      BankTransaction(
        id: id, account: "a", date: date, name: "BISTRO 22", amount: -5_000, pending: pending)
    }
    sync(&p, balance: 200_000, [row("hold", day(1, 4), pending: true)], at: day(1, 4))
    precondition(p.charges[0].bankEntry == "hold")
    p.advance(to: day(1, 5))
    sync(&p, balance: 195_000, [row("final", day(1, 5), pending: false)], at: day(1, 5))
    precondition(p.charges[0].bankEntry == "final" && p.feed.records["hold"]?.status == .superseded)
    precondition(p.automaticBudget!.spending == 5_000, "One dinner")
    precondition(!p.flows.contains { $0.name.hasPrefix("Pending") } && waiting(p).isEmpty)
  }

  static func holdsThatChange() {
    func row(_ id: String, _ name: String, _ cents: Int, _ date: Date, pending: Bool = false)
      -> BankTransaction
    {
      BankTransaction(
        id: id, account: "a", date: date, name: name, amount: -cents, pending: pending)
    }
    func bistro() -> Plan {
      var p = plan()
      link(&p, balance: 200_000)
      p.record(p.newCharge(on: .checking, name: "Bistro", amount: 5_000))
      sync(
        &p, balance: 200_000, [row("hold", "BISTRO 22", 5_000, day(1, 4), pending: true)],
        at: day(1, 4))
      p.advance(to: day(1, 5))
      return p
    }
    // The same place posts more than it held. That's the tip.
    var p = bistro()
    sync(&p, balance: 194_000, [row("final", "BISTRO 22", 6_000, day(1, 5))], at: day(1, 5))
    precondition(p.charges[0].bankEntry == "final" && p.charges[0].amount == 6_000)
    precondition(p.automaticBudget!.spending == 6_000 && p.flows.first?.amount == 194_000)
    precondition(!p.flows.contains { $0.name.hasPrefix("Pending") })

    // Posted under another name, so a person picks it. The hold goes with it.
    var q = bistro()
    sync(&q, balance: 194_000, [row("final", "TST* B22 LLC", 6_000, day(1, 5))], at: day(1, 5))
    precondition(q.charges[0].bankEntry == "hold")
    var dinner = q.charges[0]
    dinner.bankEntry = "final"
    dinner.post(6_000)
    q.record(dinner)
    precondition(q.automaticBudget!.spending == 6_000)
    precondition(!q.flows.contains { $0.name.hasPrefix("Pending") })

    // A hold missing from one update keeps its purchase, whatever else has its price.
    var r = bistro()
    sync(&r, balance: 195_000, [row("deli", "DELI", 5_000, day(1, 5))], at: day(1, 5))
    precondition(r.charges[0].bankEntry == "hold")
    sync(
      &r, balance: 190_000,
      [row("deli", "DELI", 5_000, day(1, 5)), row("hold", "BISTRO 22", 5_000, day(1, 5))],
      at: day(1, 5))
    precondition(r.charges[0].bankEntry == "hold" && r.automaticBudget!.spending == 10_000)

    // A replaced hold that posts anyway is counted again.
    var s = bistro()
    sync(&s, balance: 195_000, [row("other", "BISTRO 22", 5_000, day(1, 5))], at: day(1, 5))
    precondition(s.feed.records["hold"]?.status == .superseded)
    sync(
      &s, balance: 190_000,
      [row("other", "BISTRO 22", 5_000, day(1, 5)), row("hold", "BISTRO 22", 5_000, day(1, 5))],
      at: day(1, 5))
    precondition(s.automaticBudget!.spending == 10_000)

    // The purchase with the vanished hold goes first. A newer one keeps waiting.
    var t = bistro()
    t.record(t.newCharge(on: .checking, name: "Bistro", amount: 5_000))
    sync(&t, balance: 195_000, [row("final", "BISTRO 22", 5_000, day(1, 5))], at: day(1, 5))
    precondition(t.charges.map(\.bankEntry) == [nil, "final"] && waiting(t).count == 1)
  }

  static func disconnectingLate() {
    // Last month's purchase never makes last month's rent look unpaid.
    var p = Plan.personal(on: day(1, 2))
    p.checking = 200_000
    p.schedules = [
      CashSchedule(
        rule: Rule(
          name: "Rent", amount: -150_000, start: day(12, 30), frequency: .monthly, until: p.limit))
    ]
    link(&p, balance: 200_000)
    var gift = p.newCharge(on: .checking, name: "Gift", amount: 10_000)
    gift.purchaseDate = day(12, 29)
    p.record(gift)
    let held = p.flows.map(\.balance).min()
    p.unlinkBank()
    precondition(p.checkingDate == p.today && p.overdueCash.isEmpty)
    precondition(p.currentChecking == 190_000 && p.flows.map(\.balance).min() == held)

    // Typing a new balance starts over. It already includes the purchase.
    var typed = p
    typed.setChecking(185_000, on: typed.today)
    precondition(typed.currentChecking == 185_000)
    // Connecting and disconnecting again takes it out once.
    link(&p, balance: 190_000)
    p.unlinkBank()
    precondition(p.currentChecking == 180_000)
    debitAfterReconnect()
    removedAfterDisconnect()
  }

  // The bank already took this one. Removing it later can't put the money back.
  private static func removedAfterDisconnect() {
    var p = plan()
    link(&p, balance: 95_000)
    p.record(p.newCharge(on: .checking, name: "Coffee", amount: 5_000))
    debit(&p, "c", "COFFEE", 5_000, p.today)
    p.unlinkBank()
    precondition(p.currentChecking == 95_000)
    var cash = p
    cash.charges[0].card = .cash
    let paidInCash = cash.charges[0]
    cash = p
    cash.record(paidInCash)
    precondition(cash.currentChecking == 95_000 && cash.charges[0].bankEntry == nil)
    var moved = p
    var earlier = p.charges[0]
    earlier.purchaseDate = p.today.plus(-1)
    moved.record(earlier)
    precondition(moved.currentChecking == 95_000)
    earlier.purchaseDate = p.today
    moved.record(earlier)
    precondition(moved.currentChecking == 95_000)
    // Correcting the amount counts. Removing it after that goes back to the bank's balance.
    var larger = p.charges[0]
    larger.post(7_000)
    moved = p
    moved.record(larger)
    precondition(moved.currentChecking == 93_000)
    moved.removeActivity(larger.id)
    precondition(moved.currentChecking == 95_000)
    p.removeActivity(p.charges[0].id)
    precondition(p.currentChecking == 95_000 && p.charges.isEmpty)
  }

  private static func debitAfterReconnect() {
    var p = plan()
    link(&p, balance: 200_000)
    var gift = p.newCharge(on: .checking, name: "Gift", amount: 10_000)
    gift.purchaseDate = day(1, 3)
    p.record(gift)
    p.unlinkBank()
    link(&p, balance: 190_000)
    debit(&p, "g", "GIFT SHOP", 10_000, day(1, 4))
    p.unlinkBank()
    precondition(p.currentChecking == 190_000 && p.charges[0].leftChecking == nil)
    precondition(p.automaticBudget!.spending == 10_000)
  }

  static func entriesThatBelongElsewhere() {
    // Yesterday's entry under another name is a different purchase.
    var p = plan()
    link(&p, balance: 200_000)
    debit(&p, "target", "TARGET #1234", 1_200, day(1, 3))
    p.record(p.newCharge(on: .checking, name: "Coffee", amount: 1_200))
    precondition(p.automaticBudget!.spending == 2_400 && waiting(p).count == 1)

    // A bill, a card payment or a transfer never stands in for a purchase.
    var q = plan()
    q.schedules.append(
      CashSchedule(rule: Rule(name: "Gym", amount: -5_000, start: q.today, until: q.limit)))
    q.payments = [
      CardPayment(card: .primary, amount: 7_000, date: q.today)
    ]
    link(&q, balance: 200_000)
    q.record(q.newCharge(on: .checking, name: "Shoes", amount: 5_000))
    q.record(q.newCharge(on: .checking, name: "Coat", amount: 7_000))
    q.record(q.newCharge(on: .checking, name: "Lamp", amount: 9_000))
    debit(&q, "gym", "GYM CLUB", 5_000, q.today)
    debit(&q, "visa", "VISA EPAY", 7_000, q.today)
    debit(&q, "save", "TRANSFER TO SAVINGS", 9_000, q.today)
    precondition(q.charges.allSatisfy { $0.bankEntry == nil } && waiting(q).count == 3)
    // Sharing the bill's name is enough to make it the purchase.
    q.record(q.newCharge(on: .checking, name: "Gym", amount: 5_000))
    precondition(q.charges[0].bankEntry == "gym")

    // A bill with a similar name but another date and price doesn't get in the way.
    var u = plan()
    u.schedules.append(
      CashSchedule(rule: Rule(name: "Gas", amount: -8_500, start: day(1, 15), until: u.limit)))
    u.schedules.append(
      CashSchedule(
        rule: Rule(name: "Shell", amount: -4_217, start: u.today, until: u.limit, active: false)))
    link(&u, balance: 200_000)
    u.record(u.newCharge(on: .checking, name: "Fuel", amount: 4_217))
    debit(&u, "shell", "SHELL GAS 4421", 4_217, u.today)
    precondition(u.charges[0].bankEntry == "shell" && u.automaticBudget!.spending == 4_217)

    // Taking an entry back for a bill leaves the purchase looking for its own.
    var r = plan()
    r.schedules.append(
      CashSchedule(rule: Rule(name: "Club dues", amount: -5_000, start: r.today, until: r.limit)))
    link(&r, balance: 200_000)
    r.record(r.newCharge(on: .checking, name: "Shoes", amount: 5_000))
    debit(&r, "dues", "NORTHSIDE LLC", 5_000, r.today)
    precondition(r.charges[0].bankEntry == "dues")
    let bill = r.bankOccurrences(for: r.feed.records["dues"]!.transaction).first!
    precondition(r.matchChecking("dues", occurrence: bill))
    precondition(r.charges[0].bankEntry == nil && waiting(r).count == 1)
    debit(&r, "shoes", "SHOE STORE", 5_000, r.today)
    precondition(r.charges[0].bankEntry == "shoes" && r.automaticBudget!.spending == 5_000)

    // Without a bank, old entries never swallow a new purchase.
    var s = plan()
    link(&s, balance: 198_800)
    debit(&s, "coffee", "COFFEE", 1_200, s.today)
    s.unlinkBank()
    s.record(s.newCharge(on: .checking, name: "Sandwich", amount: 1_200))
    precondition(s.charges[0].bankEntry == nil && s.automaticBudget!.spending == 2_400)

    // A transfer between two linked checking accounts isn't a purchase.
    var t = plan()
    t.feed.linked = true
    t.feed.accounts = ["a", "b"].map {
      BankAccount(
        id: $0, name: $0, currency: "USD", balance: 100_000, available: nil, updated: t.today)
    }
    precondition(t.mapBank(["a": .checking, "b": .checking]))
    t.record(t.newCharge(on: .checking, name: "Bike", amount: 50_000))
    t.receiveTransactions(
      [
        BankTransaction(
          id: "out", account: "a", date: t.today, name: "ONLINE MOVE", amount: -50_000,
          pending: false),
        BankTransaction(
          id: "in", account: "b", date: t.today, name: "TRANSFER FROM CHECKING", amount: 50_000,
          pending: false),
      ], for: .checking)
    precondition(t.charges[0].bankEntry == nil && waiting(t).count == 1)
    precondition(!t.bankEntryChoices(for: t.charges[0]).contains { $0.id == "out" })
  }

  static func movingAndRemoving() {
    // A match doesn't follow a purchase to a day it can't belong to.
    var p = plan()
    link(&p, balance: 198_800)
    p.record(p.newCharge(on: .checking, name: "Coffee", amount: 1_200))
    debit(&p, "t", "COFFEE", 1_200, p.today)
    var later = p.charges[0]
    later.purchaseDate = day(1, 20)
    p.record(later)
    precondition(p.charges[0].bankEntry == nil && p.automaticBudget!.spending >= 1_200)
    precondition(p.flows.contains { $0.name == "Coffee" && $0.date == day(1, 20) })

    // Removing one of two copies leaves the other with the bank entry.
    var q = plan()
    link(&q, balance: 198_800)
    q.record(q.newCharge(on: .checking, name: "Coffee", amount: 1_200))
    q.record(q.newCharge(on: .checking, name: "Coffee", amount: 1_200))
    debit(&q, "t", "COFFEE", 1_200, q.today)
    q.removeActivity(q.charges.first { $0.bankEntry == "t" }!.id)
    precondition(q.charges.map(\.bankEntry) == ["t"] && waiting(q).isEmpty)
    precondition(q.automaticBudget!.spending == 1_200)

    // An earlier purchase the bank never reported can still change after disconnecting.
    var r = plan()
    link(&r, balance: 200_000)
    var shoes = r.newCharge(on: .checking, name: "Shoes", amount: 10_000)
    shoes.purchaseDate = day(1, 3)
    r.record(shoes)
    r.unlinkBank()
    precondition(r.currentChecking == 190_000)
    shoes.post(12_000)
    r.record(shoes)
    precondition(r.currentChecking == 188_000)
    shoes.card = .primary
    r.record(shoes)
    precondition(r.currentChecking == 200_000 && r.posted(.primary) == 12_000)

    // Only a card can hold a purchase.
    var s = plan()
    s.record(s.newCharge(on: .cash, name: "Market", amount: 1_500, pending: true))
    precondition(!s.charges[0].pending && s.refund(s.charges[0].id))

    // The current match stays in the list, however many closer amounts there are.
    var t = plan()
    link(&t, balance: 200_000)
    for i in 0..<15 { debit(&t, "m\(i)", "SHOP \(i)", 1_000, t.today) }
    debit(&t, "tip", "BISTRO", 1_200, t.today)
    var dinner = t.newCharge(on: .checking, name: "Dinner", amount: 1_000)
    dinner.bankEntry = "tip"
    precondition(t.bankEntryChoices(for: dinner).first?.id == "tip")
  }

  static func backups() throws {
    var book = BudgetBook.personal(on: day(1, 4))
    book.plan = plan()
    link(&book.plan, balance: 200_000)
    book.plan.record(book.plan.newCharge(on: .checking, name: "Shoes", amount: 10_000))
    book.plan.record(book.plan.newCharge(on: .cash, name: "Market", amount: 1_500))
    let held = book.plan.automaticBudget
    let backup = try BudgetBackup(book: book)
    let restored = try BudgetBackup.open(backup.file, code: backup.code)
    precondition(restored.plan.currentChecking == 190_000)
    precondition(restored.plan.automaticBudget == held)
  }

  // A budget saved by 0.5.0 must open unchanged. New saved fields need to be optional.
  static func olderBudgetOpens() throws {
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .appendingPathComponent("Fixtures/budget-0.5.0.plist")
    let book = try PropertyListDecoder().decode(BudgetBook.self, from: Data(contentsOf: url))
    let p = book.plan
    precondition(!p.isDemo && p.hasValidCards && p.members.map(\.name) == ["You", "Riley", "Sam"])
    precondition(p.currentChecking == 257_500 && p.spent == 1_200 && p.tab == 7_101)
    precondition(p.schedules.count == 3 && p.cleared.count == 1 && p.skipped.count == 1)
    precondition(p.charges.count == 2 && p.charges.allSatisfy { $0.bankEntry == nil })
    precondition(book.finances.summary(p, owner: nil).worth == 1_739_199)
    precondition(book.ledgers.count == 3 && book.ledgers.allSatisfy(\.valid))
    let again = try PropertyListDecoder().decode(
      BudgetBook.self, from: PropertyListEncoder().encode(book))
    precondition(again.plan.tab == p.tab && again.plan.currentChecking == p.currentChecking)
  }
}
