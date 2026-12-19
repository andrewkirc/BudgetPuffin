import Combine
import Foundation

@MainActor
final class AppStore: ObservableObject {
  // MARK: - Core Financial State

  @Published var plan = Plan()
  @Published var finances = Finances()
  @Published var ledgers = Ledger.samples()

  // MARK: - Workspace Selection & Preferences

  @Published var selectedOwner: Int? = nil
  @Published var secondHome = false
  @Published var selectedLedgerID: UUID? = nil
  @Published var selectedSection: AppSection? = .today
  @Published var activeTab: Int = 0
  @Published var planSubSection: AppSection? = nil
  @Published var activeSheet: SheetDestination? = nil
  @Published var appearance: AppearanceChoice = .system
  @Published var excludeToday: Bool = true
  @Published var todaySpentCents: Int = 0

  // MARK: - Simulated Bank Sync & Household Sync

  @Published var connections: [BankConnection] = BankConnection.defaults
  @Published var simpleFINConnected: Bool = true
  @Published var simpleFINSetupToken: String = ""
  @Published var householdSyncEnabled: Bool = true
  @Published var memberMeta: [Int: MemberProfileMeta] = AppStore.defaultMemberMeta
  @Published var uncertainMatches: [UncertainMatch] = UncertainMatch.defaults
  @Published var suggestions: [RecurringSuggestion] = RecurringSuggestion.defaults
  @Published var syncLogs: [SyncLogEntry] = AppStore.defaultSyncLogs

  // MARK: - Checking Overrides & Settlements

  @Published var cashOverrides = CashScheduleOverrides()
  @Published var settlements: [SettlementRecord] = []
  @Published var carryoverDecember: Bool = false
  @Published var chargeSettlementDates: [UUID: Date] = [:]

  // MARK: - Feedback, Guided Scenarios & Delight

  @Published var notice: String = ""
  @Published var noticeKind: NoticeKind = .info
  @Published var focusLow: Bool = false
  @Published var activeTour: Int = 0
  @Published var tourStage: Int = 0
  @Published var seenTransactionIDs: Set<String> = []
  @Published var lastCelebrationID = UUID()

  static var defaultMemberMeta: [Int: MemberProfileMeta] {
    [
      0: MemberProfileMeta.defaultMeta(for: 0),
      1: MemberProfileMeta.defaultMeta(for: 1),
    ]
  }

  static var defaultSyncLogs: [SyncLogEntry] {
    [
      SyncLogEntry(
        timestamp: snapshot,
        source: .simpleFIN,
        title: "Dec 18 snapshot loaded",
        detail: "Simulated SimpleFIN balances synced for Checking, Marriott AMEX, Chase, and Other Amex."
      ),
      SyncLogEntry(
        timestamp: snapshot,
        source: .appleCardImport,
        title: "Apple Card import ready",
        detail: "Import-only account. Use Sample Import or CSV/OFX import to add new charges."
      ),
      SyncLogEntry(
        timestamp: snapshot,
        source: .simpleFIN,
        title: "Capital One needs reconnect",
        detail: "Simulated consent renewal required. Pending holds are unavailable from this issuer."
      ),
    ]
  }

  init() {}

  // MARK: - Allowance Calculations

  var effectiveDays: [Date] {
    excludeToday ? plan.days : [snapshot] + plan.days
  }

  var effectiveDaysCount: Int {
    effectiveDays.count
  }

  var effectiveWeekdaysCount: Int {
    excludeToday ? plan.weekdays : effectiveDays.filter { !$0.weekend }.count
  }

  var effectiveWeekendsCount: Int {
    effectiveDaysCount - effectiveWeekdaysCount
  }

  var weekdayAllowance: Int {
    if excludeToday { return plan.weekday }
    let available = max(0, plan.remaining)
    let weekdays = effectiveWeekdaysCount
    guard weekdays > 0 else { return 0 }
    let weekends = effectiveWeekendsCount
    let weekendPool = weekends == 0 ? 0 : share(available, plan.weekendPercent)
    return Int((Double(available - weekendPool) / Double(weekdays)).rounded())
  }

