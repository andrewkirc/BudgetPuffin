// SPDX-License-Identifier: MPL-2.0
import SwiftUI

struct LedgerEditor: View {
  @Binding var events: [Ledger]
  @Binding var selected: UUID?
  @State var l: Ledger

  private func canRemove(_ id: Int) -> Bool {
    l.people.count > 2
      && !l.entries.contains {
        $0.payer == id || ($0.kind == .transfer && $0.recipient == id)
          || ($0.kind != .transfer && $0.weights[id, default: 0] > 0)
      }
  }

  var body: some View {
    let exists = events.contains { $0.id == l.id }
    let footer = EditFooter(
      exists: exists, valid: l.valid,
      remove: {
        events.removeAll { $0.id == l.id }
        selected = events.first?.id
      },
      save: {
        if let i = events.firstIndex(where: { $0.id == l.id }) {
          events[i] = l
        } else {
          events.append(l)
        }
        selected = l.id
      })
    WealthSheet(title: exists ? "Event details" : "New group ledger", footer: footer) {
      TextField("Event name", text: $l.name)
      Picker("Type", selection: $l.kind) {
        ForEach(EventKind.allCases, id: \.self) { k in Text(k.rawValue).tag(k) }
      }.pickerStyle(.segmented).labelsHidden()
      Input("Budget ($) · optional", $l.budget)
      if l.kind == .wedding { Input("Guest count", $l.guests, 0, 0...9999) }
      Divider()
      HStack {
        Text("Split between").font(.headline)
        Spacer()
        Button("Add person", systemImage: "person.badge.plus") {
          let id = (l.people.map(\.id).max() ?? 0) + 1
          l.people.append(Member(id: id, name: "Guest \(id + 1)"))
        }
      }
      Text(
        "Use distinct names. Editing this group leaves Household unchanged. People with entries must stay on the ledger."
      )
      .font(.callout).foregroundStyle(Color.subtle)
      ForEach($l.people) { $m in
        let id = m.id
        HStack {
          TextField("Name", text: $m.name)
          Button("Remove \(m.name)", systemImage: "minus.circle", role: .destructive) {
            for i in l.entries.indices { l.entries[i].weights[id] = nil }
            l.people.removeAll { $0.id == id }
          }.labelStyle(.iconOnly).disabled(!canRemove(id))
        }
      }
    }
  }
}

struct EntryEditor: View {
  @Binding var l: Ledger
  @State var e: Entry
  @State private var splitRevision = 0

  private func memberPicker(_ title: String, _ id: Binding<Int>) -> some View {
    LabeledContent(title) {
      Picker(title, selection: id) { ForEach(l.people) { Text($0.name).tag($0.id) } }
        .labelsHidden().pickerStyle(.menu)
    }
  }

  private var money: some View {
    VStack(alignment: .leading, spacing: 12) {
      Input("Amount", $e.amount)
      HStack {
        Text("Currency code")
        Spacer()
        TextField("USD", text: $e.currency)
          .autocorrectionDisabled()
          #if os(iOS)
            .textInputAutocapitalization(.characters)
          #endif
          .multilineTextAlignment(.trailing).frame(width: 120)
          .onChange(of: e.currency) { _, v in if v.uppercased() == "USD" { e.exchange = 10000 } }
      }
      if e.currency.uppercased() != "USD" {
        Input("USD per unit", $e.exchange, 4, 0...9_999_999)
      }
      LabeledContent("Ledger amount", value: e.total.usd)
        .font(.headline).monospacedDigit()
    }
  }

  private var shares: some View {
    let split = e.allocation
    return VStack(alignment: .leading, spacing: 12) {
      if e.kind != .refund {
        Input("Payer’s treat (\(e.currency.uppercased()))", $e.treat)
        Text("The payer covers this amount before splitting the rest.")
          .font(.callout).foregroundStyle(Color.subtle)
      }
      Divider()
      HStack {
        Text("Share weights").font(.headline)
        Spacer()
        Button("Split equally") {
          e.weights = l.newEntry().weights
          // Replace any in-progress share draft, even if its field is still focused.
          splitRevision += 1
        }
      }
      Text("Use 1 for a full share, 0.5 for half or 0 to exclude.")
        .font(.callout).foregroundStyle(Color.subtle)
      ForEach(l.people) { m in
        HStack(spacing: 12) {
          VStack(alignment: .leading, spacing: 3) {
            Text(m.name)
            Text(e.valid(l.ids) ? split[m.id, default: 0].usd : "—")
              .monospacedDigit().foregroundStyle(Color.inkAccent)
          }
          Spacer(minLength: 0)
          Input(
            "", Binding(get: { e.weights[m.id, default: 0] }, set: { e.weights[m.id] = $0 }), 2,
            0...100000
          ).id(splitRevision).accessibilityLabel("\(m.name) share weight")
        }
      }
    }
  }

