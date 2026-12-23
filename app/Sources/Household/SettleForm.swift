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
  @State private var amount = ""
  @State private var date = Date()
  @State private var note = ""
  @State private var method = Settlement.Method.checking
  @State private var ready = false
  @State private var removing = false
  @Environment(\.dismiss) private var dismiss

  // Balances without the payment being edited, so changing it never counts it twice.
  private var before: TabBook {
    var copy = plan
    if let existing { copy.settlements.removeAll { $0.id == existing.id } }
    return TabBook(copy, ledgers)
  }
  private func open(_ book: TabBook) -> Int {
    guard let scope else { return book.balance(person) }
    return book.parts(person).first { $0.scope == scope }?.total ?? 0
  }

  var body: some View {
    let owed = open(before)
    // A payment keeps its direction when something else has since changed the balance.
    let paysYou = existing.map { $0.amount > 0 } ?? (owed >= 0)
    let cents = parse(amount) ?? 0
    let signed = paysYou ? cents : -cents
    let place: String? = {
      if case .event(let id)? = scope { return ledgers.first { $0.id == id }?.name }
      return nil
    }()
    DraftSheet(
      title: existing == nil ? "Settle up with \(person.name)" : "Edit payment",
      valid: cents > 0
    ) {
      save(signed)
    } content: {
      Section {
        LabeledContent {
          Text(person.standing(owed)).fontWeight(.semibold).foregroundStyle(owed.tabColor)
        } label: {
          Text(place ?? person.name)
        }
        MoneyField(
          paysYou ? "\(person.name) pays you" : "You pay \(person.name)", text: $amount,
          allowsZero: false)
        if owed != 0 && (owed > 0) == paysYou {
          HStack(spacing: 10) {
            quick("Full", abs(owed), cents)
            quick("Half", (abs(owed) + 1) / 2, cents)
            Spacer()
          }
        }
      } footer: {
        if cents > 0 { Text(result(owed - signed)).font(.callout.weight(.medium)) }
      }
      Section {
        Picker(paysYou ? "Where it went" : "How you paid", selection: $method) {
          Text(paysYou ? "Into checking" : "From checking").tag(Settlement.Method.checking)
          Text("Cash").tag(Settlement.Method.cash)
          Text(paysYou ? "Already in my bank balance" : "Already out of my bank balance")
            .tag(Settlement.Method.bank)
        }
        if ready {
          DatePicker(
            "Date", selection: $date, in: ...plan.today, displayedComponents: .date
          ).disabled(plan.isDemo)
        }
        TextField("Note, only for you", text: $note)
      } footer: {
        Text(effect(signed))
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
      amount = raw(abs(existing?.amount ?? owed))
      date = existing?.date ?? plan.today
      note = existing?.note ?? ""
      method =
        existing.map { $0.method ?? ($0.toChecking ? .checking : .bank) } ?? .checking
      ready = true
    }
  }

  private func quick(_ title: String, _ value: Int, _ cents: Int) -> some View {
    Button("\(title) · \(value.usd)") { amount = raw(value) }
      .buttonStyle(.bordered).disabled(value == cents)
  }

  private func result(_ left: Int) -> String {
    let paysYou = existing.map { $0.amount > 0 } ?? (open(before) >= 0)
    if left == 0 { return "That settles everything between you." }
    if paysYou {
      return left > 0
        ? "\(person.name) will still owe you \(left.usd)."
        : "\(person.name) will have a \((-left).usd) credit."
    }
    return left < 0
      ? "You’ll still owe \(person.name) \((-left).usd)."
      : "You’ll have a \(left.usd) credit with \(person.name)."
  }

  private func effect(_ signed: Int) -> String {
    let record = "This is a record only. No money moves."
    if method == .cash { return "Checking stays the same. \(record)" }
    if plan.feed.checkingLinked {
      if let row = plan.bankMatch(for: payment(signed)) {
        return
          "Your bank already lists \(row.name) for \(abs(row.amount).usd) on \(row.date.brief). It counts once. \(record)"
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
    let memo = note.trimmingCharacters(in: .whitespacesAndNewlines)
    var payment = existing ?? Settlement(member: person.member ?? 0, amount: signed)
    payment.amount = signed
    payment.date = date
    payment.toChecking = method == .checking
    payment.method = method
    payment.note = memo.isEmpty ? nil : memo
    return payment
  }

  private func save(_ signed: Int) {
    // Editing only the date or note leaves what the payment covered alone.
    let covered =
      existing?.amount == signed
      ? (events: existing?.events ?? [:], entries: existing?.entries ?? [:])
      : before.cover(signed, with: person, in: scope)
    var next = plan
    var payment = payment(signed)
    payment.member = next.join(person.id, name: person.name)
    payment.events = covered.events.isEmpty ? nil : covered.events
    payment.entries = covered.entries.isEmpty ? nil : covered.entries
    next.settle(payment)
    plan = next
    notice =
      signed > 0
      ? "\(person.name) paid you \(signed.usd)." : "You paid \(person.name) \((-signed).usd)."
  }
}
