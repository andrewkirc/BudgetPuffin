// SPDX-License-Identifier: MPL-2.0
import Foundation

// One forecast for every savings and investment account. The Savings, Goals and
// Retirement pages all read it, so their numbers agree.

// 8.5% a year means 8.5% after twelve months, not 8.5% split in twelve and compounded.
func monthlyGrowth(_ yearly: Int) -> Double { pow(1 + Double(yearly) / 10000, 1.0 / 12) }

// 8.5%, 8.25% or 4%, without padding zeros.
func rateText(_ points: Int) -> String {
  (Double(points) / 100).formatted(
    .number.precision(.fractionLength(0...2)).locale(Locale(identifier: "en_US"))) + "%"
}

// An empty amount means none. Nil means it can't be read.
func centsOrZero(_ text: String) -> Int? {
  text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0 : parse(text)
}

enum SavingsScope: String, CaseIterable {
  case everything = "Everything"
  case savings = "Savings"
  case investments = "Investments"
  func includes(_ kind: AssetKind) -> Bool {
    switch self {
    case .everything: kind.saved
    case .savings: kind == .cash
    case .investments: kind.invested
    }
  }
}

// What goes into one account from today. Month 1 is the first month ahead. Repeating
// payments set the pace while they run. The amount someone typed covers every other
// month, and one-time payments come on top.
struct Contributions {
  struct Stream {
    var monthly: Int
    var from = 1
    var through = Int.max
  }
  var streams = [Stream]()
  var once = [Int: Int]()
  // What to take out of the pace for single payments in a series that were skipped, came
  // early or changed, and what the changed ones will be instead.
  var changes = [Int: Int]()
  var edits = [Int: Int]()
  var typed = 0
  var scheduled: Bool { !streams.isEmpty }
  func regular(in month: Int) -> Int {
    var sum: Int?
    for row in streams where row.from <= month && month <= row.through {
      sum = (sum ?? 0) + row.monthly
    }
    return sum ?? typed
  }
  // Everything that goes in. Leaving payments out never takes money back.
  func total(in month: Int) -> Int {
    max(0, regular(in: month) + changes[month, default: 0]) + edits[month, default: 0]
      + once[month, default: 0]
  }
  // The pace to show: the payments running now, or the first ones to start.
  var monthly: Int { regular(in: streams.map(\.from).min() ?? 1) }
  var note: String {
    let resumes = typed > 0 && streams.allSatisfy { $0.through < .max }
    return "From the payments that save into this account."
      + (resumes ? " When they end, your \(typed.wholeUSD) a month counts again." : "")
  }
}

struct SavingsOutlook {
  // Each list starts today and has one value a month.
  var balances: [Int]
  var added: [Int]
  var oneTime: [Int]
  var overflow: Int?
  var start: Int { balances[0] }
  // Enough months to draw a smooth line. Always the first, the last and each full year,
  // when one-time money arrives.
  var plotted: [Int] {
    let last = balances.count - 1
    let step = [1, 2, 3, 4, 6].first { $0 * 120 >= last } ?? 12
    return Array(stride(from: 0, to: last, by: step)) + [last]
  }
  func growth(at month: Int) -> Int {
    balances[month] - start - added[month] - oneTime[month]
  }
}

extension Rule {
  var monthlyAmount: Int { frequency.perMonth(amount) }
  // Older saves filled in a last date about five years out. That isn't a plan to stop
  // until it's near.
  func openEnded(today: Date) -> Bool {
    ends.map { !$0 } ?? (until >= start.plus(1640) && until >= today.plus(365))
  }
}

// Whole months from one date to the next, and the same thing by calendar month.
func months(from start: Date, to end: Date) -> Int {
  max(0, cal.dateComponents([.month], from: start, to: end).month ?? 0)
}
func calendarMonths(from start: Date, to end: Date) -> Int {
  let a = cal.dateComponents([.year, .month], from: start)
  let b = cal.dateComponents([.year, .month], from: end)
  return (b.year! - a.year!) * 12 + b.month! - a.month!
}

// Payments the bank already made. Finding them reads the whole bank history, and the
// savings pages ask for every account, so keep the answer until the budget changes.
private enum PostedPayments {
  private static let lock = NSLock()
  private static var last: (plan: Plan, keys: Set<String>)?
  static func keys(for plan: Plan) -> Set<String> {
    guard plan.feed.records.values.contains(where: { $0.destination == .checking }) else {
      return []
    }
    lock.lock()
    defer { lock.unlock() }
    if let last, last.plan == plan { return last.keys }
    let keys = Set(AutomaticBudget.settled(for: plan).map(\.key))
    last = (plan, keys)
    return keys
  }
}

