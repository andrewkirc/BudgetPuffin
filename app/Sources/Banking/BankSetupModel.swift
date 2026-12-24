// SPDX-License-Identifier: MPL-2.0
import SwiftUI

extension BankAccount {
  var selectable: Bool { currency == "USD" && issue == nil }

  // The group the account selection screen shows the account under.
  var bank: String { institution ?? "Other accounts" }

  var likelyUse: BankUse? { suggestion?.likely }
  var reviewHint: BankUse? { suggestion?.review }
  var suggestionReason: String? { suggestion?.reason }

  // Products the app has no place for, whatever else the name says.
  private static let unsupported = [
    "debit", "prepaid", "pre paid", "atm", "gift", "check card", "checkcard",
    "certificate", "cd", "hsa", "health", "fsa", "529",
  ]
  var unsupportedName: Bool {
    let text = " " + AccountName.words(accountName).joined(separator: " ") + " "
    return reportedKind == .unsupported || Self.unsupported.contains { text.contains(" \($0) ") }
  }

  private var suggestion: (likely: BankUse?, review: BankUse?, reason: String)? {
    guard selectable, !unsupportedName else { return nil }
    func normalized(_ value: String) -> String {
      value.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    }
    let text = " " + normalized(accountName) + " "
    // Bridge connection labels can include a servicer, login method or nickname.
    // Match the brand as whole words, without treating the entire heading as a type.
    let issuer = " " + normalized(institution ?? "") + " "
    func has(_ terms: [String]) -> Bool { terms.contains { text.contains(" \($0) ") } }
    func from(_ brand: String) -> Bool { issuer.contains(" \(brand) ") }

    var kinds = Set<Kind>()
    if has(["saving", "savings", "money market", "hysa"]) { kinds.insert(.savings) }
    if has(["checking", "chequing", "share draft"]) { kinds.insert(.checking) }
    if has(["loan", "loans", "mortgage", "heloc", "line of credit"]) { kinds.insert(.loan) }
    if has([
      "ira", "roth", "brokerage", "investment", "investments", "investing", "retirement",
      "401k", "401 k", "403b", "403 b", "crypto", "cryptocurrency",
    ]) { kinds.insert(.investment) }

    // Require both issuer and product for names that could be ordinary words.
    let chase = from("chase") || has(["chase"])
    let capitalOne = from("capital one") || has(["capital one"])
    let amex = from("amex") || from("american express") || has(["amex", "american express"])
    if has(["card", "cards", "creditcard", "visa", "mastercard", "discover it"])
      || (amex && has(["blue cash everyday", "gold", "platinum"]))
      || (capitalOne && has(["savor", "savorone"]))
      || (chase && has([
        "sapphire preferred", "sapphire reserve", "freedom unlimited", "freedom flex",
        "freedom rise", "freedom student", "slate edge",
        "ink business preferred", "ink business cash", "ink business unlimited",
        "amazon prime rewards", "united explorer", "united quest", "marriott bonvoy boundless",
        "southwest rapid rewards", "ihg one rewards premier", "world of hyatt",
      ]))
    {
      kinds.insert(.creditCard)
    }

    // A product on the connection or a cash-management label needs confirmation.
    let apple = from("apple card") && !from("savings")
    let reserve = (from("betterment") || has(["betterment"])) && has(["cash reserve"])
    if apple { kinds.insert(.creditCard) }
    if reserve { kinds.insert(.savings) }
    if let reportedKind { kinds.insert(reportedKind) }
    // Short labels are hints, not permission to change the spendable balance.
    if kinds.isEmpty {
      let checking = has(["chk", "ckg", "chkg"]) || (chase && has(["secure banking"]))
      let savings = has(["sav", "svgs"])
      let card = chase && has(["freedom", "ink business", "amazon rewards", "united mileageplus"])
        && !has(["banking", "deposit"])
      guard [checking, savings, card].filter({ $0 }).count == 1 else { return nil }
      if checking { return (nil, .checking, "The account name may refer to checking.") }
      if savings { return (nil, .savings, "The account name may refer to savings.") }
      return (nil, .newCard, "The name resembles a Chase credit card product.")
    }
    guard kinds.count == 1, let kind = kinds.first else { return nil }
    if apple && !has(["credit card", "apple card"]) {
      return (nil, .newCard, "This account is linked through Apple Card.")
    }
    if reserve { return (nil, .savings, "Betterment Cash Reserve may be used for savings.") }

    let use: BankUse
    let label: String
    switch kind {
    case .checking: (use, label) = (.checking, "a checking account")
    case .savings: (use, label) = (.savings, "a savings account")
    case .investment: (use, label) = (.investment, "an investment account")
    case .loan: (use, label) = (.loan, "a loan")
    case .creditCard: (use, label) = (.newCard, "a credit card")
    case .unsupported: return nil
    }
    let source = reportedKind == nil ? "The account name" : "The account type"
    return (use, nil, "\(source) suggests \(label).")
  }
}

