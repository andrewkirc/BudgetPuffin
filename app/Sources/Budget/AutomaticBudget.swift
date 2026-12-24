// SPDX-License-Identifier: MPL-2.0
import Foundation

// Cash-safe automatic budget projection for personal plans.
// All monetary values are integer USD cents.
struct AutomaticBudget: Equatable {
  let income: Int
  let otherIncome: Int  // Posted deposits that no schedule expected.
  let leftOut: Int  // Deposits that are listed and not counted.
  let bills: Int
  let spending: Int
  let transfers: Int  // Loans, savings and other money moved without a schedule.
  let planned: Int
  let remaining: Int
  let available: Int
  let today: Int
  let weekday: Int
  let weekend: Int
  let average: Int
  let limitingDate: Date?
  let lowestBalance: Int
  // Today's amount before today's purchases, and what those purchases came to.
  let todayLimit: Int
  let spentToday: Int
}

// A posted bank entry that paid a scheduled bill or transfer.
struct SettledCash {
  let schedule: UUID
  let key: String
  let transaction: String
  let date: Date
  let amount: Int
}

// Reading a bank's wording is most of the work, and a name always reads the same way.
// Whoever keeps this decides how long the names stay in memory.
final class BankNames {
  // Everything a name is read from. Some entries only differ in the bank's note.
  private struct Text: Hashable {
    let name: String
    let payee: String?
    let memo: String?
  }
  private var known = [Text: AutomaticBudget.CheckingName]()
  fileprivate subscript(row: BankTransaction) -> AutomaticBudget.CheckingName {
    let text = Text(name: row.name, payee: row.payee, memo: row.memo)
    if let name = known[text] { return name }
    let name = AutomaticBudget.CheckingName(row)
    known[text] = name
    return name
  }
}

extension AutomaticBudget {
  init(plan: Plan) {
    self = Self.project(plan).budget
  }

  static func settled(for plan: Plan) -> [SettledCash] {
    project(plan).settled
  }

  static func overdueCash(for plan: Plan) -> [Booking] {
    project(plan).overdue
  }

  // Everything behind the figures for this period.
  static func items(for plan: Plan) -> [PeriodItem] { project(plan).items }

  // Card payments that only one side of the bank shows so far.
  static func cardCash(for plan: Plan) -> CardCash { project(plan).cards }

  // The same, with everything else checking lists as pending. Once the bank is gone, nobody
  // will report the rest.
  static func unfinished(for plan: Plan) -> (cards: CardCash, pending: Int, bills: [ClearedCash]) {
    var plan = plan
    plan.useAvailable = false
    let result = project(plan)
    let pending = result.events.filter { if case .pending = $0.origin { true } else { false } }
    return (result.cards, pending.reduce(0) { $0 + $1.amount }, result.cardBills)
  }

  // Payments already accounted for, by a person or by the bank, and those still late.
  static func status(for plan: Plan) -> PaymentStatus { project(plan).status }

  static func flows(for plan: Plan) -> [Flow] {
    let result = project(plan)
    return rows(for: plan, result, events: result.events, through: result.horizonEnd)
  }

  // What the ledger shows beyond the budget's own window, from the same single pass
  // over the bank's history that sets today's amount.
  struct LookAhead {
    let budget: AutomaticBudget
    let near: [Flow]  // The budget's own window.
    let flows: [Flow]
    let overdue: [Booking]
    let suggested: Int  // Everyday spending per month.
    let fromPlan: Bool  // What the plan leaves, or else the pace of recent spending.
    let monthly: Int  // The amount in use.
    let laterFrom: Date  // The first day that uses it.
    // How the bank's entries were read. Showing them must never guess again.
    let settled: [SettledCash]
    let settledKeys: Set<String>
    let matches: [PaymentStatus.Match]
    let paid: [UUID: String]
    let moved: Set<String>
    let bills: Set<String>
  }

  // Everything after the budget's window is added once the budget is solved.
  // Looking further ahead can never change what's available to spend.
  static func lookAhead(for plan: Plan, through end: Date, names: BankNames = BankNames())
    -> LookAhead
  {
    let result = project(plan, through: end, names: names)
    var events = result.events + result.later
    let taken = Set(plan.charges.compactMap(\.match))
    for rule in plan.rules where rule.amount != 0 && rule.amount != Int.min {
      // Purchases planned inside the period are already in `events`.
      for date in rule.dates(through: end.plus(1)) where date > plan.end {
        let booking = Booking(id: rule.id, date: date, name: rule.name, amount: rule.amount)
        let day = cal.startOfDay(for: date)
        guard day >= result.today, day <= end, !taken.contains(booking.key) else { continue }
        events.append(
          CashEvent(
            date: day, name: rule.name, amount: -rule.amount, schedule: nil,
            origin: .planned(rule.id, booking.key)))
      }
    }
    let (suggested, fromPlan) = usualSpending(plan, result.budget, refunded: result.refunded)
    let monthly = max(0, plan.laterSpending ?? suggested)
    let from = max(result.today, cal.startOfDay(for: plan.end).plus(1))
    // Spread each month's amount by day. A whole month adds up to the exact cent.
    var day = from
    while monthly > 0 && day <= end {
      let month = cal.dateInterval(of: .month, for: day)!
      let count = daysBetween(month.start, month.end)
      var number = daysBetween(month.start, day)
      while number < count && day <= end {
        let amount = monthly * (number + 1) / count - monthly * number / count
        if amount > 0 {
          events.append(
            CashEvent(
              date: day, name: "Everyday spending", amount: -amount, schedule: nil, origin: .later))
        }
        number += 1
        day = day.plus(1)
      }
    }
    let bills = plan.schedules.filter { $0.rule.amount < 0 }
    let names = Set(bills.compactMap { CheckingName($0.rule.name).normalized })
    let merchants = Set(bills.compactMap(\.rule.merchant))
    return LookAhead(
      budget: result.budget,
      near: rows(for: plan, result, events: result.events, through: result.horizonEnd),
      flows: rows(for: plan, result, events: events, through: end), overdue: result.overdue,
      suggested: suggested, fromPlan: fromPlan, monthly: monthly, laterFrom: from,
      settled: result.settled, settledKeys: result.status.settled,
      matches: result.status.matches, paid: result.paid,
      moved: result.moved,
      bills: Set(
        result.entries.filter {
          $0.name.normalized.map(names.contains) == true
            || $0.name.merchant.map(merchants.contains) == true
        }.map(\.tx.id)))
  }

  // What to expect for everyday spending each month after this period, in whole dollars.
  // When repeating income leaves money after bills and planned purchases, it's that
  // amount and never more. Otherwise it's the pace of this period's spending. A bonus,
  // a skipped bill or a third paycheck happens once, so it doesn't change every month.
  private static func usualSpending(
    _ plan: Plan, _ budget: AutomaticBudget, refunded: Set<UUID>
  ) -> (amount: Int, fromPlan: Bool) {
    let start = cal.startOfDay(for: plan.periodStart)
    let last = cal.startOfDay(for: plan.end)
    func monthly(_ rule: Rule) -> Int {
      // Leave out what ends with this period or starts more than a month after it.
      guard rule.active, rule.amount != Int.min, rule.until > last, rule.start <= last.plus(31)
      else { return 0 }
      return rule.frequency.perMonth(rule.amount)
    }
    let left =
      plan.schedules.reduce(0) { $0 + monthly($1.rule) } - plan.rules.reduce(0) { $0 + monthly($1) }
    if left >= 100 { return (left / 100 * 100, true) }

    // Planned purchases repeat on their own. Spending on a card whose payment you
    // schedule yourself already leaves checking through that bill, and cash never does.
    let planned = Set(plan.charges.filter { $0.match != nil }.map(\.id))
    // What the bank refunded is already out of the total.
    let elsewhere = plan.periodCharges.filter {
      !refunded.contains($0.id)
        && (planned.contains($0.id) || $0.reversalOf.map(planned.contains) == true
          || plan.manualSchedules.contains($0.card) || $0.card == .cash)
    }.reduce(0) { $0 + $1.mine }
    var pace = max(0, budget.spending - elsewhere)
    let month = cal.dateInterval(of: .month, for: start)!
    if start != month.start || last.plus(1) != month.end {
      pace = roundMulDiv(pace, 1461, 48 * max(1, daysBetween(start, last) + 1))
    }
    return (pace / 100 * 100, false)
  }

