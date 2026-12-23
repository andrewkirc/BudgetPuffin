// SPDX-License-Identifier: MPL-2.0
import SwiftUI

struct CardPaymentsEditor: View {
  @Binding var model: Plan
  @Environment(\.dismiss) private var dismiss
  @State private var card: Card
  @State private var amount = ""
  @State private var date = Date()
  @State private var debit = true
  @State private var opening = ""
  @State private var fixed = ""
  @State private var undo: CardPayment?
  @State private var message = ""

  private enum PayPlan: String, CaseIterable, Identifiable {
    case likely = "What’s likely due"
    case full = "The full balance"
    case fixed = "A fixed amount"
    case own = "I’ll add it to Schedules"
    var id: String { rawValue }
  }

  private var linked: Bool { model.feed.linkedCards.contains(card) }

  private var plan: Binding<PayPlan> {
    Binding(
      get: {
        if model.manualSchedules.contains(card) { return .own }
        return switch model.cardPayoffs?[card] {
        case .full: .full
        case .fixed: .fixed
        case nil: .likely
        }
      },
      set: { choice in
        if choice == .own { model.manualSchedules.insert(card) } else { model.manualSchedules.remove(card) }
        var saved = model.cardPayoffs ?? [:]
        switch choice {
        case .full: saved[card] = .full
        case .fixed:
          // Start from what was paid last time.
          let last = model.payments.filter { $0.card == card }.max { $0.date < $1.date }?.amount
          let cents = last ?? max(100, model.posted(card))
          saved[card] = .fixed(cents)
          fixed = raw(cents)
        case .likely, .own: saved[card] = nil
        }
        model.cardPayoffs = saved.isEmpty ? nil : saved
      })
  }

  private var nextPayment: CardForecast.Due? { model.likelyDues()[card] }

  private var explanation: String {
    switch plan.wrappedValue {
    case .likely:
      linked
        ? "The app works out your last statement, about \(CardForecast.statementDays) days before the payment day, less what you’ve paid. Newer purchases wait for the month after."
        : "This card isn’t connected, so the app plans for the full balance, including purchases that aren’t final."
    case .full: "Everything on the card today, including purchases that aren’t final."
    case .fixed: "The same amount every month until the card is paid off."
    case .own: "Add your own payment in Ledger → Schedules."
    }
  }

  // Opened from a payment row, it starts on that row's card.
  init(model: Binding<Plan>, card: Card? = nil) {
    _model = model
    _card = State(initialValue: card ?? .primary)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack {
        Text("Card payments").font(.editorial(26)).accessibilityAddTraits(.isHeader)
        Spacer()
        Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
      }.padding(20)
      PaperForm {
        Section {
          LabeledContent("Card") {
            NamePicker("Card", selection: $card, shows: model.shortCardName(card)) {
              ForEach(model.cards) { Text(model.shortCardName($0)).tag($0) }
            }.labelsHidden()
          }
          if !model.isDemo {
            HStack {
              CardNameButton(plan: $model, existing: card)
              Spacer()
              CardNameButton(plan: $model) { card = $0 }
            }.buttonStyle(.quiet)
          }
          LabeledContent("Posted balance", value: model.posted(card).usd)
          LabeledContent("Pending", value: model.pending(card).usd)
          if !linked {
            MoneyField("Balance before first purchase", text: $opening, allowsNegative: true)
            Button("Set opening balance") {
              guard let cents = parse(opening) else { return }
              model.manualOpening[card] = cents
              message = "Opening balance updated."
            }.disabled(
              parse(opening) == nil || parse(opening) == model.manualOpening[card, default: 0])
          }
        } footer: {
          Text(
            linked
              ? "Your bank sends this balance. Refresh after a payment posts."
              : "The opening amount is debt carried in before recorded activity. Payments lower debt without increasing your spending allowance."
          )
        }
        Section("Checking forecast") {
          Picker("Plan to pay", selection: plan) {
            ForEach(PayPlan.allCases) { Text($0.rawValue).tag($0) }
          }
          if plan.wrappedValue == .fixed {
            MoneyField("Each month", text: $fixed, allowsZero: false)
          }
          if plan.wrappedValue != .own {
            Stepper(
              "Pay on day \(model.paymentDay[card, default: 21])",
              value: Binding(
                get: { model.paymentDay[card, default: 21] },
                set: { model.paymentDay[card] = $0 }), in: 1...31)
            if let next = nextPayment {
              LabeledContent("Next payment", value: "\(next.amount.usd) on \(next.date.brief)")
            } else {
              LabeledContent("Next payment", value: "Nothing due yet")
            }
          }
          Text(explanation).font(.callout).fixedSize(horizontal: false, vertical: true)
        }
        if !linked {
          Section {
            MoneyField("Payment", text: $amount, allowsZero: false)
            DatePicker(
              "Paid", selection: $date, in: Limits.earliest...model.today,
              displayedComponents: .date)
            if !model.feed.checkingLinked {
              Toggle("Paid from checking", isOn: $debit)
            }
            Button("Record payment") {
              guard let cents = parse(amount), cents > 0 else { return }
              model.payments.append(
                CardPayment(
                  card: card, amount: cents, date: date,
                  fromChecking: debit && !model.feed.checkingLinked))
              amount = ""
              message = "Recorded \(cents.usd) on \(model.cardName(card))."
            }.disabled((parse(amount) ?? 0) <= 0)
          } header: {
            Text("Already paid")
          } footer: {
            Text(
              model.feed.checkingLinked
                ? "The bank supplies checking activity. No money moves."
                : "Checking payments on or after the opening date reduce checking once. No money moves."
            )
          }
        }
        if !message.isEmpty { Text(message).foregroundStyle(Color.inkAccent) }
        let history = model.payments.filter { $0.card == card }.sorted { $0.date > $1.date }
        if !history.isEmpty {
          Section("Payment history") {
            ForEach(history) { payment in
              HStack {
                VStack(alignment: .leading) {
                  Text(payment.date.formatted(date: .abbreviated, time: .omitted))
                  Text(payment.source ?? (payment.fromChecking ? "Checking" : "Other account"))
                    .font(.caption)
                }
                Spacer()
                Text(payment.amount.usd).monospacedDigit()
                if !linked && payment.source == nil
                  && !model.feed.records.values.contains(where: {
                    $0.status == .payment(payment.id)
                  })
                {
                  Button("Undo") { undo = payment }
                }
              }
            }
          }
        }
      }
    }.onAppear { resetDraft() }.onChange(of: card) { _, _ in resetDraft() }
      .onChange(of: fixed) { _, text in
        guard case .fixed = model.cardPayoffs?[card], let cents = parse(text), cents > 0 else { return }
        model.cardPayoffs?[card] = .fixed(cents)
      }
      .confirmationDialog(
        "Remove this payment?",
        isPresented: Binding(get: { undo != nil }, set: { if !$0 { undo = nil } }), presenting: undo
      ) { payment in
        Button("Remove \(payment.amount.usd)", role: .destructive) {
          model.payments.removeAll { $0.id == payment.id }
        }
      }
      #if os(macOS)
        .frame(width: 520, height: 625)
      #endif
  }

  private func resetDraft() {
    amount = ""
    message = ""
    date = model.today
    opening = raw(model.manualOpening[card, default: 0])
    if opening.isEmpty { opening = "0" }
    if case .fixed(let cents) = model.cardPayoffs?[card] { fixed = raw(cents) } else { fixed = "" }
  }
}

