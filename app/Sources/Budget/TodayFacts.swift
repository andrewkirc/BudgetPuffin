// SPDX-License-Identifier: MPL-2.0
import Foundation

// What Today, the purchase form and Activity say about a plan. No SwiftUI, so checks can run it.
extension Plan {
  // The next bills and pay, including ones after this period ends.
  func upcoming(_ limit: Int, in rows: [Flow]? = nil) -> [Flow] {
    Array(
      (rows ?? flows).filter {
        ($0.date > today || (!isDemo && $0.date == today)) && !$0.cleared && !$0.isAllowance
          && $0.amount != 0
      }.prefix(limit))
  }

  // A bill in the week after this period isn't in "Bills & savings", so say where it went.
  func billJustAfterPeriod(in rows: [Flow]? = nil) -> Flow? {
    guard !isDemo, end >= today else { return nil }
    return (rows ?? flows).filter {
      $0.schedule != nil && $0.amount < 0 && $0.date > end && $0.date <= end.plus(7)
    }.min { $0.amount < $1.amount }
  }

  // Start at the first payment this period. A balance entered after the earlier ones already
  // includes them, so they only count in the totals. Later ones are recorded as made.
  mutating func addSchedule(_ schedule: CashSchedule, countingEarlier: Bool) {
    var schedule = schedule
    let earlier = countingEarlier ? earlierDates(schedule.rule) : []
    if let first = earlier.first { schedule.rule = schedule.rule.starting(on: first) }
    for date in earlier where date >= checkingDate {
      let key = schedule.key(date)
      cleared.insert(key)
      cashHistory.append(
        ClearedCash(
          id: key, date: date, name: schedule.rule.name, amount: schedule.rule.amount))
    }
    schedules.append(schedule)
  }

  // The balance the forecast starts from.
  var shownChecking: Int {
    (useAvailable ? feed.checkingAvailable : nil) ?? currentChecking
  }

  // Checking as it stood before anything dated today, which is what the balance question asks for.
  var checkingBeforeToday: Int {
    var changes = self
    changes.checking = 0
    changes.checkingDate = today
    return currentChecking - changes.currentChecking
  }

  var hasBalance: Bool { feed.checkingLinked || balanceEntered == true || checking != 0 }
  var hasPay: Bool { schedules.contains { $0.rule.amount > 0 } }
  var hasBills: Bool { schedules.contains { $0.rule.amount < 0 } }
  // Nothing to estimate from yet. Show setup instead of a page of zeros.
  var isBlank: Bool { !isDemo && !hasBalance && !hasPay }

  // Names typed before, newest first, with what paid for each last time.
  func recentPurchases(_ limit: Int) -> [(name: String, card: Card)] {
    var seen = Set<String>()
    var result = [(name: String, card: Card)]()
    for charge in charges where charge.source == nil && charge.amount > 0 {
      guard result.count < limit, seen.insert(charge.name.lowercased()).inserted else { continue }
      result.append((charge.name, charge.card))
    }
    return result
  }

  // Match a merchant name or an amount. "12" finds $12.00 and $12.75, not $120.
  func purchases(matching query: String, on card: Card? = nil) -> [Charge] {
    let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
    let digits = text.replacingOccurrences(of: "$", with: "")
      .replacingOccurrences(of: ",", with: "")
    let isAmount = !digits.isEmpty && digits.allSatisfy { $0.isNumber || $0 == "." }
    return charges.filter { charge in
      guard card == nil || charge.card == card else { return false }
      if text.isEmpty || charge.name.localizedStandardContains(text) { return true }
      return isAmount
        && raw(abs(charge.amount)).hasPrefix(digits.contains(".") ? digits : digits + ".")
    }
  }

  // Where the checking figure comes from, so nobody mistakes a typed number for a live one.
  var checkingNote: String {
    if isDemo { return "Sample balance from Dec 18" }
    if feed.checkingLinked {
      guard let time = feed.linkedChecking.map(\.updated).min() else { return "From your bank" }
      let kind = useAvailable && feed.checkingAvailable != nil ? "Available balance" : "Bank balance"
      return "\(kind), updated \(time.brief), \(time.formatted(date: .omitted, time: .shortened))"
    }
    if currentChecking == checking {
      return "Balance you entered, \(checkingDate.brief)"
    }
    return "Your \(checkingDate.brief) balance, plus changes since"
  }
}
