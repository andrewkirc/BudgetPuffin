// SPDX-License-Identifier: MPL-2.0
import Foundation

enum PaymentKind: String, CaseIterable, Codable {
  case income, bill, savings, reserve, payoff
}

struct PaymentSuggestion: Identifiable {
  var id = UUID()
  var kind: PaymentKind
  var name: String
  var amount: Int
  var date: Date
  var frequency: Frequency
  var included = true
  var uncertain = false
  var history = [BankTransaction]()
  var card: Card? = nil
  var variable = false
  var incomeAccount: String? {
    guard kind == .income, let first = history.first,
      history.allSatisfy({ $0.account == first.account })
    else { return nil }
    return first.account
  }

  // The selected savings account this suggestion's bank evidence points to, if any.
  var account: String? = nil
  // Why the suggestion needs a closer look, shown in review.
  var note: String? = nil
  var reviewedTransfer = false
  // Set in manual setup, when payments earlier this period were already made.
  var countsEarlier = false
}

// What setup found for each account chosen as "Savings".
enum SavingsTransferOutcome: Equatable {
  case scheduled  // A recurring transfer was suggested and included.
  case needsReview  // Possible transfers were found and left out until reviewed.
  case flagged  // Checking payments in other sections may be transfers to this account.
  case alreadyPlanned  // Matching transfers are already covered by a schedule.
  case stopped  // Matching transfers exist but none recently.
  case noMatch  // Deposits exist but none matched checking.
  case withdrawalsOnly  // Only money leaving the account was shared.
  case noActivity  // The bank shared no recent activity for the account.
}

struct SavingsTransferReport: Equatable {
  let account: String
  let name: String
  var outcome: SavingsTransferOutcome
  // A savings suggestion exists that bank activity didn't tie to any account.
  var unlinkedSavings = false

  // Keep the bank evidence, but derive prompts from the post-merge, editable rows.
  var linkedRows = Set<String>()

  func message(for suggestions: [PaymentSuggestion]) -> String? {
    var report = self
    report.unlinkedSavings = suggestions.contains { $0.kind == .savings && $0.account == nil }
    let linked = suggestions.filter { item in
      item.account == account || (item.account != nil && item.history.contains {
        $0.account == account || linkedRows.contains($0.id)
      })
    }
    if linked.contains(where: { $0.kind == .savings && $0.uncertain }) {
      report.outcome = .needsReview
    } else if linked.contains(where: { $0.kind != .savings && !$0.reviewedTransfer }) {
      report.outcome = .flagged
    } else if !linked.isEmpty || [.flagged, .needsReview, .scheduled].contains(outcome) {
      return nil
    }
    return report.message
  }

  var message: String? {
    if unlinkedSavings && [.noMatch, .withdrawalsOnly, .noActivity].contains(outcome) {
      return "We couldn’t link the transfer above to \(name). Check it before adding more."
    }
    return switch outcome {
    case .scheduled: nil
    case .needsReview:
      "Check the possible transfers to \(name) before including them."
    case .flagged:
      "Check the suggested payments for possible transfers involving \(name). Select them to check."
    case .alreadyPlanned: "Transfers to \(name) are already in your plan."
    case .stopped:
      "Transfers to \(name) haven’t happened recently, so we left them out. Add a transfer under Savings if you still make them."
    case .noMatch:
      "We couldn’t match deposits in \(name) to checking. Add a transfer under Savings if you move money there."
    case .withdrawalsOnly:
      "\(name) shows only withdrawals recently. Add a transfer under Savings if you also move money there."
    case .noActivity:
      "\(name) didn’t share recent activity, so we couldn’t look for transfers. Add a transfer under Savings if you move money there."
    }
  }
}

struct PaymentAnalysis {
  var suggestions: [PaymentSuggestion]
  var savings: [SavingsTransferReport]
  var excludedIDs = Set<String>()
}

extension Plan {
  func paymentSuggestions(
    from history: [BankTransaction],
    savings: Set<String> = []
  ) -> [PaymentSuggestion] {
    analyzePayments(from: history, savings: savings).suggestions
  }

  func analyzePayments(
    from history: [BankTransaction],
    savings: Set<String> = []
  ) -> PaymentAnalysis {
    let empty = PaymentAnalysis(suggestions: [], savings: [])
    guard !isDemo else { return empty }

    let checkingIDs = feed.checkingIDs
    var cardByAccount = [String: Card]()
    for (accountID, destination) in feed.mapping {
      if case .card(let card) = destination, cards.contains(card) {
        cardByAccount[accountID] = card
      }
    }
    // Transfers-only accounts: savings plus any investment or retirement accounts.
    let savingsIDs = savings.subtracting(feed.mapping.keys)
    // Loan rows only confirm repayments and draws. They never become suggestions.
    let loanIDs = feed.loans.subtracting(savingsIDs)
    let relevantAccounts = Set(cardByAccount.keys).union(savingsIDs).union(loanIDs).union(
      checkingIDs)
    guard !relevantAccounts.isEmpty || !cardByAccount.isEmpty else { return empty }

    let currentDay = cal.startOfDay(for: today)
    let sanitized = sanitizeHistory(history, allowedAccounts: relevantAccounts, through: currentDay)
    let postedRows = sanitized.filter { !$0.pending }
    let pendingRows = sanitized.filter(\.pending)

    // Remove same-account refund/reversal pairs before transfer matching and cadence checks.
    let refundCancelled = cancelSameAccountRefunds(
      in: postedRows, cardAccounts: Set(cardByAccount.keys))
    let activePosted = postedRows.filter { !refundCancelled.contains($0.id) }

    // Pair checking outflows with mapped card credits so linked cards are not double counted.
    let cardPairings = matchCheckingToCards(
      in: activePosted, checkingIDs: checkingIDs, cardByAccount: cardByAccount)

    // Reserve both sides of internal moves before they can claim loan or savings rows.
    let moves = checkingTransfers(
      in: activePosted.filter { !cardPairings.matchedCheckingIDs.contains($0.id) },
      pool: checkingIDs, reviewing: true)
    let transfers = Set(moves.pairs.flatMap { [$0.out.id, $0.in.id] })
    let reserved = cardPairings.matchedCheckingIDs.union(transfers).union(moves.uncertain)

    // Pair checking <-> user-selected loans, exact amounts only. A repayment stays one
    // checking bill and the loan-side credit is never counted again. A draw into checking
    // isn't income. Loans go before savings so a repayment is never read as savings.
    let loanPairings = matchCheckingToLoans(
      in: activePosted,
      checkingIDs: checkingIDs,
      loanIDs: loanIDs,
      excludingCheckingIDs: reserved)
    let loanMatched = Set(loanPairings.outflows.keys).union(loanPairings.inflows.keys)

    // Pair checking <-> information-only savings transfers in both directions.
    let savingsPairings = matchCheckingToSavings(
      in: activePosted,
      checkingIDs: checkingIDs,
      savingsIDs: savingsIDs,
      excludingCheckingIDs: reserved.union(loanMatched))

    var result = [PaymentSuggestion]()
    var savingsProgress = SavingsProgress()

    // 1. Checking patterns: income, savings set-asides, bills, and uncertain items.
    if !checkingIDs.isEmpty {
      let checkingRows = activePosted.filter { row in
        checkingIDs.contains(row.account)
          && !cardPairings.matchedCheckingIDs.contains(row.id)
          && !savingsPairings.inflowFromSavingsIDs.contains(row.id)
          && loanPairings.inflows[row.id] == nil
          && !transfers.contains(row.id)
      }
      let matchedCardCheckingPayments = cardPairings.checkingPaymentsByCard.values.flatMap { $0 }
      var checking = detectCheckingSuggestions(
        rows: checkingRows,
        savings: savingsPairings,
        loanPayments: loanPairings.outflows,
        matchedCardPayments: matchedCardCheckingPayments,
        today: currentDay)
      flagPossibleTransfers(in: &checking, links: savingsPairings.links)
      for index in checking.indices where checking[index].history.contains(where: {
        moves.uncertain.contains($0.id)
      }) {
        checking[index].included = false
        checking[index].uncertain = true
        checking[index].note = "This may be a transfer between checking accounts. Check both accounts."
      }

      // 1b. Transfers to selected savings accounts that checking descriptions alone missed.
      let covered = Set(checking.flatMap { $0.history.map(\.id) })
      let uncovered = checkingRows.filter {
        $0.amount < 0 && !covered.contains($0.id) && savingsPairings.links[$0.id] != nil
      }
      checking += detectSavingsTransfers(
        rows: uncovered, links: savingsPairings.links, existing: checking,
        today: currentDay, progress: &savingsProgress)
      result += checking
    }

    // 2. Recurring card purchases -> Plan.rules reserves.
    for (accountID, card) in cardByAccount.sorted(by: { $0.key < $1.key }) {
      let cardPurchases = activePosted.filter {
        $0.account == accountID && $0.amount < 0 && !$0.payment && !isCardNonPurchaseFee($0.name)
      }
      let cardPendingPurchases = pendingRows.filter {
        $0.account == accountID && $0.amount < 0 && !$0.payment
      }
      result += detectCardReserveSuggestions(
        purchases: cardPurchases,
        pendingPurchases: cardPendingPurchases,
        card: card,
        today: currentDay)
    }

    // 3. Mapped card payoff estimates (posted issuer balance + pending holds).
    let mappedCards = cards.filter { cardByAccount.values.contains($0) }
    for card in mappedCards {
      let outstanding = max(0, saturatingAdd(self.posted(card), self.pending(card)))
      guard outstanding > 0 else { continue }
      let accountIDs = Set(cardByAccount.filter { $0.value == card }.map(\.key))
      let checkingPayments = cardPairings.checkingPaymentsByCard[card] ?? []
      let cardCredits = activePosted.filter {
        accountIDs.contains($0.account) && $0.amount > 0 && isCardAccountPayment($0)
      }.sorted(by: chronological)
      let evidence =
        checkingPayments.isEmpty ? cardCredits : checkingPayments.sorted(by: chronological)
      let dueDay: Int
      if let configuredDay = paymentDay[card] {
        dueDay = configuredDay
      } else if let lastPayment = evidence.last {
        dueDay = dayOfMonth(lastPayment.date)
      } else {
        dueDay = paymentDay[card, default: 21]
      }
      let dueDate = payoffPickerDate(day: dueDay, from: currentDay)
      let amounts = evidence.compactMap { safeMagnitude($0.amount) }
      result.append(
        PaymentSuggestion(
          kind: .payoff,
          name: "\(cardName(card)) payoff",
          amount: outstanding,
          date: dueDate,
          frequency: .once,
          included: !manualSchedules.contains(card),
          uncertain: false,
          history: evidence,
          card: card,
          variable: Set(amounts).count > 1 || amounts.isEmpty))
    }

    let kindOrder = Dictionary(
      uniqueKeysWithValues: PaymentKind.allCases.enumerated().map { ($1, $0) })
    let sorted = result.sorted { lhs, rhs in
      let lk = kindOrder[lhs.kind, default: 0]
      let rk = kindOrder[rhs.kind, default: 0]
      if lk != rk { return lk < rk }
      if lhs.date != rhs.date { return lhs.date < rhs.date }
      let ln = lhs.name.lowercased()
      let rn = rhs.name.lowercased()
      if ln != rn { return ln < rn }
      return lhs.amount < rhs.amount
    }
    let reports = savingsIDs.sorted().map { id in
      SavingsTransferReport(
        account: id, name: matchedAccountName(id),
        outcome: savingsOutcome(
          for: id, suggestions: sorted, links: savingsPairings.links, progress: savingsProgress,
          rows: sanitized.filter { $0.account == id }),
        unlinkedSavings: sorted.contains { $0.kind == .savings && $0.account == nil },
        linkedRows: Set(savingsPairings.links.compactMap { key, link in
          link.legs.contains { $0.account == id } ? key : nil
        }))
    }
    // Some newly explained rows (e.g. a loan draw) leave no visible suggestion.
    let excluded = transfers.union(loanMatched).union(cardPairings.matchedCheckingIDs)
      .union(savingsPairings.inflowFromSavingsIDs).union(savingsPairings.outflowToSavingsIDs)
      .subtracting(sorted.flatMap { $0.history.map(\.id) })
    return PaymentAnalysis(suggestions: sorted, savings: reports, excludedIDs: excluded)
  }

