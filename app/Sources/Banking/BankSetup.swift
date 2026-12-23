// SPDX-License-Identifier: MPL-2.0
import SwiftUI

extension EnvironmentValues {
  @Entry var bankSetupUpdating = false
}

private extension View {
  @ViewBuilder func setupTarget() -> some View {
    #if os(iOS)
      frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
    #else
      self
    #endif
  }
}

struct BankSetup: View {
  @Binding var plan: Plan
  let onManual: () -> Void
  let onBack: () -> Void
  @ObservedObject var model: BankSetupModel
  let onDiscard: () -> Void
  let onReview: ([BankTransaction], Set<String>) -> Void

  @Environment(\.openURL) private var openURL
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.bankSetupUpdating) private var updating
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var enteringToken = false
  @State private var typedToken = ""
  @FocusState private var tokenFieldFocused: Bool
  @State private var awaitingReturn = false
  @State private var work: Task<Void, Never>?
  @State private var jump: String?
  @State private var onlyUnresolved = false
  @State private var confirmingSkip = false
  @FocusState private var keyboardRow: String?
  @AccessibilityFocusState private var focusedRow: String?
  @ScaledMetric(relativeTo: .largeTitle) private var titleSize = 34

  private var feed: BankFeed { model.draft.feed }
  private var busy: Bool { model.progress != nil }
  private var exitTitle: String {
    if !updating && !model.existing { return "Set up manually" }
    return feed.linked && !model.existing ? "Continue later" : "Cancel"
  }

  var body: some View {
    ScrollViewReader { proxy in
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          HStack {
            Button {
              if enteringToken && !feed.linked {
                model.problem = nil
                typedToken = ""
                enteringToken = false
              } else {
                onBack()
              }
            } label: {
              Label("Back", systemImage: "chevron.left").setupTarget()
            }.keyboardShortcut(.cancelAction)
            Spacer()
            Text(feed.linked ? "Accounts" : "Connect").foregroundStyle(Color.subtle)
          }.buttonStyle(.borderless)
          if model.restoreFailed {
            status
            Button("Retry") {
              model.retryRestore(plan, updating: updating)
              if feed.linked && feed.accounts.isEmpty { refresh() }
            }
            Button("Discard bank setup…", role: .destructive, action: onDiscard)
          } else if feed.linked {
            if let message = model.resumeWarning {
              Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(Color.coral)
            } else if !model.existing {
              Label("You can go back and resume on this device.", systemImage: "checkmark.circle")
                .font(.callout).foregroundStyle(Color.subtle)
            }
            accounts
          } else {
            Coast().frame(height: 130).background(Color.tide)
              .clipShape(RoundedRectangle(cornerRadius: 22)).accessibilityHidden(true)
            if enteringToken { token } else { connect }
          }
          Button(exitTitle, action: onManual)
            .buttonStyle(.borderless).frame(maxWidth: .infinity).setupTarget()
        }
        .disabled(busy || plan.isDemo)
        .controlSize(.large)
        .frame(maxWidth: feed.linked ? 550 : 440).padding(22).frame(maxWidth: .infinity)
      }
      .scrollDismissesKeyboard(.interactively)
      .defaultScrollAnchor(.center, for: .alignment)
      // Bring a row named in a problem into view and move VoiceOver to it.
      .task(id: jump) {
        guard let id = jump else { return }
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
          proxy.scrollTo(id, anchor: .center)
        }
        if !reduceMotion { try? await Task.sleep(for: .milliseconds(300)) }
        guard !Task.isCancelled else { return }
        keyboardRow = id
        focusedRow = id
        jump = nil
      }
      .onChange(of: feed.linked && !busy ? model.selectionProblem : nil) { _, problem in
        if let problem { AccessibilityNotification.Announcement(problem).post() }
      }
    }
    .background(Color.paper.ignoresSafeArea())
    .interactiveDismissDisabled(busy)
    .onAppear {
      model.start(plan, updating: updating)
      if feed.linked && feed.accounts.isEmpty && !feed.needsToken { refresh() }
    }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active && awaitingReturn { refresh() }
    }
    .onChange(of: feed.attempts) { _, attempts in
      // The parent can retain the quota on cancellation without keeping imports.
      if model.existing && feed.id == plan.feed.id { plan.feed.attempts = attempts }
    }
    .onDisappear { work?.cancel() }
  }

  private func heading(_ title: String, _ detail: String) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(title).font(.editorial(titleSize)).accessibilityAddTraits(.isHeader)
      Text(detail).foregroundStyle(Color.subtle)
    }.fixedSize(horizontal: false, vertical: true)
  }

  private func bridge(_ url: URL) {
    awaitingReturn = feed.linked
    openURL(url) { opened in
      if !opened {
        awaitingReturn = false
        model.problem = "Couldn’t open SimpleFIN Bridge. Check your browser settings and try again."
      }
    }
  }

  private func refresh() {
    awaitingReturn = false
    work = Task { await model.discover() }
  }

  private func detail(_ title: String, _ text: String, icon: String) -> some View {
    Label {
      VStack(alignment: .leading, spacing: 4) {
        Text(title).font(.headline)
        Text(text).font(.callout).foregroundStyle(Color.subtle)
      }
    } icon: {
      Image(systemName: icon).foregroundStyle(Color.inkAccent)
    }.accessibilityElement(children: .combine)
  }

  @ViewBuilder private var connect: some View {
    heading(
      "Connect your banks",
      "Sign in to SimpleFIN Bridge in your browser and link your banks. Copy one setup token for all of them, then come back here."
    )
    VStack(alignment: .leading, spacing: 14) {
      detail(
        "Read-only access",
        "BudgetPuffin can read balances and transactions. We can’t move money or see your bank password.",
        icon: "lock"
      )
      Divider()
      detail(
        "SimpleFIN subscription",
        "Review current pricing and bank coverage in Bridge before subscribing.",
        icon: "creditcard"
      )
    }.folio()
    status
    Button {
      enteringToken = true
      bridge(SimpleFIN.create)
    } label: {
      Label("Continue with SimpleFIN", systemImage: "arrow.up.right.square")
        .frame(maxWidth: .infinity)
    }.buttonStyle(.primary).keyboardShortcut(.defaultAction)
    Button("I already have a setup token") { enteringToken = true }
      .buttonStyle(.borderless).frame(maxWidth: .infinity).setupTarget()
  }

  private func claim(_ entries: [String], from entry: TokenEntry) {
    guard !busy else { return }
    work = Task {
      await model.connect(entries, from: entry) {
        typedToken = ""
        tokenFieldFocused = false
      }
      if let error = model.problem, !feed.linked {
        if error == entry.refusal { tokenFieldFocused = true }
        AccessibilityNotification.Announcement(error).post()
      }
    }
  }

  @ViewBuilder private var token: some View {
    heading(
      "Connect with a setup token",
      "Copy your one-time setup token from SimpleFIN Bridge. Paste or enter it here to see accounts at all your linked banks."
    )
    PasteButton(payloadType: String.self) { strings in claim(strings, from: .pasted) }
    .labelStyle(ConnectLabel()).buttonStyle(.primary).buttonBorderShape(.capsule)
    .accessibilityHint("Pastes your setup token and connects.")
    .frame(maxWidth: .infinity)
    Label(TokenEntry.pasteHint, systemImage: "info.circle")
      .font(.callout).foregroundStyle(Color.subtle).fixedSize(horizontal: false, vertical: true)
    VStack(alignment: .leading, spacing: 10) {
      Text("Or enter your setup token").font(.headline)
      SecureField("Setup token", text: $typedToken)
        .textFieldStyle(.paper)
        .autocorrectionDisabled()
        .focused($tokenFieldFocused)
        .privacySensitive()
        #if os(iOS)
          .textInputAutocapitalization(.never).submitLabel(.go)
          .onSubmit { if canConnectTyped { claim([typedToken], from: .typed) } }
        #else
          .onAppear { tokenFieldFocused = true }
        #endif
      status
      Button {
        claim([typedToken], from: .typed)
      } label: {
        Label("Connect", systemImage: "link").frame(maxWidth: .infinity)
      }.buttonStyle(.primary).disabled(!canConnectTyped)
        #if os(macOS)
          .keyboardShortcut(.defaultAction)
        #endif
    }.folio()
    Label(
      "We only read your clipboard when you paste. Your access key stays in Keychain on this device.",
      systemImage: "lock"
    )
    .font(.callout).foregroundStyle(Color.subtle)
    Link("Get a new setup token", destination: SimpleFIN.create)
      .frame(maxWidth: .infinity).setupTarget()
    Link("Manage or revoke access in Bridge", destination: SimpleFIN.manage)
      .frame(maxWidth: .infinity).setupTarget()
  }

  private var canConnectTyped: Bool {
    !typedToken.allSatisfy(\.isWhitespace)
  }

  @ViewBuilder private var status: some View {
    if let progress = model.progress {
      ProgressView(progress).frame(maxWidth: .infinity)
    } else if let issue = model.problem ?? feed.issue {
      Label(issue, systemImage: "exclamationmark.triangle")
        .font(.callout).foregroundStyle(Color.coral).fixedSize(horizontal: false, vertical: true)
    }
  }

  @ViewBuilder private var accounts: some View {
    let pending = model.unresolved
    let filtering = onlyUnresolved && !pending.isEmpty
    let groups = Dictionary(grouping: filtering ? pending : feed.accounts, by: \.bank)
    let names = model.proposedCardNames
    heading(
      "Review your accounts",
      "Choose at least one checking account for income and bills. Link cards to track spending, or choose Skip to leave an account out."
    )
    if !feed.accounts.isEmpty {
      summary(pending.count)
        .disabled(feed.needsToken)
        .onChange(of: pending.isEmpty) { _, empty in
          if empty { onlyUnresolved = false }
        }
    }
    if feed.accounts.isEmpty && !busy && model.problem == nil {
      Text("No accounts found. Link a bank in SimpleFIN Bridge, then refresh.")
    }
    ForEach(groups.keys.sorted(), id: \.self) { bank in
      VStack(alignment: .leading, spacing: 14) {
        let title = Label(bank, systemImage: "building.columns")
          .font(.headline).foregroundStyle(Color.inkAccent).accessibilityAddTraits(.isHeader)
        if !filtering && model.bulkAccounts(at: bank).count > 1 {
          ViewThatFits(in: .horizontal) {
            HStack {
              title.fixedSize()
              Spacer()
              setAll(bank)
            }
            VStack(alignment: .leading, spacing: 4) {
              title.fixedSize(horizontal: false, vertical: true)
              setAll(bank)
            }
          }
        } else {
          title
        }
        ForEach(groups[bank] ?? []) { account in
          Divider()
          row(account, proposedName: names[account.id])
        }
      }.folio()
    }
    if !feed.needsToken {
      Button {
        bridge(SimpleFIN.manage)
      } label: {
        Label("Add another bank", systemImage: "plus").frame(maxWidth: .infinity)
      }.buttonStyle(.bordered)
      Text("Link the bank in Bridge, then return here. We’ll refresh without a new token.")
        .font(.callout).foregroundStyle(Color.subtle)
    }
    status
    if !feed.needsToken {
      Button("Refresh accounts", action: refresh)
        .buttonStyle(.borderless).frame(maxWidth: .infinity).setupTarget()
      if let issue = model.selectionIssue {
        issueBox(issue)
      } else {
        if model.checkingTotal.count > 1 {
          Label(
            "\(model.checkingTotal.count) checking accounts count as one balance of \(model.checkingTotal.balance.usd). Matched transfers between them aren’t income or spending.",
            systemImage: "info.circle"
          ).font(.callout).foregroundStyle(Color.subtle)
        }
        Label(
          "We’ll look for repeating payments over the last 89 days. Only activity from this budget period will be imported.",
          systemImage: "lock"
        ).font(.callout).foregroundStyle(Color.subtle)
      }
      Button {
        work = Task {
          await model.review { candidate, history, savings in
            plan = candidate
            onReview(history, savings)
          }
        }
      } label: {
        Label("Find income and bills", systemImage: "arrow.right").frame(maxWidth: .infinity)
      }.buttonStyle(.primary).keyboardShortcut(.defaultAction)
        .disabled(model.selectionProblem != nil)
        .accessibilityHint(model.selectionProblem ?? "")
    }
    Link("Manage or revoke access in Bridge", destination: SimpleFIN.manage)
      .frame(maxWidth: .infinity).setupTarget()
    if !model.existing && !busy {
      Button("Discard bank setup…", role: .destructive) { onDiscard() }
        .buttonStyle(.borderless).frame(maxWidth: .infinity).setupTarget()
    }
  }

  // Jump directly to problems even when the review filter hides those rows.
  private func issueBox(_ issue: SelectionIssue) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Label(issue.message, systemImage: "exclamationmark.triangle.fill")
        .font(.body.weight(.semibold)).foregroundStyle(Color.coral)
        .fixedSize(horizontal: false, vertical: true)
      ForEach(feed.accounts.filter { issue.accounts.contains($0.id) }) { account in
        Button {
          onlyUnresolved = false
          jump = account.id
        } label: {
          Label("Show \(account.accountName) · \(account.bank)", systemImage: "arrow.up")
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading).setupTarget()
        }.buttonStyle(.borderless)
          .accessibilityHint("Moves to this account in the list.")
      }
    }
    .padding(16).frame(maxWidth: .infinity, alignment: .leading)
    .background(Color.coral.opacity(0.1), in: RoundedRectangle(cornerRadius: 14))
    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.coral, lineWidth: 1.5))
    .accessibilityElement(children: .contain)
  }

  private func summary(_ remaining: Int) -> some View {
    let checking = model.checkingTotal
    let selected = feed.accounts.filter(\.selectable)
    let cards = selected.filter { model.choices[$0.id]?.role == .newCard }
    let debt = cards.reduce(0) { $0 - min(0, $1.balance) }
    let credit = cards.reduce(0) { $0 + max(0, $1.balance) }
    let savings = selected.filter { [.savings, .investment].contains(model.choices[$0.id]) }
    let loans = selected.filter { model.choices[$0.id] == .loan }
    let skipped = selected.filter { model.choices[$0.id] == .skip }.count
    let unavailable = feed.accounts.count - selected.count
    let suggestions = model.suggested.count
    return VStack(alignment: .leading, spacing: 10) {
      Text("All accounts").font(.headline).accessibilityAddTraits(.isHeader)
      Group {
        LabeledContent("Combined checking (\(checking.count))", value: checking.balance.usd)
        LabeledContent("Card debt (\(cards.count))", value: debt.usd)
        if credit > 0 { LabeledContent("Card credit", value: credit.usd) }
        if !savings.isEmpty {
          LabeledContent(
            "Savings and investments (\(savings.count))",
            value: savings.reduce(0) { $0 + $1.balance }.usd)
        }
        if !loans.isEmpty {
          LabeledContent(
            "Loans (\(loans.count))", value: loans.reduce(0) { $0 + $1.owed }.usd)
        }
        LabeledContent("Skipped", value: String(skipped))
        if unavailable > 0 { LabeledContent("Unavailable", value: String(unavailable)) }
        LabeledContent("Needs review", value: String(remaining)).fontWeight(.semibold)
      }.monospacedDigit().privacySensitive()
      if suggestions > 0 && !onlyUnresolved {
        Button("Accept suggestions (\(suggestions))") { model.acceptSuggestions() }
          .buttonStyle(.bordered).setupTarget()
          .accessibilityHint("Confirms preselected account types. You can still edit them.")
      }
      if remaining > 0 {
        Divider()
        Toggle("Show only accounts needing review", isOn: $onlyUnresolved).toggleStyle(.switch)
        Button("Skip remaining (\(remaining))…") { confirmingSkip = true }
          .buttonStyle(.borderless).setupTarget()
          .confirmationDialog(
            "Skip \(remaining) \(remaining == 1 ? "account" : "accounts")?",
            isPresented: $confirmingSkip, titleVisibility: .visible
          ) {
            Button("Skip remaining (\(remaining))", role: .destructive) { model.skipRemaining() }
            Button("Cancel", role: .cancel) {}
          } message: {
            Text("Only accounts marked Needs review will be skipped. You can change each choice before continuing.")
          }
      }
    }.folio()
  }

  private func setAll(_ bank: String) -> some View {
    Menu {
      Section("Only unconfirmed accounts at this bank will change. You can edit each one afterward.") {
        bulkAction("New card for each", .newCard, bank)
        bulkAction("Savings", .savings, bank)
        bulkAction("Skip", .skip, bank)
      }
    } label: {
      Text("Set unconfirmed").setupTarget()
    }
    .menuStyle(.button).buttonStyle(.borderless).fixedSize()
    .accessibilityLabel("Set unconfirmed accounts at \(bank)")
    .disabled(feed.needsToken)
  }

  private func bulkAction(_ title: String, _ use: BankUse, _ bank: String) -> some View {
    let count = model.bulkChanges(use, at: bank).count
    return Button("\(title) (\(count))") { model.chooseAll(use, at: bank) }.disabled(count == 0)
  }

  private func row(_ account: BankAccount, proposedName: String?) -> some View {
    let use = model.choices[account.id]
    return VStack(alignment: .leading, spacing: 6) {
      let name = Text(account.accountName).font(.headline)
      let balance = Text(account.balance.usd).monospacedDigit()
        .accessibilityLabel("Bank balance \(account.balance.usd)")
      if account.selectable {
        ViewThatFits(in: .horizontal) {
          HStack {
            name.fixedSize()
            Spacer()
            balance.fixedSize()
          }
          VStack(alignment: .leading, spacing: 4) {
            name
            balance.lineLimit(1).minimumScaleFactor(0.65)
          }
        }
        Text("Updated \(account.updated.formatted(date: .abbreviated, time: .shortened))")
          .font(.caption).foregroundStyle(Color.subtle)
      } else {
        name
        Label("Unavailable", systemImage: "nosign").font(.callout.bold())
        Text(account.issue ?? "Only USD accounts are supported.")
          .font(.callout).foregroundStyle(Color.coral)
      }
      if model.newAccounts.contains(account.id) {
        Text("New account").font(.callout.bold()).foregroundStyle(Color.inkAccent)
      }
      if account.selectable && use == nil {
        Label("Needs review", systemImage: "questionmark.circle")
          .font(.callout.bold()).foregroundStyle(Color.inkAccent)
      }
      if account.selectable, let note = model.choiceNote(for: account) {
        Text(note).font(.callout).foregroundStyle(Color.subtle)
      }
      if let issue = model.selectionIssue, issue.accounts.contains(account.id), use != nil {
        Label(issue.note, systemImage: "exclamationmark.triangle.fill")
          .font(.callout.weight(.semibold)).foregroundStyle(Color.coral)
          .fixedSize(horizontal: false, vertical: true)
      }
      if account.selectable || (use != nil && use != .skip) {
        Group {
          rolePicker(account)
          if account.selectable {
            if let use {
              if use.role == .newCard {
                cardPicker(account, use: use, proposedName: proposedName)
              } else {
                Text(use.explanation).font(.callout).foregroundStyle(Color.subtle)
              }
            } else if let hint = model.hint(for: account) {
              Button("Use \(choiceTitle(hint))") { model.choose(hint, for: account) }
                .buttonStyle(.bordered).setupTarget()
            }
          }
          if model.canReset(account) {
            Button("Reset choice") { model.resetChoice(for: account) }
              .buttonStyle(.borderless).setupTarget()
              .accessibilityLabel("Reset choice for \(account.accountName)")
          }
        }.disabled(feed.needsToken)
      }
    }.accessibilityElement(children: .contain).privacySensitive()
      .id(account.id)
  }

  private func rolePicker(_ account: BankAccount) -> some View {
    let selection = Binding<BankUse?>(
      get: { model.choices[account.id]?.role },
      set: { role in
        guard let role, role != model.choices[account.id]?.role else { return }
        model.choose(role, for: account)
      })
    return Picker("Account type for \(account.accountName)", selection: selection) {
      Text("Choose account type").tag(nil as BankUse?).disabled(true)
      ForEach([BankUse.checking, .savings, .newCard, .investment, .loan, .skip], id: \.self) { role in
        Text(choiceTitle(role)).tag(Optional(role))
          .disabled(!account.selectable && role != .skip)
      }
    }
    .labelsHidden().pickerStyle(.menu).setupTarget()
    .focused($keyboardRow, equals: account.id)
    .accessibilityFocused($focusedRow, equals: account.id)
  }

  private func choiceTitle(_ use: BankUse) -> String {
    switch use {
    case .checking: "Checking"
    case .savings: "Savings"
    case .newCard: "Credit card"
    case .investment: "Investment"
    case .loan: "Loan"
    case .skip: "Skip"
    case .card(let card): "existing card “\(model.draft.cardName(card))”"
    }
  }

  @ViewBuilder private func cardPicker(
    _ account: BankAccount, use: BankUse, proposedName: String?
  ) -> some View {
    let cards = model.availableCards
    if !cards.isEmpty {
      Picker(
        "Budget card for \(account.accountName)",
        selection: Binding(
          get: { model.choices[account.id] ?? .newCard },
          set: { model.choose($0, for: account) })
      ) {
        Text("Create new card").tag(BankUse.newCard)
        Section("Link existing card") {
          ForEach(cards) { card in
            Text(model.draft.cardName(card)).tag(BankUse.card(card))
          }
        }
      }.labelsHidden().pickerStyle(.menu).setupTarget()
    }
    Group {
      if case .card(let card) = use {
        Text("Links to “\(model.draft.cardName(card))” and keeps its history.")
      } else if let proposedName {
        Text("Creates “\(proposedName)”.")
        if !cards.isEmpty {
          Text("Already tracking this card? Link it above to avoid a duplicate.")
        }
      } else {
        Text("Can’t create another card. Link an existing card or choose Skip.")
      }
      if account.balance > 0 {
        Text("This positive balance counts as \(account.balance.usd) in card credit.")
      } else if account.balance < 0 {
        Text("This balance counts as \((-account.balance).usd) in card debt.")
      }
    }.font(.callout).foregroundStyle(Color.subtle)
  }
}

private extension BankUse {
  // The first picker treats new and linked cards as a single account type.
  var role: BankUse {
    if case .card = self { return .newCard }
    return self
  }

  var explanation: String {
    switch self {
    case .checking: "Adds to combined checking. Matched transfers between checking accounts are excluded from income and spending."
    case .savings: "Shows the balance on your Savings page and helps identify transfers. It stays out of checking."
    case .investment: "Shows the balance on your Savings page, with its holdings when the bank lists them. Trades aren’t imported."
    case .loan: "Shows what you owe on Debt payoff, or Mortgage for a home loan, and helps find the payments from checking. It never counts as spending."
    case .skip: "Excluded from this import."
    case .newCard, .card: ""
    }
  }
}

private struct ConnectLabel: LabelStyle {
  func makeBody(configuration: Configuration) -> some View {
    HStack {
      configuration.icon
      Text("Paste & Connect")
    }
  }
}
