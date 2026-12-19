import SwiftUI

// Sample rates for the currency shortcuts. They are examples to edit, not live rates.
private let eventsCurrencies: [(code: String, rate: Int)] = [
  ("USD", 10000), ("EUR", 11000), ("GBP", 12700), ("CAD", 7300), ("JPY", 67), ("MXN", 500),
]

// Add or change one entry in a group ledger: an expense, a planned cost, a
// refund or a repayment between two people.
struct EntryEditor: View {
  @Environment(AppModel.self) private var model
  @Environment(\.deck) private var deck
  let ledgerID: UUID
  @State private var draft: Entry
  init(ledgerID: UUID, entry: Entry) {
    self.ledgerID = ledgerID
    _draft = State(initialValue: entry)
  }

  private var ledger: Ledger? { model.ledgers.first { $0.id == ledgerID } }
  private var people: [Member] { ledger?.people ?? [] }
  private var ids: Set<Int> { ledger?.ids ?? [] }
  private var exists: Bool { ledger?.entries.contains { $0.id == draft.id } ?? false }
  private var foreign: Bool { draft.currency.uppercased() != "USD" }
  private var code: String { draft.currency.isEmpty ? "USD" : draft.currency.uppercased() }

  var body: some View {
    let valid = draft.valid(ids)
    SheetScaffold(
      exists ? "Edit entry" : draft.kind == .transfer ? "Record repayment" : "New entry",
      subtitle: ledger.map { "In \($0.name)" } ?? "This event is no longer available.",
      icon: draft.kind.eventsIcon, tone: draft.kind.eventsTone, width: 560,
      primary: SheetAction("Save", enabled: valid && ledger != nil) { save() },
      destructive: exists ? SheetAction("Delete") { remove() } : nil
    ) {
      if ledger == nil {
        Callout("Open the event again", message: "It was removed, so this entry cannot be saved.", tone: .coral)
      } else {
        form(valid: valid)
      }
    }
    .onChange(of: draft.currency) { _, value in
      if value.uppercased() == "USD" { draft.exchange = 10000 }
    }
    .onChange(of: draft.kind) { _, kind in
      guard let ledger else { return }
      if kind != .transfer && draft.weights.isEmpty { draft.weights = ledger.newEntry().weights }
      if kind == .transfer && (!ledger.ids.contains(draft.recipient) || draft.recipient == draft.payer) {
        draft.recipient = ledger.people.first { $0.id != draft.payer }?.id ?? draft.recipient
      }
    }
    .onChange(of: draft.payer) { _, payer in
      if draft.kind == .transfer && draft.recipient == payer {
        draft.recipient = people.first { $0.id != payer }?.id ?? draft.recipient
      }
    }
    .accessibilityIdentifier("sheet.entry")
  }

  // MARK: Form

  @ViewBuilder private func form(valid: Bool) -> some View {
    EventsChoiceTiles(
      label: "Entry type", selection: $draft.kind,
      options: EntryKind.allCases.map {
        .init(value: $0, title: $0.rawValue, icon: $0.eventsIcon, tone: $0.eventsTone)
      },
      columns: deck == .desk ? 4 : 2
    )
    .accessibilityIdentifier("entry.kind")
    DateRow(
      "Date", date: $draft.date,
      range: min(draft.date, snapshot.plus(-1095))...max(draft.date, snapshot.plus(1095)))
    TextEntry("Description", text: $draft.name, prompt: draft.kind == .transfer ? "Settlement" : "What was it for")
      .accessibilityIdentifier("entry.name")
    amountRow
    if foreign { rate }
    EventsPersonChoice(
      label: draft.kind == .refund ? "Refund received by" : "Paid by", people: people,
      selection: $draft.payer)
    if draft.kind == .transfer {
      EventsPersonChoice(
        label: "To", people: people, selection: $draft.recipient, disabled: [draft.payer])
      Callout(
        "No money moves",
        message: "Repayments adjust balances only. Record one after the real payment happens somewhere else.",
        tone: .sea, icon: "lock.fill")
    } else {
      if draft.kind != .refund {
        NumberField(
          "Payer treats the group (\(code))", value: $draft.treat, places: 2, prefix: foreign ? nil : "$",
          suffix: foreign ? code : nil,
          hint: "A part the payer covers alone. The rest is split by the shares below."
        )
        .accessibilityIdentifier("entry.treat")
      }
      shares(valid: valid)
    }
    totalBox
    ToggleRow(
      "Include in ledger",
      subtitle: draft.included ? "Counts toward the totals and balances." : "Kept on the list but not counted.",
      isOn: $draft.included, tone: draft.kind.eventsTone
    )
    .accessibilityIdentifier("entry.include")
    if !valid {
      Callout(
        "Not ready to save yet",
        message: "Enter a name, positive amount and 3-letter currency. Check the rate, people, shares and treat.",
        tone: .sun
      )
      .accessibilityIdentifier("entry.invalid")
    } else if draft.kind == .estimate {
      Callout(
        "A planned cost",
        message: "Planned costs count toward budget only. Change to Expense when paid.",
        tone: .sun, icon: "hourglass")
    }
  }

  // MARK: Amount and currency

