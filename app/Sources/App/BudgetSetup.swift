// SPDX-License-Identifier: MPL-2.0
import SwiftUI

/// Keep imports and edits off the live book until the user confirms the review.
struct BudgetSetup: View {
  enum Path { case banks, manual }

  @State private var original: Plan
  @State private var draft: Plan
  @State private var path: Path
  @State private var reviewing = false
  @State private var analyzing = false
  @State private var suggestions: [PaymentSuggestion] = []
  // Where each reviewed item came from, and the review kept while the user changes accounts.
  @State private var shown = MergedPaymentReview(fresh: [])
  @State private var carryover: PaymentReviewCarryover?
  @State private var savingsReports: [SavingsTransferReport] = []
  @State private var checking = ""
  // The same question and answer for manual and bank setup.
  @State private var keep = "500"
  @State private var keepSuggested = false
  @FocusState private var balanceFocused: Bool
  // What the keyboard leaves of the window.
  @State private var room = CGFloat.infinity
  @State private var leaving = false
  @State private var cleanupFailed = false
  @State private var confirmingDiscard = false
  @StateObject private var model: BankSetupModel
  private let pending: PendingBankSetup
  private let updating: Bool
  private let connection: AccountList.Connection?
  private let onCancel: (BankFeed) -> Void
  private let onSave: (Plan) -> Void

  init(
    plan: Plan, path: Path, updating: Bool, pending: PendingBankSetup,
    connection: AccountList.Connection? = nil,
    onCancel: @escaping (BankFeed) -> Void, onSave: @escaping (Plan) -> Void
  ) {
    _original = State(initialValue: plan)
    _draft = State(initialValue: plan)
    _path = State(initialValue: path)
    self.updating = updating
    self.connection = connection
    self.pending = pending
    _model = StateObject(wrappedValue: BankSetupModel(pending: pending))
    self.onCancel = onCancel
    self.onSave = onSave
  }

  var body: some View {
    ZStack {
      if path == .banks {
        // Keep the discovery results and selections alive when going back from review.
        BankSetup(
          plan: $draft, onManual: { leave(manual: true) }, onBack: { leave() },
          model: model, connection: connection, onDiscard: { confirmingDiscard = true },
          onReview: findPayments, onSaveTypes: save
        )
        .environment(\.bankSetupUpdating, updating)
        .opacity(reviewing || analyzing ? 0 : 1)
        .disabled(reviewing || analyzing).accessibilityHidden(reviewing || analyzing)
        if analyzing { ProgressView("Finding recurring payments…") }
      } else if !reviewing {
        manual
      }
      if reviewing {
        PaymentReview(
          plan: draft, suggestions: $suggestions, manual: path == .manual,
          updating: updating, savingsReports: savingsReports,
          missedPay: path == .banks ? model.missedPay : nil, useForPay: useForPay,
          keep: updating ? nil : $keep, onBack: goBack, onConfirm: confirm)
      }
    }
    .background(Color.paper.ignoresSafeArea()).disabled(leaving)
    .interactiveDismissDisabled()
    .confirmationDialog(
      "Discard bank setup?", isPresented: $confirmingDiscard, titleVisibility: .visible
    ) {
      Button(path == .manual ? "Discard and finish manually" : "Discard bank setup", role: .destructive) {
        discard()
      }
      Button("Keep setup", role: .cancel) {}
    } message: {
      Text("You’ll lose your account choices and need a new setup token. To revoke access, disable the unused connection in SimpleFIN Bridge.")
    }
    .alert("Couldn’t remove bank access from Keychain", isPresented: $cleanupFailed) {
      Button("OK", role: .cancel) {}
    } message: {
      Text("Unlock your device and try again. You can also revoke access in SimpleFIN Bridge.")
    }
  }

  private var manual: some View {
    ScrollViewReader { proxy in manualPage.environment(\.scroller, proxy) }
  }