  // A new budget starts partway through a month. Pay and bills already behind it still belong
  // to this period, or a month's income would look like zero until the next payday.
  func earlierDates(_ rule: Rule) -> [Date] {
    guard !isDemo, !feed.checkingLinked, rule.frequency != .once else { return [] }
    let first = cal.startOfDay(for: periodStart)
    let current = cal.startOfDay(for: today)
    guard rule.start >= current else { return [] }
    var date = first
    while date < current {
      var earlier = rule
      earlier.start = date
      let dates = earlier.dates(through: rule.start)
      if dates.last == rule.start {
        // Skipping a payment between today and the next date means the pattern doesn't fit.
        let before = dates.dropLast()
        return before.allSatisfy { $0 < current } ? Array(before) : []
      }
      date = date.plus(1)
    }
    return []
  }

  mutating func applyReviewedPayments(_ suggestions: [PaymentSuggestion]) {
    guard !isDemo, !suggestions.isEmpty else { return }

    let currentDay = cal.startOfDay(for: today)
    let periodFloor = cal.startOfDay(for: periodStart)
    let postedChecking = feed.checkingTransactions.filter { !$0.pending }
    let reversedChargeIDs = Set(charges.compactMap(\.reversalOf))
    let activeCharges = charges.filter {
      $0.amount > 0 && $0.reversalOf == nil && !reversedChargeIDs.contains($0.id)
    }

    // Suggestions in one review can be distinct payments with identical terms.
    let priorSchedules = schedules
    for suggestion in suggestions {
      switch suggestion.kind {
      case .payoff:
        guard let card = suggestion.card, cards.contains(card) else { continue }
        if suggestion.included {
          let dueDay = min(31, max(1, dayOfMonth(cal.startOfDay(for: suggestion.date))))
          paymentDay[card] = dueDay
          manualSchedules.remove(card)
        } else {
          manualSchedules.insert(card)
        }

      case .income, .bill, .savings:
        guard suggestion.included && !(suggestion.kind == .income && suggestion.uncertain) else {
          continue
        }
        let name = cleanDisplayName(suggestion.name)
        guard !name.isEmpty, suggestion.amount > 0 else { continue }
        let signedAmount = suggestion.kind == .income ? suggestion.amount : -suggestion.amount
        let requested = cal.startOfDay(for: suggestion.date)
        let key = normalizedRecurringName(name)

        let account = suggestion.incomeAccount
        if feed.checkingLinked {
          // Linked checking already imported current-period posted actuals via receiveBank.
          // Schedule only upcoming occurrences so past entries never inflate or double count.
          guard
            var start = upcomingStart(
              from: requested, frequency: suggestion.frequency, today: currentDay)
          else { continue }

          if hasMatchingPostedChecking(
            name: name,
            signedAmount: signedAmount,
            occurrenceDate: start,
            frequency: suggestion.frequency,
            historyIDs: Set(suggestion.history.map(\.id)),
            in: postedChecking.filter { account == nil || $0.account == account },
            periodStart: periodFloor,
            today: currentDay)
          {
            guard
              let next = nextOccurrenceAfter(
                start, anchor: requested, frequency: suggestion.frequency)
            else { continue }
            start = next
          }

          guard
            !hasEquivalentSchedule(
              in: priorSchedules, account: account,
              key: key, signedAmount: signedAmount, start: start, frequency: suggestion.frequency)
          else { continue }

          let rule = Rule(
            name: name,
            amount: signedAmount,
            start: requested,
            frequency: suggestion.frequency,
            until: Rule.never,
            active: true,
            ends: false
          ).starting(on: start)
          schedules.append(
            CashSchedule(
              rule: rule, incomeAccount: account,
              saveToBank: suggestion.kind == .savings ? suggestion.account : nil))
        } else {
          // Unlinked / manual checking: occurrences in periodStart..<today already landed in
          // today's opening checking balance. Record them once in cleared + cashHistory with
          // their occurrence date (< checkingDate when checkingDate == today) so the period
          // budget counts them without altering currentChecking or duplicating future flows.
          let start: Date
          let earlier = suggestion.countsEarlier
            ? earlierDates(
              Rule(
                name: name, amount: signedAmount, start: requested,
                frequency: suggestion.frequency, until: max(limit, requested))) : []
          if let first = earlier.first {
            start = first
          } else if requested >= periodFloor {
            start = requested
          } else {
            guard
              let inPeriod = upcomingStart(
                from: requested, frequency: suggestion.frequency, today: periodFloor)
            else { continue }
            start = inPeriod
          }

          guard
            !hasEquivalentSchedule(
              in: priorSchedules, account: account,
              key: key, signedAmount: signedAmount, start: start, frequency: suggestion.frequency)
          else { continue }

          let rule = Rule(
            name: name,
            amount: signedAmount,
            start: requested,
            frequency: suggestion.frequency,
            until: Rule.never,
            active: true,
            ends: false
          ).starting(on: start)
          let schedule = CashSchedule(rule: rule)
          let pastInPeriod = schedule.dates(through: currentDay.plus(-1)).filter {
            $0 >= periodFloor
          }
          for date in pastInPeriod {
            let entryKey = schedule.key(date)
            cleared.insert(entryKey)
            if !cashHistory.contains(where: { $0.id == entryKey }) {
              cashHistory.append(
                ClearedCash(id: entryKey, date: date, name: name, amount: signedAmount))
            }
          }
          schedules.append(schedule)
        }

      case .reserve:
        guard suggestion.included else { continue }
        let name = cleanDisplayName(suggestion.name)
        guard !name.isEmpty, suggestion.amount > 0 else { continue }
        let requested = cal.startOfDay(for: suggestion.date)
        guard
          var start = upcomingStart(
            from: requested, frequency: suggestion.frequency, today: currentDay)
        else { continue }

        let historyChargeIDs = Set(
          suggestion.history.compactMap { feed.records[$0.id]?.chargeID })
        if hasMatchingPeriodCharge(
          name: name,
          amount: suggestion.amount,
          card: suggestion.card,
          occurrenceDate: start,
          frequency: suggestion.frequency,
          historyChargeIDs: historyChargeIDs,
          in: activeCharges,
          periodStart: periodFloor,
          today: currentDay)
        {
          guard
            let next = nextOccurrenceAfter(
              start, anchor: requested, frequency: suggestion.frequency)
          else { continue }
          start = next
        }

        let key = normalizedRecurringName(name)
        guard
          !hasEquivalentRule(
            key: key, amount: suggestion.amount, start: start, frequency: suggestion.frequency)
        else { continue }

        rules.append(
          Rule(
            name: name,
            amount: suggestion.amount,
            start: requested,
            frequency: suggestion.frequency,
            until: max(limit, start),
            active: true
          ).starting(on: start))
      }
    }
  }
}

// MARK: - Savings Transfers

private let sameAmountNote =
  "Your plan already has a payment of this amount on these dates. Include this only if it’s a different transfer."

private enum SavingsSeriesOutcome {
  case suggestion(PaymentSuggestion)
  case stopped
  case planned
}

extension Plan {
  // Add notes to income and bills whose rows may be savings transfers. Their kind and
  // inclusion stay as detected: money moved to savings still leaves checking.
  fileprivate func flagPossibleTransfers(
    in suggestions: inout [PaymentSuggestion], links: [String: SavingsLink]
  ) {
    for index in suggestions.indices {
      let item = suggestions[index]
      guard item.note == nil, item.kind == .income || item.kind == .bill else { continue }
      let linked = item.history.compactMap { links[$0.id] }
      guard !linked.isEmpty else { continue }
      let income = item.kind == .income
      let transferLike =
        isSavingsDescription(item.name)
        || (income
          ? isSelfOrAmbiguousInflowTransfer(item.name) : isAmbiguousOutflowTransfer(item.name))
      let strong = linked.contains { $0.evidence == .exact || $0.evidence == .ambiguous }
      guard strong || transferLike || linked.count >= 2 else { continue }
      let counts = Dictionary(grouping: linked, by: \.account).mapValues(\.count)
      let account = counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
        .first!.key
      let name = matchedAccountName(account)
      suggestions[index].account = account
      suggestions[index].note =
        income
        ? "This may include money moved from \(name). Leave it out if it isn’t income."
        : "This may be a transfer to \(name). Keep it here or under Savings, not both."
    }
  }

  // Look for transfers to each selected savings account among checking outflows that no
  // description-based suggestion used. Every row feeds at most one suggestion.
  fileprivate func detectSavingsTransfers(
    rows: [BankTransaction],
    links: [String: SavingsLink],
    existing: [PaymentSuggestion],
    today: Date,
    progress: inout SavingsProgress
  ) -> [PaymentSuggestion] {
    var result = [PaymentSuggestion]()
    for account in Set(rows.compactMap { links[$0.id]?.account }).sorted() {
      // Skip rows that repeat an amount already suggested for this account.
      let echoed = Set(
        existing.filter { $0.kind == .savings && $0.account == account }.flatMap(\.history)
          .filter { $0.amount < 0 }.compactMap { safeMagnitude($0.amount) })
      let mine = rows.filter {
        links[$0.id]?.account == account && !echoed.contains(safeMagnitude($0.amount) ?? 0)
      }.sorted(by: chronological)
      guard !mine.isEmpty else { continue }

      var used = Set<String>()
      for series in savingsSeries(mine.filter { links[$0.id]?.evidence == .exact }) {
        used.formUnion(series.map(\.id))
        switch savingsSeriesSuggestion(series, account: account, links: links, today: today) {
        case .suggestion(let item): result.append(item)
        case .stopped: progress.stopped.insert(account)
        case .planned: progress.planned.insert(account)
        }
      }

      // Anything left is shown for review only. Weak matches need a transfer-like
      // description or a repeat before they are worth a row.
      let rest = mine.filter { !used.contains($0.id) }
      let weak = rest.filter { links[$0.id]!.evidence > .ambiguous }
      let evidence = rest.filter { row in
        links[row.id]!.evidence <= .ambiguous || weak.count >= 2
          || isSavingsDescription(row.name) || isAmbiguousOutflowTransfer(row.name)
      }
      guard let last = evidence.last else { continue }
      guard daysBetween(last.date, today) <= 62 else {
        progress.stopped.insert(account)
        continue
      }
      if let item = savingsReviewSuggestion(evidence, account: account, links: links, today: today)
      {
        result.append(item)
      }
    }
    return result
  }

  private func savingsSeriesSuggestion(
    _ rows: [BankTransaction], account: String, links: [String: SavingsLink], today: Date
  ) -> SavingsSeriesOutcome {
    let dates = rows.map(\.date)
    guard let frequency = detectFrequency(dates),
      let next = resolveUpcomingDate(from: dates, frequency: frequency, today: today)
    else { return .stopped }
    let values = rows.compactMap { safeMagnitude($0.amount) }
    let amount = averageCents(values)
    guard values.count == rows.count, amount > 0 else { return .stopped }
    let shared = sharedDescription(rows)
    let name = shared ?? "Transfer to \(matchedAccountName(account))"
    if hasExistingScheduleMatching(
      key: normalizedRecurringName(name), inflow: false, date: next, frequency: frequency)
    {
      return .planned
    }
    // The live budget matches bank rows to schedules by name. Without a description that
    // future rows share, include the transfer only after the user confirms it. The same
    // applies when a schedule with another name has the same amount and dates.
    let duplicate = hasScheduledAmount(-amount, date: next, frequency: frequency)
    let matchable = shared != nil && !duplicate
    return .suggestion(
      PaymentSuggestion(
        kind: .savings,
        name: name,
        amount: amount,
        date: next,
        frequency: frequency,
        included: matchable,
        uncertain: !matchable,
        history: transferHistory(rows, links: links),
        card: nil,
        variable: Set(values).count > 1,
        account: account,
        note: duplicate
          ? sameAmountNote
          : shared == nil
            ? "Checking describes these transfers differently each time. Use the name on your next statement."
            : nil
      ))
  }

