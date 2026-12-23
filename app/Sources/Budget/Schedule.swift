// SPDX-License-Identifier: MPL-2.0
import Foundation

// Bills and income that repeat, and changes to a single payment.
//
// The date a series first gives a payment is its identity. Paid marks, skips, cash
// history and bank matches all use that original date, so moving a payment or changing
// its amount never creates a second one.
//
// What already happened never changes. An edit to a series applies from its next open
// payment. Anything before that stays in the old series, which ends the day before, and
// the edit carries on as a new series that `continues` it. With nothing behind it, the
// series changes in place. Later payments that were already decided (paid early, skipped
// or changed once) follow the payment that takes their place.

// A one-time change to a single payment. Nil fields follow the series.
struct OccurrenceEdit: Codable, Equatable {
  var date: Date?
  var amount: Int?
  var note: String?
  static let noteLimit = 500
  var isEmpty: Bool { date == nil && amount == nil && (note ?? "").isEmpty }
}

// One payment, with any one-time change applied.
struct Occurrence: Identifiable, Equatable {
  let schedule: UUID
  let original: Date
  let date: Date
  let name: String
  let amount: Int
  let note: String?
  var key: String { CashSchedule.key(scheduleID: schedule, date: original) }
  var id: String { key }
}

// MARK: - Repeats

extension Frequency {
  // Repeats that keep their weekday.
  var days: Int? {
    switch self {
    case .weekly: 7
    case .biweekly: 14
    case .four: 28
    case .five: 35
    case .once, .twice, .monthly, .quarterly, .semiannual, .yearly: nil
    }
  }

  // Repeats that keep their day of the month.
  var months: Int? {
    switch self {
    case .monthly: 1
    case .quarterly: 3
    case .semiannual: 6
    case .yearly: 12
    case .once, .weekly, .biweekly, .twice, .four, .five: nil
    }
  }

  // Roughly how far apart payments are, in days.
  var cycle: Int { days ?? months.map { $0 * 30 } ?? (self == .twice ? 15 : Int.max) }

  var title: String {
    switch self {
    case .once: "Doesn’t repeat"
    case .weekly: "Every week"
    case .biweekly: "Every two weeks"
    case .twice: "Twice a month"
    case .four: "Every four weeks"
    case .five: "Every five weeks"
    case .monthly: "Every month"
    case .quarterly: "Every three months"
    case .semiannual: "Every six months"
    case .yearly: "Every year"
    }
  }

  // The monthly average of an amount that repeats, in whole cents.
  func perMonth(_ amount: Int) -> Int {
    let (times, years) =
      switch self {
      case .once: (0, 1)
      case .weekly: (52, 1)
      case .biweekly: (26, 1)
      case .twice: (24, 1)
      case .four: (13, 1)
      case .five: (73, 7)  // 365 days a year, 35 days apart
      case .monthly: (12, 1)
      case .quarterly: (4, 1)
      case .semiannual: (2, 1)
      case .yearly: (1, 1)
      }
    let parts = years * 12
    return (amount * times + amount.signum() * parts / 2) / parts
  }
}

private func dayOfMonth(_ date: Date) -> Int { cal.component(.day, from: date) }
private func daysApart(_ a: Date, _ b: Date) -> Int {
  abs(cal.dateComponents([.day], from: a, to: b).day ?? Int.max)
}

extension Rule {
  // A stand-in for no last date, inside the range a backup accepts.
  static let never = cal.date(from: DateComponents(year: 2199, month: 1, day: 1))!

  // The last date someone chose. Nil means the series doesn't end.
  func lastDate(today: Date, limit: Date) -> Date? {
    if let ends { return ends ? until : nil }
    // Older saves filled in a date five years out without asking.
    return until >= limit || until >= cal.date(byAdding: .year, value: 4, to: today)! ? nil : until
  }

