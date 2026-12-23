// SPDX-License-Identifier: MPL-2.0
import SwiftUI
import UniformTypeIdentifiers

struct BankPanel: View {
  @Binding var plan: Plan
  @Binding var notice: String
  @ObservedObject var connection: BankConnection
  let open: (Editor) -> Void
  @State private var filePicker = false
  @State private var reading = false
  @State private var statement: AppleStatement?
  @State private var problem: String?

  var body: some View {
    let feed = plan.feed
    VStack(alignment: .leading, spacing: 10) {
      Label("SimpleFIN · Read only", systemImage: "lock")
        .font(.headline).foregroundStyle(Color.inkAccent)
      if let error = feed.issue {
        Text(error).font(.callout).foregroundStyle(Color.coral).lineLimit(4)
      } else if feed.mapping.isEmpty {
        Text(
          feed.linked
            ? "Choose accounts to start importing."
            : "Connect checking and cards, or keep entering purchases by hand."
        )
        .foregroundStyle(Color.subtle)
      } else if let date = feed.lastSync {
        Text("Last refresh \(date.formatted(date: .abbreviated, time: .shortened))")
          .font(.callout).foregroundStyle(Color.subtle)
      }
      HStack {
        if connection.busy {
          ProgressView().controlSize(.small)
          Text("Updating…")
        } else if feed.linked && !feed.mapping.isEmpty && !feed.needsToken {
          Button("Refresh", systemImage: "arrow.clockwise") {
            connection.refresh(plan: $plan, notice: $notice)
          }.buttonStyle(.primary)
          Button("Manage") { open(.bridge) }.buttonStyle(.bordered)
        } else {
          Button(
            feed.needsToken ? "Manage access" : feed.linked ? "Choose accounts" : "Connect accounts"
          ) {
            open(feed.linked ? .bridge : .bankSetup)
          }.buttonStyle(.primary)
        }
      }
      if feed.linked && !feed.needsToken {
        Button("Add a bank or find payments", systemImage: "building.columns") { open(.bankSetup) }
          .disabled(reading || connection.busy).font(.callout).buttonStyle(.borderless)
      }
      Button(reading ? "Reading file…" : "Import Apple Card CSV", systemImage: "doc.badge.plus") {
        filePicker = true
      }.disabled(reading || connection.busy).font(.callout).buttonStyle(.borderless)
      Button("Card payments", systemImage: "creditcard") { open(.cardPayments()) }
        .font(.callout).buttonStyle(.borderless)
    }
    .fileImporter(isPresented: $filePicker, allowedContentTypes: [.commaSeparatedText, .plainText])
    { result in
      let id = plan.feed.id
      reading = true
      Task { @MainActor in
        defer { reading = false }
        do {
          let preview = try await AppleStatement.read(result.get())
          if !plan.isDemo, plan.feed.id == id { statement = preview }
        } catch {
          problem =
            (error as? BankFailure)?.localizedDescription
            ?? "Couldn't read the file. Choose a CSV from Apple Card."
        }
      }
    }
    .sheet(item: $statement) { file in
      BankStatementPreview(plan: $plan, file: file)
    }
    .alert(
      "Apple Card import",
      isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })
    ) {
      Button("OK") { problem = nil }
    } message: {
      Text(problem ?? "")
    }
  }
}

struct BridgeSettings: View {
  @Binding var plan: Plan
  @Binding var finances: Finances
  @Binding var notice: String
  @ObservedObject var connection: BankConnection
  @Environment(\.dismiss) private var dismiss
  private enum Match: Hashable {
    case unchanged, skip, loan
    case role(BankPreference)
    case destination(BankDestination)
  }
  // What someone picked under "On the Savings page". Nothing else is linked or added.
  private enum SavingsLink: Hashable {
    case keep, new
    case account(UUID)
  }
  @State private var links = [String: SavingsLink]()

  @State private var edits = [String: Match]()
  @State private var disconnect = false
  @State private var invalidMapping = false

  private var feed: BankFeed { plan.feed }
  private var mapping: [String: BankDestination] {
    var result = feed.mapping
    for (id, match) in edits {
      switch match {
      case .unchanged: break
      case .skip, .role, .loan: result[id] = nil
      case .destination(let destination): result[id] = destination
      }
    }
    return result
  }

