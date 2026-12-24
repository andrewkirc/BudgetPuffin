// SPDX-License-Identifier: MPL-2.0
import SwiftUI

struct PaymentReview: View {
  let plan: Plan
  @Binding var suggestions: [PaymentSuggestion]
  let manual: Bool
  let updating: Bool
  var savingsReports: [SavingsTransferReport] = []
  // Pay lands in this account, but it isn't used for checking.
  var missedPay: BankAccount? = nil
  var useForPay: (BankAccount) -> Void = { _ in }
  // Asked once, while setting up.
  var keep: Binding<String>? = nil
  let onBack: () -> Void
  let onConfirm: () -> Void

  @State private var editing: PaymentSuggestion?
  @State private var showPayoffs = false
  @Environment(\.dynamicTypeSize) private var type
  @ScaledMetric(relativeTo: .largeTitle) private var titleSize = 34.0
  @ScaledMetric(relativeTo: .title2) private var sectionSize = 23.0
  @ScaledMetric private var keepWidth = 110

  private var keepProblem: Bool {
    guard let text = keep?.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines),
      !text.isEmpty
    else { return false }
    return (parse(text) ?? -1) < 0
  }

  private var ready: Bool {
    updating
      || suggestions.contains {
        $0.kind == .income && $0.included && !$0.uncertain && $0.amount > 0
      }
  }

  private var introduction: String {
    if manual { return "Add your take-home pay, then your bills." }
    if suggestions.isEmpty {
      return "We didn’t find \(updating ? "new" : "recurring") payments. You can add any we missed."
    }
    return "Select a payment to change it, leave it out or see where it came from."
  }

  // Found, but not sure enough to count.
  private var waiting: [PaymentSuggestion] {
    suggestions.filter { $0.uncertain && !$0.included }
      .sorted { ($0.kind.order, $0.date) < ($1.kind.order, $1.date) }
  }

  var body: some View {
    GeometryReader { geo in
      let split = FoldSplit(from: 22, to: geo.size.width - 22, fold: geo.fold)
      let wide = split != nil || (geo.size.width >= 760 && type <= .xxLarge)
      let gutter: CGFloat = split != nil ? 22 : wide ? 28 : 18
      // Above a keyboard, a pinned button could cover the amount you're typing.
      let pin = geo.size.height >= 540 && !type.isAccessibilitySize
      let columns =
        wide
        ? AnyLayout(HStackLayout(alignment: .top, spacing: 28))
        : AnyLayout(VStackLayout(alignment: .leading, spacing: 22))
      FoldStack(gutter: gutter, column: wide ? 920 : 560, centered: false) {
        VStack(alignment: .leading, spacing: 22) {
          VStack(alignment: .leading, spacing: 22) {
            header
            if let missedPay { payElsewhere(missedPay) }
            if !waiting.isEmpty { waitingList }
          }.part(.first)
          columns {
            VStack(alignment: .leading, spacing: 22) {
              group(.income, "Income", "Add income", "Enter each paycheck after taxes.")
              if wide {
                otherPayments
                if let keep, keepFillsColumn { keepQuestion(keep) }
              }
            }.accessibilityElement(children: .contain).part(.first)
            VStack(alignment: .leading, spacing: 22) {
              group(
                .bill, "Checking bills", "Add a bill",
                "Include rent, utilities and other bills paid from checking.")
              if !wide { otherPayments }
              group(
                .reserve, "Planned purchases", "Plan a purchase",
                "Plan money for a purchase you haven’t made yet.")
            }.accessibilityElement(children: .contain).part(.rest)
          }
          if let keep, !wide || !keepFillsColumn { keepQuestion(keep).part(.rest) }
          if !pin { confirmation(wide: false).part(.rest) }
        }
      }
      .environment(\.foldSplit, split).environment(\.windowFold, geo.windowFold)
      .safeAreaInset(edge: .bottom, spacing: 0) {
        if pin {
          confirmation(wide: wide, split: split)
            .frame(maxWidth: wide ? 920 : 560)
            .padding(.horizontal, gutter).padding(.vertical, 14)
            .frame(maxWidth: .infinity)
            .background(Color.paper).overlay(alignment: .top) { Divider() }
        }
      }
    }
    .background(Color.paper.ignoresSafeArea()).tint(Color.inkAccent)
    #if os(macOS)
      .frame(idealWidth: updating ? 860 : nil, idealHeight: updating ? 640 : nil)
    #endif
    .sheet(item: $editing) { item in
      PaymentEditor(
        plan: plan, original: item, isNew: !suggestions.contains { $0.id == item.id }
      ) { payment in
        if let index = suggestions.firstIndex(where: { $0.id == payment.id }) {
          suggestions[index] = payment
        } else {
          suggestions.append(payment)
        }
        editing = nil
      }.foldSheet()
    }
  }

  @ViewBuilder private var otherPayments: some View {
    group(
      .savings, "Savings", "Add savings",
      savingsReports.isEmpty
        ? "Money you move from checking into savings."
        : "We didn’t find regular transfers to savings. Add one if you move money there.",
      note: stoppedTransfers)
    payoffs
  }

  // Worth saying, because the person may still make them. Other findings either show up in
  // the lists above or leave nothing to decide.
  private var stoppedTransfers: String? {
    let names = savingsReports.filter {
      $0.outcome == .stopped && $0.message(for: suggestions) != nil
    }.map(\.name)
    guard !names.isEmpty else { return nil }
    return "Transfers to \(names.formatted(.list(type: .and))) seem to have stopped, so we left them out."
  }

  private func payElsewhere(_ account: BankAccount) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Label("Your pay lands in \(account.label)", systemImage: "arrow.down.left.circle")
        .font(.headline).foregroundStyle(Color.inkAccent)
      Text("It isn’t used as checking, so that pay and its bills are missing here.")
        .font(.callout).foregroundStyle(Color.subtle)
      Button("Use it as checking") { useForPay(account) }.buttonStyle(.primary)
        .controlSize(.large)
    }.fixedSize(horizontal: false, vertical: true).folio()
  }

  private var waitingList: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("Not included yet").font(.editorial(sectionSize)).accessibilityAddTraits(.isHeader)
      Text(
        waiting.count == 1
          ? "We weren’t sure about this one. It doesn’t count until you include it."
          : "We weren’t sure about these. They don’t count until you include them."
      ).font(.callout).foregroundStyle(Color.subtle).fixedSize(horizontal: false, vertical: true)
      VStack(alignment: .leading, spacing: 0) {
        ForEach(waiting) { item in
          if item.id != waiting.first?.id { Divider().padding(.vertical, 12) }
          VStack(alignment: .leading, spacing: 10) {
            row(item)
            ButtonRow {
              Button { settle(item, included: true) } label: {
                choice(item.twin == nil ? "Include" : "Use bank version")
              }.accessibilityLabel(
                item.twin.map { "Use the bank version of \($0.name)" } ?? "Include \(item.name)")
              Button { settle(item, included: false) } label: {
                choice(item.twin == nil ? "Leave out" : "Keep mine")
              }.accessibilityLabel(
                item.twin.map { "Keep \($0.name) as I planned it" } ?? "Leave out \(item.name)")
            }.buttonStyle(.secondary).padding(.leading, type.isAccessibilitySize ? 0 : 44)
          }
        }
      }.folio()
    }
  }

  private func choice(_ title: String) -> some View {
    #if os(iOS)
      Text(title).frame(minHeight: 30)
    #else
      Text(title)
    #endif
  }

  private func settle(_ item: PaymentSuggestion, included: Bool) {
    if included && item.needsDates {
      editing = item
      return
    }
    guard let index = suggestions.firstIndex(where: { $0.id == item.id }) else { return }
    suggestions[index] = item.following(included)
    suggestions[index].included = included
    suggestions[index].uncertain = false
    suggestions[index].reviewedTransfer = item.account != nil
  }

  // Card payments follow each card's balance. One total is enough, unless a date is missing or
  // a card is paid a set amount instead.
  @ViewBuilder private var payoffs: some View {
    let items = settled(.payoff)
    let dues = plan.likelyDues(for: items)
    let folded = items.filter { $0.included && !$0.uncertain && $0.balance == nil }
    let open = items.filter { !$0.included || $0.uncertain || $0.balance != nil }
    if !items.isEmpty {
      VStack(alignment: .leading, spacing: 10) {
        Text("Card payments").font(.editorial(sectionSize)).accessibilityAddTraits(.isHeader)
        VStack(alignment: .leading, spacing: 0) {
          ForEach(folded.count > 2 ? open : items) { item in
            if item.id != (folded.count > 2 ? open : items).first?.id {
              Divider().padding(.vertical, 10)
            }
            row(item, due: dues[item.id])
          }
          if folded.count > 2 {
            if !open.isEmpty { Divider().padding(.vertical, 10) }
            payoffTotal(folded, dues)
            if showPayoffs {
              ForEach(folded) { item in
                Divider().padding(.vertical, 10)
                row(item, due: dues[item.id])
              }
            }
          }
        }.folio()
      }
    }
  }

  private func payoffTotal(_ items: [PaymentSuggestion], _ dues: [UUID: CardForecast.Due])
    -> some View
  {
    let next = items.map { dues[$0.id]?.date ?? $0.paymentDate(in: plan) }.min()
    return Button {
      showPayoffs.toggle()
    } label: {
      line(
        symbol: PaymentKind.payoff.reviewSymbol, name: "\(items.count) card payments",
        detail: next.map { "Paid from checking · Next \($0.brief)" } ?? "Paid from checking",
        amount: items.reduce(0) { $0 + (dues[$1.id]?.amount ?? $1.amount) }
      ) {
        Image(systemName: "chevron.down").rotationEffect(.degrees(showPayoffs ? 180 : 0))
      }
    }.buttonStyle(.plain).accessibilityValue(showPayoffs ? "Expanded" : "Collapsed")
      .accessibilityHint("Shows each card.")
  }

  // With two columns, bills and purchases often run on well past the other side.
  private var keepFillsColumn: Bool {
    func rows(_ kinds: PaymentKind...) -> Int { kinds.reduce(0) { $0 + settled($1).count } }
    return rows(.bill, .reserve) >= rows(.income, .savings, .payoff) + 3
  }

  private func settled(_ kind: PaymentKind) -> [PaymentSuggestion] {
    suggestions.filter { $0.kind == kind && ($0.included || !$0.uncertain) }
      .sorted { $0.date < $1.date }
  }

  private func keepQuestion(_ text: Binding<String>) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("How much do you always want to keep in checking?").font(.headline)
        .fixedSize(horizontal: false, vertical: true)
      Text("Optional. Today’s amount stays low enough to leave this much after bills.")
        .font(.callout).foregroundStyle(Color.subtle).fixedSize(horizontal: false, vertical: true)
      Wrap {
        ForEach([0, 10_000, 50_000], id: \.self) { cents in
          Chip(title: cents.wholeUSD, selected: !keepProblem && (parse(text.wrappedValue) ?? 0) == cents) {
            text.wrappedValue = String(cents / 100)
          }
        }
        HStack(spacing: 3) {
          Text("$").foregroundStyle(Color.subtle).accessibilityHidden(true)
          TextField("Amount to keep in checking", text: text, prompt: Text("0"))
            .accessibilityLabel("Amount to keep in checking")
            .labelsHidden().textFieldStyle(.paper).monospacedDigit().frame(width: keepWidth)
            #if os(iOS)
              .keyboardType(.decimalPad)
            #endif
        }.frame(minHeight: 44)
      }
      if keepProblem {
        Label("Enter zero or a positive amount.", systemImage: "exclamationmark.circle")
          .font(.callout).foregroundStyle(Color.coral)
      }
    }.folio()
  }

  private var header: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Button(action: onBack) {
          Label("Back", systemImage: "chevron.left")
            .frame(minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(Color.inkAccent).keyboardShortcut(.cancelAction)
        Spacer()
        Coast(portrait: true).frame(width: 58, height: 48)
      }.clearsWindowButtons()
      Text(
        updating ? "Review new payments" : manual ? "Plan your payments" : "Does this look right?"
      )
      .font(.editorial(titleSize)).foregroundStyle(Color.deep).accessibilityAddTraits(.isHeader)
      Text(introduction).foregroundStyle(Color.subtle).fixedSize(horizontal: false, vertical: true)
    }
  }

  private func group(
    _ kind: PaymentKind, _ title: String, _ add: String, _ hint: String, note: String? = nil
  ) -> some View {
    let items = settled(kind)
    return VStack(alignment: .leading, spacing: 10) {
      Text(title).font(.editorial(sectionSize)).accessibilityAddTraits(.isHeader)
      VStack(alignment: .leading, spacing: 0) {
        ForEach(items) { item in
          if item.id != items.first?.id { Divider().padding(.vertical, 10) }
          row(item)
        }
        if items.isEmpty || note != nil {
          if !items.isEmpty { Divider().padding(.vertical, 10) }
          Text(note ?? hint).font(.callout).foregroundStyle(Color.subtle)
            .fixedSize(horizontal: false, vertical: true)
        }
        Divider().padding(.top, 10)
        Button {
          editing = PaymentSuggestion(
            kind: kind, name: "", amount: 0, date: plan.today,
            frequency: kind == .income ? .biweekly : kind == .reserve ? .once : .monthly)
        } label: {
          Label(add, systemImage: "plus").font(.body.weight(.semibold)).oneLine()
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(Color.inkAccent).padding(.bottom, -8)
      }.folio()
    }
  }

  // `due` is what a card will likely ask for. That can be less than all of what's owed.
  private func row(_ item: PaymentSuggestion, due: CardForecast.Due? = nil) -> some View {
    let income = item.kind == .income
    let excluded = !item.included && !item.uncertain
    let waiting = !item.included && item.uncertain
    let id = item.incomeAccount ?? item.account
    let account = plan.feed.accounts.first { $0.id == id }
    let named = (income && plan.feed.checkingIDs.count > 1) || item.kind == .savings
    return Button {
      editing = item
    } label: {
      line(
        symbol: waiting ? "questionmark" : excluded ? "minus" : item.kind.reviewSymbol,
        name: item.name, detail: item.reviewDetail(in: plan, due: due?.date),
        account: named ? account?.label : nil,
        // Say why it waits, what a bill was matched to, or why a card isn't paid in full.
        note: waiting
          || (!excluded
            && (item.balance != nil || item.follows || (item.kind == .bill && item.account == nil)))
          ? item.note : due.flatMap { item.statementNote($0) },
        amount: due?.amount ?? item.amount, highlighted: income && item.included, excluded: excluded
      ) {
        Image(systemName: "chevron.right")
      }
    }.buttonStyle(.plain).accessibilityHint("Shows details and earlier payments.")
  }

  private func line<Mark: View>(
    symbol: String, name: String, detail: String, account: String? = nil, note: String? = nil,
    amount: Int, highlighted: Bool = false, excluded: Bool = false,
    @ViewBuilder mark: () -> Mark
  ) -> some View {
    let stack =
      type >= .xxLarge
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
      : AnyLayout(HStackLayout(spacing: 10))
    return HStack(spacing: 10) {
      if !type.isAccessibilitySize {
        Image(systemName: symbol).font(.callout.weight(.semibold))
          .foregroundStyle(excluded ? Color.subtle : Color.inkAccent)
          .frame(width: 34, height: 34)
          .background(highlighted ? Color.tide : Color.rail, in: Circle())
          .accessibilityHidden(true)
      }
      stack {
        VStack(alignment: .leading, spacing: 3) {
          Text(name.tied).fontWeight(.medium).strikethrough(excluded)
          if let account { Text(account).font(.subheadline).foregroundStyle(Color.subtle) }
          Text(detail.tied).font(.subheadline).foregroundStyle(Color.subtle)
          if let note { Text(note).font(.subheadline).foregroundStyle(Color.subtle) }
        }.frame(maxWidth: .infinity, alignment: .leading)
        Text(amount.usd).monospacedDigit().fontWeight(.semibold).strikethrough(excluded)
          .foregroundStyle(highlighted ? Color.inkAccent : Color.primary).layoutPriority(1)
      }
      mark().font(.caption.bold()).foregroundStyle(Color.subtle).accessibilityHidden(true)
    }.multilineTextAlignment(.leading).frame(minHeight: 44).contentShape(Rectangle())
  }

  private var note: String {
    if !ready { return "Add or include income to continue." }
    if !waiting.isEmpty {
      return "\(plural(waiting.count, "item")) at the top \(waiting.count == 1 ? "isn’t" : "aren’t") included."
    }
    return updating ? "Your existing payments stay in place." : "You can edit these payments later."
  }

  // Each half of a folding screen gets one: the note, then the button.
  private func confirmation(wide: Bool, split: FoldSplit? = nil) -> some View {
    let layout =
      wide ? AnyLayout(HStackLayout(spacing: split?.gap ?? 24)) : AnyLayout(VStackLayout(spacing: 10))
    return layout {
      Text(note).font(.callout).foregroundStyle(Color.subtle)
        .frame(maxWidth: split == nil ? .infinity : nil, alignment: wide ? .leading : .center)
        .frame(width: split?.main, alignment: .leading)
        .multilineTextAlignment(wide ? .leading : .center)
      Button {
        // A suggestion can arrive preselected. Only the editor can confirm uncertain income.
        for index in suggestions.indices
        where suggestions[index].kind == .income && suggestions[index].uncertain {
          suggestions[index].included = false
        }
        onConfirm()
      } label: {
        Text(updating ? "Confirm changes" : "Confirm and see my plan")
          .fontWeight(.semibold).frame(maxWidth: wide && split == nil ? nil : .infinity)
      }.buttonStyle(.primary).controlSize(.large)
        .keyboardShortcut(.defaultAction).disabled(!ready || keepProblem)
    }
  }
}