  private var amountRow: some View {
    VStack(alignment: .leading, spacing: Space.s) {
      HStack(alignment: .top, spacing: Space.m) {
        NumberField(
          "Amount", value: $draft.amount, places: 2, prefix: foreign ? nil : "$",
          suffix: foreign ? code : nil
        )
        .accessibilityIdentifier("entry.amount")
        TextEntry(
          "Currency", text: Binding(get: { draft.currency }, set: { draft.currency = clean($0) }),
          prompt: "USD"
        )
        .frame(width: 104).accessibilityIdentifier("entry.currency")
      }
      FlowRow(spacing: 6, lineSpacing: 6) {
        ForEach(eventsCurrencies, id: \.code) { item in
          let on = code == item.code
          Button {
            withAnimation(.snappy) {
              draft.currency = item.code
              draft.exchange = item.rate
            }
          } label: {
            Text(item.code).font(.system(.footnote, design: .rounded).weight(.semibold))
              .foregroundStyle(on ? Tone.dusk.ink : Palette.ink2).padding(.horizontal, 11)
              .frame(minHeight: deck == .desk ? 28 : 36)
              .background(Capsule().fill(on ? Tone.dusk.wash : .clear))
              .overlay(Capsule().strokeBorder(on ? Tone.dusk.fill.opacity(0.6) : Palette.line))
              .contentShape(Capsule())
          }
          .buttonStyle(.plain).accessibilityLabel("Use \(item.code)")
          .accessibilityAddTraits(on ? .isSelected : [])
        }
      }
    }
  }

  private var rate: some View {
    NumberField(
      "USD per unit", value: $draft.exchange, places: 4, range: 0...9_999_999,
      prefix: "1 \(code) = $",
      hint: "Shortcuts use sample rates. Type the rate you were charged."
    )
    .accessibilityIdentifier("entry.rate")
    .transition(.opacity.combined(with: .move(edge: .top)))
  }

  private func clean(_ text: String) -> String {
    String(text.uppercased().filter { $0.isASCII && $0.isLetter }.prefix(3))
  }

  // MARK: Shares

  @ViewBuilder private func shares(valid: Bool) -> some View {
    let split = draft.allocation
    VStack(alignment: .leading, spacing: Space.m) {
      HStack(alignment: .firstTextBaseline) {
        VStack(alignment: .leading, spacing: 2) {
          Text("Share weights").font(Typo.cardTitle).foregroundStyle(Palette.ink)
            .accessibilityAddTraits(.isHeader)
          Text("Use 1 for a full share, 0.5 for half or 0 to leave someone out.")
            .font(Typo.small).foregroundStyle(Palette.ink2)
            .fixedSize(horizontal: false, vertical: true)
        }
        Spacer(minLength: Space.s)
        Button("Split equally") {
          withAnimation(.snappy) { draft.weights = ledger?.newEntry().weights ?? [:] }
        }
        .buttonStyle(.puffin(.secondary, compact: true)).accessibilityIdentifier("entry.splitEqually")
      }
      ForEach(people) { person in
        HStack(alignment: .bottom, spacing: Space.m) {
          Avatar(person, size: 34).padding(.bottom, 7)
          NumberField(
            person.name,
            value: Binding(
              get: { draft.weights[person.id, default: 0] }, set: { draft.weights[person.id] = $0 }),
            places: 2, range: 0...100000
          )
          VStack(alignment: .trailing, spacing: 1) {
            if valid {
              Money(split[person.id, default: 0], size: .body, tone: person.tone, weight: .bold)
            } else {
              Text("—").font(Typo.round(.body)).foregroundStyle(Palette.ink3)
            }
          }
          .frame(width: 96, alignment: .trailing).padding(.bottom, 12)
          .accessibilityLabel(
            "\(person.name) pays \(valid ? split[person.id, default: 0].usd : "nothing yet")")
        }
      }
      if valid {
        SplitBar(amounts: split, members: people, legend: false)
          .accessibilityHidden(true)
      }
    }
    .well()
  }

  // MARK: Total

  private var totalBox: some View {
    VStack(spacing: Space.s) {
      if foreign {
        LedgerLine("Exchange rate", text: "1 \(code) = $\(decimalText(draft.exchange, 4))")
      }
      if draft.treat > 0 && draft.kind != .refund && draft.kind != .transfer {
        LedgerLine("Payer's treat", draft.usd(draft.treat))
      }
      LedgerLine(
        draft.kind == .refund ? "Refund in USD" : "Total in USD", draft.total, strong: true,
        tone: draft.kind == .refund ? .kelp : nil
      )
      .accessibilityIdentifier("entry.total")
    }
    .well(draft.kind.eventsTone)
  }

  // MARK: Actions

  private func save() {
    guard let index = model.ledgers.firstIndex(where: { $0.id == ledgerID }) else { return }
    var entry = draft
    entry.name = entry.name.trimmingCharacters(in: .whitespacesAndNewlines)
    entry.currency = entry.currency.uppercased()
    let existed = model.ledgers[index].entries.contains { $0.id == entry.id }
    model.checkpoint()
    model.ledgers[index].save(entry)
    model.ledgerID = ledgerID
    let updated = model.ledgers[index]
    let detail: String
    if entry.kind == .transfer {
      detail = "\(updated.person(entry.payer)) paid \(updated.person(entry.recipient)) \(entry.total.usd). Balances updated."
    } else {
      detail = "\(updated.name) has now cost \(updated.spent.usd)."
    }
    model.say(existed ? "Saved \(entry.name)" : "Added \(entry.name)", detail, undo: true)
  }

  private func remove() {
    guard let index = model.ledgers.firstIndex(where: { $0.id == ledgerID }) else { return }
    let name = draft.name.isEmpty ? "the entry" : draft.name
    model.checkpoint()
    let id = draft.id
    model.ledgers[index].entries.removeAll { $0.id == id }
    model.say("Removed \(name)", "Totals and balances updated.", tone: .neutral, icon: "trash.circle.fill", undo: true)
  }
}
