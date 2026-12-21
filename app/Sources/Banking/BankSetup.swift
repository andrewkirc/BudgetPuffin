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
  let onReview: ([BankTransaction], Set<String>) -> Void

  @Environment(\.openURL) private var openURL
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.bankSetupUpdating) private var updating
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @StateObject private var model = BankSetupModel()
  @State private var enteringToken = false
  @State private var typedToken = ""
  @FocusState private var tokenFieldFocused: Bool
  @State private var awaitingReturn = false
  @State private var work: Task<Void, Never>?
  @State private var jump: String?
  @FocusState private var keyboardRow: String?
  @AccessibilityFocusState private var focusedRow: String?
  @ScaledMetric(relativeTo: .largeTitle) private var titleSize = 34

  private var feed: BankFeed { model.draft.feed }
  private var busy: Bool { model.progress != nil }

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
          if feed.linked {
            accounts
          } else {
            Coast().frame(height: 130).background(Color.tide)
              .clipShape(RoundedRectangle(cornerRadius: 22)).accessibilityHidden(true)
            if enteringToken { token } else { connect }
          }
          Button(updating || model.existing ? "Cancel" : "Set up manually", action: onManual)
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
    Button {
      enteringToken = true
      bridge(SimpleFIN.create)
    } label: {
      Label("Continue with SimpleFIN", systemImage: "arrow.up.right.square")
        .frame(maxWidth: .infinity)
    }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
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
    .labelStyle(ConnectLabel()).buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
    .accessibilityHint("Pastes your setup token and connects.")
    .frame(maxWidth: .infinity)
    Label(TokenEntry.pasteHint, systemImage: "info.circle")
      .font(.callout).foregroundStyle(Color.subtle).fixedSize(horizontal: false, vertical: true)
    VStack(alignment: .leading, spacing: 10) {
      Text("Or enter your setup token").font(.headline)
      SecureField("Setup token", text: $typedToken)
        .textFieldStyle(.roundedBorder)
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
      }.buttonStyle(.borderedProminent).disabled(!canConnectTyped)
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
    let groups = Dictionary(grouping: feed.accounts, by: \.bank)
    heading(
      "Which accounts should we use?",
      "Choose your checking accounts and the cards you use. Checking accounts add up to one balance. Savings, investments and loans help identify transfers and payments. Their balances won’t count as money to spend."
    )
    if feed.accounts.isEmpty && !busy && model.problem == nil {
      Text("No accounts found. Link a bank in SimpleFIN Bridge, then refresh.")
    }
    ForEach(groups.keys.sorted(), id: \.self) { bank in
      VStack(alignment: .leading, spacing: 14) {
        let title = Label(bank, systemImage: "building.columns")
          .font(.headline).foregroundStyle(Color.inkAccent).accessibilityAddTraits(.isHeader)
        if model.bulkAccounts(at: bank).count > 1 {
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
          row(account)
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
      }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
        .disabled(model.selectionProblem != nil)
        .accessibilityHint(model.selectionProblem ?? "")
    }
    Link("Manage or revoke access in Bridge", destination: SimpleFIN.manage)
      .frame(maxWidth: .infinity).setupTarget()
    if !model.existing {
      Text("If you leave setup, revoke this token in Bridge. You’ll need a new token next time.")
        .font(.callout).foregroundStyle(Color.subtle)
    }
  }

  // Says what blocks the next step and links to each row to fix. Choices only
  // change when the user changes them.
  private func issueBox(_ issue: SelectionIssue) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Label(issue.message, systemImage: "exclamationmark.triangle.fill")
        .font(.body.weight(.semibold)).foregroundStyle(Color.coral)
        .fixedSize(horizontal: false, vertical: true)
      ForEach(feed.accounts.filter { issue.accounts.contains($0.id) }) { account in
        Button {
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

  // Changes every open account at one bank. Each row stays editable afterward.
  private func setAll(_ bank: String) -> some View {
    Menu {
      Section("Existing budget accounts keep their choice. Only Skip all clears checking, investment and loan.") {
        Button("New card for each") { model.chooseAll(.newCard, at: bank) }
          .disabled(model.bulkChanges(.newCard, at: bank).isEmpty)
        Button("Savings") { model.chooseAll(.savings, at: bank) }
          .disabled(model.bulkChanges(.savings, at: bank).isEmpty)
        Button("Skip all") { model.chooseAll(.skip, at: bank) }
          .disabled(model.bulkChanges(.skip, at: bank).isEmpty)
      }
    } label: {
      Text("Set all").setupTarget()
    }
    .menuStyle(.button).buttonStyle(.borderless).fixedSize()
    .accessibilityLabel("Set all accounts at \(bank)")
    .disabled(feed.needsToken)
  }

  private func row(_ account: BankAccount) -> some View {
    let use = model.choices[account.id] ?? .skip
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
        Text(account.issue ?? "Only USD accounts are supported.")
          .font(.callout).foregroundStyle(Color.coral)
      }
      if model.newAccounts.contains(account.id) {
        Text("New account").font(.callout.bold()).foregroundStyle(Color.inkAccent)
      }
      if let issue = model.selectionIssue, issue.accounts.contains(account.id) {
        Label(issue.note, systemImage: "exclamationmark.triangle.fill")
          .font(.callout.weight(.semibold)).foregroundStyle(Color.coral)
          .fixedSize(horizontal: false, vertical: true)
      }
      if account.selectable || use != .skip {
        Picker(
          "Use \(account.accountName) as",
          selection: Binding(
            get: { model.choices[account.id] ?? .skip },
            set: { model.choose($0, for: account) })
        ) {
          Text("Skip").tag(BankUse.skip)
          Text("Checking").tag(BankUse.checking)
          Text("Savings").tag(BankUse.savings)
          Text("Investment").tag(BankUse.investment)
          Text("Loan").tag(BankUse.loan)
          Text("New card").tag(BankUse.newCard)
          ForEach(model.draft.cards) { card in
            Text(model.draft.cardName(card)).tag(BankUse.card(card))
          }
        }.labelsHidden().pickerStyle(.menu).disabled(feed.needsToken)
          .setupTarget()
          .focused($keyboardRow, equals: account.id)
          .accessibilityFocused($focusedRow, equals: account.id)
        if use == .savings {
          Text("Transfers from checking help identify money you set aside. This balance stays out of checking.")
            .font(.callout).foregroundStyle(Color.subtle).fixedSize(horizontal: false, vertical: true)
        }
        if use == .investment {
          Text(
            "Transfers with checking are recognized as money set aside, not bills or income. Holdings, trades and this balance aren’t tracked."
          ).font(.callout).foregroundStyle(Color.subtle).fixedSize(horizontal: false, vertical: true)
        }
        if use == .loan {
          Text(
            "Repeating payments from checking that reach this loan are suggested as bills. The loan balance and its activity aren’t imported."
          ).font(.callout).foregroundStyle(Color.subtle).fixedSize(horizontal: false, vertical: true)
        }
      }
    }.accessibilityElement(children: .contain).privacySensitive()
      .id(account.id)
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
