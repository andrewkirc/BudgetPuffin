// SPDX-License-Identifier: MPL-2.0
import SwiftUI

// Record a payment between you and one person. No money moves.
struct SettleForm: View {
  @Binding var plan: Plan
  @Binding var notice: String
  let ledgers: [Ledger]
  let person: TabPerson
  var scope: TabScope?
  var existing: Settlement?
  // The bank's entry for money they already sent you. It settles how much, how and when, so
  // the entry can't be left over to record again.
  var bankRow: BankTransaction?
  @State private var amount = ""
  @State private var date = Date()
  @State private var note = ""
  @State private var method = Settlement.Method.checking
  @State private var ready = false
  @State private var removing = false
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    let terms = SettleTerms(plan, ledgers, with: person, in: scope, editing: existing)
    let owed = terms.owed
    let paysYou = bankRow.map { $0.amount > 0 } ?? terms.paysYou
    let cents = parse(amount) ?? 0
    let signed = paysYou ? cents : -cents
    DraftSheet(
      title: existing != nil
        ? "Edit payment"
        : bankRow != nil ? "From \(person.name)" : "Settle up with \(person.name)",
      valid: cents > 0
    ) {
      save(signed, terms)
    } content: {
      Section {
        LabeledContent {
          Text(person.standing(owed)).fontWeight(.semibold).foregroundStyle(owed.tabColor)
        } label: {
          Text(terms.event ?? person.name)
        }
        MoneyField(
          paysYou ? "\(person.name) pays you" : "You pay \(person.name)", text: $amount,
          allowsZero: false
        ).disabled(bankRow != nil)
        if bankRow == nil && owed != 0 && (owed > 0) == paysYou {
          HStack(spacing: 10) {
            quick("Full", abs(owed), cents)
            quick("Half", (abs(owed) + 1) / 2, cents)
            Spacer()
          }
        }
      } footer: {
        if cents > 0 { Text(terms.result(signed)).font(.callout.weight(.medium)) }
      }
      Section {
        Picker(paysYou ? "Where it went" : "How you paid", selection: $method) {
          Text(paysYou ? "Into checking" : "From checking").tag(Settlement.Method.checking)
          Text("Cash").tag(Settlement.Method.cash)
          Text(paysYou ? "Already in my bank balance" : "Already out of my bank balance")
            .tag(Settlement.Method.bank)
          if existing?.method == .group { Text("No money moved").tag(Settlement.Method.group) }
        }.disabled(bankRow != nil)
        if ready {
          DatePicker(
            "Date", selection: $date, in: Limits.earliest...plan.today, displayedComponents: .date
          ).disabled(plan.isDemo || bankRow != nil)
        }
        TextField("Note, only for you", text: $note)
      } footer: {
        Text(effect(signed, terms))
      }
      if existing != nil {
        Section {
          Button("Remove payment", role: .destructive) { removing = true }
            .confirmationDialog(
              "Remove this payment?", isPresented: $removing, titleVisibility: .visible
            ) {
              Button("Remove payment", role: .destructive) {
                if let existing { plan.removeSettlement(existing.id) }
                notice = "Payment removed."
                dismiss()
              }
            } message: {
              Text("The amount goes back on the tab. No money moves.")
            }
        }
      }
    }.onAppear {
      guard !ready else { return }
      amount = grouped(abs(existing?.amount ?? bankRow?.amount ?? owed))
      date = existing?.date ?? bankRow.map { min(plan.today, cal.startOfDay(for: $0.date)) }
        ?? plan.today
      note = existing?.note ?? ""
      method =
        existing.map { $0.method ?? ($0.toChecking ? .checking : .bank) } ?? .checking
      ready = true
    }
  }

  private func quick(_ title: String, _ value: Int, _ cents: Int) -> some View {
    // The chosen one reads as chosen, not switched off.
    Chip(title: "\(title) · \(value.usd)", selected: value == cents) { amount = grouped(value) }
  }

  private func effect(_ signed: Int, _ terms: SettleTerms) -> String {
    let record = "This is a record only. No money moves."
    if method == .group { return "This only evens out what was open. Checking stays the same." }
    if method == .cash { return "Checking stays the same. \(record)" }
    if plan.feed.checkingLinked {
      if signed != 0, let row = listed(payment(signed), terms) {
        return
          "Your bank already lists \(row.title) for \(abs(row.amount).usd) on \(row.date.brief). It counts once. \(record)"
      }
      if method == .checking {
        return signed < 0
          ? "Held back from your forecast until your bank lists it. \(record)"
          : "Your balance goes up when your bank lists it. \(record)"
      }
    }
    if method == .bank { return "Checking stays the same, so it isn’t counted twice. \(record)" }
    if payment(signed).leaves < cal.startOfDay(for: plan.checkingDate) && !plan.isDemo {
      return
        "This is before your opening balance on \(plan.checkingDate.brief), so checking stays the same. \(record)"
    }
    return signed < 0
      ? "Takes \(abs(signed).usd) out of your checking balance here. \(record)"
      : "Adds \(signed.usd) to your checking balance here. \(record)"
  }

  private func payment(_ signed: Int) -> Settlement {
    var payment = existing ?? Settlement(member: person.member ?? 0, amount: signed)
    payment.amount = signed
    payment.date = date
    payment.toChecking = method == .checking
    payment.method = method
    payment.note = Limits.note(note)
    if let bankRow, method == .checking { payment.bankEntry = bankRow.id }
    return payment
  }

  // The bank's own copy, if it already lists this payment.
  private func listed(_ payment: Settlement, _ terms: SettleTerms) -> BankTransaction? {
    var after = plan
    terms.save(payment, to: &after)
    return after.settlements.first { $0.id == payment.id }.flatMap(after.bankEntry)
  }

  private func save(_ signed: Int, _ terms: SettleTerms) {
    terms.save(payment(signed), to: &plan)
    notice =
      signed > 0
      ? "\(person.name) paid you \(signed.usd)." : "You paid \(person.name) \((-signed).usd)."
  }
}