  private func savedRole(_ id: String) -> String? {
    feed.preferences[id] == nil && !feed.loans.contains(id) ? "Unassigned" : nil
  }

  private func role(_ id: String) -> BankPreference? {
    if case .role(let role) = match(id).wrappedValue { return role }
    return nil
  }

  // Accounts on the Savings page this bank account could update. Nil when there is
  // nothing to ask, because it's already there or will be added as something new.
  private func choices(_ account: BankAccount) -> [Account]? {
    guard let role = role(account.id), account.issue == nil, account.currency == "USD",
      !finances.accounts.contains(where: { $0.bankAccount == account.id })
    else { return nil }
    let open = finances.accounts.filter {
      (role == .savings ? $0.kind == .cash : $0.kind.invested) && !feed.updates($0)
    }
    return open.isEmpty && role != feed.preferences[account.id] ? nil : open
  }

  private func leftOut(_ id: String) -> Bool {
    finances.leftOut?.contains(id) == true && role(id) == feed.preferences[id]
  }

  private func link(_ account: BankAccount, _ options: [Account]) -> Binding<SavingsLink> {
    Binding(
      get: {
        let choice = links[account.id] ?? .keep
        if case .account(let id) = choice, !options.contains(where: { $0.id == id }) {
          return .keep
        }
        return choice
      }, set: { links[account.id] = $0 })
  }

  private var picks: [(bank: BankAccount, role: BankPreference, target: UUID?)] {
    feed.accounts.compactMap { account in
      guard let role = role(account.id), let options = choices(account) else { return nil }
      switch link(account, options).wrappedValue {
      case .keep: return nil
      case .new: return (account, role, nil)
      case .account(let id): return (account, role, id)
      }
    }
  }

  private var clash: Bool {
    let targets = picks.compactMap(\.target)
    return Set(targets).count != targets.count
  }

  private func match(_ id: String) -> Binding<Match> {
    Binding(
      get: {
        if let edit = edits[id] { return edit }
        if let target = feed.mapping[id] { return .destination(target) }
        if feed.loans.contains(id) { return .loan }
        switch feed.preferences[id] {
        case .skip: return .skip
        case let role?: return .role(role)
        case nil: return .unchanged
        }
      },
      set: {
        edits[id] = $0 == .unchanged ? nil : $0
        invalidMapping = false
      })
  }

  private func save() {
    // Only an explicit Skip replaces a saved non-importing role.
    let skipped = Set(edits.compactMap { $0.value == .skip ? $0.key : nil })
    var updated = plan
    guard updated.mapBank(mapping) else {
      invalidMapping = true
      return
    }
    let roles = edits.compactMapValues { match -> BankPreference? in
      if case .role(let role) = match { return role }
      return nil
    }
    let loans = Set(edits.compactMap { $0.value == .loan ? $0.key : nil })
    if !skipped.isEmpty || !roles.isEmpty || !loans.isEmpty {
      updated.feed.setLoans(
        updated.feed.loans.subtracting(skipped).subtracting(roles.keys).union(loans))
      var preferences = updated.feed.preferences
      for id in skipped { preferences[id] = .skip }
      for (id, role) in roles { preferences[id] = role }
      updated.feed.setPreferences(preferences)
    }
    let picks = picks
    plan = updated
    // The plan comes first. An account that isn't savings yet can't be tracked.
    var next = finances
    for (bank, role, target) in picks { next.track(bank, as: role, linking: target, updated.feed) }
    if !picks.isEmpty { finances = next }
    if !updated.feed.mapping.isEmpty { connection.refresh(plan: $plan, notice: $notice) }
    dismiss()
  }

  private var saveTitle: String {
    if !mapping.isEmpty { return "Save & refresh" }
    return feed.mapping.isEmpty ? "Save" : "Stop imports"
  }