// Savings and investment accounts are never mapped, so they can't add to checking,
// card debt or spending. Their balance goes to one account on the Savings page (see
// SavingsModel.swift). Setup uses their history to recognize transfers with checking.
enum BankUse: Hashable, Codable {
  case skip, checking, savings, investment, loan, newCard
  case card(Card)

  init(_ destination: BankDestination) {
    switch destination {
    case .checking: self = .checking
    case .card(let card): self = .card(card)
    }
  }
}

// Where a setup token came from. The advice differs: a bad paste points to the
// typed field, and a bad typed entry asks for one Bridge token.
enum TokenEntry {
  case pasted, typed

  // The system dims Paste & Connect when the clipboard holds no text. SwiftUI
  // gives the app no signal for that state, and the app never inspects the
  // clipboard to guess it. This hint stays visible under the button instead.
  static let pasteHint =
    "Paste button dimmed? Your clipboard has no text to paste. Copy the token again in SimpleFIN Bridge, or enter it below."

  var refusal: String {
    switch self {
    case .pasted:
      "Couldn’t find one setup token on your clipboard. Copy the token again in SimpleFIN Bridge, or enter it below."
    case .typed:
      "That isn’t a SimpleFIN Bridge setup token. Check that you entered the whole token, then try again."
    }
  }
}

// Why Find income and bills is unavailable, which rows to look at, and what to
// say on each of those rows.
struct SelectionIssue: Equatable {
  let message: String
  let accounts: [String]
  let note: String
}

// Keep the discovery snapshot separate from the plan passed to review. Going
// back to change an account must undo the previous trial import, including any
// generated cards, pending purchases and matching decisions.
@MainActor final class BankSetupModel: ObservableObject {
  @Published private(set) var draft = Plan()
  @Published private(set) var choices: [String: BankUse] = [:]
  @Published private(set) var newAccounts: Set<String> = []
  @Published private(set) var progress: String?
  @Published var problem: String?
  // Accounts that needed an answer. They stay together once answered, so nothing jumps.
  @Published private(set) var asked: [String] = []
  // The last 89 days, read once with the balances. Nil when the bank didn't send them.
  @Published private(set) var activity: BankActivity?
  private var clues: [String: AccountClue] = [:]
  private(set) var existing = false
  private var unreachable = false
  // A budget that already imports can stop using checking. A new one needs it.
  private var importing = false
  private var started = false
  private var importedAccounts: [BankAccount] = []
  private var savedAccounts: [BankAccount] = []
  private var canRenamePrimary = false
  private var pendingAccess: String?
  private let pending: PendingBankSetup?
  private var budgetID: UUID?
  private var decisions: [String: BankUse] = [:]
  private var initialChecking: Set<String>?
  private enum Origin { case decision, saved, history, suggestion }
  private var origins: [String: Origin] = [:]
  @Published private(set) var resumeWarning: String?
  @Published private(set) var restoreFailed = false
  private let client: SimpleFIN
  private let vault: any BankCredentials

