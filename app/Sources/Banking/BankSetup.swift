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
  var connection: AccountList.Connection?
  let onDiscard: () -> Void
  let onReview: ([BankTransaction], Set<String>) -> Void
  var onSaveTypes: () -> Void = {}

  @Environment(\.openURL) private var openURL
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.bankSetupUpdating) private var updating
  @State private var enteringToken = false
  @State private var typedToken = ""
  @FocusState private var tokenFieldFocused: Bool
  @State private var awaitingReturn = false
  @State private var work: Task<Void, Never>?
  @ScaledMetric(relativeTo: .largeTitle) private var titleSize = 34
  @ScaledMetric(relativeTo: .headline) private var iconWidth = 24.0

  private var feed: BankFeed { model.draft.feed }
  private var busy: Bool { model.progress != nil }

  var body: some View {
    Group {
      // Each step scrolls on its own, so a new one always opens at the top.
      if feed.linked && !model.restoreFailed {
        AccountList(
          model: model, updating: updating, connection: model.existing ? connection : nil,
          back: onBack, manual: onManual, discard: onDiscard, refresh: refresh,
          openBridge: { bridge(SimpleFIN.manage) }, next: review, saveOnly: saveTypes)
      } else {
        start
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

  private var start: some View {
    ScrollViewReader { proxy in startPage.environment(\.scroller, proxy) }
  }

  private var startPage: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        HStack {
          Button {
            if enteringToken {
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
          Text("Connect").foregroundStyle(Color.subtle)
        }.buttonStyle(.borderless).clearsWindowButtons()
        if model.restoreFailed {
          status
          Button("Retry") {
            model.retryRestore(plan, updating: updating)
            if feed.linked && feed.accounts.isEmpty { refresh() }
          }
          Button("Discard bank setup…", role: .destructive, action: onDiscard)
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
      .frame(maxWidth: 440).padding(22).frame(maxWidth: .infinity)
    }
    .scrollDismissesKeyboard(.interactively)
    .defaultScrollAnchor(.center, for: .alignment)
  }

  private func review() {
    model.acceptSuggestions()
    work = Task {
      await model.review { candidate, history, savings in
        plan = candidate
        onReview(history, savings)
      }
    }
  }

  private func saveTypes() {
    model.acceptSuggestions()
    work = Task {
      await model.saveTypes {
        plan = $0
        onSaveTypes()
      }
    }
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
      // One width, so both explanations line up.
      Image(systemName: icon).foregroundStyle(Color.inkAccent).frame(width: iconWidth)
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
    }.folio().staysInView(whileTyping: tokenFieldFocused, anchor: .bottom)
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
}

private struct ConnectLabel: LabelStyle {
  func makeBody(configuration: Configuration) -> some View {
    HStack {
      configuration.icon
      Text("Paste & Connect")
    }
  }
}
