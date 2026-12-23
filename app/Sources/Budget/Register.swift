// SPDX-License-Identifier: MPL-2.0
import Foundation

// One checking register: what happened, where the balance stands today and what
// comes next. Everything here is derived. Nothing is saved.
struct LedgerEntry: Identifiable, Equatable {
  enum State: Equatable {
    case posted, cleared, expected, overdue, estimated, skipped, simulated
  }
  enum Kind: Equatable { case income, bill, spending, transfer }
  enum Source: Equatable {
    case none, cards, transfer
    // The day the budget sets, and the monthly estimate that follows it.
    case allowance, rate
    case bank(String)
    case charge(UUID)
    case person(Int)
    case payback(UUID)
    case schedule(UUID, Date)
    case cleared(String)
    case planned(UUID, String)
  }
  let id: String
  let date: Date
  var name: String
  var amount: Int
  var balance = 0
  var state: State
  var kind = Kind.spending
  var source = Source.none
  var note: String?
  // False for a row that stays visible without moving the balance.
  var counts = true
  // Everyday spending folds into one row. `from` is its first day.
  var from: Date?
  var parts = [LedgerEntry]()

  var isEveryday: Bool { source == .allowance || source == .rate }
}

struct Register {
  struct Close: Equatable {
    let date: Date
    let balance: Int
  }
  struct Low: Equatable {
    let date: Date
    let balance: Int
    let cause: String?
  }

  let today: Date
  let end: Date
  let current: Int  // Checking right now.
  let keep: Int  // What you always keep in checking.
  let start: Date  // Where history begins.
  let opening: Int
  let fromBank: Bool
  let past: [LedgerEntry]
  let ahead: [LedgerEntry]  // Everyday spending folded by week or month.
  let closes: [Close]  // One closing balance for every day with activity.
  let laterFrom: Date?  // The first day that uses the everyday estimate.
  let monthly: Int
  let suggested: Int
  let short: Low?  // The first day that closes below zero.
  let dip: Low?  // The first day that closes below what you keep.
  let low: Low

  init(_ plan: Plan) {
    let today = cal.startOfDay(for: plan.isDemo ? snapshot : plan.today)
    let end = max(today, cal.startOfDay(for: plan.ledgerEnd))
    let view = plan.isDemo ? nil : AutomaticBudget.lookAhead(for: plan, through: end)
    let current = plan.currentChecking
    let history = CheckingHistory(plan, today: today)
    let laterFrom = view.flatMap { $0.laterFrom <= end ? $0.laterFrom : nil }

    var rows = Self.upcoming(
      plan, flows: view?.flows ?? plan.flows, current: current, today: today)
    rows += Self.unreceived(plan, overdue: view?.overdue ?? [], today: today)
    let skipped = Self.skipped(plan, from: history.start, through: end)
    rows += skipped.filter { $0.date >= today }
    let days = Self.balanced(rows, from: current)
    let past = Self.balanced(
      history.rows + skipped.filter { $0.date < today }, from: history.opening)

    // A day's last balance is the one that counts.
    var closes = [Close]()
    func close(_ date: Date, _ balance: Int) {
      if closes.last?.date == date { closes.removeLast() }
      closes.append(Close(date: date, balance: balance))
    }
    close(history.start, history.opening)
    for row in past where row.counts { close(row.date, row.balance) }
    close(today, current)
    for row in days where row.counts { close(row.date, row.balance) }

    let future = closes.filter { $0.date >= today }
    let floor = max(0, plan.minimumChecking)
    func low(_ close: Close) -> Low {
      Low(
        date: close.date, balance: close.balance, cause: Self.cause(on: close.date, in: days))
    }
    self.today = today
    self.end = end
    self.current = current
    keep = floor
    start = history.start
    opening = history.opening
    fromBank = history.fromBank
    self.past = past
    ahead = Self.folded(days)
    self.closes = closes
    self.laterFrom = laterFrom
    monthly = view?.monthly ?? 0
    suggested = view?.suggested ?? 0
    short = future.first { $0.balance < 0 }.map(low)
    dip = future.first { $0.balance < floor }.map(low)
    // Ties go to the earlier day.
    self.low = low(future.dropFirst().reduce(future[0]) { $1.balance < $0.balance ? $1 : $0 })
  }

