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
  // The linked loan this bill was seen paying.
  var loan: String? = nil
  // Why the suggestion needs a closer look, shown in review.
  var note: String? = nil
  var reviewedTransfer = false
  // Set in manual setup, when payments earlier this period were already made.
  var countsEarlier = false
  // How many payments just like this one the plan already has. Two phone lines can cost
  // the same, so an equal payment isn't always the same payment.
  var alongside = 0
  // What a card owes in all, when `amount` is a smaller payment made every month.
  var balance: Int? = nil

  // The payment already in the plan that this looks like, often typed in before a bank was
  // connected. `follows` puts the bank's amount and dates on that one instead of adding this.
  struct Twin: Equatable {
    let id: UUID
    let name: String
    let amount: Int
    // What the bank calls it, and what to ask when nobody can be sure.
    let found: String
    let question: String
    // Another planned payment fits this one, or another payment fits the plan.
    var rival: String? = nil
  }
  fileprivate(set) var twin: Twin? = nil
  fileprivate(set) var follows = false
  // Someone said it isn't the planned payment.
  var isAnother = false

  func following(_ on: Bool) -> PaymentSuggestion {
    guard let twin else { return self }
    var item = self
    item.follows = on
    if on && name == twin.found { item.name = twin.name }
    if !on && name == twin.name { item.name = twin.found }
    let planned = twin.amount == amount ? "" : " at \(twin.amount.usd)"
    item.note = on ? "Already planned\(planned). Follows \(twin.found) at your bank." : twin.question
    return item
  }

  // "Keep mine". The planned one stays as it is, and this is still the bank's copy of it,
  // unless someone said it's a different payment.
  func leftOut(another: Bool = false) -> PaymentSuggestion {
    var item = following(false)
    item.included = false
    item.uncertain = false
    item.reviewedTransfer = account != nil
    item.isAnother = another
    return item
  }

  // One paycheck doesn't say when the next one comes, so a yes isn't enough.
  var needsDates: Bool { kind == .income && uncertain && history.count == 1 && twin == nil }

  // How someone chose to pay a card in review. Nil keeps our estimate.
  fileprivate(set) var payoff: CardPayoff? = nil

  // What saving the review keeps for the card. A set amount each month stays with the card, so
  // it stops once the card is paid off and is never a bill on top of the purchases it pays for.
  var cardChoice: CardPayoff? {
    payoff ?? (frequency == .monthly && amount > 0 ? .fixed(amount) : nil)
  }

  func paying(_ choice: CardPayoff) -> PaymentSuggestion {
    var item = self
    let owed = balance ?? amount
    item.payoff = choice
    item.variable = false
    item.note = nil
    switch choice {
    case .full:
      item.amount = owed
      item.balance = nil
      item.frequency = .once
    case .fixed(let cents):
      item.amount = cents
      item.balance = owed
      item.frequency = .monthly
    }
    return item
  }

  // This account's side of the payment. Savings also keep the matching deposits.
  fileprivate var ownRows: [BankTransaction] {
    history.filter { ($0.amount > 0) == (kind == .income) }
  }

  // Who the bank says this is. It stays the same when someone gives it another name.
  var merchant: String? {
    let rows = ownRows
    guard let key = rows.last?.merchant, !key.isEmpty, rows.allSatisfy({ $0.merchant == key })
    else { return nil }
    return key
  }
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
    var fromChecking = [BankTransaction]()

    // 1. Checking patterns: income, savings set-asides, bills, and uncertain items.
    if !checkingIDs.isEmpty {
      let checkingRows = activePosted.filter { row in
        checkingIDs.contains(row.account)
          && !cardPairings.matchedCheckingIDs.contains(row.id)
          && !savingsPairings.inflowFromSavingsIDs.contains(row.id)
          && loanPairings.inflows[row.id] == nil
          && !transfers.contains(row.id)
      }
      fromChecking = checkingRows
      let matchedCardCheckingPayments = cardPairings.checkingPaymentsByCard.values.flatMap { $0 }
      var planned = Set<String>()
      var checking = detectCheckingSuggestions(
        rows: checkingRows,
        savings: savingsPairings,
        loanPayments: loanPairings.outflows,
        matchedCardPayments: matchedCardCheckingPayments,
        planned: &planned,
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
      savingsProgress.planned.formUnion(planned.compactMap { savingsPairings.links[$0]?.account })
      let covered = planned.union(checking.flatMap { $0.history.map(\.id) })
      let uncovered = checkingRows.filter {
        $0.amount < 0 && !covered.contains($0.id) && savingsPairings.links[$0.id] != nil
      }
      checking += detectSavingsTransfers(
        rows: uncovered, all: checkingRows, links: savingsPairings.links, existing: checking,
        today: currentDay, progress: &savingsProgress)
      result += checking
    }

    // 2. Recurring card purchases -> Plan.rules reserves.
    let chargeMerchants = Dictionary(
      feed.records.values.compactMap { record in
        record.chargeID.map { ($0, record.transaction.merchant) }
      }, uniquingKeysWith: { first, _ in first })
    for (accountID, card) in cardByAccount.sorted(by: { $0.key < $1.key }) {
      let cardPurchases = activePosted.filter {
        $0.account == accountID && $0.amount < 0 && !$0.payment && !isCardNonPurchaseFee($0.name)
      }
      let cardPendingPurchases = pendingRows.filter {
        $0.account == accountID && $0.amount < 0 && !$0.payment
      }
      let cardRefunds = activePosted.filter {
        $0.account == accountID && $0.amount > 0 && !isCardAccountPayment($0)
      }
      result += detectCardReserveSuggestions(
        purchases: cardPurchases,
        pendingPurchases: cardPendingPurchases,
        refunds: cardRefunds,
        card: card,
        merchants: chargeMerchants,
        today: currentDay)
    }

    matchPlanned(
      &result, checking: fromChecking,
      cards: activePosted.filter { cardByAccount[$0.account] != nil && $0.amount < 0 && !$0.payment })

    // 3. Mapped card payoff estimates (posted issuer balance + pending holds).
    let mappedCards = cards.filter { cardByAccount.values.contains($0) }
    let forecasts = mappedCards.isEmpty ? [:] : CardForecast.all(self)
    for card in mappedCards {
      let outstanding = max(0, saturatingAdd(self.posted(card), self.pending(card)))
      guard outstanding > 0 else { continue }
      let accountIDs = Set(cardByAccount.filter { $0.value == card }.map(\.key))
      // Checking and the card can report a payment days apart. The newest one counts.
      let cardCredits = activePosted.filter {
        accountIDs.contains($0.account) && $0.amount > 0 && isCardAccountPayment($0)
          && !cardPairings.matchedCardIDs.contains($0.id)
      }
      let evidence = ((cardPairings.checkingPaymentsByCard[card] ?? []) + cardCredits)
        .sorted(by: chronological)
      result.append(
        payoffSuggestion(
          card, outstanding: outstanding, set: forecasts[card]?.repeated, evidence: evidence,
          today: currentDay))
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
        account: id, name: accountLabel(id),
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

  private func payoffSuggestion(
    _ card: Card, outstanding: Int, set: Int?, evidence: [BankTransaction], today: Date
  ) -> PaymentSuggestion {
    let amounts = evidence.compactMap { safeMagnitude($0.amount) }
    let known = paymentDay[card] ?? evidence.last.map { dayOfMonth($0.date) }
    var date = payoffPickerDate(day: known ?? 21, from: today)
    if let last = evidence.last,
      coversCard(due: date, paid: last.date, amount: last.amount, left: outstanding)
    {
      date = payoffPickerDate(day: known ?? 21, from: date.plus(1))
    }
    var item = PaymentSuggestion(
      kind: .payoff,
      name: "\(cardName(card)) payment",
      amount: outstanding,
      date: date,
      frequency: .once,
      included: !manualSchedules.contains(card),
      uncertain: known == nil,
      history: evidence,
      card: card,
      variable: Set(amounts).count > 1 || amounts.isEmpty,
      note: known == nil ? "We don’t know when this card is due. Pick the date you pay it." : nil)
    // Paying the same amount while more stays on the card is paying it down, not off. Without
    // the card's own rows nobody can tell, so expect the full balance.
    if let set, set < outstanding {
      let unsure = item.note
      item = item.paying(.fixed(set))
      item.payoff = nil
      item.note = unsure ?? (cardPayoffs?[card] == nil
        ? "Your last two payments were \(set.usd). We planned that instead of the full \(outstanding.usd)."
        : "You chose this instead of the full \(outstanding.usd).")
    }
    return item
  }

  // A new budget starts partway through a month. Pay and bills already behind it still belong
  // to this period, or a month's income would look like zero until the next payday.
  func earlierDates(_ rule: Rule) -> [Date] {
    let current = cal.startOfDay(for: today)
    guard !isDemo, !feed.checkingLinked, rule.start >= current else { return [] }
    let earlier = rule.slots(
      from: cal.startOfDay(for: periodStart), through: rule.start.plus(-1))
    // Skipping a payment between today and the next date means the pattern doesn't fit.
    return earlier.allSatisfy { $0 < current } ? earlier : []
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
    let priorRules = rules
    // A row that belongs to one suggestion never counts for another from the same payee.
    var owner = [String: UUID]()
    for item in suggestions { for row in item.history { owner[row.id] = item.id } }
    var followed = Set<UUID>()
    for suggestion in suggestions {
      let taken = Set(owner.filter { $0.value != suggestion.id }.keys)
      switch suggestion.kind {
      case .payoff:
        guard let card = suggestion.card, cards.contains(card) else { continue }
        if suggestion.included {
          // An unconfirmed guess still holds the money, but it isn't saved as the due date.
          if !suggestion.uncertain {
            paymentDay[card] = min(31, max(1, dayOfMonth(cal.startOfDay(for: suggestion.date))))
          }
          manualSchedules.remove(card)
          if let choice = suggestion.cardChoice {
            cardPayoffs = (cardPayoffs ?? [:]).merging([card: choice]) { $1 }
          }
        } else {
          manualSchedules.insert(card)
        }

      case .income, .bill, .savings:
        // The planned one stays as it is, but the bank's payments are still this one. Unless
        // they could be another one's, which would give it the wrong name.
        if !suggestion.included, !suggestion.uncertain, !suggestion.isAnother,
          let twin = suggestion.twin, twin.rival == nil,
          let i = schedules.firstIndex(where: { $0.id == twin.id })
        {
          schedules[i].rule.merchant = suggestion.merchant
        }
        guard suggestion.included && !(suggestion.kind == .income && suggestion.uncertain) else {
          continue
        }
        let name = cleanDisplayName(suggestion.name)
        guard !name.isEmpty, suggestion.amount > 0 else { continue }
        let signedAmount = suggestion.kind == .income ? suggestion.amount : -suggestion.amount
        let requested = cal.startOfDay(for: suggestion.date)

        let account = suggestion.incomeAccount
        if feed.checkingLinked {
          // Linked checking already imported current-period posted actuals via receiveBank.
          // Schedule only upcoming occurrences so past entries never inflate or double count.
          guard
            var start = upcomingStart(
              from: requested, frequency: suggestion.frequency, today: currentDay)
          else { continue }

          if hasMatchingPostedChecking(
            suggestion,
            name: name,
            signedAmount: signedAmount,
            occurrenceDate: start,
            taken: taken,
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

          if suggestion.follows, let twin = suggestion.twin, followed.insert(twin.id).inserted,
            follow(suggestion, amount: signedAmount, start: start)
          {
            continue
          }
          guard
            !hasEquivalentSchedule(
              as: suggestion, named: name, in: priorSchedules, account: account,
              signedAmount: signedAmount, start: start)
          else { continue }

          let rule = Rule(
            name: name,
            amount: signedAmount,
            start: requested,
            frequency: suggestion.frequency,
            until: Rule.never,
            active: true,
            ends: false,
            merchant: suggestion.merchant
          ).starting(on: start)
          schedules.append(
            CashSchedule(
              rule: rule, incomeAccount: account,
              saveToBank: suggestion.kind == .savings ? suggestion.account : nil,
              paysLoan: suggestion.kind == .bill ? suggestion.loan : nil))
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
              as: suggestion, named: name, in: priorSchedules, account: account,
              signedAmount: signedAmount, start: start)
          else { continue }

          let rule = Rule(
            name: name,
            amount: signedAmount,
            start: requested,
            frequency: suggestion.frequency,
            until: Rule.never,
            active: true,
            ends: false,
            merchant: suggestion.merchant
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
        let takenCharges = Set(taken.compactMap { feed.records[$0]?.chargeID })
        if hasMatchingPeriodCharge(
          suggestion,
          name: name,
          occurrenceDate: start,
          historyChargeIDs: historyChargeIDs,
          in: activeCharges.filter { charge in !takenCharges.contains(charge.id) },
          periodStart: periodFloor,
          today: currentDay)
        {
          guard
            let next = nextOccurrenceAfter(
              start, anchor: requested, frequency: suggestion.frequency)
          else { continue }
          start = next
        }

        if suggestion.follows, let twin = suggestion.twin, followed.insert(twin.id).inserted,
          follow(suggestion, amount: suggestion.amount, start: start)
        {
          continue
        }
        guard
          !hasEquivalentRule(as: suggestion, named: name, in: priorRules, start: start)
        else { continue }

        rules.append(
          Rule(
            name: name,
            amount: suggestion.amount,
            start: requested,
            frequency: suggestion.frequency,
            until: max(limit, start),
            active: true,
            merchant: suggestion.merchant
          ).starting(on: start))
      }
    }
  }
}

// MARK: - Savings Transfers

private struct PlannedPayment {
  let rule: Rule
  var account: String? = nil
  // Money set aside, not a bill.
  var saves = false
  // A planned purchase, paid with a card.
  var onCard = false
}

extension CashSchedule {
  fileprivate var saves: Bool {
    saveTo != nil || saveToBank != nil || (rule.amount < 0 && isSavingsDescription(rule.name))
  }
}

extension PaymentSuggestion {
  // `rival` is another plan it could be, and `also` another payment that could be this plan.
  private mutating func pair(with rule: Rule, or rival: String? = nil, also: String? = nil) {
    let what =
      switch kind {
      case .income: ownRows.contains { isPayrollDescription($0.wording) } ? "a paycheck" : "income"
      case .bill: "a bill"
      default: "a payment"
      }
    let amount = safeMagnitude(rule.amount) ?? 0
    let planned = "\(rule.name), \(amount.usd) \(rule.frequency.rawValue.lowercased())"
    // Keep any other reason to ask.
    let doubt = included || needsDates ? nil : note
    twin = Twin(
      id: rule.id, name: rule.name, amount: amount, found: name,
      question: [
        "You already have \(what) like this: \(planned).",
        rival.map { "It could also be \($0)." }, also.map { "So could \($0)." }, doubt,
      ].compactMap { $0 }.joined(separator: " "), rival: rival ?? also)
  }

  // Surely the planned payment, so the plan's one follows the bank.
  fileprivate mutating func follow(_ rule: Rule, today: Date) {
    pair(with: rule)
    self = following(true)
    included = true
    uncertain = false
    // One payment, or two halves of a month, say less about the dates than the plan does.
    if ownRows.count == 1 || rule.frequency == .twice,
      let next = rule.first(after: today, inclusive: true)
    {
      frequency = rule.frequency
      date = next
    }
  }

  // Maybe the planned payment. Counting both would be worse than asking.
  fileprivate mutating func ask(about rule: Rule, or rival: String? = nil, also: String? = nil) {
    pair(with: rule, or: rival, also: also)
    self = following(false)
    included = false
    uncertain = true
  }
}

// How well a planned payment fits one found at the bank.
private enum Fit: Int {
  case sure, likely, possible
}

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
      let wording = item.history.last?.wording ?? item.name
      let transferLike =
        isSavingsDescription(wording)
        || (income ? isSelfOrAmbiguousInflowTransfer(wording) : isAmbiguousOutflowTransfer(wording))
      let strong = linked.contains { $0.evidence == .exact || $0.evidence == .ambiguous }
      guard strong || transferLike || linked.count >= 2 else { continue }
      let counts = Dictionary(grouping: linked, by: \.account).mapValues(\.count)
      let account = counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
        .first!.key
      let name = accountLabel(account)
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
    all checking: [BankTransaction],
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
      let exact = mine.filter { links[$0.id]?.evidence == .exact }
      for series in repeatingSeries(exact, .confirmed) where !series.isTwoAmounts {
        used.formUnion(series.rows.map(\.id))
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
          || isSavingsDescription(row.wording) || isAmbiguousOutflowTransfer(row.wording)
      }
      guard let last = evidence.last else { continue }
      guard daysBetween(last.date, today) <= 62 else {
        progress.stopped.insert(account)
        continue
      }
      // The account may have shared only its latest deposits. Checking remembers more.
      let alike = checking.filter { $0.amount == last.amount && $0.merchant == last.merchant }
      if let item = savingsReviewSuggestion(
        evidence, seen: alike.count, account: account, links: links, today: today)
      {
        result.append(item)
      }
    }
    return result
  }

  private func savingsSeriesSuggestion(
    _ series: PaymentSeries, account: String, links: [String: SavingsLink], today: Date
  ) -> SavingsSeriesOutcome {
    let rows = series.rows
    let frequency = series.frequency
    guard let next = upcomingDate(for: series, today: today) else { return .stopped }
    let (amount, averaged) = expectedAmount(rows, .confirmed)
    guard rows.allSatisfy({ safeMagnitude($0.amount) != nil }), amount > 0 else { return .stopped }
    let shared = sharedDescription(rows)
    let name = shared ?? "Transfer to \(matchedAccountName(account))"
    let planned = schedules.contains {
      $0.rule.amount < 0 && isPlanned($0.rule, as: rows, named: name)
        && cadenceAligned(existing: $0.rule, with: next, frequency: frequency)
    }
    if planned { return .planned }
    // The live budget matches bank rows to schedules by name. Without a description that
    // future rows share, include the transfer only after the user confirms it.
    let matchable = shared != nil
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
        variable: averaged,
        account: account,
        note: matchable
          ? nil
          : "Checking describes these transfers differently each time. Use the name on your next statement."
      ))
  }

  private func savingsReviewSuggestion(
    _ rows: [BankTransaction], seen: Int, account: String, links: [String: SavingsLink],
    today: Date
  ) -> PaymentSuggestion? {
    guard let last = rows.last else { return nil }
    let values = rows.compactMap { safeMagnitude($0.amount) }
    guard values.count == rows.count else { return nil }
    var frequency = Frequency.once
    var date = max(today, cal.date(byAdding: .month, value: 1, to: last.date) ?? today)
    var amount = values.last ?? 0
    var averaged = Set(values).count > 1
    if rows.count >= 2, let detected = detectFrequency(rows.map(\.date)),
      let next = upcomingDate(for: PaymentSeries(rows: rows, frequency: detected), today: today)
    {
      frequency = detected
      date = next
      (amount, averaged) = expectedAmount(rows, .confirmed)
    }
    guard amount > 0 else { return nil }

    let kinds = Set(rows.compactMap { links[$0.id]?.evidence })
    var reasons = [String]()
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
    if rows.count == 1 && seen > 1 {
      reasons.append(
        "Checking shows \(seen) payments like this. Only one appears in \(accountLabel(account)).")
    } else if rows.count == 1 {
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
      variable: averaged,
      account: account,
      note: reasons.prefix(2).joined(separator: " "))
  }

  // For sentences. The names of payments keep the bank's text, so saved ones still match.
  fileprivate func accountLabel(_ id: String) -> String {
    guard let account = feed.accounts.first(where: { $0.id == id }) else { return "the selected account" }
    // Two banks can both call an account "Savings". Say which bank then.
    let clash = feed.accounts.contains { $0.id != id && $0.label == account.label }
    return clash ? "\(account.bankLabel) · \(account.label)" : account.label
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
  let names = rows.map { cleanDisplayName($0.title) }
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
      && follows == other.follows
      && reviewedTransfer == other.reviewedTransfer && payoff == other.payoff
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
  var merchant: String?
  var activity: Set<String>

  init(_ item: PaymentSuggestion, card: Card?, lost: Bool = false) {
    kind = item.kind
    name = normalizedRecurringName(item.name)
    self.card = card
    self.lost = lost
    frequency = item.frequency
    amount = item.amount
    incomeAccount = item.incomeAccount
    merchant = item.merchant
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
    return isNamed(like: other)
  }

  // The payee is the same, whatever the payment is called.
  func isNamed(like other: ReviewKey) -> Bool {
    (!name.isEmpty && name == other.name) || (merchant != nil && merchant == other.merchant)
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
          $0.isNamed(like: probe) && $0.incomeAccount != nil
            && $0.incomeAccount != probe.incomeAccount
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
        merged.twin = found.twin
        if found.twin == nil { merged.follows = false }
        merged = merged.following(merged.follows)
        // A decision made before the bank evidence became ambiguous cannot
        // confirm it. Keep edits, but ask again when uncertainty first appears.
        // A card's balance is owed either way, so only its day can be in doubt.
        if found.uncertain && base?.uncertain == false && merged.included && found.kind != .payoff {
          merged.included = false
          merged.uncertain = true
        }
        if found.kind == .payoff {
          // The card balance sets a payoff. The user sets its day and inclusion, and can choose
          // to pay it all or a set amount.
          let paid = item.payoff.map(found.paying) ?? found
          merged.name = paid.name
          merged.amount = paid.amount
          merged.frequency = paid.frequency
          merged.balance = paid.balance
          merged.variable = paid.variable
          merged.note = paid.note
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
  var matchedCardIDs = Set<String>()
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
  // The oldest row each savings account shared. Earlier transfers can't be confirmed.
  var since = [String: Date]()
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

  // The plan's payment and these bank rows are the same thing. Earlier versions saved the
  // bank's raw text as the name, and anyone can rename a payment.
  private func isPlanned(_ rule: Rule, as rows: [BankTransaction], named name: String) -> Bool {
    if let merchant = rule.merchant, rows.contains(where: { $0.merchant == merchant }) {
      return true
    }
    let saved = Set([normalizedRecurringName(rule.name), BankName.key(rule.name, payee: nil)])
      .subtracting([""])
    if saved.contains(normalizedRecurringName(name)) { return true }
    let mask = BankName.mask(in: rule.name)
    return rows.contains { row in
      if let mask, let other = BankName.mask(in: row.name), mask != other { return false }
      return row.isKnown(as: saved)
    }
  }

  // Leave out what the plan already has. Each planned payment covers one of a payee's
  // payments, the closest in date and amount, so a second real one still shows. Bank rows of
  // the ones left out go in `planned`.
  private func unplanned(
    _ found: [PaymentSuggestion], in plans: [(rule: Rule, account: String?)],
    planned: inout Set<String>
  ) -> [PaymentSuggestion] {
    guard !found.isEmpty, !plans.isEmpty else { return found }
    let mine = plans.filter { plan in
      found.contains {
        isPlanned(plan.rule, as: $0.ownRows, named: $0.name)
          && isSameAccount(plan.account, $0.incomeAccount)
      }
    }.map(\.rule)
    guard !mine.isEmpty else { return found }
    func aligned(_ rule: Rule, _ item: PaymentSuggestion) -> Bool {
      cadenceAligned(existing: rule, with: item.date, frequency: item.frequency)
    }
    // One planned payment can stand for several that leave together.
    let total = found.reduce(0) { saturatingAdd($0, $1.amount) }
    if found.count > 1, Set(found.map(\.date)).count == 1,
      mine.contains(where: { safeMagnitude($0.amount) == total && aligned($0, found[0]) })
    {
      planned.formUnion(found.flatMap { $0.history.map(\.id) })
      return []
    }
    let single = mine.count == 1 && found.count == 1
    func covers(_ rule: Rule, _ item: PaymentSuggestion, _ level: Int) -> Bool {
      guard isPlanned(rule, as: item.ownRows, named: item.name) else { return false }
      let exact = safeMagnitude(rule.amount) == item.amount
      switch level {
      case 0: return exact && aligned(rule, item)
      case 1: return isSimilar(rule.amount, item.amount) && aligned(rule, item)
      // Dates move, and people change them. That doesn't make it another payment.
      default:
        return rule.frequency != .once && isSameRhythm(rule.frequency, found: item.frequency)
          && (exact || (single && isSimilar(rule.amount, item.amount)))
      }
    }
    var left = found
    var covered = [PaymentSuggestion]()
    // Twice a month looks like two monthly payments.
    var room = mine.map { $0.frequency == .twice ? 2 : 1 }
    for level in 0..<3 {
      for (i, rule) in mine.enumerated() {
        let amount = safeMagnitude(rule.amount) ?? 0
        while room[i] > 0,
          let next = left.indices.filter({ covers(rule, left[$0], level) })
            .min(by: { abs(left[$0].amount - amount) < abs(left[$1].amount - amount) })
        {
          covered.append(left.remove(at: next))
          room[i] -= 1
        }
      }
    }
    planned.formUnion(covered.flatMap { $0.history.map(\.id) })
    for i in left.indices {
      left[i].alongside = covered.filter {
        $0.amount == left[i].amount && $0.frequency == left[i].frequency
      }.count
      // Someone can plan biweekly pay by the month. Don't add it twice without asking.
      let odd = mine.indices.first {
        room[$0] > 0 && mine[$0].frequency != .once
          && safeMagnitude(mine[$0].amount) == left[i].amount
      }
      if let odd, left[i].included { left[i].ask(about: mine[odd]) }
    }
    return left
  }

  // A person can type "Rent" long before the bank calls it "Oak Street Homes". Compare what was
  // found with planned payments nobody has seen at the bank. When only one can be the same, it
  // follows the bank. When it only may be, ask, so a payment never counts twice by itself.
  private func matchPlanned(
    _ found: inout [PaymentSuggestion], checking: [BankTransaction], cards: [BankTransaction]
  ) {
    func unseen(_ rule: Rule, in rows: [BankTransaction]) -> Bool {
      rule.merchant == nil && rule.frequency != .once && rule.active && rule.until >= today
        && !rows.contains { isPlanned(rule, as: [$0], named: "") }
    }
    let plans =
      schedules.filter { $0.rule.amount != 0 && unseen($0.rule, in: checking) }
      .map { PlannedPayment(rule: $0.rule, account: $0.incomeAccount, saves: $0.saves) }
      + rules.filter { $0.amount > 0 && unseen($0, in: cards) }
      .map { PlannedPayment(rule: $0, onCard: true) }
    guard !plans.isEmpty else { return }
    joinHalves(&found, of: plans)

    struct Pair {
      let item: Int
      let plan: Int
      let fit: Fit
      let gap: Double
      var order: (Int, Double) { (fit == .sure ? 0 : 1, gap) }
    }
    var pairs = [Pair]()
    for i in found.indices where found[i].twin == nil && found[i].kind != .payoff {
      for (j, plan) in plans.enumerated() {
        guard let fit = isSame(plan, found[i]) else { continue }
        let amount = Double(safeMagnitude(plan.rule.amount) ?? 0)
        pairs.append(
          Pair(item: i, plan: j, fit: fit, gap: abs(amount - Double(found[i].amount)) / amount))
      }
    }
    // Another plan this could be, when nothing else at the bank fits that plan better.
    func rival(of pair: Pair) -> String? {
      pairs.first { other in
        other.item == pair.item && other.plan != pair.plan
          && other.fit.rawValue <= max(pair.fit.rawValue, Fit.likely.rawValue)
          && !pairs.contains {
            $0.plan == other.plan && $0.item != other.item && $0.order < other.order
          }
      }.map { plans[$0.plan].rule.name }
    }
    // The other way around: other payments at the bank that fit this plan, with no plan of
    // their own to go with.
    func others(for pair: Pair, taken: Set<Int> = []) -> [Pair] {
      func fits(_ other: Pair) -> Bool {
        other.fit.rawValue <= max(pair.fit.rawValue, Fit.likely.rawValue)
      }
      return pairs.filter { other in
        other.plan == pair.plan && other.item != pair.item && fits(other)
          && !pairs.contains {
            $0.item == other.item && $0.plan != other.plan && fits($0) && !taken.contains($0.plan)
          }
      }
    }
    let clear = pairs.filter { pair in
      pair.fit == .sure
        && pairs.filter {
          $0.fit == .sure && ($0.item == pair.item || $0.plan == pair.plan)
        }.count == 1
        // Pay that's only close to one plan can be someone else's.
        && (pair.gap == 0 || (rival(of: pair) == nil && others(for: pair).isEmpty))
    }
    for pair in clear { found[pair.item].follow(plans[pair.plan].rule, today: today) }
    let done = (Set(clear.map(\.item)), Set(clear.map(\.plan)))
    var open = pairs.filter { !done.0.contains($0.item) && !done.1.contains($0.plan) }
      .sorted { $0.order < $1.order }
    while let pair = open.first {
      let rule = plans[pair.plan].rule
      // Two for exactly the planned amount are worth the same, so asking about one is enough.
      let also =
        pair.gap == 0
        ? [] : others(for: pair, taken: done.1).filter { !done.0.contains($0.item) }
      let other = also.first.map { found[$0.item].name }
      found[pair.item].ask(about: rule, or: rival(of: pair), also: other)
      // Only one of them can be the planned one. Adding the rest unasked could count it twice.
      for other in also { found[other.item].ask(about: rule, also: found[pair.item].name) }
      let asked = Set(also.map(\.item) + [pair.item])
      open.removeAll { asked.contains($0.item) || $0.plan == pair.plan }
    }
  }

  // Whether a planned payment can be the one found at the bank. Nil when it can't.
  private func isSame(_ plan: PlannedPayment, _ item: PaymentSuggestion) -> Fit? {
    let rule = plan.rule
    let income = item.kind == .income
    guard let amount = safeMagnitude(rule.amount), amount > 0, (rule.amount > 0) == (income || plan.onCard),
      !(income && plan.onCard), isSameAccount(plan.account, item.incomeAccount)
    else { return nil }
    let exact = amount == item.amount
    if plan.onCard != (item.kind == .reserve) {
      // Someone can expect a card subscription to come out of checking.
      guard item.kind != .savings else { return nil }
      return isPlanned(rule, as: item.ownRows, named: item.name)
        || (exact && cadenceAligned(existing: rule, with: item.date, frequency: item.frequency))
        ? .possible : nil
    }
    func isNear(_ a: Int, _ b: Int, _ percent: Int) -> Bool {
      abs(a - b) <= max(a, b) / 100 * percent
    }
    // One payment has no rhythm yet, so see if it came on a day the plan expects.
    guard let last = item.ownRows.last else { return nil }
    let single = item.ownRows.count == 1 || item.frequency == .once
    let timed =
      single
      ? cadenceAligned(existing: rule, with: last.date, frequency: rule.frequency)
      : cadenceAligned(existing: rule, with: item.date, frequency: item.frequency)
    if timed, single || rule.frequency == item.frequency,
      exact || (income && isNear(amount, item.amount, 5)),
      item.included || item.needsDates, plan.saves == (item.kind == .savings)
    {
      return .sure
    }
    let rhythm = single || isSameRhythm(rule.frequency, found: item.frequency)
    if rhythm && (exact || (timed && isNear(amount, item.amount, 10))) { return .likely }
    // Few people have two paychecks, and many know theirs by the month or before taxes.
    let monthly = (rule.frequency.perMonth(amount), item.frequency.perMonth(item.amount))
    return income && ((rhythm && isSimilar(amount, item.amount)) || isNear(monthly.0, monthly.1, 25))
      ? .possible : nil
  }

  // Pay on the 1st and the 15th looks like two monthly deposits. Planned as twice a month,
  // it's one paycheck.
  private func joinHalves(_ found: inout [PaymentSuggestion], of plans: [PlannedPayment]) {
    for plan in plans where plan.rule.frequency == .twice {
      let halves = found.filter {
        $0.included && $0.frequency == .monthly && $0.merchant != nil && isSame(plan, $0) != nil
      }
      guard halves.count == 2, halves[0].merchant == halves[1].merchant,
        halves[0].kind == halves[1].kind, halves[0].amount == halves[1].amount,
        let i = found.firstIndex(where: { $0.id == halves[0].id })
      else { continue }
      found[i].history = (halves[0].history + halves[1].history).sorted(by: chronological)
      found[i].frequency = .twice
      found[i].date = min(halves[0].date, halves[1].date)
      found.removeAll { $0.id == halves[1].id }
    }
  }

  private func isSameAccount(_ planned: String?, _ account: String?) -> Bool {
    guard let account, let planned, feed.checkingIDs.contains(planned) else { return true }
    return planned == account
  }

  // Give a planned payment the bank's name for it, amount and dates. It keeps its own name,
  // and what was already paid stays as it was. False when it's no longer in the plan.
  private mutating func follow(_ item: PaymentSuggestion, amount: Int, start: Date) -> Bool {
    guard let twin = item.twin else { return false }
    func updated(_ old: Rule) -> Rule {
      var rule = old
      // The same days, so keep a second payday or the 31st.
      if old.frequency != item.frequency || !old.lands(near: start, within: 0) {
        rule.frequency = item.frequency
        rule.start = cal.startOfDay(for: item.date)
        rule.monthDays = nil
      }
      rule = rule.starting(on: start)
      rule.name = cleanDisplayName(item.name)
      rule.amount = amount
      rule.merchant = item.merchant
      rule.until = max(rule.until, start)
      return rule
    }
    if item.kind == .reserve, let i = rules.firstIndex(where: { $0.id == twin.id }) {
      rules[i] = updated(rules[i])
      return true
    }
    if item.kind != .reserve, let i = schedules.firstIndex(where: { $0.id == twin.id }) {
      // The part that's over needs the bank's name too, so entries it already has still match.
      schedules[i].rule.merchant = item.merchant
      var edited = schedules[i]
      edited.rule = updated(edited.rule)
      edited.incomeAccount = item.incomeAccount ?? edited.incomeAccount
      if item.kind == .savings && edited.saveTo == nil { edited.saveToBank = item.account }
      if item.kind == .bill { edited.paysLoan = item.loan ?? edited.paysLoan }
      saveSchedule(edited)
      return true
    }
    // It's paid another way than planned, by card or from checking. The new one takes over.
    if rules.contains(where: { $0.id == twin.id }) {
      rules.removeAll { $0.id == twin.id }
      for i in charges.indices where charges[i].match?.hasPrefix(twin.id.uuidString) == true {
        charges[i].match = nil
      }
    } else {
      removeSchedule(twin.id)
    }
    return false
  }

  private func hasEquivalentSchedule(
    as item: PaymentSuggestion, named name: String, in schedules: [CashSchedule],
    account: String?, signedAmount: Int, start: Date
  ) -> Bool {
    schedules.filter {
      matchesIncomeAccount($0, account) && $0.rule.amount == signedAmount
        && isPlanned($0.rule, as: item.ownRows, named: name)
        && cadenceAligned(existing: $0.rule, with: start, frequency: item.frequency)
    }.count > item.alongside
  }

  private func hasEquivalentRule(
    as item: PaymentSuggestion, named name: String, in rules: [Rule], start: Date
  ) -> Bool {
    rules.filter {
      $0.amount == item.amount && isPlanned($0, as: item.ownRows, named: name)
        && cadenceAligned(existing: $0, with: start, frequency: item.frequency)
    }.count > item.alongside
  }

  // When this is due next, or nil once it has stopped. A bank that updates once a month
  // can't show a payment yet, so silence only counts up to its last update.
  private func upcomingDate(for series: PaymentSeries, today: Date) -> Date? {
    guard let last = series.rows.last, let due = series.nextDue else { return nil }
    let updated = feed.accounts.first { $0.id == last.account }.map { cal.startOfDay(for: $0.updated) }
    let known = min(today, max(updated ?? today, last.date, today.plus(-35)))
    guard due >= known.plus(-series.grace) else { return nil }
    if due >= today.plus(-series.grace) { return max(today, due) }
    return upcomingStart(from: due, frequency: series.frequency, today: today)
  }

  // The bank can already have the next payment, in rows this series didn't get. `taken` are
  // the payee's other payments.
  private func upcomingDate(
    for series: PaymentSeries, taken: Set<String>, posted: [BankTransaction], today: Date
  ) -> Date? {
    guard let last = series.rows.last, let next = upcomingDate(for: series, today: today)
    else { return nil }
    let floor = cal.startOfDay(for: periodStart)
    let reach = occurrenceTolerance(for: series.frequency)
    let arrived = posted.contains { row in
      let day = cal.startOfDay(for: row.date)
      return day >= floor && day <= today && day > last.date
        && row.amount.signum() == last.amount.signum() && !taken.contains(row.id)
        && (row.amount == last.amount || (taken.isEmpty && isSimilar(row.amount, last.amount)))
        && row.merchant == last.merchant && abs(daysBetween(day, next)) <= reach
    }
    return arrived
      ? nextOccurrenceAfter(next, anchor: next, frequency: series.frequency) ?? next : next
  }

  private func detectCheckingSuggestions(
    rows: [BankTransaction],
    savings: SavingsPairings,
    loanPayments: [String: String],
    matchedCardPayments: [BankTransaction],
    planned: inout Set<String>,
    today: Date
  ) -> [PaymentSuggestion] {
    let split = feed.checkingIDs.count > 1
    let grouped = Dictionary(grouping: rows) {
      CheckingGroupKey(
        name: $0.merchant, inflow: $0.amount > 0,
        account: split && $0.amount > 0 ? $0.account : nil)
    }
    let posted = feed.checkingTransactions.filter { !$0.pending }
    let plans = schedules.filter { $0.rule.amount != 0 }.map { ($0.rule, $0.incomeAccount) }
    var suggestions = [PaymentSuggestion]()

    for key in grouped.keys.sorted(by: {
      ($0.name, $0.inflow ? 0 : 1, $0.account ?? "") < ($1.name, $1.inflow ? 0 : 1, $1.account ?? "")
    }) {
      let list = grouped[key]!.sorted(by: chronological)
      let found =
        key.inflow
        ? detectCheckingInflow(list, posted: posted, today: today)
        : detectCheckingOutflows(
          list, savings: savings, loanPayments: loanPayments,
          matchedCardPayments: matchedCardPayments, posted: posted, today: today)
      suggestions += unplanned(
        found, in: plans.filter { ($0.0.amount > 0) == key.inflow }, planned: &planned)
    }
    return suggestions
  }

  // Someone's pay, expense repayments and refunds can come from one place. Each kind is judged
  // by its own rows.
  private func detectCheckingInflow(
    _ list: [BankTransaction], posted: [BankTransaction], today: Date
  ) -> [PaymentSuggestion] {
    let kinds = Dictionary(grouping: list, by: \.inflow)
    return [Inflow.pay, .repaid, .transfer].flatMap { kind -> [PaymentSuggestion] in
      let others = Set(list.filter { $0.inflow != kind }.map(\.id))
      return detectInflow(
        kinds[kind] ?? [], kind, posted: posted.filter { !others.contains($0.id) }, today: today)
    }
  }

  private func detectInflow(
    _ list: [BankTransaction], _ kind: Inflow, posted: [BankTransaction], today: Date
  ) -> [PaymentSuggestion] {
    guard let last = list.last, list.allSatisfy({ safeMagnitude($0.amount) != nil }) else {
      return []
    }
    let paychecks = kind == .pay ? list.filter { isPayrollDescription($0.wording) } : []
    // Money from an app or paid back by someone may not come again, so it waits for a yes.
    var doubt: String?
    switch kind {
    case .transfer:
      guard let app = paymentAppName(last.wording) else { return [] }
      doubt = "This comes through \(app). Include it only if you can count on it."
    case .repaid:
      doubt = "This looks like money paid back to you. Include it only if you can count on it."
    case .pay, .refund: break
    }

    func suggest(
      _ rows: [BankTransaction], _ amount: Int, _ date: Date, _ frequency: Frequency,
      variable: Bool = false, note: String? = nil, sure: Bool
    ) -> PaymentSuggestion {
      PaymentSuggestion(
        kind: .income, name: suggestedDisplayName(for: rows), amount: amount, date: date,
        frequency: frequency, included: sure, uncertain: !sure, history: rows, card: nil,
        variable: variable, note: note)
    }

    let series = repeatingSeries(
      list, !paychecks.isEmpty ? .confirmed : doubt == nil ? .payment : .purchase)
    if series.isEmpty {
      // Pay with no rhythm yet. Ask for the next date instead of saying nothing.
      guard let last = paychecks.last, daysBetween(last.date, today) <= 35,
        last.amount >= smallestIncome,
        !schedules.contains(where: {
          $0.rule.amount > 0 && matchesIncomeAccount($0, last.account)
            && isPlanned($0.rule, as: list, named: suggestedDisplayName(for: list))
        })
      else { return [] }
      return [
        suggest(
          [last], last.amount, max(today, last.date.plus(14)), .biweekly,
          note: paychecks.count == 1
            ? "We found only one paycheck." : "We couldn’t tell how often this comes.",
          sure: false)
      ]
    }
    return series.compactMap { part in
      let (amount, averaged) = expectedAmount(part.rows, .confirmed, income: true)
      if doubt != nil && (averaged || part.rows.count < 3) { return nil }
      let taken = Set(series.flatMap { $0.rows.map(\.id) }).subtracting(part.rows.map(\.id))
      guard amount >= smallestIncome,
        let next = upcomingDate(
          for: part, taken: taken, posted: posted.filter { $0.account == last.account },
          today: today)
      else { return nil }
      // Two deposits that aren't pay could be anything.
      let twice = part.rows.count == 2 && doubt == nil
        && !part.rows.contains { row in paychecks.contains { $0.id == row.id } }
      return suggest(
        part.rows, amount, next, part.frequency, variable: averaged,
        note: doubt ?? (twice ? "We’ve seen this only twice." : nil),
        sure: doubt == nil && !twice)
    }
  }

  private enum OutflowSource: Equatable {
    case loan(String), savings, unknown

    var isLoan: Bool { if case .loan = self { true } else { false } }
  }

  private func detectCheckingOutflows(
    _ list: [BankTransaction],
    savings: SavingsPairings,
    loanPayments: [String: String],
    matchedCardPayments: [BankTransaction],
    posted: [BankTransaction],
    today: Date
  ) -> [PaymentSuggestion] {
    guard list.count >= 2, let last = list.last else { return [] }
    let confirmed = savings.outflowToSavingsIDs
    // Shopping with a debit card needs more proof than a bill or a transfer.
    let bill = isBillDescription(last.wording)
    let transfer = isSavingsDescription(last.wording) || isAmbiguousOutflowTransfer(last.wording)
    let proof: Proof = bill || transfer ? .payment : .purchase
    var parts = [(series: PaymentSeries, source: OutflowSource)]()
    var rest = list
    func add(_ found: [PaymentSeries], _ source: OutflowSource) {
      for series in found where upcomingDate(for: series, today: today) != nil {
        // Two different amounts can be a bill, but not two transfers someone chose to make.
        let chosen = transfer || !bill || series.rows.contains { confirmed.contains($0.id) }
        if series.isTwoAmounts, chosen, !source.isLoan { continue }
        parts.append((series, source))
        let used = Set(series.rows.map(\.id))
        rest.removeAll { used.contains($0.id) }
      }
    }

    // 1. Loans. One name such as "Online Transfer" can repay two loans and fund savings.
    let loans = Set(list.compactMap { loanPayments[$0.id] })
    for loan in loans.sorted() {
      let proven = rest.filter { loanPayments[$0.id] == loan }
      let amounts = Set(proven.map(\.amount))
      // The loan may have shared less history than checking. When this pays only one loan,
      // equal payments are part of it, and so is a series that keeps a steady rhythm.
      let steady = !list.contains { confirmed.contains($0.id) }
        && detectFrequency(list.map(\.date)) != nil
      let rows =
        loans.count > 1
        ? proven
        : rest.filter {
          loanPayments[$0.id] == loan || steady
            || (amounts.contains($0.amount) && !confirmed.contains($0.id))
        }
      add(loanSeries(rows), .loan(loan))
      rest.removeAll { loanPayments[$0.id] == loan }
    }

    // 2. Savings. Keep each account's confirmed transfers as their own series. Checking often
    // describes transfers to different accounts the same way.
    let matched = rest.filter { confirmed.contains($0.id) }
    let accounts = Set(matched.compactMap { savings.links[$0.id]?.account })
    if accounts.count > 1 || (rhythm(rest, proof) == nil && matched.count < rest.count) {
      for account in accounts.sorted() {
        add(
          repeatingSeries(
            matched.filter { savings.links[$0.id]?.account == account }, .confirmed), .savings)
      }
      add(repeatingSeries(rest.filter { !confirmed.contains($0.id) }, proof), .unknown)
    }

    // 3. Everything else. A savings account that shared only its latest deposits confirms
    // just the newest of a longer series.
    add(repeatingSeries(rest, matched.isEmpty ? proof : .payment), .unknown)

    return parts.enumerated().compactMap { index, part in
      let rows = part.series.rows
      var source = part.source
      if source == .unknown {
        let hits = rows.filter { confirmed.contains($0.id) }
        // A transfer-like series with any confirmed deposit is savings. Other names need
        // most rows to match, so one coincidental deposit does not relabel a bill.
        let since = hits.first.flatMap { savings.links[$0.id]?.account }
          .flatMap { savings.since[$0] }
        let visible = rows.filter { $0.date >= (since ?? $0.date).plus(-5) }.count
        if !hits.isEmpty
          && (transfer || hits.count * 2 > rows.count
            || (hits.count >= 2 && hits.count * 2 > visible))
        {
          source = .savings
        }
      }
      var taken = Set(
        parts.enumerated().filter { $0.offset != index }
          .flatMap { $0.element.series.rows.map(\.id) })
      // Rows a known account explains aren't the next payment of anything else.
      if source == .unknown { taken.formUnion(confirmed) }
      return checkingOutflow(
        part.series, source: source, taken: taken, savings: savings,
        matchedCardPayments: matchedCardPayments, posted: posted, today: today)
    }
  }

  private func checkingOutflow(
    _ series: PaymentSeries, source: OutflowSource, taken: Set<String>, savings: SavingsPairings,
    matchedCardPayments: [BankTransaction], posted: [BankTransaction], today: Date
  ) -> PaymentSuggestion? {
    let rows = series.rows
    let frequency = series.frequency
    guard let last = rows.last, rows.allSatisfy({ safeMagnitude($0.amount) != nil }),
      let due = upcomingDate(for: series, today: today)
    else { return nil }
    // If a newer occurrence on this exact cadence already paired with a mapped card,
    // this series belongs to that linked card rather than an unlinked bill.
    let reach = occurrenceTolerance(for: frequency)
    if matchedCardPayments.contains(where: {
      $0.merchant == last.merchant && $0.date > last.date && abs(daysBetween($0.date, due)) <= reach
    }) {
      return nil
    }
    let (amount, averaged) = expectedAmount(rows, source == .unknown ? .payment : .confirmed)
    let name = suggestedDisplayName(for: rows)
    guard amount >= smallestBill, !name.isEmpty,
      let next = upcomingDate(for: series, taken: taken, posted: posted, today: today)
    else { return nil }

    var item = PaymentSuggestion(
      kind: .bill, name: name, amount: amount, date: next, frequency: frequency, history: rows,
      card: nil, variable: averaged)
    switch source {
    case .loan(let id):
      // Money confirmed to land in a chosen loan is a required bill from checking,
      // not a savings set-aside, an uncertain transfer or a card payment.
      item.loan = id
      item.note = "Matched to payments into \(accountLabel(id))."
      if series.wanders { item.note! += " The day changes, so check the next date." }
      return item
    case .unknown where !isSavingsDescription(last.wording):
      if isCheckingCardPayment(last) || isAmbiguousOutflowTransfer(last.wording) {
        item.included = false
        item.uncertain = true
      }
      return item
    case .savings, .unknown:
      item.kind = .savings
    }
    let exact = rows.filter { savings.outflowToSavingsIDs.contains($0.id) }
    let linked = Set((exact.isEmpty ? rows : exact).compactMap { savings.links[$0.id]?.account })
    item.account = linked.count == 1 ? linked.first : nil
    return item
  }

  private func detectCardReserveSuggestions(
    purchases: [BankTransaction],
    pendingPurchases: [BankTransaction],
    refunds: [BankTransaction],
    card: Card,
    merchants: [UUID: String],
    today: Date
  ) -> [PaymentSuggestion] {
    let grouped = Dictionary(grouping: purchases, by: \.merchant)
    let periodFloor = cal.startOfDay(for: periodStart)
    let reversedChargeIDs = Set(charges.compactMap(\.reversalOf))
    let cardCharges = charges.filter {
      $0.card == card && $0.amount > 0 && $0.reversalOf == nil && !reversedChargeIDs.contains($0.id)
    }
    let plans = rules.filter { $0.amount > 0 }.map { (rule: $0, account: String?.none) }
    var suggestions = [PaymentSuggestion]()
    var planned = Set<String>()

    for key in grouped.keys.sorted() {
      let list = grouped[key]!.sorted(by: chronological)
      guard list.count >= 2, list.allSatisfy({ safeMagnitude($0.amount) != nil }) else { continue }
      let series = repeatingSeries(list, .purchase)
      let found = series.compactMap { part -> PaymentSuggestion? in
        guard let last = part.rows.last, var nextDate = upcomingDate(for: part, today: today)
        else { return nil }
        // Late, with money back since the last charge: this was cancelled.
        if let due = part.nextDue, due < today,
          refunds.contains(where: { $0.merchant == key && $0.date > last.date })
        {
          return nil
        }
        let (gross, averaged) = expectedAmount(part.rows, .purchase)
        let reserveAmount =
          cardSplits[card].map { apportion(gross, weights: $0.weights)[Member.owner, default: 0] }
          ?? gross
        let displayName = suggestedDisplayName(for: part.rows)
        guard reserveAmount >= smallestBill, !displayName.isEmpty else { return nil }

        let reach = occurrenceTolerance(for: part.frequency)
        func isNext(_ date: Date, _ amount: Int) -> Bool {
          let day = cal.startOfDay(for: date)
          return day >= periodFloor && day > last.date && abs(daysBetween(day, nextDate)) <= reach
            && (amount == -last.amount || (series.count == 1 && isSimilar(amount, last.amount)))
        }
        let names = Set([key, normalizedRecurringName(last.name), normalizedRecurringName(last.title)])
        if cardCharges.contains(where: {
          (merchants[$0.id] == key || names.contains(normalizedRecurringName($0.name)))
            && isNext($0.purchaseDate, $0.amount)
        }) || pendingPurchases.contains(where: { $0.merchant == key && isNext($0.date, -$0.amount) }) {
          nextDate =
            nextOccurrenceAfter(nextDate, anchor: nextDate, frequency: part.frequency) ?? nextDate
        }
        return PaymentSuggestion(
          kind: .reserve, name: displayName, amount: reserveAmount, date: nextDate,
          frequency: part.frequency, history: part.rows, card: card, variable: averaged)
      }
      suggestions += unplanned(found, in: plans, planned: &planned)
    }
    return suggestions
  }
}

// MARK: - Repeating Series

// How sure a run of payments has to be before it counts as repeating.
private enum Proof {
  case purchase  // Anything could be shopping.
  case payment  // The bank's words read like a bill or a transfer.
  case confirmed  // Pay, or another account shows the other side.
}

private struct PaymentSeries {
  let rows: [BankTransaction]
  let frequency: Frequency
  var dates: [Date] { rows.map(\.date) }

  // One transfer, then a different one two weeks later, isn't a habit yet.
  var isTwoAmounts: Bool { rows.count == 2 && rows[0].amount != rows[1].amount }

  // Monthly, but not near the same day each time.
  var wanders: Bool { detectFrequency(dates) != frequency }

  // Unlike the last date, the usual one isn't thrown off by one late payment.
  var nextDue: Date? {
    guard wanders else { return nextDueDate(for: dates, frequency: frequency) }
    guard let first = rows.first?.date, let last = rows.last?.date else { return nil }
    let (offsets, months) = monthlyOffsets(dates)
    let usual = offsets.sorted()[(offsets.count - 1) / 2]
    let due = cal.date(byAdding: .month, value: months + 1, to: first)?.plus(usual)
    return due.flatMap { $0 > last ? $0 : cal.date(byAdding: .month, value: 1, to: $0) }
  }

  // How long after its date a payment can still be on its way.
  var grace: Int {
    let usual =
      switch frequency {
      case .once: 0
      case .weekly: 1
      case .biweekly, .twice: 2
      case .monthly, .four, .five, .quarterly, .semiannual, .yearly: 3
      }
    guard wanders else { return usual }
    let offsets = monthlyOffsets(dates).days.sorted()
    return usual + (offsets.last ?? 0) - offsets[(offsets.count - 1) / 2]
  }
}

// How far each payment lands from a steady month, counted from the first one.
private func monthlyOffsets(_ dates: [Date]) -> (days: [Int], months: Int) {
  guard let first = dates.first else { return ([], 0) }
  var month = 0
  var previous = first
  let days = dates.map { date in
    month += Int((Double(daysBetween(previous, date)) / 30.4).rounded())
    previous = date
    return daysBetween(cal.date(byAdding: .month, value: month, to: first) ?? date, date)
  }
  return (days, month)
}

private func rhythm(_ rows: [BankTransaction], _ proof: Proof) -> Frequency? {
  guard rows.count >= 2 else { return nil }
  let dates = rows.map(\.date)
  let amounts = rows.compactMap { safeMagnitude($0.amount) }
  let steady = Set(amounts).count == 1
  if let found = detectFrequency(dates) {
    // Pay on the 15th and the last day is also about two weeks apart, but the weekday moves.
    if found == .biweekly, rows.count >= 3 {
      let weekdays = Dictionary(grouping: dates) { cal.component(.weekday, from: $0) }
      if weekdays.values.map(\.count).max()! * 2 <= rows.count { return nil }
    }
    if proof == .confirmed { return found }
    // Two visits a week or two apart, or for different amounts, are just shopping.
    if rows.count == 2 { return (steady && found == .monthly) || proof == .payment ? found : nil }
    // Shopping that never costs the same has to keep its rhythm for six weeks.
    if proof == .purchase, Set(amounts).count == amounts.count,
      daysBetween(dates.first!, dates.last!) < 42 || amounts.max()! / 2 > amounts.min()!
    {
      return nil
    }
    return found
  }
  // The day can move around weekends, holidays and slow payments.
  guard steady, rows.count >= (proof == .confirmed ? 2 : 3) else { return nil }
  let gaps = zip(dates, dates.dropFirst()).map { daysBetween($0, $1) }
  guard gaps.allSatisfy({ (20...45).contains($0) }),
    (26 * gaps.count...35 * gaps.count).contains(gaps.reduce(0, +))
  else { return nil }
  // Earlier every time isn't monthly. It follows some other rhythm.
  let offsets = monthlyOffsets(dates).days
  let slides = zip(offsets, offsets.dropFirst()).allSatisfy { $0 > $1 }
  return slides && rows.count >= 4 ? nil : .monthly
}

// One payee can hold several real payments, such as two phone lines, or a loan and a card at
// one bank. Finds each run that repeats on its own. No row is used twice.
private func repeatingSeries(_ rows: [BankTransaction], _ proof: Proof) -> [PaymentSeries] {
  if let found = rhythm(rows, proof) { return [PaymentSeries(rows: rows, frequency: found)] }
  var found = [PaymentSeries]()
  var rest = rows
  func add(_ series: [PaymentSeries]) {
    let used = Set(series.flatMap { $0.rows.map(\.id) })
    rest.removeAll { used.contains($0.id) }
    found += series
  }
  let prices = Dictionary(grouping: rows, by: \.amount)
  for amount in prices.keys.sorted(by: >) {
    add(equalSeries(prices[amount]!, proof, among: rows.count))
  }
  // Twice a month, such as the 1st and 15th, becomes two monthly payments.
  if found.isEmpty, proof == .confirmed, rows.count >= 4 {
    let halves = lanes(rows, 2).compactMap { half in
      rhythm(half, proof) == .monthly ? PaymentSeries(rows: half, frequency: .monthly) : nil
    }
    if halves.count == 2 { add(halves) }
  }
  // What's left can be a series whose amount changes, such as a card payment beside a loan.
  if !found.isEmpty, rest.count >= 3, let last = rhythm(rest, proof) {
    add([PaymentSeries(rows: rest, frequency: last)])
  }
  // An employer's pay and its expense payments share a payee, but not the bank's words.
  if rest.count >= 3, rest.contains(where: { $0.payee != nil }) {
    let words = Dictionary(grouping: rest) { BankName.key($0.name, payee: nil) }
    for word in words.keys.sorted() where words.count > 1 {
      let part = words[word]!
      if let one = rhythm(part, proof) { add([PaymentSeries(rows: part, frequency: one)]) }
    }
  }
  return found
}

// Payments of one amount to one payee.
private func equalSeries(
  _ rows: [BankTransaction], _ proof: Proof, among total: Int
) -> [PaymentSeries] {
  let enough = proof == .confirmed ? 2 : 3
  func repeats(_ part: [BankTransaction], enough: Int) -> PaymentSeries? {
    guard part.count >= enough, let found = rhythm(part, proof) else { return nil }
    let series = PaymentSeries(rows: part, frequency: found)
    // Among a shop's other purchases, a loose rhythm at one price is easily chance.
    let share = proof == .purchase ? total : (total + 1) / 2
    return series.wanders && part.count < share ? nil : series
  }
  guard rows.count >= enough else { return [] }
  if let whole = repeats(rows, enough: enough) { return [whole] }
  // Two payments on the same day go to two places.
  let days = Dictionary(grouping: rows, by: \.date)
  let twins = days.values.map(\.count).max() ?? 1
  if twins > 1 {
    let series = (0..<twins).compactMap { i in
      repeats(
        days.keys.sorted().compactMap { days[$0]!.count > i ? days[$0]![i] : nil }, enough: enough)
    }
    if !series.isEmpty { return series }
  }
  // Two phone lines billed on the 2nd and the 4th. One can have a payment less so far.
  let halves = lanes(rows, 2).compactMap { repeats($0, enough: rows.count >= 5 ? 2 : enough) }
  if halves.count == 2 { return halves }
  // One extra purchase at the same price doesn't hide a monthly subscription, unless the
  // payee mostly sells other things.
  if rows.count >= 4, rows.count * 2 >= total {
    for i in rows.indices {
      var fewer = rows
      fewer.remove(at: i)
      if let series = repeats(fewer, enough: enough), series.frequency == .monthly, !series.wanders {
        return [series]
      }
    }
  }
  return []
}

// Deals rows out in turn, so two payments that alternate come apart.
private func lanes(_ rows: [BankTransaction], _ count: Int) -> [[BankTransaction]] {
  (0..<count).map { lane in
    rows.enumerated().filter { $0.offset % count == lane }.map(\.element)
  }
}

// Money that lands in a loan the person chose is a monthly bill, even when the day wanders.
private func loanSeries(_ rows: [BankTransaction]) -> [PaymentSeries] {
  let found = repeatingSeries(rows, .confirmed)
  guard found.isEmpty else { return found }
  return Dictionary(grouping: rows, by: \.amount).values.filter { same in
    same.count >= 2
      && zip(same, same.dropFirst()).allSatisfy {
        (15...75).contains(daysBetween($0.date, $1.date))
      }
  }.max { ($0.count, $0.last!.date) < ($1.count, $1.last!.date) }
    .map { [PaymentSeries(rows: $0, frequency: .monthly)] } ?? []
}

// What the next payment will cost. A new price replaces the old one. Only amounts that
// change every time are averaged.
private func expectedAmount(
  _ rows: [BankTransaction], _ proof: Proof, income: Bool = false
) -> (amount: Int, averaged: Bool) {
  let values = rows.compactMap { safeMagnitude($0.amount) }
  guard let last = values.last else { return (0, false) }
  let counts = Dictionary(values.map { ($0, 1) }, uniquingKeysWith: +)
  if counts.count == values.count && values.count > 1 {
    // A shop's round prices went up or down. A meter's cents never land on .00 or .99.
    let priced = proof == .purchase
      && values.allSatisfy { [0, 49, 50, 95, 98, 99].contains($0 % 100) }
    return priced ? (last, false) : (averageCents(values), true)
  }
  // One larger deposit can be a bonus. Don't count on it until it comes again.
  if income, counts[last] == 1, let usual = counts.max(by: { ($0.value, $0.key) < ($1.value, $1.key) }) {
    return (min(last, usual.key), false)
  }
  return (last, false)
}

// Three times more or less isn't a new price. It's a different payment to the same payee.
func isSimilar(_ a: Int, _ b: Int) -> Bool {
  let a = a.magnitude
  let b = b.magnitude
  return max(a, b) / 3 <= min(a, b)
}

// A card payment made near the due date, or early and big enough to clear what's left, was
// for that date. The next one is a month later.
func coversCard(due: Date, paid: Date, amount: Int, left: Int) -> Bool {
  let gap = daysBetween(cal.startOfDay(for: paid), due)
  return (0...3).contains(gap) || ((0...15).contains(gap) && amount.magnitude >= left.magnitude)
}

// Cents of interest or usage aren't worth planning around.
private let smallestIncome = 500
private let smallestBill = 100

extension BankTransaction {
  // Everything that says what this is. The bank's text can have "payroll" where its payee
  // doesn't, and the other way around.
  fileprivate var wording: String { name + " " + title }

  fileprivate func isKnown(as names: Set<String>) -> Bool {
    names.contains(merchant) || names.contains(normalizedRecurringName(name))
      || names.contains(normalizedRecurringName(title))
      || names.contains(BankName.key(name, payee: nil))
  }
}

// What a deposit is, by its own words.
private enum Inflow { case pay, repaid, transfer, refund }

extension BankTransaction {
  fileprivate var inflow: Inflow {
    if isRefundDescription(wording) { return .refund }
    if isSelfOrAmbiguousInflowTransfer(wording) { return .transfer }
    // The payee can say "payroll" on an employer's other deposits too.
    return isReimbursement(wording) && !isPayrollDescription(name) ? .repaid : .pay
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
      payment: raw.payment,
      payee: raw.payee,
      memo: raw.memo)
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
        guard (0...30).contains(gap),
          debit.merchant == credit.merchant || merchantsRelated(debit.name, credit.name)
        else { continue }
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

  for item in candidates {
    guard !result.matchedCheckingIDs.contains(item.checking.id),
      !result.matchedCardIDs.contains(item.cardRow.id)
    else { continue }
    result.matchedCheckingIDs.insert(item.checking.id)
    result.matchedCardIDs.insert(item.cardRow.id)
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
  for row in posted where savingsIDs.contains(row.account) {
    result.since[row.account] = min(result.since[row.account] ?? row.date, row.date)
  }

  for outflow in [true, false] {
    // Paychecks are never treated as money moved from savings, even when amounts coincide.
    let checking = posted.filter {
      checkingIDs.contains($0.account) && ($0.amount < 0) == outflow
        && !excludingCheckingIDs.contains($0.id) && (outflow || !isPayrollDescription($0.wording))
    }
    let savings = posted.filter { savingsIDs.contains($0.account) && ($0.amount > 0) == outflow }
    let links = linkSavingsTransfers(checking: checking, savings: savings) { row in
      isSavingsDescription(row.wording)
        || (outflow
          ? isAmbiguousOutflowTransfer(row.wording) : isSelfOrAmbiguousInflowTransfer(row.wording))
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
      && !isPayrollDescription($0.wording)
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

// Has the bank already shown this occurrence? `taken` rows belong to the other suggestions.
private func hasMatchingPostedChecking(
  _ item: PaymentSuggestion,
  name: String,
  signedAmount: Int,
  occurrenceDate: Date,
  taken: Set<String>,
  in postedChecking: [BankTransaction],
  periodStart: Date,
  today: Date
) -> Bool {
  let own = Set(item.history.map(\.id))
  let names = Set([normalizedRecurringName(name)])
  let merchant = item.merchant
  let tol = occurrenceTolerance(for: item.frequency)
  return postedChecking.contains { tx in
    guard !tx.pending, tx.amount.signum() == signedAmount.signum() else { return false }
    let txDay = cal.startOfDay(for: tx.date)
    guard txDay >= periodStart && txDay <= today else { return false }
    // A payee can have other payments around the same day.
    let sameIdentity = own.contains(tx.id)
      || (!taken.contains(tx.id) && (tx.merchant == merchant || tx.isKnown(as: names))
        && (own.isEmpty || tx.amount == signedAmount))
    guard sameIdentity else { return false }
    if item.frequency == .once {
      return txDay == occurrenceDate && tx.amount == signedAmount
    }
    return abs(daysBetween(txDay, occurrenceDate)) <= tol
  }
}

private func hasMatchingPeriodCharge(
  _ item: PaymentSuggestion,
  name: String,
  occurrenceDate: Date,
  historyChargeIDs: Set<UUID>,
  in activeCharges: [Charge],
  periodStart: Date,
  today: Date
) -> Bool {
  let names = Set(
    [name, item.history.last?.name, item.history.last?.title].compactMap { $0 }
      .map(normalizedRecurringName))
  let tol = occurrenceTolerance(for: item.frequency)
  return activeCharges.contains { charge in
    if let card = item.card, charge.card != card { return false }
    let chargeDay = cal.startOfDay(for: charge.purchaseDate)
    guard chargeDay >= periodStart && chargeDay <= today else { return false }
    let sameIdentity = historyChargeIDs.contains(charge.id)
      || (names.contains(normalizedRecurringName(charge.name))
        && (item.history.isEmpty || isSimilar(charge.mine, item.amount)))
    guard sameIdentity else { return false }
    if item.frequency == .once {
      return chargeDay == occurrenceDate && charge.mine == item.amount
    }
    return abs(daysBetween(chargeDay, occurrenceDate)) <= tol
  }
}

// Bank history shows twice a month as two monthly payments, and four weeks as a month. Don't
// suggest a payment the plan already has.
private func isSameRhythm(_ planned: Frequency, found: Frequency) -> Bool {
  switch planned {
  case found: true
  case .twice: [.monthly, .biweekly].contains(found)
  case .four: found == .monthly
  default: false
  }
}

private func cadenceAligned(existing: Rule, with candidateStart: Date, frequency: Frequency) -> Bool
{
  let a = cal.startOfDay(for: existing.start)
  let b = cal.startOfDay(for: candidateStart)
  let tol = alignmentTolerance(for: frequency)
  guard existing.frequency == frequency else {
    return isSameRhythm(existing.frequency, found: frequency) && existing.lands(near: b, within: tol)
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

func saturatingAdd(_ a: Int, _ b: Int) -> Int {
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

// The clearest name, without the parts that change each time.
private func suggestedDisplayName(for list: [BankTransaction]) -> String {
  guard let last = list.last.map({ cleanDisplayName($0.title) }) else { return "" }
  let titles = Set(list.map { cleanDisplayName($0.title).lowercased() })
  guard titles.count > 1 else { return last }
  let shared = titles.map { Set($0.split(separator: " ")) }.reduce(nil as Set<Substring>?) {
    $0?.intersection($1) ?? $1
  } ?? []
  let name = last.split(separator: " ").filter { shared.contains(Substring($0.lowercased())) }
    .joined(separator: " ")
  return name.filter(\.isLetter).count >= 3 ? name : last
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
  let usesApp = paymentAppName(a) != nil || paymentAppName(b) != nil
  // This keeps the shop in "PayPal *Shop".
  let keyA = usesApp ? BankName.key(a, payee: nil) : normalizedRecurringName(a)
  let keyB = usesApp ? BankName.key(b, payee: nil) : normalizedRecurringName(b)
  if !keyA.isEmpty && keyA == keyB { return true }
  var stopWords: Set<String> = [
    "refund", "refunded", "return", "returned", "reversal", "reversed", "credit",
    "debit", "pos", "ach", "purchase", "adjustment", "the", "inc", "llc", "com", "www",
    "payment", "store", "shop", "online", "card", "bank", "charge", "from", "for", "and",
  ]
  // How it was paid isn't who it's from. Money from one person doesn't undo a payment to another.
  if usesApp {
    stopWords.formUnion([
      "zelle", "paypal", "venmo", "cash", "app", "cashapp", "transfer", "xfer", "inst",
    ])
  }
  let tokensA = normalizedWords(keyA).tokens.filter { $0.count >= 3 && !stopWords.contains($0) }
  let tokensB = normalizedWords(keyB).tokens.filter { $0.count >= 3 && !stopWords.contains($0) }
  if !tokensA.isEmpty && !tokensB.isEmpty {
    return !tokensA.isDisjoint(with: tokensB)
  }
  // "Zelle payment" names nobody, so it could be from anyone unless it says it came back.
  guard !usesApp || isRefundDescription(b) else { return false }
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

func isCardAccountPayment(_ tx: BankTransaction) -> Bool {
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
  let (text, tokens) = normalizedWords(tx.wording)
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

func isSavingsDescription(_ name: String) -> Bool {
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

// An app that people use to pay each other, when the bank names one.
private func paymentAppName(_ name: String) -> String? {
  let (text, _) = normalizedWords(name)
  let apps = [
    ("zelle", "Zelle"), ("venmo", "Venmo"), ("cashapp", "Cash App"), ("cash app", "Cash App"),
    ("paypal", "PayPal"), ("apple cash", "Apple Cash"),
  ]
  return apps.first { containsPhrase(text, $0.0) }?.1
}

private func isReimbursement(_ name: String) -> Bool {
  let (_, tokens) = normalizedWords(name)
  return !tokens.isDisjoint(with: [
    "reimbursement", "reimbursements", "reimburse", "reimb", "expense", "expenses",
  ])
}

// Words a bank uses for a bill or an electronic payment, and not for a purchase in a shop.
private func isBillDescription(_ name: String) -> Bool {
  let (text, tokens) = normalizedWords(name)
  let words: Set<String> = [
    "ach", "autopay", "bill", "billpay", "ccd", "childcare", "conf", "directpay", "electric",
    "hoa", "insurance", "internet", "lease", "loan", "mortgage", "ppd", "ref", "rent", "tuition",
    "utilities", "utility", "water", "wireless",
  ]
  return !tokens.isDisjoint(with: words) || containsPhrase(text, "web id")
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
