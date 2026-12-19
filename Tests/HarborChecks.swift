import Foundation

// Checks for the model added with the three-platform prototype: editable
// schedules, the bank-feed engine, settlements, suggestions and sharing.
@main struct HarborChecks {
  // The checking sheet exactly as the first Mac prototype computed it. The
  // editable schedules must reproduce it.
  static func reference(_ p: Plan, received: Bool) -> [Date: Int] {
    var rows = [(Date, Int)]()
    func add(_ date: Date, _ amount: Int) { if date <= p.end && amount != 0 { rows.append((date, amount)) } }
    let january = p.includeOpening ? BudgetSeed.january : 0
    let future = p.includeOpening ? BudgetSeed.future : 0
    add(snapshot, p.checking)
    if p.transfer { add(snapshot, BudgetSeed.savingsTransfer) }
    if p.includeOpening { add(received ? snapshot : day(12, 21), BudgetSeed.december) }
    add(day(12, 25), -BudgetSeed.chasePayment)
    add(day(12, 21), -BudgetSeed.amexPayment)
    add(day(12, 23), -BudgetSeed.bankPayment)
    add(day(12, 31), -BudgetSeed.applePayment)
    add(day(12, 26), -BudgetSeed.electricity)
    var pay = day(12, 26)
    while pay <= p.end {
      add(pay, BudgetSeed.paycheck)
      add(pay, -BudgetSeed.investment)
      pay = pay.plus(14)
    }
    add(day(1, 21), january + p.split)
    add(day(1, 21), -p.split)
    if p.early {
      add(day(2, 21), future)
    } else {
      for m in 3...5 { add(day(m, 21), future / 3) }
    }
    if p.buffer > 0 { add(snapshot, p.buffer) }
    let count = (1...6).filter { day($0, 21) <= p.end }.count
    let payments = max(p.cap, p.spent + p.planned)
    for m in 1...6 {
      add(day(m, 1), -BudgetSeed.mortgage)
      add(day(m, 3), BudgetSeed.reimbursements)
      if m != 4 { add(day(m, 5), -BudgetSeed.association) }
      add(day(m, 7), -BudgetSeed.auto1)
      add(day(m, 9), -BudgetSeed.utilities)
      add(day(m, 10), -BudgetSeed.student)
      add(day(m, 13), -BudgetSeed.auto2)
      if m <= count { add(day(m, 21), -(payments / count) - (m == count ? payments % count : 0)) }
      add(day(m, 26), -BudgetSeed.electricity)
    }
    rows.sort { $0.0 < $1.0 }
    var closing = [Date: Int]()
    var cash = 0
    for (date, amount) in rows {
      cash += amount
      closing[date] = cash
    }
    return closing
  }
  static func same(_ p: Plan, received: Bool = false) -> Bool {
    Dictionary(uniqueKeysWithValues: p.daily.map { ($0.date, $0.balance) })
      == reference(p, received: received)
  }