  var weekendAllowance: Int {
    if excludeToday { return plan.weekend }
    let available = max(0, plan.remaining)
    let weekends = effectiveWeekendsCount
    guard weekends > 0 else { return 0 }
    let weekdays = effectiveWeekdaysCount
    let weekendPool = weekdays == 0 ? available : share(available, plan.weekendPercent)
    return Int((Double(weekendPool) * 2 / Double(weekends)).rounded())
  }

  var dailyAverage: Int {
    if excludeToday { return plan.average }
    let available = max(0, plan.remaining)
    return Int((Double(available) / Double(max(1, effectiveDaysCount))).rounded())
  }

  var todayTarget: Int {
    snapshot.weekend ? Int((Double(weekendAllowance) / 2.0).rounded()) : weekdayAllowance
  }

  var todayAllowance: Int {
    todayTarget - todaySpentCents
  }

  func addTodaySpend(_ cents: Int) {
    guard cents != 0 else { return }
    todaySpentCents = max(0, todaySpentCents + cents)
    setNotice("Updated today's spend to \(todaySpentCents.usd).", kind: .info)
  }

  func clearTodaySpend() {
    todaySpentCents = 0
    setNotice("Cleared today's tracked spend.", kind: .info)
  }

  // MARK: - Cash Flow & Shortfall Diagnostics

  var enhancedFlows: [EnhancedFlow] {
    cashOverrides.buildFlows(from: plan)
  }

  var enhancedDaily: [EnhancedFlow] {
    cashOverrides.buildDaily(from: enhancedFlows)
  }

  var shortfallDiagnostic: ShortfallDiagnostic {
    let flows = enhancedFlows
    let daily = cashOverrides.buildDaily(from: flows)
    let fallback = EnhancedFlow(
      id: "opening-fallback",
      flowKey: "opening-fallback",
      date: snapshot,
      name: "Opening checking",
      amount: plan.checking,
      effectiveAmount: plan.checking,
      balance: plan.checking,
      category: .savings,
      state: .cleared,
      included: true,
      vital: true,
      isCustom: false,
      customItemID: nil,
      baseAmount: plan.checking
    )
    let lowest = daily.min(by: { $0.balance < $1.balance }) ?? fallback
    let firstNeg = daily.first(where: { $0.balance < 0 })
    let ending = daily.last?.balance ?? plan.checking

    let causing: EnhancedFlow?
    if let negDay = firstNeg {
      // Exact outflow on or leading up to the first negative close that tripped checking below $0.
      causing =
        flows.first(where: {
          $0.date == negDay.date && $0.included && $0.effectiveAmount < 0 && $0.balance < 0
        })
        ?? flows.filter({ $0.date == negDay.date && $0.included && $0.effectiveAmount < 0 })
          .min(by: { $0.effectiveAmount < $1.effectiveAmount })
        ?? flows.first(where: { $0.included && $0.balance < 0 })
    } else {
      causing = nil
    }

    return ShortfallDiagnostic(
      firstNegative: firstNeg,
      lowestPoint: lowest,
      endingBalance: ending,
      causingEntry: causing,
      positiveSpendingDespiteShortfall: plan.remaining > 0 && lowest.balance < 0
    )
  }

  func toggleFlowIncluded(key: String) {
    if cashOverrides.excludedKeys.contains(key) {
      cashOverrides.excludedKeys.remove(key)
      setNotice("Included cash flow item in checking forecast.", kind: .info)
    } else {
      cashOverrides.excludedKeys.insert(key)
      setNotice("Excluded cash flow item from checking forecast.", kind: .info)
    }
  }

  func cycleFlowState(key: String) {
    let current =
      cashOverrides.stateOverrides[key]
      ?? (cashOverrides.clearedKeys.contains(key) ? .cleared : .included)
    setFlowState(key: key, state: current.next())
  }

  func setFlowState(key: String, state: CashEntryState) {
    cashOverrides.stateOverrides[key] = state
    if state == .cleared {
      cashOverrides.clearedKeys.insert(key)
    } else {
      cashOverrides.clearedKeys.remove(key)
    }
    setNotice("Marked cash entry as \(state.rawValue.lowercased()).", kind: .info)
  }