  // Any number of accounts can be checking. Each card has one account.
  private var duplicates: Bool {
    let cards = mapping.values.filter { $0 != .checking }
    return Set(cards).count != cards.count
  }
  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Text("SimpleFIN Bridge").font(.editorial(26))
        Spacer()
        Button("Close") { dismiss() }.keyboardShortcut(.cancelAction)
      }.padding(20)
      PaperForm {
        if connection.busy {
          Section { ProgressView("Contacting SimpleFIN…") }
        } else if let issue = feed.issue {
          Section {
            Label(issue, systemImage: "exclamationmark.triangle").foregroundStyle(Color.coral)
          }
        }
        if feed.linked && !feed.needsToken { mappings }
        Section {
          Link("Manage or revoke access in Bridge", destination: SimpleFIN.manage)
          if feed.linked {
            Button("Disconnect this device", role: .destructive) { disconnect = true }
          }
        } footer: {
          Text(
            "To revoke access, sign in to Bridge and disable the token for this app. Disconnect removes the local key and keeps saved activity and balances."
          )
        }
      }.disabled(connection.busy)
      if feed.linked && !feed.needsToken && !feed.accounts.isEmpty {
        Divider()
        HStack {
          let used =
            mapping.count
            + feed.accounts.filter {
              role($0.id) != nil || match($0.id).wrappedValue == .loan
            }.count
          Text("\(used) selected").foregroundStyle(Color.subtle)
          Spacer()
          Button(saveTitle) {
            save()
          }.buttonStyle(.primary).keyboardShortcut(.defaultAction)
            .disabled(
              connection.busy || duplicates || clash
                || (feed.mapping.isEmpty && edits.isEmpty && picks.isEmpty))
        }.controlSize(.large).padding(18)
      }
    }
    .onChange(of: feed.linked) { _, linked in if !linked { dismiss() } }
    .confirmationDialog(
      "Disconnect this device?", isPresented: $disconnect, titleVisibility: .visible
    ) {
      Button("Disconnect", role: .destructive) {
        connection.disconnect(plan: $plan, notice: $notice)
      }
    } message: {
      Text("Refreshes stop. To revoke the token too, disable it at SimpleFIN Bridge.")
    }
    .interactiveDismissDisabled(connection.busy)
    #if os(macOS)
      .frame(width: 530, height: 630)
    #endif
  }

  private var mappings: some View {
    Group {
      Section {
        Toggle("Refresh automatically", isOn: $plan.feed.automatic)
        Button("Refresh accounts now") { connection.refresh(plan: $plan, notice: $notice) }
      } footer: {
        Text(
          "Checks about every six hours while open. Your bank may update less often. Pending transactions depend on the issuer."
        )
      }
      Section {
        Text(
          "Match one account to each card. Any number of accounts can be checking, and they add up to one balance. Savings and investments show their balance on the Savings page. Saving uses the bank’s balances and imports activity from \(plan.periodStart.formatted(date: .abbreviated, time: .omitted))."
        )
        CardNameButton(plan: $plan)
        if feed.accounts.isEmpty {
          Text("No accounts available. Check access in Bridge and refresh.")
        }
        ForEach(feed.accounts) { account in
          VStack(alignment: .leading, spacing: 8) {
            Text(account.name).font(.headline)
            if account.currency != "USD" {
              Text("Only USD accounts are supported.").foregroundStyle(Color.subtle)
            } else {
              if let error = account.issue {
                Text(error).foregroundStyle(Color.coral)
              } else {
                Text(
                  "Bank balance \(account.balance.usd) · \(account.updated.formatted(date: .abbreviated, time: .shortened))"
                )
                .foregroundStyle(Color.subtle).monospacedDigit()
              }
              Picker("Use as", selection: match(account.id)) {
                if feed.mapping[account.id] == nil, let role = savedRole(account.id) {
                  Text(role).tag(Match.unchanged)
                }
                Text("Skip").tag(Match.skip)
                Text("Checking").tag(Match.destination(.checking))
                Text("Savings").tag(Match.role(.savings))
                Text("Investment").tag(Match.role(.investment))
                Text("Loan").tag(Match.loan)
                ForEach(plan.cards) { card in
                  Text("Credit card · \(plan.cardName(card))").tag(Match.destination(.card(card)))
                }
              }.disabled(account.issue != nil && feed.mapping[account.id] == nil)
              if let options = choices(account) {
                let link = link(account, options)
                Picker("On the Savings page", selection: link) {
                  Text(leftOut(account.id) ? "Left out" : "Not added yet").tag(SavingsLink.keep)
                  Text("Add as a new account").tag(SavingsLink.new)
                  ForEach(options) { Text("Update \($0.name)").tag(SavingsLink.account($0.id)) }
                }
                if link.wrappedValue == .keep {
                  Text("It isn’t counted until you choose.").font(.callout)
                    .foregroundStyle(Color.subtle)
                }
              } else if let role = role(account.id), account.issue == nil {
                Text(
                  role == .savings
                    ? "The balance shows on Savings and stays out of checking."
                    : "The balance shows on Savings, with its holdings when the bank lists them. Trades aren’t imported."
                ).font(.callout).foregroundStyle(Color.subtle)
              } else if match(account.id).wrappedValue == .loan, account.issue == nil {
                Text("You owe \(account.owed.usd). It shows on Debt payoff or Mortgage.")
                  .font(.callout).foregroundStyle(Color.subtle)
              }
              if case .card(let card) = mapping[account.id], account.issue == nil {
                let split = plan.cardSplits[card]?.title(plan.members) ?? "Personal"
                Text("Card debt \((-account.balance).usd) · \(split)").font(.callout)
              }
            }
          }
        }
        if duplicates {
          Text("Each card can be linked to only one account.").foregroundStyle(Color.coral)
        }
        if clash {
          Text("Two bank accounts can’t update the same account. Change one of them.")
            .foregroundStyle(Color.coral)
        }
        if invalidMapping {
          Text("Keep each account's previous assignment or skip it. Check for connection errors.")
            .foregroundStyle(Color.coral)
        }
      } header: {
        Text("Account matches")
      } footer: {
        Text(
          "Check the debt sign before saving. Card debt uses the negative of the bank balance. Available credit is separate. Historical activity keeps its original card."
        )
      }
    }
  }
}