  private static func rows(
    for plan: Plan, _ result: Projection, events: [CashEvent], through end: Date
  ) -> [Flow] {
    var rows = [Flow]()
    func append(
      _ date: Date, _ name: String, _ amount: Int, schedule: UUID? = nil, cleared: Bool = false,
      isAllowance: Bool = false, due: Date? = nil, _ origin: FlowOrigin = .other, note: String? = nil
    ) {
      guard date <= end, amount != 0 || rows.isEmpty else { return }
      rows.append(
        Flow(
          id: rows.count, date: date, name: name, amount: amount, schedule: schedule,
          cleared: cleared, isAllowance: isAllowance, due: due, origin: origin, note: note))
    }

    append(result.today, "Opening checking", result.startingChecking, cleared: true, .opening)
    if plan.buffer > 0 {
      append(result.today, "Extra transfer from savings", plan.buffer, .transfer)
    }
    for event in events {
      append(
        event.date, event.name, event.amount, schedule: event.schedule, due: event.due, event.origin,
        note: event.note)
    }
    for step in result.allocations where step.amount > 0 {
      append(step.date, "Daily spending", -step.amount, isAllowance: true, .allowance)
    }

    rows.sort { $0.date == $1.date ? $0.id < $1.id : $0.date < $1.date }
    var balance = 0
    for i in rows.indices {
      balance += rows[i].amount
      rows[i].balance = balance
    }
    return rows
  }
}

// MARK: - Core Projection Engine

extension AutomaticBudget {
  private struct CashEvent {
    let date: Date
    let name: String
    let amount: Int
    let schedule: UUID?
    var due: Date? = nil
    var origin = FlowOrigin.other
    var note: String? = nil
  }

  fileprivate struct CheckingName {
    let raw: String
    let normalized: String?
    let isTransfer: Bool
    // The name people see and the merchant behind it. A bill keeps its merchant when renamed.
    var title: String?
    var merchant: String?
    var hasPayee = false
    // What the same payee's other planned payments cost.
    var others = Set<Int>()

    init(_ row: BankTransaction) {
      self.init(row.name)
      title = cleanName(row.title)
      merchant = row.merchant
      hasPayee = row.payee != nil
    }

    init(_ rule: Rule) {
      self.init(rule.name)
      merchant = rule.merchant
    }

    init(_ text: String) {
      raw = cleanName(text)
      isTransfer = looksLikeTransfer(raw)
      guard !raw.isEmpty else {
        normalized = nil
        return
      }
      let key = normalizedRecurringName(raw)
      var alnumCount = 0
      var hasLetter = false
      for ch in key {
        if ch.isLetter {
          hasLetter = true
          alnumCount += 1
        } else if ch.isNumber {
          alnumCount += 1
        }
        if hasLetter && alnumCount >= 2 { break }
      }
      normalized = (hasLetter && alnumCount >= 2) ? key : nil
    }
  }

  private struct ScheduleOccurrence {
    let schedule: CashSchedule
    let name: CheckingName
    let original: Date  // Identity. The payment is due on `day`.
    let day: Date
    let key: String
    let amount: Int
    let inPeriod: Bool
  }

  private struct CheckingEntry {
    let tx: BankTransaction
    let day: Date
    let name: CheckingName
    var isTransfer: Bool { name.isTransfer }
  }

  private struct DailyStep {
    let date: Date
    let amount: Int
  }

  private struct Projection {
    let budget: AutomaticBudget
    let today: Date
    let horizonEnd: Date
    let startingChecking: Int
    let events: [CashEvent]
    let allocations: [DailyStep]
    let overdue: [Booking]
    let status: PaymentStatus
    let settled: [SettledCash]
    let refunded: Set<UUID>  // Purchases the bank gave back.
    let paid: [UUID: String]  // The bank's entry for a payment you recorded.
    let moved: Set<String>  // Both sides of a finished transfer between checking accounts.
    let entries: [CheckingEntry]
    let later: [CashEvent]
    let cards: CardCash
    let cardBills: [ClearedCash]  // Scheduled payments that are on their way to a card.
    let items: [PeriodItem]
  }

  private struct PassResult {
    let available: Int
    let today: Int
    let weekday: Int
    let weekend: Int
    let average: Int
    let limitingDate: Date?
    let lowestBalance: Int
    let projected: [Int]
    let allocations: [DailyStep]
  }