  private var manualPage: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        Button("Back", systemImage: "chevron.left") { leave() }
          .buttonStyle(.borderless).keyboardShortcut(.cancelAction).clearsWindowButtons()
        // While typing in a short space, the picture would push Back off the screen.
        if !balanceFocused || room >= 560 {
          Coast().frame(height: 128).background(Color.tide)
            .clipShape(RoundedRectangle(cornerRadius: 20)).accessibilityHidden(true)
        }
        Text("Start with checking").font(.editorial(34)).accessibilityAddTraits(.isHeader)
        Text(
          "Use the balance before anything that comes in or goes out today. Leave out savings you don’t plan to spend."
        )
        .foregroundStyle(Color.subtle).fixedSize(horizontal: false, vertical: true)
        Text("How much is in checking today?").font(.headline)
          .fixedSize(horizontal: false, vertical: true)
        HStack(spacing: 8) {
          Text("$").font(.title2).foregroundStyle(Color.subtle).accessibilityHidden(true)
          TextField("How much is in checking today?", text: $checking, prompt: Text("0.00"))
            .labelsHidden().textFieldStyle(.paper).controlSize(.large).font(.title2)
            .focused($balanceFocused).startsTyping { balanceFocused = true }
            #if os(iOS)
              .keyboardType(.numbersAndPunctuation).submitLabel(.next)
              .onSubmit(prepareManualReview)
            #endif
        }
        if !checking.isEmpty && parse(checking) == nil {
          Text("Enter a dollar amount such as 1250.50.").font(.callout).foregroundStyle(Color.coral)
        }
        Button(action: prepareManualReview) {
          Text("Add income and bills").frame(maxWidth: .infinity, minHeight: 32)
        }.buttonStyle(.primary).controlSize(.large)
          .keyboardShortcut(.defaultAction).disabled(parse(checking) == nil)
          .staysInView(whileTyping: balanceFocused, anchor: .bottom)
        Button(pending.exists ? "Continue bank setup" : "Connect my banks instead") {
          draft = original
          path = .banks
        }.buttonStyle(.borderless)
      }.frame(maxWidth: 440).padding(24).frame(maxWidth: .infinity)
    }.defaultScrollAnchor(.center, for: .alignment).scrollDismissesKeyboard(.interactively)
      .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { room = $0 }
  }

  private func prepareManualReview() {
    guard let balance = parse(checking) else { return }
    draft.setChecking(balance, on: draft.today)
    draft.balanceEntered = true
    // Keeping back $500 of a small balance would leave nothing to spend on the first day.
    if !keepSuggested && balance < 100_000 { keep = "0" }
    keepSuggested = true
    reviewing = true
  }

  private func findPayments(_ history: [BankTransaction], _ savings: Set<String>) {
    let candidate = draft
    let earlier = carryover
    analyzing = true
    Task {
      let (review, reports) = await Task.detached(priority: .userInitiated) {
        let analysis = candidate.analyzePayments(from: history, savings: savings)
        return (
          candidate.mergeReview(
            analysis.suggestions, keeping: earlier, excludedIDs: analysis.excludedIDs),
          analysis.savings
        )
      }.value
      shown = review
      suggestions = review.suggestions
      savingsReports = reports
      carryover = nil
      analyzing = false
      // Changing an account in a budget that has its payments doesn't need an empty page.
      if updating && model.existing && suggestions.isEmpty && model.missedPay == nil {
        save()
      } else {
        reviewing = true
      }
    }
  }

  // Look again with this account as checking. The bank isn't asked twice.
  private func useForPay(_ account: BankAccount) {
    goBack()
    model.choose(.checking, for: account)
    Task {
      await model.review { candidate, history, savings in
        draft = candidate
        findPayments(history, savings)
      }
    }
  }

  private func goBack() {
    if updating && path != .banks {
      leave()
      return
    }
    if path == .banks {
      // Keep the user's additions and changes for the next scan.
      carryover = draft.reviewCarryover(shown, reviewed: suggestions)
      // Undo the trial import, retaining the connection for another scan.
      var clean = original
      clean.feed.id = draft.feed.id
      clean.feed.linked = draft.feed.linked
      clean.feed.attempts = draft.feed.attempts
      clean.feed.accounts = draft.feed.accounts
      draft = clean
      suggestions = []
      shown = MergedPaymentReview(fresh: [])
      savingsReports = []
    }
    reviewing = false
  }

  private func leave(manual: Bool = false) {
    guard !leaving else { return }
    if manual && !updating {
      path = .manual
      draft = original
      suggestions = []
      shown = MergedPaymentReview(fresh: [])
      savingsReports = []
    } else {
      onCancel(draft.feed)
    }
  }

  private func discard() {
    guard !leaving else { return }
    leaving = true
    Task {
      defer { leaving = false }
      do {
        try await model.discard()
        if path == .manual { save() } else { onCancel(original.feed) }
      } catch {
        cleanupFailed = true
      }
    }
  }

  private func confirm() {
    if path == .manual && pending.exists {
      confirmingDiscard = true
    } else {
      save()
    }
  }

  private func save() {
    var plan = draft
    if !updating {
      plan.minimumChecking = max(0, parse(keep) ?? 0)
      plan.weekendPercent = 50
    }
    plan.applyReviewedPayments(suggestions)
    plan.advance(to: .now)
    onSave(plan)
  }
}