extension PaymentKind {
  fileprivate var order: Int { Self.allCases.firstIndex(of: self) ?? 0 }

  fileprivate var reviewSymbol: String {
    switch self {
    case .income: "arrow.down.left"
    case .bill: "calendar"
    case .savings: "banknote"
    case .reserve: "bag"
    case .payoff: "creditcard"
    }
  }
}

extension PaymentSuggestion {
  fileprivate var linkedPayoff: Bool { kind == .payoff && card != nil }

  // Says why a card's next payment is less than its balance.
  fileprivate func statementNote(_ due: CardForecast.Due) -> String? {
    due.amount < amount ? "Your last statement. You owe \(amount.usd) in all." : nil
  }

  fileprivate func reviewDetail(in plan: Plan, due: Date? = nil) -> String {
    if !included && !uncertain {
      return twin.map { "Kept your \($0.name)" } ?? "Left out"
    }
    if linkedPayoff {
      if uncertain { return "Pick the day it’s due" }
      let date = (due ?? paymentDate(in: plan)).brief
      return frequency == .monthly ? "Monthly · \(date)" : "Due \(date)"
    }
    let first =
      date < plan.today.plus(300) ? date.brief : date.formatted(date: .abbreviated, time: .omitted)
    let basis = variable ? "Average · " : ""
    let flag =
      account != nil && kind != .savings && !uncertain ? " · May be a transfer" : ""
    return "\(basis)\(frequency.rawValue) · \(first)\(flag)"
  }

