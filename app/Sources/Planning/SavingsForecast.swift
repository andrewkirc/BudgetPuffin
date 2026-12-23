// SPDX-License-Identifier: MPL-2.0
import Foundation

// One forecast for every savings and investment account. The Savings, Goals and
// Retirement pages all read it, so their numbers agree.

// 8.5% a year means 8.5% after twelve months, not 8.5% split in twelve and compounded.
func monthlyGrowth(_ yearly: Int) -> Double { pow(1 + Double(yearly) / 10000, 1.0 / 12) }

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

// What goes into one account from today. Month 1 is the first month ahead.
struct Contributions {
  struct Stream {
    var monthly: Int
    var from = 1
    var through = Int.max
  }
  var streams = [Stream]()
  var once = [Int: Int]()
  var scheduled = false
  func regular(in month: Int) -> Int {
    streams.reduce(0) { $0 + ($1.from <= month && month <= $1.through ? $1.monthly : 0) }
  }
  var monthly: Int { streams.reduce(0) { $0 + $1.monthly } }
}

struct SavingsOutlook {
  // Each list starts today and has one value a month.
  var balances: [Int]
  var added: [Int]
  var oneTime: [Int]
  var overflow: Int?
  var start: Int { balances[0] }
  func growth(at month: Int) -> Int {
    balances[month] - start - added[month] - oneTime[month]
  }
}

extension Rule {
  // An average month. A date near the five-year limit is the form's default, not a
  // plan to stop, so those payments continue.
  var monthlyAmount: Int {
    func spread(_ perYear: Double) -> Int { Int((Double(amount) * perYear / 12).rounded()) }
    switch frequency {
    case .once: return 0
    case .weekly: return spread(52)
    case .biweekly: return spread(26)
    case .monthly: return amount
    case .five: return spread(52.0 / 5)
    @unknown default: return spread(Double(dates(through: start.plus(3652)).count) / 10)
    }
  }
  var openEnded: Bool { until >= start.plus(1640) }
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

extension Finances {
  // Schedules that save into the account win. Otherwise use the amount someone entered.
  func contributions(to account: Account, _ p: Plan?) -> Contributions {
    var result = Contributions()
    for schedule in p?.schedules ?? [] where schedule.saveTo == account.id {
      let rule = schedule.rule
      guard let p, rule.active, rule.amount < 0 else { continue }
      result.scheduled = true
      let today = cal.startOfDay(for: p.today)
      // The sample's schedules all stop at its last day.
      let ongoing = rule.openEnded || (p.isDemo && rule.until >= horizon)
      if rule.frequency == .once {
        guard rule.start >= today, let date = schedule.dates(through: rule.start).first,
          !p.cleared.contains(schedule.key(date)), !p.skipped.contains(schedule.key(date))
        else { continue }
        result.once[months(from: today, to: date) + 1, default: 0] -= rule.amount
      } else if ongoing || rule.until >= today {
        result.streams.append(
          .init(
            monthly: -rule.monthlyAmount, from: months(from: today, to: rule.start) + 1,
            through: ongoing ? .max : months(from: today, to: rule.until) + 1))
      }
    }
    if !result.scheduled, let amount = account.contribution, amount > 0 {
      result.streams = [.init(monthly: amount)]
    }
    return result
  }

  // Cash earns nothing until someone enters a rate. Investments follow the assumption.
  func yearlyReturn(_ account: Account) -> Int {
    account.yearlyReturn ?? (account.kind.invested ? rate : 0)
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
      let retires = profiles[person].map { $0.age < $0.stop ? ($0.stop - $0.age) * 12 : .max }
      for month in 1...months {
        var invested = 0
        if month <= retires ?? .max {
          for i in mine.indices {
            let regular = plans[i].regular(in: month)
            let amount = regular + plans[i].once[month, default: 0]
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
        let portfolio = mine.indices.reduce(pool) { $0 + (mine[$1].kind.invested ? values[$1] : 0) }
        for i in mine.indices where mine[i].kind.invested ? portfolio > 0 : values[i] > 0 {
          values[i] *= growth[i]
        }
        if portfolio > 0 { pool *= poolGrowth }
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
    func grow(_ value: Double) -> Double { value > 0 ? value * growth : value }
    var value = Double(account.value)
    for month in 1...1200 {
      value = grow(value + Double(plan.regular(in: month) + plan.once[month, default: 0]))
      if value.rounded() >= Double(account.target) {
        result.arrival = month
        break
      }
    }
    if let due = result.due {
      // This month or a date in the past needs the whole gap now.
      let count = min(1200, max(1, due))
      var base = Double(account.value)
      var each = 0.0
      for month in 1...count {
        base = grow(base + Double(plan.once[month, default: 0]))
        each = (each + 1) * growth
      }
      result.needed = max(0, Int(((Double(account.target) - base) / each - 1e-6).rounded(.up)))
      result.status = result.arrival.map { $0 <= due } == true ? .onTrack : .behind
    } else if result.arrival != nil {
      result.status = .going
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