extension Finances {
  func contributions(to account: Account, _ p: Plan?) -> Contributions {
    var result = Contributions(typed: account.kind.saved ? max(0, account.contribution ?? 0) : 0)
    guard let p else { return result }
    let today = cal.startOfDay(for: p.today)
    func month(_ date: Date) -> Int { months(from: today, to: date) + 1 }
    let moved = Set(
      (transfers ?? []).filter { $0.amount != 0 && $0.returned != true }.map(\.id))
    for schedule in p.schedules where schedule.saveTo == account.id {
      let rule = schedule.rule
      guard rule.active, rule.amount < 0 else { continue }
      // Skipped, already in the balance, or its day has passed. The bank can post a payment
      // on its day or a few days early. Clearing one in the sample never moves its balances.
      func gone(_ item: Occurrence) -> Bool {
        item.date < today || schedule.exceptions.contains(item.original)
          || p.skipped.contains(item.key)
          || (!p.isDemo && (p.cleared.contains(item.key) || moved.contains(item.key)))
          || (item.date <= today.plus(7) && PostedPayments.keys(for: p).contains(item.key))
      }
      let edited = (schedule.overrides ?? [:]).keys.compactMap(Double.init)
        .map(Date.init(timeIntervalSince1970:)).filter(rule.includes).map(schedule.occurrence)
      // A payment put off until later is still to come, whatever its first date was.
      for item in edited where item.original < today && !gone(item) {
        result.once[month(item.date), default: 0] -= item.amount
      }
      if rule.frequency == .once {
        let item = schedule.occurrence(on: rule.start)
        if rule.start >= today, rule.includes(rule.start), !gone(item) {
          result.once[month(item.date), default: 0] -= item.amount
        }
        continue
      }
      // The sample's schedules all stop at its last day.
      let endless = rule.openEnded(today: today) || (p.isDemo && rule.until >= horizon)
      let running = endless && rule.start < today
      var from = 1
      var through = Int.max
      if !running {
        // One that starts on a weekend can be paid the Friday before, even in the past.
        let start = max(today, rule.start)
        let dates = rule.dates(from: start, through: endless ? start.plus(400) : rule.until)
          .filter { schedule.usualDate($0) >= today }
        guard let first = dates.first, let last = dates.last else { continue }
        from = month(schedule.usualDate(first))
        if !endless {
          let items = dates.map(schedule.occurrence)
          guard !items.allSatisfy(gone) else { continue }
          // It ends when the payment after the last one would have been due. A new part
          // that takes over that day starts counting in the next month, so none counts twice.
          var longer = rule
          longer.until = last.plus(400)
          guard let next = longer.dates(through: longer.until).first(where: { $0 > last }) else {
            continue
          }
          through = months(from: today, to: schedule.usualDate(next))
          if through < from {
            // Over within a month, so count each payment that's left.
            for item in items where !gone(item) {
              result.once[month(item.date), default: 0] -= item.amount
            }
            continue
          }
        }
      }
      result.streams.append(.init(monthly: -rule.monthlyAmount, from: from, through: through))
      // The pace counts every payment as usual. Take out the ones that are gone or changed,
      // over the same months the pace spreads them, and add back what changed ones will be.
      let marked = p.skipped.union(p.cleared).union(moved).compactMap(schedule.payment)
        .map(\.original)
      let near = rule.dates(from: today, through: today.plus(9))
      for date in schedule.exceptions.union(marked).union(near).union(edited.map(\.original))
      where date >= today && rule.includes(date) {
        let usual = schedule.usualDate(date)
        guard running || usual >= today else { continue }
        let item = schedule.occurrence(on: date)
        let left = !gone(item)
        guard !left || item.date != usual || item.amount != rule.amount else { continue }
        let first = min(month(usual), through)
        let cycle = min(rule.frequency.months ?? (rule.frequency == .five ? 2 : 1), through - first + 1)
        for i in 0..<cycle {
          result.changes[first + i, default: 0] +=
            rule.amount * (i + 1) / cycle - rule.amount * i / cycle
        }
        if left { result.edits[month(item.date), default: 0] -= item.amount }
      }
    }
    return result
  }

  // Investments, or Retirement deposits that will become investments.
  func invests(_ p: Plan?, owner: Int?, scope: SavingsScope = .everything) -> Bool {
    scope != .savings
      && (accounts.contains { $0.kind.invested && (owner == nil || $0.owner == owner) }
        || unassignedDeposit(p, owner: owner) > 0)
  }