  // `through` only collects scheduled payments past the budget's window. They stay
  // out of matching, the period totals and the allowance.
  private static func project(
    _ plan: Plan, through lookAhead: Date? = nil, names: BankNames = BankNames()
  ) -> Projection {
    let today = cal.startOfDay(for: plan.today)
    let periodStart = cal.startOfDay(for: plan.periodStart)
    let periodEnd = cal.startOfDay(for: plan.end)
    let horizonEnd = max(today, cal.startOfDay(for: plan.forecastEnd))
    let checkingDate = cal.startOfDay(for: plan.checkingDate)
    let floor = max(0, plan.minimumChecking)
    let weekendPercent = min(100, max(0, plan.weekendPercent))

    let availableAccountBalance =
      plan.useAvailable ? plan.feed.checkingAvailable : nil
    // The bank's available balance leaves out what's pending. So does a balance without its
    // bank, because disconnecting took it out.
    let holdsAreOut = availableAccountBalance != nil || !plan.feed.checkingLinked
    let startingChecking = availableAccountBalance ?? plan.currentChecking

    // Gather checking transactions recorded from the feed (kept across disconnect/backups).
    // Transfers between checking accounts stay in the combined balance, so both
    // sides are left out. Reserve explicit schedule matches before pairing the rest.
    let transferPairs = checkingTransfers(
      in: plan.feed.records.values.filter {
        $0.status == .checking && plan.feed.checkingMatches[$0.id] == nil
      }.map(\.transaction),
      pool: plan.feed.checkingPool).pairs
    let between = Set(transferPairs.flatMap { [$0.out.id, $0.in.id] })
    let replaced = replacedEntries(in: plan)
    let checkingEntries: [CheckingEntry] = plan.feed.records.values.compactMap { record in
      guard record.status == .checking, record.transaction.amount != 0,
        record.transaction.amount != Int.min, !between.contains(record.id),
        !replaced.contains(record.id)
      else { return nil }
      let day = cal.startOfDay(for: record.transaction.date)
      guard day <= today else { return nil }
      let name = names[record.transaction]
      return CheckingEntry(tx: record.transaction, day: day, name: name)
    }.sorted { ($0.day, $0.tx.id) < ($1.day, $1.tx.id) }
    let checkingByID = Dictionary(
      checkingEntries.map { ($0.tx.id, $0) }, uniquingKeysWith: { first, _ in first })

    // A posted half of a split paycheck cannot settle the other account's occurrence.
    let byAccount = Dictionary(grouping: checkingEntries, by: \.tx.account)
    let checkingIDs = plan.feed.checkingIDs
    func entries(for schedule: CashSchedule) -> [CheckingEntry] {
      // A lender can also have your card. What says it's for the card isn't for the loan.
      if schedule.isLoan { return checkingEntries.filter { !CardText.namesCard($0.tx.name) } }
      guard schedule.rule.amount > 0, let source = schedule.incomeAccount,
        checkingIDs.contains(source) else { return checkingEntries }
      return byAccount[source] ?? []
    }

    // Gather non-skipped CashSchedule occurrences through horizonEnd. A paused schedule
    // only keeps the ones already paid. Bank entries match within two weeks, so nothing
    // much older than the oldest entry matters, unless a match or this period's history
    // still points to it.
    let oldest = [periodStart, checkingDate, checkingEntries.first?.day ?? today].min()!.plus(-45)
    let recent = plan.cashHistory.filter { $0.date >= periodStart }.map(\.id)
    var older = [String: Set<String>]()
    for key in plan.feed.checkingMatches.values.map(\.key) + recent where plan.cleared.contains(key) {
      older[String(key.prefix(36)), default: []].insert(key)
    }
    var scheduleNames = [UUID: CheckingName]()
    var occurrences = [ScheduleOccurrence]()
    var laterOccurrences = [ScheduleOccurrence]()
    let others = otherAmounts(in: plan)
    for schedule in plan.schedules {
      var name = CheckingName(schedule.rule)
      name.others = others[schedule.id] ?? []
      scheduleNames[schedule.id] = name
      let reach = max(horizonEnd, lookAhead ?? horizonEnd)
      var live = schedule
      live.rule.active = true
      let past = (older[schedule.id.uuidString] ?? []).compactMap(live.payment)
        .filter { $0.date < oldest }
      for item in past + live.occurrences(from: oldest, through: reach)
      where !plan.skipped.contains(item.key) {
        guard item.amount != 0, item.amount != Int.min,
          schedule.rule.active || plan.cleared.contains(item.key)
        else { continue }
        let day = cal.startOfDay(for: item.date)
        let inPeriod = day >= periodStart && day <= periodEnd
        let occurrence = ScheduleOccurrence(
          schedule: schedule, name: name, original: item.original, day: day, key: item.key,
          amount: item.amount, inPeriod: inPeriod)
        if day > horizonEnd {
          laterOccurrences.append(occurrence)
        } else {
          occurrences.append(occurrence)
        }
      }
    }
    occurrences.sort { ($0.day, $0.key) < ($1.day, $1.key) }
    let occByKey = Dictionary(
      occurrences.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
    let cashHistoryByID = Dictionary(
      plan.cashHistory.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

    var items = [PeriodItem]()
    func count(
      _ part: PeriodItem.Part, _ date: Date, _ name: String, _ amount: Int, _ origin: FlowOrigin,
      note: String? = nil
    ) {
      guard amount != 0 else { return }
      items.append(
        PeriodItem(
          id: items.count, part: part, date: date, name: name, amount: amount, origin: origin,
          note: note))
    }
    func sum(_ part: PeriodItem.Part) -> Int {
      items.reduce(0) { $1.part == part ? $0 + $1.amount : $0 }
    }
    var events = [CashEvent]()
    // A posted arrival is already in the receiving balance while a pending
    // departure is not yet out of the sending one. Hold that amount today.
    for pair in transferPairs
    where pair.out.pending && !pair.in.pending && !holdsAreOut
      && cal.startOfDay(for: pair.out.date) <= today
    {
      events.append(
        CashEvent(
          date: today, name: "Pending · " + pair.out.title, amount: pair.out.amount, schedule: nil,
          origin: .pending(pair.out.id)))
    }
    var overdue = [Booking]()
    var consumedTxIDs = Set<String>()
    var handledOccKeys = Set<String>()
    var handledCashHistoryIDs = Set<String>()
    // Payments that a bank entry settles without anyone confirming it.
    var bankMatches = [PaymentStatus.Match]()
    // Every posted entry that pays a scheduled payment, confirmed or not.
    var settled = [SettledCash]()
    func settle(_ schedule: UUID, _ key: String, _ entry: CheckingEntry) {
      guard !entry.tx.pending else { return }
      settled.append(
        SettledCash(
          schedule: schedule, key: key, transaction: entry.tx.id, date: entry.day,
          amount: entry.tx.amount))
    }

    // A purchase paid from checking stands in for the bank's entry, so bills and
    // other matches can't claim it. Hold the amount until the bank reports it. Once you
    // disconnect, the hold has already left the balance.
    for purchase in plan.charges where purchase.card == .checking && purchase.amount > 0 {
      if let row = plan.bankEntry(for: purchase), consumedTxIDs.insert(row.id).inserted {
        if row.pending && !holdsAreOut {
          events.append(
            CashEvent(
              date: today, name: "Pending · " + purchase.name, amount: row.amount, schedule: nil,
              origin: .purchase(purchase.id)))
        }
      } else if case let bought = cal.startOfDay(for: purchase.purchaseDate), bought > today,
        !plan.hasRefund(purchase)
      {
        events.append(
          CashEvent(
            date: bought, name: purchase.name, amount: -purchase.amount, schedule: nil,
            origin: .purchase(purchase.id)))
      }
    }
    // A payment between you and someone else is neither income, a bill nor spending.
    for payment in plan.settlements {
      guard let row = plan.bankEntry(for: payment), consumedTxIDs.insert(row.id).inserted,
        row.pending, row.amount < 0, !holdsAreOut
      else { continue }
      events.append(
        CashEvent(
          date: today, name: "Pending · " + plan.memberName(payment.member), amount: row.amount,
          schedule: nil, origin: .payback(payment.id)))
    }
    for payment in plan.unreportedSettlements {
      events.append(
        CashEvent(
          date: today, name: "Waiting for bank · " + plan.memberName(payment.member),
          amount: payment.amount, schedule: nil, origin: .payback(payment.id)))
    }
    for purchase in plan.unreportedCheckingPurchases {
      events.append(
        CashEvent(
          date: today, name: "Waiting for bank · " + purchase.name, amount: -purchase.amount,
          schedule: nil, origin: .purchase(purchase.id)))
    }

    // A bill the bank gave money back for, or pay that went the other way, keeps its sign.
    func recordBudgetCash(_ amount: Int, for occ: ScheduleOccurrence, on day: Date? = nil) {
      count(
        occ.amount > 0 ? .income : .bills, day ?? occ.day, occ.schedule.rule.name, amount,
        .schedule(occ.schedule.id, occ.original))
    }
    func recordBudgetCash(_ entry: CheckingEntry, in part: PeriodItem.Part) {
      count(part, entry.day, entry.tx.title, entry.tx.amount, .bank(entry.tx.id))
    }

    func settle(_ occ: ScheduleOccurrence, with entry: CheckingEntry) {
      consumedTxIDs.insert(entry.tx.id)
      handledOccKeys.insert(occ.key)
      if occ.inPeriod { recordBudgetCash(entry.tx.amount, for: occ, on: entry.day) }
      settle(occ.schedule.id, occ.key, entry)
      bankMatches.append(
        PaymentStatus.Match(row: entry.tx.id, schedule: occ.schedule.id, date: occ.original))
    }

    func editedMatchMaxGap(for frequency: Frequency) -> Int {
      switch frequency {
      case .weekly: 3
      case .biweekly, .twice: 6
      case .monthly, .four: 13
      case .five, .once, .quarterly, .semiannual, .yearly: 14
      }
    }

    // Pass 1: Explicitly matched checking transactions (feed.checkingMatches).
    // Preserve posted actuals and their posted sign even if the schedule is later
    // removed, disabled, edited past its original occurrence, or flipped in type.
    var orphanedMatches = [(entry: CheckingEntry, match: CheckingMatch)]()
    for (txID, match) in plan.feed.checkingMatches.sorted(by: { $0.key < $1.key }) {
      guard let entry = checkingByID[txID] else { continue }
      let key = match.key
      consumedTxIDs.insert(txID)
      handledOccKeys.insert(key)
      handledCashHistoryIDs.insert(key)
      settle(match.scheduleID, key, entry)
      if entry.tx.pending && !holdsAreOut {
        events.append(
          CashEvent(
            date: today, name: "Pending · " + entry.tx.title, amount: entry.tx.amount,
            schedule: nil, origin: .pending(entry.tx.id)))
      }
      if let occ = occByKey[key] {
        if occ.inPeriod {
          recordBudgetCash(entry, in: entry.tx.amount > 0 ? .income : .bills)
        }
      } else {
        orphanedMatches.append((entry: entry, match: match))
      }
    }

    // Bind each orphaned match to a unique nearby unhandled occurrence on the same
    // schedule (same sign, strictly within one cycle) so small date edits don't
    // double-count while distinct future cycles and other schedules stay intact.
    for (entry, match) in orphanedMatches {
      let matchDay = cal.startOfDay(for: match.date)
      let candidates = occurrences.filter { occ in
        occ.schedule.id == match.scheduleID
          && !handledOccKeys.contains(occ.key)
          && !plan.cleared.contains(occ.key)
          && occ.amount.signum() == entry.tx.amount.signum()
          && abs(daysBetween(occ.day, matchDay))
            <= editedMatchMaxGap(for: occ.schedule.rule.frequency)
      }
      let inPeriod: Bool
      if candidates.count == 1, let replacement = candidates.first {
        handledOccKeys.insert(replacement.key)
        handledCashHistoryIDs.insert(replacement.key)
        inPeriod = replacement.inPeriod
      } else {
        inPeriod = matchDay >= periodStart && matchDay <= periodEnd
      }
      if inPeriod {
        recordBudgetCash(entry, in: entry.tx.amount > 0 ? .income : .bills)
      }
    }

    // Pass 2: Manually cleared schedule occurrences not in checkingMatches. The closest
    // entry with the payment's own name comes first. An entry under another name needs the
    // exact amount, and one that names another schedule or a card payment is left for that.
    // Returns the payments that found nothing.
    func claim(
      _ cleared: [ScheduleOccurrence], named: Bool, late: Bool = false
    ) -> [ScheduleOccurrence] {
      var claims = [(occ: ScheduleOccurrence, entry: CheckingEntry, rank: Int, gap: Int)]()
      for occ in cleared {
        // Look within half a cycle, so clearing one early never claims the previous one's.
        let limit = late ? 14 : editedMatchMaxGap(for: occ.schedule.rule.frequency)
        for entry in entries(for: occ.schedule)
        where !entry.tx.pending && !consumedTxIDs.contains(entry.tx.id)
          && entry.tx.amount.signum() == occ.amount.signum() && !(late && entry.day < occ.day)
        {
          let gap = abs(daysBetween(entry.day, occ.day))
          guard gap <= limit else { continue }
          let exact = entry.tx.amount == occ.amount
          if pays(entry, occ.name, occ.amount) {
            claims.append((occ, entry, exact ? 0 : 1, gap))
          } else if !named, exact, !entry.tx.payment,
            !plan.schedules.contains(where: {
              $0.id != occ.schedule.id && $0.rule.active
                && $0.rule.amount.signum() == entry.tx.amount.signum()
                && scheduleNames[$0.id].map { matchesScheduleName(entry.name, $0) } == true
            }),
            late
              || !plan.payments.contains(where: {
                $0.amount == -entry.tx.amount
                  && abs(daysBetween(entry.day, cal.startOfDay(for: $0.date))) <= 7
              })
                && !plan.settlements.contains(where: {
                  $0.amount == entry.tx.amount
                    && abs(daysBetween(entry.day, cal.startOfDay(for: $0.date))) <= 7
                })
          {
            claims.append((occ, entry, 2, gap))
          }
        }
      }
      claims.sort {
        ($0.rank, $0.gap, $0.occ.day, $0.occ.key, $0.entry.tx.id)
          < ($1.rank, $1.gap, $1.occ.day, $1.occ.key, $1.entry.tx.id)
      }
      var found = Set<String>()
      for claim in claims
      where !found.contains(claim.occ.key) && !consumedTxIDs.contains(claim.entry.tx.id) {
        found.insert(claim.occ.key)
        settle(claim.occ, with: claim.entry)
      }
      return cleared.filter { !found.contains($0.key) }
    }
    var unreportedClears = occurrences.filter {
      plan.cleared.contains($0.key) && !handledOccKeys.contains($0.key)
    }
    for occ in unreportedClears {
      handledOccKeys.insert(occ.key)
      handledCashHistoryIDs.insert(occ.key)
    }
    unreportedClears = claim(claim(unreportedClears, named: true), named: false)
    // The bank can still be holding a payment you cleared. It's that bill, not spending.
    var billed = plan.feed.checkingMatches.mapValues(\.scheduleID)
    unreportedClears = unreportedClears.filter { occ in
      guard occ.amount < 0,
        let hold = bestCheckingMatch(
          for: occ.name, signedAmount: occ.amount, near: occ.day,
          maxGapDays: editedMatchMaxGap(for: occ.schedule.rule.frequency), requireNameMatch: true,
          allowSameDayAmount: true, pending: true, in: entries(for: occ.schedule),
          excluding: consumedTxIDs)
      else { return true }
      consumedTxIDs.insert(hold.tx.id)
      billed[hold.tx.id] = occ.schedule.id
      if occ.inPeriod { recordBudgetCash(hold.tx.amount, for: occ, on: hold.day) }
      if !holdsAreOut {
        events.append(
          CashEvent(
            date: today, name: "Pending · " + hold.tx.title, amount: hold.tx.amount,
            schedule: nil, origin: .pending(hold.tx.id)))
      }
      return false
    }

    // Pass 3: Orphaned ClearedCash entries (e.g. cleared before schedule removal or direct history).
    for entry in plan.cashHistory where !handledCashHistoryIDs.contains(entry.id) {
      guard entry.amount != 0, entry.amount != Int.min else { continue }
      let day = cal.startOfDay(for: entry.date)
      guard day >= periodStart && day <= periodEnd else { continue }
      count(entry.amount > 0 ? .income : .bills, day, entry.name, entry.amount, .other)
    }

    // Pass 4a: Past uncleared schedule occurrences reconciled against posted checking actuals.
    // Match globally by best (rank, gap) so a prior-period occurrence never steals a closer
    // current-period transaction.
    let pastUnhandled = occurrences.filter { !handledOccKeys.contains($0.key) && $0.day < today }
    struct PastCandidate {
      let occ: ScheduleOccurrence
      let entry: CheckingEntry
      let rank: Int
      let gap: Int
      let diff: Int
    }
    var pastCandidates = [PastCandidate]()
    for occ in pastUnhandled {
      let maxGap = pastMatchMaxGap(for: occ.schedule.rule.frequency)
      for entry in entries(for: occ.schedule) where !consumedTxIDs.contains(entry.tx.id) && !entry.tx.pending {
        guard entry.tx.amount.signum() == occ.amount.signum() else { continue }
        let gap = abs(daysBetween(entry.day, occ.day))
        guard gap <= maxGap else { continue }
        let nameOK = pays(entry, occ.name, occ.amount)
        let exactAmount = entry.tx.amount == occ.amount
        guard entry.tx.payment ? nameOK : (nameOK || exactAmount) else { continue }
        let rank = (nameOK && exactAmount) ? 0 : (nameOK ? 1 : 2)
        pastCandidates.append(
          PastCandidate(
            occ: occ, entry: entry, rank: rank, gap: gap,
            diff: abs(entry.tx.amount - occ.amount)))
      }
    }
    pastCandidates.sort { lhs, rhs in
      if lhs.rank != rhs.rank { return lhs.rank < rhs.rank }
      if lhs.gap != rhs.gap { return lhs.gap < rhs.gap }
      if lhs.occ.inPeriod != rhs.occ.inPeriod { return lhs.occ.inPeriod }
      if lhs.diff != rhs.diff { return lhs.diff < rhs.diff }
      if lhs.occ.day != rhs.occ.day { return lhs.occ.day < rhs.occ.day }
      return lhs.entry.tx.id < rhs.entry.tx.id
    }
    for candidate in pastCandidates {
      guard !handledOccKeys.contains(candidate.occ.key),
        !consumedTxIDs.contains(candidate.entry.tx.id)
      else { continue }
      settle(candidate.occ, with: candidate.entry)
    }

    // Pass 4b: Upcoming uncleared occurrences matched to pending debits or early posted actuals.
    for occ in occurrences where !handledOccKeys.contains(occ.key) && occ.day >= today {
      let tolerance = upcomingTolerance(for: occ.schedule.rule.frequency)
      if occ.amount < 0,
        let pendingMatch = bestCheckingMatch(
          for: occ.name, signedAmount: occ.amount, near: occ.day,
          maxGapDays: max(3, tolerance), requireNameMatch: true, allowSameDayAmount: true,
          pending: true, in: entries(for: occ.schedule), excluding: consumedTxIDs)
      {
        settle(occ, with: pendingMatch)
        if !holdsAreOut {
          events.append(
            CashEvent(
              date: today, name: "Pending · " + pendingMatch.tx.title,
              amount: pendingMatch.tx.amount, schedule: nil, origin: .pending(pendingMatch.tx.id)))
        }
        continue
      }

      if let postedMatch = bestCheckingMatch(
        for: occ.name, signedAmount: occ.amount, near: occ.day,
        maxGapDays: tolerance, requireNameMatch: true, allowSameDayAmount: true,
        pending: false, in: entries(for: occ.schedule), excluding: consumedTxIDs)
      {
        settle(occ, with: postedMatch)
      }
    }

    // Pass 4c: Current-period actuals for repeating schedules whose start advanced past an
    // already-posted occurrence (e.g. midmonth onboarding where start is next cycle).
    // A series that took over from an earlier one never claims them, even once that is gone.
    for schedule in plan.schedules
    where schedule.rule.active && schedule.rule.frequency != .once
      && schedule.continues == nil
    {
      let amount = schedule.rule.amount
      guard amount != 0, amount != Int.min else { continue }
      let startDay = cal.startOfDay(for: schedule.rule.start)
      let untilDay = cal.startOfDay(for: schedule.rule.until)
      guard startDay > periodStart && startDay <= untilDay else { continue }
      let priorSlots = schedule.rule.slots(from: periodStart, through: min(periodEnd, today))
      let scheduleName = scheduleNames[schedule.id] ?? CheckingName(schedule.rule)
      let tolerance = priorTolerance(for: schedule.rule.frequency)
      for slot in priorSlots {
        if let match = bestCheckingMatch(
          for: scheduleName, signedAmount: amount, near: slot,
          maxGapDays: tolerance, requireNameMatch: true, allowCloseAmountDays: 3,
          pending: false, minDay: periodStart, maxDay: min(periodEnd, today),
          in: entries(for: schedule), excluding: consumedTxIDs)
        {
          consumedTxIDs.insert(match.tx.id)
          recordBudgetCash(match, in: amount > 0 ? .income : .bills)
          bankMatches.append(
            PaymentStatus.Match(
              row: match.tx.id, schedule: schedule.id, date: slot, beforeStart: true))
        }
      }
    }

    // Pass 4d: A payment you cleared can also post well after it was due. Every other
    // payment has had its pick of the entries with this name by now.
    unreportedClears = claim(unreportedClears, named: true, late: true)

    // Pass 4e: Card payments. Pair both sides, and hold what the card has and checking doesn't.
    // Every page reads this one answer.
    for match in bankMatches { billed[match.row] = match.schedule }
    let payer = CardPayer(plan.feed)
    // Does the bill's name say it pays the card? A loan never does, even at the card's own bank.
    func isFor(_ card: Card, _ bill: CashSchedule) -> Bool {
      let scheduled = plan.manualSchedules.contains(card)
      return !bill.isLoan
        && (payer.pays(bill.rule, card, scheduled: scheduled)
          || scheduled && bill.rule.name.localizedCaseInsensitiveContains(plan.cardName(card)))
    }
    // You schedule these cards' payments, and only the exact amount can say which bill it is.
    let unnamed = plan.manualSchedules.filter { card in !plan.schedules.contains { isFor(card, $0) } }
    func schedules(_ occ: ScheduleOccurrence, _ payment: CardCash.Payment) -> Bool {
      let bill = occ.schedule, card = payment.card, gap = abs(daysBetween(occ.day, payment.day))
      guard occ.amount != -payment.amount else {
        return gap <= editedMatchMaxGap(for: bill.rule.frequency)
          && (isFor(card, bill) || unnamed.contains(card) && !bill.isLoan)
      }
      // For another amount it has to be close by, or it's an extra payment.
      return occ.amount < 0 && gap <= 5 && plan.manualSchedules.contains(card) && isFor(card, bill)
    }
    let cards = CardCash(
      plan, rows: checkingEntries.map { ($0.tx, $0.day) },
      bill: { id in
        guard let paid = billed[id] else { return consumedTxIDs.contains(id) ? [] : nil }
        // A bill that's gone can't say.
        guard let bill = plan.schedules.first(where: { $0.id == paid }) else { return plan.cards }
        return plan.cards.filter { isFor($0, bill) || unnamed.contains($0) && !bill.isLoan }
      },
      awaited: { row in
        let day = cal.startOfDay(for: row.date)
        return plan.oldPaybacks.contains {
          $0.amount == row.amount && abs(daysBetween(day, cal.startOfDay(for: $0.date))) <= 7
        }
          || (unreportedClears + occurrences.filter { !handledOccKeys.contains($0.key) }).contains {
            $0.amount == row.amount && abs(daysBetween(day, $0.day)) <= 14
          }
      },
      held: { payments in
        // You said the bank balance already includes these. Each covers one payment.
        var left = payments
        for occ in unreportedClears {
          let fits = left.indices.filter { schedules(occ, left[$0]) }
          func order(_ i: Int) -> (Int, Int) {
            (left[i].amount == -occ.amount ? 0 : 1, abs(daysBetween(occ.day, left[i].day)))
          }
          if let i = fits.min(by: { order($0) < order($1) }) { left.remove(at: i) }
        }
        return left
      })
    var cardBills = plan.feed.checkingLinked ? [] : plan.feed.cardBills ?? []
    for item in cardBills {
      guard let occ = occByKey[item.id], handledOccKeys.insert(item.id).inserted else { continue }
      if occ.inPeriod { recordBudgetCash(item.amount, for: occ, on: item.date) }
    }
    // A payment you scheduled is the same money. Use what the card really got, once.
    func scheduled(_ payment: CardCash.Payment) -> ScheduleOccurrence? {
      occurrences.filter { !handledOccKeys.contains($0.key) && schedules($0, payment) }.min {
        abs(daysBetween($0.day, payment.day)) < abs(daysBetween($1.day, payment.day))
      }
    }
    for entry in checkingEntries {
      guard let card = cards.moved[entry.tx.id] else { continue }
      let payment = CardCash.Payment(card: card, amount: -entry.tx.amount, day: entry.day)
      if let i = unreportedClears.firstIndex(where: { schedules($0, payment) }) {
        settle(unreportedClears.remove(at: i), with: entry)
      } else if let occ = scheduled(payment) {
        settle(occ, with: entry)
      }
    }
    for payment in cards.onTheWay {
      if let occ = scheduled(payment) {
        handledOccKeys.insert(occ.key)
        if occ.inPeriod { recordBudgetCash(-payment.amount, for: occ, on: payment.day) }
        cardBills.append(
          ClearedCash(
            id: occ.key, date: payment.day, name: occ.schedule.rule.name, amount: -payment.amount))
      }
      events.append(
        CashEvent(
          date: today, name: "On its way to " + plan.shortCardName(payment.card),
          amount: -payment.amount, schedule: nil, origin: .paying(payment.card, payment.id)))
    }
    let accounted = handledOccKeys

    // Pass 5: Remaining unhandled CashSchedule occurrences.
    for occ in occurrences where !handledOccKeys.contains(occ.key) {
      if occ.day >= today {
        if occ.inPeriod {
          recordBudgetCash(occ.amount, for: occ)
        }
        events.append(
          CashEvent(
            date: occ.day, name: occ.schedule.rule.name, amount: occ.amount,
            schedule: occ.schedule.id, due: occ.original,
            origin: .schedule(occ.schedule.id, occ.original)))
      } else if !plan.feed.checkingLinked {
        if occ.day >= checkingDate {
          // Overdue manual occurrence: reserve overdue bills on today; exclude late income.
          overdue.append(
            Booking(
              id: occ.schedule.id, date: occ.day, name: occ.schedule.rule.name,
              amount: occ.amount, original: occ.original))
          if occ.amount < 0 {
            if occ.inPeriod { recordBudgetCash(occ.amount, for: occ) }
            events.append(
              CashEvent(
                date: today, name: "Overdue · " + occ.schedule.rule.name, amount: occ.amount,
                schedule: nil, origin: .overdue(occ.schedule.id, occ.original)))
          }
        } else if occ.inPeriod {
          // Pre-setup manual occurrence in the current period: affects period totals only.
          recordBudgetCash(occ.amount, for: occ)
        }
      } else if occ.inPeriod {
        // Bank-linked overdue occurrence (unmatched, uncleared, unskipped in current period):
        // unpaid past bills stay cash-reserved on today; missing overdue income never inflates allowance.
        overdue.append(
          Booking(
            id: occ.schedule.id, date: occ.day, name: occ.schedule.rule.name,
            amount: occ.amount, original: occ.original))
        if occ.amount < 0 {
          recordBudgetCash(occ.amount, for: occ)
          events.append(
            CashEvent(
              date: today, name: "Overdue · " + occ.schedule.rule.name, amount: occ.amount,
              schedule: nil, origin: .overdue(occ.schedule.id, occ.original)))
        }
      }
    }

    // Pass 6: Classify remaining unconsumed checking debits.
    // 6a: Payments to a card only move money (never spending).
    var paid = cards.paid
    func hold(_ entry: CheckingEntry) {
      guard entry.tx.pending && !holdsAreOut else { return }
      events.append(
        CashEvent(
          date: today, name: "Pending · " + entry.tx.title, amount: entry.tx.amount,
          schedule: nil, origin: .pending(entry.tx.id)))
    }
    for entry in checkingEntries where cards.moved[entry.tx.id] != nil {
      consumedTxIDs.insert(entry.tx.id)
      hold(entry)
    }

    // 6b: Match 1-to-1 against older paybacks, saved before they remembered their bank entry.
    var usedSettlementIDs = Set<UUID>()
    for entry in checkingEntries where !consumedTxIDs.contains(entry.tx.id) && entry.tx.amount < 0 {
      if let settlement = plan.oldPaybacks
        .filter({
          !usedSettlementIDs.contains($0.id) && $0.amount == entry.tx.amount
            && abs(daysBetween(entry.day, cal.startOfDay(for: $0.date))) <= 7
        })
        .min(by: {
          abs(daysBetween(entry.day, cal.startOfDay(for: $0.date)))
            < abs(daysBetween(entry.day, cal.startOfDay(for: $1.date)))
        })
      {
        usedSettlementIDs.insert(settlement.id)
        paid[settlement.id] = entry.tx.id
        consumedTxIDs.insert(entry.tx.id)
        if entry.tx.pending && !holdsAreOut {
          events.append(
            CashEvent(
              date: today, name: "Pending · " + entry.tx.title, amount: entry.tx.amount,
              schedule: nil, origin: .pending(entry.tx.id)))
        }
      }
    }

    // Now that recorded card payments and paybacks have theirs, an entry for the same
    // amount can be a payment you cleared, posted late under another name.
    for occ in claim(unreportedClears, named: false, late: true) where occ.inPeriod {
      recordBudgetCash(cashHistoryByID[occ.key]?.amount ?? occ.amount, for: occ)
    }

    // 6c: Explicitly flagged payment/transfer checking debits (tx.payment == true).
    for entry in checkingEntries
    where !consumedTxIDs.contains(entry.tx.id) && entry.tx.amount < 0 && entry.tx.payment {
      consumedTxIDs.insert(entry.tx.id)
      hold(entry)
    }

    // 6d: Cancel exact same-merchant posted checking debit/refund pairs in the current period.
    let unconsumedCredits = checkingEntries.filter {
      !consumedTxIDs.contains($0.tx.id) && !$0.tx.pending && !$0.tx.payment && $0.tx.amount > 0
        && $0.day >= periodStart && $0.day <= periodEnd
    }
    var refunded = Set<UUID>()
    for credit in unconsumedCredits {
      if let debit =
        checkingEntries
        .filter({
          !consumedTxIDs.contains($0.tx.id) && !$0.tx.pending && !$0.tx.payment
            && $0.tx.amount == -credit.tx.amount
            && $0.day >= periodStart && $0.day <= periodEnd
            && $0.day <= credit.day
            && matchesRawName(credit.name, $0.name)
        })
        .min(by: { daysBetween($0.day, credit.day) < daysBetween($1.day, credit.day) })
      {
        consumedTxIDs.insert(debit.tx.id)
        consumedTxIDs.insert(credit.tx.id)
      } else if let purchase = plan.periodCharges.compactMap({ charge -> (id: UUID, day: Date)? in
        // The debit can already belong to a purchase entered here. The refund cancels
        // one that counts in this period, unless someone recorded the refund too.
        guard !refunded.contains(charge.id), let row = plan.bankEntry(for: charge),
          !row.pending, row.amount == -credit.tx.amount, !plan.hasRefund(charge)
        else { return nil }
        let day = cal.startOfDay(for: row.date)
        guard day <= credit.day, matchesRawName(credit.name, CheckingName(row))
        else { return nil }
        return (charge.id, day)
      }).max(by: { $0.day < $1.day }) {
        refunded.insert(purchase.id)
        consumedTxIDs.insert(credit.tx.id)
      }
    }

    // 6e: Remaining unconsumed checking debits are other checking spending, or money moved.
    let moved = MovedMoney(plan.feed)
    var checkingSpentTodayAlreadyInStart = 0
    var checkingSpentTodayPending = 0
    for entry in checkingEntries where !consumedTxIDs.contains(entry.tx.id) && entry.tx.amount < 0 {
      if entry.day >= periodStart && entry.day <= periodEnd {
        if moved.includes(entry.tx) {
          recordBudgetCash(entry, in: .transfers)
        } else {
          recordBudgetCash(entry, in: .spending)
          if entry.day == today {
            if !entry.tx.pending || holdsAreOut {
              checkingSpentTodayAlreadyInStart -= entry.tx.amount
            } else {
              checkingSpentTodayPending -= entry.tx.amount
            }
          }
        }
      }
      hold(entry)
    }
    let checkingSpentToday = checkingSpentTodayAlreadyInStart + checkingSpentTodayPending

    // 6f: Deposits nobody scheduled are yours to spend once they post. Money from your own
    // savings, or borrowed, isn't new, so it's listed and left out.
    for entry in checkingEntries
    where !consumedTxIDs.contains(entry.tx.id) && entry.tx.amount > 0
      && entry.day >= periodStart && entry.day <= periodEnd
    {
      // Pay that came at an odd time would count twice, once here and once when it's due.
      let expected = occurrences.contains {
        $0.inPeriod && $0.amount > 0 && !handledOccKeys.contains($0.key)
          && matchesScheduleName(entry.name, $0.name)
      }
      let reason =
        moved.includes(entry.tx)
        ? "Moved from another account"
        : entry.tx.pending ? "Not final yet" : expected ? "Could be pay you still expect" : nil
      count(
        reason == nil ? .otherIncome : .leftOut, entry.day, entry.tx.title, entry.tx.amount,
        .bank(entry.tx.id), note: reason)
    }

    // Emit estimated card payments. What falls after the window only shows in the ledger.
    let forecasts = CardForecast.all(plan, early: cards.early)
    let reach = max(horizonEnd, lookAhead ?? horizonEnd)
    var laterPayments = [CashEvent]()
    for card in plan.cards {
      for due in forecasts[card]?.dues(through: reach) ?? [] {
        let event = CashEvent(
          date: due.date, name: plan.cardName(card) + " · estimated payment", amount: -due.amount,
          schedule: nil, origin: .card(card), note: due.note)
        if due.date <= horizonEnd { events.append(event) } else { laterPayments.append(event) }
      }
    }

    // Emit what is open with each person. Late money coming in stays out until it
    // arrives, but anything you owe is held back from today.
    func tabEvents(_ plan: Plan) -> [CashEvent] {
      plan.receivables.compactMap { bill in
        guard bill.date >= today || bill.amount < 0 else { return nil }
        return CashEvent(
          date: max(today, cal.startOfDay(for: bill.date)), name: bill.name, amount: bill.amount,
          schedule: nil, origin: .share(bill.member))
      }
    }
    let openTabs = tabEvents(plan)
    events += openTabs.filter { $0.date <= horizonEnd }
    let later =
      laterOccurrences.filter { !plan.cleared.contains($0.key) }.map {
        CashEvent(
          date: $0.day, name: $0.schedule.rule.name, amount: $0.amount, schedule: $0.schedule.id,
          due: $0.original, origin: .schedule($0.schedule.id, $0.original))
      } + openTabs.filter { $0.date > horizonEnd } + laterPayments

    // Emit unmatched planned purchases (Plan.bookings) when period has not ended.
    let bookings = plan.bookings
    for booking in bookings {
      count(
        .planned, booking.date, booking.name, -booking.amount, .planned(booking.id, booking.key))
    }
    if periodEnd >= today {
      for booking in bookings where booking.amount != 0 {
        let day = max(today, cal.startOfDay(for: booking.date))
        guard day <= horizonEnd else { continue }
        events.append(
          CashEvent(
            date: day, name: booking.name, amount: -booking.amount, schedule: nil,
            origin: .planned(booking.id, booking.key)))
      }
    }

    // Personal card spending in the current period, and discretionary card spending today.
    // Your share of a bill someone else paid is spending too. Paying them back is not.
    let periodCharges = plan.periodCharges.filter { !refunded.contains($0.id) }
    let periodExpenses = plan.periodExpenses
    for charge in periodCharges {
      count(
        .spending, charge.purchaseDate, charge.name, -charge.mine, .purchase(charge.id),
        note: plan.shortCardName(charge.card))
    }
    for expense in periodExpenses {
      count(
        .spending, expense.date, expense.name, -expense.mine, .share(expense.payer),
        note: "\(plan.memberName(expense.payer)) paid")
    }
    let chargesByID = Dictionary(
      plan.charges.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

    var cardSpentToday = 0
    var debitSpentToday = 0
    var cardSpentTodayInPayoff = [Card: Int]()
    for charge in periodCharges where cal.startOfDay(for: charge.purchaseDate) == today {
      // Matched planned purchases release a reserve instead of consuming today's allowance.
      if charge.match != nil { continue }
      if let originalID = charge.reversalOf {
        guard let original = chargesByID[originalID],
          cal.startOfDay(for: original.purchaseDate) == today,
          original.match == nil
        else { continue }
      }
      cardSpentToday += charge.mine
      if charge.card == .checking { debitSpentToday += charge.mine }
      if charge.card.isCredit && !plan.manualSchedules.contains(charge.card) {
        let inBalance =
          plan.cardBalances[charge.card] == nil || charge.pending || charge.source != nil
        if inBalance {
          cardSpentTodayInPayoff[charge.card, default: 0] += charge.mine
        }
      }
    }

    let tabSpentToday = periodExpenses.filter { cal.startOfDay(for: $0.date) == today }
      .reduce(0) { $0 + $1.mine }

    let income = sum(.income)
    let otherIncome = sum(.otherIncome)
    let bills = -sum(.bills)
    let spending = -sum(.spending)
    let transfers = -sum(.transfers)
    let planned = -sum(.planned)
    let remaining = income + otherIncome - bills - planned - spending - transfers
    let spentToday = checkingSpentToday + cardSpentToday + tabSpentToday

    // Build daily timeline for today ... horizonEnd.
    let horizonCount = max(0, daysBetween(today, horizonEnd)) + 1
    let timeline = (0..<horizonCount).map { today.plus($0) }
    let base = buildBaseBalances(
      timeline: timeline, startingChecking: startingChecking, events: events)

    // Determine active allowance days in the current period.
    let requestedStart = cal.startOfDay(for: plan.allowanceStart)
    let effectiveStart = max(
      periodStart, max(today, max(requestedStart, plan.excludeToday ? today.plus(1) : today)))
    let activeDays: [Date]
    if effectiveStart <= periodEnd {
      let span = max(0, daysBetween(effectiveStart, periodEnd)) + 1
      activeDays = (0..<span).map { effectiveStart.plus($0) }
    } else {
      activeDays = []
    }

    let finalPass: PassResult
    var todayBefore: Int?
    if spentToday > 0 && activeDays.first == today {
      // Compute what today's plan looked like before today's discretionary purchases.
      var beforeBase = base
      let checkingRestore =
        checkingSpentTodayAlreadyInStart + checkingSpentTodayPending + debitSpentToday
      if checkingRestore != 0 {
        for i in beforeBase.indices { beforeBase[i] += checkingRestore }
      }
      for (card, mineToday) in cardSpentTodayInPayoff where mineToday != 0 {
        guard let forecast = forecasts[card] else { continue }
        func shift(_ dues: [CardForecast.Due], _ sign: Int) {
          for due in dues {
            for i in max(0, daysBetween(today, due.date))..<beforeBase.count {
              beforeBase[i] += sign * due.amount
            }
          }
        }
        shift(forecast.dues(through: horizonEnd), 1)
        shift(forecast.dues(through: horizonEnd, without: mineToday), -1)
      }

      if tabSpentToday != 0 {
        // Today's share may cancel older shares, so compare the open tabs directly.
        var earlier = plan
        earlier.expenses.removeAll { cal.startOfDay(for: $0.date) == today }
        let now = buildBaseBalances(timeline: timeline, startingChecking: 0, events: openTabs)
        let before = buildBaseBalances(
          timeline: timeline, startingChecking: 0, events: tabEvents(earlier))
        for i in beforeBase.indices { beforeBase[i] += before[i] - now[i] }
      }

      let beforePass = solve(
        timeline: timeline, base: beforeBase, activeDays: activeDays,
        weightBasisDays: activeDays, remaining: remaining + spentToday,
        minimumChecking: floor, weekendPercent: weekendPercent, today: today)
      todayBefore = beforePass.today

      if spentToday <= beforePass.today {
        var adjusted = beforePass.allocations
        if !adjusted.isEmpty {
          adjusted[0] = DailyStep(date: adjusted[0].date, amount: adjusted[0].amount - spentToday)
        }
        let adjustedProjected = projectBalances(
          timeline: timeline, base: base, allocations: adjusted)
        let preservesFloor = zip(beforePass.projected, adjustedProjected).allSatisfy {
          beforeBalance, afterBalance in
          beforeBalance < floor || afterBalance >= floor
        }
        if preservesFloor {
          let low = adjustedProjected.min() ?? startingChecking
          finalPass = PassResult(
            available: max(0, beforePass.available - spentToday),
            today: adjusted.first?.amount ?? 0,
            weekday: beforePass.weekday,
            weekend: beforePass.weekend,
            average: beforePass.average,
            limitingDate: beforePass.limitingDate,
            lowestBalance: low,
            projected: adjustedProjected,
            allocations: adjusted)
        } else {
          // Rare mixed card-credit + larger checking-debit case: fall back to exact solve.
          // Checking can't cover more today, so today's share is what was already spent.
          todayBefore = spentToday
          let restDays = Array(activeDays.dropFirst())
          finalPass = solve(
            timeline: timeline, base: base, activeDays: restDays,
            weightBasisDays: activeDays, remaining: remaining,
            minimumChecking: floor, weekendPercent: weekendPercent, today: today)
        }
      } else {
        // Today's purchases exhausted today's allowance; recalculate across remaining days while
        // keeping the period's weekday/weekend weight ratio so rates never jump upward.
        let restDays = Array(activeDays.dropFirst())
        finalPass = solve(
          timeline: timeline, base: base, activeDays: restDays,
          weightBasisDays: activeDays, remaining: remaining,
          minimumChecking: floor, weekendPercent: weekendPercent, today: today)
      }
    } else {
      finalPass = solve(
        timeline: timeline, base: base, activeDays: activeDays,
        weightBasisDays: activeDays, remaining: remaining,
        minimumChecking: floor, weekendPercent: weekendPercent, today: today)
    }

    let budget = AutomaticBudget(
      income: income,
      otherIncome: otherIncome,
      leftOut: sum(.leftOut),
      bills: bills,
      spending: spending,
      transfers: transfers,
      planned: planned,
      remaining: remaining,
      available: finalPass.available,
      today: finalPass.today,
      weekday: finalPass.weekday,
      weekend: finalPass.weekend,
      average: finalPass.average,
      limitingDate: finalPass.limitingDate,
      lowestBalance: finalPass.lowestBalance,
      todayLimit: todayBefore ?? finalPass.today,
      spentToday: spentToday)

    return Projection(
      budget: budget,
      today: today,
      horizonEnd: horizonEnd,
      startingChecking: startingChecking,
      events: events,
      allocations: finalPass.allocations,
      overdue: overdue.sorted { $0.date < $1.date },
      status: PaymentStatus(
        settled: accounted,
        overdue: Set(overdue.map { CashSchedule.key(scheduleID: $0.id, date: $0.due) }),
        matches: bankMatches, explained: consumedTxIDs),
      settled: settled,
      refunded: refunded,
      paid: paid,
      moved: Set(
        transferPairs.filter { !$0.out.pending && !$0.in.pending }
          .flatMap { [$0.out.id, $0.in.id] }),
      entries: checkingEntries,
      later: later,
      cards: cards,
      cardBills: cardBills,
      items: items)
  }

  private static func buildBaseBalances(
    timeline: [Date], startingChecking: Int, events: [CashEvent]
  ) -> [Int] {
    guard let firstDay = timeline.first else { return [startingChecking] }
    var deltas = Array(repeating: 0, count: timeline.count)
    for event in events {
      let index = daysBetween(firstDay, event.date)
      if index >= 0 && index < deltas.count {
        deltas[index] += event.amount
      }
    }
    var balance = startingChecking
    return deltas.map { delta in
      balance += delta
      return balance
    }
  }

  private static func projectBalances(
    timeline: [Date], base: [Int], allocations: [DailyStep]
  ) -> [Int] {
    guard let firstDay = timeline.first else { return base }
    var spend = Array(repeating: 0, count: timeline.count)
    for step in allocations {
      let index = daysBetween(firstDay, step.date)
      if index >= 0 && index < spend.count {
        spend[index] += step.amount
      }
    }
    var cumulative = 0
    return base.indices.map { i in
      cumulative += spend[i]
      return base[i] - cumulative
    }
  }

  private static func dayWeights(for days: [Date], weekendPercent: Int) -> (
    weekday: Int, weekend: Int
  ) {
    let weekdays = days.filter { !$0.weekend }.count
    let weekends = days.count - weekdays
    if weekdays > 0 && weekends > 0 {
      return (weekday: weekends * (100 - weekendPercent), weekend: weekdays * weekendPercent)
    } else if weekdays > 0 {
      return (weekday: 1, weekend: 0)
    } else if weekends > 0 {
      return (weekday: 0, weekend: 1)
    } else {
      return (weekday: 0, weekend: 0)
    }
  }

  private static func solve(
    timeline: [Date],
    base: [Int],
    activeDays: [Date],
    weightBasisDays: [Date],
    remaining: Int,
    minimumChecking: Int,
    weekendPercent: Int,
    today: Date
  ) -> PassResult {
    guard !activeDays.isEmpty, let firstDay = timeline.first else {
      let low = base.min() ?? 0
      return PassResult(
        available: 0, today: 0, weekday: 0, weekend: 0, average: 0,
        limitingDate: nil, lowestBalance: low, projected: base, allocations: [])
    }

    var pair = dayWeights(for: weightBasisDays, weekendPercent: weekendPercent)
    let activeWeekdays = activeDays.filter { !$0.weekend }.count
    let activeWeekends = activeDays.count - activeWeekdays
    var scale = activeWeekdays * pair.weekday + activeWeekends * pair.weekend
    if scale == 0 {
      pair = dayWeights(for: activeDays, weekendPercent: weekendPercent)
      scale = activeWeekdays * pair.weekday + activeWeekends * pair.weekend
    }
    guard scale > 0 else {
      let low = base.min() ?? 0
      return PassResult(
        available: 0, today: 0, weekday: 0, weekend: 0, average: 0,
        limitingDate: nil, lowestBalance: low, projected: base, allocations: [])
    }

    var dailyWeight = Array(repeating: 0, count: timeline.count)
    for day in activeDays {
      let index = daysBetween(firstDay, day)
      if index >= 0 && index < dailyWeight.count {
        dailyWeight[index] = day.weekend ? pair.weekend : pair.weekday
      }
    }

    var cumulative = 0
    var allowed = max(0, remaining)
    var limitingDate: Date? = nil
    var fractions = Array(repeating: 0, count: timeline.count)

    for i in timeline.indices {
      cumulative += dailyWeight[i]
      fractions[i] = cumulative
      let room = base[i] - minimumChecking
      let bound: Int
      if room < 0 {
        bound = 0
      } else if cumulative > 0 {
        bound = floorMulDiv(room, scale, cumulative)
      } else {
        bound = Int.max
      }
      if bound < allowed {
        allowed = bound
        limitingDate = timeline[i]
      }
    }

    var projected = Array(repeating: 0, count: timeline.count)
    var cumulativeSpent = Array(repeating: 0, count: timeline.count)
    for i in timeline.indices {
      let spent = roundMulDiv(allowed, fractions[i], scale)
      cumulativeSpent[i] = spent
      projected[i] = base[i] - spent
    }

    var allocations = [DailyStep]()
    var todayAmount = 0
    for day in activeDays {
      let i = daysBetween(firstDay, day)
      guard i >= 0 && i < timeline.count else { continue }
      let spent = cumulativeSpent[i] - (i > 0 ? cumulativeSpent[i - 1] : 0)
      allocations.append(DailyStep(date: day, amount: spent))
      if day == today {
        todayAmount = spent
      }
    }

    let weekdayRate = activeWeekdays == 0 ? 0 : roundMulDiv(allowed, pair.weekday, scale)
    let weekendRate = activeWeekends == 0 ? 0 : roundMulDiv(allowed, pair.weekend * 2, scale)
    let averageRate = roundMulDiv(allowed, 1, activeDays.count)
    let low = projected.min() ?? 0

    return PassResult(
      available: allowed,
      today: todayAmount,
      weekday: weekdayRate,
      weekend: weekendRate,
      average: averageRate,
      limitingDate: limitingDate,
      lowestBalance: low,
      projected: projected,
      allocations: allocations)
  }
}

// MARK: - Reconciliation & Integer Math Helpers

extension AutomaticBudget {
  // Both are the start of a day. Daylight saving moves one by an hour at most, so
  // rounding is exact, and far quicker than the calendar over years of history.
  private static func daysBetween(_ from: Date, _ to: Date) -> Int {
    Int((to.timeIntervalSince(from) / 86400).rounded())
  }

  private static func upcomingTolerance(for frequency: Frequency) -> Int {
    switch frequency {
    case .once: 0
    case .weekly: 2
    case .biweekly, .twice: 3
    case .monthly, .four, .five, .quarterly, .semiannual, .yearly: 4
    }
  }

  private static func pastMatchMaxGap(for frequency: Frequency) -> Int {
    switch frequency {
    case .weekly: 3
    case .biweekly, .twice: 6
    case .four: 13
    case .once, .monthly, .five, .quarterly, .semiannual, .yearly: 14
    }
  }

  private static func priorTolerance(for frequency: Frequency) -> Int {
    switch frequency {
    case .once: 0
    case .weekly: 3
    case .biweekly, .twice: 5
    case .four: 13
    case .monthly, .five, .quarterly, .semiannual, .yearly: 14
    }
  }

  private static func cleanName(_ raw: String) -> String {
    raw.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
  }

  private static func matchesRawName(_ lhs: CheckingName, _ rhs: CheckingName) -> Bool {
    guard !lhs.raw.isEmpty && !rhs.raw.isEmpty else { return false }
    if lhs.raw == rhs.raw { return true }
    return min(lhs.raw.count, rhs.raw.count) >= 4
      && (lhs.raw.contains(rhs.raw) || rhs.raw.contains(lhs.raw))
  }

  private static func matchesScheduleName(_ entry: CheckingName, _ schedule: CheckingName) -> Bool {
    if let merchant = schedule.merchant, !merchant.isEmpty {
      if merchant == entry.merchant { return true }
      // The bank names both, so one word in common isn't enough. "Apple" isn't "Apple Cash".
      if entry.hasPayee {
        return entry.title == schedule.raw
          || (entry.normalized != nil && entry.normalized == schedule.normalized)
      }
    }
    if matchesRawName(entry, schedule) { return true }
    // A name typed here follows what people read, not the bank's text.
    if let title = entry.title, !schedule.raw.isEmpty,
      title == schedule.raw
        || (min(title.count, schedule.raw.count) >= 4
          && (title.contains(schedule.raw) || schedule.raw.contains(title)))
    {
      return true
    }
    guard let a = entry.normalized, let b = schedule.normalized else { return false }
    return a == b
  }

  // One payee can have two planned payments, such as a loan and a card at the same bank. An
  // entry for exactly the other one's amount, or nowhere near this one, isn't this payment.
  private static func pays(_ entry: CheckingEntry, _ name: CheckingName, _ amount: Int) -> Bool {
    guard matchesScheduleName(entry.name, name) else { return false }
    guard name.merchant != nil, entry.tx.amount != amount else { return true }
    return !name.others.contains(entry.tx.amount) && isSimilar(entry.tx.amount, amount)
  }

  private static func otherAmounts(in plan: Plan) -> [UUID: Set<Int>] {
    let payees = Dictionary(
      grouping: plan.schedules.filter { $0.rule.active && $0.rule.merchant != nil },
      by: \.rule.merchant
    ).values.filter { $0.count > 1 }
    guard !payees.isEmpty else { return [:] }
    // Parts of one series aren't two payments.
    let earlier = Dictionary(
      plan.schedules.compactMap { part in part.continues.map { (part.id, $0) } },
      uniquingKeysWith: { first, _ in first })
    func origin(_ id: UUID) -> UUID {
      var id = id
      for _ in plan.schedules { id = earlier[id] ?? id }
      return id
    }
    var result = [UUID: Set<Int>]()
    for payee in payees {
      let series = payee.map { (id: $0.id, origin: origin($0.id), amount: $0.rule.amount) }
      for one in series {
        result[one.id] = Set(series.filter { $0.origin != one.origin }.map(\.amount))
      }
    }
    return result
  }

  private static func looksLikeRefund(_ name: String) -> Bool {
    let words = cleanName(name).split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }
    let tokens = Set(words.map(String.init))
    return !tokens.isDisjoint(with: [
      "refund", "refunded", "return", "returned", "reversal", "rebate",
    ])
  }

  private static func looksLikeTransfer(_ name: String) -> Bool {
    let words = cleanName(name).split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }
    let tokens = Set(words.map(String.init))
    if !tokens.isDisjoint(with: ["transfer", "xfer", "sweep"]) { return true }
    let text = " " + words.joined(separator: " ") + " "
    return [" from savings ", " from saving ", " from checking ", " internal transfer "]
      .contains { text.contains($0) }
  }

  // Entries from an account that no longer feeds checking. After you connect the same
  // account again the bank can list its history a second time under a new number. A hold
  // there will never settle.
  private static func replacedEntries(in plan: Plan) -> Set<String> {
    guard plan.feed.checkingLinked else { return [] }
    let pool = plan.feed.checkingPool
    func key(_ row: BankTransaction) -> String {
      "\(row.amount)|\(cal.startOfDay(for: row.date).timeIntervalSinceReferenceDate)|\(row.name.lowercased())"
    }
    let rows = plan.feed.records.values.filter { $0.status == .checking }
    let old = rows.filter { !pool.contains($0.transaction.account) }
    guard !old.isEmpty else { return [] }
    var current = [String: Int]()
    for record in rows where pool.contains(record.transaction.account) {
      current[key(record.transaction), default: 0] += 1
    }
    var replaced = Set<String>()
    for record in old {
      let row = record.transaction
      if row.pending {
        replaced.insert(record.id)
      } else if let left = current[key(row)], left > 0 {
        current[key(row)] = left - 1
        replaced.insert(record.id)
      }
    }
    return replaced
  }

  private static func bestCheckingMatch(
    for scheduleName: CheckingName,
    signedAmount: Int,
    near targetDay: Date,
    maxGapDays: Int,
    requireNameMatch: Bool,
    allowSameDayAmount: Bool = false,
    allowCloseAmountDays: Int? = nil,
    pending: Bool,
    minDay: Date? = nil,
    maxDay: Date? = nil,
    in entries: [CheckingEntry],
    excluding consumed: Set<String>
  ) -> CheckingEntry? {
    var best: (entry: CheckingEntry, rank: Int, gap: Int, diff: Int)?
    for entry in entries where !consumed.contains(entry.tx.id) && entry.tx.pending == pending {
      guard entry.tx.amount.signum() == signedAmount.signum() else { continue }
      if let minDay, entry.day < minDay { continue }
      if let maxDay, entry.day > maxDay { continue }
      let gap = abs(daysBetween(entry.day, targetDay))
      guard gap <= maxGapDays else { continue }
      let nameOK = pays(entry, scheduleName, signedAmount)
      let exactAmount = entry.tx.amount == signedAmount
      let closeAmountOK =
        exactAmount && !entry.isTransfer
        && ((allowSameDayAmount && gap == 0) || (allowCloseAmountDays.map { gap <= $0 } ?? false))
      let valid: Bool
      if entry.tx.payment {
        valid = nameOK
      } else if requireNameMatch {
        valid = nameOK || closeAmountOK
      } else {
        valid = nameOK || exactAmount
      }
      guard valid else { continue }
      let rank = (nameOK && exactAmount) ? 0 : (nameOK ? 1 : 2)
      let diff = abs(entry.tx.amount - signedAmount)
      if let current = best {
        let better =
          rank != current.rank
          ? rank < current.rank
          : gap != current.gap
            ? gap < current.gap
            : diff != current.diff
              ? diff < current.diff
              : entry.tx.id < current.entry.tx.id
        if better { best = (entry, rank, gap, diff) }
      } else {
        best = (entry, rank, gap, diff)
      }
    }
    return best?.entry
  }

  // Overflow-free floor(a * b / c) for non-negative a, b and positive c.
  private static func floorMulDiv(_ a: Int, _ b: Int, _ c: Int) -> Int {
    guard a > 0 && b > 0 else { return 0 }
    let ua = UInt(a)
    let ub = UInt(b)
    let uc = UInt(c)
    let product = ua.multipliedFullWidth(by: ub)
    guard product.high < uc else { return Int.max }
    let q = uc.dividingFullWidth(product).quotient
    return q >= UInt(Int.max) ? Int.max : Int(q)
  }

  // Overflow-free half-up round(a * b / c) for non-negative a, b and positive c.
  private static func roundMulDiv(_ a: Int, _ b: Int, _ c: Int) -> Int {
    guard a > 0 && b > 0 else { return 0 }
    let ua = UInt(a)
    let ub = UInt(b)
    let uc = UInt(c)
    let product = ua.multipliedFullWidth(by: ub)
    guard product.high < uc else { return Int.max }
    let result = uc.dividingFullWidth(product)
    var q = result.quotient
    if result.remainder >= uc - result.remainder, q < UInt(Int.max) {
      q += 1
    }
    return q >= UInt(Int.max) ? Int.max : Int(q)
  }
}
