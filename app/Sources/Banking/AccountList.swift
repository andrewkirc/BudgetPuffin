// SPDX-License-Identifier: MPL-2.0
import SwiftUI

// Every bank account and what it's used for. First-time setup and Manage accounts share it.
// Questions come first, then one line for each account that already has a type.
struct AccountList: View {
  // Only a budget that already has a bank can change these.
  struct Connection {
    let automatic: Binding<Bool>
    let disconnect: () -> Void
  }

  @ObservedObject var model: BankSetupModel
  let updating: Bool
  let connection: Connection?
  let back: () -> Void
  let manual: () -> Void
  let discard: () -> Void
  let refresh: () -> Void
  let openBridge: () -> Void
  let next: () -> Void
  let saveOnly: () -> Void

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dynamicTypeSize) private var type
  // Off while the review covers this screen. A pinned footer would still be read aloud.
  @Environment(\.isEnabled) private var enabled
  @State private var jump: String?
  @State private var showQuiet = false
  @State private var disconnecting = false
  @FocusState private var keyboardRow: String?
  @AccessibilityFocusState private var focusedRow: String?
  @ScaledMetric(relativeTo: .largeTitle) private var titleSize = 34

  private var feed: BankFeed { model.draft.feed }
  private var busy: Bool { model.progress != nil }
  private var left: Int { model.unresolved.count }
  private var questions: [BankAccount] {
    feed.accounts.filter { model.asked.contains($0.id) && $0.selectable }
  }
  private var unavailable: [BankAccount] { feed.accounts.filter { !$0.selectable } }
  private var quiet: [BankAccount] { feed.accounts.filter(model.isQuiet) }
  private var settled: [BankAccount] {
    let shown = Set((questions + unavailable + quiet).map(\.id))
    return feed.accounts.filter { !shown.contains($0.id) }
  }

  var body: some View {
    GeometryReader { geo in
      let pin = geo.size.height >= 500 && !type.isAccessibilitySize
      let split = FoldSplit(from: 18, to: geo.size.width - 18, fold: geo.fold)
      ScrollViewReader { proxy in
        FoldStack(gutter: 18, column: 550, centered: false) {
          VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 20) {
              Button(action: back) {
                Label("Back", systemImage: "chevron.left").tappable()
              }.buttonStyle(.quiet).keyboardShortcut(.cancelAction).clearsWindowButtons()
              if feed.accounts.isEmpty {
                empty
              } else {
                Group {
                  heading
                  if !questions.isEmpty { questionList }
                  sections(bankNames.prefix(firstBanks))
                }.disabled(busy || feed.needsToken)
              }
            }.part(.first)
            VStack(alignment: .leading, spacing: 20) {
              if !feed.accounts.isEmpty {
                Group {
                  sections(bankNames.dropFirst(firstBanks))
                  if !quiet.isEmpty { quietList }
                  if !unavailable.isEmpty { unavailableList }
                }.disabled(busy || feed.needsToken)
              }
              if !busy || !feed.accounts.isEmpty { more.disabled(busy) }
              if !pin && !feed.accounts.isEmpty { footer }
            }.part(.rest)
          }.controlSize(.large)
        }
        .environment(\.foldSplit, split).environment(\.windowFold, geo.windowFold)
        .safeAreaInset(edge: .bottom, spacing: 0) {
          if pin && enabled && !feed.accounts.isEmpty {
            footer.controlSize(.large).frame(maxWidth: split?.side ?? 550)
              .padding(.horizontal, 18).padding(.vertical, 14)
              .frame(maxWidth: .infinity, alignment: split == nil ? .center : .trailing)
              .background(Color.paper).overlay(alignment: .top) { Divider() }
          }
        }
        // Bring the row that needs attention into view and move VoiceOver to it.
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
        .onChange(of: busy ? nil : model.selectionProblem) { _, problem in
          if let problem { AccessibilityNotification.Announcement(problem).post() }
        }
      }
    }
    .confirmationDialog(
      "Disconnect this device?", isPresented: $disconnecting, titleVisibility: .visible
    ) {
      Button("Disconnect", role: .destructive) { connection?.disconnect() }
    } message: {
      Text(
        "Refreshes stop. Your saved activity and balances stay. To end access for good, also turn it off at SimpleFIN Bridge."
      )
    }
  }

  // MARK: Top

  private var heading: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(model.existing ? "Your accounts" : "Check your accounts")
        .font(.editorial(titleSize)).accessibilityAddTraits(.isHeader)
      Text(introduction).foregroundStyle(Color.subtle)
      if model.activity == nil && !model.existing {
        Label(
          "We couldn’t read recent activity, so these types come from the names alone.",
          systemImage: "info.circle"
        ).font(.callout).foregroundStyle(Color.subtle)
      }
      if let warning = model.resumeWarning {
        Label(warning, systemImage: "exclamationmark.triangle").font(.callout)
          .foregroundStyle(Color.coral)
      }
    }.fixedSize(horizontal: false, vertical: true)
  }

  private var introduction: String {
    let total = feed.accounts.filter(\.selectable).count
    if left == 0 {
      return model.existing
        ? "Select one to change what it’s used for."
        : total == 1
          ? "We sorted it for you. Select it to change it."
          : "All \(total) are sorted. Select one to change it."
    }
    if left == total { return "Tell us what each one is." }
    return left == 1
      ? "We sorted \(total - left) of \(total). One needs your answer."
      : "We sorted \(total - left) of \(total). The rest need your answer."
  }

  @ViewBuilder private var empty: some View {
    if let progress = model.progress {
      VStack(spacing: 16) {
        Coast(portrait: true).frame(width: 104, height: 92)
          .background(Color.tide).clipShape(Circle())
        ProgressView(progress)
        Text("Some banks take a minute.").font(.callout).foregroundStyle(Color.subtle)
      }.frame(maxWidth: .infinity).padding(.vertical, 60)
    } else if let problem = model.problem ?? feed.issue {
      PuffinEmptyState(title: "We couldn’t get your accounts", message: problem) {
        Button("Try again", action: refresh).buttonStyle(.primary)
      }
    } else {
      PuffinEmptyState(
        title: "No accounts yet", message: "Link a bank in SimpleFIN Bridge, then come back here."
      ) {
        Button("Open SimpleFIN Bridge", action: openBridge).buttonStyle(.primary)
      }
    }
  }

  // MARK: Accounts

  private var questionList: some View {
    section(left == 0 ? "Your answers" : "What \(left == 1 ? "is this" : "are these")?") {
      ForEach(questions) { account in
        if account.id != questions.first?.id { Divider() }
        if model.choices[account.id] == nil {
          question(account)
        } else {
          row(account, bank: true)
        }
      }
      if left > 1 {
        Divider()
        Button { model.skipRemaining() } label: {
          Text(left == questions.count ? "Skip all \(left)" : "Skip the other \(left)").tappable()
        }.buttonStyle(.quiet)
          .accessibilityHint("Leaves them out. You can change each one.")
      }
    }
  }

  private func question(_ account: BankAccount) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      identity(account, detail: account.bankLabel)
      Text(
        model.reason(for: account)
          ?? "We can’t tell from its name\(model.activity == nil ? "" : " or activity")."
      )
        .font(.callout).foregroundStyle(Color.subtle).fixedSize(horizontal: false, vertical: true)
      ToolRow {
        if let hint = model.hint(for: account) {
          Button("Use \(title(hint))") { model.choose(hint, for: account) }
            .buttonStyle(.secondary)
            .accessibilityLabel("Use \(title(hint)) for \(account.label)")
        }
        MenuButton(model.hint(for: account) == nil ? "Choose a type" : "Something else") {
          types(account)
        }
        .accessibilityLabel("Choose a type for \(account.label)")
        .focused($keyboardRow, equals: account.id)
        .accessibilityFocused($focusedRow, equals: account.id)
      }
    }.padding(.vertical, 12).privacySensitive().id(account.id)
  }

  private var bankNames: [String] { Set(settled.map(\.bank)).sorted() }

  // Where the screen folds, about half of the accounts go on each side.
  private var firstBanks: Int {
    let rows = Dictionary(grouping: settled, by: \.bank).mapValues(\.count)
    var used = questions.count * 2
    let half = (used + settled.count) / 2
    return bankNames.prefix { bank in
      let count = rows[bank] ?? 0
      defer { used += count }
      return used + count / 2 <= half
    }.count
  }

  private func sections(_ banks: ArraySlice<String>) -> some View {
    let groups = Dictionary(grouping: settled, by: \.bank)
    return ForEach(banks, id: \.self) { bank in
      let rows = groups[bank] ?? []
      section(rows.first?.bankLabel ?? bank) {
        ForEach(rows) { account in
          if account.id != rows.first?.id { Divider() }
          row(account)
        }
      }
    }
  }

  private var quietList: some View {
    VStack(alignment: .leading, spacing: 0) {
      Button {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { showQuiet.toggle() }
      } label: {
        HStack(spacing: 10) {
          VStack(alignment: .leading, spacing: 2) {
            Text(plural(quiet.count, "empty account")).fontWeight(.medium)
            Text("No money and no recent activity").font(.subheadline)
              .foregroundStyle(Color.subtle)
          }
          Spacer(minLength: 8)
          Image(systemName: "chevron.down").font(.caption.bold()).foregroundStyle(Color.subtle)
            .rotationEffect(.degrees(showQuiet ? 180 : 0)).accessibilityHidden(true)
        }.frame(minHeight: 52).contentShape(Rectangle())
      }.buttonStyle(.plain).accessibilityValue(showQuiet ? "Expanded" : "Collapsed")
      if showQuiet {
        ForEach(quiet) { account in
          Divider()
          row(account, bank: true)
        }
      }
    }.padding(.horizontal, 16).padding(.vertical, 4).panel()
  }

  private var unavailableList: some View {
    section("Can’t be used right now") {
      ForEach(unavailable) { account in
        if account.id != unavailable.first?.id { Divider() }
        VStack(alignment: .leading, spacing: 4) {
          Text(account.label).fontWeight(.medium)
          Text(
            account.currency == "USD"
              ? account.issue ?? "Try refreshing later." : "Only USD accounts are supported."
          ).font(.subheadline).foregroundStyle(Color.subtle)
          if (model.choices[account.id] ?? .skip) != .skip {
            Button("Skip it") { model.choose(.skip, for: account) }.buttonStyle(.secondary)
              .accessibilityLabel("Skip \(account.label)")
              .focused($keyboardRow, equals: account.id)
              .accessibilityFocused($focusedRow, equals: account.id)
          }
        }.padding(.vertical, 10).privacySensitive().id(account.id)
      }
    }
  }

  // The whole line opens the menu of types.
  private func row(_ account: BankAccount, bank: Bool = false) -> some View {
    let issue = model.selectionIssue.flatMap { $0.accounts.contains(account.id) ? $0.note : nil }
    let detail = [
      model.newAccounts.contains(account.id) ? "New" : nil, use(account),
      bank ? account.bankLabel : nil,
    ].compactMap { $0 }.joined(separator: " · ").tied
    return Menu {
      types(account)
    } label: {
      VStack(alignment: .leading, spacing: 4) {
        identity(account, detail: detail, menu: true)
        if let issue {
          Label(issue, systemImage: "exclamationmark.triangle").font(.subheadline)
            .foregroundStyle(Color.coral)
        }
      }.padding(.vertical, 5).frame(minHeight: 52).contentShape(Rectangle())
        // The menu itself says all of this. Hiding the label on Mac would hide the menu too.
        #if os(iOS)
          .accessibilityHidden(true)
        #else
          .accessibilityElement()
        #endif
    }
    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
    .accessibilityLabel(
      [account.label, account.bankLabel, bank ? use(account) ?? "" : detail, issue ?? ""]
        .filter { !$0.isEmpty }.joined(separator: ", "))
    .accessibilityValue(account.balance.usd)
    .accessibilityHint("Changes what this account is used for.")
    .focused($keyboardRow, equals: account.id)
    .accessibilityFocused($focusedRow, equals: account.id)
    .privacySensitive().id(account.id)
  }

  private func identity(_ account: BankAccount, detail: String, menu: Bool = false) -> some View {
    let skipped = model.choices[account.id] == .skip
    let layout =
      type.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
      : AnyLayout(HStackLayout(spacing: 10))
    return HStack(spacing: 10) {
      layout {
        VStack(alignment: .leading, spacing: 2) {
          // Keep the digits with the last word.
          Text(account.label.replacingOccurrences(of: " ·", with: "\u{A0}·")).fontWeight(.medium)
            .foregroundStyle(skipped ? Color.subtle : Color.primary)
          Text(detail).font(.subheadline).foregroundStyle(Color.subtle)
        }.frame(maxWidth: .infinity, alignment: .leading)
        Text(account.balance.usd).monospacedDigit().foregroundStyle(Color.subtle)
          .layoutPriority(1)
      }
      if menu {
        Image(systemName: "chevron.up.chevron.down").font(.caption.bold())
          .foregroundStyle(Color.inkAccent).accessibilityHidden(true)
      }
    }.multilineTextAlignment(.leading)
  }

  // MARK: Types

  @ViewBuilder private func types(_ account: BankAccount) -> some View {
    let role = model.choices[account.id]?.role
    // The menu's heading says why this type was chosen. A picker would hide the heading.
    Section(model.reason(for: account) ?? "Used for") {
      ForEach([BankUse.checking, .savings, .newCard, .investment, .loan, .skip], id: \.self) { use in
        Toggle(
          title(use),
          isOn: Binding(
            get: { role == use }, set: { _ in if role != use { model.choose(use, for: account) } }))
      }
    }
    // A card can already be in the budget, entered by hand or from an earlier connection.
    let cards = model.availableCards
    if role == .newCard && !cards.isEmpty {
      let choice = model.choices[account.id] ?? .newCard
      NamePicker(
        "Same card as",
        selection: Binding(
          get: { model.choices[account.id] ?? .newCard },
          set: { model.choose($0, for: account) }),
        shows: cards.first { BankUse.card($0) == choice }.map(model.draft.cardName)
          ?? "None, it’s a new card"
      ) {
        Text("None, it’s a new card").tag(BankUse.newCard)
        ForEach(cards) { Text(model.draft.cardName($0)).tag(BankUse.card($0)) }
      }
    }
  }

  private func title(_ use: BankUse) -> String {
    switch use {
    case .checking: "Checking"
    case .savings: "Savings"
    case .newCard: "Credit card"
    case .investment: "Investment"
    case .loan: "Loan"
    case .skip: "Skip"
    case .card(let card): "“\(model.draft.cardName(card))”"
    }
  }

  private func use(_ account: BankAccount) -> String? {
    guard let use = model.choices[account.id] else { return nil }
    if use == .skip { return "Skipped" }
    guard use.role == .newCard else { return title(use) }
    var parts = [title(.newCard)]
    if case .card(let card) = use, model.draft.cardName(card) != account.cardLabel {
      parts.append(model.draft.cardName(card))
    }
    // Check the sign here. A card's balance is money you owe, so above zero is unusual.
    if account.balance > 0 { parts.append("paid ahead") }
    return parts.joined(separator: " · ")
  }

  // MARK: Everything else

  private var more: some View {
    VStack(alignment: .leading, spacing: 10) {
      VStack(alignment: .leading, spacing: 0) {
        if !feed.needsToken {
          if !feed.accounts.isEmpty {
            action("Add another bank", "plus", openBridge)
            Divider()
          }
          action("Refresh accounts", "arrow.clockwise", refresh)
          Divider()
          if let connection {
            Toggle("Refresh automatically", isOn: connection.automatic).toggleStyle(.row)
              .frame(minHeight: 48)
            Divider()
          }
        }
        Link(destination: SimpleFIN.manage) {
          actionLabel("Manage in SimpleFIN", "arrow.up.right.square")
        }
        if !updating {
          Divider()
          action("Set up manually instead", "square.and.pencil", manual)
        }
        Divider()
        if connection != nil {
          action("Disconnect this device", "xmark.circle", role: .destructive) {
            disconnecting = true
          }
        } else {
          action("Discard bank setup…", "trash", role: .destructive, discard)
        }
      }.buttonStyle(.plain).padding(.horizontal, 16).panel()
      Text(
        model.existing
          ? "Refreshing checks about every six hours while the app is open. Your bank may update less often."
          : "We read the last 89 days to find repeating payments. Only activity from this budget period is imported. You can go back and finish later on this device."
      ).font(.footnote).foregroundStyle(Color.subtle).fixedSize(horizontal: false, vertical: true)
    }
  }

  private func action(
    _ title: String, _ icon: String, role: ButtonRole? = nil, _ run: @escaping () -> Void
  ) -> some View {
    Button(role: role, action: run) { actionLabel(title, icon, role: role) }
  }

  private func actionLabel(_ title: String, _ icon: String, role: ButtonRole? = nil) -> some View {
    Label(title, systemImage: icon).rowWords()
      .foregroundStyle(role == .destructive ? Color.coral : Color.inkAccent)
      .padding(.vertical, 6)
      .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading).contentShape(Rectangle())
  }

  @ViewBuilder private var footer: some View {
    VStack(spacing: 10) {
      if let progress = model.progress {
        ProgressView(progress).frame(minHeight: 44)
      } else if feed.needsToken && connection != nil {
        message(BankFailure.revoked.localizedDescription, problem: true)
        Button("Disconnect this device", role: .destructive) { disconnecting = true }
          .buttonStyle(.secondary)
      } else {
        if let problem = model.problem ?? feed.issue { message(problem, problem: true) }
        if left > 0 {
          HStack {
            Text("\(plural(left, "account")) left").fontWeight(.semibold)
            Spacer()
            Button("Show") { jump = model.unresolved.first?.id }.buttonStyle(.secondary)
              .accessibilityLabel("Show the next account that needs an answer")
          }.frame(minHeight: 44)
        } else if let issue = model.selectionIssue {
          message(issue.message, problem: true)
          if let id = issue.accounts.first {
            Button("Show the account") {
              if quiet.contains(where: { $0.id == id }) { showQuiet = true }
              jump = id
            }.buttonStyle(.secondary)
          }
        } else {
          let checking = model.checkingTotal
          if checking.count > 1 && model.problem == nil {
            message(
              "\(checking.count) checking accounts add up to \(checking.balance.usd).",
              problem: false)
          }
          Button(action: next) {
            // The narrowest phones have room for only the first words at larger text sizes.
            ViewThatFits(in: .horizontal) {
              Text(model.existing ? "Save and check for payments" : "Find income and bills")
              Text(model.existing ? "Save and check" : "Find income and bills")
            }.fontWeight(.semibold)
          }.buttonStyle(.primary).fullWidth().keyboardShortcut(.defaultAction)
            .accessibilityLabel(
              model.existing ? "Save and check for payments" : "Find income and bills")
          if model.canSaveTypes {
            Button(action: saveOnly) { Text("Save without checking").tappable() }
              .buttonStyle(.quiet)
          }
        }
      }
    }.frame(maxWidth: .infinity)
  }

  private func message(_ text: String, problem: Bool) -> some View {
    Text(text).font(.callout).foregroundStyle(problem ? Color.coral : Color.subtle)
      .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
  }

  private func section<Content: View>(
    _ title: String, @ViewBuilder content: () -> Content
  ) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(title).font(.headline).foregroundStyle(Color.inkAccent)
        .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
      VStack(alignment: .leading, spacing: 0) { content() }
        .padding(.horizontal, 16).padding(.vertical, 4).panel()
    }
  }
}

private extension View {
  // Folio's look with tighter padding, because each line is its own target.
  func panel() -> some View {
    frame(maxWidth: .infinity, alignment: .leading)
      .background(Color.panel, in: RoundedRectangle(cornerRadius: 18))
      .overlay(
        RoundedRectangle(cornerRadius: 18).strokeBorder(.primary.opacity(0.085), lineWidth: 1))
  }
}

private extension BankUse {
  // The first choice treats new and linked cards as a single type.
  var role: BankUse {
    if case .card = self { return .newCard }
    return self
  }
}
