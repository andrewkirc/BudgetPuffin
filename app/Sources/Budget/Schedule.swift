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
// series changes in place. `Plan.replace` makes every such change, and keeps four rules:
//
// 1. Parts of a series never cover the same payment. A new date has to fall after the
//    last earlier payment and before the part that follows, or nothing is saved.
// 2. No two payments share a key. Later payments that were already paid, skipped or
//    changed once move to the payment that takes their place. A paid one with no such
//    place is kept on its own, out of the list. So is anything paid when a series goes.
//    Kept payments stay in the chain by date, and return if the series gets a date for them.
// 3. A payment the bank settled by itself is written down as a match first, so a new
//    name, amount or date can't turn it back into something to pay.
// 4. The dates a person sees before saving are the dates that are saved.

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
// Whole days, rounded so a clock change doesn't count.
private func daysApart(_ a: Date, _ b: Date) -> Int {
  Int(abs(a.timeIntervalSince(b) / 86400).rounded())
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
    // The 30th and the last day are the same day in April. Keep two payments.
    func early(_ month: Int) -> Date {
      min(
        landing(pair[0], monthsAfter: month), landing(pair[1], monthsAfter: month).plus(-1))
    }
    let position = n + (cal.startOfDay(for: start) <= early(0) ? 0 : 1)
    return position & 1 == 0 ? early(position >> 1) : landing(pair[1], monthsAfter: position >> 1)
  }

  // Starts near `lower`, so years of earlier dates cost nothing.
  func dates(from lower: Date = .distantPast, through end: Date) -> [Date] {
    let first = max(cal.startOfDay(for: start), lower)
    let last = min(end, until)
    guard active, first <= last else { return [] }
    var result = [Date]()
    var n = lower > start ? max(0, index(near: lower) - 3) : 0
    while true {
      let date = slot(n)
      guard date <= last else { return result }
      if date >= first { result.append(date) }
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

  // Which slot is about here. Worked out instead of counted from the start, so a series
  // that began in 1900 answers as fast as a new one.
  private func index(near date: Date) -> Int {
    if frequency == .once { return 0 }
    if let days = frequency.days {
      return (cal.dateComponents([.day], from: start, to: date).day ?? 0) / days
    }
    let months = cal.dateComponents(
      [.month], from: cal.dateInterval(of: .month, for: start)!.start,
      to: cal.dateInterval(of: .month, for: date)!.start
    ).month ?? 0
    return frequency == .twice ? months * 2 : months / (frequency.months ?? 1)
  }

  private func slots(around date: Date) -> [Date] {
    if frequency == .once { return [start] }
    let near = index(near: date)
    return (near - 3...near + 3).map(slot)
  }

  func first(after date: Date, inclusive: Bool = false) -> Date? {
    let first = cal.startOfDay(for: start)
    return slots(around: max(date, first)).first {
      $0 >= first && ($0 > date || (inclusive && $0 == date))
    }
  }

  // The last payment before a date, or the last of all.
  func last(before date: Date = .distantFuture) -> Date? {
    slots(around: min(date, until)).last {
      $0 >= cal.startOfDay(for: start) && $0 <= until && $0 < date
    }
  }

  func includes(_ date: Date) -> Bool {
    active && date <= until && first(after: date, inclusive: true) == date
  }

  func lands(near date: Date, within days: Int) -> Bool {
    slots(around: date).contains { daysApart($0, date) <= days }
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
    // A different repeat: the nearest payment, if it's clearly the same one. Both lists
    // are in order, so one pass finds every pair.
    let reach = (min(from.cycle, to.cycle) - 1) / 2
    var next = 0
    return old.compactMap { date in
      while next + 1 < new.count, daysApart(new[next + 1], date) < daysApart(new[next], date) {
        next += 1
      }
      guard next < new.count, daysApart(new[next], date) <= reach else { return nil }
      defer { next += 1 }
      return (date, new[next])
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

  // The payment a saved key stands for. Nil when it isn't one of this series'. A paused
  // series answers as if it were on.
  func payment(_ key: String) -> Occurrence? {
    let id = id.uuidString
    guard key.hasPrefix(id), let time = Double(key.dropFirst(id.count)) else { return nil }
    let original = Date(timeIntervalSince1970: time)
    var whole = rule
    whole.active = true
    return whole.includes(original) && !exceptions.contains(original)
      ? occurrence(on: original) : nil
  }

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

  // Every payment due from `lower` through `end`, in the order they're due.
  func occurrences(from lower: Date = .distantPast, through end: Date) -> [Occurrence] {
    let reach = beforeWeekend == true ? end.plus(2) : end
    // A payment can be moved here from outside these dates. Look those up one at a time.
    let moved = (overrides ?? [:]).compactMap { key, edit -> Date? in
      guard let date = edit.date, date >= lower, date <= end, let time = Double(key)
      else { return nil }
      let original = Date(timeIntervalSince1970: time)
      return (original < lower || original > reach) && rule.includes(original) ? original : nil
    }
    return (rule.dates(from: lower, through: reach) + moved)
      .filter { !exceptions.contains($0) }.map(occurrence)
      .filter { $0.date >= lower && $0.date <= end }
      .sorted { ($0.date, $0.original) < ($1.date, $1.original) }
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
    if repeats == .yearly {
      // Feb 29 is Feb 28 in most years. Name the day it aims for.
      let leap = cal.date(from: DateComponents(year: 2028, month: 2, day: 29))!
      let clamped = rule.landingDays[0] > dayOfMonth(rule.start)
        && cal.component(.month, from: rule.start) == 2
      return "\(repeats.title) on \((clamped ? leap : rule.start).brief)"
    }
    return "\(repeats.title) on the " + rule.landingDays.map(ordinalDay).joined(separator: " and ")
  }

  // "Every month on the 1st. Next: Jan 1, Feb 1, Mar 1."
  var sentence: String {
    if rule.frequency == .once { return "One time on \(usualDate(rule.start).brief)." }
    let dates = (0..<3).map { rule.slot($0) }.filter { $0 <= rule.until && $0 >= rule.start }
    return sentence(next: dates.map(usualDate))
  }

  // The same with the dates that are really left to pay, once a budget has the series.
  func sentence(next dates: [Date]) -> String {
    let count = rule.frequency == .yearly ? 1 : rule.frequency == .semiannual ? 2 : 3
    let next = dates.prefix(count).map(\.brief).joined(separator: ", ")
    return "\(summary)." + (next.isEmpty ? "" : " Next: \(next).")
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

// Where each payment stands, read from the forecast.
struct PaymentStatus {
  // A payment the bank settled by itself, judging by its name, amount and date.
  struct Match {
    let row: String
    let schedule: UUID
    let date: Date
    // Bank activity from this period can come before a series starts, right after setup.
    var beforeStart = false
  }
  var settled = Set<String>()
  var overdue = Set<String>()
  var matches = [Match]()
  // Checking entries that already count as something: one of these, a card payment, a
  // purchase and so on.
  var explained = Set<String>()
}

// What the preview of an edit depends on. It runs the forecast, so it's only made again when
// one of these changes. The name counts when it can decide which bank entry pays a bill.
struct PreviewKey: Equatable {
  private var draft: CashSchedule
  private let renamed: Bool
  private let schedules: [CashSchedule]
  private let marks: [Set<String>]
  private let days: [Date]

  init(_ draft: CashSchedule, in plan: Plan, _ status: PaymentStatus) {
    self.draft = draft
    renamed = plan.schedules.first { $0.id == draft.id }.map { $0.rule.name != draft.rule.name }
      ?? false
    if !plan.feed.checkingLinked { self.draft.rule.name = "" }
    schedules = plan.schedules
    marks = [plan.cleared, plan.skipped, status.settled, status.overdue]
    days = [plan.today, plan.checkingDate]
  }
}

extension Plan {
  // Read this once for a whole list. It runs the forecast.
  var paymentStatus: PaymentStatus {
    isDemo ? PaymentStatus() : AutomaticBudget.status(for: self)
  }

  // Nothing before this can still be open. Late payments count from the start of the
  // period, or from the day of a manual balance.
  private var openFrom: Date { cal.startOfDay(for: min(periodStart, checkingDate, today)) }

  private func isOpen(_ item: Occurrence, _ status: PaymentStatus) -> Bool {
    !skipped.contains(item.key) && !cleared.contains(item.key)
      && !status.settled.contains(item.key)
      && (cal.startOfDay(for: item.date) >= cal.startOfDay(for: today)
        || status.overdue.contains(item.key))
  }

  // Payments still to make or receive: today and later, plus any that are overdue.
  // A paused series answers as if it were on.
  func open(_ schedule: CashSchedule, through end: Date? = nil, _ status: PaymentStatus)
    -> [Occurrence]
  {
    var live = schedule
    live.rule.active = true
    return live.occurrences(from: openFrom, through: end ?? limit).filter { isOpen($0, status) }
  }

  // The next payment due. It's nearly always close, so look there before all five years.
  func nextOpen(_ schedule: CashSchedule, _ status: PaymentStatus) -> Occurrence? {
    for end in [forecastEnd, today.plus(400)] where end < limit {
      if let next = open(schedule, through: end, status).first { return next }
    }
    return open(schedule, status).first
  }

  // Past payments nobody has accounted for. Ones from before the balance and this
  // period don't count toward anything, so there's nothing to ask about them.
  func unsettledPast(
    _ schedule: CashSchedule, since start: Date = .distantPast, _ status: PaymentStatus
  ) -> [Occurrence] {
    schedule.occurrences(from: min(periodStart, checkingDate), through: today.plus(-1)).filter {
      $0.original >= start && !skipped.contains($0.key) && !cleared.contains($0.key)
        && !status.settled.contains($0.key)
    }
  }

  // Paid payments kept on their own, dated right after this part of the series.
  private func kept(after id: UUID) -> [CashSchedule] {
    var result = [CashSchedule]()
    while result.count < schedules.count,
      let next = schedules.first(where: { $0.continues == result.last?.id ?? id }),
      next.alone == true
    {
      result.append(next)
    }
    return result
  }

  // The series that takes over when this one ends.
  func follower(of id: UUID) -> CashSchedule? {
    let last = kept(after: id).last?.id ?? id
    return schedules.first { $0.continues == last && $0.alone != true }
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

  // The dates an edit from `split` can start on: after every earlier payment, and before
  // the part that follows. The date it has now always works.
  func startLimits(for schedule: CashSchedule, from split: Date?, _ status: PaymentStatus) -> (
    earliest: Date?, latest: Date?
  ) {
    let earlier = lineage(of: schedule).dropFirst().map { $0.rule.last() }
      + status.matches.filter { $0.schedule == schedule.id && $0.beforeStart }.map(\.date)
      + [schedule.rule.last(before: split ?? .distantFuture)]
    let first = earlier.compactMap { $0 }.max()?.plus(1)
    return (
      first.map { min($0, split ?? $0) }, follower(of: schedule.id)?.rule.start.plus(-1)
    )
  }

  // Why an edit from `split` can't start on this date, in one sentence. Nil when it can.
  func conflict(
    for schedule: CashSchedule, from split: Date?, on date: Date, _ status: PaymentStatus
  ) -> String? {
    let limits = startLimits(for: schedule, from: split, status)
    let name = schedule.rule.name
    if let earliest = limits.earliest, date < earliest {
      return "Choose a date after \(earliest.plus(-1).brief), when another \(name) payment was due."
    }
    if let latest = limits.latest, date > latest {
      return "Choose a date before \(latest.plus(1).brief), when the next part of \(name) starts."
    }
    if kept(after: schedule.id).contains(where: { $0.rule.start == date }) {
      return "\(name) is already \(schedule.rule.amount > 0 ? "received" : "paid") for \(date.brief). Choose another date."
    }
    return nil
  }

  // What repeating income or bills come to in an average month, counting only the ones
  // listed. While an earlier part of a series still has payments, its amount applies.
  func averageMonth(income: Bool, of listed: [CashSchedule]) -> Int {
    let rows = listed.filter {
      $0.rule.active && $0.rule.frequency != .once && ($0.rule.amount > 0) == income
    }
    return current(rows).reduce(0) { $0 + $1.rule.frequency.perMonth(abs($1.rule.amount)) }
  }

  // One part of each series. The earliest one listed is the one that applies now.
  func current(_ listed: [CashSchedule]) -> [CashSchedule] {
    let ids = Set(listed.map(\.id))
    return listed.filter { row in !lineage(of: row).dropFirst().contains { ids.contains($0.id) } }
  }

  // Payments someone can still put back: ones skipped this period or later, and changed
  // ones still to come. Includes earlier parts of the series, unless they have a row of
  // their own in `listed`.
  func changes(in schedule: CashSchedule, listed: Set<UUID>, _ status: PaymentStatus) -> [(
    schedule: CashSchedule, item: Occurrence, skipped: Bool
  )] {
    var result = [(schedule: CashSchedule, item: Occurrence, skipped: Bool)]()
    for part in lineage(of: schedule) where part.id == schedule.id || !listed.contains(part.id) {
      let id = part.id.uuidString
      let times = skipped.filter { $0.hasPrefix(id) }.compactMap { Double($0.dropFirst(id.count)) }
        + (part.overrides ?? [:]).keys.compactMap(Double.init)
      var whole = part.rule
      whole.active = true
      for original in part.exceptions.union(times.map(Date.init(timeIntervalSince1970:)))
      where original <= limit && whole.includes(original) {
        let item = part.occurrence(on: original)
        let left = skipped.contains(item.key) || part.exceptions.contains(original)
        guard left
          ? item.date >= periodStart && !cleared.contains(item.key)
          : isOpen(item, status) && part.edit(on: original) != nil
        else { continue }
        result.append((part, item, left))
      }
    }
    return result.sorted { ($0.item.date, $0.item.original) < ($1.item.date, $1.item.original) }
  }

  private func index(of id: UUID) -> Int? { schedules.firstIndex { $0.id == id } }

  // MARK: Edits

  // Save the whole series from its next open payment. Returns the series that holds the
  // edit, or nil if its date would land on another part of the series.
  @discardableResult
  mutating func saveSchedule(_ edited: CashSchedule, status: PaymentStatus? = nil) -> UUID? {
    guard let i = index(of: edited.id) else {
      schedules.append(edited)
      return edited.id
    }
    let old = schedules[i]
    let status = status ?? paymentStatus
    let next = open(old, status).map(\.original).min()
    guard old.rule.frequency == .once else {
      return replace(old.id, with: edited, from: next, status)
    }
    // A one-time payment that's settled is corrected, not repeated. A skipped one comes back.
    var plan = self
    plan.skipped.remove(old.key(old.rule.start))
    plan.schedules[i].exceptions = []
    guard let id = plan.replace(old.id, with: edited, from: old.rule.start, status) else {
      return nil
    }
    self = plan
    return id
  }

  // Change one payment and leave the rest of its series alone. Nil if it's already paid.
  @discardableResult
  mutating func changeOccurrence(
    _ id: UUID, on original: Date, date: Date, amount: Int, note: String = ""
  ) -> Occurrence? {
    let status = paymentStatus
    guard var schedule = unpaid(id, on: original, status) else { return nil }
    var edit = OccurrenceEdit(note: Self.tidy(note))
    if schedule.rule.frequency == .once {
      schedule.rule.start = date
      schedule.rule.amount = amount
      schedule.setEdit(edit, on: original)
      let saved = saveSchedule(schedule, status: status).flatMap(index)
      return saved.map { schedules[$0].occurrence(on: schedules[$0].rule.start) }
    }
    recordBankMatches(for: id, status)
    if date != schedule.usualDate(original) { edit.date = date }
    if amount != schedule.rule.amount { edit.amount = amount }
    guard let i = index(of: id) else { return nil }
    schedules[i].setEdit(edit, on: original)
    return schedules[i].occurrence(on: original)
  }

  // Change this payment and every later one. Nil keeps the series' own date or amount. A
  // weekend date isn't possible when the series moves those to Friday.
  @discardableResult
  mutating func changeLater(
    _ id: UUID, from original: Date, date: Date?, amount: Int?, note: String = ""
  ) -> UUID? {
    let status = paymentStatus
    guard var edited = unpaid(id, on: original, status),
      edited.beforeWeekend != true || date?.weekend != true
    else { return nil }
    edited.rule = edited.rule.starting(on: date ?? original, replacing: original)
    edited.rule.amount = amount ?? edited.rule.amount
    edited.rule.until = max(edited.rule.until, edited.rule.start)
    edited.setEdit(OccurrenceEdit(note: Self.tidy(note)), on: original)
    return replace(id, with: edited, from: original, status)
  }

  private func unpaid(_ id: UUID, on original: Date, _ status: PaymentStatus) -> CashSchedule? {
    let key = CashSchedule.key(scheduleID: id, date: original)
    guard !cleared.contains(key), !status.settled.contains(key) else { return nil }
    return schedules.first { $0.id == id }
  }

  private static func tidy(_ note: String) -> String? {
    let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
    return text.isEmpty ? nil : String(text.prefix(OccurrenceEdit.noteLimit))
  }

  // `split` is the first payment the edit applies to. Nil means every payment is settled.
  private mutating func replace(
    _ id: UUID, with changed: CashSchedule, from split: Date?, _ status: PaymentStatus
  ) -> UUID? {
    guard let i = index(of: id) else { return nil }
    let limits = startLimits(for: schedules[i], from: split, status)
    let start = changed.rule.start
    guard start >= limits.earliest ?? start, start <= limits.latest ?? start else { return nil }
    let saved = self
    recordBankMatches(for: id, status)
    let old = schedules[i]
    let after = follower(of: id)?.id
    var kept = kept(after: id)

    var next = changed
    if let latest = limits.latest, latest < next.rule.until {
      next.rule.until = latest
      next.rule.ends = true
    }
    var whole = old.rule
    whole.active = true
    let dates = whole.dates(through: limit)
    var past = split.map { split in dates.filter { $0 < split } } ?? dates
    let same = split.map { old.rule.starting(on: $0).sameTerms(as: next.rule) } == true
      && (old.beforeWeekend ?? false) == (next.beforeWeekend ?? false)
    if same {
      // Only the last date or another detail changed. Keep the series whole.
      next.rule.start = old.rule.start
      next.rule.monthDays = old.rule.monthDays
      past = []
    }
    let later = Array(dates.dropFirst(past.count))
    next.exceptions = []
    next.overrides = nil
    next.alone = nil
    // An older version could leave marks on dates the series no longer has. A new id
    // keeps them apart from the dates this edit uses.
    let known = Set(dates.map(old.key))
    let stray = cleared.union(skipped).union(cashHistory.map(\.id)).contains {
      $0.hasPrefix(id.uuidString) && !known.contains($0)
    }
    if !past.isEmpty || (stray && !same) { next.rule.id = UUID() }

    var fresh = next.rule
    fresh.active = true
    let new = fresh.dates(through: limit.plus(366))
    var moved = [String: CheckingMatch]()
    var used = Set<Date>()
    var paid = Set<Date>()
    let correction = old.rule.frequency == .once && next.rule.frequency == .once
    for (from, to) in Rule.counterparts(
      later, new, from: old.rule.frequency, to: next.rule.frequency)
    {
      used.insert(to)
      moved[old.key(from)] = CheckingMatch(scheduleID: next.id, date: to)
      if old.exceptions.contains(from) { next.exceptions.insert(to) }
      var edit = changed.edit(on: from) ?? OccurrenceEdit()
      if cleared.contains(old.key(from)) { paid.insert(to) }
      if paid.contains(to) && !correction {
        // Already paid, so it keeps the day and amount it had.
        let was = old.occurrence(on: from)
        edit.date = was.date
        edit.amount = was.amount
      } else if next.rule.frequency == .once {
        // One payment has no series to differ from. It's what the form shows.
        edit.date = nil
        edit.amount = nil
      } else if let amount = edit.amount, amount.signum() != next.rule.amount.signum() {
        edit.amount = -amount  // A bill that turned out to be income, or the reverse.
      }
      next.setChange(edit, on: to)
    }
    if correction {
      let matched = Set(feed.checkingMatches.values.map(\.key))
      for j in cashHistory.indices
      where moved[cashHistory[j].id] != nil && !matched.contains(cashHistory[j].id) {
        cashHistory[j].name = next.rule.name
        cashHistory[j].amount = next.rule.amount
      }
    }
    // A kept payment comes back, still paid, when the series has a date for it again.
    if next.rule.frequency != .once {
      for (from, to) in Rule.counterparts(
        kept.map(\.rule.start), new.filter { !used.contains($0) }, from: .once,
        to: next.rule.frequency)
      {
        let one = kept.remove(at: kept.firstIndex { $0.rule.start == from }!)
        paid.insert(to)
        moved[one.key(from)] = CheckingMatch(scheduleID: next.id, date: to)
        next.setChange(OccurrenceEdit(date: from, amount: one.rule.amount), on: to)
        schedules.removeAll { $0.id == one.id }
      }
    }
    let left = later.filter { moved[old.key($0)] == nil }.map(old.occurrence)
    kept += keepAlone(left.filter { cleared.contains($0.key) }, from: old)
    // That day is paid for. Another payment on it would count the same thing twice.
    guard !kept.contains(where: { new.contains($0.rule.start) && !paid.contains($0.rule.start) })
    else {
      self = saved
      return nil
    }
    skipped.subtract(left.map(\.key))
    rename(moved)

    let place = index(of: id)!
    if past.isEmpty {
      schedules[place] = next
    } else {
      schedules[place] = old.ending(before: split, keeping: past)
      schedules.insert(next, at: place + 1)
    }
    let first = next.rule.start
    link(
      kept.filter { $0.rule.start < first }.inOrder + [next.id]
        + kept.filter { $0.rule.start >= first }.inOrder,
      after: past.isEmpty ? old.continues : old.id, then: after)
    forgetOldParts()
    return next.id
  }

  // Join parts of a series, earliest first, between the ones on either side.
  private mutating func link(_ ids: [UUID], after first: UUID?, then last: UUID?) {
    var previous = first
    for id in ids + [last].compactMap({ $0 }) {
      if let i = index(of: id) { schedules[i].continues = previous }
      previous = id
    }
  }

  // Give payments a new identity in one pass, so none picks up its neighbor's marks.
  private mutating func rename(_ moved: [String: CheckingMatch]) {
    guard !moved.isEmpty else { return }
    let keys = moved.filter { cleared.contains($0.key) && $0.key != $0.value.key }.mapValues(\.key)
    if !keys.isEmpty {
      renamedPayments = (renamedPayments ?? [:]).mapValues { keys[$0] ?? $0 }
        .merging(keys) { earlier, _ in earlier }
    }
    skipped = Set(skipped.map { moved[$0]?.key ?? $0 })
    cleared = Set(cleared.map { moved[$0]?.key ?? $0 })
    for i in cashHistory.indices {
      if let match = moved[cashHistory[i].id] { cashHistory[i].id = match.key }
    }
    feed.checkingMatches = feed.checkingMatches.mapValues { moved[$0.key] ?? $0 }
  }

  // Keep payments that outlive their series, each as a one-time payment of its own. The
  // totals see the same dates and amounts, and no later edit can reach them.
  private mutating func keepAlone(_ items: [Occurrence], from schedule: CashSchedule)
    -> [CashSchedule]
  {
    var moved = [String: CheckingMatch]()
    let kept = items.map { item in
      let one = schedule.alone(item)
      moved[item.key] = CheckingMatch(scheduleID: one.id, date: item.date)
      return one
    }
    schedules += kept
    rename(moved)
    return kept
  }

  // Drop a kept payment once nothing says it was paid. The bank entry that paid it is
  // ordinary money again.
  mutating func dropKept(_ id: UUID) {
    guard schedules.contains(where: { $0.id == id && $0.alone == true }),
      !cashHistory.contains(where: { $0.id.hasPrefix(id.uuidString) }),
      !feed.checkingMatches.values.contains(where: { $0.scheduleID == id })
    else { return }
    unlink(id)
  }

  // The bank settles payments by name, amount and date. Write those down before an edit
  // changes any of them, so the same entry keeps paying for the same thing.
  private mutating func recordBankMatches(for id: UUID, _ status: PaymentStatus) {
    for match in status.matches where match.schedule == id {
      var paid = CheckingMatch(scheduleID: id, date: match.date)
      if match.beforeStart, let i = index(of: id) {
        var item = schedules[i].occurrence(on: match.date)
        item = Occurrence(
          schedule: id, original: item.original, date: match.date, name: item.name,
          amount: schedules[i].rule.amount, note: nil)
        var one = schedules[i].alone(item)
        one.continues = schedules[i].continues
        schedules.append(one)
        schedules[i].continues = one.id
        paid.scheduleID = one.id
      }
      cleared.insert(paid.key)
      feed.checkingMatches[match.row] = paid
    }
  }

  // A manual balance already includes what was due before its day. Those payments count
  // as paid, even though nobody marked them.
  private func beforeBalance(_ schedule: CashSchedule, _ status: PaymentStatus) -> [Occurrence] {
    guard !feed.checkingLinked else { return [] }
    let end = isDemo ? today : min(today, checkingDate)
    return schedule.occurrences(from: periodStart, through: end.plus(-1)).filter {
      !skipped.contains($0.key) && !cleared.contains($0.key) && !status.settled.contains($0.key)
    }
  }

  // Write down everything that counts as paid, so it still does once the series is paused
  // or gone.
  private mutating func recordPaid(for id: UUID, _ status: PaymentStatus) {
    recordBankMatches(for: id, status)
    guard let schedule = schedules.first(where: { $0.id == id }) else { return }
    beforeBalance(schedule, status).forEach { settle($0) }
  }

  // Mark a payment as made on its own day.
  private mutating func settle(_ item: Occurrence) {
    cleared.insert(item.key)
    if !isDemo && !cashHistory.contains(where: { $0.id == item.key }) {
      cashHistory.append(
        ClearedCash(id: item.key, date: item.date, name: item.name, amount: item.amount))
    }
  }

  // MARK: One payment

  // Pause a series, or bring it back. Only open payments go away.
  mutating func setActive(_ id: UUID, _ on: Bool) {
    if !on { recordPaid(for: id, paymentStatus) }
    if let i = index(of: id) { schedules[i].rule.active = on }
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
  mutating func settlePast(_ id: UUID, since start: Date = .distantPast) {
    guard let schedule = schedules.first(where: { $0.id == id }) else { return }
    unsettledPast(schedule, since: start, paymentStatus).forEach { settle($0) }
  }

  // MARK: Removing

  // Payments that still count after their series is removed: the ones that were paid. An
  // old bill paid this month counts through its history.
  func keptPayments(removing schedule: CashSchedule, _ status: PaymentStatus) -> [Occurrence] {
    let paid = cleared.union(status.settled).compactMap(schedule.payment)
      + beforeBalance(schedule, status)
    let recent = Set(cashHistory.filter { $0.date >= periodStart }.map(\.id))
    return paid.filter {
      !skipped.contains($0.key)
        && (max($0.date, $0.original) >= periodStart || recent.contains($0.key))
    }.sorted { ($0.date, $0.original) < ($1.date, $1.original) }
  }

  // Remove a series and its upcoming payments. Totals keep everything that already moved.
  mutating func removeSchedule(_ id: UUID) {
    let status = paymentStatus
    guard let part = schedules.first(where: { $0.id == id }) else { return }
    let paid = keptPayments(removing: part, status)
    recordPaid(for: id, status)
    guard let schedule = schedules.first(where: { $0.id == id }) else { return }
    let after = follower(of: id)?.id
    let kept = kept(after: id) + keepAlone(paid, from: schedule)
    skipped = skipped.filter { !$0.hasPrefix(id.uuidString) }
    schedules.removeAll { $0.id == id }
    link(kept.inOrder, after: schedule.continues ?? id, then: after)
    forgetOldParts()
  }

  // Take one part out of a chain and join what's on either side of it. What followed the
  // first part still remembers it, so it doesn't claim older bank activity as its own.
  private mutating func unlink(_ id: UUID) {
    guard let i = index(of: id) else { return }
    let part = schedules.remove(at: i)
    for j in schedules.indices where schedules[j].continues == id {
      schedules[j].continues = part.continues ?? id
    }
  }

  // Parts that are over and out of the list pile up as series change. After a year they
  // no longer affect any total.
  private mutating func forgetOldParts() {
    let cutoff = cal.date(byAdding: .year, value: -1, to: min(periodStart, checkingDate))!
    for part in schedules
    where (part.rule.until < cutoff || (part.rule.frequency == .once && part.rule.start < cutoff))
      && (part.alone == true || follower(of: part.id) != nil)
    {
      let last = ([part.rule.last()] + (part.overrides ?? [:]).values.map(\.date)).compactMap { $0 }
      if last.allSatisfy({ $0 < cutoff }) { unlink(part.id) }
    }
  }
}

extension Rule {
  fileprivate func sameTerms(as other: Rule) -> Bool {
    name == other.name && amount == other.amount && start == other.start
      && frequency == other.frequency && landingDays == other.landingDays
  }
}

extension [CashSchedule] {
  fileprivate var inOrder: [UUID] { sorted { $0.rule.start < $1.rule.start }.map(\.id) }
}

extension CashSchedule {
  // A one-time change that says the same as the series isn't a change.
  fileprivate mutating func setChange(_ change: OccurrenceEdit, on original: Date) {
    var edit = change
    if edit.date == usualDate(original) { edit.date = nil }
    if edit.amount == rule.amount { edit.amount = nil }
    setEdit(edit, on: original)
  }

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

  // A one-time copy of a single payment.
  fileprivate func alone(_ item: Occurrence) -> CashSchedule {
    var one = self
    one.rule = Rule(
      name: item.name, amount: item.amount, start: item.date, until: Rule.never, ends: false,
      merchant: rule.merchant)
    one.exceptions = []
    one.overrides = nil
    one.beforeWeekend = nil
    one.continues = nil
    one.alone = true
    return one
  }
}