  // Name only the assumptions behind the accounts on screen.
  func assumption(_ p: Plan?, owner: Int?, scope: SavingsScope) -> String {
    let mine = accounts.filter { (owner == nil || $0.owner == owner) && scope.includes($0.kind) }
    let cash = mine.filter { $0.kind == .cash }
    var parts = [String]()
    if invests(p, owner: owner, scope: scope) {
      parts.append(
        mine.allSatisfy { !$0.kind.invested || $0.yearlyReturn == nil }
          ? "Assumes investments return \(rateText(rate)) a year."
          : "Uses the return you set for each investment, or \(rateText(rate)) a year.")
    }
    if !cash.isEmpty {
      parts.append(
        cash.contains { ($0.yearlyReturn ?? 0) != 0 }
          ? "Savings earn the interest you set." : "Savings earn no interest until you set a rate.")
    }
    return (parts + ["This is an estimate, not a promise."]).joined(separator: " ")
  }

  // Cash earns nothing until someone enters a rate. Investments follow the assumption.
  func yearlyReturn(_ account: Account) -> Int {
    account.yearlyReturn ?? (account.kind.invested ? rate : 0)
  }

  // Months until this person stops saving. Without an age still ahead, there's no end.
  func savingMonths(_ owner: Int) -> Int {
    profiles[owner].map { $0.age < $0.stop ? ($0.stop - $0.age) * 12 : .max } ?? .max
  }

  // Household totals are the sum of each person's rounded accounts, so views add up.
  func outlook(
    _ p: Plan?, owner: Int?, scope: SavingsScope = .everything, months: Int, rate: Int? = nil
  ) -> SavingsOutlook {
    let empty = Array(repeating: 0, count: months + 1)
    var result = SavingsOutlook(balances: empty, added: empty, oneTime: empty)
    let events = apportion(windfall - cost, weights: profiles.mapValues { _ in 1 })
    let limit = 1e18
    func plus(_ a: Int, _ b: Int) -> Int {
      let (sum, over) = a.addingReportingOverflow(b)
      return over ? Int(limit) : max(-Int(limit), min(Int(limit), sum))
    }
    for person in Set(profiles.keys).union(accounts.map(\.owner)).sorted()
    where owner == nil || owner == person {
      let mine = accounts.filter { $0.owner == person && scope.includes($0.kind) }
      let plans = mine.map { contributions(to: $0, p) }
      let growth = mine.map {
        monthlyGrowth($0.kind.invested ? rate ?? yearlyReturn($0) : yearlyReturn($0))
      }
      var values = mine.map { Double($0.value) }
      let profile = scope == .savings ? nil : profiles[person]
      // Retirement deposits that no account explains, and one-time money.
      var pool = 0.0
      let poolGrowth = monthlyGrowth(rate ?? self.rate)
      var added = 0
      var oneTime = 0
      func note(_ month: Int) {
        for value in values + [pool] {
          result.balances[month] = plus(result.balances[month], Int(value.rounded()))
        }
        result.added[month] = plus(result.added[month], added)
        result.oneTime[month] = plus(result.oneTime[month], oneTime)
      }
      note(0)
      guard months > 0 else { continue }
      let retires = savingMonths(person)
      for month in 1...months {
        var invested = 0
        if month <= retires {
          for i in mine.indices {
            let regular = plans[i].regular(in: month)
            let amount = plans[i].total(in: month)
            values[i] += Double(amount)
            added += amount
            if mine[i].kind.invested { invested += regular }
          }
        }
        if let profile, profile.age * 12 + month <= profile.stop * 12 {
          let raise = pow(1 + Double(profile.raise) / 10000, Double((month - 1) / 12))
          // The Retirement deposit is the person's total. Deposits already going into
          // an account are part of it, so only the rest is added here.
          let rest = max(0, Int((Double(profile.monthly) * raise).rounded()) - invested)
          pool += Double(rest)
          added += rest
        }
        // A one-time cost comes out of the investments themselves, so what's left grows
        // at its own return. Any shortfall waits, without interest, for the next deposits.
        if pool < 0 {
          let held = mine.indices.filter { mine[$0].kind.invested && values[$0] > 0 }
          let total = held.reduce(0) { $0 + values[$1] }
          let kept = max(0, 1 + pool / max(total, 1e-9))
          for i in held { values[i] *= kept }
          pool = min(0, pool + total)
        }
        for i in mine.indices where values[i] > 0 { values[i] *= growth[i] }
        if pool > 0 { pool *= poolGrowth }
        // Money expected in five years arrives after five full years, before it can grow.
        if profile != nil && month == eventYear * 12 {
          pool += Double(events[person, default: 0])
          oneTime += events[person, default: 0]
        }
        for i in values.indices where values[i] > limit {
          values[i] = limit
          result.overflow = min(result.overflow ?? month, month)
        }
        if pool > limit {
          pool = limit
          result.overflow = min(result.overflow ?? month, month)
        }
        note(month)
        if result.balances[month] >= Int(limit) {
          result.overflow = min(result.overflow ?? month, month)
        }
      }
    }
    return result
  }