  private func savingsReviewSuggestion(
    _ rows: [BankTransaction], account: String, links: [String: SavingsLink], today: Date
  ) -> PaymentSuggestion? {
    guard let last = rows.last else { return nil }
    let values = rows.compactMap { safeMagnitude($0.amount) }
    guard values.count == rows.count else { return nil }
    var frequency = Frequency.once
    var date = max(today, cal.date(byAdding: .month, value: 1, to: last.date) ?? today)
    var amount = values.last ?? 0
    let dates = rows.map(\.date)
    if rows.count >= 2, let detected = detectFrequency(dates),
      let next = resolveUpcomingDate(from: dates, frequency: detected, today: today)
    {
      frequency = detected
      date = next
      amount = averageCents(values)
    }
    guard amount > 0 else { return nil }

    let kinds = Set(rows.compactMap { links[$0.id]?.evidence })
    var reasons = [String]()
    if schedules.contains(where: { $0.rule.amount == -amount }) {
      reasons.append("Your plan already has a payment of this amount.")
    }
    if kinds.contains(.ambiguous) {
      reasons.append("Another checking payment matches the same deposit.")
    }
    if kinds.contains(.split) {
      reasons.append("One checking payment matches several deposits.")
    }
    if kinds.contains(.amount) {
      reasons.append("The deposit doesn’t exactly match the checking amount.")
    }
    if kinds.contains(.delayed) {
      reasons.append("The transfer dates are more than 5 days apart.")
    }
    if rows.count == 1 {
      reasons.append("We found only one transfer.")
    } else if frequency == .once {
      reasons.append("The transfers don’t repeat on a schedule we recognize.")
    }
    return PaymentSuggestion(
      kind: .savings,
      name: sharedDescription(rows) ?? "Transfer to \(matchedAccountName(account))",
      amount: amount,
      date: date,
      frequency: frequency,
      included: false,
      uncertain: true,
      history: transferHistory(rows, links: links),
      card: nil,
      variable: Set(values).count > 1,
      account: account,
      note: reasons.prefix(2).joined(separator: " "))
  }

  private func hasScheduledAmount(_ signedAmount: Int, date: Date, frequency: Frequency) -> Bool {
    schedules.contains {
      $0.rule.amount == signedAmount
        && cadenceAligned(existing: $0.rule, with: date, frequency: frequency)
    }
  }

  fileprivate func matchedAccountName(_ id: String) -> String {
    func short(_ account: BankAccount) -> String {
      guard let institution = account.institution, account.name.hasPrefix(institution + " · ")
      else { return account.name }
      return String(account.name.dropFirst(institution.count + 3))
    }
    guard let account = feed.accounts.first(where: { $0.id == id }) else { return "the selected account" }
    let name = short(account)
    // Two banks can both call an account "Savings". Keep the bank's name then.
    let clash = feed.accounts.contains {
      $0.id != id && short($0).lowercased() == name.lowercased()
    }
    return clash ? account.name : name
  }

  fileprivate func savingsOutcome(
    for id: String,
    suggestions: [PaymentSuggestion],
    links: [String: SavingsLink],
    progress: SavingsProgress,
    rows: [BankTransaction]
  ) -> SavingsTransferOutcome {
    // A split deposit can reach a second account that the suggestion does not name.
    let linked = suggestions.filter { item in
      item.account == id
        || (item.account != nil
          && item.history.contains { row in
            row.account == id || links[row.id]?.legs.contains { $0.account == id } == true
          })
    }
    if linked.contains(where: { $0.kind == .savings && $0.included && !$0.uncertain }) {
      return .scheduled
    }
    if linked.contains(where: { $0.kind == .savings }) { return .needsReview }
    if progress.planned.contains(id) { return .alreadyPlanned }
    if !linked.isEmpty { return .flagged }
    if progress.stopped.contains(id) { return .stopped }
    if rows.isEmpty { return .noActivity }
    if !rows.contains(where: { $0.amount > 0 }) { return .withdrawalsOnly }
    return .noMatch
  }
}

// Splits confirmed transfers to one account into series that repeat on a supported cadence.
private func savingsSeries(_ rows: [BankTransaction]) -> [[BankTransaction]] {
  guard rows.count >= 2 else { return [] }
  if detectFrequency(rows.map(\.date)) != nil { return [rows] }
  // Twice a month, such as the 1st and 15th, becomes two monthly transfers.
  if rows.count >= 4 {
    let first = rows.enumerated().filter { $0.offset % 2 == 0 }.map(\.element)
    let second = rows.enumerated().filter { $0.offset % 2 == 1 }.map(\.element)
    if detectFrequency(first.map(\.date)) == .monthly
      && detectFrequency(second.map(\.date)) == .monthly
    {
      return [first, second]
    }
  }
  // Separate amounts, such as a weekly and a monthly transfer to the same account.
  let byAmount = Dictionary(grouping: rows) { safeMagnitude($0.amount) ?? 0 }
  return byAmount.keys.sorted().compactMap { key in
    let group = byAmount[key]!
    return group.count >= 2 && detectFrequency(group.map(\.date)) != nil ? group : nil
  }
}

private func transferHistory(
  _ rows: [BankTransaction], links: [String: SavingsLink]
) -> [BankTransaction] {
  var seen = Set<String>()
  return (rows + rows.flatMap { links[$0.id]?.legs ?? [] })
    .filter { seen.insert($0.id).inserted }.sorted(by: chronological)
}

// The longest run of words every description shares, so the live budget can match future rows
// by name. Generic banking words alone are not enough to identify a transfer.
private func sharedDescription(_ rows: [BankTransaction]) -> String? {
  let names = rows.map { row -> String in
    let clean = cleanDisplayName(row.name)
    let stripped = stripVariableTokens(clean)
    return stripped.isEmpty ? clean : stripped
  }
  guard let last = names.last, !last.isEmpty else { return nil }
  if Set(names.map { $0.lowercased() }).count == 1 { return last }
  let generic: Set<String> = [
    "a", "account", "acct", "ach", "app", "at", "bank", "banking", "conf", "credit", "debit",
    "deposit", "electronic", "ext", "external", "for", "from", "id", "internal", "mobile", "of",
    "on", "online", "p2p", "payment", "pmt", "ppd", "recurring", "ref", "tfr", "the", "to",
    "transfer", "trnsfr", "web", "withdrawal", "xfer",
  ]
  let words = last.split(separator: " ").map(String.init)
  let others = names.dropLast().map { " " + $0.lowercased() + " " }
  for length in stride(from: words.count, through: 1, by: -1) {
    for start in 0...(words.count - length) {
      let run = words[start..<(start + length)].joined(separator: " ")
      guard others.allSatisfy({ $0.contains(" " + run.lowercased() + " ") }) else { continue }
      let tokens = normalizedWords(run).tokens
      guard !tokens.subtracting(generic).isEmpty,
        run.count >= 8 || (length >= 2 && run.count >= 4)
      else { continue }
      return run
    }
  }
  return nil
}

// MARK: - Review Carryover

/// One review screen's contents and where each item came from. Kept while the
/// user goes back to change accounts, so the next scan can respect their review.
struct MergedPaymentReview {
  /// What the review screen shows.
  var suggestions: [PaymentSuggestion]
  /// The detected version of each shown item that came from a scan, keyed by
  /// the shown item's ID. A difference from it is the user's change. Items the
  /// user added have no entry.
  var detected: [UUID: PaymentSuggestion] = [:]
  /// Items this merge left out and marked for review.
  var flagged: Set<UUID> = []
  /// Items the user kept after a merge marked them for review.
  var acknowledged: Set<UUID> = []
  /// User items kept without a matching detection. They always carry over.
  var kept: Set<UUID> = []

  init(fresh: [PaymentSuggestion]) {
    suggestions = fresh
    detected = Dictionary(fresh.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
  }

  fileprivate init() { suggestions = [] }
}

/// A review the user left by going back. Card names let a card that the next
/// scan recreates with a new ID be recognised.
struct PaymentReviewCarryover {
  var shown: MergedPaymentReview
  var reviewed: [PaymentSuggestion]
  var cardNames: [Card: String]
}

extension PaymentSuggestion {
  fileprivate func sameDecision(as other: PaymentSuggestion) -> Bool {
    kind == other.kind && name == other.name && amount == other.amount && date == other.date
      && frequency == other.frequency && included == other.included
      && uncertain == other.uncertain && variable == other.variable && card == other.card
      && reviewedTransfer == other.reviewedTransfer
  }

  fileprivate var markedForReview: PaymentSuggestion {
    var item = self
    item.included = false
    item.uncertain = true
    item.note = "Your updated accounts may already cover this payment. Include it only if it’s separate."
    return item
  }
}

private struct ReviewKey {
  var kind: PaymentKind
  var name: String
  var card: Card?
  /// A card-bound item whose card is not in the new plan. It matches nothing.
  var lost = false
  var frequency: Frequency
  var amount: Int
  var incomeAccount: String?
  var activity: Set<String>

  init(_ item: PaymentSuggestion, card: Card?, lost: Bool = false) {
    kind = item.kind
    name = normalizedRecurringName(item.name)
    self.card = card
    self.lost = lost
    frequency = item.frequency
    amount = item.amount
    incomeAccount = item.incomeAccount
    activity = Set(item.history.map(\.id))
  }

  func overlaps(_ other: ReviewKey) -> Bool {
    kind == other.kind && !activity.isDisjoint(with: other.activity)
  }

  func matches(_ other: ReviewKey) -> Bool {
    guard kind == other.kind, !lost, !other.lost else { return false }
    if kind == .payoff { return card != nil && card == other.card }
    if let card, let theirs = other.card, card != theirs { return false }
    if let incomeAccount, let theirs = other.incomeAccount, incomeAccount != theirs { return false }
    return !name.isEmpty && name == other.name
  }
}

extension Plan {
  func reviewCarryover(
    _ shown: MergedPaymentReview, reviewed: [PaymentSuggestion]
  ) -> PaymentReviewCarryover {
    PaymentReviewCarryover(
      shown: shown, reviewed: reviewed,
      cardNames: Dictionary(
        cardAccounts.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first }))
  }

