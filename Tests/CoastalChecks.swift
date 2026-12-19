import Foundation

@main struct CoastalChecks {
  @MainActor
  static func main() {
    let store = AppStore()

    // 1. Initial parity with Plan + shortfall despite positive spending room
    precondition(store.plan.remaining == 739200)
    precondition(store.weekdayAllowance == store.plan.weekday)
    precondition(store.weekendAllowance == store.plan.weekend)
    precondition(store.dailyAverage == store.plan.average)
    precondition(store.shortfallDiagnostic.hasShortfall)
    precondition(store.shortfallDiagnostic.lowestPoint.balance == -51000)
    precondition(store.shortfallDiagnostic.endingBalance == 141500)
    precondition(store.shortfallDiagnostic.positiveSpendingDespiteShortfall)
    precondition(store.puffinMood == .watchfulTide)

    // 2. Today's allowance & exclude-today Numbers toggle
    let excludedDays = store.effectiveDaysCount
    store.excludeToday = false
    precondition(store.effectiveDaysCount == excludedDays + 1)
    let beforeTodaySpend = store.todayAllowance
    store.addTodaySpend(1250)
    precondition(store.todayAllowance == beforeTodaySpend - 1250)
    store.clearTodaySpend()
    store.excludeToday = true
    precondition(store.effectiveDaysCount == excludedDays)

    // 3. Cash flow overrides: custom item, toggle, state cycle, cover shortfall
    let initialFlowCount = store.enhancedFlows.count
    store.addCustomCashItem(
      name: "Bonus check", amount: 100000, date: day(12, 20), frequency: .once, category: .income,
      vital: false, state: .expected)
    precondition(store.enhancedFlows.count == initialFlowCount + 1)
    precondition(store.shortfallDiagnostic.lowestPoint.balance == 49000)
    let customID = store.cashOverrides.customItems.first!.id
    store.removeCustomCashItem(id: customID)
    precondition(store.shortfallDiagnostic.lowestPoint.balance == -51000)

    let firstBillKey = store.enhancedFlows.first(where: { $0.category == .bill })!.flowKey
    store.cycleFlowState(key: firstBillKey)
    precondition(store.cashOverrides.stateOverrides[firstBillKey] == .expected)
    store.toggleFlowIncluded(key: firstBillKey)
    precondition(store.cashOverrides.excludedKeys.contains(firstBillKey))
    store.toggleFlowIncluded(key: firstBillKey)
    precondition(!store.cashOverrides.excludedKeys.contains(firstBillKey))

    store.modelCoverShortfall()
    precondition(!store.shortfallDiagnostic.hasShortfall)
    store.clearExtraTransfer()
    precondition(store.shortfallDiagnostic.hasShortfall)

    // 4. Required Demo 1 & 2: $80 pending -> $96 posted with tip -> $186.50 groceries -> duplicate replay
    store.runNextSyncStep()
    precondition(store.plan.charges.count == 1)
    precondition(store.plan.charges[0].pending && store.plan.charges[0].amount == 8000)
    precondition(store.plan.charges[0].mine == 4000 && store.plan.charges[0].owed == 4000)
    precondition(store.puffinMood == .jugglingHold)

    store.runNextSyncStep()
    precondition(!store.plan.charges[0].pending && store.plan.charges[0].amount == 9600)
    precondition(store.plan.charges[0].mine == 4800 && store.plan.charges[0].owed == 4800)

    let plannedBeforeGrocery = store.plan.planned
    let remainingBeforeGrocery = store.plan.remaining
    store.runNextSyncStep()
    precondition(store.plan.planned == plannedBeforeGrocery - 20000)
    precondition(store.plan.remaining == remainingBeforeGrocery + 1350)

    let countBeforeReplay = store.plan.charges.count
    let remainingBeforeReplay = store.plan.remaining
    store.runNextSyncStep()
    precondition(store.plan.charges.count == countBeforeReplay)
    precondition(store.plan.remaining == remainingBeforeReplay)

    // 5. Hold adjust, drop hold restoring reserve, refund, manual hold, reconnect, Apple Card idempotent import
    let haircutBooking = store.plan.bookings.first(where: { $0.name == "Haircut" })!
    let haircutHold = store.plan.newCharge(
      on: .chase, name: "Barber hold", amount: 4000, pending: true, match: haircutBooking.key)
    store.plan.charges.insert(haircutHold, at: 0)
    precondition(!store.plan.bookings.contains(where: { $0.key == haircutBooking.key }))
    store.adjustPendingHold(chargeID: haircutHold.id, newAmount: 4500)
    precondition(store.plan.charges.first(where: { $0.id == haircutHold.id })?.amount == 4500)
    store.dropPendingHold(chargeID: haircutHold.id)
    precondition(store.plan.bookings.contains(where: { $0.key == haircutBooking.key }))

    let spentBeforeRefund = store.plan.spent
    store.simulateRefund(on: .chase, merchant: "Return", amount: 2500)
    precondition(store.plan.spent == spentBeforeRefund - 2500)

    store.addManualHold(on: .capitalOne, merchant: "Hotel deposit", amount: 15000)
    precondition(store.plan.pending(.capitalOne) == 15000)

    let reconnectTarget = store.connections.first(where: { $0.health == .needsReconnect })!
    store.reconnectBank(connectionID: reconnectTarget.id)
    precondition(store.needsReconnectCount == 0)

    let beforeApple = store.plan.charges.count
    store.importAppleCardSample()
    let afterApple = store.plan.charges.count
    precondition(afterApple > beforeApple)
    store.importAppleCardSample()
    precondition(store.plan.charges.count == afterApple)  // idempotent!

    // 6. Uncertain match review & duplicate-safe recurring suggestions
    let firstUncertain = store.uncertainMatches.first(where: { !$0.resolved })!
    store.resolveUncertainMatch(matchID: firstUncertain.id, asMatch: false)
    precondition(store.uncertainMatches.first(where: { $0.id == firstUncertain.id })!.resolved)

    let ruleCountBeforePhoneUpdate = store.plan.rules.count
    let phoneSuggestion = store.suggestions.first(where: { $0.existingRuleName == "Phone" })!
    store.acceptSuggestion(suggestionID: phoneSuggestion.id)
    precondition(store.plan.rules.count == ruleCountBeforePhoneUpdate)
    precondition(store.plan.rules.first(where: { $0.name == "Phone" })?.amount == phoneSuggestion.amount)

    // 7. Partial settlements, carryover & independent settlement due dates
    store.resetAll()
    let initialDecDue = store.effectiveDecemberDue
    store.recordPartialSettlement(fromMemberId: 1, amount: 60000, cycle: .december, note: "Part 1")
    precondition(store.effectiveDecemberDue == initialDecDue - 60000)
    let janBeforeCarry = store.effectiveJanuaryDue
    store.carryoverDecember = true
    precondition(store.effectiveDecemberDue == 0)
    precondition(store.effectiveJanuaryDue == janBeforeCarry + (initialDecDue - 60000))

    // 8. Household presets (Solo / Couple / Family)
    store.resetAll()
    precondition(store.applyHouseholdPreset(.solo))
    precondition(store.plan.isSolo && store.effectiveTotalTab == 0)
    precondition(store.applyHouseholdPreset(.family))
    precondition(store.plan.members.count == 3)
    precondition(store.applyHouseholdPreset(.couple))
    precondition(store.plan.members.count == 2)

    // 9. Cross-platform Apple Vision OCR on both sample restaurant & sample email screenshot
    let restaurantScan = try! ReceiptScan.read(ReceiptScan.sample())
    precondition(restaurantScan.total == 9600)
    precondition(restaurantScan.items.reduce(0) { $0 + $1.cents } == 9600)

    let emailScan = try! ReceiptScan.read(ReceiptScan.emailSample())
    precondition(emailScan.total == 8200)
    precondition(emailScan.items.reduce(0) { $0 + $1.cents } == 8200)
    precondition(emailScan.items.contains(where: { $0.cents < 0 }))

    // 10. Guided scenarios & clean reset
    store.startScenario(2)
    store.advanceScenario()
    precondition(!store.plan.early && store.shortfallDiagnostic.hasShortfall)
    store.advanceScenario()
    precondition(!store.shortfallDiagnostic.hasShortfall)
    store.resetAll()
    precondition(store.plan.early && store.plan.charges.isEmpty && store.plan.buffer == 0)

    print("Coastal models, bank sync simulation, settlements, Vision OCR and scenarios passed")
  }
}
