// SPDX-License-Identifier: MPL-2.0
import SwiftUI

extension Workspace {
  func refreshBank(automatic: Bool) {
    connection.refresh(plan: $p, notice: $note, automatic: automatic)
  }

  var activity: some View {
    ActivityJournal(plan: $p, bank: $bank, notice: $note, connection: connection, refresh: sync) {
      edit = $0
    }
  }
}

private struct ActivityJournal: View {
  @Binding var plan: Plan
  @Binding var bank: BankDemo
  @Binding var notice: String
  @ObservedObject var connection: BankConnection
  let refresh: () -> Void
  let open: (Editor) -> Void
  @Environment(\.compactCanvas) private var compact
  @Environment(\.change) private var change
  @State private var managing = false
  @State private var confirming: Charge?
  @State private var filter: Card?

  private var posted: Int { plan.cards.reduce(0) { $0 + plan.posted($1) } }
  private var held: Int { plan.cards.reduce(0) { $0 + plan.pending($1) } }
  private var entries: [Charge] {
    plan.charges.filter { filter == nil || $0.card == filter }
      .sorted { $0.purchaseDate > $1.purchaseDate }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 22) {
      summary
      if !plan.isDemo {
        if let record = plan.feed.reviews.first {
          BankReview(plan: $plan, record: record).id(record.id)
        }
        CheckingActivity(plan: $plan)
      } else if let event = bank.review {
        ImportReview(plan: $plan, bank: $bank, notice: $notice, event: event).id(event)
      }
      transactions
      accounts
      if !plan.isDemo && !plan.feed.skippedEntries.isEmpty {
        DisclosureGroup("Skipped imports") {
          LazyVStack(alignment: .leading, spacing: 12) {
            ForEach(plan.feed.skippedEntries) { entry in
              Divider()
              LabeledContent(entry.transaction.name, value: (-entry.transaction.amount).usd)
              Text("\(entry.destination.name(in: plan)) · \(entry.transaction.date.brief)")
                .font(.callout).foregroundStyle(Color.subtle)
              Button("Review again") {
                change("Returned to review at the top of Activity.") {
                  plan.feed.records[entry.id]?.status = .review
                }
              }
            }
          }
        }.folio()
      }
    }
    #if os(iOS)
      .controlSize(.large)
    #endif
    .sheet(isPresented: $managing) {
      if plan.isDemo { ConnectionSheet(plan: plan, bank: $bank, notice: $notice) }
    }
    .onChange(of: plan.charges.map(\.id)) { prior, current in
      if let first = current.first, !prior.contains(first) { filter = nil }
    }
    .confirmationDialog(
      "Record a full refund?",
      isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }),
      titleVisibility: .visible, presenting: confirming
    ) { charge in
      Button("Record refund of \(charge.amount.usd)") {
        var next = plan
        guard next.refund(charge.id) else { return }
        change("Refund recorded. All shares reversed.") { plan = next }
      }
      Button("Cancel", role: .cancel) {}
    } message: { charge in
      Text(
        "Reverse every share of \(charge.name) on the original due date. This only changes your local plan."
      )
    }
  }

  private var summary: some View {
    let layout =
      compact
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
      : AnyLayout(HStackLayout(alignment: .center, spacing: 24))
    return layout {
      VStack(alignment: .leading, spacing: 6) {
        Text("Balance with known holds").foregroundStyle(Color.subtle)
        Text((posted + held).usd)
          .font(.editorial(compact ? 34 : 42)).foregroundStyle(Color.inkAccent)
          .monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
        Text("\(posted.usd) posted · \(held.usd) pending").monospacedDigit()
        Text(
          "Your share \(plan.spent.usd) · Others \(plan.periodCharges.reduce(0) { $0 + $1.owed }.usd)"
        )
        .font(.callout).foregroundStyle(Color.subtle).monospacedDigit()
      }.frame(maxWidth: .infinity, alignment: .leading)
      if compact { Divider() }
      if !plan.isDemo {
        BankPanel(plan: $plan, notice: $notice, connection: connection, open: open)
          .frame(maxWidth: .infinity, alignment: .leading)
      } else {
        demoControls
      }
    }.folio()
  }

  private var demoControls: some View {
    VStack(alignment: .leading, spacing: 10) {
      Label("SimpleFIN · Read-only demo", systemImage: "lock")
        .font(.headline).foregroundStyle(Color.inkAccent)
      if let card = bank.expired {
        Text("\(plan.cardName(card)) needs renewed access.").foregroundStyle(Color.coral)
      } else if bank.connection == .linked {
        Text(nextUpdate).foregroundStyle(Color.subtle)
      } else {
        Text("Try sample accounts on this device. No sign-in or real transfers.")
          .foregroundStyle(Color.subtle)
      }
      if bank.connection == .linked && bank.expired == nil {
        HStack(spacing: 12) {
          if compact {
            Button("Simulate update", systemImage: "arrow.clockwise") { refresh() }
              .buttonStyle(.primary).disabled(bank.review != nil)
          }
          Button(compact ? "Manage" : "Manage connection") { managing = true }
            .buttonStyle(.bordered)
        }
      } else {
        Button(bank.connection == .preview ? "Connect accounts" : "Reconnect accounts") {
          managing = true
        }.buttonStyle(.primary).controlSize(.large)
      }
      Button("Import sample Apple Card statement", systemImage: "doc.badge.plus") {
        notice = bank.importApple()
      }.font(.callout).buttonStyle(.borderless).disabled(bank.review != nil)
    }.frame(maxWidth: .infinity, alignment: .leading)
  }

  private var nextUpdate: String {
    if bank.review != nil { return "Finish reviewing the match to continue." }
    switch plan.phase {
    case 0: return "Next up · An $80 dinner hold on the shared card."
    case 1: return "Next up · Dinner posts at $96 with tip."
    case 2: return "Next up · $186.50 in groceries on Chase."
    default: return "Up to date. Replay the feed to check for duplicates."
    }
  }

  private var transactions: some View {
    LazyVStack(alignment: .leading, spacing: 14) {
      HStack {
        Text("Transactions").font(.editorial(23))
        Spacer()
        Button(compact ? "Add charge" : "Add hold", systemImage: "plus") {
          open(.charge(plan.newCharge(on: filter ?? .primary, pending: !compact)))
        }.buttonStyle(.bordered)
      }
      if !plan.charges.isEmpty || filter != nil {
        Picker("Card", selection: $filter) {
          Text("All purchases").tag(Card?.none)
          ForEach(plan.usedSources) { Text(plan.cardName($0)).tag(Optional($0)) }
        }.labelsHidden().fixedSize()
      }
      if entries.isEmpty {
        Text(
          filter == nil
            ? "New activity will appear here. Add a purchase or a pending hold by hand."
            : "No new activity for this card."
        )
        .foregroundStyle(Color.subtle)
      }
      ForEach(entries) { entry in
        Divider()
        transaction(entry)
      }
    }
  }

  private func transaction(_ charge: Charge) -> some View {
    let layout =
      compact
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
      : AnyLayout(HStackLayout(alignment: .center, spacing: 24))
    let refunded = plan.hasRefund(charge)
    return layout {
      VStack(alignment: .leading, spacing: 5) {
        HStack(alignment: .firstTextBaseline) {
          Text(charge.name).font(.headline)
          Spacer()
          Text(charge.amount.usd).font(.headline).monospacedDigit().fixedSize()
        }
        Text(
          "\(charge.purchaseDate.brief) · \(plan.cardName(charge.card)) · \(charge.source ?? "Manual")"
        )
        .font(.callout).foregroundStyle(Color.subtle)
        HStack(alignment: .firstTextBaseline) {
          Text(
            refunded
              ? "Refunded" : charge.pending ? "Pending" : charge.amount < 0 ? "Credit" : "Posted"
          )
          .fontWeight(.semibold)
          .foregroundStyle(charge.pending ? Color.amber : Color.inkAccent)
          Text("You \(charge.mine.usd) · Others \(charge.owed.usd)").monospacedDigit()
        }.font(.callout)
        let details = [
          charge.autoSplit && charge.amount > 0 ? "Auto-split" : nil,
          charge.match == nil ? nil : "Matched to plan",
          charge.owed == 0 ? nil : "Shares due \(charge.dueDate.brief)",
        ].compactMap { $0 }
        if !details.isEmpty {
          Text(details.joined(separator: " · ")).font(.caption).foregroundStyle(Color.subtle)
        }
      }.frame(maxWidth: .infinity, alignment: .leading)
      if charge.amount < 0 {
        Button(charge.reversalOf == nil ? "Remove credit" : "Undo refund") {
          change("Credit removed. Original shares restored.") { plan.removeActivity(charge.id) }
        }.buttonStyle(.bordered)
      } else if !refunded {
        HStack(spacing: 10) {
          Button(charge.pending ? "Review hold" : "Edit") { open(.charge(charge)) }
          Button(charge.items.isEmpty ? "Itemize" : "Items (\(charge.items.count))") {
            open(.receipt(charge.id))
          }
          if !charge.pending {
            Button("Refund") { confirming = charge }
          }
        }.buttonStyle(.bordered)
      }
    }
  }

  private var accounts: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Text("Accounts").font(.editorial(23))
        Spacer()
        Text(plan.today.formatted(date: .abbreviated, time: .omitted)).font(.callout)
          .foregroundStyle(Color.subtle)
      }
      Text(
        plan.isDemo
          ? "Opening balances plus new activity. Only known holds count toward the total."
          : "Linked balances come from your bank. The total adds known holds. Check issuer coverage before relying on it."
      )
      .font(.callout).foregroundStyle(Color.subtle)
      if compact {
        ForEach(plan.cards) { card in
          Divider()
          account(card)
        }
      } else {
        Grid(alignment: .trailing, horizontalSpacing: 22, verticalSpacing: 12) {
          GridRow {
            Text("Account & coverage").gridColumnAlignment(.leading)
            Text("Posted")
            Text("Known holds")
            Text("Total")
          }.font(.callout).foregroundStyle(Color.subtle)
          ForEach(plan.cards) { card in
            Divider()
            GridRow {
              account(card)
              Text(plan.posted(card).usd)
              Text(plan.pending(card).usd)
              Text((plan.posted(card) + plan.pending(card)).usd).bold()
            }
          }
        }.monospacedDigit()
      }
      Divider()
      LabeledContent(plan.isDemo ? "Opening checking" : "Checking", value: plan.currentChecking.usd)
        .font(.headline).monospacedDigit()
      Text(plan.isDemo ? source(bank.checkingUpdated) : bankSource(plan, target: .checking)).font(
        .callout
      ).foregroundStyle(Color.subtle)
    }.folio()
  }

  private func source(_ time: Date?) -> String {
    let state = bank.connection == .linked ? "SimpleFIN" : "Manual"
    guard let time else { return "\(state) · Dec 18 snapshot" }
    return
      "\(state) · Last update \(time.brief), \(time.formatted(date: .omitted, time: .shortened))"
  }

  private func account(_ card: Card) -> some View {
    let live = bank.connection == .linked && bank.expired != card && card != .apple
    let coversHolds =
      plan.isDemo
      ? live && card != BudgetSeed.postedOnly
      : plan.feed.account(for: .card(card))?.observedPending == true
    let update = bank.updated[card]
    let caption =
      card == .apple
      ? update.map {
        "Sample statement · \($0.brief), \($0.formatted(date: .omitted, time: .shortened))"
      }
        ?? "Manual · Dec 18 snapshot"
      : source(update)
    return HStack(spacing: 12) {
      if !compact { cardFace(card) }
      VStack(alignment: .leading, spacing: 6) {
        HStack(alignment: .firstTextBaseline) {
          Text(plan.cardName(card)).font(.headline)
          Spacer()
          if compact {
            Text((plan.posted(card) + plan.pending(card)).usd).font(.headline).monospacedDigit()
          }
        }
        Text(
          !plan.isDemo
            ? bankSource(plan, target: .card(card))
            : "\(caption) · \(coversHolds ? "Pending included" : "Pending unavailable")"
        )
        .font(.callout).foregroundStyle(Color.subtle)
        if compact {
          HStack {
            Text("Posted \(plan.posted(card).usd)")
            Spacer()
            Text("\(coversHolds ? "Pending" : "Known holds") \(plan.pending(card).usd)")
          }.font(.callout).monospacedDigit()
        }
        if plan.isDemo && bank.expired == card {
          Button("Reconnect \(plan.cardName(card))") { managing = true }.foregroundStyle(
            Color.coral)
        }
      }
    }
  }

  private func cardFace(_ card: Card) -> some View {
    let colors = [0x094A43, 0x28567B, 0x6A8062, 0x687384, 0xA94430, 0xA54B0C, 0x4D5382]
    let ink = colors[(plan.cards.firstIndex(of: card) ?? 0) % colors.count]
    return ZStack(alignment: .topLeading) {
      Color(rgb: ink)
      ForEach(0..<4) { index in
        Ellipse().stroke(.white.opacity(0.35), lineWidth: 0.8)
          .frame(width: 56, height: 25).rotationEffect(.degrees(-28))
          .offset(x: 1, y: 13 + CGFloat(index) * 3)
      }
      RoundedRectangle(cornerRadius: 1.5).fill(Color(rgb: 0xFFE6A8))
        .frame(width: 8, height: 6).offset(x: 6, y: 7)
    }.frame(width: 46, height: 30, alignment: .topLeading)
      .clipShape(RoundedRectangle(cornerRadius: 5)).accessibilityHidden(true)
  }
}

