// SPDX-License-Identifier: MPL-2.0
import SwiftUI

struct PaymentReview: View {
  let plan: Plan
  @Binding var suggestions: [PaymentSuggestion]
  let manual: Bool
  let updating: Bool
  var savingsReports: [SavingsTransferReport] = []
  // Asked once, while setting up.
  var keep: Binding<String>? = nil
  let onBack: () -> Void
  let onConfirm: () -> Void

  @State private var editing: PaymentSuggestion?
  @Environment(\.dynamicTypeSize) private var type
  @ScaledMetric(relativeTo: .largeTitle) private var titleSize = 34.0
  @ScaledMetric(relativeTo: .title2) private var sectionSize = 23.0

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
    return "Select a payment to check its history, change the details or leave it out."
  }

  var body: some View {
    GeometryReader { geo in
      let wide = geo.size.width >= 760 && type <= .xxLarge
      let pin = geo.size.height >= 500 && !type.isAccessibilitySize
      let columns =
        wide
        ? AnyLayout(HStackLayout(alignment: .top, spacing: 28))
        : AnyLayout(VStackLayout(alignment: .leading, spacing: 22))
      ScrollView {
        VStack(alignment: .leading, spacing: 22) {
          header
          columns {
            VStack(alignment: .leading, spacing: 22) {
              group(.income, "Income", "Add income", "Enter each paycheck after taxes.")
              if wide { otherPayments }
            }
            VStack(alignment: .leading, spacing: 22) {
              group(
                .bill, "Checking bills", "Add a bill",
                "Include rent, utilities and other bills paid from checking.")
              if !wide { otherPayments }
              group(
                .reserve, "Planned purchases", "Plan a purchase",
                "Plan money for a purchase you haven’t made yet.")
            }
          }
          if let keep { keepQuestion(keep) }
          if !pin { confirmation(wide: false) }
        }
        .frame(maxWidth: wide ? 920 : 560).padding(wide ? 28 : 18)
        .frame(maxWidth: .infinity)
      }
      .safeAreaInset(edge: .bottom, spacing: 0) {
        if pin {
          confirmation(wide: wide)
            .frame(maxWidth: wide ? 920 : 560)
            .padding(.horizontal, wide ? 28 : 18).padding(.vertical, 14)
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
      }
    }
  }

  @ViewBuilder private var otherPayments: some View {
    group(
      .savings, "Savings", "Add savings", "Money you move from checking into savings.", notes: savingsReports.compactMap { $0.message(for: suggestions) })
    group(.payoff, "Card payments")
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
            .labelsHidden().textFieldStyle(.roundedBorder).monospacedDigit().frame(width: 110)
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
      }
      Text(
        updating ? "Review new payments" : manual ? "Plan your payments" : "Does this look right?"
      )
      .font(.editorial(titleSize)).foregroundStyle(Color.deep).accessibilityAddTraits(.isHeader)
      Text(introduction).foregroundStyle(Color.subtle).fixedSize(horizontal: false, vertical: true)
    }
  }

  @ViewBuilder
  private func group(
    _ kind: PaymentKind, _ title: String, _ add: String? = nil, _ hint: String = "",
    notes: [String] = []
  ) -> some View {
    let items = suggestions.filter { $0.kind == kind }.sorted { $0.date < $1.date }
    if !items.isEmpty || add != nil {
      VStack(alignment: .leading, spacing: 10) {
        Text(title).font(.editorial(sectionSize)).accessibilityAddTraits(.isHeader)
        VStack(alignment: .leading, spacing: 0) {
          ForEach(items) { item in
            if item.id != items.first?.id { Divider().padding(.vertical, 10) }
            row(item)
          }
          if !items.isEmpty && !notes.isEmpty { Divider().padding(.top, 10) }
          ForEach(Array(notes.enumerated()), id: \.offset) { index, note in
            Text(note).font(.callout).foregroundStyle(Color.subtle)
              .fixedSize(horizontal: false, vertical: true)
              .padding(.top, items.isEmpty && index == 0 ? 0 : 10)
          }
          if let add {
            if items.isEmpty && notes.isEmpty {
              Text(hint).font(.callout).foregroundStyle(Color.subtle)
            } else {
              Divider().padding(.top, 10)
            }
            Button {
              editing = PaymentSuggestion(
                kind: kind, name: "", amount: 0, date: plan.today,
                frequency: kind == .income ? .biweekly : kind == .reserve ? .once : .monthly)
            } label: {
              Label(add, systemImage: "plus").font(.body.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }.buttonStyle(.plain).foregroundStyle(Color.inkAccent).padding(.bottom, -8)
          }
        }.folio()
      }
    }
  }

  private func row(_ item: PaymentSuggestion) -> some View {
    let income = item.kind == .income
    let excluded = !item.included && !item.uncertain
    let stack =
      type >= .xxLarge
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
      : AnyLayout(HStackLayout(spacing: 10))
    return Button {
      editing = item
    } label: {
      HStack(spacing: 10) {
        if !type.isAccessibilitySize {
          Image(
            systemName: item.uncertain
              ? "questionmark" : excluded ? "minus" : item.kind.reviewSymbol
          )
          .font(.callout.weight(.semibold))
          .foregroundStyle(item.uncertain ? Color.coral : excluded ? Color.subtle : Color.inkAccent)
          .frame(width: 34, height: 34)
          .background(
            item.uncertain ? Color.coral.opacity(0.1) : income ? Color.tide : Color.rail,
            in: Circle()
          )
          .accessibilityHidden(true)
        }
        stack {
          VStack(alignment: .leading, spacing: 4) {
            Text(item.name).fontWeight(.medium).strikethrough(excluded)
            if let id = item.incomeAccount ?? item.account,
              let account = plan.feed.accounts.first(where: { $0.id == id }),
              (income && plan.feed.checkingIDs.count > 1) || item.kind == .savings
            {
              Text(account.name).font(.subheadline).foregroundStyle(Color.subtle)
            }
            if item.kind == .bill, item.account == nil, let note = item.note {
              Text(note).font(.callout).foregroundStyle(Color.subtle)
            }
            Text(item.reviewDetail(in: plan)).font(.subheadline)
              .foregroundStyle(item.uncertain ? Color.coral : Color.subtle)
          }.frame(maxWidth: .infinity, alignment: .leading)
          Text(item.amount.usd).monospacedDigit().fontWeight(.semibold).strikethrough(excluded)
            .foregroundStyle(
              income && !excluded && !item.uncertain ? Color.inkAccent : Color.primary
            )
            .layoutPriority(1)
        }
        Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Color.subtle)
          .accessibilityHidden(true)
      }.multilineTextAlignment(.leading).frame(minHeight: 44).contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityHint("Review payment details")
  }

  private var note: String {
    if !ready { return "Add or confirm income to continue." }
    if suggestions.contains(where: { $0.kind == .income && $0.uncertain }) {
      return "Unconfirmed income will be left out."
    }
    if suggestions.contains(where: { $0.kind == .payoff && $0.included }) {
      return "Check the card payment dates. Payoffs come out of checking only once."
    }
    return updating ? "Your existing payments stay in place." : "You can edit these payments later."
  }

  private func confirmation(wide: Bool) -> some View {
    let layout = wide ? AnyLayout(HStackLayout(spacing: 24)) : AnyLayout(VStackLayout(spacing: 10))
    return layout {
      Text(note).font(.callout).foregroundStyle(Color.subtle)
        .frame(maxWidth: .infinity, alignment: wide ? .leading : .center)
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
          .fontWeight(.semibold).frame(maxWidth: wide ? nil : .infinity)
      }.buttonStyle(.borderedProminent).controlSize(.large)
        .keyboardShortcut(.defaultAction).disabled(!ready || keepProblem)
    }
  }
}