  fileprivate func paymentDate(in plan: Plan) -> Date {
    guard let card, linkedPayoff else { return date }
    var draft = plan
    draft.paymentDay[card] = cal.component(.day, from: date)
    return draft.nextPayment(for: card)
  }
}

extension Plan {
  // A card left out of the plan keeps what the review says.
  fileprivate func likelyDues(for items: [PaymentSuggestion]) -> [UUID: CardForecast.Due] {
    let open = items.filter { $0.linkedPayoff && $0.included }
    guard !open.isEmpty else { return [:] }
    var draft = self
    for item in open {
      draft.manualSchedules.remove(item.card!)
      if let choice = item.cardChoice {
        draft.cardPayoffs = (draft.cardPayoffs ?? [:]).merging([item.card!: choice]) { $1 }
      }
    }
    // A day nobody picked isn't saved either.
    let days = open.filter { !$0.uncertain }.map { ($0.card!, cal.component(.day, from: $0.date)) }
    let dues = draft.likelyDues(on: Dictionary(days, uniquingKeysWith: { $1 }))
    return open.reduce(into: [:]) { $0[$1.id] = dues[$1.card!] }
  }

  // For the day being picked, even before it's included.
  fileprivate func likelyDue(for item: PaymentSuggestion) -> CardForecast.Due? {
    var item = item
    item.included = true
    item.uncertain = false
    return likelyDues(for: [item])[item.id]
  }
}

