// SPDX-License-Identifier: MPL-2.0
import SwiftUI

extension BankAccount {
  var accountName: String {
    guard let institution, name.hasPrefix(institution + " · ") else { return name }
    return String(name.dropFirst(institution.count + 3))
  }

  var selectable: Bool { currency == "USD" && issue == nil }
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
    "Paste & Connect dimmed? Your clipboard has no text to paste. Copy the token again in SimpleFIN Bridge, or enter it below."

  var refusal: String {
    switch self {
    case .pasted:
      "Paste & Connect didn’t find one setup token on your clipboard. Copy the token again in SimpleFIN Bridge, or enter it below."
    case .typed:
      "That isn’t a SimpleFIN Bridge setup token. Check that you entered the whole token, then try again."
    }
  }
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

  var selectionProblem: String? {
    let checking = choices.values.filter { $0 == .checking }.count
    if checking == 0 { return "Choose a USD checking account to track income and bills." }
    if checking > 1 { return "Choose just one checking account." }
    var cards = Set<Card>()
    for account in draft.feed.accounts {
      guard let use = choices[account.id], use != .skip else { continue }
      if !account.selectable { return "Refresh or skip unavailable accounts to continue." }
      if case .card(let card) = use, !cards.insert(card).inserted {
        return "Choose a different card for each account."
      }
    }
    return nil
  }

  func choose(_ use: BankUse, for account: BankAccount) {
    guard progress == nil, use == .skip || account.selectable else { return }
    choices[account.id] = use
    problem = nil
  }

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
      let id = account.id
      let name = account.accountName.lowercased()
      // Bridge does not guarantee an account type. Prefer confirmed mappings,
      // including the destination of a previous import after reconnecting.
      if !feed.mapping.isEmpty && !newAccounts.contains(id) {
        choices[id] = .skip
      } else if let prior = feed.records.values.first(where: {
        $0.transaction.account == id && $0.status != .ignored
      }) {
        choices[id] = BankUse(prior.destination)
      } else if name.contains("saving") || name.contains("money market") {
        choices[id] = .savings
      } else if name.contains("checking") || name.contains("chequing") {
        choices[id] = choices.values.contains(.checking) ? .skip : .checking
      } else if !name.contains("debit")
        && ["card", "visa", "mastercard", "amex", "discover"]
          .contains(where: name.contains)
      {
        let match = draft.cards.first { card in
          let label = draft.cardName(card).lowercased()
          return !choices.values.contains(.card(card))
            && (label == name || label == account.name.lowercased())
        }
        choices[id] = match.map(BankUse.card) ?? .newCard
      } else {
        choices[id] = .skip
      }
    }
  }

  // Pasted and typed tokens share this path. Every refusal shows a problem, so a
  // tap never ends silently. A tap while a claim runs is ignored: the progress
  // label is already showing, and a second claim would waste the token.
  func connect(_ entries: [String], from entry: TokenEntry, now: Date = .now) async {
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
    await discover(token: token, now: now)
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