  static func main() {
    // Schedules reproduce the original checking sheet in every configuration.
    var p = Plan()
    precondition(same(p) && p.flows.count == 91)
    p.transfer = false
    precondition(same(p))
    p.early = false
    precondition(same(p) && p.buckets(for: 1).count == 5)
    p.buffer = 51000
    p.end = day(3, 15)
    p.cap = 1_234_567
    precondition(same(p))
    p = Plan()
    p.includeOpening = false
    precondition(same(p) && p.tab == 0)
    p = Plan()
    p.receive(BudgetSeed.december, from: 1)
    precondition(same(p, received: true) && p.due == 0 && p.tab == 810000)
    p = Plan()
    for _ in 1...3 { _ = p.sync() }
    precondition(same(p))
    print("Schedules match the original checking sheet in 7 configurations")

    // Editing a schedule moves checking and nothing else.
    p = Plan()
    let before = (p.remaining, p.tab, p.outlook.end)
    var hoa = p.schedules.first { $0.name == "HOA" }!
    precondition(hoa.dates(through: p.end).count == 5 && hoa.allDates.count == 6)
    p.toggleSkip(hoa.id, on: day(4, 5))
    precondition(p.outlook.end == before.2 - 15000)
    hoa = p.schedules.first { $0.name == "HOA" }!
    hoa.active = false
    p.save(hoa)
    precondition(p.outlook.end == before.2 + 5 * 15000 && p.remaining == before.0)
    var bonus = Schedule(name: "Bonus", amount: 100000, start: day(6, 20), frequency: .once)
    p.save(bonus)
    bonus.amount = 120000
    p.save(bonus)
    precondition(p.schedules.count == 15 && p.income.count == 3 && p.total(bonus) == 120000)
    // Spending money stays positive while checking dips: the two answers disagree.
    p = Plan()
    let view = p.outlook
    precondition(p.remaining == 739200 && p.todayRate == 1339 && !view.covered)
    precondition(view.first?.date == day(6, 21) && view.low.balance == -51000 && view.needed == 51000)
    precondition(p.causes(on: day(6, 21)).first?.name == "Card payment")
    p.buffer = view.needed
    precondition(p.outlook.covered && p.outlook.first == nil && p.remaining == 739200)
    p.bufferDate = day(6, 22)
    precondition(!p.outlook.covered)
    print("Schedule edits, skipped dates, first shortfall and what-if transfer passed")

    // The feed engine reaches the same totals as the original scripted sync.
    var legacy = Plan()
    var live = Plan()
    for step in 0..<3 {
      _ = legacy.sync()
      let notes = live.syncNext()
      precondition(notes.count == 1)
      precondition(
        live.remaining == legacy.remaining && live.tab == legacy.tab && live.split == legacy.split
          && live.spent == legacy.spent && live.planned == legacy.planned)
      precondition(live.outlook.low.balance == legacy.outlook.low.balance)
      if step == 0 {
        precondition(live.charges[0].pending && live.charges[0].mine == 4000 && live.pendingTotal == 8000)
      }
      if step == 1 {
        let c = live.charges[0]
        precondition(!c.pending && c.amount == 9600 && c.held == 8000 && c.mine == 4800 && c.autoSplit)
        precondition(notes[0].kind == .posted && c.bankID == "sf-1002")
      }
    }
    precondition(live.charges[0].match != nil && live.remaining == 739200 - 4800 + 1350)
    precondition(live.feed.log.first?.kind == .matched)
    // Batch 4 repeats two charges and adds a hold. Only the hold counts.
    let afterMatch = live.remaining
    var notes = live.syncNext()
    precondition(notes.map(\.kind) == [.duplicate, .duplicate, .hold])
    precondition(live.charges.count == 3 && live.remaining == afterMatch - 7500)
    // Batch 5: the hold drops, then the real amount posts on its own.
    notes = live.syncNext()
    precondition(notes.map(\.kind) == [.released, .added])
    precondition(live.feed.released.count == 1 && live.remaining == afterMatch - 4137)
    precondition(!live.charges.contains { $0.pending })
    // Batch 6: same amount and day as the tuition plan, different name. Ask first.
    let planned = live.planned
    notes = live.syncNext()
    precondition(notes[0].kind == .review && live.feed.review.count == 1)
    precondition(live.planned == planned && live.remaining == afterMatch - 4137 - 9500)
    let question = live.feed.review[0]
    var declined = live
    declined.resolve(question, accept: false)
    precondition(declined.planned == planned && declined.feed.review.isEmpty)
    live.resolve(question, accept: true)
    precondition(live.planned == planned - 9500 && live.remaining == afterMatch - 4137)
    precondition(live.alias(for: "UNIV BURSAR PAYMENT 0042") == "Tuition installment")
    // Batch 7: the refund follows the 50/50 split of the dinner.
    let tab = live.tab
    notes = live.syncNext()
    let refund = live.charges[0]
    precondition(notes[0].kind == .refund && refund.amount == -1200 && refund.mine == -600)
    precondition(refund.refundOf == live.charges.first { $0.amount == 9600 }?.id)
    precondition(live.tab == tab - 600 && live.remaining == afterMatch - 4137 + 600)
    // Batch 8: a posted-only card and an expired connection.
    notes = live.syncNext()
    precondition(notes.map(\.kind) == [.added, .reconnect] && live.needsReconnect.map(\.id) == ["amex"])
    precondition(!live.supportsPending(.capitalOne) && live.posted(.amex) == Card.amex.opening)
    live.reconnect("amex")
    precondition(live.needsReconnect.isEmpty)
    // After the script ends every update is a full replay. Nothing moves.
    let settled = (live.remaining, live.tab, live.charges.count, live.outlook.low.balance)
    for _ in 1...3 {
      notes = live.syncNext()
      precondition(notes.count == 1 && notes[0].kind == .duplicate)
      precondition(settled == (live.remaining, live.tab, live.charges.count, live.outlook.low.balance))
    }
    precondition(live.charges.reduce(0) { $0 + $1.allocations.values.reduce(0, +) - $1.amount } == 0)
    print("Feed: hold, post, match, duplicates, drop, review, refund, reconnect and replay passed")

    // A charge the user removed never comes back from a replay.
    var removed = Plan()
    removed.syncNext()
    removed.charges.removeAll()
    removed.ingest(BankFeed.dinnerHold)
    precondition(removed.charges.isEmpty && removed.remaining == 739200)
    // A manual override survives posting. A later rule change leaves the charge alone.
    var custom = Plan()
    custom.syncNext()
    custom.charges[0].overrideShare = Split(people: [0, 1], otherPercent: 33)
    custom.cardSplits[.marriott] = nil
    custom.syncNext()
    precondition(custom.split == 3168 && custom.charges[0].mine == 6432)
    custom.syncNext()
    precondition(custom.charges[0].cardShare == nil && custom.charges[0].mine == 18650)
    // A matched hold that drops puts its plan back.
    var hold = Plan()
    let groceries = hold.bookings.first { $0.name == "Groceries" }!
    hold.ingest(
      BankTxn(id: "t-1", card: .chase, merchant: "Groceries", amount: 19000, pending: true))
    precondition(hold.charges[0].match == groceries.key && hold.planned == 1_000_800 - 20000)
    hold.release(bankID: "t-1")
    precondition(hold.planned == 1_000_800 && hold.charges.isEmpty && hold.remaining == 739200)
    // An unlinked final charge that resembles a manual hold waits for an answer.
    var manual = Plan()
    var pump = manual.newCharge(on: .apple, name: "Hardware Store", amount: 4000, pending: true)
    pump.overrideShare = manual.everyone
    manual.charges.insert(pump, at: 0)
    manual.importAppleCard()
    let ask = manual.feed.review.first { if case .posting = $0.question { true } else { false } }!
    precondition(manual.charges.filter { $0.name == "Hardware Store" }.count == 1)
    var two = manual
    two.resolve(ask, accept: false)
    precondition(two.charges.filter { $0.name == "Hardware Store" }.count == 2)
    manual.resolve(ask, accept: true)
    let posted = manual.charges.first { $0.name == "Hardware Store" }!
    precondition(!posted.pending && posted.amount == 4218 && posted.held == 4000 && posted.mine == 2109)
    precondition(manual.releaseHold(posted.id) == nil)
    print("Removed charges, overrides, dropped matches and unlinked postings passed")

    // Apple Card file import: payments and pre-opening rows stay out, and a
    // second import adds nothing.
    let rows = AppleCard.parse(AppleCard.sample)
    precondition(rows.count == 6 && rows[0].amount == 4218 && rows[4].type == "Payment")
    precondition(AppleCard.cents("1,204.50") == 120450 && AppleCard.cents("-9.99") == -999)
    precondition(AppleCard.fields("a,\"b, c\",d") == ["a", "b, c", "d"])
    var apple = Plan()
    let first = apple.importAppleCard()
    precondition(first.filter { $0.kind == .skipped }.count == 2 && apple.charges.count == 4)
    precondition(apple.posted(.apple) == Card.apple.opening + 4218 + 2750 + 1599 - 999)
    precondition(apple.charges.first { $0.amount == -999 }?.refundOf != nil)
    let total = apple.remaining
    let second = apple.importAppleCard()
    precondition(second.filter { $0.kind == .duplicate }.count == 4 && apple.remaining == total)
    precondition(apple.connection(for: .apple)?.minutes == 0 && apple.feed.imports == 2)
    var off = Plan()
    off.setLinked(false)
    precondition(off.syncNext()[0].kind == .info && off.charges.isEmpty)
    print("Apple Card import and disconnected mode passed")

    // Settlements: partial payments fill the oldest balance, and the rest carries.
    var s = Plan()
    precondition(s.buckets(for: 1).map(\.left) == [210000, 360000, 450000] && s.nextDue?.slot == 0)
    s.receive(50000, from: 1)
    precondition(s.due == 160000 && s.tab == 970000 && s.paidBack == 50000)
    precondition(s.flows.contains { $0.date == snapshot && $0.amount == 50000 && $0.kind == .household })
    precondition(s.flows.contains { $0.date == day(12, 21) && $0.amount == 160000 })
    precondition(s.outlook.end == Plan().outlook.end)
    let december = s.buckets(for: 1)[0]
    s.carry(december)
    precondition(s.buckets(for: 1).first { $0.slot == 0 }?.date == day(1, 21))
    precondition(!s.flows.contains { $0.date == day(12, 21) && $0.kind == .household })
    precondition(s.outlook.end == Plan().outlook.end && s.tab == 970000)
    s.setDue(s.buckets(for: 1).first { $0.slot == 0 }!, to: nil)
    precondition(s.dueDates.isEmpty)
    s.receive(999_999_999, from: 1)
    precondition(s.tab == 0 && s.paidBack == 1_020_000 && s.receive(100, from: 1) == nil)
    // New shared charges join the January settlement for the right person.
    var trio = Plan()
    trio.apply(.family)
    precondition(trio.members.map(\.id) == [0, 1, 2, 3] && trio.kind == .family)
    precondition(trio.cardSplits[.marriott] == Split(people: [0, 1]))
    trio.cardSplits[.marriott] = trio.everyone
    trio.syncNext()
    trio.syncNext()
    precondition(trio.charges[0].allocations == [0: 2400, 1: 2400, 2: 2400, 3: 2400])
    precondition(trio.balance(for: 2) == 2400 && trio.buckets(for: 1)[1].added == 2400)
    precondition(trio.tab == 1_020_000 + 7200 && trio.blockers(for: .couple).count == 2)
    trio.apply(.couple)
    precondition(trio.members.count == 4)
    trio.receive(1000, from: 2)
    precondition(trio.balance(for: 2) == 1400)
    var solo = Plan()
    solo.apply(.solo)
    precondition(solo.isSolo && solo.tab == 0 && solo.cardSplits.isEmpty && solo.sharing.seats.count == 1)
    solo.apply(.couple)
    precondition(solo.members.map(\.id) == [0, 1] && solo.sharing.seats[1]?.joined == false)
    print("Partial payments, carryover, due dates and household presets passed")

    // Recurring suggestions never duplicate a plan.
    var r = Plan()
    let found = r.suggestions
    precondition(found.map(\.name) == ["Gym", "Phone", "Streamline+"])
    precondition(found[0].next == day(1, 3) && found[2].next == day(1, 18))
    precondition(found[1].kind == .priceChange(from: 6500) && r.impact(of: found[1]) == 6 * 300)
    precondition(r.impact(of: found[2]) == 6 * 1599)
    let count = r.rules.count
    let free = r.remaining
    r.accept(found[2])
    r.accept(found[2])
    precondition(r.rules.count == count + 1 && r.remaining == free - 6 * 1599)
    r.accept(found[1])
    precondition(r.rules.count == count + 1 && r.rules.first { $0.name == "Phone" }?.amount == 6800)
    r.dismiss(found[0])
    precondition(r.suggestions.isEmpty)
    // The imported December charge is evidence, not a fourth rule.
    var seen = Plan()
    seen.importAppleCard()
    precondition(seen.suggestions.first { $0.name == "Streamline+" }?.seen.count == 4)
    print("Recurring suggestions and price changes passed")

    // Sharing: private by default, and sync changes arrive as ordinary records.
    var h = Plan()
    let theirs = h.visible(to: 1)!
    precondition(theirs.allowance == nil && theirs.lowPoint == nil && theirs.balance == 1_020_000)
    h.sharing.access.allowance = true
    precondition(h.visible(to: 1)?.allowance == h.weekday && h.visible(to: 0) == nil)
    precondition(h.syncHousehold().member == 1 && h.due == 160000)
    h.syncHousehold()
    let proposal = h.sharing.proposal!
    precondition(proposal.date == day(12, 28))
    h.answer(proposal, accept: true)
    precondition(h.buckets(for: 1)[0].date == day(12, 28) && h.sharing.proposal == nil)
    let quiet = h.tab
    h.syncHousehold()
    precondition(h.tab == quiet && h.sharing.log.count == 3)
    let again = h.restarted()
    precondition(again.charges.isEmpty && again.payments.isEmpty && again.sharing.access.allowance)
    print("Sharing choices, member view, sync and restart passed")
    print("Harbor checks passed")
  }
}
