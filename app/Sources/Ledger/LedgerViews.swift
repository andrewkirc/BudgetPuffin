// SPDX-License-Identifier: MPL-2.0
import SwiftUI

struct LedgerEditor: View {
  @Binding var plan: Plan
  @Binding var events: [Ledger]
  @Binding var focus: TabFocus?
  @State var l: Ledger
  @State private var deleting = false
  @FocusState private var naming: Int?

  private var me: UUID { plan.members[0].sharingID }
  private var linked: Bool { l.people.contains { $0.sharingID == me } }
  private func known(_ person: Member) -> Member? {
    plan.members.first { $0.sharingID == person.sharingID }
  }

  // Your people, then anyone you know from another event.
  private var others: [Member] {
    let guests = TabBook(plan, events).guests.map {
      Member(id: -1, name: $0.name, sharingID: $0.id)
    }
    return (plan.members + guests).filter { person in
      !l.people.contains { $0.sharingID == person.sharingID }
    }
  }

  // Purchases and payments from the plan count here too.
  private var staying: Set<Int> {
    if l.people.count <= 2 { return l.ids }
    let paid = Set(plan.settlements.filter { $0.places.contains(l.id) }.map(\.member))
    let known = Set(plan.members.filter { paid.contains($0.id) }.map(\.sharingID)).union([me])
    var ids = Set(l.people.filter { known.contains($0.sharingID) }.map(\.id))
    for entry in TabBook(plan, [l]).view(l).entries {
      ids.insert(entry.payer)
      if entry.kind == .transfer {
        ids.insert(entry.recipient)
      } else {
        ids.formUnion((entry.exact ?? entry.weights).filter { $0.value != 0 }.keys)
      }
    }
    return ids
  }

  var body: some View {
    let staying = staying
    let others = others
    let exists = events.contains { $0.id == l.id }
    let footer = EditFooter(
      exists: false, valid: l.valid && linked, remove: {},
      save: {
        for i in l.people.indices {
          l.people[i].name = l.people[i].name.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let i = events.firstIndex(where: { $0.id == l.id }) {
          events[i] = l
        } else {
          events.append(l)
        }
        focus = .event(l.id)
      })
    WealthSheet(title: exists ? "Event details" : "New event", footer: footer) {
      TextField("Event name", text: $l.name, prompt: Text("Lake weekend, kitchen remodel"))
        .accessibilityLabel("Event name")
      LabeledContent("Type") {
        NamePicker("Type", selection: $l.kind, shows: l.kind.rawValue) {
          ForEach(EventKind.allCases, id: \.self) { kind in
            Label(kind.rawValue, systemImage: kind.icon).tag(kind)
          }
        }.labelsHidden()
      }
      Input("Budget ($) · optional", $l.budget)
      if l.kind == .wedding { Input("Guest count", $l.guests, 0, 0...9999) }
      Divider()
      Text("Who’s in").font(.headline)
      if !linked {
        Label(
          "Choose which person is you. Then this event counts in Tabs.",
          systemImage: "person.crop.circle.badge.questionmark"
        ).foregroundStyle(Color.amber).fixedSize(horizontal: false, vertical: true)
      }
      ForEach($l.people) { $m in
        row($m, others, staying: staying.contains(m.id))
      }
      ToolRow {
        MenuButton("Add person", systemImage: "person.badge.plus") {
          ForEach(others, id: \.sharingID) { person in
            Button(person.name) { l.join(person) }
          }
          Button("Someone new") {
            let id = (l.people.map(\.id).max() ?? 0) + 1
            l.people.append(Member(id: id, name: ""))
            naming = id
          }
        }
      }
      if l.people.count < 2 {
        Text("Add at least one more person.").font(.callout).foregroundStyle(Color.subtle)
      } else if l.people.count > 2
        && l.people.contains(where: { $0.sharingID != me && staying.contains($0.id) })
      {
        Text("People who are on a bill or a payment here have to stay.")
          .font(.callout).foregroundStyle(Color.subtle)
      }
      if exists {
        Divider()
        Button(role: .destructive) { deleting = true } label: { Text("Delete event…").oneLine().tappable() }
          .confirmationDialog(
            "Delete \(l.name)?", isPresented: $deleting, titleVisibility: .visible
          ) {
            Button("Delete event", role: .destructive) {
              plan.forgetEvent(l.id)
              events.removeAll { $0.id == l.id }
              focus = nil
              dismiss()
            }
          } message: {
            Text(
              "Entries kept only in this event are deleted. Purchases and bills that also count in your budget move to Home."
            )
          }
      }
    }
  }
  @Environment(\.dismiss) private var dismiss

  // People you already know keep the name from your list. Anyone else can be named
  // here, or matched to someone you know so their balance stays in one place.
  @ViewBuilder private func row(
    _ person: Binding<Member>, _ others: [Member], staying: Bool
  ) -> some View {
    let m = person.wrappedValue
    let named = !m.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    let match = known(m)
    HStack(spacing: 10) {
      PersonBadge(name: match?.name ?? m.name, id: match?.id ?? Int(m.sharingID.uuid.0), size: 30)
      if let match {
        Text(match.id == Member.owner ? "You" : match.name)
        Spacer()
      } else {
        TextField("Name", text: person.name)
          .accessibilityLabel("Name").focused($naming, equals: m.id)
        if !others.isEmpty && named {
          Menu {
            ForEach(others, id: \.sharingID) { other in
              Button(other.id == Member.owner ? "This is me" : "Same as \(other.name)") {
                person.wrappedValue.sharingID = other.sharingID
                person.wrappedValue.name = other.name
              }
            }
          } label: {
            Text("This is…").tappable()
          }.fixedSize().closeTargetGap()
        }
      }
      if match?.id != Member.owner {
        Button("Remove \(match?.name ?? m.name)", systemImage: "minus.circle", role: .destructive) {
          for i in l.entries.indices { l.entries[i].weights[m.id] = nil }
          l.people.removeAll { $0.id == m.id }
        }.labelStyle(.iconOnly).roomToTap().disabled(staying).frame(minWidth: 44, minHeight: 44)
          .help("Remove \(match?.name ?? m.name)")
      }
    }
  }
}

struct EntryEditor: View {
  @Binding var l: Ledger
  let names: Ledger  // The same people, under the names you use for them now.
  @State var e: Entry
  @State private var splitRevision = 0