struct PaymentEditor: View {
  let plan: Plan
  let original: PaymentSuggestion
  let isNew: Bool
  let save: (PaymentSuggestion) -> Void
  @Environment(\.dismiss) private var dismiss
  @Environment(\.dynamicTypeSize) private var type
  @State private var draft: PaymentSuggestion
  @State private var amount: String
  // A card is paid in full, or by the same amount each month.
  @State private var paysSet: Bool
  // Nobody chose, and the last statement asks for less than what's owed.
  private let likely: Bool
  @FocusState private var focus: Field?
  private enum Field { case name, amount }

  init(
    plan: Plan, original: PaymentSuggestion, isNew: Bool,
    save: @escaping (PaymentSuggestion) -> Void
  ) {
    self.plan = plan
    self.original = original
    self.isNew = isNew
    self.save = save
    var draft = original
    if isNew && !plan.feed.checkingLinked && original.kind != .reserve { draft.countsEarlier = true }
    if !original.included { draft = draft.following(true) }
    _draft = State(initialValue: draft)
    let paysSet = original.balance != nil
    _paysSet = State(initialValue: paysSet)
    likely = !paysSet && plan.likelyDue(for: original).map { $0.amount < original.amount } == true
    // For a set amount, start from what was paid last time.
    let start =
      original.linkedPayoff && !paysSet
      ? original.history.max { $0.date < $1.date }.map { abs($0.amount) } : original.amount
    _amount = State(initialValue: start.map(raw) ?? "")
  }