  init(
    client: SimpleFIN = SimpleFIN(), vault: any BankCredentials = BankKeychain(),
    pending: PendingBankSetup? = nil
  ) {
    self.pending = pending
    self.client = client
    self.vault = vault
  }

  func start(_ plan: Plan, updating: Bool = false) {
    guard !started else { return }
    started = true
    existing = plan.feed.linked
    importing = existing && !plan.feed.mapping.isEmpty
    savedAccounts = plan.feed.accounts
    importedAccounts = savedAccounts.filter { plan.feed.mapping[$0.id] != nil }
    canRenamePrimary =
      !updating && !existing && plan.cards == [.primary]
      && plan.cardName(.primary) == "Card 1" && plan.feed.mapping.isEmpty
      && plan.feed.records.isEmpty && plan.feed.statementCard == nil
      && plan.cardBalances.isEmpty && plan.manualOpening.isEmpty && plan.charges.isEmpty
      && plan.payments.isEmpty && plan.paymentDay.isEmpty && plan.manualSchedules.isEmpty
      && plan.cardSplits.isEmpty
    draft = plan
    budgetID = updating ? plan.feed.id : nil
    if !existing && !plan.isDemo, let pending {
      do {
        if let saved = try pending.resume(for: budgetID) {
          draft.feed.id = saved.id
          draft.feed.linked = true
          draft.feed.attempts = saved.attempts
          draft.feed.accounts = pending.accounts
          activity = pending.activity
          initialChecking = saved.initialChecking
          decisions = saved.decisions.filter {
            if case .card(let card) = $0.value { return availableCards.contains(card) }
            return true
          }
          pendingAccess = pending.unsavedAccess
          if pendingAccess != nil { resumeWarning = Self.unsaved }
        }
      } catch {
        restoreFailed = true
        problem = "Couldn’t open your unfinished setup. Unlock this device and try again."
        return
      }
    }
    if plan.feed.needsToken { problem = BankFailure.revoked.localizedDescription }
    suggestAccounts()
  }

  func retryRestore(_ plan: Plan, updating: Bool) {
    guard restoreFailed else { return }
    started = false
    restoreFailed = false
    problem = nil
    start(plan, updating: updating)
  }

  private static let unsaved =
    "Your connection is available in this session. Refresh to retry saving before closing the app."

  private func checkpoint() {
    guard let pending, !existing, draft.feed.linked else { return }
    let feed = draft.feed
    do {
      try pending.keep(
        .init(
          id: feed.id, budget: budgetID, attempts: feed.attempts, decisions: decisions,
          initialChecking: initialChecking),
        accounts: feed.accounts, activity: activity)
      resumeWarning = pendingAccess == nil ? nil : Self.unsaved
    } catch {
      resumeWarning = Self.unsaved
    }
  }

  func discard() async throws {
    guard !existing, progress == nil else { return }
    try await discardCredential()
    pendingAccess = nil
  }

  private func discardCredential() async throws {
    try await pending?.discard(for: budgetID, vault: vault)
  }

  var availableCards: [Card] { canRenamePrimary ? [] : draft.cards }
  var unresolved: [BankAccount] {
    draft.feed.accounts.filter { $0.selectable && choices[$0.id] == nil }
  }
  var suggested: [BankAccount] {
    draft.feed.accounts.filter { $0.selectable && origins[$0.id] == .suggestion }
  }

  var selectionProblem: String? { selectionIssue?.message }