private struct BankStatementPreview: View {
  @Binding var plan: Plan
  let file: AppleStatement
  @State private var card: Card?
  @Environment(\.dismiss) private var dismiss
  @Environment(\.change) private var change

  var body: some View {
    let rows = file.newRows(in: plan, for: card)
    let payments = rows.filter(\.payment).count
    let credits = rows.filter { !$0.payment && $0.amount > 0 }.count
    VStack(alignment: .leading, spacing: 14) {
      Text("Apple Card statement").font(.editorial(26))
      Text(
        "\(rows.count - payments - credits) purchases · \(credits) credits · \(payments) payments"
      ).font(.headline)
      if rows.count != file.rows.count {
        Text("\(file.rows.count - rows.count) already imported or after today.").foregroundStyle(
          Color.subtle)
      }
      Text(
        "All dates shown will be saved. Only this period's spending counts against your budget. Payments lower card debt. Checking stays unchanged."
      )
      .font(.callout)
      HStack {
        Picker("Import to", selection: $card) {
          Text("Choose a card").tag(Card?.none)
          ForEach(plan.cards) { id in Text(plan.cardName(id)).tag(Optional(id)) }
        }
        CardNameButton(plan: $plan) { card = $0 }
      }
      if let card, plan.feed.linkedCards.contains(card) {
        Label(
          "This card is linked. Check possible duplicates in Activity.",
          systemImage: "exclamationmark.triangle"
        )
        .foregroundStyle(Color.coral)
      }
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 10) {
          ForEach(rows) { row in
            Divider()
            LabeledContent(row.title, value: (-row.amount).usd).monospacedDigit()
            Text(
              "\(row.date.formatted(date: .abbreviated, time: .omitted)) · \(row.payment ? "Payment" : row.amount > 0 ? "Credit" : "Charge")"
            )
            .font(.caption).foregroundStyle(Color.subtle)
          }
        }
      }
      HStack {
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Spacer()
        Button("Import \(rows.count)") {
          guard let card else { return }
          var next = plan
          let message = file.apply(to: &next, card: card)
          change(message) { plan = next }
          dismiss()
        }.buttonStyle(.primary).keyboardShortcut(.defaultAction).disabled(
          rows.isEmpty || card == nil)
      }.controlSize(.large)
    }.padding(20)
      .onAppear {
        guard card == nil else { return }
        card = plan.feed.statementCard
      }
      #if os(macOS)
        .frame(width: 490, height: 600)
      #endif
  }
}