  var ending: Int { closes.last?.balance ?? current }

  // The closing balance on any day. Nil before history begins.
  func balance(on date: Date) -> Int? {
    var lower = 0
    var upper = closes.count
    while lower < upper {
      let middle = (lower + upper) / 2
      if closes[middle].date <= date { lower = middle + 1 } else { upper = middle }
    }
    return lower == 0 ? nil : closes[lower - 1].balance
  }

  // A date a year away needs its year.
  func name(_ date: Date) -> String {
    let months = abs(cal.dateComponents([.month], from: today, to: date).month ?? 0)
    return months < 11 ? date.brief : date.formatted(.dateTime.month(.abbreviated).day().year())
  }

  // Money to add today so no day through `date` closes below what you keep.
  func cover(through date: Date) -> Int {
    let lowest = closes.filter { $0.date >= today && $0.date <= date }.map(\.balance).min()
    return max(0, keep - (lowest ?? keep))
  }
  var coverAll: Int { max(0, keep - low.balance) }
  // A smaller first step: get through the month that runs short first.
  var coverFirst: (month: Date, amount: Int)? {
    guard let problem = short ?? dip else { return nil }
    let month = cal.dateInterval(of: .month, for: problem.date)!
    let amount = cover(through: month.end.plus(-1))
    return amount > 0 && amount < coverAll ? (month.start, amount) : nil
  }
}

// MARK: - Building rows

extension Register {
  // Money in first, then bills, then rows that don't count, then everyday
  // spending. No row dips lower than the day before or the day itself closes.
  private static func rank(_ row: LedgerEntry) -> Int {
    if !row.counts { return 2 }
    if row.isEveryday { return 3 }
    return row.amount > 0 ? 0 : 1
  }

  private static func balanced(_ rows: [LedgerEntry], from opening: Int) -> [LedgerEntry] {
    var balance = opening
    return rows.enumerated().sorted {
      let (a, b) = ($0.element, $1.element)
      return (a.date, rank(a), $0.offset) < (b.date, rank(b), $1.offset)
    }.map {
      var row = $0.element
      if row.counts { balance += row.amount }
      row.balance = balance
      return row
    }
  }