  // The days of the month this lands on. 31 is always the last day.
  var landingDays: [Int] {
    let own = dayOfMonth(start)
    guard frequency == .twice else { return [monthDays?.first ?? own] }
    if let pair = monthDays, Set(pair).count == 2 { return pair.sorted() }
    // A payday at the end of a month usually pairs with the 15th.
    let first = monthDays?.first ?? (dayOfMonth(start.plus(1)) == 1 ? 31 : own)
    return [first, Self.partner(of: first)].sorted()
  }

  // The usual second day: 1st and 15th, 15th and last, or half a month away.
  static func partner(of day: Int) -> Int {
    switch day {
    case 1, 31: 15
    case 15: 31
    default: day < 15 ? day + 15 : day - 15
    }
  }

  private func landing(_ day: Int, monthsAfter n: Int = 0) -> Date {
    let first = cal.dateInterval(of: .month, for: start)!.start
    let month = cal.date(byAdding: .month, value: n, to: first)!
    return month.plus(min(day, cal.range(of: .day, in: .month, for: month)!.count) - 1)
  }

  // The nth date in the series, counting from its start. Always measured from the start,
  // so Jan 31 gives Feb 28 and then Mar 31. Negative numbers look back.
  func slot(_ n: Int) -> Date {
    if let days = frequency.days { return start.plus(days * n) }
    if let months = frequency.months {
      guard let day = monthDays?.first else {
        return cal.date(byAdding: .month, value: months * n, to: start)!
      }
      return landing(day, monthsAfter: months * n)
    }
    guard frequency == .twice else { return start }
    let pair = landingDays
    let position = n + (dayOfMonth(start) <= dayOfMonth(landing(pair[0])) ? 0 : 1)
    let late = landing(pair[1], monthsAfter: position >> 1)
    if position & 1 == 1 { return late }
    // The 30th and the last day are the same day in April. Keep two payments.
    return min(landing(pair[0], monthsAfter: position >> 1), late.plus(-1))
  }

  func dates(through end: Date) -> [Date] {
    guard active else { return [] }
    let last = min(end, until)
    var result = [Date]()
    var n = 0
    while true {
      let date = slot(n)
      guard date <= last else { return result }
      if date >= start { result.append(date) }
      if frequency == .once { return result }
      n += 1
    }
  }

  // Dates this repeat would have landed on before its first payment.
  func slots(from lower: Date, through upper: Date) -> [Date] {
    guard frequency != .once, lower <= upper else { return [] }
    var result = [Date]()
    for n in 1...64 {
      let date = cal.startOfDay(for: slot(-n))
      if date < lower { break }
      if date <= upper { result.append(date) }
    }
    return result.reversed()
  }

  // The first date after (or on) `date`, looking no further than a lifetime of payments.
  func first(after date: Date, inclusive: Bool = false) -> Date? {
    guard frequency != .once else { return start > date || (inclusive && start == date) ? start : nil }
    return (0...12_000).lazy.map { slot($0) }.first { $0 > date || (inclusive && $0 == date) }
  }

  func lands(near date: Date, within days: Int) -> Bool {
    let step = date < start ? -1 : 1
    for n in 0...12_000 {
      let slot = slot(n * step)
      if daysApart(slot, date) <= days { return true }
      if frequency == .once || (step > 0 ? slot > date : slot < date) { return false }
    }
    return false
  }

  // Start the same repeat on another date. `slot` is the payment the new date replaces,
  // or nil when the date is already one of this series'. A series on the 31st that
  // starts again on Feb 28 still lands on Mar 31.
  func starting(on date: Date, replacing slot: Date? = nil) -> Rule {
    var next = self
    next.start = date
    next.monthDays = nil
    let slot = slot ?? date
    let days = landingDays
    if frequency == .twice {
      var pair = days
      if date != slot {
        let length = cal.range(of: .day, in: .month, for: slot)!.count
        pair[dayOfMonth(slot) == min(pair[1], length) ? 1 : 0] = dayOfMonth(date)
      }
      next.monthDays = Set(pair).count == 2 ? pair.sorted() : nil
    } else if frequency.months != nil, date == slot, days[0] != dayOfMonth(date) {
      next.monthDays = days
    }
    return next
  }