  private func memberPicker(_ title: String, _ id: Binding<Int>) -> some View {
    LabeledContent(title) {
      NamePicker(title, selection: id, shows: names.person(id.wrappedValue)) {
        ForEach(l.people) { Text(names.person($0.id)).tag($0.id) }
      }.labelsHidden()
    }
  }

  private var money: some View {
    VStack(alignment: .leading, spacing: 12) {
      Input("Amount", $e.amount)
      HStack {
        Text("Currency code")
        Spacer()
        TextField("USD", text: $e.currency).accessibilityLabel("Currency")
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
      LabeledContent("In US dollars", value: e.total.usd)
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
        }.oneLine().roomToTap()
      }
      Text("Use 1 for a full share, 0.5 for half or 0 to exclude.")
        .font(.callout).foregroundStyle(Color.subtle)
      ForEach(l.people) { m in
        HStack(spacing: 12) {
          VStack(alignment: .leading, spacing: 3) {
            Text(names.person(m.id))
            Text(e.valid(l.ids) ? split[m.id, default: 0].usd : "—")
              .monospacedDigit().foregroundStyle(Color.inkAccent)
          }
          Spacer(minLength: 0)
          Input(
            "", Binding(get: { e.weights[m.id, default: 0] }, set: { e.weights[m.id] = $0 }), 2,
            0...100000
          ).id(splitRevision).accessibilityLabel("\(names.person(m.id)) share weight")
        }
      }
    }
  }