  func setFlowAmountOverride(key: String, amount: Int?) {
    if let amount {
      cashOverrides.amountOverrides[key] = amount
      setNotice("Updated scheduled cash amount to \(amount.usd).", kind: .info)
    } else {
      cashOverrides.amountOverrides.removeValue(forKey: key)
      setNotice("Restored default scheduled cash amount.", kind: .info)
    }
  }

  func addCustomCashItem(
    name: String,
    amount: Int,
    date: Date,
    frequency: Frequency = .once,
    category: CashCategory = .bill,
    vital: Bool = false,
    state: CashEntryState = .included
  ) {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, amount != 0 else { return }
    let item = CashScheduleItem(
      name: trimmed,
      amount: amount,
      date: date,
      frequency: frequency,
      category: category,
      vital: vital,
      state: state,
      active: true,
      isCustom: true
    )
    cashOverrides.customItems.append(item)
    setNotice("Added \(trimmed) (\(amount.usd)) to checking schedule.", kind: .success)
  }

  func removeCustomCashItem(id: UUID) {
    guard let idx = cashOverrides.customItems.firstIndex(where: { $0.id == id }) else { return }
    let removed = cashOverrides.customItems.remove(at: idx)
    setNotice("Removed \(removed.name) from checking schedule.", kind: .info)
  }

  func updateCustomCashItem(_ item: CashScheduleItem) {
    guard let idx = cashOverrides.customItems.firstIndex(where: { $0.id == item.id }) else {
      return
    }
    cashOverrides.customItems[idx] = item
    setNotice("Updated \(item.name) in checking schedule.", kind: .info)
  }

  func modelCoverShortfall() {
    let needed = shortfallDiagnostic.shortfallAmount
    guard needed > 0 else {
      setNotice("Checking already stays above $0 through \(plan.end.brief).", kind: .success)
      return
    }
    plan.buffer += needed
    triggerCelebration()
    setNotice(
      "Modeled \(needed.usd) extra transfer from savings — checking now stays positive.",
      kind: .success
    )
  }

  func clearExtraTransfer() {
    plan.buffer = 0
    setNotice("Cleared modeled savings transfer.", kind: .info)
  }

  // MARK: - Bank Sync & Card Activity Actions

  var unresolvedMatchesCount: Int {
    uncertainMatches.filter { !$0.resolved }.count
  }

  var pendingSuggestionsCount: Int {
    suggestions.filter(\.isPending).count
  }

  var needsReconnectCount: Int {
    connections.filter { $0.health == .needsReconnect }.count
  }

  var pendingChargesCount: Int {
    plan.charges.filter(\.pending).count
  }

  var attentionCount: Int {
    unresolvedMatchesCount + needsReconnectCount
  }

  func runNextSyncStep() {
    let previousPhase = plan.phase
    let message = plan.sync()

    for idx in connections.indices where connections[idx].source == .simpleFIN
      && connections[idx].health == .connected
    {
      connections[idx].lastUpdatedMinutesAgo = 0
    }

    let logTitle: String
    switch previousPhase {
    case 0: logTitle = "Pending hold imported"
    case 1: logTitle = "Charge posted with tip"
    case 2: logTitle = "Reserve matched & released"
    default: logTitle = "Feed replayed (idempotent)"
    }
    appendLog(source: .simpleFIN, title: logTitle, detail: message)

    if previousPhase == 2 {
      triggerCelebration()
      setNotice(message, kind: .success)
    } else if previousPhase >= 3 {
      setNotice(message, kind: .info)
    } else {
      setNotice(message, kind: .info)
    }
  }

  func adjustPendingHold(chargeID: UUID, newAmount: Int) {
    guard let idx = plan.charges.firstIndex(where: { $0.id == chargeID }) else { return }
    let name = plan.charges[idx].name
    plan.charges[idx].amount = newAmount
    appendLog(
      source: .manual,
      title: "Pending hold adjusted",
      detail: "\(name) hold updated to \(newAmount.usd)."
    )
    setNotice("Adjusted \(name) hold to \(newAmount.usd).", kind: .info)
  }

