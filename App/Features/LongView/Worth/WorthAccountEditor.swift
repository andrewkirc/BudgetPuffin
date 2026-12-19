import SwiftUI

// Add or edit an account: its owner, type, balance, set-aside, savings target
// and, for invested accounts, the holdings priced by hand.
struct AccountEditor: View {
  @Environment(AppModel.self) private var model
  @Environment(\.deck) private var deck
  @State private var draft: Account
  @State private var confirming = false
  init(account: Account) {
    _draft = State(initialValue: account)
  }
  private var exists: Bool { model.finances.accounts.contains { $0.id == draft.id } }
  private var trimmed: String { draft.name.trimmingCharacters(in: .whitespacesAndNewlines) }
  // The same rules as the first prototype, each said in words.
  private var problems: [String] {
    var list = [String]()
    if trimmed.isEmpty { list.append("Give the account a name.") }
    if draft.kind == .cash && draft.locked > draft.balance {
      list.append("The set-aside is more than the balance.")
    }
    if !draft.holdings.isEmpty && !draft.kind.invested {
      list.append("Remove the holdings before changing the type.")
    }
    if draft.holdings.contains(where: { $0.symbol.trimmingCharacters(in: .whitespaces).isEmpty || $0.units <= 0 }) {
      list.append("Each holding needs a symbol and a number of units.")
    }
    return list
  }
  private var title: String {
    if exists { return "Edit account" }
    return draft.target > 0 ? "Add goal" : "Add account"
  }
  var body: some View {
    SheetScaffold(
      title,
      subtitle: exists
        ? "Changes flow into net worth, goals and the safety net."
        : "Name it, choose who owns it and what kind it is.",
      icon: draft.kind.worthIcon, tone: draft.kind.worthTone, width: 580,
      primary: SheetAction("Save", enabled: problems.isEmpty) { save() },
      destructive: exists ? SheetAction("Delete…", closes: false) { confirming = true } : nil
    ) {
      summary
      TextEntry("Name", text: $draft.name, prompt: "Account or goal name")
        .accessibilityIdentifier("account.name")
      if model.plan.members.count > 1 { ownerPicker }
      ChoiceField(
        "Type", selection: $draft.kind,
        options: AssetKind.allCases.map { ($0, $0.rawValue) },
        hint: draft.kind.invested ? "Investments and retirement can hold priced holdings." : nil
      )
      .accessibilityIdentifier("account.kind")
      AmountField(
        draft.holdings.isEmpty ? "Balance" : "Additional balance", cents: $draft.balance,
        hint: draft.holdings.isEmpty ? nil : "Cash held beside the holdings below."
      )
      .accessibilityIdentifier("account.balance")
      if draft.kind == .cash {
        AmountField(
          "Set aside from emergency use", cents: $draft.locked,
          hint: "Stays in net worth, but the safety net will not count it.")
          .accessibilityIdentifier("account.locked")
        if draft.locked > draft.balance {
          Callout(
            "Set-asides exceed the balance",
            message: "Lower the set-aside to \(draft.balance.usd) or less.", tone: .coral)
        }
      }
      AmountField(
        "Savings target", cents: $draft.target,
        hint: "Zero turns the goal off and keeps the account."
      )
      .accessibilityIdentifier("account.target")
      if draft.kind.invested || !draft.holdings.isEmpty { holdings }
      if !problems.isEmpty && !(problems.count == 1 && trimmed.isEmpty && !exists) {
        VStack(alignment: .leading, spacing: 4) {
          ForEach(problems, id: \.self) { problem in
            Label(problem, systemImage: "exclamationmark.circle.fill")
              .font(Typo.small).foregroundStyle(Tone.coral.ink)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
        .accessibilityElement(children: .combine)
      }
    }
    .modifier(WorthDeleteConfirm(isPresented: $confirming, title: "Delete \(trimmed.isEmpty ? "this account" : trimmed)?") {
      remove()
    })
    .accessibilityIdentifier("sheet.account")
  }

  // The total, shown first so every change is felt.
  private var summary: some View {
    HStack(alignment: .center, spacing: Space.m) {
      VStack(alignment: .leading, spacing: 2) {
        Overline("Account total", tone: draft.kind.worthTone)
        Money(draft.value, size: .large)
      }
      Spacer(minLength: Space.s)
      VStack(alignment: .trailing, spacing: 4) {
        if draft.kind == .cash {
          Text("\(draft.available.usd) for emergencies").font(Typo.small)
            .foregroundStyle(Palette.ink2).multilineTextAlignment(.trailing)
        }
        if draft.target > 0 {
          Text(draft.gap == 0 ? "Goal funded" : "\(draft.gap.usd) to the goal")
            .font(Typo.small).foregroundStyle(draft.gap == 0 ? Tone.kelp.ink : Palette.ink2)
            .multilineTextAlignment(.trailing)
          WorthProgress(value: draft.value, target: draft.target, tone: draft.gap == 0 ? .kelp : .dusk, height: 6)
            .frame(width: 120)
        }
      }
    }
    .well(draft.kind.worthTone, padding: Space.m + 2)
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("account.total")
  }

  private var ownerPicker: some View {
    VStack(alignment: .leading, spacing: 5) {
      Text("Owner").font(.system(.footnote, design: .rounded).weight(.semibold))
        .foregroundStyle(Palette.ink2)
      FlowRow(spacing: 8, lineSpacing: 8) {
        ForEach(model.plan.members) { member in
          PersonToggle(member: member, isOn: draft.owner == member.id) {
            withAnimation(.snappy) { draft.owner = member.id }
          }
        }
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("account.owner")
  }

  // MARK: Holdings

  private var holdings: some View {
    VStack(alignment: .leading, spacing: Space.s) {
      HStack {
        VStack(alignment: .leading, spacing: 2) {
          Text("Holdings").font(Typo.cardTitle).foregroundStyle(Palette.ink)
          Text(
            draft.kind.invested
              ? "Enter prices by hand. Holdings add to the balance."
              : "Remove holdings before changing the type."
          )
          .font(Typo.small).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
        }
        Spacer()
        Button {
          withAnimation(.snappy) { draft.holdings.append(Holding(symbol: "", units: 0, price: 0)) }
        } label: {
          Label("Add holding", systemImage: "plus")
        }
        .buttonStyle(.puffin(.secondary, compact: true)).disabled(!draft.kind.invested)
        .accessibilityIdentifier("account.addHolding")
      }
      ForEach($draft.holdings) { $holding in
        HoldingRow(holding: $holding) {
          withAnimation(.snappy) { draft.holdings.removeAll { $0.id == holding.id } }
        }
        .transition(.opacity.combined(with: .move(edge: .top)))
      }
    }
    .padding(.top, 2)
  }

  // MARK: Writing

  private func save() {
    var account = draft
    account.name = trimmed
    account.holdings = account.holdings.map {
      var h = $0
      h.symbol = h.symbol.trimmingCharacters(in: .whitespaces).uppercased()
      return h
    }
    model.checkpoint()
    let added = !exists
    if let i = model.finances.accounts.firstIndex(where: { $0.id == account.id }) {
      model.finances.accounts[i] = account
    } else {
      model.finances.accounts.append(account)
    }
    var detail = "Net worth is now \(model.statement.worth.usd)."
    if account.target > 0 {
      detail += account.gap == 0 ? " The goal is funded." : " \(account.gap.usd) to go on the goal."
    }
    model.say(added ? "Added \(account.name)" : "Saved \(account.name)", detail, undo: true)
  }
  private func remove() {
    let name = trimmed.isEmpty ? "the account" : trimmed
    model.checkpoint()
    model.finances.accounts.removeAll { $0.id == draft.id }
    model.say(
      "Deleted \(name)", "Net worth is now \(model.statement.worth.usd).", tone: .neutral,
      icon: "trash.circle.fill", undo: true)
  }
}

// One priced holding: symbol, units to six places, a manual price and its value.
private struct HoldingRow: View {
  @Binding var holding: Holding
  let remove: () -> Void
  @Environment(\.deck) private var deck
  var body: some View {
    let symbol = Binding(get: { holding.symbol }, set: { holding.symbol = $0.uppercased() })
    VStack(alignment: .leading, spacing: Space.s) {
      if deck == .desk {
        HStack(alignment: .bottom, spacing: Space.s) {
          TextEntry("Symbol", text: symbol, prompt: "VT").frame(width: 92)
          units
          price
          value.frame(width: 104, alignment: .trailing).padding(.bottom, 8)
          IconButton("minus.circle", label: "Remove \(holding.symbol.isEmpty ? "holding" : holding.symbol)", tone: .coral, filled: false, action: remove)
            .padding(.bottom, 2)
        }
      } else {
        HStack(alignment: .bottom, spacing: Space.s) {
          TextEntry("Symbol", text: symbol, prompt: "VT")
          IconButton("minus.circle", label: "Remove \(holding.symbol.isEmpty ? "holding" : holding.symbol)", tone: .coral, filled: false, action: remove)
            .padding(.bottom, 2)
        }
        HStack(alignment: .top, spacing: Space.s) {
          units
          price
        }
        HStack {
          Text("Value").font(Typo.small).foregroundStyle(Palette.ink2)
          Spacer()
          value
        }
      }
    }
    .well()
    .accessibilityElement(children: .contain)
    .accessibilityLabel(holding.symbol.isEmpty ? "New holding" : holding.symbol)
  }
  private var units: some View {
    NumberField("Units", value: $holding.units, places: 6, range: 0...999_999_999_999)
  }
  private var price: some View {
    NumberField("Price", value: $holding.price, places: 2, range: 0...99_999_999, prefix: "$")
  }
  private var value: some View {
    Money(holding.value, size: .body, weight: .semibold)
      .accessibilityLabel("Value \(holding.value.usd)")
  }
}