struct BankReview: View {
  @Binding var plan: Plan
  let record: BankRecord
  @State private var reserve: String?
  @State private var reason: String?
  @Environment(\.change) private var change

  var body: some View {
    let row = record.transaction
    let matches = plan.bankMatches(record)
    VStack(alignment: .leading, spacing: 12) {
      Label("Review · \(plan.feed.reviewCount) remaining", systemImage: "arrow.triangle.merge")
        .font(.headline).foregroundStyle(Color.coral)
      LabeledContent(row.title, value: (-row.amount).usd).font(.headline).monospacedDigit()
      Text(
        "\(record.destination.name(in: plan)) · \(row.source) · \(row.date.formatted(date: .abbreviated, time: .omitted))"
      )
      .foregroundStyle(Color.subtle)
      if row.amount < 0 {
        if !matches.isEmpty {
          Text(
            row.pending
              ? "Not final yet. Link a purchase to keep its current split."
              : "Link the original to keep its receipt and split. Posting uses the new amount.")
        }
        if !plan.bookings.isEmpty {
          // A menu label wraps at large text sizes, where a picker's value is cut off.
          Menu {
            Picker("Planned purchase", selection: $reserve) {
              Text("Keep existing plan").tag(String?.none)
              ForEach(plan.bookings, id: \.key) { item in
                Text("\(item.name) · \(item.date.brief) · \(item.amount.usd)").tag(
                  Optional(item.key))
              }
            }
          } label: {
            let chosen = plan.bookings.first { $0.key == reserve }
            Label(
              chosen.map { "Planned: \($0.name), \($0.date.brief), \($0.amount.usd)" }
                ?? "Keep existing plan", systemImage: "chevron.up.chevron.down"
            ).multilineTextAlignment(.leading).frame(minHeight: 44)
          }.menuIndicator(.hidden)
          if let item = plan.bookings.first(where: { $0.key == reserve }) {
            let share = apportion(
              -row.amount, weights: (record.splitAtArrival ?? .personal).weights)[
                Member.owner, default: 0]
            Text(
              plan.isSolo
                ? "Adding this purchase replaces the \(item.amount.usd) you planned."
                : "Adding this purchase replaces \(item.amount.usd) with your \(share.usd) share.")
              .font(.callout).foregroundStyle(Color.subtle)
          } else {
            Text(plan.isSolo ? "Choose a planned purchase to replace it." : "Choose a planned purchase to replace it with your share.").font(.callout).foregroundStyle(
              Color.subtle)
          }
        }
      } else if row.pending {
        Text("This credit isn’t final yet. Review it later. Your spending is unchanged.")
      } else {
        Text(
          row.payment
            ? "Already entered this payment?"
            : plan.isSolo
              ? "Payments lower card debt. Credits also reduce spending."
              : "Payments lower card debt. Credits also reduce spending. A full refund reverses the original split."
        )
      }
      if !row.payment && (row.amount < 0 || !row.pending) {
        ForEach(matches) { charge in
          let title = row.amount > 0 && charge.amount > 0 ? "Refund" : "Link"
          Button("\(title) \(charge.name) · \(charge.purchaseDate.brief) · \(charge.amount.usd)") {
            resolve(.link(charge.id))
          }.buttonStyle(.bordered)
        }
      }
      if row.amount > 0 && !row.pending, case .card(let card) = record.destination {
        ForEach(plan.payments.filter { $0.card == card && $0.amount == row.amount }) { payment in
          Button("Link payment · \(payment.date.brief) · \(payment.amount.usd)") {
            resolve(.payment(payment.id))
          }.buttonStyle(.bordered)
        }
        Button("Record card payment") { resolve(.payment(nil)) }.buttonStyle(.bordered)
      }
      if !row.payment && (row.amount < 0 || !row.pending) {
        let title =
          row.amount < 0 ? (matches.isEmpty ? "Add purchase" : "Add separately") : "Record credit"
        Button(title) { resolve(.add) }.buttonStyle(.primary)
      }
      Button("Skip this entry") { resolve(.ignore) }.buttonStyle(.borderless)
      if let reason { Text(reason).foregroundStyle(Color.coral) }
    }.folio().onAppear {
      guard reserve == nil && row.amount < 0 else { return }
      let likely = plan.bookings.filter {
        $0.amount > 0 && (row.isFrom($0.name) || $0.merchant == row.merchant)
          && abs(cal.dateComponents([.day], from: $0.date, to: row.date).day ?? 99) <= 7
      }
      if likely.count == 1 { reserve = likely[0].key }
    }
  }