  func dropPendingHold(chargeID: UUID) {
    guard let idx = plan.charges.firstIndex(where: { $0.id == chargeID }) else { return }
    let removed = plan.charges.remove(at: idx)
    let releaseNote = removed.match != nil ? " Matched reserve restored." : ""
    appendLog(
      source: .manual,
      title: "Pending hold dropped",
      detail: "Removed \(removed.name) (\(removed.amount.usd)) from \(removed.card.rawValue).\(releaseNote)"
    )
    setNotice("Dropped pending hold for \(removed.name).\(releaseNote)", kind: .info)
  }

  func simulateRefund(on card: Card, merchant: String, amount: Int) {
    let trimmed = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
    let label = trimmed.isEmpty ? "Merchant refund" : trimmed
    let refundCents = -abs(amount)
    guard refundCents < 0 else { return }
    let refund = plan.newCharge(on: card, name: label, amount: refundCents, pending: false)
    plan.charges.insert(refund, at: 0)
    appendLog(
      source: .simpleFIN,
      title: "Refund posted (simulated)",
      detail: "\(label) credited \(abs(refundCents).usd) to \(card.rawValue)."
    )
    triggerCelebration()
    setNotice("Simulated \(abs(refundCents).usd) refund from \(label) on \(card.rawValue).", kind: .success)
  }

  func addManualHold(on card: Card, merchant: String, amount: Int) {
    let trimmed = merchant.trimmingCharacters(in: .whitespacesAndNewlines)
    let label = trimmed.isEmpty ? "Pending hold" : trimmed
    let holdCents = abs(amount)
    guard holdCents > 0 else { return }
    let hold = plan.newCharge(on: card, name: label, amount: holdCents, pending: true)
    plan.charges.insert(hold, at: 0)
    appendLog(
      source: .manual,
      title: "Manual pending hold",
      detail: "Added \(label) (\(holdCents.usd)) pending on \(card.rawValue)."
    )
    setNotice("Added \(holdCents.usd) pending hold for \(label) on \(card.rawValue).", kind: .info)
  }

  func reconnectBank(connectionID: UUID) {
    guard let idx = connections.firstIndex(where: { $0.id == connectionID }) else { return }
    connections[idx].health = .connected
    connections[idx].lastUpdatedMinutesAgo = 0
    let conn = connections[idx]
    let caveat =
      conn.pendingCoverage == .unavailable
      ? " Pending holds remain unavailable from this issuer."
      : ""
    appendLog(
      source: conn.source,
      title: "\(conn.accountName) reconnected",
      detail: "Simulated consent refreshed for \(conn.institution).\(caveat)"
    )
    setNotice("Reconnected \(conn.accountName) (simulated).\(caveat)", kind: .success)
  }

  func completeSimpleFINOnboarding(token: String, selectedInstitutions: [String]) {
    let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
    simpleFINSetupToken = trimmed.isEmpty ? "sim-bridge-demo-token" : String(trimmed.prefix(48))
    simpleFINConnected = true

    let selectedSet = Set(selectedInstitutions.map { $0.lowercased() })
    for idx in connections.indices where connections[idx].source == .simpleFIN {
      if selectedSet.isEmpty
        || selectedSet.contains(connections[idx].institution.lowercased())
        || selectedSet.contains(connections[idx].accountName.lowercased())
      {
        connections[idx].health = .connected
        connections[idx].lastUpdatedMinutesAgo = 0
      }
    }

    let count = selectedSet.isEmpty ? connections.filter { $0.source == .simpleFIN }.count : selectedSet.count
    appendLog(
      source: .simpleFIN,
      title: "SimpleFIN Bridge configured (simulated)",
      detail: "Connected \(count) simulated institution feed(s). No real credentials stored."
    )
    triggerCelebration()
    setNotice("Simulated SimpleFIN Bridge connected (\(count) feeds active).", kind: .success)
  }