  // Any number of checking accounts may be chosen. They count as one balance.
  var selectionIssue: SelectionIssue? {
    let accounts = draft.feed.accounts
    func names(_ rows: [BankAccount]) -> String {
      ListFormatter.localizedString(byJoining: rows.map(\.label))
    }
    let unavailable = accounts.filter { !$0.selectable && (choices[$0.id] ?? .skip) != .skip }
    if !unavailable.isEmpty {
      return SelectionIssue(
        message:
          "\(names(unavailable)) can’t be used right now. Set \(unavailable.count == 1 ? "it" : "them") to Skip, or refresh accounts and try again.",
        accounts: unavailable.map(\.id), note: "Can’t be used right now. Choose Skip or refresh.")
    }
    for card in draft.cards {
      let sharing = accounts.filter { choices[$0.id] == .card(card) }
      guard sharing.count > 1 else { continue }
      return SelectionIssue(
        message:
          "\(names(sharing)) are all set to \(draft.cardName(card)). A card belongs to one account. Keep it on one, and choose a new credit card or Skip for the others.",
        accounts: sharing.map(\.id), note: "Also set to \(draft.cardName(card)).")
    }
    if !importing, !accounts.contains(where: { $0.selectable && choices[$0.id] == .checking }) {
      let likely = accounts.filter {
        $0.selectable && ($0.likelyUse == .checking || activity?.receivesPay($0.id) == true)
      }
      return SelectionIssue(
        message:
          "Choose Checking for at least one USD account. Income and bills are tracked from checking.",
        accounts: likely.map(\.id), note: "Looks like checking. Choose Checking to use it.")
    }
    let remaining = unresolved
    if !remaining.isEmpty {
      return SelectionIssue(
        message: remaining.count == 1 ? "1 account left" : "\(remaining.count) accounts left",
        accounts: remaining.map(\.id), note: "Choose a type or Skip.")
    }
    return nil
  }

  // Every chosen checking account counts toward one checking balance. An empty one that's
  // folded away adds nothing, so counting it would only puzzle.
  var checkingTotal: (count: Int, balance: Int) {
    let rows = draft.feed.accounts.filter { $0.selectable && choices[$0.id] == .checking }
    let used = rows.filter { !isQuiet($0) }
    return (used.isEmpty ? rows.count : used.count, rows.reduce(0) { $0 + $1.balance })
  }

  func choose(_ use: BankUse, for account: BankAccount) {
    guard progress == nil, use == .skip || account.selectable else { return }
    if case .card(let card) = use, !availableCards.contains(card) { return }
    decide(use, for: account)
    checkpoint()
  }

  private func decide(_ use: BankUse, for account: BankAccount) {
    decisions[account.id] = use
    origins[account.id] = .decision
    choices[account.id] = use
    problem = nil
  }

  // Continuing confirms the types on screen, so a later refresh can't change them.
  func acceptSuggestions() {
    guard progress == nil else { return }
    for account in suggested {
      if let use = choices[account.id] { decide(use, for: account) }
    }
    checkpoint()
  }

  func skipRemaining() {
    guard progress == nil else { return }
    for account in unresolved { decide(.skip, for: account) }
    checkpoint()
  }

  private func priorDestination(of id: String) -> BankDestination? {
    draft.feed.records.values.first { $0.transaction.account == id && $0.status != .ignored }?
      .destination
  }

  // A matching label is a hint, never permission to merge card histories.
  private func matchingCard(_ account: BankAccount) -> Card? {
    if let use = suggestion(for: account)?.use, use != .newCard { return nil }
    // Older versions named cards with the bank's own text.
    let names = Set(
      [account.accountName, account.name, account.cardLabel, account.fullLabel]
        .map { $0.lowercased() })
    let matches = availableCards.filter { card in
      !choices.values.contains(.card(card)) && names.contains(draft.cardName(card).lowercased())
    }
    return matches.count == 1 ? matches.first : nil
  }

  func hint(for account: BankAccount) -> BankUse? {
    guard account.selectable, choices[account.id] == nil else { return nil }
    if let match = matchingCard(account) { return .card(match) }
    return suggestion(for: account)?.use
  }

  // A clear name comes first, then clear activity. One weak clue is only a hint.
  private func suggestion(for account: BankAccount) -> AccountClue? {
    guard account.selectable else { return nil }
    let reason = account.suggestionReason ?? ""
    if let use = account.likelyUse { return .init(use: use, reason: reason, certain: true) }
    let clue = clues[account.id]
    guard let hint = account.reviewHint else {
      guard let clue, account.unsupportedName else { return clue }
      return .init(use: clue.use, reason: clue.reason, certain: false)
    }
    if let clue, clue.use == hint || clue.certain {
      // Two clues that agree are enough to choose. Two that disagree aren't.
      return .init(use: clue.use, reason: clue.reason, certain: clue.use == hint)
    }
    return .init(use: hint, reason: reason, certain: false)
  }

