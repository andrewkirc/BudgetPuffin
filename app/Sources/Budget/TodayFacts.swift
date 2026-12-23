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

  // Match a name, the bank's own words, an amount or a date.
  func purchases(matching query: String, on card: Card? = nil) -> [Charge] {
    let search = Search(query)
    var bankText = [UUID: [String]]()
    if !search.text.isEmpty {
      for record in feed.records.values {
        if let id = record.chargeID { bankText[id, default: []] += record.transaction.words }
      }
    }
    return charges.filter { charge in
      guard card == nil || charge.card == card else { return false }
      return search.finds(
        [charge.name] + (bankText[charge.id] ?? []) + (bankEntry(for: charge)?.words ?? []),
        amount: charge.amount, date: charge.purchaseDate)
    }
  }

  // Checking entries that aren't already listed as a purchase, newest first.
  func checkingRows(matching query: String) -> [BankTransaction] {
    let search = Search(query)
    guard !search.text.isEmpty else { return [] }
    let listed = Set(charges.compactMap(\.bankEntry))
    return feed.checkingTransactions.filter {
      !listed.contains($0.id) && search.finds($0.words, amount: $0.amount, date: $0.date)
    }
  }

  // The day the oldest linked checking balance is from, once it's more than two days old.
  var checkingStale: Date? {
    guard !isDemo, let updated = feed.linkedChecking.map(\.updated).min(),
      cal.startOfDay(for: updated) < today.plus(-2)
    else { return nil }
    return updated
  }

  // The entry behind a "Pending · " row, so the row can open it.
  func pendingEntry(named name: String, amount: Int) -> String? {
    feed.records.values.filter {
      $0.status == .checking && $0.transaction.pending && $0.transaction.amount == amount
        && name == "Pending · " + $0.transaction.title
    }.map(\.id).min()
  }

  // The newest purchase by its date. Imports don't arrive in order.
  var newestPurchase: Charge? {
    charges.reduce(nil) { best, next in
      best.map { next.purchaseDate > $0.purchaseDate ? next : $0 } ?? next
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

extension BankTransaction {
  // Everything someone might type to find this entry again.
  var words: [String] { [title, name, payee, memo].compactMap { $0 } }
}

// "12" finds $12.00 and $12.75, not $120. "Jul" finds the month and "Jul 1" one day.
func found(_ query: String, in names: [String], amount: Int, date: Date) -> Bool {
  Search(query).finds(names, amount: amount, date: date)
}

// Reads what someone typed once, not again for every row.
struct Search {
  let text: String
  private let amount: String?
  private let dated: Bool

  init(_ query: String) {
    text = query.trimmingCharacters(in: .whitespacesAndNewlines)
    let digits = text.filter { !"$,+-\u{2212} ".contains($0) }
    let valid = digits.contains(where: \.isNumber) && digits.allSatisfy { $0.isNumber || $0 == "." }
    amount = !valid ? nil : digits.contains(".") ? digits : digits + "."
    // A date has a month's name, or numbers with something between them.
    let word = text.lowercased()
    dated = monthNames.contains { $0 == word || $0.prefix(3) == word }
      || (text.contains(where: \.isNumber) && text.contains { " /-".contains($0) })
  }

  func finds(_ names: [String], amount cents: Int, date: Date) -> Bool {
    if text.isEmpty || names.contains(where: { $0.localizedStandardContains(text) }) { return true }
    if dated && foundDate(text, date) { return true }
    guard let amount else { return false }
    let cents = cents.magnitude
    let value = "\(cents / 100)." + (cents % 100 < 10 ? "0" : "") + "\(cents % 100)"
    return value.hasPrefix(amount)
  }
}

private let monthNames = [
  "january", "february", "march", "april", "may", "june", "july", "august", "september",
  "october", "november", "december",
]

func foundDate(_ query: String, _ date: Date) -> Bool {
  let text = query.lowercased()
  guard text.count >= 3 else { return false }
  let parts = cal.dateComponents([.year, .month, .day], from: date)
  guard let year = parts.year, let month = parts.month, let day = parts.day else { return false }
  let long = monthNames[month - 1]
  let two = { (n: Int) in n < 10 ? "0\(n)" : "\(n)" }
  let forms =
    [long, String(long.prefix(3))].flatMap {
      ["\($0) \(day)", "\($0) \(day), \(year)", "\($0) \(year)"]
    } + [
      "\(month)/\(day)", "\(month)/\(day)/\(year)", "\(month)/\(day)/\(year % 100)",
      "\(two(month))/\(two(day))", "\(two(month))/\(two(day))/\(year)",
      "\(year)-\(two(month))-\(two(day))",
    ]
  if long == text || long.prefix(3) == text { return true }
  return forms.contains { $0 == text || $0.hasPrefix(text + ",") || $0.hasPrefix(text + "/") }
}