  private static func upcoming(_ plan: Plan, flows: [Flow], current: Int, today: Date)
    -> [LedgerEntry]
  {
    var rows = [LedgerEntry]()
    for flow in flows {
      func add(
        _ id: String, _ state: LedgerEntry.State, _ kind: LedgerEntry.Kind,
        _ source: LedgerEntry.Source, as name: String? = nil, note: String? = nil
      ) {
        rows.append(
          LedgerEntry(
            id: id, date: max(today, flow.date), name: name ?? flow.name, amount: flow.amount,
            state: state, kind: kind, source: source, note: note))
      }
      let index = "row-\(flow.id)"
      let direction = flow.amount > 0 ? LedgerEntry.Kind.income : .bill
      func after(_ prefix: String) -> String {
        flow.name.hasPrefix(prefix) ? String(flow.name.dropFirst(prefix.count)) : flow.name
      }
      switch flow.origin {
      case .opening:
        // The bank's available balance already leaves out its holds.
        guard flow.amount != current else { continue }
        rows.append(
          LedgerEntry(
            id: "holds", date: today, name: "Bank holds", amount: flow.amount - current,
            state: .expected, kind: .spending, note: "Your bank’s available balance leaves these out"))
      case .savings: add("savings", .expected, .transfer, .transfer, note: "Included in the sample")
      case .transfer:
        add(
          "what-if", .simulated, .transfer, .transfer, as: "From savings",
          note: "What-if. No money moves.")
      case .pending:
        add(
          index, .expected, flow.amount > 0 ? .income : .spending, .none, as: after("Pending · "),
          note: "Pending at your bank")
      case .schedule(let id, let date):
        add(
          CashSchedule.key(scheduleID: id, date: date), flow.cleared ? .cleared : .expected,
          direction, .schedule(id, date), note: flow.cleared ? "Cleared by you" : nil)
      case .overdue(let id, let date):
        let due = plan.schedules.first { $0.id == id }?.occurrence(on: date).date ?? date
        add(
          CashSchedule.key(scheduleID: id, date: date), .overdue, direction, .schedule(id, date),
          as: after("Overdue · "), note: "Overdue since \(due.brief)")
      case .planned(let id, let key):
        add("plan-" + key, .expected, .spending, .planned(id, key), note: "Planned purchase")
      case .purchase(let id):
        add(
          "charge-" + id.uuidString, flow.cleared ? .cleared : .expected, .spending, .charge(id),
          as: flow.name.hasPrefix("Pending · ")
            ? after("Pending · ") : after("Waiting for bank · "),
          note: flow.cleared || flow.date > today
            ? "Paid from checking"
            : flow.name.hasPrefix("Pending · ") ? "Pending at your bank" : "Waiting for your bank")
      case .card(let card):
        add(
          "card-" + card.id.uuidString, .estimated, .bill, .cards,
          as: plan.cardName(card) + " payment", note: "Estimate from today’s card balance")
      case .cards:
        add(index, .estimated, .bill, .cards, note: "Estimate")
      case .share(let member):
        let person = plan.memberName(member)
        add(
          index, flow.cleared ? .cleared : .expected, direction, .person(member),
          note: flow.cleared ? nil : flow.amount > 0 ? "\(person) owes you" : "You owe \(person)")
      case .payback(let id):
        add(
          "settled-" + id.uuidString, flow.cleared ? .cleared : .expected, direction, .payback(id),
          as: flow.name.hasPrefix("Pending · ")
            ? after("Pending · ") : after("Waiting for bank · "),
          note: flow.cleared
            ? nil
            : flow.name.hasPrefix("Pending · ") ? "Pending at your bank" : "Waiting for your bank")
      case .allowance:
        add(
          "day-\(Int(flow.date.timeIntervalSince1970))", .estimated, .spending, .allowance,
          as: "Everyday spending")
      case .later:
        add("day-\(Int(flow.date.timeIntervalSince1970))", .estimated, .spending, .rate)
      case .other:
        add(
          index, flow.cleared ? .cleared : .expected, flow.amount > 0 ? .income : .spending, .none)
      }
    }
    return rows
  }

  // Late income stays in view. It isn't counted until it arrives.
  private static func unreceived(_ plan: Plan, overdue: [Booking], today: Date) -> [LedgerEntry] {
    overdue.filter { $0.amount > 0 }.map {
      LedgerEntry(
        id: CashSchedule.key(scheduleID: $0.id, date: $0.due), date: today, name: $0.name,
        amount: $0.amount, state: .overdue, kind: .income, source: .schedule($0.id, $0.due),
        note: "Expected \($0.date.brief). Not counted until it arrives.", counts: false)
    }
  }

  // Skipped payments stay in place so you can bring them back.
  private static func skipped(_ plan: Plan, from start: Date, through end: Date) -> [LedgerEntry] {
    guard !plan.skipped.isEmpty else { return [] }
    return plan.schedules.flatMap { schedule in
      schedule.occurrences(through: end.plus(1)).compactMap { item in
        let day = cal.startOfDay(for: item.date)
        guard day >= start, day <= end, plan.skipped.contains(item.key) else { return nil }
        return LedgerEntry(
          id: item.key, date: day, name: item.name, amount: item.amount,
          state: .skipped, kind: item.amount > 0 ? .income : .bill,
          source: .schedule(schedule.id, item.original), note: "Skipped", counts: false)
      }
    }
  }

  private static func cause(on date: Date, in rows: [LedgerEntry]) -> String? {
    let out = rows.filter { $0.date == date && $0.counts && $0.amount < 0 }
    let bills = out.filter { !$0.isEveryday }.sorted { $0.amount < $1.amount }
    guard let first = bills.first else { return out.isEmpty ? nil : "everyday spending" }
    return bills.count == 1 ? first.name : "\(first.name) and \(bills.count - 1) more"
  }