  func reason(for account: BankAccount) -> String? {
    switch origins[account.id] {
    case .decision, .saved: return nil
    case .history: return "Based on earlier imports."
    case .suggestion: return suggestion(for: account)?.reason
    case nil:
      if matchingCard(account) != nil { return "It has the same name as a card in your budget." }
      if account.likelyUse == .checking { return "Include this in your checking balance?" }
      return suggestion(for: account)?.reason
    }
  }

  // No money and nothing in or out lately. These fold away, with a type already set.
  func isQuiet(_ account: BankAccount) -> Bool {
    guard account.selectable, account.balance == 0, choices[account.id] != nil,
      !asked.contains(account.id), !newAccounts.contains(account.id)
    else { return false }
    if let activity { return activity.rows(for: account.id).isEmpty }
    let records = draft.feed.records.values
    return !records.isEmpty && !records.contains { $0.transaction.account == account.id }
  }

  // Pay that lands outside checking would be missing from the plan. Someone who sends part
  // of their pay to savings already has the rest in checking.
  var missedPay: BankAccount? {
    guard let activity else { return nil }
    let missed = draft.feed.accounts.filter {
      $0.selectable && choices[$0.id] != .checking && activity.receivesPay($0.id)
    }
    let covered = choices.contains { $0.value == .checking && activity.receivesPay($0.key) }
    return missed.first {
      !covered || (choices[$0.id] == .skip && origins[$0.id] == .decision)
    }
  }

  private func suggestAccounts() {
    let feed = draft.feed
    clues = activity?.clues(for: feed.accounts) ?? [:]
    // Recompute tentative suggestions when a bank changes its metadata.
    choices = [:]
    origins = [:]
    let preferences = feed.preferences
    let loans = feed.loans
    for account in feed.accounts {
      let id = account.id
      if let use = decisions[id] {
        choices[id] = use
        origins[id] = .decision
        continue
      }
      if let destination = feed.mapping[id] {
        choices[id] = BankUse(destination)
      } else if loans.contains(id) {
        choices[id] = .loan
      } else if let role = preferences[id] {
        switch role {
        case .skip: choices[id] = .skip
        case .savings: choices[id] = .savings
        case .investment: choices[id] = .investment
        }
      } else { continue }
      origins[id] = .saved
    }
    for account in feed.accounts where choices[account.id] == nil && account.selectable {
      guard let prior = priorDestination(of: account.id) else { continue }
      let use = BankUse(prior)
      let taken = use != .checking && choices.values.contains(use)
      choices[account.id] = feed.mapping.isEmpty && !taken ? use : .skip
      origins[account.id] = .history
    }
    // Never expand an established checking pool without an explicit choice.
    if initialChecking == nil && !feed.accounts.isEmpty {
      initialChecking = choices.values.contains(.checking)
        ? []
        : Set(
          feed.accounts.filter {
            suggestion(for: $0).map { $0.certain && $0.use == .checking } == true
          }.map(\.id))
    }
    for account in feed.accounts where account.selectable && choices[account.id] == nil {
      guard matchingCard(account) == nil, let found = suggestion(for: account), found.certain,
        found.use != .checking || initialChecking?.contains(account.id) == true
      else { continue }
      choices[account.id] = found.use
      origins[account.id] = .suggestion
    }
    let present = Set(feed.accounts.map(\.id))
    asked = asked.filter(present.contains)
    asked += unresolved.map(\.id).filter { !asked.contains($0) }
  }

