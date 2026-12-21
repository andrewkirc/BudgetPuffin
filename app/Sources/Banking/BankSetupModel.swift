// SPDX-License-Identifier: MPL-2.0
import SwiftUI

extension BankAccount {
  var accountName: String {
    guard let institution, name.hasPrefix(institution + " · ") else { return name }
    return String(name.dropFirst(institution.count + 3))
  }

  var selectable: Bool { currency == "USD" && issue == nil }

  // The group the account selection screen shows the account under.
  var bank: String { institution ?? "Other accounts" }

  // Bridge does not report an account type, so this reads whole words in the
  // account's own name. Names that point at more than one kind, or at an account
  // only the user should pick (loans, investments), return nil and stay for the user.
  var likelyUse: BankUse? {
    let words = accountName.lowercased().split { !$0.isLetter }.map(String.init)
    let text = " " + words.joined(separator: " ") + " "
    func has(_ terms: [String]) -> Bool { terms.contains { text.contains(" \($0) ") } }
    if has([
      "loan", "loans", "mortgage", "heloc", "line of credit", "ira", "roth", "brokerage",
      "investment", "investments", "retirement", "certificate", "cd", "hsa", "health",
    ]) {
      return nil
    }
    var kinds: [BankUse] = []
    if has(["saving", "savings", "money market", "hysa"]) { kinds.append(.savings) }
    if has(["checking", "chequing", "share draft"]) { kinds.append(.checking) }
    if !has(["debit", "prepaid", "atm", "gift", "check card"]) {
      // Issuer names are also bank names, so they only count on their own.
      if has(["card", "cards", "creditcard", "visa", "mastercard"])
        || (kinds.isEmpty && has(["amex", "american express", "discover"]))
      {
        kinds.append(.newCard)
      }
    }
    return kinds.count == 1 ? kinds[0] : nil
  }
}

// Savings and investment accounts are information-only. They are never mapped,
// so their balances, holdings and own activity stay out of the budget. Setup only
// uses their history to recognize transfers with checking.
enum BankUse: Hashable {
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
  private(set) var existing = false
  private var started = false
  private var importedAccounts: [BankAccount] = []
  private var canRenamePrimary = false
  private var pendingAccess: String?
  private let client: SimpleFIN
  private let vault: any BankCredentials

  init(client: SimpleFIN = SimpleFIN(), vault: any BankCredentials = BankKeychain()) {
    self.client = client
    self.vault = vault
  }

  func start(_ plan: Plan, updating: Bool = false) {
    guard !started else { return }
    started = true
    existing = plan.feed.linked
    importedAccounts = plan.feed.accounts.filter { plan.feed.mapping[$0.id] != nil }
    canRenamePrimary =
      !updating && !existing && plan.cards == [.primary]
      && plan.cardName(.primary) == "Card 1" && plan.feed.mapping.isEmpty
      && plan.feed.records.isEmpty && plan.feed.statementCard == nil
      && plan.cardBalances.isEmpty && plan.manualOpening.isEmpty && plan.charges.isEmpty
      && plan.payments.isEmpty && plan.paymentDay.isEmpty && plan.manualSchedules.isEmpty
      && plan.cardSplits.isEmpty
    draft = plan
    if plan.feed.needsToken { problem = BankFailure.revoked.localizedDescription }
    suggestAccounts()
  }

  var selectionProblem: String? { selectionIssue?.message }