  /// Combine a new scan with the user's earlier review.
  ///
  /// - Items the user added or changed stay as they left them.
  /// - Unchanged detections are replaced by the new scan, so changed and newly
  ///   found payments come through.
  /// - A user's item moves onto a new detection only when exactly one candidate
  ///   matches. When several could match, the user's item is kept and those
  ///   detections are left out and marked for review. Nothing is attached by
  ///   guesswork or counted twice.
  /// - When the scan now explains a changed item's bank activity as a different
  ///   payment, such as a card payment that is now a card payoff, the user's item
  ///   is left out and marked for review until they include it again.
  func mergeReview(
    _ fresh: [PaymentSuggestion], keeping earlier: PaymentReviewCarryover?,
    excludedIDs: Set<String> = []
  ) -> MergedPaymentReview {
    guard let earlier, !earlier.reviewed.isEmpty else { return MergedPaymentReview(fresh: fresh) }
    let previous = earlier.shown

    // Prefer names: a scan can give an old card ID to a different account.
    func resolve(_ card: Card?) -> (card: Card?, lost: Bool) {
      guard let card else { return (nil, false) }
      guard let name = earlier.cardNames[card] else {
        return cards.contains(card) ? (card, false) : (nil, true)
      }
      let named = cards.filter { cardName($0).caseInsensitiveCompare(name) == .orderedSame }
      return named.count == 1 ? (named[0], false) : (nil, true)
    }
    func key(_ item: PaymentSuggestion) -> ReviewKey {
      let resolved = resolve(item.card)
      return ReviewKey(item, card: resolved.card, lost: resolved.lost)
    }

    // Only what the user added or changed carries over.
    let owned = earlier.reviewed.compactMap {
      item -> (item: PaymentSuggestion, base: PaymentSuggestion?)? in
      let base = previous.detected[item.id]
      if let base, base.sameDecision(as: item), !previous.kept.contains(item.id) { return nil }
      return (item, base)
    }
    let detectedKeys = previous.detected.values.map(key)
    // Detections a merge marked for review are copies, not separate payments.
    let independentKeys = previous.detected.filter { !previous.flagged.contains($0.key) }
      .values.map(key)
    let rivals = detectedKeys + owned.filter { $0.base == nil }.map { key($0.item) }
    let freshKeys = fresh.map { ReviewKey($0, card: $0.card) }
    let freshIDs = Set(fresh.map(\.id))

    var result = MergedPaymentReview()
    var replaced = [UUID: PaymentSuggestion]()
    var flaggedFresh = Set<UUID>()
    var kept = [PaymentSuggestion]()

    for (item, base) in owned {
      let probe = key(base ?? item)
      let activity = probe.activity
      let excluded = !activity.isDisjoint(with: excludedIDs)
      var candidates = excluded ? [] : fresh.indices.filter { probe.matches(freshKeys[$0]) }
      var competing = rivals.filter(probe.matches)
      // Prefer the same bank rows, even when several schedules share every visible field.
      let overlap = candidates.filter { probe.overlaps(freshKeys[$0]) }
      if !overlap.isEmpty {
        candidates = overlap
        competing = competing.filter(probe.overlaps)
      }
      let replacedAccount = probe.incomeAccount != nil && candidates.isEmpty
        && freshKeys.contains {
          $0.name == probe.name && $0.incomeAccount != nil && $0.incomeAccount != probe.incomeAccount
        }
      let anyCandidate = candidates
      // Narrow by schedule, then amount, to separate payments that share a name.
      var match: Int?
      for level in 0..<3 {
        if level == 1 {
          candidates = candidates.filter { freshKeys[$0].frequency == probe.frequency }
          competing = competing.filter { $0.frequency == probe.frequency }
        } else if level == 2 {
          candidates = candidates.filter { freshKeys[$0].amount == probe.amount }
          competing = competing.filter { $0.amount == probe.amount }
        }
        if candidates.count == 1 && competing.count == 1 {
          match = candidates[0]
          break
        }
        if candidates.isEmpty { break }
      }

      if let match {
        // The user's values on the new detection, with its card and activity.
        let found = fresh[match]
        var merged = item
        merged.id = found.id
        merged.card = found.card
        merged.history = found.history
        // The new scan decides which savings account the activity reached.
        merged.account = found.account
        merged.note = found.note
        // A decision made before the bank evidence became ambiguous cannot
        // confirm it. Keep edits, but ask again when uncertainty first appears.
        if found.uncertain && base?.uncertain == false && merged.included {
          merged.included = false
          merged.uncertain = true
        }
        if found.kind == .payoff {
          // The card balance sets a payoff. The user sets its day and inclusion.
          merged.name = found.name
          merged.amount = found.amount
          merged.variable = found.variable
        }
        replaced[found.id] = merged
        continue
      }

      // A user-added item that shares a name with an earlier detection is a
      // separate payment. The new copy of that detection is not a duplicate.
      let separate = base == nil && independentKeys.contains(where: probe.matches)
      if !anyCandidate.isEmpty && !separate {
        flaggedFresh.formUnion(anyCandidate.map { fresh[$0].id })
      }
      // A payoff for a card no longer in the plan cannot apply.
      if probe.lost && item.kind == .payoff { continue }
      var standalone = item
      standalone.card = probe.card
      // Each scan makes new IDs. Never let a kept item share one with a detection.
      if freshIDs.contains(standalone.id) { standalone.id = UUID() }
      if var base {
        base.card = probe.card
        result.detected[standalone.id] = base
      }

      let explained = excluded || replacedAccount || (anyCandidate.isEmpty && !activity.isEmpty
        && fresh.contains { !activity.isDisjoint(with: $0.history.map(\.id)) })
      let resolved =
        previous.acknowledged.contains(item.id)
        || (previous.flagged.contains(item.id) && !item.uncertain)
      if explained {
        if resolved {
          result.acknowledged.insert(standalone.id)
        } else if previous.flagged.contains(item.id) {
          // Still marked from an earlier merge and not yet reviewed.
          result.flagged.insert(standalone.id)
        } else if standalone.included || excluded {
          standalone = standalone.markedForReview
          result.flagged.insert(standalone.id)
        }
      }
      result.kept.insert(standalone.id)
      kept.append(standalone)
    }

    for item in fresh {
      result.detected[item.id] = item
      if let merged = replaced[item.id] {
        result.suggestions.append(merged)
      } else if flaggedFresh.contains(item.id) {
        let marked = item.markedForReview
        // The marked version is what this review showed.
        result.detected[item.id] = marked
        result.flagged.insert(item.id)
        result.suggestions.append(marked)
      } else {
        result.suggestions.append(item)
      }
    }
    result.suggestions += kept
    return result
  }
}

// MARK: - Detection Helpers

private struct CardPairings {
  var matchedCheckingIDs = Set<String>()
  var checkingPaymentsByCard = [Card: [BankTransaction]]()
}

// How a checking row relates to deposits or withdrawals in selected savings accounts.
// Only `exact` is strong enough to change how a row is classified. The rest only add notes
// or review-only suggestions.
private enum TransferEvidence: Int, Comparable {
  case exact  // Same amount within 5 days, with no equally good rival.
  case ambiguous  // Same amount, but another checking row fits the same savings row as well.
  case delayed  // Same amount, 6 to 10 days apart.
  case amount  // Within 5 days, amounts differ by up to 1% (at least $1, at most $10).
  case split  // One checking row equals 2 or 3 savings rows within 5 days.

  static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

private struct SavingsLink {
  let evidence: TransferEvidence
  let legs: [BankTransaction]
  let account: String
}

private struct SavingsPairings {
  var outflowToSavingsIDs = Set<String>()
  var inflowFromSavingsIDs = Set<String>()
  // Checking row ID to its savings counterpart, for every tier of evidence, in both directions.
  var links = [String: SavingsLink]()
}

private struct SavingsProgress {
  var stopped = Set<String>()
  var planned = Set<String>()
}

// Checking transaction ID -> the loan account on the other side.
private struct TransferPairings {
  var outflows = [String: String]()
  var inflows = [String: String]()
}

private struct CheckingGroupKey: Hashable {
  let name: String
  let inflow: Bool
  // Deposits are grouped per account when there are several checking accounts,
  // so a paycheck split between them is two incomes, not two rows on one date.
  // Bills stay grouped across accounts, since either account may pay them.
  var account: String? = nil
}

extension Plan {
  // Preserve legacy name matching for manual schedules and disconnected accounts.
  private func matchesIncomeAccount(_ schedule: CashSchedule, _ account: String?) -> Bool {
    guard let account, let source = schedule.incomeAccount, feed.checkingIDs.contains(source)
    else { return true }
    return source == account
  }

  private func hasExistingScheduleMatching(
    account: String? = nil,
    key: String,
    inflow: Bool,
    date: Date,
    frequency: Frequency
  ) -> Bool {
    schedules.contains { existing in
      matchesIncomeAccount(existing, account) && existing.rule.amount != 0
        && (existing.rule.amount > 0) == inflow
        && normalizedRecurringName(existing.rule.name) == key
        && cadenceAligned(existing: existing.rule, with: date, frequency: frequency)
    }
  }

  private func hasExistingScheduleName(account: String, key: String, inflow: Bool) -> Bool {
    schedules.contains { existing in
      matchesIncomeAccount(existing, account) && existing.rule.amount != 0
        && (existing.rule.amount > 0) == inflow
        && normalizedRecurringName(existing.rule.name) == key
    }
  }

  private func hasEquivalentSchedule(
    in schedules: [CashSchedule],
    account: String?,
    key: String,
    signedAmount: Int,
    start: Date,
    frequency: Frequency
  ) -> Bool {
    schedules.contains { existing in
      matchesIncomeAccount(existing, account) && normalizedRecurringName(existing.rule.name) == key
        && existing.rule.amount == signedAmount
        && cadenceAligned(existing: existing.rule, with: start, frequency: frequency)
    }
  }

  private func hasExistingRuleMatching(key: String, date: Date, frequency: Frequency) -> Bool {
    rules.contains { existing in
      existing.amount > 0
        && normalizedRecurringName(existing.name) == key
        && cadenceAligned(existing: existing, with: date, frequency: frequency)
    }
  }

  private func hasEquivalentRule(
    key: String,
    amount: Int,
    start: Date,
    frequency: Frequency
  ) -> Bool {
    rules.contains { existing in
      normalizedRecurringName(existing.name) == key
        && existing.amount == amount
        && cadenceAligned(existing: existing, with: start, frequency: frequency)
    }
  }

  private func detectCheckingSuggestions(
    rows: [BankTransaction],
    savings: SavingsPairings,
    loanPayments: [String: String],
    matchedCardPayments: [BankTransaction],
    today: Date
  ) -> [PaymentSuggestion] {
    let split = feed.checkingIDs.count > 1
    let grouped = Dictionary(grouping: rows) {
      CheckingGroupKey(
        name: normalizedRecurringName($0.name), inflow: $0.amount > 0,
        account: split && $0.amount > 0 ? $0.account : nil)
    }
    let postedChecking = feed.checkingTransactions.filter { !$0.pending }
    let periodFloor = cal.startOfDay(for: periodStart)
    var suggestions = [PaymentSuggestion]()

    for key in grouped.keys.sorted(by: {
      ($0.name, $0.inflow ? 0 : 1, $0.account ?? "") < ($1.name, $1.inflow ? 0 : 1, $1.account ?? "")
    }) {
      let list = grouped[key]!.sorted(by: chronological)
      if key.inflow {
        if let suggestion = detectCheckingInflow(
          key: key.name,
          list: list,
          postedChecking: postedChecking,
          periodStart: periodFloor,
          today: today)
        {
          suggestions.append(suggestion)
        }
      } else {
        suggestions += detectCheckingOutflows(
          key: key.name,
          list: list,
          savings: savings,
          loanPayments: loanPayments,
          matchedCardPayments: matchedCardPayments,
          postedChecking: postedChecking,
          periodStart: periodFloor,
          today: today)
      }
    }
    return suggestions
  }

  private func detectCheckingInflow(
    key: String,
    list: [BankTransaction],
    postedChecking: [BankTransaction],
    periodStart: Date,
    today: Date
  ) -> PaymentSuggestion? {
    guard let last = list.last else { return nil }
    if isRefundDescription(last.name) || isSelfOrAmbiguousInflowTransfer(last.name) {
      return nil
    }
    let values = list.compactMap { safeMagnitude($0.amount) }
    guard values.count == list.count, !values.isEmpty else { return nil }
    let displayName = suggestedDisplayName(for: list)
    guard !displayName.isEmpty else { return nil }

    if list.count < 2 {
      guard isPayrollDescription(displayName), daysBetween(last.date, today) <= 35 else {
        return nil
      }
      if hasExistingScheduleName(account: last.account, key: key, inflow: true) { return nil }
      let suggestedDate = max(today, last.date.plus(14))
      return PaymentSuggestion(
        kind: .income,
        name: displayName,
        amount: values[0],
        date: suggestedDate,
        frequency: .once,
        included: false,
        uncertain: true,
        history: list,
        card: nil,
        variable: false)
    }

    let dates = list.map(\.date)
    guard let frequency = detectFrequency(dates) else { return nil }
    guard var nextDate = resolveUpcomingDate(from: dates, frequency: frequency, today: today) else {
      return nil
    }
    let amount = averageCents(values)
    guard amount > 0 else { return nil }

    if hasNewerPostedChecking(
      name: displayName,
      signedAmount: amount,
      occurrenceDate: nextDate,
      frequency: frequency,
      after: last.date,
      in: postedChecking.filter { $0.account == last.account },
      periodStart: periodStart,
      today: today)
    {
      if let advanced = nextOccurrenceAfter(nextDate, anchor: nextDate, frequency: frequency) {
        nextDate = advanced
      }
    }

    if hasExistingScheduleMatching(
      account: last.account, key: key, inflow: true, date: nextDate, frequency: frequency)
    {
      return nil
    }

    return PaymentSuggestion(
      kind: .income,
      name: displayName,
      amount: amount,
      date: nextDate,
      frequency: frequency,
      included: true,
      uncertain: false,
      history: list,
      card: nil,
      variable: Set(values).count > 1)
  }