  func importAppleCardSample() {
    let sampleTransactions: [(txID: String, merchant: String, amount: Int)] = [
      ("apple-sim-2026-12-18-coffee", "Blue Bottle Coffee", 675),
      ("apple-sim-2026-12-18-transit", "Metro Transit Pass", 3300),
    ]

    var added = 0
    var skipped = 0
    for tx in sampleTransactions {
      if seenTransactionIDs.contains(tx.txID) {
        skipped += 1
        continue
      }
      seenTransactionIDs.insert(tx.txID)
      let charge = plan.newCharge(on: .apple, name: tx.merchant, amount: tx.amount, pending: false)
      plan.charges.insert(charge, at: 0)
      added += 1
    }

    if let idx = connections.firstIndex(where: { $0.card == .apple }) {
      connections[idx].lastUpdatedMinutesAgo = 0
      connections[idx].health = .connected
    }

    if added > 0 {
      appendLog(
        source: .appleCardImport,
        title: "Apple Card sample imported",
        detail: "Imported \(added) simulated charge(s) (\(skipped) duplicates skipped)."
      )
      setNotice("Imported \(added) simulated Apple Card charges.", kind: .success)
    } else {
      appendLog(
        source: .appleCardImport,
        title: "Apple Card import deduplicated",
        detail: "Skipped \(skipped) already-imported transaction(s). Totals unchanged."
      )
      setNotice("Apple Card sample already imported — \(skipped) duplicates skipped.", kind: .info)
    }
  }

  func resolveUncertainMatch(matchID: UUID, asMatch: Bool?) {
    guard let idx = uncertainMatches.firstIndex(where: { $0.id == matchID }),
      !uncertainMatches[idx].resolved
    else { return }

    let item = uncertainMatches[idx]
    uncertainMatches[idx].resolved = true

    guard let asMatch else {
      uncertainMatches[idx].resolutionNote = "Dismissed"
      appendLog(
        source: .simpleFIN,
        title: "Review dismissed",
        detail: "Dismissed uncertain match for \(item.merchant) (\(item.amount.usd))."
      )
      setNotice("Dismissed \(item.merchant) from review queue.", kind: .info)
      return
    }

    if asMatch {
      let booking =
        plan.bookings.first(where: {
          $0.name == item.candidateRuleName && $0.date == item.candidateDate
        })
        ?? plan.bookings.first(where: { $0.name == item.candidateRuleName })
      let charge = plan.newCharge(
        on: item.card,
        name: item.merchant,
        amount: item.amount,
        pending: false,
        match: booking?.key
      )
      plan.charges.insert(charge, at: 0)
      uncertainMatches[idx].resolutionNote =
        booking != nil ? "Matched to \(item.candidateRuleName)" : "Imported (reserve already used)"
      let detail =
        booking != nil
        ? "Matched \(item.merchant) (\(item.amount.usd)) to \(item.candidateRuleName) (\(item.candidateAmount.usd) reserve released)."
        : "Imported \(item.merchant) (\(item.amount.usd)); reserve was already released."
      appendLog(source: .simpleFIN, title: "Uncertain match confirmed", detail: detail)
      if item.amount < item.candidateAmount && booking != nil {
        triggerCelebration()
        setNotice(detail, kind: .success)
      } else {
        setNotice(detail, kind: .info)
      }
    } else {
      let charge = plan.newCharge(
        on: item.card,
        name: item.merchant,
        amount: item.amount,
        pending: false,
        match: nil
      )
      plan.charges.insert(charge, at: 0)
      uncertainMatches[idx].resolutionNote = "Kept unplanned"
      let detail =
        "Imported \(item.merchant) (\(item.amount.usd)) as unplanned; kept \(item.candidateRuleName) reserve."
      appendLog(source: .simpleFIN, title: "Kept as unplanned charge", detail: detail)
      setNotice(detail, kind: .info)
    }
  }

  func dismissUncertainMatch(matchID: UUID) {
    resolveUncertainMatch(matchID: matchID, asMatch: nil)
  }