  // Everyday spending comes out a little each day. Show one row per week while
  // the budget sets the amount, then one per month for the later estimate. The
  // row sits on its last day, where its balance is that day's close.
  private static func folded(_ rows: [LedgerEntry]) -> [LedgerEntry] {
    func week(_ date: Date) -> Int {
      // Monday to Sunday, so a weekend stays together. Jan 1, 2001 was a Monday.
      let monday = cal.date(from: DateComponents(year: 2001, month: 1, day: 1))!
      let days = cal.dateComponents([.day], from: monday, to: date).day!
      return days >= 0 ? days / 7 : (days - 6) / 7
    }
    func fold(_ days: [LedgerEntry], id: String) -> LedgerEntry {
      let last = days[days.count - 1]
      guard days.count > 1 else { return last }
      return LedgerEntry(
        id: id + last.id, date: last.date, name: last.name,
        amount: days.reduce(0) { $0 + $1.amount }, balance: last.balance, state: last.state,
        kind: last.kind, source: last.source, from: days[0].from ?? days[0].date, parts: days)
    }
    func split(_ days: [LedgerEntry], _ key: (LedgerEntry) -> Int) -> [[LedgerEntry]] {
      var groups = [[LedgerEntry]]()
      for day in days {
        if let last = groups.last?.last, key(last) == key(day) {
          groups[groups.count - 1].append(day)
        } else {
          groups.append([day])
        }
      }
      return groups
    }
    func month(_ row: LedgerEntry) -> Int {
      let parts = cal.dateComponents([.year, .month], from: row.date)
      return parts.year! * 12 + parts.month!
    }
    var replacement = [String: LedgerEntry]()
    var hidden = Set<String>()
    for source in [LedgerEntry.Source.allowance, .rate] {
      for days in split(rows.filter { $0.source == source }, month) {
        let weeks = split(days) { week($0.date) }.map { fold($0, id: "week-") }
        for row in source == .rate ? [fold(weeks, id: "month-")] : weeks {
          replacement[days.last { $0.date == row.date }!.id] = row
        }
        hidden.formUnion(days.map(\.id))
      }
    }
    return rows.compactMap { replacement[$0.id] ?? (hidden.contains($0.id) ? nil : $0) }
  }
}

// MARK: - History

// Work out the balance after each past entry, so today's is exactly the current one.
private struct CheckingHistory {
  let start: Date
  let opening: Int
  let fromBank: Bool
  let rows: [LedgerEntry]

  init(_ plan: Plan, today: Date) {
    guard !plan.isDemo else {
      (start, opening, fromBank, rows) = (today, plan.currentChecking, false, [])
      return
    }
    let bank = Self.bankRows(plan, today: today)
    if plan.feed.checkingLinked {
      // The bank's balance already includes everything it has posted, so entries
      // made by hand never move it. Start where every account has history.
      let starts = plan.feed.checkingIDs.map { id in
        plan.feed.accounts.first { $0.id == id }?.since.map(cal.startOfDay(for:))
          ?? bank.filter { $0.account == id }.map(\.entry.date).min() ?? today
      }
      let from = min(today, starts.max() ?? today)
      let posted = bank.map(\.entry).filter { $0.date >= from }
      start = from
      opening = plan.currentChecking - posted.reduce(0) { $0 + $1.amount }
      fromBank = true
      rows = posted + Self.waiting(plan, posted: posted, today: today)
      return
    }
    // By hand, the same entries that `currentChecking` counts. A linked balance
    // that was disconnected keeps its bank history before that day.
    let day = min(today, cal.startOfDay(for: plan.checkingDate))
    var entries = Self.manual(plan, today: today)
    var earlier = bank.filter { $0.entry.date <= day }
    var balance = plan.checking
    // The disconnected balance already included anything the bank had posted that
    // you also entered. Show it once, in the bank's place.
    var used = Set<Int>()
    entries.removeAll { entry in
      guard entry.date <= day,
        let twin = earlier.indices.first(where: { i in
          guard !used.contains(i) else { return false }
          switch entry.source {
          case .cleared: return Self.same(earlier[i].entry, entry)
          case .charge, .payback: return earlier[i].entry.source == entry.source
          default: return false
          }
        })
      else { return false }
      used.insert(twin)
      balance += entry.amount
      if entry.source == earlier[twin].entry.source { earlier[twin].entry.amount = entry.amount }
      return true
    }
    let accounts = Dictionary(grouping: earlier, by: \.account)
    let from = accounts.values.compactMap { $0.map(\.entry.date).min() }.max()
    let posted = earlier.map(\.entry).filter { $0.date >= from ?? day }
    start = from ?? day
    opening = balance - posted.reduce(0) { $0 + $1.amount }
    fromBank = !posted.isEmpty
    rows = posted + entries
  }