  private func detectCheckingOutflows(
    key: String,
    list: [BankTransaction],
    savings: SavingsPairings,
    loanPayments: [String: String],
    matchedCardPayments: [BankTransaction],
    postedChecking: [BankTransaction],
    periodStart: Date,
    today: Date
  ) -> [PaymentSuggestion] {
    guard list.count >= 2 else { return [] }
    let loans = Set(list.compactMap { loanPayments[$0.id] })
    guard !loans.isEmpty else {
      return detectCheckingOutflows(
        key: key, list: list, savings: savings, matchedCardPayments: matchedCardPayments,
        postedChecking: postedChecking, periodStart: periodStart, today: today)
    }
    func loanPayment(_ rows: [BankTransaction]) -> PaymentSuggestion? {
      guard let id = rows.compactMap({ loanPayments[$0.id] }).first,
        var item = buildCheckingOutflowSuggestion(
          key: key, list: rows, isConfirmedSavings: false, isConfirmedLoan: true,
          matchedCardPayments: matchedCardPayments, postedChecking: postedChecking,
          periodStart: periodStart, today: today)
      else { return nil }
      item.note = "Matched to payments into \(matchedAccountName(id))."
      return item
    }
    // One series that repays one loan on a steady cadence stays whole, even if a
    // single occurrence's loan credit fell outside the fetched history.
    if loans.count == 1, !list.contains(where: { savings.outflowToSavingsIDs.contains($0.id) }),
      detectFrequency(list.map(\.date)) != nil
    {
      return loanPayment(list).map { [$0] } ?? []
    }
    // Otherwise a generic name such as "Online Transfer" mixes destinations.
    // Evaluate each loan apart, then the rest with the usual savings rules.
    var results = loans.sorted().compactMap { loan in
      loanPayment(list.filter { loanPayments[$0.id] == loan })
    }
    let rest = list.filter { loanPayments[$0.id] == nil }
    results += detectCheckingOutflows(
      key: key, list: rest, savings: savings, matchedCardPayments: matchedCardPayments,
      postedChecking: postedChecking, periodStart: periodStart, today: today)
    return results
  }

  private func detectCheckingOutflows(
    key: String,
    list: [BankTransaction],
    savings: SavingsPairings,
    matchedCardPayments: [BankTransaction],
    postedChecking: [BankTransaction],
    periodStart: Date,
    today: Date
  ) -> [PaymentSuggestion] {
    guard list.count >= 2 else { return [] }
    let confirmed = savings.outflowToSavingsIDs
    let matchedSavings = list.filter { confirmed.contains($0.id) }
    let unmatched = list.filter { !confirmed.contains($0.id) }
    let accounts = Set(matchedSavings.compactMap { savings.links[$0.id]?.account })

    func build(_ rows: [BankTransaction], confirmed: Bool) -> PaymentSuggestion? {
      guard
        var item = buildCheckingOutflowSuggestion(
          key: key,
          list: rows,
          isConfirmedSavings: confirmed,
          matchedCardPayments: matchedCardPayments,
          postedChecking: postedChecking,
          periodStart: periodStart,
          today: today)
      else { return nil }
      if item.kind == .savings {
        let exact = rows.filter { savings.outflowToSavingsIDs.contains($0.id) }
        let linked = Set((exact.isEmpty ? rows : exact).compactMap { savings.links[$0.id]?.account })
        item.account = linked.count == 1 ? linked.first : nil
      }
      return item
    }

    // Checking often describes transfers to different savings accounts the same way.
    // Keep each account's confirmed transfers as their own series.
    if accounts.count > 1 {
      var results = [PaymentSuggestion]()
      for account in accounts.sorted() {
        let rows = matchedSavings.filter { savings.links[$0.id]?.account == account }
        if let item = build(rows, confirmed: true) { results.append(item) }
      }
      if let other = build(unmatched, confirmed: false) { results.append(other) }
      return results
    }

    // If a generic name like "Online Transfer" mixes confirmed savings transfers and
    // separate unmatched transfers on different schedules, try the whole series first;
    // if that does not form one cadence, evaluate the matched and unmatched subsets apart.
    if !matchedSavings.isEmpty && !unmatched.isEmpty && detectFrequency(list.map(\.date)) == nil {
      var results = [PaymentSuggestion]()
      if let savingsItem = build(matchedSavings, confirmed: true) { results.append(savingsItem) }
      if let otherItem = build(unmatched, confirmed: false) { results.append(otherItem) }
      return results
    }

    // A transfer-like series with any confirmed deposit is savings: the savings feed may
    // cover less history than checking. Other names need most rows to match, so one
    // coincidental deposit does not relabel a bill series.
    let transferLike = isSavingsDescription(key) || isAmbiguousOutflowTransfer(key)
    let confirmedSeries =
      !matchedSavings.isEmpty && (transferLike || matchedSavings.count * 2 > list.count)
    if let item = build(list, confirmed: confirmedSeries) {
      return [item]
    }
    return []
  }

  private func buildCheckingOutflowSuggestion(
    key: String,
    list: [BankTransaction],
    isConfirmedSavings: Bool,
    isConfirmedLoan: Bool = false,
    matchedCardPayments: [BankTransaction],
    postedChecking: [BankTransaction],
    periodStart: Date,
    today: Date
  ) -> PaymentSuggestion? {
    guard list.count >= 2, let last = list.last else { return nil }
    let dates = list.map(\.date)
    guard let frequency = detectFrequency(dates) else { return nil }
    guard var nextDate = resolveUpcomingDate(from: dates, frequency: frequency, today: today) else {
      return nil
    }
    // If a newer occurrence on this exact cadence already paired with a mapped card,
    // this series belongs to that linked card rather than an unlinked bill.
    let tol = occurrenceTolerance(for: frequency)
    if matchedCardPayments.contains(where: {
      normalizedRecurringName($0.name) == key && $0.date > last.date
        && abs(daysBetween($0.date, nextDate)) <= tol
    }) {
      return nil
    }
    let values = list.compactMap { safeMagnitude($0.amount) }
    guard values.count == list.count else { return nil }
    let amount = averageCents(values)
    guard amount > 0 else { return nil }
    let displayName = suggestedDisplayName(for: list)
    guard !displayName.isEmpty else { return nil }

    let kind: PaymentKind
    let included: Bool
    let uncertain: Bool
    if isConfirmedLoan {
      // Money confirmed to land in a chosen loan is a required bill from checking,
      // not a savings set-aside, an uncertain transfer or a card payment.
      kind = .bill
      included = true
      uncertain = false
    } else if isConfirmedSavings || isSavingsDescription(displayName) {
      kind = .savings
      included = true
      uncertain = false
    } else if isCheckingCardPayment(last) || isAmbiguousOutflowTransfer(displayName) {
      kind = .bill
      included = false
      uncertain = true
    } else {
      kind = .bill
      included = true
      uncertain = false
    }

    if hasNewerPostedChecking(
      name: displayName,
      signedAmount: -amount,
      occurrenceDate: nextDate,
      frequency: frequency,
      after: last.date,
      in: postedChecking,
      periodStart: periodStart,
      today: today)
    {
      if let advanced = nextOccurrenceAfter(nextDate, anchor: nextDate, frequency: frequency) {
        nextDate = advanced
      }
    }

    if hasExistingScheduleMatching(key: key, inflow: false, date: nextDate, frequency: frequency) {
      return nil
    }
    // A schedule with another name may already cover this transfer. Show it left out.
    let duplicate =
      kind == .savings && hasScheduledAmount(-amount, date: nextDate, frequency: frequency)

    return PaymentSuggestion(
      kind: kind,
      name: displayName,
      amount: amount,
      date: nextDate,
      frequency: frequency,
      included: included && !duplicate,
      uncertain: uncertain || duplicate,
      history: list,
      card: nil,
      variable: Set(values).count > 1,
      note: duplicate ? sameAmountNote : nil)
  }