  private func resolve(_ decision: Plan.BankDecision) {
    var next = plan
    guard next.resolveBank(record.id, as: decision, reserve: reserve) else {
      reason = "This entry changed. Check the selection and try again."
      return
    }
    change("Review saved.") { plan = next }
  }
}

struct CheckingActivity: View {
  @Binding var plan: Plan
  let show: (String) -> Void
  @Environment(\.change) private var change
  @State private var expanded = false

  var body: some View {
    let rows = plan.feed.checkingTransactions
    if !rows.isEmpty {
      DisclosureGroup(isExpanded: $expanded) {
        LazyVStack(alignment: .leading, spacing: 12) {
          Text(
            "The posted balance already includes these transactions. Match a bill or deposit to clear the scheduled amount once."
          )
          .font(.callout).foregroundStyle(Color.subtle)
          ForEach(rows) { row in
            Divider()
            Button {
              show(row.id)
            } label: {
              LabeledContent(row.title, value: row.amount.usd).font(.headline).monospacedDigit()
                .frame(minHeight: 44).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityHint("Opens this entry")
            Text(
              "\(row.date.formatted(date: .abbreviated, time: .omitted)) · \(row.pending ? "Not final yet" : "Final")"
            )
            .font(.callout).foregroundStyle(Color.subtle)
            if plan.feed.checkingMatches[row.id] != nil {
              Button("Undo schedule match") {
                change("Match removed.") { plan.matchChecking(row.id, occurrence: nil) }
              }
            } else if !row.pending {
              let options = plan.bankOccurrences(for: row)
              if !options.isEmpty {
                Menu("Match to schedule") {
                  ForEach(options, id: \.key) { item in
                    Button("\(item.name) · \(item.date.brief) · \(item.amount.usd)") {
                      change("Matched to \(item.name).") {
                        plan.matchChecking(row.id, occurrence: item)
                      }
                    }
                  }
                }.fixedSize()
              }
            }
          }
        }.padding(.top, 12)
      } label: {
        Text("Checking activity (\(rows.count))").font(.headline)
      }.folio()
    }
  }
}

func bankSource(_ plan: Plan, target: BankDestination) -> String {
  let checking = plan.feed.linkedChecking
  if target == .checking && checking.count > 1 {
    // The checking balance adds up every linked checking account.
    let oldest = checking.map(\.updated).min() ?? plan.checkingDate
    let time = oldest.formatted(date: .abbreviated, time: .shortened)
    let available = plan.feed.checkingAvailable.map { " · Available \($0.usd)" } ?? ""
    let issue = checking.compactMap(\.issue).first.map { " · \($0)" } ?? ""
    let count = "\(checking.count) checking accounts combined"
    return "\(count) · Oldest update \(time)\(available)\(issue)"
  }
  guard let account = plan.feed.account(for: target) else {
    if let card = plan.feed.statementCard, target == .card(card), let last = plan.feed.statementDate
    {
      return "CSV imported \(last.formatted(date: .abbreviated, time: .shortened)) · Other purchases entered by hand"
    }
    if target == .checking {
      return "Manual · \(plan.checkingDate.formatted(date: .abbreviated, time: .omitted))"
    }
    return "Entered by hand"
  }
  let time = account.updated.formatted(date: .abbreviated, time: .shortened)
  let pending = account.observedPending ? "Includes purchases that aren’t final" : "May not show purchases that aren’t final"
  let available =
    target == .checking ? account.available.map { " · Available \($0.usd)" } ?? "" : ""
  return "\(account.name) · \(time)\(available) · \(account.issue ?? pending)"
}