  // Match each payment with the one that takes its place when the dates change.
  static func counterparts(_ old: [Date], _ new: [Date], from: Frequency, to: Frequency) -> [(
    Date, Date
  )] {
    guard let first = old.first, let start = new.first else { return [] }
    if from == to {
      // Moving the next date by whole cycles drops or adds the payments in between.
      let dropped = old.dropFirst().prefix { $0 <= start }.count
      let added = dropped > 0 ? 0 : new.dropFirst().prefix { $0 <= first }.count
      return old.indices.compactMap { i in
        let j = i - dropped + added
        return new.indices.contains(j) ? (old[i], new[j]) : nil
      }
    }
    // A different repeat: the nearest payment, if it's clearly the same one.
    let reach = (min(from.cycle, to.cycle) - 1) / 2
    var free = new
    return old.compactMap { date in
      guard let i = free.indices.min(by: { daysApart(free[$0], date) < daysApart(free[$1], date) }),
        daysApart(free[i], date) <= reach
      else { return nil }
      return (date, free.remove(at: i))
    }
  }
}

// MARK: - One schedule

extension CashSchedule {
  // Read a payment's key back into its schedule and original date.
  static func payment(for key: String) -> (schedule: UUID, original: Date)? {
    guard let id = UUID(uuidString: String(key.prefix(36))), let time = Double(key.dropFirst(36))
    else { return nil }
    return (id, Date(timeIntervalSince1970: time))
  }

  static func dateKey(_ date: Date) -> String { String(Int(date.timeIntervalSince1970)) }

  func edit(on original: Date) -> OccurrenceEdit? { overrides?[Self.dateKey(original)] }

  mutating func setEdit(_ edit: OccurrenceEdit?, on original: Date) {
    var all = overrides ?? [:]
    all[Self.dateKey(original)] = edit?.isEmpty == false ? edit : nil
    overrides = all.isEmpty ? nil : all
  }

  // Where the series puts a payment before any one-time change.
  func usualDate(_ original: Date) -> Date {
    guard beforeWeekend == true, original.weekend else { return original }
    return original.plus(cal.component(.weekday, from: original) == 7 ? -1 : -2)
  }

  func occurrence(on original: Date) -> Occurrence {
    let edit = edit(on: original)
    return Occurrence(
      schedule: id, original: original, date: edit?.date ?? usualDate(original), name: rule.name,
      amount: edit?.amount ?? rule.amount, note: edit?.note)
  }

  // Every payment due by `end`, in the order they're due.
  func occurrences(through end: Date) -> [Occurrence] {
    // A payment can be due before its original date, after a move or for a weekend.
    let early = (overrides ?? [:]).compactMap { key, edit -> Date? in
      guard let date = edit.date, date <= end, let time = Double(key) else { return nil }
      return Date(timeIntervalSince1970: time)
    }
    let reach = early.reduce(beforeWeekend == true ? end.plus(2) : end, max)
    return rule.dates(through: reach).filter { !exceptions.contains($0) }.map(occurrence)
      .filter { $0.date <= end }.sorted { ($0.date, $0.original) < ($1.date, $1.original) }
  }

  // The original dates of payments due by `end`. Use them with `key`. Use `occurrences`
  // for the day and amount that apply.
  func dates(through end: Date) -> [Date] { occurrences(through: end).map(\.original) }

  // "Every month on the 1st"
  var summary: String {
    let repeats = rule.frequency
    if repeats == .once { return "One time" }
    if repeats.days != nil {
      return "\(repeats.title) on \(rule.start.formatted(.dateTime.weekday(.wide)))"
    }
    if repeats == .yearly { return "\(repeats.title) on \(rule.start.brief)" }
    return "\(repeats.title) on the " + rule.landingDays.map(ordinalDay).joined(separator: " and ")
  }