  // Pasted and typed tokens share this path. Every refusal shows a problem, so a
  // tap never ends silently. A tap while a claim runs is ignored: the progress
  // label is already showing, and a second claim would waste the token.
  func connect(
    _ entries: [String], from entry: TokenEntry, now: Date = .now,
    onClaim: () -> Void = {}
  ) async {
    guard progress == nil else { return }
    let tokens = entries.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
    // Check the shape locally so a bad paste gets advice, not a network error.
    guard tokens.count == 1, let token = tokens.first,
      (try? SimpleFIN.claimRequest(token)) != nil
    else {
      problem = entry.refusal
      return
    }
    onClaim()
    await discover(token: token, now: now)
  }

  // A successful claim consumes the setup token even if discovery later fails.
  // Keep the returned credential available for retry and same-device resume.
  func discover(token: String? = nil, now: Date = .now) async {
    guard !draft.isDemo, !restoreFailed, progress == nil, draft.feed.linked == (token == nil) else { return }
    progress = "Finding accounts…"
    problem = nil
    unreachable = false
    defer { progress = nil }
    do {
      if let token {
        let access = try await client.claim(token)
        pendingAccess = access
        pending?.unsavedAccess = access
        draft.feed.id = UUID()
        draft.feed.linked = true
      }
      if let pendingAccess, pending != nil {
        checkpoint()
        do {
          try await vault.save(pendingAccess, for: draft.feed.id)
          self.pendingAccess = nil
          pending?.unsavedAccess = nil
        } catch { resumeWarning = Self.unsaved }
      }
      let batch = try await fetch(window: nil, now: now)
      let previous = Set(draft.feed.accounts.map(\.id))
      draft.receiveBank(batch, window: nil, now: now)
      newAccounts = previous.isEmpty ? [] : Set(batch.accounts.map(\.id)).subtracting(previous)
      try await readActivityForTypes(now: now)
      suggestAccounts()
      checkpoint()
    } catch {
      await report(error)
    }
  }

  // Names alone still make a usable list, so a failed read isn't a failed connection. The
  // review tries again.
  private func readActivityForTypes(now: Date) async throws {
    progress = "Reading recent activity…"
    activity = nil
    do {
      let found = try await readActivity(now: now)
      for index in draft.feed.accounts.indices {
        if let list = found.holdings(of: draft.feed.accounts[index].id) {
          draft.feed.accounts[index].holdings = list
        }
      }
    } catch let failure as BankFailure where failure == .revoked || failure == .missing {
      throw failure
    } catch {
      if Task.isCancelled { throw error }
    }
  }

  // Bridge warns on requests over 45 days. Overlap by one second in case an endpoint
  // excludes its boundary.
  private func readActivity(now: Date) async throws -> BankActivity {
    if let activity, activity.isCurrent(now) { return activity }
    let middle = now.addingTimeInterval(-44.5 * 86400)
    let earlier = try await fetch(
      window: DateInterval(
        start: now.addingTimeInterval(Self.reach), end: middle.addingTimeInterval(1)), now: now)
    let recent = try await fetch(window: DateInterval(start: middle, end: now), now: now)
    let found = BankActivity(earlier: earlier, recent: recent, read: now)
    activity = found
    checkpoint()
    return found
  }
  private static let reach: TimeInterval = -89 * 86400

  private func fetch(window: DateInterval?, now: Date) async throws -> BankBatch {
    guard !draft.feed.needsToken else { throw BankFailure.revoked }
    let access: String
    if let pendingAccess {
      access = pendingAccess
    } else {
      access = try await vault.read(draft.feed.id)
    }
    let started = Date()
    let batch = try await client.accounts(access, window: window, now: now) { attempt in
      let time = attempt == 0 ? now : now.addingTimeInterval(Date().timeIntervalSince(started))
      try BankConnection.reserveRequest(for: &self.draft.feed, now: time)
      self.checkpoint()
      if attempt > 0 {
        self.progress = "Finding accounts… Retry \(attempt) of \(SimpleFIN.discoveryRetries)"
      }
    }
    try Task.checkCancellation()
    return batch
  }