  func acceptSuggestion(suggestionID: UUID) {
    guard let idx = suggestions.firstIndex(where: { $0.id == suggestionID }),
      suggestions[idx].isPending
    else { return }
    let item = suggestions[idx]
    suggestions[idx].accepted = true

    if let existingName = item.existingRuleName,
      let ruleIndex = plan.rules.firstIndex(where: {
        $0.name.caseInsensitiveCompare(existingName) == .orderedSame
      })
    {
      let oldAmount = plan.rules[ruleIndex].amount
      plan.rules[ruleIndex].amount = item.amount
      plan.rules[ruleIndex].active = true
      setNotice(
        "Updated \(plan.rules[ruleIndex].name) from \(oldAmount.usd) to \(item.amount.usd) (no duplicate created).",
        kind: .success
      )
      return
    }

    if let dupIndex = plan.rules.firstIndex(where: {
      $0.name.caseInsensitiveCompare(item.name) == .orderedSame
    }) {
      plan.rules[dupIndex].amount = item.amount
      plan.rules[dupIndex].active = true
      setNotice("Updated existing \(item.name) rule to \(item.amount.usd).", kind: .success)
    } else {
      plan.rules.append(
        Rule(name: item.name, amount: item.amount, start: item.start, frequency: item.frequency)
      )
      setNotice("Added recurring plan for \(item.name) (\(item.amount.usd)).", kind: .success)
    }
  }

  func dismissSuggestion(suggestionID: UUID) {
    guard let idx = suggestions.firstIndex(where: { $0.id == suggestionID }) else { return }
    suggestions[idx].dismissed = true
    setNotice("Dismissed suggestion for \(suggestions[idx].name).", kind: .info)
  }

  // MARK: - Household & Partial Settlements

  var currentHouseholdPreset: HouseholdPreset {
    switch plan.members.count {
    case ...1: .solo
    case 2: .couple
    default: .family
    }
  }

  @discardableResult
  func applyHouseholdPreset(_ preset: HouseholdPreset) -> Bool {
    let target = preset.members
    let beforeIDs = plan.members.map(\.id)
    plan.setHousehold(target)

    if plan.members.map(\.id) != target.map(\.id) {
      setNotice(
        "Cannot remove a household member who is still assigned to an active charge.",
        kind: .warning
      )
      return false
    }

    if preset != .solo {
      if beforeIDs.count == 1 {
        plan.includeOpening = true
      }
      if preset == .couple && plan.cardSplits[.marriott] == nil {
        plan.cardSplits[.marriott] = Split(people: [0, 1])
      } else if preset == .family {
        plan.cardSplits[.marriott] = Split(people: [0, 1, 2])
      }
    } else {
      settlements.removeAll()
      carryoverDecember = false
    }

    reconcileHouseholdChanges()
    setNotice("Switched household to \(preset.rawValue) (\(preset.subtitle)).", kind: .success)
    return true
  }

  func reconcileHouseholdChanges() {
    let ids = plan.members.map(\.id)
    finances.reconcile(ids)
    if let owner = selectedOwner, !ids.contains(owner) {
      selectedOwner = nil
    }
    memberMeta = memberMeta.filter { ids.contains($0.key) }
    for id in ids where memberMeta[id] == nil {
      memberMeta[id] = MemberProfileMeta.defaultMeta(for: id)
    }
    for idx in connections.indices {
      if let card = connections[idx].card {
        connections[idx].isSharedWithHousehold = plan.cardSplits[card] != nil
      }
    }
  }

  func recordPartialSettlement(
    fromMemberId: Int,
    amount: Int,
    cycle: SettlementCycle,
    note: String = ""
  ) {
    guard amount > 0 else { return }
    let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
    let record = SettlementRecord(
      date: snapshot,
      fromMemberId: fromMemberId,
      amount: amount,
      cycle: cycle,
      note: trimmed.isEmpty ? "Partial reimbursement" : trimmed
    )
    settlements.insert(record, at: 0)
    let memberName = plan.members.first(where: { $0.id == fromMemberId })?.name ?? "Member"
    triggerCelebration()
    setNotice(
      "Recorded \(amount.usd) from \(memberName) toward \(cycle.rawValue).",
      kind: .success
    )
  }

