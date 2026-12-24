// SPDX-License-Identifier: MPL-2.0
import SwiftUI

extension Workspace {
  func refreshBank(automatic: Bool) {
    connection.refresh(plan: $p, notice: $note, automatic: automatic)
  }

  var activity: some View {
    ActivityJournal(
      plan: $p, bank: $bank, notice: $note, connection: connection, query: $activitySearch,
      refresh: sync, add: newPurchase, delete: deletePurchase
    ) {
      // A purchase opens in the same form from every page.
      if case .charge(let charge) = $0 { openCharge(charge.id) } else { edit = $0 }
    }
  }

  // A quick change, so the message can offer Undo.
  func deletePurchase(_ charge: Charge) {
    let banked = !p.isDemo && p.feed.records.values.contains { $0.chargeID == charge.id }
    change("\(charge.name) removed.\(banked ? " The bank won’t import it again." : "")") {
      p.removeActivity(charge.id)
    }
  }
}

private struct ActivityJournal: View {
  @Binding var plan: Plan
  @Binding var bank: BankDemo
  @Binding var notice: String
  @ObservedObject var connection: BankConnection
  @Binding var query: String
  let refresh: () -> Void
  let add: () -> Void
  let delete: (Charge) -> Void
  let open: (Editor) -> Void
  @Environment(\.compactCanvas) private var compact
  @Environment(\.dynamicTypeSize) private var type
  @Environment(\.change) private var change
  @AppStorage("hideBankRow") private var hidBankRow = false
  @State private var managing = false
  @State private var confirming: Charge?
  @State private var filter: Card?
  @FocusState private var searching: Bool

  private var posted: Int { plan.cards.reduce(0) { $0 + plan.posted($1) } }
  private var held: Int { plan.cards.reduce(0) { $0 + plan.pending($1) } }
  private var entries: [(day: Date, charges: [Charge])] {
    let found = Dictionary(grouping: plan.purchases(matching: query, on: filter)) {
      cal.startOfDay(for: $0.purchaseDate)
    }
    return found.keys.sorted(by: >).map { ($0, found[$0]!) }
  }