  // Money moved between your own checking accounts leaves the total alone, so a
  // finished transfer stays out. If only one side has posted, the balance has moved.
  private static func bankRows(_ plan: Plan, today: Date) -> [(account: String, entry: LedgerEntry)]
  {
    let pool = plan.feed.checkingPool
    let records = plan.feed.records.values.filter {
      $0.status == .checking && pool.contains($0.transaction.account)
        && $0.transaction.amount != 0 && $0.transaction.amount != Int.min
    }.map(\.transaction).sorted { ($0.date, $0.id) < ($1.date, $1.id) }
    let pairs = checkingTransfers(
      in: records.filter { plan.feed.checkingMatches[$0.id] == nil }, pool: pool
    ).pairs.filter { !$0.out.pending && !$0.in.pending }
    let moved = Set(pairs.flatMap { [$0.out.id, $0.in.id] })
    let bills = Set(
      plan.schedules.filter { $0.rule.amount < 0 }.map { normalizedRecurringName($0.rule.name) })
    let known = Set(plan.schedules.map(\.id))
    // A purchase you entered and the bank's entry for it are one row, with your name.
    var purchases = [String: Charge]()
    for charge in plan.charges where charge.amount > 0 {
      if let row = plan.bankEntry(for: charge) { purchases[row.id] = charge }
    }
    // So are a payment between you and someone else, and the bank's entry for it.
    var paybacks = [String: Settlement]()
    for payment in plan.settlements {
      if let row = plan.bankEntry(for: payment) { paybacks[row.id] = payment }
    }
    return records.filter { !$0.pending && !moved.contains($0.id) }.map { row in
      let match = plan.feed.checkingMatches[row.id].flatMap {
        known.contains($0.scheduleID) ? $0 : nil
      }
      let purchase = purchases[row.id]
      let payback = paybacks[row.id]
      let bill =
        purchase == nil
        && (payback != nil || match != nil || row.payment || bills.contains(normalizedRecurringName(row.name)))
      return (
        row.account,
        LedgerEntry(
          id: "bank-" + row.id, date: min(today, cal.startOfDay(for: row.date)),
          name: purchase?.name ?? payback.map { plan.memberName($0.member) } ?? row.name,
          amount: row.amount, state: .posted,
          kind: row.amount > 0 ? .income : bill ? .bill : .spending,
          source: purchase.map { .charge($0.id) } ?? payback.map { .payback($0.id) }
            ?? match.map { .schedule($0.scheduleID, $0.date) } ?? .bank(row.id))
      )
    }
  }

  private static func same(_ bank: LedgerEntry, _ entry: LedgerEntry) -> Bool {
    let gap = abs(cal.dateComponents([.day], from: bank.date, to: entry.date).day ?? .max)
    return gap <= 14 && bank.amount.signum() == entry.amount.signum()
      && (bank.amount == entry.amount
        || normalizedRecurringName(bank.name) == normalizedRecurringName(entry.name))
  }