  func removeSettlement(id: UUID) {
    guard let idx = settlements.firstIndex(where: { $0.id == id }) else { return }
    let removed = settlements.remove(at: idx)
    setNotice("Removed \(removed.amount.usd) settlement entry.", kind: .info)
  }

  private var decemberSettledCents: Int {
    guard !plan.received else { return 0 }
    return settlements.filter { $0.cycle == .december }.reduce(0) { $0 + $1.amount }
  }

  private var januarySettledCents: Int {
    settlements.filter { $0.cycle == .january }.reduce(0) { $0 + $1.amount }
  }

  private var futureSettledCents: Int {
    settlements.filter { $0.cycle == .future }.reduce(0) { $0 + $1.amount }
  }

  var effectiveDecemberDue: Int {
    let unpaid = max(0, plan.due - decemberSettledCents)
    return carryoverDecember ? 0 : unpaid
  }

  var effectiveJanuaryDue: Int {
    let carried = carryoverDecember ? max(0, plan.due - decemberSettledCents) : 0
    return max(0, plan.january + plan.split + carried - januarySettledCents)
  }

  var effectiveFutureDue: Int {
    max(0, plan.future - futureSettledCents)
  }

  var effectiveTotalTab: Int {
    effectiveDecemberDue + effectiveJanuaryDue + effectiveFutureDue
  }

  func effectiveMemberBalance(for memberId: Int) -> Int {
    let base = plan.balance(for: memberId)
    let paid = settlements
      .filter { $0.fromMemberId == memberId && !(plan.received && $0.cycle == .december) }
      .reduce(0) { $0 + $1.amount }
    return max(0, base - paid)
  }

  func settlementDueDate(for chargeID: UUID) -> Date {
    chargeSettlementDates[chargeID] ?? day(1, 21)
  }

  func setSettlementDueDate(_ date: Date, for chargeID: UUID) {
    chargeSettlementDates[chargeID] = date
    setNotice("Updated settlement due date to \(date.brief).", kind: .info)
  }

  // MARK: - Puffin Mood & Plain-English Insight

  var puffinMood: PuffinMood {
    if plan.remaining < 0 { return .overBudget }
    if plan.charges.contains(where: \.pending) { return .jugglingHold }
    if shortfallDiagnostic.hasShortfall { return .watchfulTide }
    if plan.phase >= 3 && unresolvedMatchesCount == 0 { return .underBudgetCatch }
    if unresolvedMatchesCount > 0 || needsReconnectCount > 0 { return .needsReview }
    if !plan.isSolo && effectiveTotalTab == 0 { return .settled }
    return .calmWaters
  }

  var puffinMessage: String {
    let diag = shortfallDiagnostic
    switch puffinMood {
    case .overBudget:
      return "You're \(abs(plan.remaining).usd) over your spending cap through \(plan.end.brief) — trim a planned item or raise the cap."
    case .jugglingHold:
      let pendingTotal = Card.allCases.map(plan.pending).reduce(0, +)
      return "Juggling \(pendingTotal.usd) in pending holds — your daily allowance already accounts for your share."
    case .watchfulTide:
      if let cause = diag.causingEntry {
        return "Spending room is healthy (\(plan.remaining.usd)), but \(cause.name) pulls checking to \(diag.lowestPoint.balance.usd) on \(diag.lowestPoint.date.brief)."
      }
      return "Checking dips to \(diag.lowestPoint.balance.usd) on \(diag.lowestPoint.date.brief) even though your spending budget stays positive."
    case .underBudgetCatch:
      return "Nice catch — groceries beat the reserve, leaving \(plan.remaining.usd) free and checking above $0."
    case .needsReview:
      if unresolvedMatchesCount > 0 {
        return "\(unresolvedMatchesCount) imported charge\(unresolvedMatchesCount == 1 ? "" : "s") need a quick reserve match check."
      }
      return "Capital One needs a simulated reconnect to refresh posted activity."
    case .settled:
      return "Household tab is all settled up and checking stays positive through \(plan.end.brief)."
    case .calmWaters:
      return "Smooth waters — \(weekdayAllowance.usd) per weekday available with checking staying above \(diag.lowestPoint.balance.usd)."
    }
  }