  private func report(_ error: Error) async {
    guard !Task.isCancelled else { return }
    let failure = error as? BankFailure ?? .network
    if case .setup = failure {} else { unreachable = true }
    if failure == .revoked || failure == .missing {
      if !existing {
        do { try await discardCredential() } catch {
          problem = BankFailure.keychain.localizedDescription
          return
        }
        pendingAccess = nil
        decisions = [:]
        asked = []
        activity = nil
        initialChecking = nil
        origins = [:]
        resumeWarning = nil
        draft.feed.disconnect()
        choices = [:]
        problem = failure == .missing
          ? "This device is missing the connection. Create a new setup token in SimpleFIN Bridge."
          : "Access was revoked. Create a new setup token in SimpleFIN Bridge."
        return
      }
      draft.feed.needsToken = true
    }
    problem = failure.localizedDescription
  }

  var proposedCardNames: [String: String] {
    var preview = draft
    let mapping = (try? allocateCards(in: &preview)) ?? [:]
    return mapping.compactMapValues {
      guard case .card(let card) = $0 else { return nil }
      return preview.cardName(card)
    }
  }

  private func allocateCards(in plan: inout Plan) throws -> [String: BankDestination] {
    var mapping: [String: BankDestination] = [:]
    var placeholder: Card? =
      canRenamePrimary && !choices.values.contains(.card(.primary))
      ? .primary : nil
    let new = plan.feed.accounts.filter { choices[$0.id] == .newCard }
    let labels = Dictionary(grouping: new) { $0.cardLabel.lowercased() }
    for account in plan.feed.accounts {
      switch choices[account.id] {
      case .checking: mapping[account.id] = .checking
      case .card(let card): mapping[account.id] = .card(card)
      case .newCard:
        // Two cards with one name also get their bank's name.
        let short = account.cardLabel
        let alone = labels[short.lowercased()]?.count == 1
        let label =
          alone && plan.canNameCard(short, replacing: placeholder) ? short : account.fullLabel
        var name = label
        for number in 2...(Plan.cardLimit + 2) {
          if plan.canNameCard(name, replacing: placeholder) { break }
          name = "\(label) (\(number))"
        }
        guard let card = plan.saveCard(placeholder, name: name) else {
          throw BankFailure.setup("Choose an existing card or skip this account.")
        }
        placeholder = nil
        mapping[account.id] = .card(card)
      default: break
      }
    }
    return mapping
  }

  private func mappedPlan(from base: Plan) throws -> Plan {
    var plan = base
    let mapping = try allocateCards(in: &plan)
    guard plan.mapBank(mapping) else {
      throw BankFailure.setup(
        "An account has existing activity. Keep its original destination or skip it.")
    }
    return plan
  }

  // Remember non-importing roles on the candidate, including temporarily absent accounts.
  private func rememberRoles(in plan: inout Plan) {
    let present = Set(draft.feed.accounts.map(\.id))
    let loans = Set(choices.compactMap { $0.value == .loan ? $0.key : nil })
    plan.feed.setLoans(loans.union(draft.feed.loans.subtracting(present)))
    var preferences = draft.feed.preferences.filter { !present.contains($0.key) }
    for (id, use) in choices {
      switch use {
      case .skip: preferences[id] = .skip
      case .savings: preferences[id] = .savings
      case .investment: preferences[id] = .investment
      default: break
      }
    }
    plan.feed.setPreferences(preferences)
  }

  // A budget that already has its bank can save its types while the bank can't be reached.
  // The next refresh brings the activity.
  var canSaveTypes: Bool {
    existing && unreachable && !draft.feed.needsToken && selectionProblem == nil
  }
  func saveTypes(onReady: (Plan) -> Void) async {
    guard canSaveTypes, progress == nil else { return }
    do {
      var base = draft
      // Balances from a preview wait for the refresh that also reads their activity.
      let saved = Dictionary(uniqueKeysWithValues: importedAccounts.map { ($0.id, $0) })
      base.feed.accounts = base.feed.accounts.map { saved[$0.id] ?? $0 }
      var plan = try mappedPlan(from: base)
      rememberRoles(in: &plan)
      onReady(plan)
    } catch {
      await report(error)
    }
  }