  private func detectCardReserveSuggestions(
    purchases: [BankTransaction],
    pendingPurchases: [BankTransaction],
    card: Card,
    today: Date
  ) -> [PaymentSuggestion] {
    let grouped = Dictionary(grouping: purchases) { normalizedRecurringName($0.name) }
    let periodFloor = cal.startOfDay(for: periodStart)
    let reversedChargeIDs = Set(charges.compactMap(\.reversalOf))
    let cardCharges = charges.filter {
      $0.card == card && $0.amount > 0 && $0.reversalOf == nil && !reversedChargeIDs.contains($0.id)
    }
    var suggestions = [PaymentSuggestion]()

    for key in grouped.keys.sorted() {
      let list = grouped[key]!.sorted(by: chronological)
      guard list.count >= 2, let last = list.last else { continue }
      let dates = list.map(\.date)
      guard let frequency = detectFrequency(dates) else { continue }
      guard var nextDate = resolveUpcomingDate(from: dates, frequency: frequency, today: today)
      else { continue }
      let values = list.compactMap { safeMagnitude($0.amount) }
      guard values.count == list.count else { continue }
      let grossAverage = averageCents(values)
      let reserveAmount: Int
      if let split = cardSplits[card] {
        reserveAmount = apportion(grossAverage, weights: split.weights)[Member.owner, default: 0]
      } else {
        reserveAmount = grossAverage
      }
      guard reserveAmount > 0 else { continue }
      let displayName = suggestedDisplayName(for: list)
      guard !displayName.isEmpty else { continue }

      let tol = occurrenceTolerance(for: frequency)
      let alreadyInCharges = cardCharges.contains { charge in
        let chargeDay = cal.startOfDay(for: charge.purchaseDate)
        return chargeDay >= periodFloor
          && chargeDay > last.date
          && normalizedRecurringName(charge.name) == key
          && abs(daysBetween(chargeDay, nextDate)) <= tol
      }
      let alreadyPendingInHistory = pendingPurchases.contains { row in
        row.date >= periodFloor
          && row.date > last.date
          && normalizedRecurringName(row.name) == key
          && abs(daysBetween(row.date, nextDate)) <= tol
      }
      if alreadyInCharges || alreadyPendingInHistory {
        if let advanced = nextOccurrenceAfter(nextDate, anchor: nextDate, frequency: frequency) {
          nextDate = advanced
        }
      }

      if hasExistingRuleMatching(key: key, date: nextDate, frequency: frequency) {
        continue
      }

      suggestions.append(
        PaymentSuggestion(
          kind: .reserve,
          name: displayName,
          amount: reserveAmount,
          date: nextDate,
          frequency: frequency,
          included: true,
          uncertain: false,
          history: list,
          card: card,
          variable: Set(values).count > 1))
    }
    return suggestions
  }
}

// MARK: - Sanitization, Refunds & Cross-Account Matching

private func chronological(_ lhs: BankTransaction, _ rhs: BankTransaction) -> Bool {
  if lhs.date != rhs.date { return lhs.date < rhs.date }
  if lhs.account != rhs.account { return lhs.account < rhs.account }
  return lhs.id < rhs.id
}

private func sanitizeHistory(
  _ history: [BankTransaction],
  allowedAccounts: Set<String>,
  through today: Date
) -> [BankTransaction] {
  var byID = [String: BankTransaction]()
  for raw in history {
    guard allowedAccounts.contains(raw.account),
      raw.amount != 0,
      raw.amount != Int.min
    else { continue }
    let day = cal.startOfDay(for: raw.date)
    guard day <= today else { continue }
    let normalized = BankTransaction(
      id: raw.id,
      account: raw.account,
      date: day,
      name: raw.name,
      amount: raw.amount,
      pending: raw.pending,
      payment: raw.payment)
    if let existing = byID[raw.id] {
      // Never regress a posted transaction to pending if duplicates appear in history.
      if existing.pending || !normalized.pending {
        byID[raw.id] = normalized
      }
    } else {
      byID[raw.id] = normalized
    }
  }
  return byID.values.sorted(by: chronological)
}

private func cancelSameAccountRefunds(
  in posted: [BankTransaction],
  cardAccounts: Set<String>
) -> Set<String> {
  var cancelled = Set<String>()
  let byAccount = Dictionary(grouping: posted, by: \.account)
  for (account, rows) in byAccount {
    let isCard = cardAccounts.contains(account)
    let debits = rows.filter { $0.amount < 0 && !$0.payment }.sorted(by: chronological)
    let credits = rows.filter {
      $0.amount > 0 && !$0.payment && !(isCard && isCardAccountPayment($0))
    }.sorted(by: chronological)
    guard !debits.isEmpty && !credits.isEmpty else { continue }

    var usedDebits = Set<String>()
    for credit in credits {
      var bestDebit: BankTransaction?
      var bestGap = Int.max
      for debit in debits where !usedDebits.contains(debit.id) {
        guard let debitMag = safeMagnitude(debit.amount), debitMag == credit.amount else {
          continue
        }
        let gap = daysBetween(debit.date, credit.date)
        guard (0...30).contains(gap), merchantsRelated(debit.name, credit.name) else { continue }
        if gap < bestGap {
          bestGap = gap
          bestDebit = debit
        }
      }
      if let debit = bestDebit {
        usedDebits.insert(debit.id)
        cancelled.insert(debit.id)
        cancelled.insert(credit.id)
      }
    }
  }
  return cancelled
}

private func matchCheckingToCards(
  in posted: [BankTransaction],
  checkingIDs: Set<String>,
  cardByAccount: [String: Card]
) -> CardPairings {
  var result = CardPairings()
  guard !checkingIDs.isEmpty, !cardByAccount.isEmpty else { return result }
  let checkingOutflows = posted.filter { checkingIDs.contains($0.account) && $0.amount < 0 }
  let cardInflows = posted.filter { cardByAccount[$0.account] != nil && $0.amount > 0 }
  guard !checkingOutflows.isEmpty && !cardInflows.isEmpty else { return result }

  struct Candidate {
    let checking: BankTransaction
    let cardRow: BankTransaction
    let card: Card
    let gap: Int
    let score: Int
  }
  var candidates = [Candidate]()
  for outflow in checkingOutflows {
    guard let mag = safeMagnitude(outflow.amount) else { continue }
    for inflow in cardInflows where inflow.amount == mag {
      let gap = abs(daysBetween(outflow.date, inflow.date))
      guard gap <= 5, let card = cardByAccount[inflow.account] else { continue }
      let score =
        (inflow.payment ? 2 : 0)
        + (isCardAccountPayment(inflow) ? 2 : 0)
        + (isCheckingCardPayment(outflow) ? 1 : 0)
      candidates.append(
        Candidate(checking: outflow, cardRow: inflow, card: card, gap: gap, score: score))
    }
  }
  candidates.sort { lhs, rhs in
    if lhs.gap != rhs.gap { return lhs.gap < rhs.gap }
    if lhs.score != rhs.score { return lhs.score > rhs.score }
    if lhs.checking.date != rhs.checking.date { return lhs.checking.date < rhs.checking.date }
    if lhs.checking.id != rhs.checking.id { return lhs.checking.id < rhs.checking.id }
    return lhs.cardRow.id < rhs.cardRow.id
  }

  var usedCardRowIDs = Set<String>()
  for item in candidates {
    guard !result.matchedCheckingIDs.contains(item.checking.id),
      !usedCardRowIDs.contains(item.cardRow.id)
    else { continue }
    result.matchedCheckingIDs.insert(item.checking.id)
    usedCardRowIDs.insert(item.cardRow.id)
    result.checkingPaymentsByCard[item.card, default: []].append(item.checking)
  }
  return result
}

private func matchCheckingToSavings(
  in posted: [BankTransaction],
  checkingIDs: Set<String>,
  savingsIDs: Set<String>,
  excludingCheckingIDs: Set<String>
) -> SavingsPairings {
  var result = SavingsPairings()
  guard !checkingIDs.isEmpty, !savingsIDs.isEmpty else { return result }

  for outflow in [true, false] {
    // Paychecks are never treated as money moved from savings, even when amounts coincide.
    let checking = posted.filter {
      checkingIDs.contains($0.account) && ($0.amount < 0) == outflow
        && !excludingCheckingIDs.contains($0.id) && (outflow || !isPayrollDescription($0.name))
    }
    let savings = posted.filter { savingsIDs.contains($0.account) && ($0.amount > 0) == outflow }
    let links = linkSavingsTransfers(checking: checking, savings: savings) { row in
      isSavingsDescription(row.name)
        || (outflow
          ? isAmbiguousOutflowTransfer(row.name) : isSelfOrAmbiguousInflowTransfer(row.name))
    }
    result.links.merge(links) { first, _ in first }
    // Only exact, uncontested pairs change classification. Weaker evidence never hides
    // income or relabels a bill; it is shown for review instead.
    let exact = Set(links.filter { $0.value.evidence == .exact }.keys)
    if outflow {
      result.outflowToSavingsIDs = exact
    } else {
      result.inflowFromSavingsIDs = exact
    }
  }
  return result
}

private func matchCheckingToLoans(
  in posted: [BankTransaction],
  checkingIDs: Set<String>,
  loanIDs: Set<String>,
  excludingCheckingIDs: Set<String>
) -> TransferPairings {
  var result = TransferPairings()
  guard !checkingIDs.isEmpty, !loanIDs.isEmpty else { return result }

  let checkingOutflows = posted.filter {
    checkingIDs.contains($0.account) && $0.amount < 0 && !excludingCheckingIDs.contains($0.id)
  }
  let loanInflows = posted.filter { loanIDs.contains($0.account) && $0.amount > 0 }
  result.outflows = matchOppositeSignPairs(
    primary: checkingOutflows, counterpart: loanInflows, maxGapDays: 5)

  let checkingInflows = posted.filter {
    checkingIDs.contains($0.account) && $0.amount > 0 && !excludingCheckingIDs.contains($0.id)
      && !isPayrollDescription($0.name)
  }
  let loanOutflows = posted.filter { loanIDs.contains($0.account) && $0.amount < 0 }
  result.inflows = matchOppositeSignPairs(
    primary: checkingInflows, counterpart: loanOutflows, maxGapDays: 5)

  return result
}

private func matchOppositeSignPairs(
  primary: [BankTransaction],
  counterpart: [BankTransaction],
  maxGapDays: Int
) -> [String: String] {
  guard !primary.isEmpty && !counterpart.isEmpty else { return [:] }
  struct Pair {
    let a: BankTransaction
    let b: BankTransaction
    let gap: Int
  }
  var pairs = [Pair]()
  for a in primary {
    guard let magA = safeMagnitude(a.amount) else { continue }
    for b in counterpart {
      guard a.amount.signum() == -b.amount.signum(),
        let magB = safeMagnitude(b.amount),
        magA == magB
      else { continue }
      let gap = abs(daysBetween(a.date, b.date))
      guard gap <= maxGapDays else { continue }
      pairs.append(Pair(a: a, b: b, gap: gap))
    }
  }
  pairs.sort { lhs, rhs in
    if lhs.gap != rhs.gap { return lhs.gap < rhs.gap }
    if lhs.a.date != rhs.a.date { return lhs.a.date < rhs.a.date }
    if lhs.a.id != rhs.a.id { return lhs.a.id < rhs.a.id }
    return lhs.b.id < rhs.b.id
  }
  var matchedPrimary = [String: String]()
  var usedCounterpart = Set<String>()
  for pair in pairs {
    guard matchedPrimary[pair.a.id] == nil, !usedCounterpart.contains(pair.b.id) else {
      continue
    }
    matchedPrimary[pair.a.id] = pair.b.account
    usedCounterpart.insert(pair.b.id)
  }
  return matchedPrimary
}

// Links each checking row to at most one savings counterpart, and each savings row to at most
// one checking row. Exact pairs are decided first, then delayed, near-amount and split pairs.
private func linkSavingsTransfers(
  checking: [BankTransaction],
  savings: [BankTransaction],
  transferLike: (BankTransaction) -> Bool
) -> [String: SavingsLink] {
  var links = [String: SavingsLink]()
  guard !checking.isEmpty && !savings.isEmpty else { return links }
  var usedSavings = Set<String>()

  // 1. Exact amount within 5 days. Prefer the closer date, then a transfer-like description.
  struct Pair {
    let checking: BankTransaction
    let savings: BankTransaction
    let gap: Int
    let preferred: Bool
  }
  var pairs = [Pair]()
  for a in checking {
    guard let magnitude = safeMagnitude(a.amount) else { continue }
    for b in savings where safeMagnitude(b.amount) == magnitude {
      let gap = abs(daysBetween(a.date, b.date))
      guard gap <= 5 else { continue }
      pairs.append(Pair(checking: a, savings: b, gap: gap, preferred: transferLike(a)))
    }
  }
  pairs.sort { lhs, rhs in
    if lhs.gap != rhs.gap { return lhs.gap < rhs.gap }
    if lhs.preferred != rhs.preferred { return lhs.preferred }
    if lhs.checking.date != rhs.checking.date { return lhs.checking.date < rhs.checking.date }
    if lhs.checking.id != rhs.checking.id { return lhs.checking.id < rhs.checking.id }
    return lhs.savings.id < rhs.savings.id
  }
  var chosen = [String: Pair]()
  for pair in pairs where chosen[pair.checking.id] == nil && !usedSavings.contains(pair.savings.id) {
    chosen[pair.checking.id] = pair
    usedSavings.insert(pair.savings.id)
  }
  // A pair is contested when a checking row left without a counterpart fits the same savings
  // row equally well. Row IDs are arbitrary, so neither row is confirmed.
  for pair in chosen.values.sorted(by: { chronological($0.checking, $1.checking) }) {
    let rivals = pairs.filter {
      $0.savings.id == pair.savings.id && $0.checking.id != pair.checking.id
        && chosen[$0.checking.id] == nil && $0.gap == pair.gap && $0.preferred == pair.preferred
    }
    let evidence: TransferEvidence = rivals.isEmpty ? .exact : .ambiguous
    links[pair.checking.id] = SavingsLink(
      evidence: evidence, legs: [pair.savings], account: pair.savings.account)
    for rival in rivals where links[rival.checking.id] == nil {
      links[rival.checking.id] = SavingsLink(
        evidence: .ambiguous, legs: [pair.savings], account: pair.savings.account)
    }
  }

  // 2. Delayed or slightly different amounts. Small rows such as interest are ignored.
  let minimum = 1_000
  struct Candidate {
    let checking: BankTransaction
    let savings: BankTransaction
    let evidence: TransferEvidence
    let gap: Int
    let difference: Int
  }
  var candidates = [Candidate]()
  for a in checking where links[a.id] == nil {
    guard let magnitude = safeMagnitude(a.amount), magnitude >= minimum else { continue }
    let tolerance = min(1_000, max(100, magnitude / 100))
    for b in savings where !usedSavings.contains(b.id) {
      guard let other = safeMagnitude(b.amount) else { continue }
      let gap = abs(daysBetween(a.date, b.date))
      let difference = abs(magnitude - other)
      if difference == 0 && (6...10).contains(gap) {
        candidates.append(
          Candidate(checking: a, savings: b, evidence: .delayed, gap: gap, difference: 0))
      } else if difference > 0 && difference <= tolerance && gap <= 5 {
        candidates.append(
          Candidate(checking: a, savings: b, evidence: .amount, gap: gap, difference: difference))
      }
    }
  }
  candidates.sort { lhs, rhs in
    if lhs.evidence != rhs.evidence { return lhs.evidence < rhs.evidence }
    if lhs.gap != rhs.gap { return lhs.gap < rhs.gap }
    if lhs.difference != rhs.difference { return lhs.difference < rhs.difference }
    if lhs.checking.date != rhs.checking.date { return lhs.checking.date < rhs.checking.date }
    if lhs.checking.id != rhs.checking.id { return lhs.checking.id < rhs.checking.id }
    return lhs.savings.id < rhs.savings.id
  }
  for item in candidates
  where links[item.checking.id] == nil && !usedSavings.contains(item.savings.id) {
    links[item.checking.id] = SavingsLink(
      evidence: item.evidence, legs: [item.savings], account: item.savings.account)
    usedSavings.insert(item.savings.id)
  }

  // 3. One checking row that exactly equals 2 or 3 savings rows within 5 days.
  for a in checking.sorted(by: chronological) where links[a.id] == nil {
    guard let magnitude = safeMagnitude(a.amount), magnitude >= minimum else { continue }
    let pool = savings.filter {
      !usedSavings.contains($0.id) && abs(daysBetween(a.date, $0.date)) <= 5
        && (safeMagnitude($0.amount) ?? Int.max) < magnitude
    }.sorted(by: chronological).prefix(8)
    guard let legs = exactSubset(Array(pool), total: magnitude) else { continue }
    // Name the account that received the largest share.
    let largest = legs.max { lhs, rhs in
      let l = safeMagnitude(lhs.amount) ?? 0
      let r = safeMagnitude(rhs.amount) ?? 0
      return l != r ? l < r : lhs.account > rhs.account
    }!
    links[a.id] = SavingsLink(evidence: .split, legs: legs, account: largest.account)
    usedSavings.formUnion(legs.map(\.id))
  }
  return links
}

private func exactSubset(_ rows: [BankTransaction], total: Int) -> [BankTransaction]? {
  let values = rows.map { safeMagnitude($0.amount) ?? Int.max }
  for i in rows.indices {
    for j in rows.indices where j > i {
      let pair = saturatingAdd(values[i], values[j])
      if pair == total { return [rows[i], rows[j]] }
      for k in rows.indices where k > j && saturatingAdd(pair, values[k]) == total {
        return [rows[i], rows[j], rows[k]]
      }
    }
  }
  return nil
}

// MARK: - Current-Period Matching & Cadence Alignment

private func hasMatchingPostedChecking(
  name: String,
  signedAmount: Int,
  occurrenceDate: Date,
  frequency: Frequency,
  historyIDs: Set<String>,
  in postedChecking: [BankTransaction],
  periodStart: Date,
  today: Date
) -> Bool {
  let key = normalizedRecurringName(name)
  let tol = occurrenceTolerance(for: frequency)
  return postedChecking.contains { tx in
    guard !tx.pending, tx.amount.signum() == signedAmount.signum() else { return false }
    let txDay = cal.startOfDay(for: tx.date)
    guard txDay >= periodStart && txDay <= today else { return false }
    let sameIdentity = historyIDs.contains(tx.id) || normalizedRecurringName(tx.name) == key
    guard sameIdentity else { return false }
    if frequency == .once {
      return txDay == occurrenceDate && tx.amount == signedAmount
    }
    return abs(daysBetween(txDay, occurrenceDate)) <= tol
  }
}

private func hasNewerPostedChecking(
  name: String,
  signedAmount: Int,
  occurrenceDate: Date,
  frequency: Frequency,
  after lastHistoryDate: Date,
  in postedChecking: [BankTransaction],
  periodStart: Date,
  today: Date
) -> Bool {
  let key = normalizedRecurringName(name)
  let tol = occurrenceTolerance(for: frequency)
  return postedChecking.contains { tx in
    guard !tx.pending, tx.amount.signum() == signedAmount.signum() else { return false }
    let txDay = cal.startOfDay(for: tx.date)
    guard txDay >= periodStart && txDay <= today && txDay > lastHistoryDate else { return false }
    return normalizedRecurringName(tx.name) == key && abs(daysBetween(txDay, occurrenceDate)) <= tol
  }
}

private func hasMatchingPeriodCharge(
  name: String,
  amount: Int,
  card: Card?,
  occurrenceDate: Date,
  frequency: Frequency,
  historyChargeIDs: Set<UUID>,
  in activeCharges: [Charge],
  periodStart: Date,
  today: Date
) -> Bool {
  let key = normalizedRecurringName(name)
  let tol = occurrenceTolerance(for: frequency)
  return activeCharges.contains { charge in
    if let card, charge.card != card { return false }
    let chargeDay = cal.startOfDay(for: charge.purchaseDate)
    guard chargeDay >= periodStart && chargeDay <= today else { return false }
    let sameIdentity = historyChargeIDs.contains(charge.id) || normalizedRecurringName(charge.name) == key
    guard sameIdentity else { return false }
    if frequency == .once {
      return chargeDay == occurrenceDate && charge.mine == amount
    }
    return abs(daysBetween(chargeDay, occurrenceDate)) <= tol
  }
}

private func cadenceAligned(existing: Rule, with candidateStart: Date, frequency: Frequency) -> Bool
{
  let a = cal.startOfDay(for: existing.start)
  let b = cal.startOfDay(for: candidateStart)
  let tol = alignmentTolerance(for: frequency)
  guard existing.frequency == frequency else {
    // Bank history shows twice a month as two monthly payments, and four weeks as a
    // month. Don't suggest a payment the plan already has.
    let seen: [Frequency] =
      switch existing.frequency {
      case .twice: [.monthly, .biweekly]
      case .four: [.monthly]
      default: []
      }
    return seen.contains(frequency) && existing.lands(near: b, within: tol)
  }
  switch frequency {
  case .once:
    return abs(daysBetween(a, b)) <= tol
  case .twice, .quarterly, .semiannual, .yearly:
    return existing.lands(near: b, within: tol)
  case .weekly, .biweekly, .four, .five:
    let span = frequency.days!
    let diff = daysBetween(a, b)
    let mod = ((diff % span) + span) % span
    return min(mod, span - mod) <= tol
  case .monthly:
    let monthA = cal.dateInterval(of: .month, for: a)!.start
    let monthB = cal.dateInterval(of: .month, for: b)!.start
    let months = cal.dateComponents([.month], from: monthA, to: monthB).month ?? 0
    for offset in [months - 1, months, months + 1] {
      if let occurrence = cal.date(byAdding: .month, value: offset, to: a),
        abs(daysBetween(occurrence, b)) <= tol
      {
        return true
      }
    }
    return false
  }
}

private func occurrenceTolerance(for frequency: Frequency) -> Int {
  switch frequency {
  case .once: 0
  case .weekly: 2
  case .biweekly, .twice: 3
  case .monthly, .four, .five, .quarterly, .semiannual, .yearly: 4
  }
}

private func alignmentTolerance(for frequency: Frequency) -> Int {
  switch frequency {
  case .once: 0
  case .weekly: 2
  case .biweekly, .twice: 3
  case .monthly, .four, .five, .quarterly, .semiannual, .yearly: 5
  }
}

// MARK: - Cadence & Date Math

private func detectFrequency(_ dates: [Date]) -> Frequency? {
  guard dates.count >= 2 else { return nil }
  let gaps = zip(dates, dates.dropFirst()).map { daysBetween($0, $1) }
  guard gaps.allSatisfy({ $0 > 0 }) else { return nil }

  // Weekly
  let weeklyGapsOK =
    dates.count == 2
    ? gaps.allSatisfy { (6...8).contains($0) }
    : gaps.allSatisfy { (5...9).contains($0) }
  if weeklyGapsOK {
    let offsets = dates.enumerated().map { i, d in daysBetween(dates[0].plus(7 * i), d) }
    let spread = (offsets.max() ?? 0) - (offsets.min() ?? 0)
    if spread <= 2 { return .weekly }
  }

  // Biweekly
  if gaps.allSatisfy({ (12...16).contains($0) }) {
    let offsets = dates.enumerated().map { i, d in daysBetween(dates[0].plus(14 * i), d) }
    let spread = (offsets.max() ?? 0) - (offsets.min() ?? 0)
    if spread <= 4 { return .biweekly }
  }

  // Monthly (supports 28/29/30/31-day months and weekend/holiday shifts)
  if gaps.allSatisfy({ (27...34).contains($0) }) {
    let stepOK = zip(dates, dates.dropFirst()).allSatisfy { prev, curr in
      guard let expected = cal.date(byAdding: .month, value: 1, to: prev) else { return false }
      return abs(daysBetween(expected, curr)) <= 3
    }
    if stepOK {
      let anchorDay = inferredMonthlyAnchorDay(for: dates)
      let firstMonth = cal.dateInterval(of: .month, for: dates[0])!.start
      let offsets = dates.enumerated().compactMap { i, actual -> Int? in
        guard let targetMonth = cal.date(byAdding: .month, value: i, to: firstMonth) else {
          return nil
        }
        let expected = dateInMonth(containing: targetMonth, day: anchorDay)
        return daysBetween(expected, actual)
      }
      if offsets.count == dates.count {
        let spread = (offsets.max() ?? 0) - (offsets.min() ?? 0)
        if spread <= 5 { return .monthly }
      }
    }
  }

  return nil
}

private func inferredMonthlyAnchorDay(for dates: [Date]) -> Int {
  guard let last = dates.last else { return 1 }
  let days = dates.map(dayOfMonth)
  let maxDay = days.max() ?? dayOfMonth(last)
  let anyMonthEnd = dates.contains { dayOfMonth($0) == lastDayOfMonth(containing: $0) }
  if anyMonthEnd && maxDay >= 29 {
    return maxDay
  }
  if dates.count >= 3 {
    let sorted = days.sorted()
    return sorted[sorted.count / 2]
  }
  return dayOfMonth(last)
}

private func resolveUpcomingDate(from dates: [Date], frequency: Frequency, today: Date) -> Date? {
  guard let expected = nextDueDate(for: dates, frequency: frequency) else { return nil }
  let grace: Int
  switch frequency {
  case .weekly: grace = 1
  case .biweekly, .twice: grace = 2
  case .monthly, .four, .five, .quarterly, .semiannual, .yearly: grace = 3
  case .once: grace = 0
  }
  guard expected >= today.plus(-grace) else { return nil }
  return max(today, expected)
}

private func nextDueDate(for dates: [Date], frequency: Frequency) -> Date? {
  guard let first = dates.first, let last = dates.last else { return nil }
  switch frequency {
  case .once:
    return last
  case .twice, .quarterly, .semiannual, .yearly:
    return Rule(name: "", amount: 0, start: last, frequency: frequency).first(after: last)
  case .weekly, .biweekly, .four, .five:
    let span = frequency.days!
    let offsets = dates.enumerated().map { i, d in daysBetween(first.plus(span * i), d) }
    let shift: Int
    if dates.count >= 3 {
      let sorted = offsets.sorted()
      shift = sorted[sorted.count / 2]
    } else {
      shift = offsets.last ?? 0
    }
    let next = first.plus(span * dates.count + shift)
    return next > last ? next : last.plus(span)
  case .monthly:
    let monthIndices = dates.map {
      cal.component(.year, from: $0) * 12 + cal.component(.month, from: $0)
    }
    let distinctMonths = Set(monthIndices).count == monthIndices.count
    guard distinctMonths else {
      return cal.date(byAdding: .month, value: 1, to: last)
    }
    let lastMonthStart = cal.dateInterval(of: .month, for: last)!.start
    guard let nextMonthStart = cal.date(byAdding: .month, value: 1, to: lastMonthStart) else {
      return nil
    }
    let targetDay = inferredMonthlyAnchorDay(for: dates)
    let candidate = dateInMonth(containing: nextMonthStart, day: targetDay)
    return candidate > last ? candidate : cal.date(byAdding: .month, value: 1, to: last)
  }
}

private func upcomingStart(from requested: Date, frequency: Frequency, today: Date) -> Date? {
  if requested >= today { return requested }
  switch frequency {
  case .once:
    return nil
  case .twice, .quarterly, .semiannual, .yearly:
    return Rule(name: "", amount: 0, start: requested, frequency: frequency)
      .first(after: today, inclusive: true)
  case .weekly, .biweekly, .four, .five:
    let span = frequency.days!
    let delta = daysBetween(requested, today)
    guard delta >= 0, delta <= 365 * 200 else { return today }
    let steps = (delta + span - 1) / span
    return requested.plus(steps * span)
  case .monthly:
    let months = max(0, cal.dateComponents([.month], from: requested, to: today).month ?? 0)
    guard months <= 12 * 200 else { return today }
    var n = months
    guard var candidate = cal.date(byAdding: .month, value: n, to: requested) else { return today }
    while candidate < today {
      n += 1
      guard let stepped = cal.date(byAdding: .month, value: n, to: requested) else { return today }
      candidate = stepped
    }
    return candidate
  }
}

private func nextOccurrenceAfter(_ current: Date, anchor: Date, frequency: Frequency) -> Date? {
  switch frequency {
  case .once:
    return nil
  case .weekly, .biweekly, .four, .five:
    return current.plus(frequency.days!)
  case .twice, .quarterly, .semiannual, .yearly:
    return Rule(name: "", amount: 0, start: min(anchor, current), frequency: frequency)
      .first(after: current)
  case .monthly:
    if anchor <= current {
      let months = max(0, cal.dateComponents([.month], from: anchor, to: current).month ?? 0)
      if months <= 12 * 200 {
        var n = months
        while let candidate = cal.date(byAdding: .month, value: n, to: anchor) {
          if candidate > current { return candidate }
          n += 1
        }
      }
    }
    return cal.date(byAdding: .month, value: 1, to: current)
  }
}

private func payoffPickerDate(day: Int, from today: Date) -> Date {
  let clamped = min(31, max(1, day))
  if let exact = cal.nextDate(
    after: today.plus(-1),
    matching: DateComponents(day: clamped),
    matchingPolicy: .strict)
  {
    return cal.startOfDay(for: exact)
  }
  return nextPaymentDate(day: clamped, from: today)
}

private func nextPaymentDate(day: Int, from today: Date) -> Date {
  var month = cal.dateInterval(of: .month, for: today)!
  let clamped = min(31, max(1, day))
  func due() -> Date { min(month.start.plus(clamped - 1), month.end.plus(-1)) }
  if due() < today {
    month = cal.dateInterval(of: .month, for: month.end)!
  }
  return due()
}

private func daysBetween(_ from: Date, _ to: Date) -> Int {
  cal.dateComponents([.day], from: from, to: to).day ?? 0
}

private func dayOfMonth(_ date: Date) -> Int {
  cal.component(.day, from: date)
}

private func lastDayOfMonth(containing date: Date) -> Int {
  (cal.range(of: .day, in: .month, for: date)?.upperBound ?? 32) - 1
}

private func dateInMonth(containing monthStart: Date, day: Int) -> Date {
  let clamped = min(max(1, day), lastDayOfMonth(containing: monthStart))
  return monthStart.plus(clamped - 1)
}

// MARK: - Overflow-Safe Cents Math

private func safeMagnitude(_ cents: Int) -> Int? {
  guard cents != 0 && cents != Int.min else { return nil }
  return abs(cents)
}

private func saturatingAdd(_ a: Int, _ b: Int) -> Int {
  let (sum, overflow) = a.addingReportingOverflow(b)
  if overflow { return a >= 0 ? Int.max : Int.min }
  return sum
}

private func averageCents(_ values: [Int]) -> Int {
  let n = values.count
  guard n > 0 else { return 0 }
  var q = 0
  var r = 0
  for value in values {
    q += value / n
    r += value % n
    if r >= n {
      q += r / n
      r %= n
    }
  }
  if r >= n - r {
    q = q < Int.max ? q + 1 : Int.max
  }
  return q
}

// MARK: - Text Normalization & Classification

private let variableTokenPatterns: [NSRegularExpression] = [
  // Strip embedded dates (YYYY-MM-DD, MM/DD/YYYY, MM/DD, MM-DD).
  #"\b\d{4}[/-]\d{1,2}[/-]\d{1,2}\b|\b\d{1,2}[/-]\d{1,2}(?:[/-]\d{2,4})?\b"#,
  // Strip reference/confirmation/trace/transaction codes.
  #"\b(?:ref|conf|confirmation|trace|auth|seq|txn|ppd|web|id)\s*[:#-]?\s*[a-z0-9]{3,}\b"#,
  // Strip processor suffixes like *AB1234 or #98213 (3+ chars), keeping short labels like "1", "2".
  #"[*#]\s*[a-z0-9]{3,}\b"#,
  // Strip long standalone numeric tokens (5+ digits), keeping 4-digit account suffixes & short indices.
  #"\b\d{5,}\b"#,
].compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }

private let variableTokenTrimCharacters = CharacterSet.whitespacesAndNewlines
  .union(CharacterSet(charactersIn: "-*#/.:"))

private func cleanDisplayName(_ raw: String) -> String {
  raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
}

private func suggestedDisplayName(for list: [BankTransaction]) -> String {
  guard let last = list.last else { return "" }
  let rawLast = cleanDisplayName(last.name)
  let distinctNames = Set(list.map { cleanDisplayName($0.name).lowercased() })
  guard distinctNames.count > 1 else { return rawLast }
  let stripped = stripVariableTokens(rawLast)
  return stripped.isEmpty ? rawLast : stripped
}

private func stripVariableTokens(_ raw: String) -> String {
  var text = cleanDisplayName(raw)
  guard !text.isEmpty else { return "" }
  for regex in variableTokenPatterns {
    let range = NSRange(text.startIndex..<text.endIndex, in: text)
    text = regex.stringByReplacingMatches(
      in: text, options: [], range: range, withTemplate: " ")
  }
  let cleaned = text.trimmingCharacters(in: variableTokenTrimCharacters)
  return cleanDisplayName(cleaned)
}

func normalizedRecurringName(_ raw: String) -> String {
  let clean = cleanDisplayName(raw)
  guard !clean.isEmpty else { return "" }
  let stripped = stripVariableTokens(clean)
  return (stripped.isEmpty ? clean : stripped).lowercased()
}

