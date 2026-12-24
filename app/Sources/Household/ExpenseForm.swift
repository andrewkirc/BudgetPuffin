// SPDX-License-Identifier: MPL-2.0
import SwiftUI

// Split a bill anyone paid. The amount, a name and one tap are enough for most bills.
// The sentence above Save always says what will happen.
struct ExpenseForm: View {
  @Binding var plan: Plan
  @Binding var ledgers: [Ledger]
  @Binding var notice: String
  @State var draft: ExpenseDraft
  @State private var amount: String
  @State private var typed: [UUID: String]
  @State private var rate: String
  @State private var details: Bool
  @State private var naming = false
  @State private var newName = ""
  @State private var removing = false
  @State private var dueEdited: Bool
  // Balances and bank purchases don't change while you type, so work them out once.
  @State private var book: TabBook
  @State private var found: [Plan.Splittable]
  @Environment(\.dismiss) private var dismiss
  @Environment(\.dynamicTypeSize) private var type
  @FocusState private var focus: Field?
  private enum Field: Hashable { case amount, name, person, share(UUID) }

  init(
    plan: Binding<Plan>, ledgers: Binding<[Ledger]>, notice: Binding<String>, draft: ExpenseDraft
  ) {
    _plan = plan
    _ledgers = ledgers
    _notice = notice
    _draft = State(initialValue: draft)
    _amount = State(initialValue: grouped(draft.amount))
    _typed = State(initialValue: draft.values.mapValues(raw))
    _rate = State(initialValue: decimalText(draft.rate, 4))
    _details = State(initialValue: draft.currency != "USD")
    _dueEdited = State(initialValue: draft.existing)
    _book = State(initialValue: TabBook(plan.wrappedValue, ledgers.wrappedValue))
    _found = State(initialValue: draft.isBlank ? plan.wrappedValue.splittable(5) : [])
  }