private struct ConnectionSheet: View {
  let plan: Plan
  @Binding var bank: BankDemo
  @Binding var notice: String
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text("SimpleFIN demo").font(.editorial(28)).padding(20)
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          Label("Read-only · Local sample data", systemImage: "lock")
            .font(.headline).foregroundStyle(Color.inkAccent)
          Text(
            "Confirm these account matches once. No bank credentials, real accounts or money transfers are involved."
          )
          VStack(alignment: .leading, spacing: 12) {
            Text("Opening balances · Dec 18, 2026").font(.headline)
            Divider()
            LabeledContent("Checking", value: plan.checking.usd)
            ForEach(BankDemo.cards) { card in
              Divider()
              VStack(alignment: .leading, spacing: 4) {
                LabeledContent(plan.cardName(card), value: card.opening.usd)
                let rule = plan.cardSplits[card]?.title(plan.members) ?? "Personal"
                Text(
                  rule
                    + (card == BudgetSeed.postedOnly
                      ? " · Pending unavailable" : " · Pending included")
                )
                .font(.callout).foregroundStyle(Color.subtle)
              }
            }
          }.monospacedDigit().folio()
          Text(
            "Keep entering purchases by hand on any card. Apple Card uses a separate sample statement."
          )
          .font(.callout).foregroundStyle(Color.subtle)
          if bank.connection == .linked {
            if let expired = bank.expired {
              Label(
                "Renew access to \(plan.cardName(expired)).",
                systemImage: "exclamationmark.triangle"
              )
              .foregroundStyle(Color.coral)
            } else {
              Menu("Simulate expired access") {
                ForEach(BankDemo.cards) { card in
                  Button(plan.cardName(card)) {
                    bank.expire(card)
                    notice =
                      "Sample access expired. \(plan.cardName(card)) will keep its last balance."
                    dismiss()
                  }
                }
              }.fixedSize()
            }
            Button("Disconnect", role: .destructive) {
              bank.disconnect()
              notice = "Demo disconnected. Saved charges and opening balances kept."
              dismiss()
            }
          }
        }.padding(.horizontal, 20).padding(.bottom, 20)
      }
      Divider()
      HStack {
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Spacer()
        if bank.connection != .linked || bank.expired != nil {
          Button(bank.connection == .preview ? "Connect demo" : "Reconnect") {
            bank.connect()
            notice = "Sample accounts linked. Simulate an update to fetch activity."
            dismiss()
          }.buttonStyle(.primary).keyboardShortcut(.defaultAction)
        }
      }.controlSize(.large).padding(18)
    }.background(Color.paper)
      #if os(macOS)
        .frame(width: 490, height: 620)
      #endif
  }
}