  private var dateHelp: String {
    let next =
      draft.kind == .income
      ? "Pick your next payday." : "Pick the next date it comes out, even if that’s next month."
    return plan.feed.checkingLinked
      ? next : next + " Today counts only if it isn’t in your checking balance yet."
  }

  private var title: String {
    switch draft.kind {
    case .income:
      isNew ? "Add income" : draft.uncertain && draft.twin == nil ? "Confirm pay dates" : "Edit income"
    case .bill: isNew ? "Add a bill" : "Edit bill"
    case .savings: isNew ? "Add savings" : "Edit savings"
    case .reserve: isNew ? "Plan a purchase" : "Edit purchase"
    case .payoff: "Review card payment"
    }
  }

  private var action: String {
    if isNew { return "Add to plan" }
    if draft.follows && !original.included { return "Use bank version" }
    if draft.uncertain && draft.kind == .income { return "Confirm income" }
    return !draft.included || draft.uncertain ? "Include in plan" : "Save changes"
  }

  private var owed: Int { original.balance ?? original.amount }
  // What saving would do to a card, so the next payment shown is the one the forecast uses.
  private var chosen: PaymentSuggestion {
    guard draft.linkedPayoff, let cents,
      paysSet != (original.balance != nil) || (paysSet && cents != original.amount)
    else { return draft }
    return draft.paying(paysSet ? .fixed(cents) : .full)
  }
  private var due: CardForecast.Due? { plan.likelyDue(for: chosen) }