  var body: some View {
    let roster = draft.roster(book)
    VStack(alignment: .leading, spacing: 0) {
      Text(draft.existing ? "Edit expense" : "Split an expense").font(.editorial(27))
        .lineLimit(2)
        .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 12)
        .accessibilityAddTraits(.isHeader)
      ScrollView {
        VStack(alignment: .leading, spacing: 12) {
          recent
          bill
          paidBy(roster)
          split(roster)
          more
          if draft.existing {
            Button(role: .destructive) { removing = true } label: {
              Text("Remove expense").tappable()
            }
              .confirmationDialog(
                "Remove \(draft.name)?", isPresented: $removing, titleVisibility: .visible
              ) {
                Button("Remove expense", role: .destructive, action: remove)
              } message: {
                Text("It leaves your spending and every balance it changed.")
              }
          }
          // Large text needs the whole screen, so the buttons scroll with the rest.
          if type.isAccessibilitySize {
            Divider()
            footer.padding(.horizontal, -18)
          }
        }.padding(.horizontal, 20).padding(.bottom, 20)
      }.scrollDismissesKeyboard(.interactively)
      if !type.isAccessibilitySize {
        Divider()
        footer
      }
    }.background(Color.paper).interactiveDismissDisabled()
      #if os(macOS)
        .frame(width: 540, height: 640)
      #endif
      // With purchases to pick from, the keyboard would only cover them.
      .onAppear { if draft.amount == 0 && found.isEmpty { focus = .amount } }
      .onChange(of: amount) { _, text in draft.amount = max(0, parse(text) ?? 0) }
      .onChange(of: rate) { _, text in draft.rate = exchange(text) }
  }

  // Most costs to share are already here from the bank. Offer those before a blank form.
  @ViewBuilder private var recent: some View {
    if draft.isBlank {
      if !found.isEmpty {
        VStack(alignment: .leading, spacing: 4) {
          Text("From your bank").font(.headline).accessibilityAddTraits(.isHeader)
          ForEach(found) { item in
            Divider()
            Button {
              if let charge = item.charge {
                use(ExpenseDraft(plan, splitting: charge))
              } else if let row = item.row {
                use(ExpenseDraft(plan, splitting: row))
              }
            } label: {
              let layout =
                type.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
              layout {
                VStack(alignment: .leading, spacing: 2) {
                  Text(item.name).lineLimit(2)
                  Text(item.date.brief).font(.caption).foregroundStyle(Color.subtle)
                }
                if !type.isAccessibilitySize { Spacer(minLength: 8) }
                Text(item.amount.usd).fontWeight(.medium).monospacedDigit().fixedSize()
              }.multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityElement(children: .combine)
              .accessibilityHint("Splits this purchase")
          }
        }.folio()
        Text("Or type it in").font(.callout).foregroundStyle(Color.subtle)
      }
    }
  }

  private func use(_ next: ExpenseDraft) {
    draft = draft.replaced(by: next)
    amount = grouped(draft.amount)
    typed = [:]
    focus = nil
  }

  private var bill: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(alignment: .firstTextBaseline, spacing: 4) {
        Text(draft.foreign == nil ? "$" : draft.currency.uppercased())
          .font(.editorial(draft.foreign == nil ? 40 : 24)).foregroundStyle(Color.subtle)
          .accessibilityHidden(true)
        TextField("Amount", text: $amount, prompt: Text("0.00")).accessibilityLabel("Amount")
          .textFieldStyle(.plain).font(.editorial(44)).monospacedDigit()
          .focused($focus, equals: .amount).minimumScaleFactor(0.6).disabled(draft.fromBank)
          #if os(iOS)
            .keyboardType(.decimalPad)
          #endif
      }
      if !amount.isEmpty && (parse(amount) ?? 0) <= 0 {
        Label("Enter an amount such as 1,250.50.", systemImage: "exclamationmark.circle")
          .font(.callout).foregroundStyle(Color.coral)
      } else if draft.foreign != nil && draft.total > 0 {
        Text("\(draft.total.usd) in US dollars").font(.callout).foregroundStyle(Color.subtle)
      }
      Divider()
      TextField("What was it for?", text: $draft.name, prompt: Text("Groceries, dinner, rent"))
        .accessibilityLabel("What was it for?")
        .textFieldStyle(.plain).font(.title3).focused($focus, equals: .name)
        .frame(minHeight: 36)
        #if os(iOS)
          .textInputAutocapitalization(.sentences).submitLabel(.done)
        #endif
    }.folio()
      .contentShape(Rectangle())
  }

  private func paidBy(_ roster: [TabPerson]) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      if draft.fromBank {
        Label(
          "You, from \(plan.shortCardName(draft.card)). Your bank sets the amount and date.",
          systemImage: "lock"
        ).font(.callout).foregroundStyle(Color.subtle)
          .fixedSize(horizontal: false, vertical: true)
      } else {
        Text("Paid by").font(.headline)
        Wrap {
          ForEach(roster) { person in
            Chip(title: person.name, person: person, selected: draft.payer == person.id) {
              draft.payer = person.id
            }
          }
        }
      }
      if draft.payerIsYou && !draft.fromBank {
        let row =
          type.isAccessibilitySize
          ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout())
        row {
          Text("From")
          if !type.isAccessibilitySize { Spacer() }
          NamePicker("Paid from", selection: $draft.card, shows: plan.shortCardName(draft.card)) {
            Text("Checking").tag(Card.checking)
            Text("Cash").tag(Card.cash)
            Section("Cards") {
              ForEach(plan.cards) { Text(plan.shortCardName($0)).tag($0) }
            }
          }
          #if os(macOS)
            .labelsHidden()
          #endif
        }
        .onChange(of: draft.card) { _, card in
          if !dueEdited { draft.due = ExpenseDraft.usualDue(plan, card: card, date: draft.date) }
        }
        if draft.foreign == nil {
          BankEntryPicker(
            plan: plan,
            charge: Binding(get: { draft.purchase }, set: { draft.bankEntry = $0.bankEntry }),
            amount: $amount)
        }
      }
    }.frame(maxWidth: .infinity, alignment: .leading).folio()
  }

  private func split(_ roster: [TabPerson]) -> some View {
    let others = roster.filter { $0.id != draft.you && draft.people.contains($0.id) }
    let theirName = others.count == 1 ? others[0].name : "They"
    return VStack(alignment: .leading, spacing: 14) {
      Text("Split with").font(.headline)
      Wrap {
        ForEach(roster) { person in
          Chip(
            title: person.name, person: person, selected: draft.people.contains(person.id)
          ) { toggle(person.id) }
        }
        Button {
          naming = true
          focus = .person
        } label: {
          Label("Add", systemImage: "plus").font(.callout.weight(.medium))
            .padding(.horizontal, 12).frame(minHeight: 44).contentShape(Capsule())
        }.buttonStyle(.plain).foregroundStyle(Color.inkAccent)
          .accessibilityLabel("Add someone new")
      }
      if naming || roster.count == 1 { newPerson(roster) }
      if roster.count > 1 {
        Wrap {
          Chip(title: "Split equally", selected: draft.quick == .equal) {
            draft.splitEqually()
            if draft.people == [draft.you], let first = roster.dropFirst().first {
              draft.people.insert(first.id)
            }
          }
          Chip(
            title: theirName == "They" ? "They owe all" : "\(theirName) owes all",
            selected: draft.quick == .they
          ) {
            if others.isEmpty, let first = roster.dropFirst().first {
              draft.people.insert(first.id)
            }
            draft.theyOweAll()
          }
          // Your bank shows you paid, so nobody else did.
          if !draft.fromBank {
            Chip(title: "You owe all", selected: draft.quick == .you) {
              if let person = others.first ?? roster.dropFirst().first {
                draft.youOweAll(person.id)
              }
            }
          }
        }
        Picker(
          "How to split", selection: Binding(get: { draft.mode }, set: { change(to: $0) })
        ) {
          ForEach(ExpenseDraft.Mode.allCases) { Text($0.rawValue).tag($0) }
        }.pickerStyle(.segmented).labelsHidden()
        shares(roster)
      }
    }.frame(maxWidth: .infinity, alignment: .leading).folio()
  }

  private func newPerson(_ roster: [TabPerson]) -> some View {
    let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
    let known =
      roster.first { $0.name.lowercased() == name.lowercased() } ?? book.person(named: name)
    return VStack(alignment: .leading, spacing: 6) {
      HStack {
        TextField("Their name", text: $newName)
          .accessibilityLabel("Their name").textFieldStyle(.paper)
          .focused($focus, equals: .person)
          .onSubmit { addPerson(name, known) }
          #if os(iOS)
            .textInputAutocapitalization(.words).submitLabel(.done)
          #endif
        Button("Add") { addPerson(name, known) }.buttonStyle(.secondary).disabled(name.isEmpty)
      }
      if let known {
        Text("You already know \(known.name), so this adds the same person.").font(.callout)
          .foregroundStyle(Color.subtle)
      }
    }
  }

  private func addPerson(_ name: String, _ known: TabPerson?) {
    guard !name.isEmpty else { return }
    // The badge color they'll have once saved.
    let next = (plan.members.map(\.id).max() ?? 0) + 1 + draft.added.count
    let person = known ?? TabPerson(id: UUID(), name: name, color: next % 6)
    if known == nil { draft.added.append(person) }
    if !draft.people.contains(person.id) { toggle(person.id) }
    newName = ""
    naming = false
    focus = nil
  }

  private func partName(_ person: TabPerson) -> String {
    person.member == Member.owner ? "Your part" : "\(person.name)’s part"
  }

  @ViewBuilder private func shares(_ roster: [TabPerson]) -> some View {
    let sharing = roster.filter { draft.people.contains($0.id) }
    let ready = draft.problem == nil || draft.problem == .name || draft.problem == .nobody
    let amounts = ready ? draft.shares(plan) : [:]
    if draft.mode != .equal || sharing.count > 2 {
      let layout =
        type.isAccessibilitySize
        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
        : AnyLayout(HStackLayout(spacing: 10))
      ForEach(sharing) { person in
        layout {
          VStack(alignment: .leading, spacing: 2) {
            Text(person.name).lineLimit(2)
            if draft.mode == .shares {
              Text(plural(draft.values[person.id, default: 0], "share")).font(.callout)
                .foregroundStyle(Color.subtle).monospacedDigit().accessibilityHidden(true)
            }
          }
          if !type.isAccessibilitySize { Spacer(minLength: 8) }
          switch draft.mode {
          case .equal: EmptyView()
          case .shares:
            Stepper(
              value: Binding(
                get: { draft.values[person.id, default: 0] },
                set: { draft.values[person.id] = $0 }), in: 0...99
            ) {
              Text(partName(person))
            }.labelsHidden()
              .accessibilityValue(plural(draft.values[person.id, default: 0], "share"))
          case .amounts, .percent:
            HStack(spacing: 3) {
              if draft.mode == .amounts && draft.foreign == nil {
                Text("$").foregroundStyle(Color.subtle).accessibilityHidden(true)
              }
              TextField(partName(person), text: part(person.id), prompt: Text("0"))
                .accessibilityLabel(partName(person))
                .multilineTextAlignment(.trailing).textFieldStyle(.paper)
                .monospacedDigit().frame(width: type.isAccessibilitySize ? 180 : 96)
                .focused($focus, equals: .share(person.id))
                #if os(iOS)
                  .keyboardType(.decimalPad)
                #endif
              if draft.mode == .percent { Text("%").foregroundStyle(Color.subtle).fixedSize() }
            }
          }
          if draft.mode != .amounts || draft.foreign != nil {
            Text(amounts[person.id]?.usd ?? "—").monospacedDigit().foregroundStyle(Color.subtle)
              .frame(minWidth: 74, alignment: .trailing)
          }
        }.frame(minHeight: 36)
      }
      if draft.left != 0 && draft.amount > 0 {
        HStack {
          Label(
            draft.sentence(book), systemImage: "exclamationmark.circle"
          ).foregroundStyle(Color.amber).font(.callout.weight(.medium))
          Spacer()
          if draft.left > 0 {
            Button("Split the rest") {
              draft.assignRest()
              refill()
            }
          }
        }
      }
    }
  }

  private var more: some View {
    DisclosureGroup(isExpanded: $details) {
      VStack(alignment: .leading, spacing: 12) {
        DatePicker(
          "Date", selection: $draft.date,
          in: (plan.isDemo ? snapshot : Limits.earliest)...max(plan.today, draft.date),
          displayedComponents: .date
        ).disabled(draft.fromBank)
        .onChange(of: draft.date) { _, date in
          if !dueEdited || draft.due < date {
            draft.due = ExpenseDraft.usualDue(plan, card: draft.card, date: date)
          }
        }
        DatePicker(
          "Pay back by",
          selection: Binding(
            get: { draft.due },
            set: {
              draft.due = $0
              dueEdited = true
            }), in: draft.date...max(plan.limit, draft.due), displayedComponents: .date)
        let events = ledgers.filter { book.you(in: $0) != nil }
        if !events.isEmpty {
          LabeledContent("Event") {
            NamePicker(
              "Event", selection: $draft.event,
              shows: events.first { $0.id == draft.event }?.name ?? "None"
            ) {
              Text("None").tag(UUID?.none)
              ForEach(events) { Text($0.name).tag(Optional($0.id)) }
            }.labelsHidden()
          }
        }
        LabeledContent("Currency") {
          TextField("USD", text: $draft.currency)
            .accessibilityLabel("Currency").multilineTextAlignment(.trailing)
            .frame(width: 80).autocorrectionDisabled().textFieldStyle(.paper)
            #if os(iOS)
              .textInputAutocapitalization(.characters)
            #endif
        }.disabled(draft.fromBank)
        if draft.foreign != nil {
          LabeledContent("1 \(draft.currency.uppercased()) in dollars") {
            TextField("1.0000", text: $rate)
              .accessibilityLabel("Exchange rate").multilineTextAlignment(.trailing)
              .frame(width: 100).textFieldStyle(.paper).monospacedDigit()
              #if os(iOS)
                .keyboardType(.decimalPad)
              #endif
          }
        }
        TextField("Note, only for you", text: $draft.note, axis: .vertical)
          .accessibilityLabel("Note, only for you")
          .textFieldStyle(.paper)
      }.padding(.top, 12)
    } label: {
      VStack(alignment: .leading, spacing: 3) {
        Text("More details").font(.headline)
        Text(summary.tied).font(.callout).foregroundStyle(Color.subtle)
      }.multilineTextAlignment(.leading).frame(minHeight: 44)
    }.folio()
  }

  private var summary: String {
    let event = ledgers.first { $0.id == draft.event }?.name
    return [
      cal.isDate(draft.date, inSameDayAs: plan.today) ? "Today" : draft.date.brief,
      "Pay back by \(draft.due.brief)", event,
    ].compactMap { $0 }.joined(separator: " · ")
  }

  private var footer: some View {
    let problem = draft.problem
    return VStack(alignment: .leading, spacing: 12) {
      VStack(alignment: .leading, spacing: 4) {
        Text(draft.sentence(book))
          .font(.headline).foregroundStyle(
            problem == nil || problem == .name ? Color.primary : Color.subtle
          )
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityAddTraits(.updatesFrequently)
        if problem == .name {
          Text("Add what it was for to save.").font(.callout).foregroundStyle(Color.subtle)
            .fixedSize(horizontal: false, vertical: true)
        } else if let row = draft.unmatched(plan) {
          Label(
            "\(row.title) in your bank no longer matches this, so both will count.",
            systemImage: "exclamationmark.circle"
          ).font(.callout).foregroundStyle(Color.amber)
            .fixedSize(horizontal: false, vertical: true)
        } else if let twin = draft.twin(plan) {
          Label(
            "\(twin.name) for the same amount is already saved on \(twin.date.brief).",
            systemImage: "exclamationmark.circle"
          ).font(.callout).foregroundStyle(Color.amber)
            .fixedSize(horizontal: false, vertical: true)
          if let charge = twin.charge {
            Button("Split that one instead") { use(ExpenseDraft(plan, splitting: charge)) }
              .buttonStyle(.secondary)
          }
        }
      }
      ButtonRow(.edges) {
        Button { dismiss() } label: { Text("Cancel").tappable() }.keyboardShortcut(.cancelAction)
        Button("Save", action: save).buttonStyle(.primary)
          .keyboardShortcut(.defaultAction).disabled(problem != nil)
      }.controlSize(.large)
    }.padding(18)
  }

  private func toggle(_ person: UUID) {
    if draft.people.contains(person) {
      draft.people.remove(person)
      draft.values[person] = nil
      typed[person] = nil
    } else {
      draft.people.insert(person)
      if draft.mode == .shares { draft.values[person] = 1 }
    }
  }

  private func change(to mode: ExpenseDraft.Mode) {
    draft.change(to: mode)
    refill()
  }
  private func refill() { typed = draft.values.mapValues(raw) }

  private func part(_ person: UUID) -> Binding<String> {
    Binding(
      get: { typed[person] ?? "" },
      set: { text in
        typed[person] = text
        draft.values[person] = max(0, parse(text) ?? 0)
      })
  }

  private func exchange(_ text: String) -> Int {
    let clean = text.replacingOccurrences(of: ",", with: ".")
    guard let value = Double(clean), value > 0, value < 1000 else { return 0 }
    return Int((value * 10000).rounded())
  }

  private func save() {
    guard draft.problem == nil else { return }
    // Say what happened before the save changes who is on the list.
    var message = draft.sentence(book)
    // The page shows the whole balance, which can go the other way.
    if message.contains("$") {
      message = "For this, " + (message.hasPrefix("You ") ? "y" + message.dropFirst() : message)
    }
    var next = (plan, ledgers)
    draft.save(to: &next.0, &next.1)
    plan = next.0
    if draft.event != nil { ledgers = next.1 }
    notice = "\(draft.name.trimmingCharacters(in: .whitespacesAndNewlines)) saved. \(message)"
    dismiss()
  }

  private func remove() {
    if draft.original != nil {
      plan.removeActivity(draft.id)
    } else {
      plan.expenses.removeAll { $0.id == draft.id }
    }
    notice = "\(draft.name) removed."
    dismiss()
  }
}