  // Any number of checking accounts may be chosen. They count as one balance.
  var selectionIssue: SelectionIssue? {
    let accounts = draft.feed.accounts
    func names(_ rows: [BankAccount]) -> String {
      ListFormatter.localizedString(byJoining: rows.map(\.accountName))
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
          "\(names(sharing)) are all set to \(draft.cardName(card)). A card belongs to one account. Keep it on one, and choose New card or Skip for the others.",
        accounts: sharing.map(\.id), note: "Also set to \(draft.cardName(card)).")
    }
    if !accounts.contains(where: { $0.selectable && choices[$0.id] == .checking }) {
      let likely = accounts.filter { $0.selectable && $0.likelyUse == .checking }
      return SelectionIssue(
        message:
          "Choose Checking for at least one USD account. Income and bills are tracked from checking.",
        accounts: likely.map(\.id), note: "Looks like checking. Choose Checking to use it.")
    }
    return nil
  }

  // Every chosen checking account counts toward one checking balance.
  var checkingTotal: (count: Int, balance: Int) {
    let rows = draft.feed.accounts.filter { $0.selectable && choices[$0.id] == .checking }
    return (rows.count, rows.reduce(0) { $0 + $1.balance })
  }

  func choose(_ use: BankUse, for account: BankAccount) {
    guard progress == nil, use == .skip || account.selectable else { return }
    choices[account.id] = use
    problem = nil
  }

  // Imported activity ties an account to its original destination. The feed
  // refuses to move that activity anywhere else.
  private func priorDestination(of id: String) -> BankDestination? {
    draft.feed.records.values.first { $0.transaction.account == id && $0.status != .ignored }?
      .destination
  }

  // Choices made this session come first, then saved mappings, then what earlier
  // imports show. Only accounts still undecided get a guess from their name.
  private func suggestAccounts() {
    let feed = draft.feed
    let ids = Set(feed.accounts.map(\.id))
    choices = choices.filter { ids.contains($0.key) }
    for (id, destination) in feed.mapping where choices[id] == nil {
      choices[id] = BankUse(destination)
    }
    // A loan is only ever chosen by the user. Keep that choice on later updates.
    for id in feed.loans where choices[id] == nil && ids.contains(id) {
      choices[id] = .loan
    }
    for account in feed.accounts where choices[account.id] == nil && account.selectable {
      guard let prior = priorDestination(of: account.id) else { continue }
      // While connected, activity without a mapping means the user removed the
      // account from the budget. After a reconnect the mapping starts empty.
      // Several accounts can be checking, but a card has only one account.
      let use = BankUse(prior)
      let taken = use != .checking && choices.values.contains(use)
      choices[account.id] = feed.mapping.isEmpty && !taken ? use : .skip
    }
    // Every checking-like account is suggested on a first setup. Once a checking
    // account is in use, another one joins the combined balance only if chosen.
    let knownChecking = choices.values.contains(.checking)
    for account in feed.accounts where choices[account.id] == nil && account.selectable {
      // A card already named after this account, such as one an earlier setup
      // created, is reused before any guess.
      let name = account.accountName.lowercased()
      let match = draft.cards.first { card in
        let label = draft.cardName(card).lowercased()
        return !choices.values.contains(.card(card))
          && (label == name || label == account.name.lowercased())
      }
      if let match {
        choices[account.id] = .card(match)
        continue
      }
      switch account.likelyUse {
      case .checking: choices[account.id] = knownChecking ? .skip : .checking
      case let use?: choices[account.id] = use
      case nil: choices[account.id] = .skip
      }
    }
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

  // Accounts a bank-wide choice may change. A saved mapping or earlier imports
  // fix an account's destination, so those change only one at a time.
  func bulkAccounts(at bank: String) -> [BankAccount] {
    draft.feed.accounts.filter {
      $0.bank == bank && $0.selectable && draft.feed.mapping[$0.id] == nil
        && priorDestination(of: $0.id) == nil
    }
  }

  // A deliberate choice for every open account at one bank. A specific card
  // fits only one account, and checking, investment and loan stay per-account
  // choices. Cards keep a match to an existing card, and checking, investment
  // and loan accounts keep their choice unless the bank is set to Skip.
  func bulkChanges(_ use: BankUse, at bank: String) -> [BankAccount] {
    guard [.skip, .savings, .newCard].contains(use) else { return [] }
    return bulkAccounts(at: bank).filter { account in
      let current = choices[account.id] ?? .skip
      if use != .skip && [.checking, .investment, .loan].contains(current) { return false }
      if use == .newCard, case .card = current { return false }
      return current != use
    }
  }

  func chooseAll(_ use: BankUse, at bank: String) {
    guard progress == nil else { return }
    for account in bulkChanges(use, at: bank) {
      choices[account.id] = use
    }
    problem = nil
  }

  // One claim is sufficient for every institution. On a failed discovery the
  // pending key stays only in memory, so retrying does not consume another token.
  func discover(token: String? = nil, now: Date = .now) async {
    guard !draft.isDemo, progress == nil, draft.feed.linked == (token == nil) else { return }
    progress = "Finding accounts…"
    problem = nil
    defer { progress = nil }
    do {
      if let token {
        let access = try await client.claim(token)
        try Task.checkCancellation()
        pendingAccess = access
        draft.feed.id = UUID()
        draft.feed.linked = true
      }
      let batch = try await fetch(window: nil, now: now)
      let previous = Set(draft.feed.accounts.map(\.id))
      draft.receiveBank(batch, window: nil, now: now)
      newAccounts = previous.isEmpty ? [] : Set(batch.accounts.map(\.id)).subtracting(previous)
      suggestAccounts()
    } catch {
      report(error)
    }
  }

  private func fetch(window: DateInterval?, now: Date) async throws -> BankBatch {
    guard !draft.feed.needsToken else { throw BankFailure.revoked }
    let access: String
    if let pendingAccess {
      access = pendingAccess
    } else {
      access = try await vault.read(draft.feed.id)
    }
    try Task.checkCancellation()
    try BankConnection.reserveRequest(for: &draft.feed, now: now)
    let batch = try await client.accounts(access, window: window, now: now)
    try Task.checkCancellation()
    return batch
  }

  private func report(_ error: Error) {
    guard !Task.isCancelled else { return }
    let failure = error as? BankFailure ?? .network
    if failure == .revoked || failure == .missing {
      if pendingAccess != nil {
        pendingAccess = nil
        draft.feed.disconnect()
        choices = [:]
        problem = "Access was revoked. Create a new setup token in SimpleFIN Bridge."
        return
      }
      draft.feed.needsToken = true
    }
    problem = failure.localizedDescription
  }

  private func mappedPlan() throws -> Plan {
    var plan = draft
    var mapping: [String: BankDestination] = [:]
    var placeholder: Card? =
      canRenamePrimary && !choices.values.contains(.card(.primary))
      ? .primary : nil
    for account in plan.feed.accounts {
      switch choices[account.id] {
      case .checking: mapping[account.id] = .checking
      case .card(let card): mapping[account.id] = .card(card)
      case .newCard:
        let base = account.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let label = String((base.isEmpty ? "Card" : base).prefix(56))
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
    guard plan.mapBank(mapping) else {
      throw BankFailure.setup(
        "An account has existing activity. Keep its original destination or skip it.")
    }
    return plan
  }

  func review(
    now: Date = .now, onReady: (Plan, [BankTransaction], Set<String>) -> Void
  ) async {
    guard !draft.isDemo, draft.feed.linked, progress == nil, selectionProblem == nil else { return }
    progress = "Looking for income and bills…"
    problem = nil
    defer { progress = nil }
    do {
      var plan = try mappedPlan()
      // Bridge warns on requests over 45 days. Overlap by one second in case
      // an endpoint excludes its boundary. Prefer recent rows on duplicate IDs.
      let startOfHistory = now.addingTimeInterval(-89 * 86400)
      let middle = now.addingTimeInterval(-44.5 * 86400)
      let earlier = try await fetch(
        window: DateInterval(start: startOfHistory, end: middle.addingTimeInterval(1)), now: now)
      let batch = try await fetch(window: DateInterval(start: middle, end: now), now: now)
      plan.feed.attempts = draft.feed.attempts
      // Investment and retirement accounts follow the same transfers-only path as
      // savings. A contribution from checking is money set aside, and a withdrawal
      // into checking isn't income. Neither is a bill, card debt or spendable cash.
      let transfers = Set(
        choices.compactMap { [.savings, .investment].contains($0.value) ? $0.key : nil })
      let loans = Set(choices.compactMap { $0.value == .loan ? $0.key : nil })
      let selected = transfers.union(loans).union(plan.feed.mapping.keys)
      for response in [earlier, batch] {
        if let issue = response.accounts.first(where: { selected.contains($0.id) && !$0.selectable }
        )?.issue {
          throw BankFailure.setup(issue)
        }
        guard selected.isSubset(of: response.accounts.filter(\.selectable).map(\.id)) else {
          throw BankFailure.setup(
            "A selected account is unavailable. Refresh your accounts or check access in SimpleFIN."
          )
        }
      }
      var seen = Set<String>()
      let rows = (batch.transactions + earlier.transactions).filter {
        selected.contains($0.account) && seen.insert($0.id).inserted
      }

      // Only the current budget period counts as a live sync. Feeding even an
      // empty 89-day window to receiveBank would advance old account cursors.
      let start = max(plan.periodStart, startOfHistory)
      let end = min(plan.end.plus(1), now)
      guard start <= end else { throw BankFailure.response }
      var live = batch
      live.transactions = rows.filter {
        plan.feed.mapping[$0.account] != nil && $0.date >= start && $0.date <= plan.end
          && $0.date <= plan.today
      }
      // Balance-only discovery can return a later timestamp than the first
      // transaction snapshot. Protect previously saved balances, not previews.
      plan.feed.accounts = importedAccounts.filter { plan.feed.mapping[$0.id] != nil }
      plan.receiveBank(live, window: DateInterval(start: start, end: end), now: now)
      // Remember loans only on the reviewed candidate. Cancelling keeps the old book.
      plan.feed.setLoans(loans)
      guard selected.isSubset(of: plan.feed.accounts.filter(\.selectable).map(\.id)) else {
        throw BankFailure.setup(
          "A selected account is unavailable. Refresh your accounts or check access in SimpleFIN.")
      }
      if let pendingAccess {
        try await vault.save(pendingAccess, for: plan.feed.id)
        if Task.isCancelled {
          try await vault.remove(plan.feed.id)
          return
        }
        self.pendingAccess = nil
      }
      onReady(plan, rows, transfers)
    } catch {
      report(error)
    }
  }
}