  private var name: String { draft.name.trimmingCharacters(in: .whitespacesAndNewlines) }
  private var cents: Int? {
    if draft.linkedPayoff && !paysSet { return owed }
    let separator = Locale.current.decimalSeparator ?? "."
    return parse(amount.replacingOccurrences(of: separator, with: "."))
  }

  var body: some View {
    VStack(spacing: 0) {
      PaperForm {
        Section {
          if draft.linkedPayoff {
            LabeledContent(
              draft.card.map { plan.cardName($0) } ?? draft.name, value: "\(owed.usd) owed"
            ).monospacedDigit()
            Picker("Pay", selection: $paysSet) {
              // The same words as in Card payments.
              Text(likely ? "What’s likely due" : "Full balance").tag(false)
              Text("Set amount").tag(true)
            }.pickerStyle(.menu).wholeChoice()
            if paysSet { amountField("Each month ($)") }
            cardDay
            LabeledContent(
              "Next payment",
              value: due.map { "\($0.amount.usd) on \($0.date.brief)" }
                ?? draft.paymentDate(in: plan).brief
            ).monospacedDigit()
          } else {
            fields
          }
        } header: {
          Text(title).font(.system(.title2, design: .serif, weight: .medium)).textCase(nil)
            .foregroundStyle(Color.deep).accessibilityAddTraits(.isHeader)
        } footer: {
          if draft.linkedPayoff {
            Text(
              (paysSet
                ? chosen.note ?? "This leaves checking until the card is paid off."
                : due.map { $0.amount < owed } == true
                  ? "The next payment is about what your last statement asks for. Newer purchases wait a month."
                  : "Your card balance sets the amount.")
                + " Choose the day it leaves checking. You don’t need to add a separate bill.")
          } else if let twin = draft.twin {
            Text(
              draft.follows
                ? "\(twin.name) in your plan gets this amount and these dates. It keeps its name and history."
                : "This counts on top of the \(twin.name) you already planned.")
          } else if draft.uncertain {
            Text(
              draft.kind == .income
                ? [draft.note, "Check your take-home pay, first payday and repeat schedule before including this income."]
                  .compactMap { $0 }.joined(separator: " ")
                : [
                  "We couldn’t verify this payment.", draft.note,
                  draft.kind == .savings
                    ? "Check the amount, date and repeat before including it."
                    : "Check the amount and date before including it.",
                ].compactMap { $0 }.joined(separator: " "))
          } else if let note = draft.note {
            Text(note)
          } else if draft.variable {
            Text(
              "The suggested amount is based on the average of your recent payments. Edit it if you expect a different amount."
            )
          } else if draft.kind != .reserve {
            Text(dateHelp)
          }
        }
        if !isNew && (original.included || original.uncertain) {
          Section {
            Button(
              draft.twin == nil ? "Leave out of my plan" : "Keep mine as planned",
              role: draft.twin == nil ? .destructive : nil
            ) {
              var excluded = original.following(false)
              excluded.included = false
              excluded.uncertain = false
              excluded.reviewedTransfer = excluded.account != nil
              // Turning off "Same as my …" says it's a different payment.
              excluded.isAnother = !draft.follows
              save(excluded)
            }.oneLine()
          }
        }
        if !draft.history.isEmpty { history }
        if type.isAccessibilitySize {
          Section { saveButton }
          Section { cancelButton }
        }
      }.scrollDismissesKeyboard(.interactively)
      if !type.isAccessibilitySize {
        HStack {
          cancelButton
          Spacer()
          saveButton
        }.controlSize(.large).padding(16)
      }
    }
    .tint(Color.inkAccent)
    .onAppear { if isNew { focus = .name } }
    #if os(macOS)
      .frame(width: 510, height: 550)
    #endif
  }