  // "Every month on the 1st. Next: Jan 1, Feb 1, Mar 1."
  var sentence: String {
    if rule.frequency == .once { return "One time on \(usualDate(rule.start).brief)." }
    let count = rule.frequency == .yearly ? 1 : rule.frequency == .semiannual ? 2 : 3
    var draft = rule
    draft.active = true
    let dates = (0..<count).map { draft.slot($0) }.filter { $0 <= rule.until && $0 >= rule.start }
    return "\(summary). Next: " + dates.map { usualDate($0).brief }.joined(separator: ", ") + "."
  }
}

func ordinalDay(_ day: Int) -> String {
  if day >= 31 { return "last day" }
  let ending =
    switch day {
    case 1, 21: "st"
    case 2, 22: "nd"
    case 3, 23: "rd"
    default: "th"
    }
  return "\(day)" + ending
}

// MARK: - Changing a budget's schedules

extension Plan {
  typealias PaymentStatus = (settled: Set<String>, overdue: Set<String>)
  // Read this once for a whole list. It runs the forecast.
  var paymentStatus: PaymentStatus { isDemo ? ([], []) : AutomaticBudget.status(for: self) }

  // Payments still to make or receive: today and later, plus any that are overdue.
  // A paused series answers as if it were on.
  func open(_ schedule: CashSchedule, _ status: PaymentStatus) -> [Occurrence] {
    var live = schedule
    live.rule.active = true
    let current = cal.startOfDay(for: today)
    return live.occurrences(through: limit).filter {
      !skipped.contains($0.key) && !cleared.contains($0.key) && !status.settled.contains($0.key)
        && (cal.startOfDay(for: $0.date) >= current || status.overdue.contains($0.key))
    }
  }

  private func index(of id: UUID) -> Int? { schedules.firstIndex { $0.id == id } }

  // The series that takes over when this one ends.
  func follower(of id: UUID) -> CashSchedule? { schedules.first { $0.continues == id } }

  // The last payment an edit can't touch: one before `split` in this series, or the last
  // of the series it took over from. New dates have to come after it.
  func lastFixed(_ schedule: CashSchedule, before split: Date?) -> Date? {
    func dates(_ part: CashSchedule) -> [Date] {
      var rule = part.rule
      rule.active = true
      return rule.dates(through: split.map { max($0, limit) } ?? limit)
    }
    if schedule.rule.frequency != .once || split == nil,
      let own = dates(schedule).last(where: { date in split.map { date < $0 } ?? true })
    {
      return own
    }
    return lineage(of: schedule).dropFirst().first.flatMap { dates($0).last }
  }

  // Save the whole series. See the rule at the top of this file. Returns the series that
  // holds the edit.
  @discardableResult
  mutating func saveSchedule(_ changed: CashSchedule) -> UUID {
    guard let i = index(of: changed.id) else {
      schedules.append(changed)
      return changed.id
    }
    // Stop before the series that takes over, so the two never overlap.
    var edited = changed
    if let after = follower(of: changed.id), after.rule.start <= edited.rule.until {
      edited.rule.until = after.rule.start.plus(-1)
      edited.rule.ends = true
    }
    let old = schedules[i]
    let next = open(old, paymentStatus).map(\.original).min()
    // A one-time payment that's already settled is corrected, not repeated.
    let split = next ?? (old.rule.frequency == .once ? old.rule.start : nil)
    if let split {
      let same = old.rule.starting(on: split)
      if same.name == edited.rule.name, same.amount == edited.rule.amount,
        same.start == edited.rule.start, same.frequency == edited.rule.frequency,
        same.landingDays == edited.rule.landingDays,
        (old.beforeWeekend ?? false) == (edited.beforeWeekend ?? false)
      {
        // Only the last date or another detail changed. Keep the series whole.
        var kept = edited
        kept.rule.start = old.rule.start
        kept.rule.monthDays = old.rule.monthDays
        schedules[i] = kept
        return old.id
      }
    }
    return replace(i, with: edited, from: split)
  }