// Why a payment is held back today, and the way out when checking will never show it.
struct CardOnItsWay: View {
  @Binding var plan: Plan
  let id: UUID
  @Environment(\.dismiss) private var dismiss
  @Environment(\.change) private var change

  var body: some View {
    #if os(macOS)
      page.background(Color.paper).frame(width: 420)
    #else
      // Very large text needs more than the sheet's height.
      ScrollView { page }.scrollBounceBehavior(.basedOnSize)
    #endif
  }

  private var page: some View {
    VStack(alignment: .leading, spacing: 16) {
      if let payment = plan.payments.first(where: { $0.id == id }) {
        Text("On its way to \(plan.shortCardName(payment.card))").font(.editorial(26))
          .accessibilityAddTraits(.isHeader)
        Text(
          "The card got \(payment.amount.usd) on \(payment.date.brief). Your checking doesn’t show it leaving yet, so it’s kept out of what you can spend."
        ).fixedSize(horizontal: false, vertical: true)
        Text("It goes away once checking shows it, or after a week.")
          .foregroundStyle(Color.subtle).fixedSize(horizontal: false, vertical: true)
        Button("Paid from somewhere else") {
          change("This payment no longer counts against checking.") { plan.paidElsewhere(id) }
          dismiss()
        }.buttonStyle(.secondary)
        Text("Use this if the money came from an account that isn’t in this budget.")
          .font(.callout).foregroundStyle(Color.subtle).fixedSize(horizontal: false, vertical: true)
      }
      HStack {
        Spacer()
        Button("Done") { dismiss() }.buttonStyle(.primary).keyboardShortcut(.defaultAction)
      }
    }.padding(20).controlSize(.large)
  }
}

struct CardNameButton: View {
  @Binding var plan: Plan
  var existing: Card? = nil
  var saved: (Card) -> Void = { _ in }
  @State private var editing = false
  @State private var name = ""

  var body: some View {
    let title = existing == nil ? "Add card" : "Rename card"
    Button {
      name = existing.map(plan.cardName) ?? ""
      editing = true
    } label: {
      Text(title).tappable()
    }
    .disabled(existing == nil && plan.cards.count >= Plan.cardLimit)
    .sheet(isPresented: $editing) {
      VStack(alignment: .leading, spacing: 16) {
        Text(title).font(.editorial(26)).accessibilityAddTraits(.isHeader)
        TextField("Card name", text: $name).accessibilityLabel("Card name").textFieldStyle(.paper)
        Text("Choose a unique name up to 64 characters. “Checking” is reserved.")
          .font(.callout).foregroundStyle(Color.subtle)
        ButtonRow(.edges) {
          Button("Cancel") { editing = false }.keyboardShortcut(.cancelAction)
          Button("Save") {
            guard let id = plan.saveCard(existing, name: name) else { return }
            saved(id)
            editing = false
          }.disabled(!plan.canNameCard(name, replacing: existing))
            .buttonStyle(.primary).keyboardShortcut(.defaultAction)
        }
      }.padding(20).controlSize(.large).presentationBackground(Color.paper)
        #if os(macOS)
          .frame(width: 400)
        #else
          .presentationDetents([.medium, .large])
        #endif
    }
  }
}