  // Deposits entered on the Retirement page that no account explains yet.
  func unassignedDeposit(_ p: Plan?, owner: Int?) -> Int {
    profiles.filter { (owner == nil || $0.key == owner) && $0.value.age < $0.value.stop }
      .reduce(0) { sum, row in
        let known = accounts.filter { $0.owner == row.key && $0.kind.invested }
          .reduce(0) { $0 + contributions(to: $1, p).regular(in: 1) }
        return sum + max(0, row.value.monthly - known)
      }
  }

  // Months until the last selected person stops saving. Nil until an age is entered.
  func monthsToRetirement(owner: Int?) -> Int? {
    let years =
      profiles.filter { (owner == nil || $0.key == owner) && $0.value.hasAge }
      .map { $0.value.stop - $0.value.age }.max() ?? 0
    return years > 0 ? min(60, years) * 12 : nil
  }
}

// When a goal is reached at today's pace, and what a chosen date would take.
struct GoalOutlook: Equatable {
  enum Status { case funded, onTrack, behind, going, noPace }
  var monthly = 0
  var arrival: Int?
  var due: Int?
  var needed: Int?
  // Months until deposits stop, when that comes before the goal is reached.
  var stops: Int?
  var status = Status.noPace
}

extension Finances {
  func goal(_ account: Account, _ p: Plan?) -> GoalOutlook {
    let plan = contributions(to: account, p)
    var result = GoalOutlook(monthly: plan.monthly)
    let today = p?.today ?? snapshot
    if let date = account.targetDate { result.due = calendarMonths(from: today, to: date) }
    guard account.gap > 0 else {
      result.arrival = 0
      result.status = .funded
      return result
    }
    let growth = monthlyGrowth(yearlyReturn(account))
    let stops = savingMonths(account.owner)
    func arrival(within limit: Int, _ added: (Int) -> Int) -> Int? {
      var value = Double(account.value)
      for month in 1...limit {
        if month <= stops { value += Double(added(month)) }
        if value > 0 { value *= growth }
        if value.rounded() >= Double(account.target) { return month }
      }
      return nil
    }
    result.arrival = arrival(within: 1200, plan.total)
    if let due = result.due {
      if due < 1 {
        // This month, or a date in the past, needs the whole gap now.
        result.needed = account.gap
      } else {
        // The smallest amount that gets there in time, by the same steps as above.
        func enough(_ cents: Int) -> Bool {
          arrival(within: min(1200, due)) { cents + plan.once[$0, default: 0] } != nil
        }
        var low = 0
        var high = account.gap
        while !enough(high) { high *= 2 }
        while low < high {
          let middle = (low + high) / 2
          if enough(middle) { high = middle } else { low = middle + 1 }
        }
        result.needed = high
      }
      result.status = result.arrival.map { $0 <= due } == true ? .onTrack : .behind
    } else if result.arrival != nil {
      result.status = .going
    }
    if stops < result.arrival ?? .max, result.monthly > 0 || stops < result.due ?? 0 {
      result.stops = stops
    }
    return result
  }
}

extension Int {
  // Long-range answers aren't exact. Three digits is as precise as they should look.
  var about: Int {
    let size = abs(self)
    guard size >= 100_000 else { return Int((Double(self) / 100).rounded()) * 100 }
    let step = pow(10, Double(String(size).count - 3))
    return Int((Double(self) / step).rounded() * step)
  }
}

extension SavingsOutlook {
  // The forecast in one sentence. Growth can be a loss, and money can go in once.
  func sentence(at month: Int, when: String, who: String) -> String {
    let total = balances[month]
    var parts = [String]()
    if added[month] > 0 { parts.append("\(who) \(added[month].wholeUSD)") }
    let growth = growth(at: month)
    if growth.about >= 100 { parts.append("growth adds \(growth.about.wholeUSD)") }
    if growth.about <= -100 { parts.append("losses take away \((-growth).about.wholeUSD)") }
    if oneTime[month] > 0 { parts.append("one-time money adds \(oneTime[month].wholeUSD)") }
    if oneTime[month] < 0 { parts.append("a one-time cost takes \((-oneTime[month]).wholeUSD)") }
    let lead = "\(when): about \(total.about.wholeUSD)."
    guard let first = parts.first else {
      return lead + " Add a monthly amount to an account to see it grow."
    }
    parts[0] = first.prefix(1).uppercased() + first.dropFirst()
    let last = parts.count > 1 ? " and " + parts.removeLast() : ""
    return lead + " " + parts.joined(separator: ", ") + last + "."
  }
}