  func triggerCelebration() {
    lastCelebrationID = UUID()
  }

  // MARK: - Guided Scenarios & Reset

  static let scenarioTitles = [
    "Shared dinner",
    "Planned groceries",
    "Cash shortfall",
  ]

  static let scenarioDescriptions = [
    "Apply the Marriott AMEX Business rule to an $80 dinner hold, then post the $96 final bill with tip.",
    "Replace the $200 Dec 20 grocery reserve with a $186.50 charge, then replay the feed to verify zero duplicates.",
    "Move future household settlements to Mar–May due dates, then model a savings transfer to clear the dip.",
  ]

  static let scenarioStepLabels = [
    ["Add $80 hold", "Post $96 with tip"],
    ["Post $186.50 groceries", "Replay feed"],
    ["Use Mar–May dates", "Cover shortfall"],
  ]

  func startScenario(_ index: Int) {
    let clamped = min(max(index, 0), Self.scenarioTitles.count - 1)
    activeTour = clamped
    plan = Plan(
      members: plan.members,
      includeOpening: plan.includeOpening,
      cardSplits: plan.cardSplits
    )
    cashOverrides = CashScheduleOverrides()
    settlements = []
    carryoverDecember = false
    tourStage = 1
    if clamped == 1 {
      plan.phase = 2
    }
    setNotice("Scenario '\(Self.scenarioTitles[clamped])' ready — totals reset to Dec 18.", kind: .info)
  }

  func advanceScenario() {
    guard tourStage >= 1 && tourStage <= 2 else { return }
    switch activeTour {
    case 0:
      runNextSyncStep()
    case 1:
      runNextSyncStep()
    case 2:
      if tourStage == 1 {
        plan.early = false
        focusLow = true
        setNotice(
          "Future household deposits moved to Mar, Apr, and May — checking now dips to \(shortfallDiagnostic.lowestPoint.balance.usd).",
          kind: .warning
        )
      } else {
        modelCoverShortfall()
      }
    default:
      break
    }
    tourStage += 1
  }

  func resetAll() {
    plan = Plan()
    finances = Finances()
    ledgers = Ledger.samples()
    selectedOwner = nil
    secondHome = false
    selectedLedgerID = nil
    selectedSection = .today
    activeTab = 0
    planSubSection = nil
    activeSheet = nil
    excludeToday = true
    todaySpentCents = 0
    connections = BankConnection.defaults
    simpleFINConnected = true
    simpleFINSetupToken = ""
    householdSyncEnabled = true
    memberMeta = Self.defaultMemberMeta
    uncertainMatches = UncertainMatch.defaults
    suggestions = RecurringSuggestion.defaults
    syncLogs = Self.defaultSyncLogs
    cashOverrides = CashScheduleOverrides()
    settlements = []
    carryoverDecember = false
    chargeSettlementDates = [:]
    notice = ""
    noticeKind = .info
    focusLow = false
    activeTour = 0
    tourStage = 0
    seenTransactionIDs = []
  }

  // MARK: - Navigation

  func navigate(to section: AppSection) {
    selectedSection = section
    switch section {
    case .today:
      activeTab = 0
    case .activity:
      activeTab = 1
    case .cashFlow:
      activeTab = 2
    case .shared:
      activeTab = 3
    case .planned, .worth, .goals, .debt, .reserves, .mortgage, .retire, .groups:
      activeTab = 4
      planSubSection = section
    }
  }

  func setNoticePublic(_ message: String, kind: NoticeKind = .info) {
    setNotice(message, kind: kind)
  }

  // MARK: - Helpers

  private func setNotice(_ message: String, kind: NoticeKind) {
    notice = message
    noticeKind = kind
  }

  private func appendLog(source: BankSource, title: String, detail: String) {
    syncLogs.insert(
      SyncLogEntry(
        timestamp: snapshot,
        source: source,
        title: title,
        detail: detail,
        isSimulated: true
      ),
      at: 0
    )
  }
}