extension PaymentKind {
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

  fileprivate func reviewDetail(in plan: Plan) -> String {
    if uncertain {
      if kind == .income { return "Confirm pay dates" }
      return kind == .savings && note != nil ? "Possible transfer · Check details" : "Check amount and date"
    }
    if !included { return "Excluded · Review to restore" }
    if linkedPayoff { return "Due \(paymentDate(in: plan).brief)" }
    let first =
      cal.isDate(date, equalTo: plan.today, toGranularity: .year)
      ? date.brief : date.formatted(date: .abbreviated, time: .omitted)
    let basis = variable ? "Average · " : ""
    let flag =
      account != nil && kind != .savings ? " · May be a transfer" : ""
    return "\(basis)\(frequency.rawValue) · \(first)\(flag)"
  }

  fileprivate func paymentDate(in plan: Plan) -> Date {
    guard let card, linkedPayoff else { return date }
    var draft = plan
    draft.paymentDay[card] = cal.component(.day, from: date)
    return draft.nextPayment(for: card)
  }
}

private struct PaymentEditor: View {
  let plan: Plan
  let original: PaymentSuggestion
  let isNew: Bool
  let save: (PaymentSuggestion) -> Void
  @Environment(\.dismiss) private var dismiss
  @Environment(\.dynamicTypeSize) private var type
  @State private var draft: PaymentSuggestion
  @State private var amount: String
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
    _draft = State(initialValue: draft)
    _amount = State(initialValue: raw(original.amount))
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
    case .income: isNew ? "Add income" : draft.uncertain ? "Confirm pay dates" : "Edit income"
    case .bill: isNew ? "Add a bill" : "Edit bill"
    case .savings: isNew ? "Add savings" : "Edit savings"
    case .reserve: isNew ? "Plan a purchase" : "Edit purchase"
    case .payoff: "Review card payoff"
    }
  }

  private var action: String {
    if isNew { return "Add to plan" }
    if draft.uncertain && draft.kind == .income { return "Confirm income" }
    return !draft.included || draft.uncertain ? "Include in plan" : "Save changes"
  }

  private var name: String { draft.name.trimmingCharacters(in: .whitespacesAndNewlines) }
  private var cents: Int? {
    if draft.linkedPayoff { return original.amount }
    let separator = Locale.current.decimalSeparator ?? "."
    return parse(amount.replacingOccurrences(of: separator, with: "."))
  }

  var body: some View {
    VStack(spacing: 0) {
      Form {
        Section {
          if draft.linkedPayoff {
            LabeledContent(draft.name, value: draft.amount.usd).monospacedDigit()
            cardDay
            LabeledContent("Next payment", value: draft.paymentDate(in: plan).brief)
          } else {
            fields
          }
        } header: {
          Text(title).font(.system(.title2, design: .serif, weight: .medium)).textCase(nil)
            .foregroundStyle(Color.deep).accessibilityAddTraits(.isHeader)
        } footer: {
          if draft.linkedPayoff {
            Text(
              "Your card balance sets the amount. Choose the day it leaves checking. You don’t need to add a separate bill."
            )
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
            Button("Leave out of my plan", role: .destructive) {
              var excluded = original
              excluded.included = false
              excluded.uncertain = false
              excluded.reviewedTransfer = excluded.account != nil
              save(excluded)
            }
          }
        }
        if !draft.history.isEmpty { history }
        if type.isAccessibilitySize {
          Section { saveButton }
          Section { cancelButton }
        }
      }.formStyle(.grouped).scrollDismissesKeyboard(.interactively)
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
        .focused($focus, equals: .name).submitLabel(.next).onSubmit { focus = .amount }
    }
    let label = draft.kind == .income ? "Take-home pay ($)" : "Amount ($)"
    LabeledContent(label) {
      TextField(label, text: $amount, prompt: Text("0.00"))
        .labelsHidden().multilineTextAlignment(.trailing)
        .focused($focus, equals: .amount).monospacedDigit()
        #if os(iOS)
          .keyboardType(.decimalPad)
        #endif
        .submitLabel(.done).onSubmit { focus = nil }
    }
    if !amount.isEmpty && (cents ?? 0) <= 0 {
      Text("Enter a positive amount with up to two decimal places.").font(.callout)
        .foregroundStyle(Color.coral)
    }
    DatePicker(
      draft.kind == .income
        ? "Next payday" : draft.frequency == .once ? "Date" : "When is it next due?",
      selection: $draft.date, in: min(earliestDate, draft.date)...plan.limit,
      displayedComponents: .date)
    Picker("Repeat", selection: $draft.frequency) {
      ForEach(Frequency.allCases, id: \.self) { Text($0.rawValue).tag($0) }
    }.pickerStyle(.menu)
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
    }.pickerStyle(.menu)
  }

  private var history: some View {
    Section(draft.linkedPayoff ? "Earlier card payments" : "Recent activity") {
      ForEach(draft.history.sorted { $0.date > $1.date }) { transaction in
        LabeledContent {
          Text(transaction.amount.usd).monospacedDigit()
        } label: {
          Text(transaction.name)
          Text(transaction.date.formatted(date: .abbreviated, time: .omitted))
          if let account = plan.feed.accounts.first(where: { $0.id == transaction.account }) {
            Text(account.name)
          }
          if transaction.pending { Text("Pending") }
        }
      }
    }
  }

  private var cancelButton: some View {
    Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
  }

  private var saveButton: some View {
    Button(action) {
      guard let cents, cents > 0, !name.isEmpty else { return }
      draft.name = name
      if cents != original.amount { draft.variable = false }
      draft.amount = cents
      draft.date = cal.startOfDay(for: draft.date)
      draft.included = true
      draft.uncertain = false
      draft.reviewedTransfer = draft.account != nil
      save(draft)
    }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
      .disabled(name.isEmpty || (cents ?? 0) <= 0)
  }
}