private struct ImportReview: View {
  @Binding var plan: Plan
  @Binding var bank: BankDemo
  @Binding var notice: String
  let event: BankDemo.Import
  @State private var useReserve = false

  var body: some View {
    let matches = event.possibleMatches(in: plan)
    let booking = event.reserve(in: plan)
    VStack(alignment: .leading, spacing: 12) {
      Label("Review before adding", systemImage: "arrow.triangle.merge")
        .font(.headline).foregroundStyle(Color.coral)
      LabeledContent(event.name, value: event.amount.usd).font(.headline).monospacedDigit()
      Text("\(plan.cardName(event.card)) · Dec 18 · \(event == .dinner ? "Pending" : "Posted")")
        .foregroundStyle(Color.subtle)
      if let booking {
        Toggle(
          "Replace \(booking.name) · \(booking.date.brief) · \(booking.amount.usd)",
          isOn: $useReserve)
        Text("A match releases this planned amount. Existing reserve matches stay in place.")
          .font(.callout).foregroundStyle(Color.subtle)
      }
      if !matches.isEmpty {
        Divider()
        Text(
          event == .dinner
            ? "Already entered this dinner? Link it to keep the current amount and split."
            : "Already entered this purchase? Link it to update the total and keep its split.")
        ForEach(matches) { entry in
          Button {
            notice = bank.accept(&plan, matching: entry.id, useReserve: useReserve)
          } label: {
            Text("Link \(entry.name) · \(entry.purchaseDate.brief) · \(entry.amount.usd)")
          }.buttonStyle(.bordered)
        }
      }
      HStack {
        Button("Cancel") {
          bank.cancelReview()
          notice = "No changes made."
        }
        Spacer()
        Button(matches.isEmpty ? "Add purchase" : "Add separately") {
          notice = bank.accept(&plan, useReserve: useReserve)
        }.buttonStyle(.primary)
      }
    }.folio().onAppear { useReserve = event == .groceries && booking != nil }
  }
}

