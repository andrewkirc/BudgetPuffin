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
    // A card payment that checking doesn't show yet.
    case paying(UUID)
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
  // The card a payment row pays, so opening it shows that card.
  var card: Card?
  // The bank's own words and the bill's name, so search finds either.
  var words = [String]()
  // The bank's day for an entry that's listed today because it isn't final.
  var bankDate: Date?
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
  let fromPlan: Bool  // `suggested` is what the plan leaves, not the pace of spending.
  // The budget behind these rows, so Today never has to solve it again.
  let budget: AutomaticBudget?
  let flows: [Flow]
  let short: Low?  // The first day that closes below zero.
  let dip: Low?  // The first day that closes below what you keep.
  let low: Low

  init(_ plan: Plan, names: BankNames = BankNames()) {
    let today = cal.startOfDay(for: plan.isDemo ? snapshot : plan.today)
    let end = max(today, cal.startOfDay(for: plan.ledgerEnd))
    let view = plan.isDemo ? nil : AutomaticBudget.lookAhead(for: plan, through: end, names: names)
    let current = plan.currentChecking
    let flows = view?.near ?? plan.flows
    let history = CheckingHistory(plan, view, today: today)
    let laterFrom = view.flatMap { $0.laterFrom <= end ? $0.laterFrom : nil }

    var rows = Self.upcoming(
      plan, flows: view?.flows ?? flows, current: current, today: today)
    rows += Self.unreceived(plan, overdue: view?.overdue ?? [], today: today)
    rows += Self.pendingDeposits(plan, besides: rows, today: today)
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
    fromPlan = view?.fromPlan ?? true
    budget = view?.budget
    self.flows = flows
    short = future.first { $0.balance < 0 }.map(low)
    dip = future.first { $0.balance < floor }.map(low)
    // Ties go to the earlier day.
    self.low = low(future.dropFirst().reduce(future[0]) { $1.balance < $0.balance ? $1 : $0 })
  }

  var ending: Int { closes.last?.balance ?? current }

  // The closing balance on any day the register covers. Nil outside it.
  func balance(on date: Date) -> Int? {
    guard date <= end else { return nil }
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
        _ source: LedgerEntry.Source, as name: String? = nil, note: String? = nil,
        card: Card? = nil, bank: BankTransaction? = nil
      ) {
        rows.append(
          LedgerEntry(
            id: id, date: max(today, flow.date), name: name ?? flow.name, amount: flow.amount,
            state: state, kind: kind, source: source, note: note, card: card,
            words: bank?.words ?? [], bankDate: bank?.date))
      }
      let index = "row-\(flow.id)"
      let direction = flow.amount > 0 ? LedgerEntry.Kind.income : .bill
      func after(_ prefix: String) -> String {
        flow.name.hasPrefix(prefix) ? String(flow.name.dropFirst(prefix.count)) : flow.name
      }
      switch flow.origin {
      case .opening:
        // The bank's available balance already leaves out its holds. It can also be the
        // higher one, with a deposit that hasn't posted.
        let gap = flow.amount - current
        guard gap != 0 else { continue }
        rows.append(
          LedgerEntry(
            id: "holds", date: today, name: gap > 0 ? "Pending at your bank" : "Bank holds",
            amount: gap, state: .expected, kind: gap > 0 ? .income : .spending,
            note: gap > 0
              ? "Your bank’s available balance includes this"
              : "Your bank’s available balance leaves these out"))
      case .savings: add("savings", .expected, .transfer, .transfer, note: "Included in the sample")
      case .transfer:
        add(
          "what-if", .simulated, .transfer, .transfer, as: "From savings",
          note: "What-if. No money moves.")
      case .pending(let id):
        add(
          "pending-" + id, .expected, flow.amount > 0 ? .income : .spending, .bank(id),
          as: after("Pending · "), note: "Pending at your bank",
          bank: plan.feed.records[id]?.transaction)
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
        // A card can be due twice in view. Each row needs its own id.
        let id = "card-" + card.id.uuidString
        add(
          rows.contains { $0.id == id } ? id + "-\(Int(flow.date.timeIntervalSince1970))" : id,
          .estimated, .bill, .cards, as: plan.shortCardName(card) + " payment", note: flow.note,
          card: card)
      case .paying(let card, let id):
        add(
          id.map { "paying-" + $0.uuidString } ?? index, .expected, .bill, id.map { .paying($0) } ?? .cards,
          as: plan.shortCardName(card) + " payment", note: "On its way. Waiting for checking",
          card: card)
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
      case .other, .bank:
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

  // Money the bank says is on its way. It's listed, and counted once it posts.
  private static func pendingDeposits(_ plan: Plan, besides rows: [LedgerEntry], today: Date)
    -> [LedgerEntry]
  {
    guard !plan.isDemo, plan.feed.checkingLinked else { return [] }
    let checking = plan.feed.records.values.filter { $0.status == .checking }.map(\.transaction)
    let pool = plan.feed.checkingPool
    let transfers = checkingTransferIDs(in: checking, pool: pool)
    let included = plan.useAvailable && plan.feed.checkingAvailable != nil
    return checking.filter { row in
      row.pending && row.amount > 0 && pool.contains(row.account) && !transfers.contains(row.id)
        && !rows.contains { $0.source == .bank(row.id) }
    }.sorted { ($0.date, $0.id) < ($1.date, $1.id) }.map {
      LedgerEntry(
        id: "pending-" + $0.id, date: today, name: $0.title, amount: $0.amount, state: .expected,
        kind: .income, source: .bank($0.id),
        note: included
          ? "Pending. Your bank’s available balance has it."
          : "Pending. Counted once your bank posts it.",
        words: $0.words, bankDate: $0.date, counts: false)
    }
  }

  // Skipped payments stay in place so you can bring them back. With a bank linked, that
  // includes one due this period before the bank's history starts.
  private static func skipped(_ plan: Plan, from start: Date, through end: Date) -> [LedgerEntry] {
    guard !plan.skipped.isEmpty else { return [] }
    let first =
      plan.feed.checkingLinked ? min(start, cal.startOfDay(for: plan.periodStart)) : start
    return plan.schedules.flatMap { schedule in
      schedule.occurrences(through: end.plus(1)).compactMap { item in
        let day = cal.startOfDay(for: item.date)
        guard day >= first, day <= end, plan.skipped.contains(item.key) else { return nil }
        return LedgerEntry(
          id: item.key, date: max(start, day), name: item.name, amount: item.amount,
          state: .skipped, kind: item.amount > 0 ? .income : .bill,
          source: .schedule(schedule.id, item.original),
          note: day < start ? "Skipped · Due \(day.brief)" : "Skipped", counts: false)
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
    // Monday to Sunday, so a weekend stays together. Jan 1, 2001 was a Monday. These are
    // all midnights ahead of today, so rounding absorbs the clock changes.
    let monday = cal.date(from: DateComponents(year: 2001, month: 1, day: 1))!
    func week(_ date: Date) -> Int {
      Int((date.timeIntervalSince(monday) / 86400).rounded()) / 7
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
    var result = [LedgerEntry]()
    for row in rows {
      if let shown = replacement[row.id] {
        result.append(shown)
      } else if !hidden.contains(row.id) {
        result.append(row)
      } else {
        // The day's last row shows what the day closes with, the same as the banner and chart.
        for i in result.indices.reversed() where result[i].date == row.date {
          result[i].balance = row.balance
          if result[i].counts { break }
        }
      }
    }
    return result
  }
}

// MARK: - History

// Work out the balance after each past entry, so today's is exactly the current one.
// Nothing is ever dated before `start`.
private struct CheckingHistory {
  let start: Date
  let opening: Int
  let fromBank: Bool
  let rows: [LedgerEntry]

  // Something entered by hand, and what the budget knows it by.
  private struct Manual {
    let key: String
    let entry: LedgerEntry
  }

  init(_ plan: Plan, _ view: AutomaticBudget.LookAhead?, today: Date) {
    guard let view else {
      (start, opening, fromBank, rows) = (today, plan.currentChecking, false, [])
      return
    }
    var bank = Self.bankRows(plan, view, today: today)
    if plan.feed.checkingLinked {
      // The bank's balance already includes everything it has posted, so entries
      // made by hand never move it. Start where every account has history.
      let starts = plan.feed.checkingIDs.map { id in
        plan.feed.accounts.first { $0.id == id }?.since.map(cal.startOfDay(for:))
          ?? bank.filter { $0.account == id }.map(\.entry.date).min() ?? today
      }
      let from = min(today, starts.max() ?? today)
      // Something you cleared stays in view until its own bank entry arrives.
      var match = BankMatch(plan, view, bank.map(\.entry))
      let recent = max(from, today.plus(-14))
      // So does money someone sent you.
      let waiting = (Self.cleared(plan.cashHistory, today: today) + Self.received(plan, today: today))
        .filter { !match.hasArrived($0) }
        .map(\.entry).filter { $0.date >= recent }
      let posted = bank.map(\.entry).filter { $0.date >= from }
      start = from
      opening = plan.currentChecking - posted.reduce(0) { $0 + $1.amount }
      fromBank = true
      rows =
        posted
        + waiting.map {
          var row = $0
          row.note = (row.note ?? "") + ". Waiting for your bank."
          row.counts = false
          return row
        }
      return
    }
    // By hand, the same entries that `currentChecking` counts. A linked balance
    // that was disconnected keeps its bank history through that day.
    let day = min(today, cal.startOfDay(for: plan.checkingDate))
    bank.removeAll { $0.entry.date > day }
    var match = BankMatch(plan, view, bank.map(\.entry))
    var balance = plan.checking
    var entries = [LedgerEntry]()
    for item in Self.manual(plan, today: today) {
      // The disconnected balance already included anything the bank had posted that you
      // also entered that day. Show it once, in the bank's place.
      if item.entry.date == day, let i = match.index(of: item) {
        balance += item.entry.amount
        if item.entry.source == bank[i].entry.source { bank[i].entry.amount = item.entry.amount }
      } else {
        entries.append(item.entry)
      }
    }
    let accounts = Dictionary(grouping: bank, by: \.account)
    let from = accounts.values.compactMap { $0.map(\.entry.date).min() }.max() ?? day
    let posted = bank.map(\.entry).filter { $0.date >= from }
    start = from
    opening = balance - posted.reduce(0) { $0 + $1.amount }
    fromBank = !posted.isEmpty
    rows = posted + entries
  }

  // Finds the bank's entry for something entered by hand. The budget has already paired
  // most of them. The rest can only have an entry that nothing else explains.
  private struct BankMatch {
    private let bank: [LedgerEntry]
    private var known = [String: String]()
    private let looked: Set<String>
    private var taken: Set<String>

    init(_ plan: Plan, _ view: AutomaticBudget.LookAhead, _ bank: [LedgerEntry]) {
      self.bank = bank
      for item in view.settled { known[item.key] = "bank-" + item.transaction }
      for (id, entry) in view.paid { known[id.uuidString] = "bank-" + entry }
      for charge in plan.charges {
        if let row = plan.bankEntry(for: charge) { known[charge.id.uuidString] = "bank-" + row.id }
      }
      for payment in plan.settlements {
        if let row = plan.bankEntry(for: payment) { known[payment.id.uuidString] = "bank-" + row.id }
      }
      looked = view.settledKeys.union(plan.charges.map(\.id.uuidString))
        .union(plan.settlements.filter { $0.method != nil }.map(\.id.uuidString))
      taken = Set(known.values)
    }

    // A bank entry that isn't posted yet isn't in the list, so it hasn't arrived.
    mutating func hasArrived(_ item: Manual) -> Bool { index(of: item) != nil }

    mutating func index(of item: Manual) -> Int? {
      if let id = known[item.key] { return bank.firstIndex { $0.id == id } }
      guard !looked.contains(item.key) else { return nil }
      let entry = item.entry
      let cleared = entry.source == .cleared(item.key)
      func gap(_ i: Int) -> Int {
        abs(cal.dateComponents([.day], from: bank[i].date, to: entry.date).day ?? .max)
      }
      let found = bank.indices.filter { i in
        !taken.contains(bank[i].id) && bank[i].amount.signum() == entry.amount.signum()
          && gap(i) <= (cleared ? 14 : 7)
          && (bank[i].amount == entry.amount
            || cleared
              && normalizedRecurringName(bank[i].name) == normalizedRecurringName(entry.name))
      }.min { gap($0) < gap($1) }
      if let found { taken.insert(bank[found].id) }
      return found
    }
  }

  // Money moved between your own checking accounts leaves the total alone, so a
  // finished transfer stays out. If only one side has posted, the balance has moved.
  private static func bankRows(_ plan: Plan, _ view: AutomaticBudget.LookAhead, today: Date)
    -> [(account: String, entry: LedgerEntry)]
  {
    let pool = plan.feed.checkingPool
    let records = plan.feed.records.values.filter {
      $0.status == .checking && pool.contains($0.transaction.account)
        && $0.transaction.amount != 0 && $0.transaction.amount != Int.min
    }.map(\.transaction).sorted { ($0.date, $0.id) < ($1.date, $1.id) }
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
    // A payment the bank settled by itself counts as that bill or income too.
    let automatic = Dictionary(
      view.matches.map { ($0.row, $0.schedule) }, uniquingKeysWith: { first, _ in first })
    return records.filter { !$0.pending && !view.moved.contains($0.id) }.map { row in
      let match = plan.feed.checkingMatches[row.id].flatMap {
        known.contains($0.scheduleID) ? $0 : nil
      }
      let paid = match?.scheduleID ?? automatic[row.id]
      let purchase = purchases[row.id]
      let payback = paybacks[row.id]
      let bill =
        purchase == nil
        && (payback != nil || paid != nil || row.payment || view.bills.contains(row.id))
      return (
        row.account,
        LedgerEntry(
          id: "bank-" + row.id, date: min(today, cal.startOfDay(for: row.date)),
          name: purchase?.name ?? payback.map { plan.memberName($0.member) } ?? row.title,
          amount: row.amount, state: .posted,
          kind: row.amount > 0 ? .income : bill ? .bill : .spending,
          source: purchase.map { .charge($0.id) } ?? payback.map { .payback($0.id) }
            ?? match.map { .schedule($0.scheduleID, $0.date) } ?? .bank(row.id),
          words: row.words
            + (paid.flatMap { id in plan.schedules.first { $0.id == id } }
              .map { [$0.rule.name] } ?? []))
      )
    }
  }

  private static func cleared(_ items: [ClearedCash], today: Date) -> [Manual] {
    items.filter { $0.amount != 0 }.map {
      Manual(
        key: $0.id,
        entry: LedgerEntry(
          id: "cleared-" + $0.id, date: min(today, cal.startOfDay(for: $0.date)), name: $0.name,
          amount: $0.amount, state: .cleared, kind: $0.amount > 0 ? .income : .bill,
          source: .cleared($0.id), note: "Cleared by you"))
    }
  }

  private static func received(_ plan: Plan, today: Date) -> [Manual] {
    plan.settlements.filter {
      $0.amount > 0 && $0.method == .checking && $0.toChecking && $0.date < today.plus(1)
    }.map {
      let person = plan.memberName($0.member)
      return Manual(
        key: $0.id.uuidString,
        entry: LedgerEntry(
          id: "settled-" + $0.id.uuidString, date: min(today, cal.startOfDay(for: $0.date)),
          name: person, amount: $0.amount, state: .cleared, kind: .income, source: .payback($0.id),
          note: "\(person) paid you"))
    }
  }

  private static func manual(_ plan: Plan, today: Date) -> [Manual] {
    var rows = [Manual]()
    func add(
      _ prefix: String, _ id: UUID, _ date: Date, _ name: String, _ amount: Int,
      _ kind: LedgerEntry.Kind, _ source: LedgerEntry.Source, _ note: String, card: Card? = nil
    ) {
      guard date >= plan.checkingDate, amount != 0 else { return }
      rows.append(
        Manual(
          key: id.uuidString,
          entry: LedgerEntry(
            id: prefix + id.uuidString, date: min(today, cal.startOfDay(for: date)), name: name,
            amount: amount, state: .cleared, kind: kind, source: source, note: note, card: card)))
    }
    for payment in plan.payments where payment.fromChecking {
      add(
        "paid-", payment.id, payment.date, plan.shortCardName(payment.card) + " payment",
        -payment.amount, .bill, .cards, "Card payment", card: payment.card)
    }
    for settlement in plan.settlements where settlement.toChecking {
      let person = plan.memberName(settlement.member)
      add(
        "settled-", settlement.id, settlement.leaves, person, settlement.amount,
        settlement.amount > 0 ? .income : .bill, .payback(settlement.id),
        settlement.amount > 0 ? "\(person) paid you" : "You paid \(person)")
    }
    rows += cleared(plan.cashHistory.filter { $0.date >= plan.checkingDate }, today: today)
    for purchase in plan.charges
    where purchase.card == .checking && purchase.leaves < plan.today.plus(1) {
      add(
        "charge-", purchase.id, purchase.leaves, purchase.name, -purchase.amount,
        purchase.amount > 0 ? .spending : .income, .charge(purchase.id), "Paid from checking")
    }
    return rows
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

  // Match a name, the bank's own words, an amount or a date.
  static func matches(_ row: LedgerEntry, _ search: String) -> Bool {
    found(search, in: [row.name] + row.words, amount: row.amount, date: row.date)
      || row.bankDate.map { foundDate(search.trimmingCharacters(in: .whitespacesAndNewlines), $0) }
        == true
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

// Pages redraw far more often than a budget changes. Keep the last register for as long
// as it's asked about the very same plan. The plan holds the day too, so nothing it
// depends on can change without a new answer.
@MainActor final class RegisterCache {
  private var last: (plan: Plan, register: Register)?
  private let names = BankNames()

  func register(for plan: Plan) -> Register {
    if let last, last.plan == plan { return last.register }
    let register = Register(plan, names: names)
    last = (plan, register)
    return register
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