private func normalizedWords(_ raw: String) -> (text: String, tokens: Set<String>) {
  let mapped = raw.lowercased().map { ch -> Character in
    (ch.isASCII && (ch.isLetter || ch.isNumber)) ? ch : " "
  }
  let words = String(mapped).split(separator: " ").map(String.init)
  return (words.joined(separator: " "), Set(words))
}

private func containsPhrase(_ normalizedText: String, _ phrase: String) -> Bool {
  let paddedText = " " + normalizedText + " "
  let paddedPhrase = " " + phrase + " "
  return paddedText.contains(paddedPhrase)
}

private func merchantsRelated(_ a: String, _ b: String) -> Bool {
  let keyA = normalizedRecurringName(a)
  let keyB = normalizedRecurringName(b)
  if !keyA.isEmpty && keyA == keyB { return true }
  let stopWords: Set<String> = [
    "refund", "refunded", "return", "returned", "reversal", "reversed", "credit",
    "debit", "pos", "ach", "purchase", "adjustment", "the", "inc", "llc", "com", "www",
    "payment", "store", "shop", "online", "card", "bank", "charge", "from", "for", "and",
  ]
  let tokensA = normalizedWords(keyA).tokens.filter { $0.count >= 3 && !stopWords.contains($0) }
  let tokensB = normalizedWords(keyB).tokens.filter { $0.count >= 3 && !stopWords.contains($0) }
  if !tokensA.isEmpty && !tokensB.isEmpty {
    return !tokensA.isDisjoint(with: tokensB)
  }
  return !keyA.isEmpty && !keyB.isEmpty && (keyA.contains(keyB) || keyB.contains(keyA))
}

func isPayrollDescription(_ name: String) -> Bool {
  let (text, tokens) = normalizedWords(name)
  let exactTokens: Set<String> = [
    "payroll", "paycheck", "salary", "wages", "paystub",
    "adp", "gusto", "paychex", "workday", "rippling",
    "justworks", "trinet", "zenefits", "dfas", "pension",
  ]
  if !tokens.isDisjoint(with: exactTokens) { return true }
  let phrases = [
    "direct dep", "direct deposit", "dir dep", "dir deposit",
    "social security", "ssa treas", "intuit payroll",
    "wage pay", "employer pay",
  ]
  return phrases.contains { containsPhrase(text, $0) }
}

private func isRefundDescription(_ name: String) -> Bool {
  let (text, tokens) = normalizedWords(name)
  let exactTokens: Set<String> = [
    "refund", "refunded", "return", "returned",
    "reversal", "reversed", "chargeback", "rebate", "cashback",
  ]
  if !tokens.isDisjoint(with: exactTokens) { return true }
  let phrases = [
    "cash back", "credit adjustment", "dispute credit",
    "merchandise credit", "price adjustment",
  ]
  return phrases.contains { containsPhrase(text, $0) }
}

private func isCardAccountPayment(_ tx: BankTransaction) -> Bool {
  if tx.payment { return true }
  let (text, tokens) = normalizedWords(tx.name)
  if isRefundDescription(tx.name) || tokens.contains("reward") || tokens.contains("rewards") {
    return false
  }
  let paymentTokens: Set<String> = [
    "payment", "autopay", "epayment", "directpay", "billpay", "pymt", "pmt",
  ]
  if !tokens.isDisjoint(with: paymentTokens) { return true }
  let phrases = [
    "thank you", "auto pay", "online pay", "mobile pay",
    "electronic pay", "ach credit", "payment received",
  ]
  return phrases.contains { containsPhrase(text, $0) }
}

private func isCheckingCardPayment(_ tx: BankTransaction) -> Bool {
  if tx.payment { return true }
  let (text, tokens) = normalizedWords(tx.name)
  if tokens.contains("cardmember") || tokens.contains("barclaycard") || tokens.contains("citicard")
    || tokens.contains("creditcard") || tokens.contains("mastercard")
  {
    return true
  }
  let phrases = [
    "card payment", "card pay", "card autopay", "card auto pay",
    "credit card", "credit crd", "cc payment", "cc pay", "cc autopay",
    "card services", "card srv", "card svc",
    "amex epayment", "amex payment", "american express",
    "chase card", "chase credit", "citi card", "discover card",
    "discover e payment", "capital one card", "capital one credit",
    "apple card", "barclays card", "bofa card", "bank of america card",
    "wells fargo card", "us bank card", "visa payment", "visa card",
    "credit payment", "epayment",
  ]
  return phrases.contains { containsPhrase(text, $0) }
}

private func isSavingsDescription(_ name: String) -> Bool {
  let (text, tokens) = normalizedWords(name)
  let exactTokens: Set<String> = [
    "savings", "saving", "hysa", "ira", "roth",
    "brokerage", "investment", "investments", "401k", "529",
    "autosave", "vanguard", "fidelity", "schwab", "betterment", "wealthfront",
  ]
  if !tokens.isDisjoint(with: exactTokens) { return true }
  let phrases = [
    "to sav", "sav transfer", "save transfer", "auto save",
    "rainy day", "emergency fund", "high yield", "money market",
  ]
  return phrases.contains { containsPhrase(text, $0) }
}

private func isSelfOrAmbiguousInflowTransfer(_ name: String) -> Bool {
  if isPayrollDescription(name) { return false }
  let (text, tokens) = normalizedWords(name)
  let exactTokens: Set<String> = ["transfer", "xfer", "zelle", "venmo", "cashapp", "sweep"]
  if !tokens.isDisjoint(with: exactTokens) { return true }
  let phrases = [
    "from savings", "from saving", "from checking", "cash app",
    "apple cash", "paypal transfer", "internal transfer",
    "online transfer", "external transfer", "account transfer",
    "bank transfer", "funds transfer", "wire transfer", "ach transfer",
  ]
  return phrases.contains { containsPhrase(text, $0) }
}

private func isAmbiguousOutflowTransfer(_ name: String) -> Bool {
  let (text, tokens) = normalizedWords(name)
  // Explicit bills paid over P2P/transfer (e.g., "Zelle Rent") remain regular bills.
  let billKeywords: Set<String> = [
    "rent", "mortgage", "lease", "hoa", "utility", "utilities",
    "electric", "water", "gas", "internet", "insurance", "loan", "tuition", "childcare",
  ]
  if !tokens.isDisjoint(with: billKeywords) { return false }
  let transferTokens: Set<String> = ["transfer", "xfer", "zelle", "venmo", "cashapp", "sweep"]
  if !tokens.isDisjoint(with: transferTokens) { return true }
  let phrases = ["cash app", "apple cash", "to checking", "to account", "paypal transfer"]
  return phrases.contains { containsPhrase(text, $0) }
}

private func isCardNonPurchaseFee(_ name: String) -> Bool {
  let (text, _) = normalizedWords(name)
  let phrases = [
    "interest charge", "finance charge", "late fee", "late payment fee",
    "returned payment fee", "overlimit fee", "cash advance fee", "balance transfer",
  ]
  return phrases.contains { containsPhrase(text, $0) }
}