  func review(
    now: Date = .now, onReady: (Plan, [BankTransaction], Set<String>) -> Void
  ) async {
    guard !draft.isDemo, draft.feed.linked, progress == nil, selectionProblem == nil else { return }
    progress = "Looking for income and bills…"
    problem = nil
    unreachable = false
    defer { progress = nil }
    do {
      var plan = try mappedPlan(from: draft)
      let activity = try await readActivity(now: now)
      let batch = activity.recent
      let read = activity.read
      // Don't keep a reply that can't be used, so the next try asks the bank again.
      func refuse(_ reason: String) -> BankFailure {
        self.activity = nil
        return .setup(reason)
      }
      plan.feed.attempts = draft.feed.attempts
      // Investment and retirement accounts follow the same transfers-only path as
      // savings. A contribution from checking is money set aside, and a withdrawal
      // into checking isn't income. Neither is a bill, card debt or spendable cash.
      let transfers = Set(
        choices.compactMap { [.savings, .investment].contains($0.value) ? $0.key : nil })
      let loans = Set(choices.compactMap { $0.value == .loan ? $0.key : nil })
      let selected = transfers.union(loans).union(plan.feed.mapping.keys)
      for response in [activity.earlier, batch] {
        if let issue = response.accounts.first(where: { selected.contains($0.id) && !$0.selectable }
        )?.issue {
          throw refuse(issue)
        }
        guard selected.isSubset(of: response.accounts.filter(\.selectable).map(\.id)) else {
          throw refuse(
            "A selected account is unavailable. Refresh your accounts or check access in SimpleFIN."
          )
        }
      }
      let rows = activity.rows.filter { selected.contains($0.account) }

      // Only days this budget keeps count as a live sync. Feeding even an
      // empty 89-day window to receiveBank would advance old account cursors.
      let start = max(
        plan.feed.firstDay(period: plan.periodStart), read.addingTimeInterval(Self.reach))
      let end = min(plan.end.plus(1), read)
      guard start <= end else { throw BankFailure.response }
      var live = batch
      live.transactions = rows.filter {
        plan.feed.mapping[$0.account] != nil && ($0.date >= start || $0.pending)
          && $0.date <= plan.end && $0.date <= plan.today
      }
      // Balance-only discovery can return a later timestamp than the first
      // transaction snapshot. Protect previously saved balances, not previews.
      plan.feed.accounts = importedAccounts.filter { plan.feed.mapping[$0.id] != nil }
      // How each card was paid lately, and what was on its last statement.
      plan.feed.keepEarlier(
        rows, from: batch.accounts, since: read.addingTimeInterval(Self.reach),
        period: plan.periodStart, today: plan.today)
      plan.receiveBank(live, window: DateInterval(start: start, end: end), now: read)
      rememberRoles(in: &plan)
      plan.feed.noteLoanPayments(rows)
      // A reply can leave these out. That doesn't mean they're gone.
      for old in savedAccounts {
        guard let i = plan.feed.accounts.firstIndex(where: { $0.id == old.id }) else { continue }
        plan.feed.accounts[i].holdings = plan.feed.accounts[i].holdings ?? old.holdings
        plan.feed.accounts[i].loanPayment = plan.feed.accounts[i].loanPayment ?? old.loanPayment
      }
      guard selected.isSubset(of: plan.feed.accounts.filter(\.selectable).map(\.id)) else {
        throw refuse(
          "A selected account is unavailable. Refresh your accounts or check access in SimpleFIN.")
      }
      if let pendingAccess {
        try await vault.save(pendingAccess, for: plan.feed.id)
        if Task.isCancelled {
          try await vault.remove(plan.feed.id)
          return
        }
        self.pendingAccess = nil
        pending?.unsavedAccess = nil
        checkpoint()
      }
      onReady(plan, rows, transfers)
    } catch {
      await report(error)
    }
  }
}
