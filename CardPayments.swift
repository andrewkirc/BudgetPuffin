// SPDX-License-Identifier: MPL-2.0
import SwiftUI

struct CardPaymentsEditor: View {
  @Binding var model: Plan
  @Environment(\.dismiss) private var dismiss
  @State private var card = Card.chase
  @State private var amount = ""
  @State private var date = Date()
  @State private var debit = true
  @State private var opening = ""
  @State private var undo: CardPayment?
  @State private var message = ""

  private var linked: Bool { model.feed.linkedCards.contains(card) }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack {
        Text("Card payments").font(.editorial(26))
        Spacer()
        Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
      }.padding(20)
      Form {
        Section {
          Picker("Card", selection: $card) {
            ForEach(Card.allCases) { Text($0.rawValue).tag($0) }
          }
          LabeledContent("Posted balance", value: model.posted(card).usd)
          LabeledContent("Pending", value: model.pending(card).usd)
          if !linked {
            TextField("Balance before first purchase ($)", text: $opening)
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
              ? "SimpleFIN provides this balance. Refresh after a payment posts."
              : "The opening amount is debt carried in before recorded activity. Payments lower debt without increasing your spending allowance."
          )
        }
        Section("Checking forecast") {
          Toggle(
            "Estimate the full payment",
            isOn: Binding(
              get: { !model.manualSchedules.contains(card) },
              set: { enabled in
                if enabled {
                  model.manualSchedules.remove(card)
                } else {
                  model.manualSchedules.insert(card)
                }
              }))
          if !model.manualSchedules.contains(card) {
            Stepper(
              "Pay on day \(model.paymentDay[card, default: 21])",
              value: Binding(
                get: { model.paymentDay[card, default: 21] },
                set: { model.paymentDay[card] = $0 }), in: 1...31)
            LabeledContent("Next payment", value: model.nextPayment(for: card).brief)
            Text(
              "Includes current holds. Turn this off if you schedule the statement amount as a checking bill."
            ).font(.callout)
          } else {
            Text("Add your own payment in Cash flow → Schedules.").font(.callout)
          }
        }
        if !linked {
          Section {
            TextField("Payment ($)", text: $amount)
            DatePicker("Paid", selection: $date, in: ...model.today, displayedComponents: .date)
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
              message = "Recorded \(cents.usd) on \(card.rawValue)."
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
      }.formStyle(.grouped)
    }.onAppear { resetDraft() }.onChange(of: card) { _, _ in resetDraft() }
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
  }
}