  var body: some View {
    let valid = e.valid(l.ids)
    let exists = l.entries.contains { $0.id == e.id }
    let footer = EditFooter(
      exists: exists, valid: valid, remove: { l.entries.removeAll { $0.id == e.id } },
      save: { l.save(e) })
    WealthSheet(title: l.name, footer: footer) {
      LabeledContent("Type") {
        Picker("Type", selection: $e.kind) {
          ForEach(EntryKind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }.pickerStyle(.menu).labelsHidden()
      }
      TextField("Description", text: $e.name)
      DatePicker("Date", selection: $e.date, displayedComponents: .date)
      money
      Divider()
      memberPicker(e.kind == .refund ? "Refund received by" : "Paid by", $e.payer)
      if e.kind == .transfer {
        memberPicker("To", $e.recipient)
        Text("Repayments adjust balances only. No money moves.").foregroundStyle(Color.subtle)
      } else {
        shares
      }
      Divider()
      Toggle("Include in ledger", isOn: $e.included)
      if !valid {
        Text(guidance).font(.callout).foregroundStyle(Color.subtle)
      } else if e.kind == .estimate {
        Text("Planned costs count toward budget only. Change to Expense when paid.")
          .font(.callout).foregroundStyle(Color.subtle)
      }
    }
    .onChange(of: e.kind) { _, kind in
      if kind != .transfer && e.weights.isEmpty { e.weights = l.newEntry().weights }
      if kind == .transfer && (!l.ids.contains(e.recipient) || e.recipient == e.payer),
        let recipient = l.people.first(where: { $0.id != e.payer })
      {
        e.recipient = recipient.id
      }
    }
  }

  private var guidance: String {
    if e.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      return "Add a description for this entry."
    }
    if e.amount <= 0 { return "Enter an amount above zero." }
    if e.currency.count != 3 || !e.currency.allSatisfy({ $0.isASCII && $0.isLetter }) {
      return "Enter a three-letter currency code such as EUR."
    }
    if e.exchange <= 0 || e.total == 0 {
      return "Check the exchange rate. The amount must convert to at least one US cent."
    }
    if e.kind == .transfer { return "Choose different people for the payer and recipient." }
    if e.kind != .refund && e.treat > e.amount { return "The treat cannot exceed the bill." }
    return "Give at least one person a share above zero."
  }
}

extension Workspace {
  private var newLedgerButton: some View {
    Button("New ledger", systemImage: "plus") {
      var people = p.members
      if people.count == 1 { people.append(Member(id: 1, name: "Guest")) }
      edit = .ledger(Ledger(name: "", kind: .travel, people: people))
    }
  }

  @ViewBuilder var groupsPage: some View {
    if let l = ledgers.first(where: { $0.id == eventID }) ?? ledgers.first {
      VStack(alignment: .leading, spacing: 16) {
        WealthPair {
          Picker("Event", selection: Binding(get: { l.id }, set: { eventID = $0 })) {
            ForEach(ledgers) { ledger in
              Label(ledger.name, systemImage: ledger.kind.icon).tag(ledger.id)
            }
          }.labelsHidden().pickerStyle(.menu).font(.headline)
            .frame(maxWidth: .infinity, alignment: .leading)
          HStack(spacing: 12) {
            Button("Details") { edit = .ledger(l) }
            Button("Reuse") { edit = .ledger(l.reuse()) }
              .help("Copy people and budget without entries")
            if compact { Spacer() }
            newLedgerButton
          }
        }
        Divider()
        ledgerBudget(l)
      }.folio()
      hint(
        "Event entries stay separate from daily spending, household tabs and bank balances. Repayments are local records only."
      )
      wealthColumns {
        heading("Entries", "Add entry") {
          var entry = l.newEntry()
          entry.date = p.today
          edit = .entry(l.id, entry)
        }
        VStack(alignment: .leading, spacing: 10) {
          if l.entries.isEmpty { hint("Add a purchase, estimate, refund or repayment to begin.") }
          ForEach(l.entries) { e in
            if e.id != l.entries.first?.id { Divider() }
            ledgerRow(l, e)
          }
        }.folio()
      } aside: {
        settlementPanel(l)
      }
    } else {
      VStack(alignment: .leading, spacing: 14) {
        Text("Start a shared event").font(.editorial(23))
        hint("Set a budget, share costs and track who owes whom.")
        newLedgerButton.buttonStyle(.borderedProminent)
      }.folio()
    }
  }

