// SPDX-License-Identifier: MPL-2.0
import CryptoKit
import Foundation

// Bills and income: every payment counts once, whatever is edited, moved or removed.
@main struct ScheduleChecks {
  static func main() throws {
    dates()
    savedNames()
    movingAClearedPayment()
    seriesEditsStartAtTheNextPayment()
    decisionsFollowTheirPayment()
    oneTimeChanges()
    movedAcrossThePeriod()
    bankMatches()
    editedBankSeries()
    thisAndLater()
    partsNeverOverlap()
    pastPayments()
    removing()
    sampleHousehold()
    detection()
    try backups()
    print("Schedule checks passed")
  }

  static func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
    cal.date(from: DateComponents(year: y, month: m, day: d))!
  }
  static func item(
    _ name: String, _ amount: Int, _ start: Date, _ repeats: Frequency = .once,
    days: [Int]? = nil
  ) -> CashSchedule {
    CashSchedule(
      rule: Rule(
        name: name, amount: amount, start: start, frequency: repeats, until: Rule.never,
        monthDays: days, ends: false))
  }
  // Manual checking of $1,200 on Jan 4, 2027.
  static func manual(_ schedules: [CashSchedule], on today: Date = day(1, 4)) -> Plan {
    var p = Plan.personal(on: today)
    p.checking = 120_000
    p.schedules = schedules
    return p
  }
  static func linked(
    _ schedules: [CashSchedule], _ rows: [(String, Date, String, Int)], on today: Date
  ) -> Plan {
    var p = Plan.personal(on: today)
    p.feed.linked = true
    p.feed.accounts = [
      BankAccount(
        id: "a", name: "Checking", currency: "USD", balance: 300_000, available: nil,
        updated: today)
    ]
    precondition(p.mapBank(["a": .checking]))
    p.schedules = schedules
    p.receiveTransactions(
      rows.map {
        BankTransaction(
          id: $0.0, account: "a", date: $0.1, name: $0.2, amount: $0.3, pending: false)
      }, for: .checking)
    return p
  }
  // Amounts still to come this period.
  static func upcoming(_ p: Plan, _ name: String) -> [Int] {
    p.flows.filter { $0.name == name && !$0.cleared && $0.date <= p.end }.map(\.amount)
  }
  static func totals(_ p: Plan) -> [Int] {
    let b = p.automaticBudget!
    return [b.income, b.bills, b.spending]
  }

  // MARK: Repeats

  static func dates() {
    func check(_ rule: CashSchedule, _ through: Date, _ expected: [Date]) {
      precondition(rule.dates(through: through) == expected, "\(rule.summary)")
    }
    let end = date(2027, 5, 31)
    let clamped = [
      date(2027, 1, 31), date(2027, 2, 28), date(2027, 3, 31), date(2027, 4, 30), end,
    ]
    check(item("a", -1, date(2027, 1, 31), .monthly), end, clamped)
    // Starting again in a short month keeps the last day.
    var again = item("a", -1, date(2027, 1, 31), .monthly)
    again.rule = again.rule.starting(on: date(2027, 2, 28))
    check(again, end, Array(clamped.dropFirst()))
    precondition(again.summary == "Every month on the last day")
    again.rule = again.rule.starting(on: date(2027, 2, 20), replacing: date(2027, 2, 28))
    check(again, date(2027, 4, 1), [date(2027, 2, 20), date(2027, 3, 20)])

    check(
      item("b", -1, date(2026, 11, 30), .quarterly), date(2027, 6, 1),
      [date(2026, 11, 30), date(2027, 2, 28), date(2027, 5, 30)])
    check(
      item("c", -1, date(2026, 8, 31), .semiannual), date(2027, 9, 1),
      [date(2026, 8, 31), date(2027, 2, 28), date(2027, 8, 31)])
    check(
      item("d", -1, date(2028, 2, 29), .yearly), date(2032, 3, 1),
      [2028, 2029, 2030, 2031, 2032].map { date($0, 2, $0 % 4 == 0 ? 29 : 28) })
    check(
      item("e", -1, date(2027, 1, 4), .four), date(2027, 3, 1),
      [date(2027, 1, 4), date(2027, 2, 1), date(2027, 3, 1)])

    let pay = item("f", 1, date(2027, 1, 1), .twice)
    precondition(pay.rule.landingDays == [1, 15])
    check(
      pay, date(2027, 2, 15),
      [date(2027, 1, 1), date(2027, 1, 15), date(2027, 2, 1), date(2027, 2, 15)])
    let half = item("g", 1, date(2027, 1, 15), .twice)
    precondition(half.rule.landingDays == [15, 31])
    check(
      half, date(2027, 3, 31),
      [
        date(2027, 1, 15), date(2027, 1, 31), date(2027, 2, 15), date(2027, 2, 28),
        date(2027, 3, 15), date(2027, 3, 31),
      ])
    precondition(half.summary == "Twice a month on the 15th and last day")
    let late = half.rule.starting(on: date(2027, 2, 28))
    precondition(late.landingDays == [15, 31])
    precondition(late.dates(through: date(2027, 3, 31)) == Array(half.rule.dates(through: date(2027, 3, 31)).suffix(3)))
    let shifted = half.rule.starting(on: date(2027, 2, 27), replacing: date(2027, 2, 28))
    precondition(shifted.landingDays == [15, 27])
    // Two days that meet in a short month still make two payments.
    let close = item("h", 1, date(2027, 4, 1), .twice, days: [30, 31])
    precondition(close.dates(through: date(2027, 4, 30)) == [date(2027, 4, 29), date(2027, 4, 30)])
    for repeats in Frequency.allCases {
      let rule = item("i", 1, date(2027, 1, 31), repeats).rule
      let all = rule.dates(through: date(2030, 1, 31))
      precondition(all.first == rule.start && zip(all, all.dropFirst()).allSatisfy { $0 < $1 })
      precondition(repeats != .once || all.count == 1)
      let before = rule.slots(from: date(2026, 1, 1), through: date(2027, 1, 30))
      precondition(before.allSatisfy { $0 < rule.start } && (repeats == .once) == before.isEmpty)
    }

    // Jan 2, 2027 is a Saturday and Jan 3 a Sunday. Both move to Friday, Jan 1.
    for start in [date(2027, 1, 2), date(2027, 1, 3)] {
      var rent = item("Rent", -1, start, .monthly)
      rent.beforeWeekend = true
      let first = rent.occurrences(through: date(2027, 1, 1))
      precondition(first.map(\.date) == [date(2027, 1, 1)] && first[0].original == start)
      precondition(rent.occurrence(on: date(2027, 2, 2)).date == date(2027, 2, 2))
    }
    let rent = item("Rent", -1, date(2027, 1, 1), .monthly)
    precondition(rent.sentence == "Every month on the 1st. Next: Jan 1, Feb 1, Mar 1.")
    precondition(item("x", -1, date(2027, 1, 1), .weekly).summary == "Every week on Friday")
    precondition(item("x", -1, date(2027, 1, 1), .yearly).sentence == "Every year on Jan 1. Next: Jan 1.")
    precondition([1, 2, 3, 4, 11, 12, 13, 21, 22, 23, 30, 31].map(ordinalDay) == [
      "1st", "2nd", "3rd", "4th", "11th", "12th", "13th", "21st", "22nd", "23rd", "30th",
      "last day",
    ])

    precondition(Frequency.weekly.perMonth(12_000) == 52_000)
    precondition(Frequency.biweekly.perMonth(-300_000) == -650_000)
    precondition(Frequency.yearly.perMonth(-10_000) == -833 && Frequency.once.perMonth(500) == 0)
    precondition(Frequency.five.perMonth(1_000) == 869)

    // Ends: chosen dates show. A date an older version filled in reads as never.
    let today = day(1, 4)
    let limit = cal.date(byAdding: .year, value: 5, to: today)!
    var rule = rent.rule
    precondition(rule.lastDate(today: today, limit: limit) == nil)
    rule.until = limit.plus(-40)
    rule.ends = nil
    precondition(rule.lastDate(today: today, limit: limit) == nil)
    rule.ends = true
    precondition(rule.lastDate(today: today, limit: limit) == rule.until)
    rule.ends = nil
    rule.until = day(6, 1)
    precondition(rule.lastDate(today: today, limit: limit) == day(6, 1))
  }

  // Saved budgets store these words.
  static func savedNames() {
    let old: [(Frequency, String)] = [
      (.once, "Once"), (.weekly, "Weekly"), (.biweekly, "Every two weeks"), (.monthly, "Monthly"),
      (.five, "Every five weeks"),
    ]
    precondition(old.allSatisfy { $0.rawValue == $1 } && Frequency.allCases.count == 10)
  }

  // MARK: Editing a series

  // The reported bug: a cleared $1,500 came back as new income after its date changed.
  static func movingAClearedPayment() {
    var p = manual([item("Bonus", 150_000, day(1, 6))])
    p.clearCash(p.schedules[0], date: day(1, 6))
    precondition(p.currentChecking == 270_000)
    let before = totals(p)
    for next in [day(1, 7), day(1, 29), day(3, 1), day(1, 4)] {
      var edited = p.schedules[0]
      edited.rule.start = next
      p.saveSchedule(edited)
      precondition(p.schedules.count == 1 && p.schedules[0].rule.start == next)
      precondition(p.currentChecking == 270_000 && upcoming(p, "Bonus").isEmpty)
      precondition(p.cleared == [p.schedules[0].key(next)] && p.cashHistory.count == 1)
      precondition(p.cashHistory[0].id == p.schedules[0].key(next))
      if next < day(2, 1) { precondition(totals(p) == before) }
    }
    // Correcting the amount corrects the record. Undo still works on the new date.
    var fixed = p.schedules[0]
    fixed.rule.amount = 140_000
    p.saveSchedule(fixed)
    precondition(p.currentChecking == 260_000 && upcoming(p, "Bonus").isEmpty)
    p.undoCash(p.schedules[0].key(p.schedules[0].rule.start))
    precondition(p.currentChecking == 120_000 && upcoming(p, "Bonus") == [140_000])

    // Making it repeat doesn't bring back the one already received.
    var once = manual([item("Bonus", 150_000, day(1, 6))])
    once.clearCash(once.schedules[0], date: day(1, 6))
    var series = once.schedules[0]
    series.rule.start = day(1, 8)
    series.rule.frequency = .weekly
    once.saveSchedule(series)
    precondition(once.currentChecking == 270_000)
    precondition(once.open(once.schedules[0], once.paymentStatus).first?.original == day(1, 15))
  }

  static func seriesEditsStartAtTheNextPayment() {
    // Rent was paid on the 1st, then the due date and amount change.
    var p = manual([item("Rent", -150_000, day(1, 1), .monthly)], on: day(1, 4))
    p.checkingDate = day(1, 1)
    p.clearCash(p.schedules[0], date: day(1, 1))
    precondition(p.currentChecking == -30_000)
    let before = totals(p)
    let old = p.schedules[0]
    var edited = old
    edited.rule = old.rule.starting(on: day(2, 5), replacing: day(2, 1))
    edited.rule.amount = -160_000
    let id = p.saveSchedule(edited)
    precondition(p.schedules.count == 2 && id != old.id && p.schedules[1].continues == old.id)
    precondition(p.schedules[0].rule.until == day(1, 31) && p.schedules[0].rule.amount == -150_000)
    precondition(p.currentChecking == -30_000 && totals(p) == before)
    precondition(p.cleared == [old.key(day(1, 1))] && p.overdueCash.isEmpty)
    precondition(upcoming(p, "Rent") == [] && p.schedules[1].dates(through: day(3, 31)) == [day(2, 5), day(3, 5)])
    precondition(p.lineage(of: p.schedules[1]).map(\.id) == [id, old.id])

    // Saving without a change, or only setting an end, keeps the series whole.
    var same = manual([item("Rent", -150_000, day(1, 31), .monthly)], on: date(2027, 2, 10))
    var open = same.schedules[0]
    open.rule = open.rule.starting(on: day(2, 28))
    open.rule.until = day(6, 30)
    open.rule.ends = true
    same.saveSchedule(open)
    precondition(same.schedules.count == 1 && same.schedules[0].rule.start == day(1, 31))
    precondition(same.schedules[0].dates(through: day(12, 31).plus(365)).last == day(6, 30))

    // An overdue bill is still open, so the edit includes it and it's held once.
    var late = manual([item("Water", -4_000, day(1, 2), .monthly)], on: day(1, 4))
    late.checkingDate = day(1, 1)
    precondition(late.overdueCash.count == 1)
    var water = late.schedules[0]
    water.rule.amount = -5_000
    late.saveSchedule(water)
    precondition(late.schedules.count == 1 && late.overdueCash.map(\.amount) == [-5_000])
    precondition(late.automaticBudget!.bills == 5_000)

    // Older saves can already hold a mark for a date the series no longer has.
    late.cleared.insert(CashSchedule.key(scheduleID: water.id, date: day(1, 1)))
    precondition(late.saveSchedule(late.schedules[0]) == water.id)
  }

  static func decisionsFollowTheirPayment() {
    // January is open. February was paid early, March was skipped, April changed once.
    var p = manual([item("Gym", -5_000, day(1, 10), .monthly)])
    let gym = p.schedules[0]
    p.clearCash(gym, date: day(2, 10))
    p.skipCash(gym, date: day(3, 10))
    p.changeOccurrence(gym.id, on: day(4, 10), date: day(4, 20), amount: -7_000)
    precondition(p.currentChecking == 115_000)
    var edited = p.schedules[0]
    edited.rule = edited.rule.starting(on: day(1, 15), replacing: day(1, 10))
    edited.rule.amount = -6_000
    p.saveSchedule(edited)
    let next = p.schedules[0]
    precondition(p.schedules.count == 1 && next.id == gym.id && p.currentChecking == 115_000)
    precondition(p.cleared == [next.key(day(2, 15))] && p.skipped == [next.key(day(3, 15))])
    precondition(p.cashHistory.map(\.id) == [next.key(day(2, 15))])
    let paid = next.occurrence(on: day(2, 15))
    precondition(paid.date == day(2, 10) && paid.amount == -5_000, "Paid keeps its day and amount")
    let open = p.open(next, p.paymentStatus).prefix(3)
    precondition(open.map(\.date) == [day(1, 15), day(4, 20), day(5, 15)])
    precondition(open.map(\.amount) == [-6_000, -7_000, -6_000])

    // Turning a bill into income turns its one-time amount too, but not what was paid.
    var flipped = p
    var income = flipped.schedules[0]
    income.rule.amount = 6_000
    flipped.saveSchedule(income)
    let turned = flipped.schedules[0]
    precondition(turned.occurrence(on: day(4, 15)).amount == 7_000)
    precondition(turned.occurrence(on: day(2, 15)).amount == -5_000)
    precondition(flipped.currentChecking == 115_000)
    var saved = BudgetBook.personal(on: day(1, 4))
    saved.plan = flipped
    precondition((try? BudgetBackup(book: saved)) != nil)

    // Skipping ahead a whole month keeps each decision in its month.
    var ahead = p
    var later = ahead.schedules[0]
    later.rule = later.rule.starting(on: day(2, 15), replacing: day(1, 15))
    ahead.saveSchedule(later)
    precondition(ahead.cleared == [next.key(day(2, 15))] && ahead.skipped == [next.key(day(3, 15))])

    // Changing how often keeps the paid one paid, and drops a skip with no equivalent.
    var often = p
    var weeks = often.schedules[0]
    weeks.rule.frequency = .quarterly
    often.saveSchedule(weeks)
    precondition(often.currentChecking == 115_000 && often.skipped.isEmpty)
    precondition(often.cashHistory.count == 1 && often.cleared.count == 1)
    var twice = p
    var days = twice.schedules[0]
    days.rule.frequency = .twice
    twice.saveSchedule(days)
    precondition(twice.cleared == [next.key(day(2, 15))] && twice.currentChecking == 115_000)
  }

  // MARK: One payment

  static func oneTimeChanges() {
    var p = manual([item("Rent", -50_000, day(1, 10), .weekly)])
    let rent = p.schedules[0]
    p.changeOccurrence(rent.id, on: day(1, 10), date: day(1, 12), amount: -55_000, note: " Late fee ")
    let row = p.flows.first { $0.name == "Rent" }!
    precondition(row.date == day(1, 12) && row.amount == -55_000 && row.due == day(1, 10))
    precondition(upcoming(p, "Rent") == [-55_000, -50_000, -50_000, -50_000])
    precondition(p.schedules[0].occurrence(on: day(1, 10)).note == "Late fee")
    precondition(p.automaticBudget!.bills == 205_000)

    // Clearing a moved payment uses its amount once, and undo puts it back where it was.
    p.clearCash(p.schedules[0], date: row.due!)
    precondition(p.currentChecking == 65_000 && p.cashHistory[0].amount == -55_000)
    precondition(upcoming(p, "Rent") == [-50_000, -50_000, -50_000])
    precondition(p.automaticBudget!.bills == 205_000)
    p.changeOccurrence(rent.id, on: day(1, 10), date: day(1, 11), amount: -1)
    precondition(p.schedules[0].occurrence(on: day(1, 10)).amount == -55_000, "Paid is final")
    p.undoCash(rent.key(day(1, 10)))
    precondition(p.currentChecking == 120_000 && p.flows.contains { $0.due == day(1, 10) })

    // Skipping a paid one first gives the money back.
    p.clearCash(p.schedules[0], date: day(1, 10))
    p.skipCash(p.schedules[0], date: day(1, 10))
    precondition(p.currentChecking == 120_000 && upcoming(p, "Rent").count == 3)
    p.restoreOccurrence(rent.id, on: day(1, 10))
    precondition(p.schedules[0].overrides == nil && p.skipped.isEmpty)
    precondition(upcoming(p, "Rent") == [-50_000, -50_000, -50_000, -50_000])

    // Moving one onto another payment's day keeps both.
    p.changeOccurrence(rent.id, on: day(1, 10), date: day(1, 17), amount: -50_000)
    precondition(p.flows.filter { $0.date == day(1, 17) && $0.name == "Rent" }.count == 2)
    p.clearCash(p.schedules[0], date: day(1, 17))
    precondition(p.flows.filter { $0.name == "Rent" }.first?.due == day(1, 10))
    p.undoCash(rent.key(day(1, 17)))
    // Putting back the usual date and amount leaves nothing behind.
    p.changeOccurrence(rent.id, on: day(1, 10), date: day(1, 10), amount: -50_000)
    precondition(p.schedules[0].overrides == nil)

    // A moved payment is overdue by its new date, not its original one.
    var late = p
    late.changeOccurrence(rent.id, on: day(1, 10), date: day(1, 13), amount: -50_000)
    late.advance(to: day(1, 12))
    precondition(late.overdueCash.isEmpty)
    late.advance(to: day(1, 14))
    precondition(late.overdueCash.map(\.date) == [day(1, 13)])
    precondition(late.overdueCash[0].due == day(1, 10))
    late.clearCash(late.schedules[0], date: late.overdueCash[0].due)
    precondition(late.overdueCash.isEmpty && late.currentChecking == 70_000)

    // A one-time bill changes directly.
    var single = manual([item("Tires", -40_000, day(1, 20))])
    single.changeOccurrence(
      single.schedules[0].id, on: day(1, 20), date: day(1, 22), amount: -42_000, note: "Front")
    precondition(single.schedules[0].rule.start == day(1, 22) && upcoming(single, "Tires") == [-42_000])
    precondition(single.schedules[0].occurrence(on: day(1, 22)).note == "Front")
  }

  static func movedAcrossThePeriod() {
    // January's rent moves into February, so January has more to spend.
    var p = manual([
      item("Pay", 300_000, day(1, 5)), item("Rent", -100_000, day(1, 30), .monthly),
    ])
    precondition(totals(p) == [300_000, 100_000, 0])
    let rent = p.schedules[1]
    p.changeOccurrence(rent.id, on: day(1, 30), date: day(2, 2), amount: -100_000)
    precondition(totals(p) == [300_000, 0, 0])
    p.advance(to: day(2, 1))
    p.clearCash(p.schedules[1], date: day(1, 30))
    precondition(p.automaticBudget!.bills == 200_000, "Moved January rent, plus February's")
    precondition(p.currentChecking == 20_000 && upcoming(p, "Rent") == [-100_000])

    // February's moves back into January, before the series would reach it.
    var early = manual([item("Rent", -100_000, day(2, 1), .monthly)])
    early.changeOccurrence(early.schedules[0].id, on: day(2, 1), date: day(1, 29), amount: -100_000)
    precondition(early.automaticBudget!.bills == 100_000)
    precondition(early.schedules[0].dates(through: day(1, 29)) == [day(2, 1)])
    precondition(early.schedules[0].dates(through: day(1, 28)).isEmpty)
    // A weekend at the start of a month does the same.
    var weekend = manual([item("Rent", -100_000, day(5, 1), .monthly)], on: day(4, 20))
    precondition(weekend.automaticBudget!.bills == 0)
    weekend.schedules[0].beforeWeekend = true
    precondition(weekend.automaticBudget!.bills == 100_000)
    precondition(weekend.flows.first { $0.name == "Rent" }?.date == day(4, 30))
  }

  // MARK: Linked checking

  static func bankMatches() {
    let today = day(1, 14)
    var p = linked(
      [item("Rent", -100_000, day(1, 2), .monthly)], [("r", day(1, 13), "CEDAR HILL", -104_000)],
      on: today)
    let rent = p.schedules[0]
    precondition(p.overdueCash.count == 1)
    p.changeOccurrence(rent.id, on: day(1, 2), date: day(1, 13), amount: -104_000)
    // The bank entry on the moved date settles it without being asked.
    precondition(p.overdueCash.isEmpty && totals(p) == [0, 104_000, 0])
    // An explicit match offers the moved date and amount, and keeps its identity.
    let row = p.feed.checkingTransactions[0]
    let choice = p.bankOccurrences(for: row).first!
    precondition(choice.date == day(1, 13) && choice.due == day(1, 2) && choice.amount == -104_000)
    precondition(p.matchChecking("r", occurrence: choice))
    precondition(p.feed.checkingMatches["r"]?.key == rent.key(day(1, 2)))
    precondition(p.cleared == [rent.key(day(1, 2))] && totals(p) == [0, 104_000, 0])
    precondition(!p.bankOccurrences(for: row).contains { $0.due == day(1, 2) })
    // A matched payment can't be skipped or edited away until the match is undone.
    p.skipCash(p.schedules[0], date: day(1, 2))
    precondition(p.skipped.isEmpty && p.cleared.count == 1)
    precondition(p.matchChecking("r", occurrence: nil) && p.cleared.isEmpty)
    precondition(totals(p) == [0, 104_000, 0])
  }

  static func editedBankSeries() {
    // Weekly pay on Fridays, matched on Jan 15. The next payday moves to Monday, Jan 18:
    // three days later, but a new payment.
    var p = linked(
      [item("Pay", 50_000, day(1, 1), .weekly)],
      [
        ("a", day(1, 1), "ACME", 50_000), ("b", day(1, 8), "ACME", 50_000),
        ("c", day(1, 15), "ACME", 52_000),
      ], on: day(1, 16))
    for (id, due) in [("a", day(1, 1)), ("b", day(1, 8)), ("c", day(1, 15))] {
      let row = p.feed.checkingTransactions.first { $0.id == id }!
      precondition(p.matchChecking(id, occurrence: p.bankOccurrences(for: row).first { $0.due == due }))
    }
    precondition(totals(p) == [252_000, 0, 0])
    var edited = p.schedules[0]
    edited.rule = edited.rule.starting(on: day(1, 18), replacing: day(1, 22))
    p.saveSchedule(edited)
    precondition(totals(p) == [252_000, 0, 0], "Three posted, and the 18th and 25th to come")
    precondition(upcoming(p, "Pay") == [50_000, 50_000])
    precondition(p.feed.checkingMatches.values.allSatisfy { p.cleared.contains($0.key) })

    // Renaming a bill the bank already paid doesn't make the paid one overdue.
    var power = linked(
      [item("PG&E", -12_000, day(1, 5), .monthly)], [("p", day(1, 6), "PG&E", -13_300)],
      on: day(1, 16))
    precondition(totals(power) == [0, 13_300, 0] && power.overdueCash.isEmpty)
    let status = power.paymentStatus
    precondition(power.open(power.schedules[0], status).first?.original == day(2, 5))
    var renamed = power.schedules[0]
    renamed.rule = renamed.rule.starting(on: day(2, 5))
    renamed.rule.name = "Electricity"
    renamed.rule.amount = -14_000
    power.saveSchedule(renamed)
    precondition(totals(power) == [0, 13_300, 0] && power.overdueCash.isEmpty)

    // A second deposit with the same name isn't claimed by the new part of the series.
    var pay = linked(
      [item("ACME", 200_000, day(1, 8), .biweekly)],
      [("a", day(1, 8), "ACME", 200_000), ("x", day(1, 12), "ACME", 9_000)], on: day(1, 16))
    let before = totals(pay)
    var raise = pay.schedules[0]
    raise.rule = raise.rule.starting(on: day(1, 22))
    raise.rule.amount = 220_000
    pay.saveSchedule(raise)
    precondition(totals(pay) == [before[0] + 20_000, 0, 0])

    // Moving a matched one-time payment keeps the match.
    var once = linked(
      [item("Refund", 30_000, day(1, 10))], [("r", day(1, 12), "IRS", 30_000)], on: day(1, 16))
    let row = once.feed.checkingTransactions[0]
    precondition(once.matchChecking("r", occurrence: once.bankOccurrences(for: row).first))
    var moved = once.schedules[0]
    moved.rule.start = day(2, 20)
    once.saveSchedule(moved)
    precondition(once.feed.checkingMatches["r"]?.date == day(2, 20))
    precondition(once.open(once.schedules[0], once.paymentStatus).isEmpty)
    precondition(!once.flows.contains { $0.name == "Refund" })
  }

  static func thisAndLater() {
    var p = manual([item("Pay", 100_000, day(1, 8), .biweekly)])
    p.schedules[0].incomeAccount = "acct"
    p.schedules[0].rule.until = day(6, 30)
    p.schedules[0].rule.ends = true
    let pay = p.schedules[0]
    p.changeOccurrence(pay.id, on: day(1, 8), date: day(1, 7), amount: 100_000)
    p.changeOccurrence(pay.id, on: day(2, 19), date: day(2, 18), amount: 130_000)
    p.skipCash(pay, date: day(3, 5))
    // A raise from Feb 5.
    p.changeLater(pay.id, from: day(2, 5), date: nil, amount: 110_000, note: "Raise")
    precondition(p.schedules.count == 2)
    let (old, new) = (p.schedules[0], p.schedules[1])
    precondition(old.id == pay.id && old.rule.until == day(2, 4) && new.rule.start == day(2, 5))
    precondition(old.dates(through: day(6, 30)) == [day(1, 8), day(1, 22)])
    precondition(old.occurrences(through: day(6, 30)).map(\.date) == [day(1, 7), day(1, 22)])
    precondition(new.incomeAccount == "acct" && new.rule.until == day(6, 30) && new.id != old.id)
    precondition(old.overrides?.count == 1 && new.overrides?.count == 2)
    precondition(new.occurrence(on: day(2, 5)).note == "Raise")
    precondition(new.occurrence(on: day(2, 19)).date == day(2, 18))
    precondition(new.occurrence(on: day(2, 19)).amount == 130_000)
    precondition(p.skipped == [new.key(day(3, 5))])
    let all = p.schedules.flatMap { $0.occurrences(through: day(3, 31)) }.filter { !p.skipped.contains($0.key) }
    precondition(all.map(\.amount) == [100_000, 100_000, 110_000, 130_000, 110_000])

    // From the first payment there's nothing earlier to keep, so the series just changes.
    var whole = manual([item("Rent", -90_000, day(1, 31), .monthly)])
    whole.changeLater(whole.schedules[0].id, from: day(1, 31), date: nil, amount: -95_000)
    precondition(whole.schedules.count == 1 && whole.schedules[0].rule.amount == -95_000)
    // The last day of the month survives a split in February.
    whole.changeLater(whole.schedules[0].id, from: day(2, 28), date: nil, amount: -99_000)
    precondition(whole.schedules[1].dates(through: day(3, 31)) == [day(2, 28), day(3, 31)])
    // Moving the date as well moves the later ones with it.
    whole.changeLater(whole.schedules[1].id, from: day(3, 31), date: day(4, 2), amount: nil)
    precondition(whole.schedules[2].dates(through: day(5, 31)) == [day(4, 2), day(5, 2)])
    precondition(whole.schedules[1].dates(through: day(5, 31)) == [day(2, 28)])
  }

  // After "This and later" for March, January and February are still to come.
  static func partsNeverOverlap() {
    var p = manual([item("Rent", -90_000, day(1, 10), .monthly)])
    let first = p.schedules[0].id
    p.changeLater(first, from: day(3, 10), date: nil, amount: -99_000)
    let later = p.schedules[1].id
    func due(_ p: Plan) -> [Date] {
      p.schedules.flatMap { $0.occurrences(through: day(5, 31)) }.map(\.date).sorted()
    }
    let expected = [day(1, 10), day(2, 10), day(3, 10), day(4, 10), day(5, 10)]
    precondition(due(p) == expected && p.follower(of: first)?.id == later)

    // Taking the end off the first part can't run it into the second.
    var endless = p
    var edited = endless.schedules[0]
    edited.rule.until = Rule.never
    edited.rule.ends = false
    endless.saveSchedule(edited)
    precondition(due(endless) == expected)
    edited.rule.amount = -95_000
    endless.saveSchedule(edited)
    precondition(due(endless) == expected && endless.schedules.count == 2)

    // Moving the second part back stops after the first part's last payment.
    var early = p
    var second = early.schedules[1]
    second.rule = second.rule.starting(on: day(1, 10), replacing: day(3, 10))
    early.saveSchedule(second)
    precondition(due(early) == expected)
    precondition(early.lastFixed(early.schedules[1], before: day(3, 10)) == day(2, 10))

    // Splitting the first part again keeps one chain.
    p.clearCash(p.schedules[0], date: day(1, 10))
    p.changeLater(first, from: day(2, 10), date: day(2, 12), amount: nil)
    precondition(p.schedules.count == 3 && p.follower(of: first)?.id == p.schedules[1].id)
    precondition(p.follower(of: p.schedules[1].id)?.id == later)
    precondition(due(p) == [day(1, 10), day(2, 12), day(3, 10), day(4, 10), day(5, 10)])
    precondition(p.lineage(of: p.schedules[2]).count == 3 && p.currentChecking == 30_000)
  }

  static func pastPayments() {
    // The balance already reflects a bill paid before it was entered.
    var p = manual([], on: day(1, 14))
    let rent = item("Rent", -100_000, day(1, 2), .monthly)
    p.saveSchedule(rent)
    p.settlePast(rent.id)
    precondition(p.currentChecking == 120_000 && p.automaticBudget!.bills == 100_000)
    precondition(p.cashHistory.map(\.date) == [day(1, 2)] && p.overdueCash.isEmpty)
    p.settlePast(rent.id)
    precondition(p.cashHistory.count == 1)
    // A balance from before the bill still has it to pay.
    var before = manual([], on: day(1, 14))
    before.checkingDate = day(1, 1)
    before.saveSchedule(rent)
    precondition(before.overdueCash.count == 1)
    before.settlePast(rent.id)
    precondition(before.currentChecking == 20_000 && before.overdueCash.isEmpty)
    precondition(before.automaticBudget!.bills == 100_000)
  }

  static func removing() {
    // Removing pay mid-month leaves what already arrived in the month's income.
    var p = linked(
      [item("ACME", 200_000, day(1, 1), .biweekly)], [("a", day(1, 1), "ACME", 200_000)],
      on: day(1, 10))
    precondition(totals(p) == [600_000, 0, 0])
    precondition(p.keptPayments(removing: p.schedules[0]).map(\.date) == [day(1, 1)])
    p.removeSchedule(p.schedules[0].id)
    precondition(totals(p) == [200_000, 0, 0] && upcoming(p, "ACME").isEmpty)
    // Once it's over, removing it again takes it off the list.
    p.removeSchedule(p.schedules[0].id)
    precondition(p.schedules.isEmpty)

    // One-time changes leave with the series. A payment that was made stays counted once.
    var q = manual([item("Rent", -50_000, day(1, 10), .weekly)])
    let rent = q.schedules[0]
    q.changeOccurrence(rent.id, on: day(1, 10), date: day(1, 6), amount: -55_000)
    q.changeOccurrence(rent.id, on: day(1, 17), date: day(1, 16), amount: -1_000)
    q.skipCash(rent, date: day(1, 24))
    q.clearCash(q.schedules[0], date: day(1, 10))
    q.removeSchedule(rent.id)
    precondition(q.currentChecking == 65_000 && q.automaticBudget!.bills == 55_000)
    precondition(upcoming(q, "Rent").isEmpty && q.skipped.isEmpty)
    q.removeSchedule(rent.id)
    precondition(q.schedules.isEmpty && q.currentChecking == 65_000)
    precondition(q.automaticBudget!.bills == 55_000 && q.cashHistory.count == 1)

    // With nothing paid, it goes completely.
    var r = manual([item("Gym", -5_000, day(1, 20), .monthly)])
    r.removeSchedule(r.schedules[0].id)
    precondition(r.schedules.isEmpty && r.automaticBudget!.bills == 0)
  }

  static func sampleHousehold() {
    var p = Plan.demo
    let closing = p.flows.last!.balance
    let rows = p.flows.count
    let i = p.schedules.firstIndex { $0.rule.name == "Mortgage" }!
    let loan = p.schedules[i]
    p.changeOccurrence(loan.id, on: day(1, 1), date: day(1, 4), amount: loan.rule.amount - 10_000)
    precondition(p.flows.last!.balance == closing - 10_000 && p.flows.count == rows)
    let row = p.flows.first { $0.schedule == loan.id }!
    precondition(row.date == day(1, 4) && row.due == day(1, 1))
    p.clearCash(p.schedules[i], date: day(1, 1))
    precondition(p.flows.first { $0.schedule == loan.id }!.cleared && p.flows.count == rows)
    // Changing the series leaves the paid one as it was.
    var edited = p.schedules[i]
    edited.rule = edited.rule.starting(on: day(2, 1))
    edited.rule.amount -= 20_000
    p.saveSchedule(edited)
    precondition(p.flows.count == rows)
    precondition(p.flows.last!.balance == closing - 10_000 - 5 * 20_000)
    // Bringing back a payment the sample leaves out.
    let hoa = p.schedules.first { !$0.exceptions.isEmpty }!
    p.restoreOccurrence(hoa.id, on: day(4, 5))
    precondition(p.flows.count == rows + 1)
  }

  // The bank shows twice-a-month pay as two monthly deposits.
  static func detection() {
    let rows = [(10, 1), (10, 15), (11, 1), (11, 15), (12, 1), (12, 15)].enumerated().map { i, d in
      ("p\(i)", date(2026, d.0, d.1), "ACME PAYROLL", 200_000)
    }
    func found(_ schedules: [CashSchedule], _ rows: [(String, Date, String, Int)]) -> Int {
      let p = linked(schedules, [], on: day(12, 22))
      return p.paymentSuggestions(
        from: rows.map {
          BankTransaction(
            id: $0.0, account: "a", date: $0.1, name: $0.2, amount: $0.3, pending: false)
        }).count
    }
    let monthly = rows.enumerated().filter { $0.offset % 2 == 0 }.map(\.element)
    precondition(found([], monthly) == 1, "Detection still finds a new paycheck")
    precondition(found([item("ACME PAYROLL", 200_000, day(1, 1), .twice)], monthly) == 0)
    precondition(found([item("ACME PAYROLL", 200_000, day(1, 1), .twice)], rows) == 0)
    precondition(found([item("ACME PAYROLL", 200_000, day(1, 1), .yearly)], monthly) == 1)
    let rent = (0..<3).map { ("r\($0)", date(2026, 10, 26).plus(28 * $0), "CEDAR", -90_000) }
    precondition(found([], rent) == 1)
    precondition(found([item("CEDAR", -90_000, date(2027, 1, 18), .four)], rent) == 0)

    // Setup accepts every repeat, and a late start keeps the day it was given.
    for repeats in Frequency.allCases {
      var setup = manual([], on: date(2027, 2, 10))
      setup.applyReviewedPayments([
        PaymentSuggestion(
          kind: .bill, name: "Bill", amount: 5_000, date: date(2026, 12, 31), frequency: repeats)
      ])
      if repeats == .once {
        precondition(setup.schedules.isEmpty)
        continue
      }
      let made = setup.schedules[0]
      precondition(made.rule.start >= setup.periodStart && made.rule.ends == false)
      precondition(made.rule.lastDate(today: setup.today, limit: setup.limit) == nil)
      if repeats == .monthly || repeats == .twice {
        precondition(made.rule.landingDays.last == 31, "\(repeats)")
        precondition(made.dates(through: day(3, 31)).last == day(3, 31))
      }
    }
  }

  // MARK: Backups

  static func backups() throws {
    var book = BudgetBook.personal(on: day(1, 4))
    var p = manual([
      item("Rent", -50_000, day(1, 10), .weekly), item("Pay", 90_000, day(1, 15), .twice),
    ])
    let rent = p.schedules[0]
    p.schedules[1].beforeWeekend = true
    p.changeOccurrence(rent.id, on: day(1, 10), date: day(1, 12), amount: -55_000, note: "Late fee")
    p.clearCash(p.schedules[0], date: day(1, 10))
    p.changeLater(rent.id, from: day(1, 24), date: day(1, 25), amount: -60_000)
    book.plan = p
    let backup = try BudgetBackup(book: book)
    let restored = try BudgetBackup.open(backup.file, code: backup.code).plan
    precondition(restored.schedules.map(\.overrides) == p.schedules.map(\.overrides))
    precondition(restored.schedules.map(\.continues) == p.schedules.map(\.continues))
    precondition(restored.schedules.map(\.rule.monthDays) == p.schedules.map(\.rule.monthDays))
    precondition(restored.currentChecking == p.currentChecking && totals(restored) == totals(p))
    precondition(restored.flows.map(\.balance) == p.flows.map(\.balance))

    func reject(_ change: (inout Plan) -> Void) {
      var bad = book
      change(&bad.plan)
      precondition((try? BudgetBackup(book: bad)) == nil)
    }
    let key = CashSchedule.dateKey(day(1, 10))
    reject { $0.schedules[0].overrides = [key: OccurrenceEdit(amount: .min)] }
    reject { $0.schedules[0].overrides = [key: OccurrenceEdit(amount: 0)] }
    reject { $0.schedules[0].overrides = [key: OccurrenceEdit(date: .distantFuture)] }
    reject { $0.schedules[0].overrides = [key: OccurrenceEdit(note: String(repeating: "a", count: 501))] }
    reject { $0.schedules[0].overrides = ["soon": OccurrenceEdit(amount: -1)] }
    reject { $0.schedules[0].overrides = ["99999999999999": OccurrenceEdit(amount: -1)] }
    reject { $0.schedules[1].rule.monthDays = [0, 15] }
    reject { $0.schedules[1].rule.monthDays = [] }
    reject { $0.schedules[1].rule.monthDays = [1, 2, 3] }

    // A 0.5.0 budget opens, and editing it counts everything once.
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .appendingPathComponent("Fixtures/budget-0.5.0.plist")
    var older = try PropertyListDecoder().decode(BudgetBook.self, from: Data(contentsOf: url)).plan
    precondition(older.schedules.allSatisfy { $0.overrides == nil && $0.rule.ends == nil })
    let checking = older.currentChecking
    for schedule in older.schedules {
      guard let next = older.open(schedule, older.paymentStatus).map(\.original).min() else { continue }
      var edited = schedule
      edited.rule = edited.rule.starting(on: next.plus(1), replacing: next)
      older.saveSchedule(edited)
    }
    precondition(older.currentChecking == checking && older.overdueCash.isEmpty)
    let again = try PropertyListDecoder().decode(
      Plan.self, from: PropertyListEncoder().encode(older))
    precondition(again.schedules.map(\.id) == older.schedules.map(\.id))
  }
}
