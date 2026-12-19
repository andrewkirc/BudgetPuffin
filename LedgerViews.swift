import SwiftUI

struct LedgerEditor: View {
  @Binding var events: [Ledger]
  @Binding var selected: UUID?
  @State var l: Ledger
  var body: some View {
    let exists = events.contains { $0.id == l.id }
    VStack(alignment: .leading, spacing: 14) {
      Text(exists ? "Event details" : "New group ledger").font(.title2.bold())
      TextField("Event name", text: $l.name)
      Picker("Type", selection: $l.kind) {
        ForEach(EventKind.allCases, id: \.self) { k in Label(k.rawValue, systemImage: k.icon).tag(k)
        }
      }.pickerStyle(.segmented)
      Input("Budget ($) · optional", $l.budget)
      if l.kind == .wedding { Input("Guest count", $l.guests, 0, 0...9999) }
      HStack {
        Text("People splitting costs").bold()
        Spacer()
        Button("Add person") {
          let id = (l.people.map(\.id).max() ?? 0) + 1
          l.people.append(Member(id: id, name: "Guest \(id+1)"))
        }
      }
      ScrollView {
        ForEach($l.people) { $m in
          HStack {
            TextField("Name", text: $m.name)
            Button("Remove", systemImage: "minus.circle") {
              for i in l.entries.indices { l.entries[i].weights[m.id] = nil }
              l.people.removeAll { $0.id == m.id }
            }.labelStyle(.iconOnly).disabled(
              l.people.count <= 2
                || l.entries.contains {
                  $0.payer == m.id || ($0.kind == .transfer && $0.recipient == m.id)
                    || ($0.kind != .transfer && $0.weights[m.id, default: 0] > 0)
                })
          }
        }
      }.frame(height: 140)
      Text(
        "Use distinct names. Event members are independent of Household. People with entries stay on the ledger."
      ).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      EditFooter(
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
    }.padding(24).frame(width: 450)
  }
}

struct EntryEditor: View {
  @Binding var l: Ledger
  @State var e: Entry
  func memberPicker(_ title: String, _ id: Binding<Int>) -> some View {
    Picker(title, selection: id) { ForEach(l.people) { Text($0.name).tag($0.id) } }
  }
  var body: some View {
    let valid = e.valid(l.ids)
    let exists = l.entries.contains { $0.id == e.id }
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text(l.name).font(.title2.bold())
        Spacer()
        DatePicker("Date", selection: $e.date, displayedComponents: .date).labelsHidden()
      }
      Picker("Type", selection: $e.kind) {
        ForEach(EntryKind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
      }.pickerStyle(.segmented).labelsHidden()
      TextField("Description", text: $e.name)
      HStack(spacing: 15) {
        Input("Amount", $e.amount)
        TextField("Code", text: $e.currency).frame(width: 55)
        if e.currency.uppercased() != "USD" { Input("USD per unit", $e.exchange, 4, 0...9_999_999) }
      }.onChange(of: e.currency) { _, v in if v.uppercased() == "USD" { e.exchange = 10000 } }
      memberPicker(e.kind == .refund ? "Refund received by" : "Paid by", $e.payer)
      if e.kind == .transfer {
        memberPicker("To", $e.recipient)
        Text("Repayments adjust balances only. No money moves.").foregroundStyle(.secondary)
      } else {
        if e.kind != .refund {
          Input("Payer treats the group (\(e.currency.uppercased()))", $e.treat)
        }
        HStack {
          Text("Share weights").bold()
          Spacer()
          Button("Split equally") { e.weights = l.newEntry().weights }
        }
        Text("Use 1 for a full share, 0.5 for half or 0 to exclude.").foregroundStyle(.secondary)
        let split = e.allocation
        ScrollView {
          ForEach(l.people) { m in
            HStack(spacing: 16) {
              Input(
                m.name,
                Binding(get: { e.weights[m.id, default: 0] }, set: { e.weights[m.id] = $0 }), 2,
                0...100000)
              Text(valid ? split[m.id, default: 0].usd : "—").frame(
                width: 125, alignment: .trailing
              ).monospacedDigit()
            }
          }
        }.frame(height: 108)
      }
      HStack {
        Toggle("Include in ledger", isOn: $e.included)
        Spacer()
        Text(e.total.usd).font(.title3.bold())
      }
      if !valid {
        Text(
          "Enter a name, positive amount and 3-letter currency. Check the rate, people, shares and treat."
        ).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      } else if e.kind == .estimate {
        Text("Planned costs count toward budget only. Change to Expense when paid.")
          .foregroundStyle(.secondary)
      }
      EditFooter(
        exists: exists, valid: valid, remove: { l.entries.removeAll { $0.id == e.id } },
        save: { l.save(e) })
    }.padding(24).frame(width: 530)
      .onChange(of: e.kind) { _, kind in
        if kind != .transfer && e.weights.isEmpty { e.weights = l.newEntry().weights }
        if kind == .transfer && !l.ids.contains(e.recipient) {
          e.recipient = l.people.first { $0.id != e.payer }!.id
        }
      }
  }
}