  var body: some View {
    PageColumns(spacing: 22) {
      // Entries waiting for a decision come first.
      if !plan.isDemo {
        if plan.feed.reviewCount > 0 { BankReviewList(plan: $plan) }
        if plan.feed.issue != nil {
          bankPanel
        } else if !plan.feed.linked && !hidBankRow {
          bankRow
        }
      } else {
        if let event = bank.review {
          ImportReview(plan: $plan, bank: $bank, notice: $notice, event: event).id(event)
        }
        if bank.connection != .disconnected && bank.expired == nil { demoRow }
      }
      transactions
    } side: {
      owed
      if plan.isDemo {
        demoControls.folio()
      } else {
        if plan.feed.issue == nil { bankPanel }
        BankDecided(plan: $plan)
        CheckingActivity(plan: $plan) { open(.bankEntry($0)) }
      }
      if !plan.isDemo && !plan.feed.skippedEntries.isEmpty {
        DisclosureGroup {
          LazyVStack(alignment: .leading, spacing: 12) {
            ForEach(plan.feed.skippedEntries) { entry in
              Divider()
              LabeledContent(entry.transaction.title, value: (-entry.transaction.amount).usd)
              Text("\(entry.destination.name(in: plan)) · \(entry.transaction.date.brief)".tied)
                .font(.callout).foregroundStyle(Color.subtle)
              Button("Review again") {
                change("Returned to review at the top of Activity.") {
                  plan.reopenBank(entry.id)
                }
              }
            }
          }
        } label: {
          Text("Skipped imports").oneLine().tappable(.leading)
        }.closeTargetGap().folio()
      }
    }
    #if os(iOS)
      .controlSize(.large)
    #endif
    .sheet(isPresented: $managing) {
      if plan.isDemo { ConnectionSheet(plan: plan, bank: $bank, notice: $notice).foldSheet() }
    }
    .onChange(of: plan.charges.map(\.id)) { prior, current in
      if let first = current.first, !prior.contains(first) {
        filter = nil
        query = ""
      }
    }
    .onChange(of: plan.usedSources) { _, sources in
      // Changing or deleting the last one paid this way takes the choice off the list.
      if let source = filter, !sources.contains(source) { filter = nil }
    }
    .confirmationDialog(
      "Record a full refund?",
      isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }),
      titleVisibility: .visible, presenting: confirming
    ) { charge in
      Button("Record refund of \(charge.amount.usd)") {
        var next = plan
        guard next.refund(charge.id) else { return }
        change(plan.isSolo ? "Refund recorded." : "Refund recorded. All shares reversed.") {
          plan = next
        }
      }
      Button("Cancel", role: .cancel) {}
    } message: { charge in
      Text("Adds a matching credit for \(charge.name). This only changes your budget.")
    }
  }

  private var bankPanel: some View {
    BankPanel(plan: $plan, notice: $notice, connection: connection, open: open).folio()
  }

  // Connecting is optional, so the offer stays small and can be put away.
  private var bankRow: some View {
    let layout =
      type.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
      : AnyLayout(HStackLayout(spacing: 10))
    return layout {
      if !type.isAccessibilitySize {
        Image(systemName: "building.columns").foregroundStyle(Color.inkAccent)
          .accessibilityHidden(true)
      }
      Text("Import purchases from your bank").font(.callout)
        .frame(maxWidth: .infinity, alignment: .leading)
      ButtonRow {
        Button("Connect") { open(.bankSetup) }.buttonStyle(.secondary)
        Button {
          hidBankRow = true
        } label: {
          Label("Hide the bank offer", systemImage: "xmark").labelStyle(.iconOnly).tappable()
        }.buttonStyle(.plain).help("Hide")
      }.fixedSize()
    }.padding(.horizontal, 14).padding(.vertical, 8)
      .background(Color.rail, in: RoundedRectangle(cornerRadius: 12))
  }

  private var demoRow: some View {
    SideAction {
      Text(nextUpdate).font(.callout).foregroundStyle(Color.subtle)
    } action: {
      Button("Simulate update", systemImage: "arrow.clockwise") { refresh() }
        .buttonStyle(.primary).disabled(bank.review != nil)
    }.padding(.horizontal, 14).padding(.vertical, 10)
      .background(Color.rail, in: RoundedRectangle(cornerRadius: 12))
  }

  private var owed: some View {
    VStack(alignment: .leading, spacing: 14) {
      VStack(alignment: .leading, spacing: 6) {
        Text("Owed on cards").font(.editorial(23)).accessibilityAddTraits(.isHeader)
        Text((posted + held).usd)
          .font(.editorial(compact ? 34 : 42)).foregroundStyle(Color.inkAccent)
          .monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
        Text("\(posted.usd) final · \(held.usd) not final yet".tied).monospacedDigit()
        if !plan.isSolo {
          Text(
            "Your share of purchases \((plan.spent - plan.periodExpenses.reduce(0) { $0 + $1.mine }).usd) · Others\u{A0}\(plan.periodCharges.reduce(0) { $0 + $1.owed }.usd)".tied
          )
          .font(.callout).foregroundStyle(Color.subtle).monospacedDigit()
        }
      }
      Divider()
      accounts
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
      ButtonColumn {
        if bank.connection == .linked && bank.expired == nil {
          Button("Manage connection") { managing = true }.buttonStyle(.secondary)
        } else {
          Button(bank.connection == .preview ? "Connect accounts" : "Reconnect accounts") {
            managing = true
          }.buttonStyle(.primary).controlSize(.large)
        }
        Button("Import a sample", systemImage: "doc.badge.plus") {
          notice = bank.importApple()
        }.font(.callout).buttonStyle(.quiet).disabled(bank.review != nil)
      }
    }.frame(maxWidth: .infinity, alignment: .leading)
  }

  private var nextUpdate: String {
    if bank.review != nil { return "Finish reviewing the match to continue." }
    switch plan.phase {
    case 0: return "Next up · An $80 dinner on the shared card, not final yet."
    case 1: return "Next up · Dinner becomes $96 with tip."
    case 2: return "Next up · $186.50 in groceries on Chase."
    default: return "Up to date. Replay the feed to check for duplicates."
    }
  }

  private var transactions: some View {
    LazyVStack(alignment: .leading, spacing: 10) {
      HeadingRow {
        Text("Purchases").font(.editorial(23)).accessibilityAddTraits(.isHeader)
      } action: {
        Button("Add purchase", systemImage: "plus") { add() }.buttonStyle(.secondary)
          .help("Add purchase")
      }
      let entries = entries
      let checking = plan.checkingRows(matching: query)
      if !plan.charges.isEmpty || !plan.feed.checkingTransactions.isEmpty || !query.isEmpty {
        HStack(spacing: 8) {
          Image(systemName: "magnifyingglass").foregroundStyle(Color.subtle)
            .accessibilityHidden(true)
          TextField("Name, amount or date", text: $query).textFieldStyle(.plain)
            .autocorrectionDisabled().accessibilityLabel("Search by name, amount or date")
            .focused($searching)
          if !query.isEmpty {
            Button("Clear search", systemImage: "xmark.circle.fill") { query = "" }
              .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(Color.subtle)
              .frame(minWidth: 44, minHeight: 44).help("Clear search")
          }
        }.padding(.horizontal, 12).frame(minHeight: 44)
          .background(Color.panel, in: RoundedRectangle(cornerRadius: 12))
          .staysInView(whileTyping: searching, anchor: .top)
        NamePicker(
          "Paid with", selection: $filter, shows: filter.map(plan.shortCardName) ?? "All purchases"
        ) {
          Text("All purchases").tag(Card?.none)
          ForEach(plan.usedSources) { Text(plan.shortCardName($0)).tag(Optional($0)) }
        }
        #if os(macOS)
          .fixedSize()
        #endif
      }
      if entries.isEmpty && checking.isEmpty {
        Text(
          plan.charges.isEmpty
            ? "Nothing here yet. Add a purchase as you make it."
            : "No purchases match. Try another name, amount, date or card."
        )
        .foregroundStyle(Color.subtle).padding(.vertical, 8)
      }
      ForEach(entries, id: \.day) { group in
        Text(dayTitle(group.day)).font(.subheadline.weight(.semibold))
          .foregroundStyle(Color.subtle).padding(.top, 8).accessibilityAddTraits(.isHeader)
        VStack(spacing: 0) {
          ForEach(group.charges) { charge in
            if charge.id != group.charges.first?.id { Divider().padding(.leading, 14) }
            transaction(charge)
          }
        }.background(Color.panel, in: RoundedRectangle(cornerRadius: 14))
          .clipShape(RoundedRectangle(cornerRadius: 14))
      }
      if !checking.isEmpty && filter == nil {
        Text("In checking").font(.subheadline.weight(.semibold))
          .foregroundStyle(Color.subtle).padding(.top, 8).accessibilityAddTraits(.isHeader)
        VStack(spacing: 0) {
          ForEach(checking.prefix(20)) { row in
            if row.id != checking.first?.id { Divider().padding(.leading, 14) }
            checkingRow(row)
          }
        }.background(Color.panel, in: RoundedRectangle(cornerRadius: 14))
        if checking.count > 20 {
          Text("\(checking.count - 20) more. Type more to narrow them down.").font(.callout)
            .foregroundStyle(Color.subtle)
        }
      }
    }
  }

  private func checkingRow(_ row: BankTransaction) -> some View {
    let layout =
      type.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
      : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
    return Button {
      open(.bankEntry(row.id))
    } label: {
      VStack(alignment: .leading, spacing: 4) {
        layout {
          Text(row.title.tied).font(.headline)
          if !type.isAccessibilitySize { Spacer(minLength: 0) }
          Text(row.amount.signedUSD).font(.headline).monospacedDigit().fixedSize()
        }
        Text("Checking · \(row.date.brief)\(row.pending ? " · Not final yet" : "")").font(.callout)
          .foregroundStyle(Color.subtle)
      }.multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 12).padding(.horizontal, 14).contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityHint("Opens this entry")
  }

  private func dayTitle(_ date: Date) -> String {
    let today = cal.startOfDay(for: plan.today)
    if date == today { return "Today" }
    if date == today.plus(-1) { return "Yesterday" }
    return date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
  }

  @ViewBuilder private func actions(_ charge: Charge) -> some View {
    if charge.amount < 0 {
      Button(
        charge.reversalOf == nil ? "Remove credit" : "Undo refund", systemImage: "trash",
        role: .destructive
      ) { delete(charge) }
    } else if !plan.hasRefund(charge) {
      Button("Edit", systemImage: "pencil") { open(.charge(charge)) }
      if charge.source != nil && plan.canSplit(charge) {
        Button("Split with someone", systemImage: "person.2") {
          open(.expense(ExpenseDraft(plan, splitting: charge)))
        }
      }
      Button(
        charge.items.isEmpty
          ? "Itemize receipt" : "Edit \(plural(charge.items.count, "receipt line"))",
        systemImage: "doc.viewfinder"
      ) { open(.receipt(charge.id)) }
      if !charge.pending {
        Button("Record a refund", systemImage: "arrow.uturn.backward") { confirming = charge }
      }
      Button("Delete", systemImage: "trash", role: .destructive) { delete(charge) }
    }
  }

  private func transaction(_ charge: Charge) -> some View {
    let refunded = plan.hasRefund(charge)
    let status = refunded
      ? "Refunded" : charge.pending ? "Not final yet" : charge.amount < 0 ? "Credit" : nil
    let details = [
      plan.shortCardName(charge.card), charge.source,
      charge.match == nil ? nil : "Planned",
      plan.isSolo || charge.owed == 0
        ? nil : "You\u{A0}\(charge.mine.usd) · Others\u{A0}\(charge.owed.usd)",
      charge.items.isEmpty ? nil : plural(charge.items.count, "receipt line"),
    ].compactMap { $0 }.joined(separator: " · ").tied
    let heading =
      type.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
      : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
    let row = HStack(spacing: 4) {
      Button {
        open(.charge(charge))
      } label: {
        VStack(alignment: .leading, spacing: 4) {
          heading {
            Text(charge.name.tied).font(.headline)
            if !type.isAccessibilitySize { Spacer(minLength: 0) }
            Text(charge.amount.usd).font(.headline).monospacedDigit().fixedSize()
          }
          if let status {
            Text(status).font(.callout.weight(.semibold))
              .foregroundStyle(charge.pending ? Color.amber : Color.inkAccent)
          }
          Text(details).font(.callout).foregroundStyle(Color.subtle)
        }.multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
          .padding(.vertical, 12).padding(.leading, 14).padding(.trailing, refunded ? 14 : 0)
          .contentShape(Rectangle())
      }.buttonStyle(.plain).accessibilityHint("Opens this purchase")
      if !refunded {
        Menu {
          actions(charge)
        } label: {
          Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(Rectangle())
        }.menuStyle(.button).buttonStyle(.plain).foregroundStyle(Color.inkAccent)
          .menuIndicator(.hidden).fixedSize().accessibilityLabel("Actions for \(charge.name)")
          .help("Actions")
      }
    }.background(Color.panel).contextMenu { actions(charge) }
    #if os(iOS)
      return row.modifier(SwipeToDelete(action: refunded ? nil : { delete(charge) }))
        .accessibilityActions { if !refunded { Button("Delete") { delete(charge) } } }
    #else
      return row
    #endif
  }

  private var accounts: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text(
        plan.isDemo
          ? "Sample balances plus new purchases. Purchases that aren’t final count toward the total."
          : (plan.feed.linked ? "Linked balances come from your bank. " : "")
            + "The total adds purchases that aren’t final yet."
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
            Text("Card").gridColumnAlignment(.leading)
            Text("Final")
            Text("Not final yet")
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
      LabeledContent(plan.isDemo ? "Checking at the start" : "Checking", value: plan.currentChecking.usd)
        .font(.headline).monospacedDigit()
      Text((plan.isDemo ? source(bank.checkingUpdated) : bankSource(plan, target: .checking)).tied).font(
        .callout
      ).foregroundStyle(Color.subtle)
    }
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
          Text(plan.shortCardName(card)).font(.headline)
          Spacer()
          if compact {
            Text((plan.posted(card) + plan.pending(card)).usd).font(.headline).monospacedDigit()
          }
        }
        Text(
          (!plan.isDemo
            ? bankSource(plan, target: .card(card))
            : "\(caption) · \(coversHolds ? "Includes purchases that aren’t final" : "Purchases that aren’t final don’t show up")").tied
        )
        .font(.callout).foregroundStyle(Color.subtle)
        if compact {
          HStack {
            Text("Final \(plan.posted(card).usd)")
            Spacer()
            Text("Not final \(plan.pending(card).usd)")
          }.font(.callout).monospacedDigit()
        }
        if plan.isDemo && bank.expired == card {
          Button("Reconnect") { managing = true }.foregroundStyle(Color.coral)
            .accessibilityLabel("Reconnect \(plan.cardName(card))")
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

#if os(iOS)
  // Lists aren't used here, so a paging scroll gives each row the familiar swipe.
  private struct SwipeToDelete: ViewModifier {
    let action: (() -> Void)?
    func body(content: Content) -> some View {
      if let action {
        ScrollView(.horizontal) {
          HStack(spacing: 0) {
            content.containerRelativeFrame(.horizontal)
            Button(action: action) {
              Label("Delete", systemImage: "trash").labelStyle(.titleAndIcon)
                .font(.callout.weight(.semibold)).foregroundStyle(Color.paper)
                .padding(.horizontal, 14).frame(maxHeight: .infinity).background(Color.coral)
            }.buttonStyle(.plain).accessibilityHidden(true)
          }.scrollTargetLayout()
        }.scrollTargetBehavior(.viewAligned).scrollIndicators(.hidden)
          .fixedSize(horizontal: false, vertical: true)
      } else {
        content
      }
    }
  }
#endif

private struct ConnectionSheet: View {
  let plan: Plan
  @Binding var bank: BankDemo
  @Binding var notice: String
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text("SimpleFIN demo").font(.editorial(28)).padding(20).accessibilityAddTraits(.isHeader)
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          Label("Read-only · Local sample data", systemImage: "lock")
            .font(.headline).foregroundStyle(Color.inkAccent)
          Text(
            "Confirm these account matches once. No bank credentials, real accounts or money transfers are involved."
          )
          VStack(alignment: .leading, spacing: 12) {
            Text("Sample balances · Dec 18, 2026").font(.headline)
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
                      ? " · Final purchases only" : " · Includes purchases that aren’t final")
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
              notice = "Demo disconnected. Saved purchases and balances kept."
              dismiss()
            }
          }
        }.padding(.horizontal, 20).padding(.bottom, 20)
      }
      Divider()
      ButtonRow(.edges) {
        Button { dismiss() } label: { Text("Cancel").tappable() }.keyboardShortcut(.cancelAction)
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
      Text("\(plan.cardName(event.card)) · Dec 18 · \(event == .dinner ? "Not final yet" : "Final")".tied)
        .foregroundStyle(Color.subtle)
      if let booking {
        Toggle(
          "Replace \(booking.name) · \(booking.date.brief) · \(booking.amount.usd)".tied,
          isOn: $useReserve)
        Text("This takes the place of the planned amount.")
          .font(.callout).foregroundStyle(Color.subtle)
      }
      if !matches.isEmpty {
        Divider()
        Text(
          event == .dinner
            ? "Already entered this dinner? Link it to keep the current amount and split."
            : "Already entered this purchase? Link it to update the total and keep its split.")
        ForEach(matches) { entry in
          PickButton(
            "Link", entry.name, detail: "\(entry.purchaseDate.brief) · \(entry.amount.usd)"
          ) { notice = bank.accept(&plan, matching: entry.id, useReserve: useReserve) }
        }
      }
      ButtonRow(.edges) {
        Button("Cancel") {
          bank.cancelReview()
          notice = "No changes made."
        }.roomToTap()
        Button(matches.isEmpty ? "Add purchase" : "Add separately") {
          notice = bank.accept(&plan, useReserve: useReserve)
        }.buttonStyle(.primary)
      }
    }.folio().onAppear { useReserve = event == .groceries && booking != nil }
  }
}