struct ChargeForm: View {
  @Environment(\.dismiss) private var dismiss
  @Binding var model: Plan
  @State var charge: Charge
  @Binding var notice: String
  @State private var amount: String
  @State private var removing = false
  @State private var saveDuplicate = false
  @State private var original: Charge?

  init(model: Binding<Plan>, charge: Charge, notice: Binding<String>) {
    _model = model
    _original = State(initialValue: model.wrappedValue.charges.first { $0.id == charge.id })
    _charge = State(initialValue: charge)
    _notice = notice
    _amount = State(initialValue: raw(charge.amount))
  }

  private var current: Charge? { model.charges.first { $0.id == charge.id } }
  private var hold: Bool { current?.pending == true }
  private var stale: Bool { current != original }
  private var locked: Bool { stale || (!model.canItemize(charge) && current != nil) }
  private var cents: Int { parse(amount) ?? 0 }
  private var merchant: String { charge.name.trimmingCharacters(in: .whitespacesAndNewlines) }

  private var draft: Charge {
    var edited = charge
    edited.name = merchant
    if cents > 0 && cents != charge.amount {
      edited.post(cents)
      edited.pending = charge.pending
    }
    return edited
  }

  private var duplicate: Charge? {
    guard current == nil else { return nil }
    return model.charges.first {
      $0.card == charge.card && $0.purchaseDate == charge.purchaseDate && model.canItemize($0)
        && ($0.amount == cents
          || ($0.pending && $0.name.localizedCaseInsensitiveCompare(merchant) == .orderedSame))
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(
        charge.amount < 0
          ? "Credit" : current == nil ? "Add purchase" : hold ? "Review hold" : "Edit purchase"
      )
      .font(.editorial(28)).padding(20)
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          if stale {
            Text(
              "This transaction has changed. Close this editor and reopen the current transaction."
            )
            .foregroundStyle(Color.coral)
          } else if charge.amount < 0 {
            LabeledContent(charge.name, value: charge.amount.usd).font(.headline)
            Text(
              "\(model.cardName(charge.card)) · \(charge.purchaseDate.formatted(date: .abbreviated, time: .omitted))"
            )
            Text("You \(charge.mine.usd) · Others \(charge.owed.usd)").monospacedDigit()
            Text("Open Activity to remove this credit.").foregroundStyle(Color.subtle)
          } else if locked {
            Text("Undo the refund in Activity before editing this purchase.")
              .foregroundStyle(Color.coral)
          }
          if charge.amount >= 0 {
            details
            planMatch
            if !model.isSolo || !charge.items.isEmpty { allocation }
          }
          if current != nil && !locked {
            Button(hold ? "Release hold" : "Remove purchase", role: .destructive) {
              removing = true
            }.confirmationDialog(
              hold ? "Release this hold?" : "Remove this purchase?",
              isPresented: $removing, titleVisibility: .visible
            ) {
              Button(hold ? "Release hold" : "Remove purchase", role: .destructive) {
                guard current == original else { return }
                notice = hold ? "Hold released." : "Purchase removed."
                model.removeActivity(charge.id)
                dismiss()
              }
            } message: {
              Text(
                "All shares will be removed and any matched reserve will become available again.")
            }
          }
        }.disabled(locked).padding(.horizontal, 20).padding(.bottom, 20)
      }
      Divider()
      HStack {
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Spacer()
        Button(hold && !charge.pending ? "Post charge" : "Save") {
          if duplicate != nil { saveDuplicate = true } else { save() }
        }.buttonStyle(.primary).keyboardShortcut(.defaultAction)
          .disabled(cents <= 0 || merchant.isEmpty || locked)
          .confirmationDialog(
            "Possible duplicate", isPresented: $saveDuplicate,
            titleVisibility: .visible, presenting: duplicate
          ) { _ in
            Button("Save both") { save() }
            Button("Go back", role: .cancel) {}
          } message: { entry in
            Text(
              "\(entry.name) · \(entry.amount.usd) is already saved. Edit the original in Activity if this is the same purchase."
            )
          }
      }.controlSize(.large).padding(18)
    }.background(Color.paper).interactiveDismissDisabled()
      #if os(macOS)
        .frame(width: 510, height: 620)
      #endif
  }

  private var details: some View {
    VStack(alignment: .leading, spacing: 12) {
      if let source = charge.source {
        Label(source, systemImage: "lock").foregroundStyle(Color.subtle)
      }
      TextField("Merchant", text: $charge.name)
      MoneyField(
        hold && !charge.pending ? "Final amount" : "Amount", text: $amount, allowsZero: false
      ).disabled(!hold && (!charge.items.isEmpty || charge.source != nil))
      LabeledContent("Paid with") {
        Picker("Paid with", selection: $charge.card) {
          Section {
            Text("Checking").tag(Card.checking)
            Text("Cash").tag(Card.cash)
          }
          Section("Cards") {
            ForEach(model.cards) { card in Text(model.cardName(card)).tag(card) }
          }
        }.labelsHidden()
      }.disabled(!charge.items.isEmpty || charge.source != nil)
        .onChange(of: charge.card) { _, card in
          // A split chosen for this purchase stays when only the way it was paid changes.
          charge.cardShare = model.cardSplits[card]
          if !card.isCredit { charge.pending = false }
          if current == nil && !model.isDemo {
            charge.dueDate = max(charge.purchaseDate, model.nextPayment(for: card))
          }
        }
      if !model.isDemo && charge.source == nil && charge.items.isEmpty && charge.card.isCredit {
        CardNameButton(plan: $model) { charge.card = $0 }
      }
      BankEntryPicker(plan: model, charge: $charge, amount: $amount)
      if charge.card.isCredit && (charge.source == nil || hold) {
        Picker("Status", selection: $charge.pending) {
          Text("Pending").tag(true)
          Text("Posted").tag(false)
        }.pickerStyle(.segmented).labelsHidden()
      }
      if hold {
        Text(
          "Change the amount to adjust the hold. Choose Posted to settle it and keep the same split."
        )
        .font(.callout).foregroundStyle(Color.subtle)
      }
      Divider()
      DatePicker(
        "Purchase", selection: $charge.purchaseDate,
        in: min(model.periodStart, charge.purchaseDate)...max(model.limit, charge.purchaseDate),
        displayedComponents: .date
      )
      .onChange(of: charge.purchaseDate) { _, date in
        if charge.dueDate < date { charge.dueDate = date }
      }
      if !model.isSolo {
        DatePicker(
          "Shares due", selection: $charge.dueDate,
          in: charge.purchaseDate...max(model.limit, charge.purchaseDate),
          displayedComponents: .date)
      }
    }.textFieldStyle(.paper).folio()
  }

  private var planMatch: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("Planned expense").font(.headline)
      Picker("Reserve", selection: $charge.match) {
        Text("Unplanned").tag(String?.none)
        if let key = current?.match {
          Text("Keep original match").tag(Optional(key))
        }
        ForEach(model.bookings.filter { $0.amount > 0 }, id: \.key) { booking in
          Text("\(booking.name) · \(booking.date.brief) · \(booking.amount.usd)").tag(
            Optional(booking.key))
        }
      }.labelsHidden()
      Text("A match replaces the full reserve with your actual share.")
        .font(.callout).foregroundStyle(Color.subtle)
    }.folio()
  }

  private var allocation: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(charge.autoSplit ? "Automatic split" : "Your split").font(.headline)
      if !charge.items.isEmpty {
        Text("Edit the \(charge.items.count) receipt lines under Items in Activity.")
        if hold && cents != charge.amount && cents > 0 {
          Text(
            "The \((cents - charge.amount).usd) adjustment will be divided in proportion to the items."
          )
        }
        Button("Remove itemization") { charge.items = [] }
      } else if !model.isSolo {
        SplitChoice(
          members: model.members,
          split: Binding(get: { charge.defaultSplit }, set: { charge.overrideShare = $0 }))
        let rule = model.cardSplits[charge.card]
        if charge.overrideShare != nil || charge.cardShare != rule {
          Button("Use current card default") {
            charge.cardShare = rule
            charge.overrideShare = nil
          }
        }
      }
      if cents > 0 {
        Divider()
        let amounts = draft.allocations
        ForEach(model.members) { member in
          if let share = amounts[member.id] {
            LabeledContent(member.name, value: share.usd).monospacedDigit()
          }
        }
      }
    }.folio()
  }

  private func save() {
    guard !locked else { return }
    let entry = draft
    let settles = current != nil && entry.id == model.meal && !entry.pending
    model.record(entry)
    if settles && model.phase == 1 { model.phase = 2 }
    notice =
      entry.owed == 0
      ? "\(entry.name) · \(entry.amount.usd) saved."
      : "\(entry.name) · Your share \(entry.mine.usd), other shares \(entry.owed.usd)."
    dismiss()
  }
}

// Shown only when a purchase could be one of the bank's own entries.
struct BankEntryPicker: View {
  let plan: Plan
  @Binding var charge: Charge
  @Binding var amount: String

  var body: some View {
    let choices = plan.feed.checkingLinked || charge.bankEntry != nil
      ? Array(plan.bankEntryChoices(for: charge).prefix(12)) : []
    if charge.card == .checking && charge.source == nil && !choices.isEmpty {
      VStack(alignment: .leading, spacing: 6) {
        LabeledContent("In your bank as") {
          Picker(
            "In your bank as",
            selection: Binding(
              get: { choices.contains { $0.id == charge.bankEntry } ? charge.bankEntry ?? "" : "" },
              set: { id in
                charge.bankEntry = id
                if let row = choices.first(where: { $0.id == id }) { amount = raw(-row.amount) }
              })
          ) {
            Text("Not there yet").tag("")
            ForEach(choices) { row in
              Text("\(row.name) · \((-row.amount).usd) · \(row.date.brief)").tag(row.id)
            }
          }.labelsHidden()
        }
        Text("Choose the matching bank entry so this purchase counts once.")
          .font(.callout).foregroundStyle(Color.subtle)
      }
    }
  }
}