  private static func manual(_ plan: Plan, today: Date) -> [LedgerEntry] {
    var rows = [LedgerEntry]()
    func add(
      _ id: String, _ date: Date, _ name: String, _ amount: Int, _ kind: LedgerEntry.Kind,
      _ source: LedgerEntry.Source, _ note: String
    ) {
      guard date >= plan.checkingDate, amount != 0 else { return }
      rows.append(
        LedgerEntry(
          id: id, date: min(today, cal.startOfDay(for: date)), name: name, amount: amount,
          state: .cleared, kind: kind, source: source, note: note))
    }
    for payment in plan.payments where payment.fromChecking {
      add(
        "paid-" + payment.id.uuidString, payment.date, plan.cardName(payment.card) + " payment",
        -payment.amount, .bill, .cards, "Card payment")
    }
    for settlement in plan.settlements where settlement.toChecking {
      let person = plan.memberName(settlement.member)
      add(
        "settled-" + settlement.id.uuidString, settlement.leaves, person, settlement.amount,
        settlement.amount > 0 ? .income : .bill, .payback(settlement.id),
        settlement.amount > 0 ? "\(person) paid you" : "You paid \(person)")
    }
    for entry in plan.cashHistory {
      add(
        "cleared-" + entry.id, entry.date, entry.name, entry.amount,
        entry.amount > 0 ? .income : .bill, .cleared(entry.id), "Cleared by you")
    }
    for purchase in plan.charges
    where purchase.card == .checking && purchase.leaves < plan.today.plus(1) {
      add(
        "charge-" + purchase.id.uuidString, purchase.leaves, purchase.name, -purchase.amount,
        purchase.amount > 0 ? .spending : .income, .charge(purchase.id), "Paid from checking")
    }
    return rows
  }

  // Cleared by hand on a linked account, or money someone sent you. The bank decides
  // when it counts, so keep the row in view until its entry arrives.
  private static func waiting(_ plan: Plan, posted: [LedgerEntry], today: Date) -> [LedgerEntry] {
    var used = Set<String>()
    return plan.cashHistory.compactMap { item in
      let entry = LedgerEntry(
        id: "cleared-" + item.id, date: min(today, cal.startOfDay(for: item.date)), name: item.name,
        amount: item.amount, state: .cleared, kind: item.amount > 0 ? .income : .bill,
        source: .cleared(item.id), note: "Cleared by you. Waiting for your bank.", counts: false)
      if let twin = posted.first(where: { !used.contains($0.id) && same($0, entry) }) {
        used.insert(twin.id)
        return nil
      }
      return entry.date >= today.plus(-14) ? entry : nil
    }
      + plan.settlements.filter {
        $0.amount > 0 && $0.method == .checking && $0.toChecking && plan.bankEntry(for: $0) == nil
          && $0.date >= today.plus(-14) && $0.date < today.plus(1)
      }.map {
        let person = plan.memberName($0.member)
        return LedgerEntry(
          id: "settled-" + $0.id.uuidString, date: min(today, cal.startOfDay(for: $0.date)),
          name: person, amount: $0.amount, state: .cleared, kind: .income, source: .payback($0.id),
          note: "\(person) paid you. Waiting for your bank.", counts: false)
      }
  }
}

// MARK: - Reading the register

extension Register {
  enum Filter: String, CaseIterable, Identifiable {
    case all = "All"
    case income = "Income"
    case bills = "Bills"
    case spending = "Spending"
    var id: String { rawValue }
    func includes(_ row: LedgerEntry) -> Bool {
      switch self {
      case .all: true
      case .income: row.kind == .income
      case .bills: row.kind == .bill
      case .spending: row.kind == .spending
      }
    }
  }

  enum Row: Identifiable, Equatable {
    case opening
    case today
    case entry(LedgerEntry)
    var id: String {
      switch self {
      case .opening: "opening"
      case .today: "today"
      case .entry(let entry): entry.id
      }
    }
  }

  struct Month: Identifiable, Equatable {
    let id: Date
    var rows: [Row]
    let closing: Close  // At the end of the month, or of the forecast.
    var entries: [LedgerEntry] {
      rows.compactMap { if case .entry(let entry) = $0 { return entry } else { return nil } }
    }
  }

  // Match a name, or an amount typed with or without the cents.
  static func matches(_ row: LedgerEntry, _ search: String) -> Bool {
    let text = search.trimmingCharacters(in: .whitespacesAndNewlines)
    if text.isEmpty || row.name.localizedStandardContains(text) { return true }
    let digits = text.filter { !"$,+-\u{2212} ".contains($0) }
    guard digits.contains(where: \.isNumber), digits.allSatisfy({ $0.isNumber || $0 == "." })
    else { return false }
    let cents = abs(row.amount)
    let amount = "\(cents / 100)." + (cents % 100 < 10 ? "0" : "") + "\(cents % 100)"
    return amount.hasPrefix(digits)
  }

  static let recent = 3