  private var earliestDate: Date {
    plan.feed.checkingLinked || draft.kind == .reserve ? plan.today : plan.periodStart
  }

  @ViewBuilder private var fields: some View {
    LabeledContent("Name") {
      TextField("Name", text: $draft.name, prompt: Text("Required"))
        .labelsHidden().multilineTextAlignment(.trailing)
        .focused($focus, equals: .name)
        #if os(iOS)
          .submitLabel(.next).onSubmit { focus = .amount }
        #endif
    }
    #if os(iOS)
      // The whole row starts typing, not only the words.
      .contentShape(Rectangle()).onTapGesture { focus = .name }
    #endif
    if let twin = draft.twin {
      Toggle(
        "Same as my \(twin.name)",
        isOn: Binding(get: { draft.follows }, set: { draft = draft.following($0) }))
    }
    amountField(draft.kind == .income ? "Take-home pay ($)" : "Amount ($)")
    DatePicker(
      draft.kind == .income
        ? "Next payday" : draft.frequency == .once ? "Date" : "When is it next due?",
      selection: $draft.date, in: min(earliestDate, draft.date)...plan.limit,
      displayedComponents: .date)
    Picker("Repeat", selection: $draft.frequency) {
      ForEach(Frequency.allCases, id: \.self) { Text($0.rawValue).tag($0) }
    }.pickerStyle(.menu).wholeChoice()
    if draft.kind != .reserve {
      EarlierPayments(
        p: plan,
        rule: Rule(
          name: "", amount: 0, start: cal.startOfDay(for: draft.date),
          frequency: draft.frequency, until: plan.limit),
        income: draft.kind == .income, counts: $draft.countsEarlier)
    }
    if draft.frequency == .twice {
      // The second day follows from the first. Schedules can change it later.
      Text(
        CashSchedule(
          rule: Rule(name: "", amount: 0, start: draft.date, frequency: .twice)
        ).summary + "."
      ).font(.callout).foregroundStyle(Color.subtle)
    }
  }

