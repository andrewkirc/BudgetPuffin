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
  case retirement = "Retirement"
  // The choices on the Savings page. The Retirement page has its own switch.
  static let allCases: [SavingsScope] = [.everything, .savings, .investments]
  func includes(_ kind: AssetKind) -> Bool {
    switch self {
    case .everything: kind.saved
    case .savings: kind == .cash
    case .investments: kind.invested
    case .retirement: kind == .retirement
    }
  }
}

// What goes into one account from today. Month 1 is the first month ahead. Payments are
// counted one by one, on their own days. The amount someone typed covers every month
// without a repeating payment, and one-time payments come on top.
struct Contributions {
  // A repeating payment's average month, for the months it runs.
  struct Stream {
    var monthly: Int
    var from = 1
    var through = Int.max
  }
  // After five years, an average month is close enough for payments that go on.
  static let counted = 60
  var streams = [Stream]()
  var payments = [Int: Int]()
  var once = [Int: Int]()
  // What a series that ends has due outside the months it runs, paid early or not. The
  // month it ends in may not be a whole one. A new part that takes over covers that month.
  var due = [Int: Int]()
  var typed = 0
  var scheduled: Bool { !streams.isEmpty || !due.isEmpty }
  private func running(in month: Int) -> [Stream] {
    streams.filter { $0.from <= month && month <= $0.through }
  }
  // The usual amount, without what's different about one month.
  func regular(in month: Int) -> Int {
    let running = running(in: month)
    let due = due[month, default: 0]
    return running.isEmpty ? max(typed, due) : running.reduce(due) { $0 + $1.monthly }
  }
  // What really goes in.
  func total(in month: Int) -> Int {
    let running = running(in: month)
    let rest =
      running.isEmpty
      ? max(0, typed - due[month, default: 0])
      : month > Self.counted
        ? running.filter { $0.through == .max }.reduce(0) { $0 + $1.monthly } : 0
    return payments[month, default: 0] + once[month, default: 0] + rest
  }
  // The pace to show: the payments running now, or the first ones to start.
  var monthly: Int {
    guard let first = streams.map(\.from).min() else { return regular(in: due.keys.min() ?? 1) }
    return running(in: first).reduce(0) { $0 + $1.monthly }
  }
  var note: String {
    var parts = ["From the payments that save into this account."]
    if typed > 0 {
      if (streams.map(\.from) + due.keys).min() ?? 1 > 1 {
        parts.append("Until they start, your \(typed.wholeUSD) a month counts.")
      }
      if streams.allSatisfy({ $0.through < .max }) {
        parts.append("When they end, your \(typed.wholeUSD) a month counts again.")
      }
    }
    return parts.joined(separator: " ")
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
  // The payment before this one, or where it would have been before the series started.
  func previous(_ date: Date) -> Date {
    let (from, through) = (date.plus(-370), date.plus(-1))
    return dates(from: from, through: through).last
      ?? slots(from: from, through: through).last ?? date
  }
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

// What each account's payments will add. Working it out can read the whole bank history,
// and the savings pages ask again for every account, so keep the answers until the budget
// changes.
private enum PlannedPayments {
  private static let lock = NSLock()
  private static var plan = Plan()
  private static var transfers: [SavingsTransfer]?
  private static var posted: Set<String>?
  private static var answers = [UUID: Contributions]()

  static func into(_ account: UUID, _ p: Plan, _ transfers: [SavingsTransfer]?) -> Contributions {
    lock.lock()
    defer { lock.unlock() }
    if p != plan || transfers != self.transfers {
      (plan, self.transfers, posted, answers) = (p, transfers, nil, [:])
    }
    if let known = answers[account] { return known }
    let answer = count(account)
    answers[account] = answer
    return answer
  }

  // The bank can post a payment on its day or a few days early. It's in the balance then.
  private static func isPosted(_ key: String) -> Bool {
    if posted == nil {
      let any = plan.feed.records.values.contains { $0.destination == .checking }
      posted = any ? Set(AutomaticBudget.settled(for: plan).map(\.key)) : []
    }
    return posted!.contains(key)
  }

  private static func count(_ account: UUID) -> Contributions {
    var result = Contributions()
    var began = [UUID: Contributions.Stream]()
    var left = [(due: [Int: Int], next: UUID?)]()
    let p = plan
    let today = cal.startOfDay(for: p.today)
    let window = cal.date(byAdding: .month, value: Contributions.counted, to: today)!
    func month(_ date: Date) -> Int { months(from: today, to: date) + 1 }
    // Clearing a payment in the sample never moves its balances.
    let paid =
      p.isDemo
      ? []
      : p.cleared.union(
        (transfers ?? []).filter { $0.amount != 0 && $0.returned != true }.map(\.id))
    for schedule in p.schedules where schedule.saveTo == account {
      let rule = schedule.rule
      guard rule.active, rule.amount < 0 else { continue }
      // Its day has passed, it was skipped, or it's already in the balance.
      func gone(_ item: Occurrence) -> Bool {
        item.date < today || schedule.exceptions.contains(item.original)
          || p.skipped.contains(item.key) || paid.contains(item.key)
          || (item.date <= today.plus(7) && isPosted(item.key))
      }
      if rule.frequency == .once {
        let item = schedule.occurrence(on: rule.start)
        if rule.includes(rule.start), !gone(item) {
          result.once[month(item.date), default: 0] -= item.amount
        }
        continue
      }
      // The sample's schedules all stop at its last day.
      let endless = rule.openEnded(today: today) || (p.isDemo && rule.until >= horizon)
      var whole = rule
      if endless { whole.until = max(window, rule.start).plus(400) }
      let dates = whole.dates(from: today, through: whole.until)
      // A payment put off until later is still to come, whatever its first date was.
      let late = (schedule.overrides ?? [:]).keys.compactMap(Double.init)
        .map(Date.init(timeIntervalSince1970:)).filter { $0 < today && rule.includes($0) }
      for date in late + dates where !endless || schedule.usualDate(date) < window {
        let item = schedule.occurrence(on: date)
        if !gone(item) { result.payments[month(item.date), default: 0] -= item.amount }
      }
      // One paid the Friday before can have its day behind it already. One put off until
      // later still has to come.
      let ahead = dates.filter { schedule.usualDate($0) >= today }
      let waiting = late.map(schedule.occurrence).filter { !gone($0) }
      guard let first = ahead.first ?? waiting.first?.original,
        let last = ahead.last ?? waiting.last?.original
      else { continue }
      var stream = Contributions.Stream(monthly: -rule.monthlyAmount)
      // A payment covers the time since the one before it, which can be over a month.
      let before = schedule.usualDate(rule.previous(first))
      if schedule.usualDate(rule.start) >= today, before >= today {
        stream.from = min(month(schedule.usualDate(first)), month(before) + 1)
      }
      if !endless {
        // A new part can take over the day the next payment would have been due. It starts
        // in that month, so the pace never counts both.
        whole.until = last.plus(400)
        let next = whole.dates(from: last.plus(1), through: whole.until).first
        stream.through = min(
          month(schedule.usualDate(last)), next.map { month(schedule.usualDate($0)) - 1 } ?? .max)
        var due = [Int: Int]()
        for date in ahead.map(schedule.usualDate) + waiting.map(\.date)
        where month(date) < stream.from || month(date) > stream.through {
          due[month(date), default: 0] -= rule.amount
        }
        // The part that takes over, or the same kind of payment added by hand from the day
        // the next one would have been due.
        let after =
          p.follower(of: schedule.id)
          ?? p.schedules.first {
            $0.saveTo == account && $0.rule.start == next && $0.continues == nil
              && $0.rule.frequency == rule.frequency
          }
        left.append((due, after?.id))
        if stream.through < stream.from { continue }
      }
      result.streams.append(stream)
      began[schedule.id] = stream
    }
    for (due, next) in left {
      let new = next.flatMap { began[$0] }
      for (month, amount) in due {
        let covered = new.map { $0.from <= month && month <= $0.through ? $0.monthly : 0 } ?? 0
        if amount > covered { result.due[month, default: 0] += amount - covered }
      }
    }
    return result
  }
}

extension Finances {
  func contributions(to account: Account, _ p: Plan?) -> Contributions {
    var result = p.map { PlannedPayments.into(account.id, $0, transfers) } ?? Contributions()
    result.typed = account.kind.saved ? max(0, account.contribution ?? 0) : 0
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
          : "Uses each investment’s own return, or \(rateText(rate)) a year.")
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
    profiles[owner].map { $0.hasAge && $0.age < $0.stop ? ($0.stop - $0.age) * 12 : .max } ?? .max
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
            if retirementScope.includes(mine[i].kind) { invested += regular }
          }
        }
        // Without an age, deposits go on. The page asks for one.
        if let profile, !profile.hasAge || profile.age * 12 + month <= profile.stop * 12 {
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
        let known = accounts.filter { $0.owner == row.key && retirementScope.includes($0.kind) }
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
  enum Status { case funded, onTrack, behind, going, short, noPace }
  var monthly = 0
  var arrival: Int?
  var due: Int?
  var needed: Int?
  // Months until deposits stop, when that comes before the goal is reached.
  var stops: Int?
  // The payments end first, and nothing goes in after that.
  var ends = false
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
    } else if result.monthly > 0 {
      result.status = .short
    }
    result.ends = result.arrival == nil && result.monthly > 0 && plan.regular(in: 1200) == 0
    if stops < result.arrival ?? .max, plan.regular(in: stops) > 0 || stops < result.due ?? 0 {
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
