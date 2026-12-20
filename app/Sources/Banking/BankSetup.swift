// SPDX-License-Identifier: MPL-2.0
import SwiftUI

extension EnvironmentValues {
  @Entry var bankSetupUpdating = false
}

struct BankSetup: View {
  @Binding var plan: Plan
  let onManual: () -> Void
  let onBack: () -> Void
  let onReview: ([BankTransaction], Set<String>) -> Void

  @Environment(\.openURL) private var openURL
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.bankSetupUpdating) private var updating
  @StateObject private var model = BankSetupModel()
  @State private var enteringToken = false
  @State private var typedToken = ""
  @FocusState private var tokenFieldFocused: Bool
  @State private var awaitingReturn = false
  @State private var work: Task<Void, Never>?
  @ScaledMetric(relativeTo: .largeTitle) private var titleSize = 34

  private var feed: BankFeed { model.draft.feed }
  private var busy: Bool { model.progress != nil }

  var body: some View {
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
            Label("Back", systemImage: "chevron.left")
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
          .buttonStyle(.borderless).frame(maxWidth: .infinity, minHeight: 44)
      }
      .disabled(busy || plan.isDemo)
      .controlSize(.large)
      .frame(maxWidth: feed.linked ? 550 : 440).padding(22).frame(maxWidth: .infinity)
    }
    .defaultScrollAnchor(.center, for: .alignment)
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
      .buttonStyle(.borderless).frame(maxWidth: .infinity, minHeight: 44)
  }

  private func claim(_ entries: [String], from entry: TokenEntry) {
    guard !busy else { return }
    // Drop the typed copy before claiming. A token works only once.
    typedToken = ""
    work = Task {
      await model.connect(entries, from: entry)
      // A paste without a usable token moves straight to the typed field.
      if entry == .pasted && model.problem == entry.refusal { tokenFieldFocused = true }
    }
  }

  @ViewBuilder private var token: some View {
    heading(
      "Paste & Connect",
      "Copy your one-time setup token from SimpleFIN Bridge. Paste or enter it here to see accounts at all your linked banks."
    )
    status
    PasteButton(payloadType: String.self) { strings in claim(strings, from: .pasted) }
    .labelStyle(ConnectLabel()).buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
    .accessibilityLabel("Paste & Connect")
    .accessibilityHint(TokenEntry.pasteHint)
    .frame(maxWidth: .infinity)
    Label(TokenEntry.pasteHint, systemImage: "info.circle")
      .font(.callout).foregroundStyle(Color.subtle).fixedSize(horizontal: false, vertical: true)
    VStack(alignment: .leading, spacing: 10) {
      Text("Or enter your setup token").font(.headline)
      SecureField("Setup token", text: $typedToken)
        .autocorrectionDisabled()
        .focused($tokenFieldFocused)
        .onSubmit { if canConnectTyped { claim([typedToken], from: .typed) } }
        .privacySensitive()
      Button {
        claim([typedToken], from: .typed)
      } label: {
        Label("Connect", systemImage: "link").frame(maxWidth: .infinity)
      }.buttonStyle(.bordered).disabled(!canConnectTyped)
    }.folio()
    Label(
      "We only read your clipboard when you paste. Your access key stays in Keychain on this device.",
      systemImage: "lock"
    )
    .font(.callout).foregroundStyle(Color.subtle)
    Link("Get a new setup token", destination: SimpleFIN.create)
      .frame(maxWidth: .infinity, minHeight: 44)
    Link("Manage or revoke access in Bridge", destination: SimpleFIN.manage)
      .frame(maxWidth: .infinity, minHeight: 44)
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
    let groups = Dictionary(grouping: feed.accounts) { $0.institution ?? "Other accounts" }
    heading(
      "Which accounts should we use?",
      "Choose one checking account and the cards you use. Savings, investments and loans help identify transfers and payments. Their balances won’t count as money to spend."
    )
    if feed.accounts.isEmpty && !busy && model.problem == nil {
      Text("No accounts found. Link a bank in SimpleFIN Bridge, then refresh.")
    }
    ForEach(groups.keys.sorted(), id: \.self) { bank in
      VStack(alignment: .leading, spacing: 14) {
        Label(bank, systemImage: "building.columns")
          .font(.headline).foregroundStyle(Color.inkAccent).accessibilityAddTraits(.isHeader)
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
        .buttonStyle(.borderless).frame(maxWidth: .infinity, minHeight: 44)
      Label(
        model.selectionProblem
          ?? "We’ll look for repeating payments over the last 89 days. Only activity from this budget period will be imported.",
        systemImage: "lock"
      ).font(.callout).foregroundStyle(Color.subtle)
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
    }
    Link("Manage or revoke access in Bridge", destination: SimpleFIN.manage)
      .frame(maxWidth: .infinity, minHeight: 44)
    if !model.existing {
      Text("If you leave setup, revoke this token in Bridge. You’ll need a new token next time.")
        .font(.callout).foregroundStyle(Color.subtle)
    }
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
      if account.selectable || use != .skip {
        Picker(
          "Use \(account.accountName) as",
          selection: Binding(
            get: { model.choices[account.id] ?? .skip },
            set: { model.choose($0, for: account) })
        ) {
          Text("Skip").tag(BankUse.skip)
          Text("Checking").tag(BankUse.checking)
          Text("Savings · transfers only").tag(BankUse.savings)
          Text("Investment · transfers only").tag(BankUse.investment)
          Text("Loan · payments only").tag(BankUse.loan)
          Text("New card").tag(BankUse.newCard)
          ForEach(model.draft.cards) { card in
            Text(model.draft.cardName(card)).tag(BankUse.card(card))
          }
        }.labelsHidden().pickerStyle(.menu).disabled(feed.needsToken)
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