  @ViewBuilder private func amountField(_ label: String) -> some View {
    LabeledContent(label) {
      TextField(label, text: $amount, prompt: Text("0.00"))
        .labelsHidden().multilineTextAlignment(.trailing)
        .focused($focus, equals: .amount).monospacedDigit()
        #if os(iOS)
          // On Mac, this would keep Return from reaching the default button.
          .keyboardType(.decimalPad).submitLabel(.done).onSubmit { focus = nil }
        #endif
    }
    if !amount.isEmpty && (cents ?? 0) <= 0 {
      Text("Enter a positive amount with up to two decimal places.").font(.callout)
        .foregroundStyle(Color.coral)
    }
  }

  private var cardDay: some View {
    // Keep the requested day even when the next month is short. Plan clamps the actual payment.
    let selection = Binding(
      get: { cal.component(.day, from: draft.date) },
      set: { day in
        if let date = cal.nextDate(
          after: plan.today.plus(-1), matching: DateComponents(day: day), matchingPolicy: .strict)
        {
          draft.date = date
        }
      })
    return Picker("Monthly due day", selection: selection) {
      ForEach(1...31, id: \.self) { Text(String($0)).tag($0) }
    }.pickerStyle(.menu).wholeChoice()
  }

  private var history: some View {
    Section(draft.linkedPayoff ? "Earlier card payments" : "Recent activity") {
      ForEach(draft.history.sorted { $0.date > $1.date }) { transaction in
        LabeledContent {
          Text(transaction.amount.usd).monospacedDigit()
        } label: {
          Text(transaction.title)
          Text(transaction.date.formatted(date: .abbreviated, time: .omitted))
          if let account = plan.feed.accounts.first(where: { $0.id == transaction.account }) {
            Text(account.label)
          }
          // The bank's own words, for checking against a statement.
          if transaction.title != transaction.name {
            Text(transaction.name).foregroundStyle(Color.subtle)
          }
          if transaction.pending { Text("Pending") }
        }
      }
    }
  }

  private var cancelButton: some View {
    Button { dismiss() } label: { Text("Cancel").tappable() }.keyboardShortcut(.cancelAction)
  }

  private var saveButton: some View {
    Button(action) {
      guard let cents, cents > 0, !name.isEmpty else { return }
      if draft.linkedPayoff {
        draft = chosen
      } else {
        draft.name = name
        if cents != original.amount { draft.variable = false }
        draft.amount = cents
      }
      draft.date = cal.startOfDay(for: draft.date)
      draft.included = true
      draft.uncertain = false
      draft.reviewedTransfer = draft.account != nil
      save(draft)
    }.buttonStyle(.primary).keyboardShortcut(.defaultAction)
      .disabled(name.isEmpty || (cents ?? 0) <= 0)
  }
}
