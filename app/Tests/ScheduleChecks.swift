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
    paymentsKeepTheirOwnKey()
    earlierPartsStopBeforeLaterOnes()
    removingAMiddlePart()
    editingWhatTheBankSettled()
    skippedOnce()
    removingWhatTheBankSettled()
    startsAreSavedAsShown()
    averageMonths()
    changesThatStopBeingChanges()
    askingAboutThePast()
    undoingAKeptPayment()
    pausing()
    holdsThatPostUnderANewID()
    keptPaymentsStayInOrder()
    onlyPaidPaymentsAreKept()
    wordsMatchWhatIsSaved()
    keptPaymentsComeBackToTheList()
    weekendDates()
    datesNearby()
    randomEdits()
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
    let half30 = item("h", 1, date(2027, 4, 30), .twice, days: [30, 31])
    precondition(half30.rule.slot(0) == date(2027, 4, 30))
    precondition(half30.rule.slots(from: date(2027, 4, 1), through: date(2027, 4, 29)) == [date(2027, 4, 29)])
    precondition(half30.sentence == "Twice a month on the 30th and last day. Next: Apr 30, May 30, May 31.")
    let noon = item("h", 1, date(2027, 1, 15).addingTimeInterval(43_200), .twice)
    precondition(noon.dates(through: date(2027, 2, 15)) == [date(2027, 1, 15), date(2027, 1, 31), date(2027, 2, 15)])
    var ended = item("h", 1, date(2027, 1, 10), .monthly)
    ended.rule.until = date(2027, 1, 5)
    precondition(ended.sentence == "Every month on the 10th.")
    precondition(item("h", 1, date(2027, 2, 28), .yearly, days: [29]).summary == "Every year on Feb 29")
    precondition(item("h", 1, date(2027, 4, 30), .yearly, days: [31]).summary == "Every year on Apr 30")

    // Looking near a date gives the same answer as counting from the start.
    for repeats in Frequency.allCases {
      for start in [date(2026, 1, 31), date(2026, 2, 28), date(2026, 4, 30), date(2026, 6, 15)] {
        let rule = item("j", 1, start, repeats).rule
        let all = rule.dates(through: date(2033, 1, 1))
        for step in stride(from: -40, through: 1500, by: 9) {
          let date = start.plus(step)
          precondition(rule.first(after: date) == all.first { $0 > date }, "\(repeats) \(date)")
          precondition(rule.first(after: date, inclusive: true) == all.first { $0 >= date })
          precondition(rule.last(before: date) == all.last { $0 < date }, "\(repeats) \(date)")
          precondition(rule.includes(date) == all.contains(date))
        }
        var ending = rule
        ending.until = date(2029, 5, 20)
        precondition(ending.last() == all.last { $0 <= ending.until })
      }
    }
    let ancient = item("k", 1, date(1900, 1, 1), .weekly).rule
    precondition(ancient.first(after: date(2150, 1, 1)) == date(2150, 1, 5))
    precondition(ancient.lands(near: date(2150, 1, 1), within: 7))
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
    let id = p.saveSchedule(edited)!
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

    // The second part can't move back onto the first part's payments. Nothing changes.
    var early = p
    var second = early.schedules[1]
    second.rule = second.rule.starting(on: day(1, 10), replacing: day(3, 10))
    precondition(early.saveSchedule(second) == nil && due(early) == expected)
    let limits = early.startLimits(
      for: early.schedules[1], from: day(3, 10), early.paymentStatus)
    precondition(limits.earliest == day(2, 11) && limits.latest == nil)
    second.rule = second.rule.starting(on: day(2, 11), replacing: day(1, 10))
    precondition(early.saveSchedule(second) == later)
    precondition(due(early) == [day(1, 10), day(2, 10), day(2, 11), day(3, 11), day(4, 11), day(5, 11)])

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
    precondition(p.keptPayments(removing: p.schedules[0], p.paymentStatus).map(\.date) == [day(1, 1)])
    p.removeSchedule(p.schedules[0].id)
    precondition(totals(p) == [200_000, 0, 0] && upcoming(p, "ACME").isEmpty)
    precondition(p.schedules.map(\.alone) == [true], "Kept on its own, out of the list")
    // It's gone from the totals' point of view only when the month is over.
    p.advance(to: day(2, 2))
    precondition(totals(p) == [0, 0, 0])

    // One-time changes leave with the series. A payment that was made stays counted once.
    var q = manual([item("Rent", -50_000, day(1, 10), .weekly)])
    let rent = q.schedules[0]
    q.changeOccurrence(rent.id, on: day(1, 10), date: day(1, 6), amount: -55_000)
    q.changeOccurrence(rent.id, on: day(1, 17), date: day(1, 16), amount: -1_000)
    q.skipCash(rent, date: day(1, 24))
    q.clearCash(q.schedules[0], date: day(1, 10))
    q.removeSchedule(rent.id)
    precondition(q.currentChecking == 65_000 && q.automaticBudget!.bills == 55_000)
    precondition(upcoming(q, "Rent").isEmpty && q.skipped.isEmpty && q.cashHistory.count == 1)
    // Undo still works, and the payment that comes back can be removed like any other.
    q.undoCash(q.cashHistory[0].id)
    precondition(q.currentChecking == 120_000 && upcoming(q, "Rent") == [-55_000])
    q.removeSchedule(q.schedules[0].id)
    precondition(q.schedules.isEmpty && q.currentChecking == 120_000)

    // With nothing paid, it goes completely.
    var r = manual([item("Gym", -5_000, day(1, 20), .monthly)])
    r.removeSchedule(r.schedules[0].id)
    precondition(r.schedules.isEmpty && r.automaticBudget!.bills == 0)
  }

  // MARK: Reported problems

  static func opens(_ p: Plan) -> Bool {
    var book = BudgetBook.personal(on: p.today)
    book.plan = p
    return (try? BudgetBackup(book: book)) != nil
  }

  // A paid payment that its series drops can't share a key with one that moves there.
  static func paymentsKeepTheirOwnKey() {
    var p = manual([item("Gym", -5_000, day(1, 10), .monthly)])
    p.clearCash(p.schedules[0], date: day(2, 10))
    var gym = p.schedules[0]
    gym.rule.frequency = .once
    p.saveSchedule(gym)
    p.clearCash(p.schedules[0], date: day(1, 10))
    precondition(p.currentChecking == 110_000)
    gym = p.schedules[0]
    gym.rule.start = day(2, 10)
    p.saveSchedule(gym)
    precondition(p.currentChecking == 110_000 && Set(p.cashHistory.map(\.id)).count == 2)
    precondition(p.cleared.count == 2 && opens(p))
    p.undoCash(p.schedules[0].key(day(2, 10)))
    precondition(p.currentChecking == 115_000 && p.cashHistory.count == 1)

    // February's payment, made early, stays out of January when the bill stops repeating.
    var early = manual([item("Gym", -5_000, day(1, 25), .weekly)], on: day(1, 20))
    early.clearCash(early.schedules[0], date: day(2, 1))
    precondition(totals(early) == [0, 5_000, 0])
    gym = early.schedules[0]
    gym.rule.frequency = .once
    early.saveSchedule(gym)
    precondition(totals(early) == [0, 5_000, 0] && early.currentChecking == 115_000)

    // An older version could leave a paid mark on a date its series no longer has.
    var older = manual([item("Gym", -5_000, day(1, 10))])
    let stray = older.schedules[0].key(day(2, 10))
    older.cleared.insert(stray)
    older.cashHistory.append(
      ClearedCash(id: stray, date: day(1, 4), name: "Gym", amount: -5_000))
    older.clearCash(older.schedules[0], date: day(1, 10))
    gym = older.schedules[0]
    gym.rule.start = day(2, 10)
    older.saveSchedule(gym)
    precondition(Set(older.cashHistory.map(\.id)).count == 2 && opens(older))
    precondition(older.currentChecking == 110_000)

    // The same with bank entries. Undoing one match leaves the other alone.
    var q = linked(
      [item("Gym", -5_000, day(1, 10), .monthly)],
      [("t1", day(1, 10), "CLUB", -5_100), ("t2", day(1, 28), "CLUB", -5_200)], on: day(1, 29))
    func match(_ row: String, _ due: Date) {
      let entry = q.feed.checkingTransactions.first { $0.id == row }!
      let choice = q.bankOccurrences(for: entry).first { $0.due == due }
      precondition(choice != nil && q.matchChecking(row, occurrence: choice))
    }
    match("t2", day(2, 10))
    gym = q.schedules[0]
    gym.rule.frequency = .once
    q.saveSchedule(gym)
    match("t1", day(1, 10))
    let before = totals(q)
    gym = q.schedules[0]
    gym.rule.start = day(2, 10)
    q.saveSchedule(gym)
    precondition(Set(q.feed.checkingMatches.values.map(\.key)).count == 2 && opens(q))
    precondition(before == [0, 5_100, 0] && q.matchChecking("t1", occurrence: nil))
    precondition(q.cleared == [q.feed.checkingMatches["t2"]!.key] && opens(q))
  }

  static func due(_ p: Plan, _ end: Date) -> [Date] {
    p.schedules.flatMap { $0.occurrences(through: end) }.map(\.date).sorted()
  }

  static func earlierPartsStopBeforeLaterOnes() {
    var p = manual([item("Rent", -100_000, day(1, 10), .monthly)])
    let first = p.schedules[0].id
    let later = p.changeLater(first, from: day(3, 10), date: nil, amount: -120_000)!
    // March 15 belongs to the second part, so this can't be saved for "this and later".
    precondition(p.changeLater(first, from: day(1, 10), date: day(3, 15), amount: nil) == nil)
    precondition(due(p, day(3, 31)) == [day(1, 10), day(2, 10), day(3, 10)])
    let limits = p.startLimits(for: p.schedules[0], from: day(1, 10), p.paymentStatus)
    precondition(limits.latest == day(3, 9))
    // A date in between is fine, and still ends before the second part.
    p.changeLater(first, from: day(1, 10), date: day(1, 20), amount: nil)
    precondition(due(p, day(3, 31)) == [day(1, 20), day(2, 20), day(3, 10)])
    precondition(p.follower(of: first)?.id == later)
  }

  static func removingAMiddlePart() {
    var p = manual([item("Rent", -100_000, day(1, 10), .monthly)])
    let a = p.schedules[0].id
    let c = p.changeLater(a, from: day(3, 10), date: nil, amount: -120_000)!
    let b = p.changeLater(a, from: day(2, 10), date: nil, amount: -110_000)!
    p.removeSchedule(b)
    precondition(p.follower(of: a)?.id == c && p.schedules.count == 2)
    var first = p.schedules.first { $0.id == a }!
    first.rule.until = Rule.never
    first.rule.ends = false
    p.saveSchedule(first)
    precondition(due(p, day(4, 30)) == [day(1, 10), day(2, 10), day(3, 10), day(4, 10)])
  }

  static func editingWhatTheBankSettled() {
    func tires() -> Plan {
      linked(
        [item("Tires", -40_000, day(1, 10))], [("t1", day(1, 10), "TIRES", -40_000)], on: day(1, 14))
    }
    func check(_ p: Plan, _ note: String) {
      precondition(totals(p) == [0, 40_000, 0], "\(note) \(totals(p))")
      precondition(p.overdueCash.isEmpty && !p.flows.contains { !$0.cleared && $0.amount < 0 }, note)
      precondition(p.feed.checkingMatches.count == 1 && opens(p), note)
    }
    precondition(totals(tires()) == [0, 40_000, 0])
    var moved = tires()
    var edit = moved.schedules[0]
    edit.rule.start = day(1, 25)
    moved.saveSchedule(edit)
    check(moved, "A new date")
    var renamed = tires()
    edit = renamed.schedules[0]
    edit.rule.name = "New Wheels"
    edit.rule.amount = -42_000
    renamed.saveSchedule(edit)
    check(renamed, "A new name and amount")
    // One payment the bank settled can't be changed on its own.
    var single = tires()
    let id = single.schedules[0].id
    precondition(
      single.changeOccurrence(id, on: day(1, 10), date: day(1, 25), amount: -40_000) == nil)
    precondition(totals(single) == [0, 40_000, 0] && single.schedules[0].rule.start == day(1, 10))

    // A hold counts the same after an edit. It still has to leave the balance.
    var hold = linked([item("PG&E", -12_000, day(1, 15), .monthly)], [], on: day(1, 14))
    hold.receiveTransactions(
      [
        BankTransaction(
          id: "h", account: "a", date: day(1, 14), name: "PG&E", amount: -12_300, pending: true)
      ], for: .checking)
    let before = (totals(hold), hold.flows.map(\.balance).last)
    precondition(before.0 == [0, 12_300, 0])
    var power = hold.schedules[0]
    power.rule = power.rule.starting(on: day(2, 20), replacing: day(2, 15))
    power.rule.name = "Electricity"
    hold.saveSchedule(power)
    precondition(totals(hold) == before.0 && opens(hold))
    precondition(hold.flows.filter { $0.name == "Pending · PG&E" }.map(\.amount) == [-12_300])
    precondition(hold.matchChecking("h", occurrence: nil) && hold.cleared.isEmpty)

    // Pausing a bill doesn't turn what was paid into spending.
    var paused = linked(
      [item("PG&E", -12_000, day(1, 5), .monthly)], [("p", day(1, 6), "PG&E", -13_300)],
      on: day(1, 16))
    paused.setActive(paused.schedules[0].id, false)
    precondition(totals(paused) == [0, 13_300, 0])

    // Pay that arrived before the series starts still counts after the series changes.
    var pay = linked(
      [item("ACME", 200_000, day(2, 5), .monthly)], [("a", day(1, 5), "ACME", 200_000)],
      on: day(1, 16))
    precondition(totals(pay) == [200_000, 0, 0])
    var job = pay.schedules[0]
    job.rule.name = "New job"
    job.rule.amount = 300_000
    pay.saveSchedule(job)
    precondition(totals(pay) == [200_000, 0, 0] && opens(pay))
    precondition(pay.schedules.first { $0.alone != true }?.rule.start == day(2, 5))
    pay.removeSchedule(job.id)
    precondition(totals(pay) == [200_000, 0, 0])
  }

  static func skippedOnce() {
    var p = manual([item("Tires", -40_000, day(1, 10))])
    p.skipCash(p.schedules[0], date: day(1, 10))
    let status = p.paymentStatus
    let shown = p.changes(in: p.schedules[0], listed: [p.schedules[0].id], status)
    precondition(p.open(p.schedules[0], status).isEmpty)
    precondition(shown.map(\.item.date) == [day(1, 10)] && shown[0].skipped)
    precondition(!status.settled.contains(p.schedules[0].key(day(1, 10))))
    var restored = p
    restored.restoreOccurrence(p.schedules[0].id, on: day(1, 10))
    precondition(upcoming(restored, "Tires") == [-40_000])
    // Saving a new date brings it back there.
    var edit = p.schedules[0]
    edit.rule.start = day(1, 20)
    p.saveSchedule(edit)
    precondition(p.skipped.isEmpty && upcoming(p, "Tires") == [-40_000])
    precondition(p.automaticBudget!.bills == 40_000)
  }

  static func removingWhatTheBankSettled() {
    var p = linked(
      [item("ACME", 200_000, day(1, 1))], [("a", day(1, 1), "ACME", 200_000)], on: day(1, 10))
    precondition(p.keptPayments(removing: p.schedules[0], p.paymentStatus).count == 1)
    p.removeSchedule(p.schedules[0].id)
    precondition(totals(p) == [200_000, 0, 0] && opens(p))

    // A bill stays a bill instead of becoming spending.
    var q = linked(
      [item("Rent", -90_000, day(1, 2), .monthly)], [("r", day(1, 3), "RENT", -91_000)],
      on: day(1, 10))
    q.removeSchedule(q.schedules[0].id)
    precondition(totals(q) == [0, 91_000, 0] && !q.flows.contains { $0.name == "Rent" })

    // Removing the first part of a series doesn't hand an old deposit to the next part.
    var pay = linked(
      [item("ACME", 200_000, day(1, 1), .monthly)],
      [("a", day(1, 1), "ACME", 200_000), ("x", day(1, 5), "ACME", 9_000)], on: day(1, 10))
    let first = pay.schedules[0].id
    pay.changeLater(first, from: day(2, 1), date: nil, amount: 210_000)
    precondition(totals(pay) == [200_000, 0, 0])
    pay.removeSchedule(first)
    precondition(totals(pay) == [200_000, 0, 0], "\(totals(pay))")

    // An old bill paid this month counts through the day it was paid.
    var r = manual([item("Dentist", -8_000, day(1, 20))])
    r.checkingDate = day(1, 1)
    r.advance(to: day(2, 3))
    r.clearCash(r.schedules[0], date: day(1, 20))
    let before = (totals(r), r.currentChecking)
    r.removeSchedule(r.schedules[0].id)
    precondition(totals(r) == before.0 && r.currentChecking == before.1)
  }

  static func startsAreSavedAsShown() {
    // January's rent is paid. A one-time bill can't be put on top of it.
    var p = manual([item("Rent", -100_000, day(1, 10), .monthly)], on: day(1, 15))
    p.checkingDate = day(1, 1)
    p.clearCash(p.schedules[0], date: day(1, 10))
    var once = p.schedules[0]
    once.rule.frequency = .once
    precondition(p.saveSchedule(once) == nil && p.schedules.count == 1)
    precondition(p.automaticBudget!.bills == 100_000 && p.overdueCash.isEmpty)

    // "This and later" can't move February ahead of January.
    var q = manual([item("Rent", -100_000, day(1, 10), .monthly)])
    let id = q.schedules[0].id
    precondition(q.changeLater(id, from: day(2, 10), date: day(1, 8), amount: nil) == nil)
    precondition(q.changeLater(id, from: day(2, 10), date: day(1, 10), amount: nil) == nil)
    precondition(q.schedules.count == 1)
    q.changeLater(id, from: day(2, 10), date: day(1, 11), amount: nil)
    precondition(q.schedules[1].rule.start == day(1, 11))

    // A series that ended with a payment made early starts again after it.
    var over = manual([item("Rent", -100_000, day(1, 10), .monthly)])
    over.schedules[0].rule.until = day(1, 10)
    over.schedules[0].rule.ends = true
    over.clearCash(over.schedules[0], date: day(1, 10))
    let limits = over.startLimits(for: over.schedules[0], from: nil, over.paymentStatus)
    precondition(limits.earliest == day(1, 11))
    var again = over.schedules[0]
    again.rule.until = Rule.never
    again.rule.ends = false
    again.rule.start = day(1, 5)
    precondition(over.saveSchedule(again) == nil)
    again.rule.start = limits.earliest!
    precondition(over.saveSchedule(again) != nil)
    precondition(due(over, day(2, 28)) == [day(1, 10), day(1, 11), day(2, 11)])
  }

  static func averageMonths() {
    var p = manual([item("Rent", -100_000, day(1, 10), .monthly)])
    let a = p.schedules[0].id
    p.changeLater(a, from: day(3, 10), date: nil, amount: -120_000)
    precondition(p.averageMonth(income: false, of: p.schedules) == 100_000, "Only the current one")
    p.setActive(a, false)
    precondition(p.averageMonth(income: false, of: p.schedules) == 120_000)
    p.setActive(a, true)
    p.schedules[1].rule.amount = 120_000
    precondition(p.averageMonth(income: true, of: p.schedules) == 120_000)
    precondition(p.averageMonth(income: false, of: p.schedules) == 100_000)
    p.schedules.append(item("Tires", -40_000, day(1, 10)))
    precondition(p.averageMonth(income: false, of: p.schedules) == 100_000)
  }

  static func changesThatStopBeingChanges() {
    var p = manual([item("Rent", -100_000, day(1, 10), .monthly)])
    let id = p.schedules[0].id
    p.changeOccurrence(id, on: day(1, 10), date: day(1, 10), amount: -110_000)
    p.changeOccurrence(id, on: day(2, 10), date: day(2, 12), amount: -100_000)
    var edit = p.schedules[0]
    edit.rule.amount = -110_000
    p.saveSchedule(edit)
    precondition(p.schedules[0].edit(on: day(1, 10)) == nil, "The series now says the same")
    precondition(p.schedules[0].edit(on: day(2, 10)) == OccurrenceEdit(date: day(2, 12)))
    edit = p.schedules[0]
    edit.rule.amount = -120_000
    edit.rule = edit.rule.starting(on: day(1, 12), replacing: day(1, 10))
    p.saveSchedule(edit)
    precondition(p.schedules[0].overrides == nil)
    precondition(upcoming(p, "Rent") == [-120_000])

    // A payment changed once, then "this and later": what the form shows is the new series.
    var q = manual([item("Rent", -100_000, day(1, 10), .monthly)])
    let rent = q.schedules[0].id
    q.changeOccurrence(rent, on: day(2, 10), date: day(2, 10), amount: -120_000)
    q.changeLater(rent, from: day(2, 10), date: day(2, 12), amount: -120_000)
    precondition(
      q.schedules[1].occurrences(through: day(3, 31)).map(\.amount) == [-120_000, -120_000])
    precondition(q.schedules[1].overrides == nil)
    // Putting the date back to the usual one doesn't keep the old move.
    var r = manual([item("Rent", -100_000, day(1, 10), .monthly)])
    let home = r.schedules[0].id
    r.changeOccurrence(home, on: day(2, 10), date: day(2, 14), amount: -100_000)
    r.changeLater(home, from: day(2, 10), date: nil, amount: -105_000)
    precondition(due(r, day(3, 31)) == [day(1, 10), day(2, 10), day(3, 10)])
  }

  static func askingAboutThePast() {
    func past(_ p: Plan) -> [Date] {
      p.schedules.flatMap { p.unsettledPast($0, p.paymentStatus) }.map(\.date)
    }
    // Moved to later this month, so it hasn't passed.
    var p = manual([item("Rent", -100_000, day(1, 10), .monthly)], on: day(1, 15))
    p.checkingDate = day(1, 1)
    precondition(past(p) == [day(1, 10)])
    p.changeOccurrence(p.schedules[0].id, on: day(1, 10), date: day(1, 20), amount: -100_000)
    precondition(past(p).isEmpty)
    // Due on a Sunday, so it left on the Friday before.
    var q = manual([item("Rent", -100_000, date(2027, 1, 3), .monthly)], on: date(2027, 1, 2))
    q.checkingDate = day(1, 1)
    q.schedules[0].beforeWeekend = true
    precondition(past(q) == [day(1, 1)])
    // Nothing from before this month counts, so there's nothing to ask or record.
    var r = manual([item("Rent", -100_000, date(2026, 12, 15), .monthly)], on: day(1, 14))
    precondition(past(r).isEmpty)
    r.settlePast(r.schedules[0].id)
    precondition(r.cleared.isEmpty && r.cashHistory.isEmpty)
  }

  static func match(_ p: inout Plan, _ row: String, _ due: Date) {
    let entry = p.feed.checkingTransactions.first { $0.id == row }!
    precondition(p.matchChecking(row, occurrence: p.bankOccurrences(for: entry).first { $0.due == due }))
  }
  static func hold(_ id: String, _ date: Date, _ name: String, _ amount: Int, pending: Bool = true)
    -> BankTransaction
  {
    BankTransaction(id: id, account: "a", date: date, name: name, amount: amount, pending: pending)
  }
  // An update from the bank. A hold that isn't listed has vanished.
  static func sync(_ p: inout Plan, on today: Date, _ rows: [BankTransaction]) {
    p.advance(to: today)
    let account = BankAccount(
      id: "a", name: "Checking", currency: "USD", balance: 300_000, available: nil, updated: today)
    p.receiveBank(
      BankBatch(accounts: [account], transactions: rows),
      window: DateInterval(start: day(12, 1), end: today), now: today)
  }

  static func undoingAKeptPayment() {
    let rent = item("Rent", -100_000, day(1, 10), .monthly)
    var p = linked([rent], [("r", day(1, 10), "CHECK #1042", -105_000)], on: day(1, 14))
    match(&p, "r", day(1, 10))
    p.removeSchedule(p.schedules[0].id)
    precondition(totals(p) == [0, 105_000, 0])
    p.matchChecking("r", occurrence: nil)
    precondition(totals(p) == [0, 0, 105_000] && p.schedules.isEmpty && p.overdueCash.isEmpty)
    precondition(p.cleared.isEmpty && opens(p))
    // An equal check can't quietly take its place.
    var q = linked(
      [rent],
      [("r1", day(1, 10), "CHECK #1042", -100_000), ("r2", day(1, 12), "CHECK #1099", -100_000)],
      on: day(1, 14))
    match(&q, "r1", day(1, 10))
    q.removeSchedule(q.schedules[0].id)
    q.matchChecking("r1", occurrence: nil)
    precondition(totals(q) == [0, 0, 200_000] && q.schedules.isEmpty)
    // A hold that never posts takes the kept copy with it.
    var gone = linked([item("PG&E", -12_000, day(1, 15), .monthly)], [], on: day(1, 14))
    sync(&gone, on: day(1, 14), [hold("h", day(1, 14), "PG&E", -12_300)])
    gone.removeSchedule(gone.schedules[0].id)
    precondition(totals(gone) == [0, 12_300, 0] && gone.schedules.count == 1)
    sync(&gone, on: day(1, 15), [])
    sync(&gone, on: day(1, 23), [])
    precondition(totals(gone) == [0, 0, 0] && gone.schedules.isEmpty && gone.overdueCash.isEmpty)
    // A payment someone also marked as paid stays paid.
    var both = linked([rent], [("r", day(1, 10), "RENT", -100_000)], on: day(1, 14))
    match(&both, "r", day(1, 10))
    both.cashHistory.append(
      ClearedCash(
        id: both.schedules[0].key(day(1, 10)), date: day(1, 10), name: "Rent", amount: -100_000))
    both.removeSchedule(both.schedules[0].id)
    both.matchChecking("r", occurrence: nil)
    precondition(totals(both) == [0, 100_000, 0] && both.schedules.count == 1)
  }

  static func pausing() {
    func check(_ p: Plan, _ note: String) {
      let before = (totals(p), p.currentChecking)
      var paused = p
      paused.setActive(p.schedules[0].id, false)
      precondition(totals(paused) == before.0, "\(note) \(before.0) \(totals(paused))")
      precondition(paused.currentChecking == before.1 && opens(paused), note)
      precondition(!paused.flows.contains { $0.name == "Rent" }, note)
      var removed = paused
      removed.removeSchedule(p.schedules[0].id)
      precondition(totals(removed) == before.0 && removed.currentChecking == before.1, note)
      var resumed = paused
      resumed.setActive(p.schedules[0].id, true)
      precondition(totals(resumed) == before.0, note)
    }
    let first = manual([item("Rent", -100_000, day(2, 1), .monthly)], on: day(1, 14))
    var p = first
    p.clearCash(p.schedules[0], date: day(2, 1))
    precondition(totals(p) == [0, 0, 0])
    check(p, "February's rent, paid in January")
    p = manual([item("Rent", -100_000, day(1, 10), .monthly)], on: day(12, 28))
    p.clearCash(p.schedules[0], date: day(1, 10))
    p.advance(to: day(1, 14))
    precondition(totals(p) == [0, 100_000, 0])
    check(p, "January's rent, paid in December")
    p = manual([item("Rent", -100_000, day(1, 5), .monthly)], on: day(1, 14))
    precondition(totals(p) == [0, 100_000, 0])
    check(p, "Before the balance was entered")
    p = linked([item("Rent", -100_000, day(12, 30), .quarterly)], [], on: day(1, 14))
    p.changeOccurrence(p.schedules[0].id, on: day(12, 30), date: day(1, 5), amount: -100_000)
    p.receiveTransactions(
      [hold("r", day(1, 5), "RENT", -100_000, pending: false)], for: .checking)
    precondition(totals(p) == [0, 100_000, 0])
    check(p, "Moved into January and paid by the bank")
    p = linked(
      [item("Rent", -100_000, day(5, 1), .monthly)], [("r", day(4, 30), "RENT", -100_000)],
      on: day(4, 30))
    p.schedules[0].beforeWeekend = true
    precondition(totals(p) == [0, 100_000, 0])
    check(p, "A Saturday paid on Friday, in the month before")
    // Open payments do go away.
    p = first
    p.advance(to: day(2, 1))
    precondition(totals(p) == [0, 100_000, 0])
    p.setActive(p.schedules[0].id, false)
    precondition(totals(p) == [0, 0, 0] && p.cleared.isEmpty)
  }

  static func holdsThatPostUnderANewID() {
    func start(_ repeats: Frequency = .monthly, _ more: [BankTransaction] = []) -> Plan {
      var p = linked([item("PG&E", -12_000, day(1, 15), repeats)], [], on: day(1, 14))
      sync(&p, on: day(1, 14), [hold("h", day(1, 14), "PG&E", -12_300)] + more)
      precondition(totals(p)[1] == 12_300)
      return p
    }
    func check(_ p: Plan, _ note: String) {
      for amount in [-12_300, -12_350] {
        let posted = hold("p", day(1, 15), "PG&E", amount, pending: false)
        var p = p
        sync(&p, on: day(1, 15), [posted])
        precondition(totals(p) == [0, -amount, 0], "\(note) \(totals(p))")
        precondition(p.feed.records["h"]?.status == .superseded && opens(p), note)
        sync(&p, on: day(1, 23), [posted])
        precondition(totals(p) == [0, -amount, 0], "\(note), a week later \(totals(p))")
      }
    }
    check(start(), "Not edited")
    var p = start(.once)
    var edit = p.schedules[0]
    edit.rule.name = "Electricity"
    edit.rule.amount = -14_000
    edit.rule.start = day(1, 25)
    p.saveSchedule(edit)
    check(p, "Renamed and moved")
    p = start()
    p.setActive(p.schedules[0].id, false)
    check(p, "Paused")
    p = start()
    p.removeSchedule(p.schedules[0].id)
    check(p, "Removed")

    // Two entries that fit equally well are left for the person.
    var two = start()
    two.setActive(two.schedules[0].id, false)
    sync(
      &two, on: day(1, 15),
      ["p1", "p2"].map { hold($0, day(1, 15), "PG&E", -12_300, pending: false) })
    precondition(two.feed.checkingMatches.keys.sorted() == ["h"])
    // One that already pays for something else is never taken.
    var taken = linked(
      [item("PG&E", -12_000, day(1, 15), .monthly), item("Solar", -12_300, day(1, 15))], [],
      on: day(1, 14))
    sync(&taken, on: day(1, 14), [hold("h", day(1, 14), "PG&E", -12_300)])
    taken.setActive(taken.schedules[0].id, false)
    taken.receiveTransactions(
      [hold("s", day(1, 14), "PG&E", -12_300, pending: false)], for: .checking)
    match(&taken, "s", day(1, 15))
    let solar = taken.feed.checkingMatches["s"]
    sync(&taken, on: day(1, 15), [])
    precondition(taken.feed.checkingMatches["s"] == solar && taken.feed.checkingMatches["h"] != nil)
    // Another merchant isn't it.
    var other = start()
    other.setActive(other.schedules[0].id, false)
    sync(&other, on: day(1, 15), [hold("x", day(1, 15), "SAFEWAY", -12_300, pending: false)])
    precondition(other.feed.checkingMatches["h"] != nil && other.feed.checkingMatches["x"] == nil)
  }

  static func keptPaymentsStayInOrder() {
    var p = manual([item("Rent", -100_000, day(1, 10), .monthly)])
    let a = p.schedules[0].id
    let c = p.changeLater(a, from: day(3, 10), date: nil, amount: -120_000)!
    let b = p.changeLater(a, from: day(2, 10), date: nil, amount: -110_000)!
    p.clearCash(p.schedules.first { $0.id == b }!, date: day(2, 10))
    p.removeSchedule(b)
    func part(_ id: UUID) -> CashSchedule { p.schedules.first { $0.id == id }! }
    precondition(p.lineage(of: part(c)).map(\.rule.start) == [day(3, 10), day(2, 10), day(1, 10)])
    precondition(p.follower(of: a)?.id == c)
    // The last part can't move onto the payment that was made.
    var early = part(c)
    early.rule = early.rule.starting(on: day(2, 10), replacing: day(3, 10))
    precondition(p.saveSchedule(early) == nil)
    let status = p.paymentStatus
    precondition(p.startLimits(for: part(c), from: day(3, 10), status).earliest == day(2, 11))
    precondition(
      p.conflict(for: part(c), from: day(3, 10), on: day(2, 10), status)
        == "Choose a date after Feb 10, when another Rent payment was due.")
    // The first part takes the paid one back when it runs on, instead of adding another.
    var on = part(a)
    on.rule.until = Rule.never
    on.rule.ends = false
    p.saveSchedule(on)
    precondition(due(p, day(3, 31)) == [day(1, 10), day(2, 10), day(3, 10)])
    precondition(p.schedules.count == 2 && p.cleared == [p.schedules[0].key(day(2, 10))])
    precondition(p.schedules[0].occurrence(on: day(2, 10)).amount == -110_000)
    precondition(p.cashHistory.map(\.id) == Array(p.cleared) && p.currentChecking == 10_000)

    // The same after changing how often and back.
    var q = manual([item("Gym", -5_000, day(1, 10), .monthly)])
    q.clearCash(q.schedules[0], date: day(2, 10))
    for repeats in [Frequency.quarterly, .monthly] {
      var edit = q.schedules.first { $0.alone != true }!
      edit.rule.frequency = repeats
      q.saveSchedule(edit)
    }
    precondition(q.schedules.count == 1 && q.cleared == [q.schedules[0].key(day(2, 10))])
    precondition(q.open(q.schedules[0], q.paymentStatus).prefix(2).map(\.date) == [day(1, 10), day(3, 10)])
    // Another payment can't land on a day that's already paid for.
    var r = manual([item("Gym", -5_000, day(1, 10), .monthly)])
    r.clearCash(r.schedules[0], date: day(2, 10))
    var edit = r.schedules[0]
    edit.rule.frequency = .once
    r.saveSchedule(edit)
    let once = r.schedules.first { $0.alone != true }!
    precondition(r.changeOccurrence(once.id, on: day(1, 10), date: day(2, 10), amount: -5_000) == nil)
    precondition(
      r.conflict(for: once, from: day(1, 10), on: day(2, 10), r.paymentStatus)
        == "Gym is already paid for Feb 10. Choose another date.")
    precondition(r.changeOccurrence(once.id, on: day(1, 10), date: day(2, 12), amount: -5_000) != nil)
  }

  static func onlyPaidPaymentsAreKept() {
    // A bill from before the balance counts as paid on its day.
    var p = manual([item("Rent", -100_000, day(1, 5), .monthly)], on: day(1, 15))
    p.checkingDate = day(1, 10)
    precondition(totals(p) == [0, 100_000, 0])
    p.removeSchedule(p.schedules[0].id)
    precondition(totals(p) == [0, 100_000, 0] && p.currentChecking == 120_000)
    precondition(p.cashHistory.map(\.date) == [day(1, 5)] && p.cleared.count == 1)
    // An earlier balance still had it to pay.
    p.setChecking(120_000, on: day(1, 1))
    precondition(p.overdueCash.isEmpty && totals(p) == [0, 100_000, 0])
    precondition(p.currentChecking == 20_000)
    // One that was never paid leaves with its series.
    var q = linked([item("Rent", -100_000, day(2, 1), .monthly)], [], on: day(2, 5))
    q.changeOccurrence(q.schedules[0].id, on: day(2, 1), date: day(1, 28), amount: -100_000)
    precondition(q.keptPayments(removing: q.schedules[0], q.paymentStatus).isEmpty)
    q.removeSchedule(q.schedules[0].id)
    precondition(q.schedules.isEmpty)
  }

  static func wordsMatchWhatIsSaved() {
    func words(_ p: inout Plan, saving draft: CashSchedule) -> String {
      let id = p.saveSchedule(draft)
      let saved = p.schedules.first { $0.id == id }!
      return saved.sentence(next: p.open(saved, p.paymentStatus).map(\.date))
    }
    var p = manual([item("Bonus", 150_000, day(1, 6))])
    p.clearCash(p.schedules[0], date: day(1, 6))
    var edit = p.schedules[0]
    edit.rule.frequency = .monthly
    edit.rule.start = day(1, 20)
    precondition(
      words(&p, saving: edit) == "Every month on the 20th. Next: Feb 20, Mar 20, Apr 20.")
    // It stops before the part that follows.
    var q = manual([item("Rent", -100_000, day(1, 10), .monthly)])
    let a = q.schedules[0].id
    let b = q.changeLater(a, from: day(3, 10), date: nil, amount: -120_000)!
    var second = q.schedules.first { $0.id == b }!
    second.rule = second.rule.starting(on: day(2, 11), replacing: day(3, 10))
    q.saveSchedule(second)
    var weekly = q.schedules.first { $0.id == a }!
    weekly.rule.frequency = .weekly
    weekly.rule.start = day(2, 1)
    precondition(words(&q, saving: weekly) == "Every week on Monday. Next: Feb 1, Feb 8.")
    // A one-time payment can't move ahead of the series it came from.
    var r = manual([item("Rent", -100_000, day(1, 10), .monthly)])
    r.clearCash(r.schedules[0], date: day(1, 10))
    var once = r.schedules[0]
    once.rule.frequency = .once
    once.rule.start = day(2, 10)
    let id = r.saveSchedule(once)!
    precondition(r.changeOccurrence(id, on: day(2, 10), date: day(1, 5), amount: -100_000) == nil)
    once = r.schedules.first { $0.id == id }!
    precondition(once.rule.start == day(2, 10))
    precondition(
      r.conflict(for: once, from: day(2, 10), on: day(1, 5), r.paymentStatus)
        == "Choose a date after Jan 10, when another Rent payment was due.")

    // A new name only needs a new preview when the bank matches by name.
    func remade(_ p: Plan, _ change: (inout CashSchedule) -> Void) -> Bool {
      var draft = p.schedules[0]
      draft.rule.name = "Ren"
      let first = PreviewKey(draft, in: p, p.paymentStatus)
      change(&draft)
      return first != PreviewKey(draft, in: p, p.paymentStatus)
    }
    let rent = item("Rent", -100_000, day(1, 10), .monthly)
    precondition(!remade(manual([rent])) { $0.rule.name = "Rents" })
    precondition(remade(manual([rent])) { $0.rule.name = "Rent" }, "Back to the saved name")
    precondition(remade(manual([rent])) { $0.rule.amount = -1 })
    precondition(remade(linked([rent], [], on: day(1, 4))) { $0.rule.name = "Rents" })
  }

  static func keptPaymentsComeBackToTheList() {
    var p = manual([item("Rent", -50_000, day(1, 10), .weekly)])
    p.clearCash(p.schedules[0], date: day(1, 10))
    p.removeSchedule(p.schedules[0].id)
    precondition(p.schedules[0].alone == true)
    p.undoCash(p.cashHistory[0].id)
    let one = p.schedules[0]
    precondition(one.alone == nil && p.nextOpen(one, p.paymentStatus)?.date == day(1, 10))
    p.skipCash(one, date: day(1, 10))
    precondition(p.changes(in: p.schedules[0], listed: [], p.paymentStatus).map(\.skipped) == [true])
    // Editing one makes it an ordinary payment too.
    var q = manual([item("Rent", -50_000, day(1, 10), .weekly)])
    q.clearCash(q.schedules[0], date: day(1, 10))
    q.removeSchedule(q.schedules[0].id)
    var edit = q.schedules[0]
    edit.rule.frequency = .monthly
    q.saveSchedule(edit)
    precondition(q.schedules.map(\.alone) == [nil])
  }

  static func weekendDates() {
    // Jan 3, 2027 is a Sunday, so this is due on Friday, Jan 1.
    var p = manual([item("Rent", -100_000, day(1, 3), .monthly)], on: day(1, 1))
    p.schedules[0].beforeWeekend = true
    let id = p.schedules[0].id
    precondition(p.changeLater(id, from: day(1, 3), date: day(1, 3), amount: nil) == nil)
    precondition(p.changeOccurrence(id, on: day(1, 3), date: day(1, 3), amount: -100_000)?.date == day(1, 3))
    precondition(p.changeLater(id, from: day(1, 3), date: day(1, 5), amount: nil) != nil)
  }

  // Starting close to a date gives the same payments as going through all of them.
  static func datesNearby() {
    for repeats in Frequency.allCases {
      var bill = item("j", -1, day(1, 31).plus(-900), repeats)
      bill.beforeWeekend = true
      let all = bill.rule.dates(through: day(6, 30))
      for (i, date) in all.enumerated() where i % 5 == 0 {
        bill.setEdit(OccurrenceEdit(date: date.plus(i % 2 == 0 ? 40 : -40)), on: date)
      }
      let items = bill.occurrences(through: day(6, 30))
      for step in stride(from: -950, through: 160, by: 37) {
        let lower = day(1, 31).plus(step)
        precondition(bill.rule.dates(from: lower, through: day(6, 30)) == all.filter { $0 >= lower })
        precondition(
          bill.occurrences(from: lower, through: day(6, 30)) == items.filter { $0.date >= lower })
      }
    }
    // A bill due long ago but paid this month still belongs to the month it was due.
    var p = manual([item("Dentist", -8_000, day(1, 20).plus(-400))])
    p.checkingDate = day(1, 1)
    p.clearCash(p.schedules[0], date: day(1, 20).plus(-400))
    precondition(totals(p) == [0, 0, 0] && p.currentChecking == 112_000)
  }

  // Many small edits in a row. Money that already moved never changes when a series is
  // edited, paused or removed, whatever came before.
  static func randomEdits() {
    struct Dice: RandomNumberGenerator {
      var state: UInt64
      mutating func next() -> UInt64 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        let mixed = (state ^ (state >> 33)) &* 0xff51_afd7_ed55_8ccd
        return mixed ^ (mixed >> 33)
      }
    }
    func moved(_ p: Plan) -> [Int] {
      let ahead = p.flows.filter { $0.schedule != nil && !$0.cleared && $0.date <= p.end }
      let late = p.overdueCash.filter { $0.amount < 0 && $0.date >= p.periodStart }
      let now = totals(p)
      return [
        now[0] - ahead.filter { $0.amount > 0 }.reduce(0) { $0 + $1.amount },
        now[1] + (ahead.filter { $0.amount < 0 }.map(\.amount) + late.map(\.amount)).reduce(0, +),
        now[2], p.currentChecking,
      ]
    }
    let kinds: [Frequency] = [.once, .weekly, .biweekly, .twice, .monthly, .monthly, .quarterly]
    for seed in 1...60 {
      var dice = Dice(state: UInt64(seed) &* 7919)
      func roll(_ range: ClosedRange<Int>) -> Int { Int.random(in: range, using: &dice) }
      let today = day(1, roll(3...28))
      let list = ["Alpha", "Bravo"].enumerated().map { i, name in
        item(
          name, (i == 0 ? 1 : -1) * (10_000 + 7 * i), day(1, 1).plus(roll(-20...45)),
          kinds[roll(0...6)])
      }
      let bank = seed % 2 == 0
      var rows = [BankTransaction]()
      var p: Plan
      if bank {
        for bill in list {
          for due in bill.occurrences(from: day(1, 1), through: today.plus(2)) {
            let date = min(today, due.date.plus(roll(0...2)))
            rows.append(
              hold(
                "r\(rows.count)", date, bill.rule.name, due.amount,
                pending: due.amount < 0 && date >= today.plus(-3)))
          }
        }
        p = linked(list, [], on: today)
        sync(&p, on: today, rows)
      } else {
        p = manual(list, on: today)
        p.checkingDate = day(1, roll(1...3))
      }
      for step in 1...12 {
        let status = p.paymentStatus
        guard let bill = p.schedules.filter({ $0.alone != true }).randomElement(using: &dice)
        else { break }
        let next = p.open(bill, status).prefix(3).randomElement(using: &dice)
        let before = moved(p)
        var keeps = false
        switch roll(0...9) {
        case 0: if let next { p.clearCash(bill, date: next.original) }
        case 1: if let next { p.skipCash(bill, date: next.original) }
        case 2, 3:
          guard let next, !bank else { continue }
          var edit = bill
          edit.rule = edit.rule.starting(
            on: max(p.today, next.original.plus(roll(-9...31))), replacing: next.original)
          edit.rule.frequency = kinds[roll(0...6)]
          edit.rule.monthDays = nil
          p.saveSchedule(edit)
          keeps = true
        case 4:
          guard let next, !bank else { continue }
          p.changeLater(
            bill.id, from: next.original, date: max(p.today, next.original.plus(roll(-9...9))),
            amount: bill.rule.amount * 2)
          keeps = true
        case 5:
          p.setActive(bill.id, !bill.rule.active)
          keeps = bill.rule.active
        case 6:
          p.removeSchedule(bill.id)
          keeps = true
        case 7:
          if let row = p.feed.checkingMatches.keys.sorted().randomElement(using: &dice) {
            p.matchChecking(row, occurrence: nil)
          }
        default:
          // A hold posts under a new ID, or never posts.
          guard let i = rows.firstIndex(where: \.pending) else { continue }
          let old = rows.remove(at: i)
          if roll(0...1) == 0 {
            rows.append(hold("n\(step)", old.date, old.name, old.amount, pending: false))
          }
          sync(&p, on: p.today.plus(1), rows)
          sync(&p, on: p.today.plus(8), rows)
        }
        let note = "seed \(seed) step \(step)"
        if keeps { precondition(moved(p) == before, "\(note) \(before) \(moved(p))") }
        precondition(p.schedules.allSatisfy { part in
          part.alone != true || p.cleared.contains(part.key(part.rule.start))
        }, note)
        let links = p.schedules.compactMap(\.continues)
        precondition(Set(links).count == links.count, note)
        precondition(Set(p.cashHistory.map(\.id)).count == p.cashHistory.count, note)
        let matches = p.feed.checkingMatches.values.map(\.key)
        precondition(Set(matches).count == matches.count && p.cleared.isSuperset(of: matches), note)
      }
      precondition(opens(p), "seed \(seed)")
    }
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

    reject { plan in
      plan.schedules = (0..<200).map { item("Old \($0)", -1, date(1900, 1, 1), .weekly) }
    }
    reject { plan in
      plan.schedules[0].overrides = Dictionary(
        uniqueKeysWithValues: (0..<5001).map {
          (CashSchedule.dateKey(day(1, 1).plus($0)), OccurrenceEdit(amount: -1))
        })
    }

    // The most bills a budget can hold still open, years after they started.
    var full = book
    full.plan.schedules = (0..<1000).map { item("Bill \($0)", -1, date(2021, 1, 1), .monthly) }
    precondition((try? BudgetBackup(book: full)) != nil)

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