  var body: some View {
    let valid = e.valid(l.ids) && Limits.entry.contains(abs(e.total))
    let exists = l.entries.contains { $0.id == e.id }
    let footer = EditFooter(
      exists: exists, valid: valid, remove: { l.entries.removeAll { $0.id == e.id } },
      save: { l.save(e) })
    WealthSheet(title: l.name, footer: footer) {
      LabeledContent("Type") {
        NamePicker("Type", selection: $e.kind, shows: e.kind.rawValue) {
          ForEach(EntryKind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }.labelsHidden()
      }
      TextField("Description", text: $e.name).accessibilityLabel("Description")
      DatePicker(
        "Date", selection: $e.date, in: Limits.earliest...Limits.latest, displayedComponents: .date)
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
      Toggle("Count this entry", isOn: $e.included).toggleStyle(.row)
      if !valid {
        Text(guidance).font(.callout).foregroundStyle(Color.subtle)
      } else if e.kind == .estimate {
        Text("A planned cost counts toward the event budget only. Choose Mark paid when it’s real.")
          .font(.callout).foregroundStyle(Color.subtle)
      } else {
        Text("Kept in this event only. Checking, cards and your daily spending stay the same.")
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
    if !Limits.entry.contains(e.amount) { return "Enter an amount below $10,000,000." }
    if e.currency.count != 3 || !e.currency.allSatisfy({ $0.isASCII && $0.isLetter }) {
      return "Enter a three-letter currency code such as EUR."
    }
    if e.exchange <= 0 || e.total == 0 {
      return "Check the exchange rate. The amount must convert to at least one US cent."
    }
    if !Limits.entry.contains(abs(e.total)) {
      return "That converts to more than $10,000,000. Check the exchange rate."
    }
    if e.kind == .transfer { return "Choose different people for the payer and recipient." }
    if e.kind != .refund && e.treat > e.amount { return "The treat cannot exceed the bill." }
    return "Give at least one person a share above zero."
  }
}

extension Workspace {
  // One event: its budget, everything on it and who owes whom.
  @ViewBuilder func eventPage(_ stored: Ledger, _ book: TabBook) -> some View {
    let l = book.view(stored)
    backToTabs().part(.first)
    eventHeader(stored, l, book).part(.first)
    VStack(alignment: .leading, spacing: 16) { ledgerBudget(l) }.folio().part(.first)
    wealthColumns(first: .rest) {
      VStack(alignment: .leading, spacing: 10) {
        Text("Costs and payments").font(.editorial(23)).accessibilityAddTraits(.isHeader)
        if l.entries.isEmpty { hint("Add the first cost, or plan one to see it in the budget.") }
        ForEach(l.entries) { e in
          if e.id != l.entries.first?.id { Divider() }
          ledgerRow(stored, l, e, book.you(in: l))
        }
      }.frame(maxWidth: .infinity, alignment: .leading).folio()
    } aside: {
      settlementPanel(stored, l, book)
    }
  }

  private func eventHeader(_ stored: Ledger, _ l: Ledger, _ book: TabBook) -> some View {
    let position = book.position(stored)
    return VStack(alignment: .leading, spacing: 16) {
      HStack(spacing: 14) {
        Image(systemName: l.kind.icon).font(.title2).foregroundStyle(Color.inkAccent)
          .frame(width: 56, height: 56).background(Color.tide, in: Circle())
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 3) {
          Text(l.name).font(.title3.weight(.semibold))
          Text(eventStanding(position)).font(.editorial(compact ? 26 : 32)).monospacedDigit()
            .foregroundStyle((position ?? 0).tabColor).lineLimit(2).minimumScaleFactor(0.7)
        }
      }.accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
      ButtonRow {
        if position == nil {
          Button("Choose yourself", systemImage: "person.crop.circle") { edit = .ledger(stored) }
            .buttonStyle(.primary)
        } else {
          Button("Add expense", systemImage: "plus") { splitExpense(in: stored) }
            .buttonStyle(.primary)
        }
        MenuButton("Add other", systemImage: "ellipsis.circle") {
          Button("Planned cost", systemImage: "calendar") { newEntry(.estimate, in: stored) }
          Button("Refund", systemImage: "arrow.uturn.left") { newEntry(.refund, in: stored) }
          Button("Payment between others", systemImage: "arrow.left.arrow.right") {
            newEntry(.transfer, in: stored)
          }
        }
        Button("Details", systemImage: "slider.horizontal.3") { edit = .ledger(stored) }
        Button("Use again", systemImage: "doc.on.doc") { edit = .ledger(stored.reuse()) }
          .help("Copy the people and budget without the costs")
      }.buttonStyle(.secondary).controlSize(.large)
    }.folio()
  }

  private func newEntry(_ kind: EntryKind, in ledger: Ledger) {
    var entry = ledger.newEntry()
    entry.kind = kind
    entry.date = p.today
    edit = .entry(ledger.id, entry)
  }

  @ViewBuilder private func ledgerBudget(_ l: Ledger) -> some View {
    let expected = l.spent + l.planned
    let remaining = l.budget - expected
    let over = l.budget > 0 && remaining < 0
    WealthMetrics(
      (
        l.budget == 0 ? expected.usd : abs(remaining).usd,
        l.budget == 0 ? "Expected cost" : over ? "Over budget" : "Remaining",
        l.budget > 0 ? "Of \(l.budget.usd)" : "Set a budget in Details"
      ),
      (l.spent.usd, "Spent", "After refunds"),
      (l.planned.usd, "Planned", "Unpaid estimates"),
      warning: over)
    if l.budget > 0 && l.spent >= 0 {
      WealthTrack(part: l.spent, total: l.budget, reserved: l.planned)
      HStack(spacing: 14) {
        Label("Spent", systemImage: "circle.fill").foregroundStyle(Color.inkAccent)
        Label("Planned", systemImage: "circle.fill").foregroundStyle(Color.amber)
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

  private func ledgerRow(_ stored: Ledger, _ l: Ledger, _ e: Entry, _ you: Int?) -> some View {
    func name(_ id: Int, start: Bool = true) -> String {
      id == you ? (start ? "You" : "you") : l.person(id)
    }
    let who =
      e.kind == .transfer
      ? "\(name(e.payer)) paid \(name(e.recipient, start: false))"
      : e.kind == .refund
        ? "Refund to \(name(e.payer, start: false))"
        : e.kind == .estimate ? "Planned" : "\(name(e.payer)) paid"
    let mine = you.flatMap { e.kind == .transfer ? nil : e.allocation[$0] } ?? 0
    let details = [
      e.date.brief, who, mine > 0 ? "Your share \(mine.usd)" : nil,
      e.included ? nil : "Not counted",
    ].compactMap { $0 }
    let own = stored.entries.contains { $0.id == e.id }
    // Very large text puts the amount and the button under the name.
    let large = type.isAccessibilitySize
    let row = large
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
    let words = large
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
      : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
    return row {
      Button {
        openEntry(e.id, in: l.id)
      } label: {
        VStack(alignment: .leading, spacing: 5) {
          words {
            Text(e.name).font(.headline).fixedSize(horizontal: false, vertical: true)
            if !large { Spacer(minLength: 6) }
            Text(e.total.usd).monospacedDigit().strikethrough(!e.included).fontWeight(.semibold)
              .fixedSize()
              .foregroundStyle(
                e.kind == .refund ? Color.inkAccent : e.kind == .estimate ? .amber : .primary)
          }
          hint(details.joined(separator: " · "))
          if e.currency.uppercased() != "USD" {
            hint("\(decimalText(e.amount)) \(e.currency.uppercased()) × \(decimalText(e.exchange,4))")
          }
        }.multilineTextAlignment(.leading).frame(minHeight: 44).contentShape(Rectangle())
      }.buttonStyle(.plain).accessibilityElement(children: .combine)
        .accessibilityHint("Opens \(e.name)")
      if own && e.kind == .estimate && e.included && you != nil {
        Button("Mark paid") { edit = .expense(ExpenseDraft(p, paying: e, in: stored)) }
          .buttonStyle(.secondary).accessibilityLabel("Mark \(e.name) paid")
      }
    }
  }

  // Yours are the same amounts as on each person's page. The rest is what the others
  // still owe each other.
  private func settlementPanel(_ stored: Ledger, _ l: Ledger, _ book: TabBook) -> some View {
    let yours = book.pairs(stored)
    let even = book.isEven(stored)
    let others = even ? [] : book.between(stored)
    return VStack(alignment: .leading, spacing: 14) {
      Text("Who owes whom").font(.editorial(22)).accessibilityAddTraits(.isHeader)
      if even {
        Label("Everyone is even", systemImage: "checkmark.circle").foregroundStyle(
          Color.inkAccent)
        evened(stored, yours)
      } else {
        ForEach(yours, id: \.person.id) { person, amount in
          WealthPair {
            owes(person, amount).fontWeight(.semibold)
              .frame(maxWidth: .infinity, alignment: .leading)
            Button("Settle up") { edit = .settlement(person, .event(stored.id), nil) }
              .buttonStyle(.primary)
              .accessibilityLabel("Settle up with \(person.name)")
          }
        }
      }
      if !others.isEmpty {
        if !yours.isEmpty { Divider() }
        Text("Between others").font(.headline)
        ForEach(others) { t in
          WealthPair {
            Text("\(l.person(t.payer)) owes \(l.person(t.recipient)) \(t.amount.usd)")
              .monospacedDigit().frame(maxWidth: .infinity, alignment: .leading)
            Button("Mark paid") {
              var payment = t
              payment.date = p.today
              payment.name = "Payment"
              edit = .entry(stored.id, payment)
            }.buttonStyle(.secondary)
          }
        }
      }
    }.frame(maxWidth: .infinity, alignment: .leading).folio()
  }

  private func owes(_ person: TabPerson, _ amount: Int) -> Text {
    Text(
      amount < 0 ? "You owe \(person.name) \((-amount).usd)" : "\(person.name) owes you \(amount.usd)"
    ).monospacedDigit().foregroundStyle(amount.tabColor)
  }

  // Payments can go around a group until nobody owes anything, while your budget still
  // expects its own purchases and bills to be paid back.
  @ViewBuilder private func evened(
    _ stored: Ledger, _ open: [(person: TabPerson, amount: Int)]
  ) -> some View {
    if !open.isEmpty {
      Text("The group is even, so nobody has to pay. Your tabs still show:")
        .fixedSize(horizontal: false, vertical: true)
      ForEach(open, id: \.person.id) { person, amount in owes(person, amount) }
      Button("Even these out") {
        change("Evened out \(stored.name). No money moved.") {
          p.evenOut(stored, in: ledgers)
          finances.reconcile(p.members.map(\.id))
        }
      }.buttonStyle(.primary)
      hint("Adds a line to each person’s history. Checking stays the same.")
    } else if let cleared = p.settlements.first(where: {
      $0.method == .group && $0.places.contains(stored.id)
    }) {
      hint("On \(cleared.date.brief) you evened out what your tabs still showed. No money moved.")
      Button("Open those amounts again") {
        change("Those amounts are open again.") { p.removeSettlement(cleared.id) }
      }.buttonStyle(.secondary)
    }
  }
}