  // Change one payment and leave the rest of its series alone.
  mutating func changeOccurrence(
    _ id: UUID, on original: Date, date: Date, amount: Int, note: String = ""
  ) {
    guard let i = index(of: id), !cleared.contains(schedules[i].key(original)) else { return }
    let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
    var schedule = schedules[i]
    var edit = OccurrenceEdit(note: text.isEmpty ? nil : String(text.prefix(OccurrenceEdit.noteLimit)))
    if schedule.rule.frequency == .once {
      schedule.rule.start = date
      schedule.rule.amount = amount
      schedule.setEdit(edit, on: original)
      saveSchedule(schedule)
    } else {
      if date != schedule.usualDate(original) { edit.date = date }
      if amount != schedule.rule.amount { edit.amount = amount }
      schedules[i].setEdit(edit, on: original)
    }
  }

  // Change this payment and every later one. Nil keeps the series' own date or amount.
  mutating func changeLater(
    _ id: UUID, from original: Date, date: Date?, amount: Int?, note: String = ""
  ) {
    guard let i = index(of: id), !cleared.contains(schedules[i].key(original)) else { return }
    var edited = schedules[i]
    let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
    var edit = edited.edit(on: original) ?? OccurrenceEdit()
    edit.note = text.isEmpty ? nil : String(text.prefix(OccurrenceEdit.noteLimit))
    edited.rule = edited.rule.starting(on: date ?? original, replacing: original)
    if date != nil { edit.date = nil }
    if let amount {
      edited.rule.amount = amount
      edit.amount = nil
    }
    edited.rule.until = max(edited.rule.until, edited.rule.start)
    edited.setEdit(edit, on: original)
    replace(i, with: edited, from: original)
  }

  // `split` is the first payment the edit applies to. Nil means every payment is settled.
  @discardableResult
  private mutating func replace(_ i: Int, with edited: CashSchedule, from split: Date?) -> UUID {
    let old = schedules[i]
    var whole = old.rule
    whole.active = true
    let dates = whole.dates(through: limit)
    let past = split.map { split in dates.filter { $0 < split } } ?? dates
    let later = dates.dropFirst(past.count)

    var next = edited
    next.exceptions = []
    next.overrides = nil
    if !past.isEmpty {
      next.rule.id = UUID()
      next.continues = old.id
    }
    // An earlier payment keeps its day. Never start a second one on top of it.
    if let last = lastFixed(old, before: split), next.rule.start <= last,
      let start = next.rule.first(after: last)
    {
      next.rule = next.rule.starting(on: start)
    }
    var fresh = next.rule
    fresh.active = true
    let pairs = Rule.counterparts(
      Array(later), fresh.dates(through: limit.plus(366)), from: old.rule.frequency,
      to: next.rule.frequency)

    // Rename in one pass, so a payment never picks up its neighbor's state.
    var moved = [String: Date]()
    let correction = old.rule.frequency == .once && next.rule.frequency == .once
    for (from, to) in pairs {
      moved[old.key(from)] = to
      if old.exceptions.contains(from) { next.exceptions.insert(to) }
      var edit = edited.edit(on: from) ?? OccurrenceEdit()
      if cleared.contains(old.key(from)) && !correction {
        // Already paid, so it keeps the day and amount it had.
        let was = old.occurrence(on: from)
        edit.date = was.date == next.usualDate(to) ? nil : was.date
        edit.amount = was.amount == next.rule.amount ? nil : was.amount
      } else if let amount = edit.amount, amount.signum() != next.rule.amount.signum() {
        edit.amount = -amount  // A bill that turned out to be income, or the reverse.
      }
      next.setEdit(edit, on: to)
    }
    func renamed(_ key: String) -> String { moved[key].map(next.key) ?? key }
    let dropped = Set(later.map(old.key)).subtracting(moved.keys)
    skipped = Set(skipped.subtracting(dropped).map(renamed))
    cleared = Set(cleared.map(renamed))
    let matched = Set(feed.checkingMatches.values.map(\.key))
    for j in cashHistory.indices {
      let key = cashHistory[j].id
      guard moved[key] != nil else { continue }
      cashHistory[j].id = renamed(key)
      if correction && !matched.contains(key) {
        cashHistory[j].name = next.rule.name
        cashHistory[j].amount = next.rule.amount
      }
    }
    for (row, match) in feed.checkingMatches {
      if let date = moved[match.key] {
        feed.checkingMatches[row] = CheckingMatch(scheduleID: next.id, date: date)
      }
    }

    if past.isEmpty {
      schedules[i] = next
    } else {
      // Whatever followed the old series now follows this part of it.
      for j in schedules.indices where schedules[j].continues == old.id {
        schedules[j].continues = next.id
      }
      schedules[i] = old.ending(before: split, keeping: past)
      schedules.insert(next, at: i + 1)
    }
    return next.id
  }