  // Rows in reading order, by month. A few recent entries lead into today. The
  // rest of the past waits behind "Show earlier" unless you're looking for something.
  func months(_ filter: Filter = .all, search: String = "", earlier: Bool = false) -> [Month] {
    let text = search.trimmingCharacters(in: .whitespacesAndNewlines)
    let everything = filter == .all && text.isEmpty
    func shown(_ row: LedgerEntry) -> Bool { filter.includes(row) && Self.matches(row, text) }
    let whole = earlier || !everything
    var lines = [(date: Date, row: Row)]()
    if everything && (earlier || hiddenPast == 0) { lines.append((start, .opening)) }
    lines += (whole ? past.filter(shown) : Array(past.suffix(past.count - hiddenPast)))
      .map { ($0.date, .entry($0)) }
    lines.append((today, .today))
    lines += ahead.filter(shown).map { ($0.date, .entry($0)) }
    var months = [Month]()
    for line in lines {
      let month = cal.dateInterval(of: .month, for: line.date)!
      if months.last?.id == month.start {
        months[months.count - 1].rows.append(line.row)
      } else {
        let last = min(end, month.end.plus(-1))
        months.append(
          Month(
            id: month.start, rows: [line.row],
            closing: Close(date: last, balance: balance(on: last) ?? opening)))
      }
    }
    return months
  }
  // Not worth a button for one or two.
  var hiddenPast: Int { past.count > Self.recent + 2 ? past.count - Self.recent : 0 }

  // The row to show for a day: its last entry, or the closest one before it.
  func row(for date: Date, in months: [Month]) -> String? {
    var found: String?
    for month in months {
      for row in month.rows {
        switch row {
        case .opening: if start <= date { found = row.id }
        case .today: if today <= date { found = row.id }
        case .entry(let entry): if entry.date <= date { found = row.id }
        }
      }
    }
    return found ?? months.first?.rows.first?.id
  }

  // What moves the balance on one day, besides everyday spending.
  func entries(on date: Date) -> [LedgerEntry] {
    (past + ahead).filter { $0.date == date && $0.counts && !$0.isEveryday }
  }

  struct Summary: Identifiable, Equatable {
    let id: Date
    let from: Date
    let through: Date
    let income: Int
    let spent: Int
    let lowest: Int
    let end: Int
    let estimated: Bool
    var net: Int { income - spent }
    // The first and last months can be cut short by history or the forecast.
    var whole: Bool { from == id && cal.dateInterval(of: .month, for: id)!.end.plus(-1) == through }
  }

  // Money in and out by month. Each month starts where the last one ended.
  var summaries: [Summary] {
    let rows = Dictionary(grouping: (past + ahead).filter(\.counts)) {
      cal.dateInterval(of: .month, for: $0.date)!.start
    }
    let days = Dictionary(grouping: closes) { cal.dateInterval(of: .month, for: $0.date)!.start }
    var result = [Summary]()
    var month = cal.dateInterval(of: .month, for: start)!
    var carried = opening
    while month.start <= end {
      let group = rows[month.start] ?? []
      let from = max(start, month.start)
      let through = min(end, month.end.plus(-1))
      let balances = days[month.start] ?? []
      // Until something happens, the month opens with the balance it was handed.
      let lead = balances.first?.date == from ? [] : [carried]
      let closing = balances.last?.balance ?? carried
      result.append(
        Summary(
          id: month.start, from: from, through: through,
          income: group.reduce(0) { $0 + max(0, $1.amount) },
          spent: group.reduce(0) { $0 + max(0, -$1.amount) },
          lowest: (lead + balances.map(\.balance)).min() ?? carried, end: closing,
          estimated: laterFrom.map { through >= $0 } ?? false))
      carried = closing
      month = cal.dateInterval(of: .month, for: month.end)!
    }
    return result
  }
}

extension Plan {
  static let lookAheads = [1, 3, 6, 12, 24]
  var lookAhead: Int {
    get { ledgerMonths ?? 3 }
    set { ledgerMonths = newValue }
  }
  // The sample keeps its own fixed dates.
  var ledgerEnd: Date {
    isDemo ? end : cal.date(byAdding: .month, value: lookAhead, to: cal.startOfDay(for: today))!
  }
}