  @ViewBuilder private func ledgerBudget(_ l: Ledger) -> some View {
    let expected = l.spent + l.planned
    let remaining = l.budget - expected
    let over = l.budget > 0 && remaining < 0
    WealthMetrics(
      (
        l.budget == 0 ? expected.usd : abs(remaining).usd,
        l.budget == 0 ? "Expected cost" : over ? "Over budget" : "Remaining",
        l.budget > 0 ? "Of \(l.budget.usd)" : "Set budget in Details"
      ),
      (l.spent.usd, "Spent", "After refunds"),
      (l.planned.usd, "Planned", "Unpaid estimates"),
      warning: over)
    if l.budget > 0 && l.spent >= 0 {
      WealthTrack(part: l.spent, total: l.budget, reserved: l.planned)
      HStack(spacing: 14) {
        Label("Spent", systemImage: "circle.fill").foregroundStyle(Color.inkAccent)
        Label("Planned", systemImage: "circle.fill").foregroundStyle(Color.coral)
        Spacer()
        hint("\(l.people.count) people")
      }.font(.callout)
    }
    if l.kind == .wedding && l.guests > 0 {
      Divider()
      line(
        "Per guest · \(l.guests) guests", Int((Double(expected) / Double(l.guests)).rounded()).usd,
        true)
    }
  }

  private func ledgerRow(_ l: Ledger, _ e: Entry) -> some View {
    let who = l.person(e.payer) + (e.kind == .transfer ? " → \(l.person(e.recipient))" : "")
    return HStack(spacing: 12) {
      Toggle(
        "Include \(e.name)",
        isOn: Binding(
          get: { e.included },
          set: { flag in
            if let i = ledgers.firstIndex(where: { $0.id == l.id }),
              let j = ledgers[i].entries.firstIndex(where: { $0.id == e.id })
            {
              ledgers[i].entries[j].included = flag
            }
          })
      ).labelsHidden().help("Include in ledger")
      Button {
        edit = .entry(l.id, e)
      } label: {
        HStack(spacing: 8) {
          VStack(alignment: .leading, spacing: 5) {
            HStack {
              Text(e.name).font(.headline)
              Spacer(minLength: 0)
              Text(e.total.usd).monospacedDigit().strikethrough(!e.included).fontWeight(.semibold)
                .lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(e.kind == .refund ? Color.inkAccent : Color.primary)
            }
            hint(
              "\(e.date.formatted(date:.abbreviated,time:.omitted)) · \(e.kind.rawValue) · \(who)")
            if e.currency.uppercased() != "USD" {
              hint(
                "\(decimalText(e.amount)) \(e.currency.uppercased()) × \(decimalText(e.exchange,4))"
              )
            }
          }
          Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Color.subtle)
        }
        .frame(minHeight: 44).contentShape(Rectangle())
        .opacity(e.included ? 1 : 0.65)
      }.buttonStyle(.plain).accessibilityHint("Edit entry").help("Edit \(e.name)")
    }
  }

  private func settlementPanel(_ l: Ledger) -> some View {
    let balances = l.balances
    let suggestions = l.suggestions
    return VStack(alignment: .leading, spacing: 14) {
      Text("Settle up").font(.editorial(22))
      ForEach(l.people) { m in
        let b = balances[m.id, default: 0]
        HStack {
          Text(m.name)
          Spacer()
          Text(b == 0 ? "Settled" : b > 0 ? "Gets back \(b.usd)" : "Owes \((-b).usd)")
            .foregroundStyle(b > 0 ? Color.inkAccent : .primary)
            .fontWeight(.medium).monospacedDigit()
        }
      }
      Divider()
      if suggestions.isEmpty {
        Label("All balances settled", systemImage: "checkmark.circle").foregroundStyle(
          Color.inkAccent)
      } else {
        Text("Suggested repayments").font(.headline)
        ForEach(suggestions) { t in
          WealthPair {
            line("\(l.person(t.payer)) → \(l.person(t.recipient))", t.amount.usd, true)
            Button("Record repayment") {
              var payment = t
              payment.date = p.today
              edit = .entry(l.id, payment)
            }
          }
        }
      }
    }.folio()
  }
}