struct ChargeForm: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.dynamicTypeSize) private var type
  @Binding var model: Plan
  @State var charge: Charge
  @Binding var notice: String
  @State private var amount: String
  @State private var removing = false
  @State private var saveDuplicate = false
  @State private var original: Charge?
  @State private var more: Bool
  @State private var splitting = false
  @State private var otherDate = false
  @State private var allCards = false
  // Opens the split form for a purchase the bank brought in.
  private let split: (ExpenseDraft) -> Void
  @FocusState private var focus: Field?
  private enum Field { case amount, name }

  init(
    model: Binding<Plan>, charge: Charge, notice: Binding<String>,
    split: @escaping (ExpenseDraft) -> Void = { _ in }
  ) {
    self.split = split
    _model = model
    _original = State(initialValue: model.wrappedValue.charges.first { $0.id == charge.id })
    _charge = State(initialValue: charge)
    _notice = notice
    _amount = State(initialValue: grouped(charge.amount))
    // Open the extra fields only when this purchase already uses them, or the
    // bank hasn't reported it yet.
    let waiting = model.wrappedValue.unreportedCheckingPurchases.contains { $0.id == charge.id }
    _more = State(initialValue: charge.pending || charge.match != nil || waiting)
  }

  private var current: Charge? { model.charges.first { $0.id == charge.id } }
  private var hold: Bool { current?.pending == true }
  private var stale: Bool { current != original }
  private var locked: Bool { stale || (!model.canItemize(charge) && current != nil) }
  private var cents: Int { parse(amount) ?? 0 }
  private var merchant: String { charge.name.trimmingCharacters(in: .whitespacesAndNewlines) }
  private var amountLocked: Bool { !hold && (!charge.items.isEmpty || charge.source != nil) }
  private var sourceLocked: Bool { !charge.items.isEmpty || charge.source != nil }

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

  // Say what's still needed, so a dimmed Save is never a puzzle.
  private var missing: String? {
    guard !locked, charge.amount >= 0 else { return nil }
    if cents <= 0 {
      if !amount.isEmpty { return "Enter an amount above zero, such as 12.50." }
      return merchant.isEmpty ? "Enter an amount and what it was." : "Enter an amount to save."
    }
    return merchant.isEmpty ? "Say what it was to save." : nil
  }

  private var title: String {
    if charge.amount < 0 { return "Credit" }
    return current == nil ? "Add purchase" : hold ? "Not final yet" : "Edit purchase"
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(title).font(.editorial(26)).padding(.horizontal, 20).padding(.vertical, 14)
        .accessibilityAddTraits(.isHeader)
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          if stale {
            Text("This purchase has changed. Close this and open it again.")
              .foregroundStyle(Color.coral)
          } else if charge.amount < 0 {
            LabeledContent(charge.name, value: charge.amount.usd).font(.headline)
            Text(
              "\(model.shortCardName(charge.card)) · \(charge.purchaseDate.formatted(date: .abbreviated, time: .omitted))"
            )
            if !model.isSolo {
              Text("You\u{A0}\(charge.mine.usd) · Others\u{A0}\(charge.owed.usd)").monospacedDigit()
            }
          } else if locked {
            Text("Undo the refund in Activity before editing this purchase.")
              .foregroundStyle(Color.coral)
          }
          if charge.amount >= 0 {
            fields.disabled(locked)
          }
          if current != nil && !stale && !model.hasRefund(charge) {
            removal
          }
        }.padding(.horizontal, 20).padding(.bottom, 20)
      }.scrollDismissesKeyboard(.interactively)
      Divider()
      VStack(alignment: .leading, spacing: 8) {
        if let missing {
          Text(missing).font(.callout).foregroundStyle(Color.subtle)
            .fixedSize(horizontal: false, vertical: true)
        }
        ButtonRow(.edges) {
          Button { dismiss() } label: { Text("Cancel").tappable() }.keyboardShortcut(.cancelAction)
          Button(hold && !charge.pending ? "Save as final" : "Save") {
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
                "\(entry.name) · \(entry.amount.usd) is already saved. Edit that one if this is the same purchase."
              )
            }
        }
      }.controlSize(.large).padding(.horizontal, 18).padding(.vertical, 12)
    }.background(Color.paper)
      .interactiveDismissDisabled()  // A stray swipe never discards an edit.
      .onAppear {
        if current == nil && charge.amount == 0 { focus = .amount }
        otherDate = !isDay(0) && !isDay(-1)
      }
      #if os(macOS)
        .frame(width: 510, height: 620)
      #endif
  }

  @ViewBuilder private var fields: some View {
    if let source = charge.source {
      Label(
        hold
          ? "From \(source). The card stays. You can change the amount until it’s final."
          : "From \(source). Your bank sets the amount and card.", systemImage: "lock")
        .font(.callout).foregroundStyle(Color.subtle)
    }
    VStack(alignment: .leading, spacing: 6) {
      Text(hold && !charge.pending ? "Final amount" : "Amount").font(.headline)
      HStack(spacing: 4) {
        Text("$").font(.editorial(34)).foregroundStyle(Color.subtle).accessibilityHidden(true)
        TextField("Amount", text: $amount, prompt: Text("0.00"))
          .font(.editorial(44)).textFieldStyle(.plain).monospacedDigit()
          .focused($focus, equals: .amount).disabled(amountLocked)
          #if os(iOS)
            .keyboardType(.decimalPad)
          #endif
          .accessibilityLabel(hold && !charge.pending ? "Final amount" : "Amount")
      }.padding(.horizontal, 14).padding(.vertical, 6)
        .background(Color.panel, in: RoundedRectangle(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).stroke(Color.subtle.opacity(0.35)) }
        .contentShape(Rectangle()).onTapGesture { focus = .amount }
    }
    VStack(alignment: .leading, spacing: 8) {
      Text("What was it?").font(.headline)
      TextField("What was it?", text: $charge.name, prompt: Text("Groceries, coffee, gas…"))
        .labelsHidden().textFieldStyle(.paper).focused($focus, equals: .name)
        .accessibilityLabel("What was it?")
        #if os(iOS)
          // On Mac, this would keep Return from reaching Save.
          .submitLabel(.done).onSubmit { focus = nil }
        #endif
      let recent = current == nil ? model.recentPurchases(5) : []
      if !recent.isEmpty {
        Wrap {
          ForEach(recent, id: \.name) { entry in
            Chip(title: entry.name, selected: merchant == entry.name) {
              charge.name = entry.name
              if !sourceLocked { charge.card = entry.card }
            }
          }
        }
      }
    }
    Group {
      if sourceLocked {
        // Nothing to choose, so one line says it.
        LabeledContent("Paid with", value: model.shortCardName(charge.card))
      } else {
        paidWith
      }
    }.onChange(of: charge.card) { _, card in
      // A split chosen for this purchase stays when only the way it was paid changes.
      charge.cardShare = model.cardSplits[card]
      if !card.isCredit { charge.pending = false }
      if current == nil && !model.isDemo {
        charge.dueDate = max(charge.purchaseDate, model.nextPayment(for: card))
      }
    }
    when
    if !model.isSolo || !charge.items.isEmpty { allocation }
    // With nobody added yet there's no split to show, so offer to start one.
    if model.isSolo, charge.source != nil, let saved = current, model.canSplit(saved) {
      Button("Split with someone", systemImage: "person.2") {
        split(ExpenseDraft(model, splitting: saved))
      }.buttonStyle(.secondary).controlSize(.large)
    }
    if hasMore {
      DisclosureGroup(isExpanded: $more) {
        details.padding(.top, 10)
      } label: {
        Text("More details").font(.headline).frame(minHeight: 44)
      }
    }
  }

  // Checking, cash and the cards used last. The rest wait behind "More".
  private var paidWith: some View {
    var cards = allCards ? model.cards : model.recentCards(3)
    if charge.card.isCredit && !cards.contains(charge.card) { cards.append(charge.card) }
    return VStack(alignment: .leading, spacing: 8) {
      Text("Paid with").font(.headline)
      Wrap {
        ForEach([Card.checking, .cash] + cards) { card in
          Chip(title: model.shortCardName(card), selected: charge.card == card) { charge.card = card }
        }
        if !allCards && model.cards.count > cards.count {
          Button { allCards = true } label: {
            Label("More (\(model.cards.count - cards.count))", systemImage: "ellipsis").tappable()
          }.buttonStyle(.quiet)
        } else if !model.isDemo {
          CardNameButton(plan: $model) { charge.card = $0 }.buttonStyle(.quiet)
        }
      }
    }
  }

  private func isDay(_ offset: Int) -> Bool {
    cal.isDate(charge.purchaseDate, inSameDayAs: model.today.plus(offset))
  }

  private var when: some View {
    let choice = Binding(
      get: { otherDate ? 2 : isDay(0) ? 0 : 1 },
      set: { value in
        otherDate = value == 2
        if value < 2 { charge.purchaseDate = model.today.plus(-value) }
      })
    return VStack(alignment: .leading, spacing: 8) {
      Text("When").font(.headline)
      let picker = Picker("When", selection: choice) {
        Text("Today").tag(0)
        Text("Yesterday").tag(1)
        Text("Other date").tag(2)
      }.labelsHidden()
      if type.isAccessibilitySize {
        picker.pickerStyle(.menu)
      } else {
        picker.pickerStyle(.segmented)
      }
      if otherDate {
        DatePicker(
          "Purchase date", selection: $charge.purchaseDate,
          in: min(model.periodStart, charge.purchaseDate)...max(model.limit, charge.purchaseDate),
          displayedComponents: .date)
      }
    }.onChange(of: charge.purchaseDate) { _, date in
      if charge.dueDate < date { charge.dueDate = date }
    }
  }

  private var showsStatus: Bool { charge.card.isCredit && (charge.source == nil || hold) }
  private var showsPlan: Bool { charge.match != nil || model.bookings.contains { $0.amount > 0 } }
  // The same test BankEntryPicker uses to decide whether it has anything to ask.
  private var showsBankEntry: Bool {
    charge.card == .checking && charge.source == nil
      && (model.feed.checkingLinked || charge.bankEntry != nil)
      && !model.bankEntryChoices(for: charge).isEmpty
  }
  private var hasMore: Bool { showsStatus || showsPlan || showsBankEntry || !model.isSolo }

  private var details: some View {
    VStack(alignment: .leading, spacing: 14) {
      BankEntryPicker(plan: model, charge: $charge, amount: $amount)
      if showsStatus {
        Toggle("Not final yet", isOn: $charge.pending).toggleStyle(.row)
        Text(
          hold
            ? "Turn this off once the bank shows the final amount. The purchase keeps the same split."
            : "For an amount that may still change, such as before a tip."
        ).font(.callout).foregroundStyle(Color.subtle)
          .fixedSize(horizontal: false, vertical: true)
      }
      if showsPlan {
        LabeledContent("Planned purchase") {
          NamePicker(
            "Planned purchase", selection: $charge.match,
            shows: charge.match == nil
              ? "Not planned"
              : model.bookings.first { $0.key == charge.match }?.name ?? "Keep original match"
          ) {
            Text("Not planned").tag(String?.none)
            if let key = current?.match {
              Text("Keep original match").tag(Optional(key))
            }
            ForEach(model.bookings.filter { $0.amount > 0 }, id: \.key) { booking in
              Text("\(booking.name) · \(booking.date.unbroken) · \(booking.amount.usd)").tag(
                Optional(booking.key))
            }
          }.labelsHidden()
        }
        Text("Picking one counts this instead of the planned amount.")
          .font(.callout).foregroundStyle(Color.subtle)
      }
      if !model.isSolo {
        DatePicker(
          "Shares due", selection: $charge.dueDate,
          in: charge.purchaseDate...max(model.limit, charge.purchaseDate),
          displayedComponents: .date)
      }
    }.folio()
  }

  private var allocation: some View {
    VStack(alignment: .leading, spacing: 10) {
      if !charge.items.isEmpty {
        Text("Split by receipt lines").font(.headline)
        Text(
          "Change the \(plural(charge.items.count, "receipt line")) from this purchase’s menu in Activity."
        ).font(.callout).foregroundStyle(Color.subtle)
        if hold && cents != charge.amount && cents > 0 {
          Text(
            "The \((cents - charge.amount).usd) adjustment will be divided in proportion to the items."
          )
        }
        Button("Remove itemization") { charge.items = [] }
      } else {
        DisclosureGroup(isExpanded: $splitting) {
          VStack(alignment: .leading, spacing: 10) {
            SplitChoice(
              members: model.members,
              split: Binding(get: { charge.defaultSplit }, set: { charge.overrideShare = $0 }))
            let rule = model.cardSplits[charge.card]
            if charge.overrideShare != nil || charge.cardShare != rule {
              Button("Use the card’s usual split") {
                charge.cardShare = rule
                charge.overrideShare = nil
              }
            }
          }.padding(.top, 8)
        } label: {
          LabeledContent("Split") {
            Text(charge.defaultSplit.title(model.members)).foregroundStyle(Color.inkAccent)
          }.font(.headline).frame(minHeight: 44)
        }
      }
      if cents > 0 {
        let amounts = draft.allocations
        Text(
          model.members.compactMap { member in
            amounts[member.id].map { "\(member.name) \($0.usd)" }
          }.joined(separator: " · ").tied
        ).font(.callout).monospacedDigit()
      }
    }.folio()
  }

  private var removal: some View {
    let name =
      charge.amount < 0
      ? (charge.reversalOf == nil ? "Remove credit" : "Undo refund") : "Delete purchase"
    return Button(role: .destructive) { removing = true } label: { Text(name).oneLine().tappable() }
      .confirmationDialog("\(name)?", isPresented: $removing, titleVisibility: .visible) {
        Button(name, role: .destructive) {
          guard current == original else { return }
          notice = "\(charge.name) removed."
          model.removeActivity(charge.id)
          dismiss()
        }
      } message: {
        Text(
          model.isSolo
            ? "Any planned amount it replaced comes back."
            : "All shares are removed. Any planned amount it replaced comes back.")
      }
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
          NamePicker(
            "In your bank as",
            selection: Binding(
              get: { choices.contains { $0.id == charge.bankEntry } ? charge.bankEntry ?? "" : "" },
              set: { id in
                charge.bankEntry = id
                if let row = choices.first(where: { $0.id == id }) { amount = raw(-row.amount) }
              }), shows: choices.first { $0.id == charge.bankEntry }?.title ?? "Not there yet"
          ) {
            Text("Not there yet").tag("")
            ForEach(choices) { row in
              Text("\(row.title) · \((-row.amount).usd) · \(row.date.unbroken)").tag(row.id)
            }
          }.labelsHidden()
        }
        Text("Choose the matching bank entry so this purchase counts once.")
          .font(.callout).foregroundStyle(Color.subtle)
      }
    }
  }
}