extension Workspace {
  @ViewBuilder var groupsPage: some View {
    let current = ledgers.first { $0.id == eventID } ?? ledgers.first
    HStack {
      if let current {
        Picker("Event", selection: Binding(get: { current.id }, set: { eventID = $0 })) {
          ForEach(ledgers) { l in Label(l.name, systemImage: l.kind.icon).tag(l.id) }
        }.labelsHidden().frame(maxWidth: 280)
        Button("Details…") { edit = .ledger(current) }
        Button("Reuse…") { edit = .ledger(current.reuse()) }.help(
          "Copy the group and budget without entries")
      } else {
        Text("Start a shared event").font(.title2.bold())
      }
      Spacer()
      Button("New ledger", systemImage: "plus") {
        var people = p.members
        if people.count == 1 { people.append(Member(id: 1, name: "Guest")) }
        edit = .ledger(Ledger(name: "", kind: .travel, people: people))
      }
    }
    if let l = current {
      let remaining = l.budget - l.spent - l.planned
      trio(
        (l.spent.usd, "Spent", "After refunds"), (l.planned.usd, "Planned", "Unpaid estimates"),
        (
          l.budget == 0 ? "—" : abs(remaining).usd,
          remaining < 0 && l.budget > 0 ? "Over budget" : "Remaining",
          l.budget > 0 ? "Of \(l.budget.usd)" : "Set in Details"
        ))
      if l.kind == .wedding && l.guests > 0 {
        line(
          "Expected cost per guest · \(l.guests) guests",
          Int((Double(l.spent + l.planned) / Double(l.guests)).rounded()).usd, true)
      }
      hint(
        "Event entries stay separate from daily spending, household tabs and bank balances. Repayments are local records only."
      )
      Divider()
      heading("Entries", "Add entry…") { edit = .entry(l.id, l.newEntry()) }
      if l.entries.isEmpty { hint("Add a purchase, estimate, refund or repayment to begin.") }
      ForEach(l.entries) { e in
        HStack {
          Toggle(
            "Include",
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
          VStack(alignment: .leading, spacing: 4) {
            Text(e.name).font(.headline)
            hint(
              "\(e.date.formatted(date:.abbreviated,time:.omitted)) · \(e.kind.rawValue) · \(l.person(e.payer))"
                + (e.kind == .transfer ? " → \(l.person(e.recipient))" : ""))
          }.opacity(e.included ? 1 : 0.5)
          Spacer()
          if e.currency.uppercased() != "USD" {
            hint(
              "\(decimalText(e.amount)) \(e.currency.uppercased()) × \(decimalText(e.exchange,4))")
          }
          Text(e.total.usd).monospacedDigit().strikethrough(!e.included)
          Button("Edit…") { edit = .entry(l.id, e) }
        }
      }
      Divider()
      Text("Settle up").font(.title3.bold())
      let balances = l.balances
      VStack(spacing: 10) {
        ForEach(l.people) { m in
          let b = balances[m.id, default: 0]
          line(m.name, b == 0 ? "Settled" : b > 0 ? "Gets back \(b.usd)" : "Owes \((-b).usd)")
        }
      }
      let suggestions = l.suggestions
      if suggestions.isEmpty {
        Label("All balances settled", systemImage: "checkmark.circle").foregroundStyle(.teal)
      }
      ForEach(suggestions) { t in
        HStack {
          Text("\(l.person(t.payer)) → \(l.person(t.recipient))").bold()
          Spacer()
          Text(t.amount.usd).monospacedDigit()
          Button("Record repayment…") { edit = .entry(l.id, t) }
        }
      }
    }
  }
}