  // Take a payment out of the forecast. Undo a paid mark first, so it can't stay in the
  // balance. A bank match has to be undone where it was made.
  mutating func skipCash(_ schedule: CashSchedule, date: Date) {
    let key = schedule.key(date)
    undoCash(key)
    guard !cleared.contains(key) else { return }
    skipped.insert(key)
  }

  // Put a skipped or changed payment back to what its series says.
  mutating func restoreOccurrence(_ id: UUID, on original: Date) {
    guard let i = index(of: id) else { return }
    skipped.remove(schedules[i].key(original))
    schedules[i].exceptions.remove(original)
    schedules[i].setEdit(nil, on: original)
  }

  // Record past payments as already made. They keep their own date, so a checking balance
  // entered after that day isn't reduced again.
  mutating func settlePast(_ id: UUID) {
    guard let i = index(of: id) else { return }
    let from = min(periodStart, checkingDate)
    for item in schedules[i].occurrences(through: today.plus(-1))
    where item.date >= from && !cleared.contains(item.key) && !skipped.contains(item.key) {
      cleared.insert(item.key)
      if !isDemo {
        cashHistory.append(
          ClearedCash(id: item.key, date: item.date, name: item.name, amount: item.amount))
      }
    }
  }

  // Earlier payments that still belong in this period's totals after a series is removed.
  func keptPayments(removing schedule: CashSchedule) -> [Occurrence] {
    guard let next = open(schedule, paymentStatus).map(\.original).min() else { return [] }
    return schedule.occurrences(through: limit).filter {
      $0.original < next && $0.date >= periodStart && !skipped.contains($0.key)
    }
  }

  // Remove upcoming payments. Ones from this period stay, so money that already moved
  // keeps counting. A series that's over is removed outright. Its paid marks remain.
  mutating func removeSchedule(_ id: UUID) {
    guard let i = index(of: id) else { return }
    let old = schedules[i]
    var whole = old.rule
    whole.active = true
    let next = keptPayments(removing: old).isEmpty
      ? nil : open(old, paymentStatus).map(\.original).min()
    let dates = whole.dates(through: limit)
    if let next {
      schedules[i] = old.ending(before: next, keeping: dates.filter { $0 < next })
    } else {
      schedules.remove(at: i)
    }
    skipped.subtract(dates.filter { date in next.map { date >= $0 } ?? true }.map(old.key))
  }

  // This series and the earlier ones it took over from, newest first.
  func lineage(of schedule: CashSchedule) -> [CashSchedule] {
    var result = [schedule]
    while let id = result.last?.continues, !result.contains(where: { $0.id == id }),
      let earlier = schedules.first(where: { $0.id == id })
    {
      result.append(earlier)
    }
    return result
  }
}

extension CashSchedule {
  fileprivate func ending(before split: Date?, keeping dates: [Date]) -> CashSchedule {
    var past = self
    if let split {
      past.rule.until = split.plus(-1)
      past.rule.ends = true
    }
    let keys = Set(dates.map(Self.dateKey))
    past.overrides = overrides?.filter { keys.contains($0.key) }
    if past.overrides?.isEmpty == true { past.overrides = nil }
    past.exceptions = exceptions.intersection(dates)
    return past
  }
}
