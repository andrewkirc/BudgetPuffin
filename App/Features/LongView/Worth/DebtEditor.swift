import SwiftUI

// A loan, or the payoff terms for one card's posted balance.
struct DebtEditor: View {
  @Environment(AppModel.self) private var model
  @State private var draft: Debt
  @State private var confirming = false
  init(debt: Debt) {
    _draft = State(initialValue: debt)
  }
  private var exists: Bool { draft.card == nil && model.finances.debts.contains { $0.id == draft.id } }
  private var trimmed: String { draft.name.trimmingCharacters(in: .whitespacesAndNewlines) }
  private var title: String {
    if draft.card != nil { return draft.name }
    return exists ? "Edit debt" : "Add debt"
  }
  var body: some View {
    SheetScaffold(
      title,
      subtitle: draft.card != nil
        ? "Payoff terms for this card. They model the posted balance only."
        : "A loan or a separate revolving account. Cards and the mortgage already count in net worth.",
      icon: draft.card != nil ? "creditcard.fill" : "arrow.down.right.circle.fill",
      tone: draft.card.map { Palette.tone(for: $0) } ?? .coral, width: 520,
      primary: SheetAction("Save", enabled: !trimmed.isEmpty) { save() },
      destructive: exists ? SheetAction("Delete…", closes: false) { confirming = true } : nil
    ) {
      if let card = draft.card {
        HStack(alignment: .center, spacing: Space.m) {
          VStack(alignment: .leading, spacing: 2) {
            Overline("Posted balance", tone: Palette.tone(for: card))
            Money(draft.amount, size: .large)
          }
          Spacer()
          Text("From card activity. Pending holds are left out.")
            .font(Typo.small).foregroundStyle(Palette.ink2).multilineTextAlignment(.trailing)
            .frame(maxWidth: 200, alignment: .trailing)
        }
        .well(Palette.tone(for: card), padding: Space.m + 2)
        .accessibilityElement(children: .combine)
      } else {
        TextEntry("Name", text: $draft.name, prompt: "Auto loan").accessibilityIdentifier("debt.name")
        if model.plan.members.count > 1 { ownerPicker }
        AmountField("Outstanding", cents: $draft.amount).accessibilityIdentifier("debt.amount")
      }
      NumberField(
        "APR", value: $draft.apr, places: 2, range: 0...10000, suffix: "%",
        hint: "Fixed yearly rate. Interest is charged monthly."
      )
      .accessibilityIdentifier("debt.apr")
      HStack(alignment: .top, spacing: Space.s) {
        AmountField("Regular monthly payment", cents: $draft.payment)
          .accessibilityIdentifier("debt.payment")
        AmountField("Extra each month", cents: $draft.extra).accessibilityIdentifier("debt.extra")
      }
      AmountField(
        "Credit limit", cents: $draft.limit, hint: "Optional. Shows how much of the limit is used.")
      result
    }
    .modifier(WorthDeleteConfirm(isPresented: $confirming, title: "Delete \(trimmed.isEmpty ? "this debt" : trimmed)?") {
      remove()
    })
    .accessibilityIdentifier("sheet.debt")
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
    .accessibilityIdentifier("debt.owner")
  }

  // The payoff updates as each number changes.
  @ViewBuilder private var result: some View {
    let monthly = draft.payment + draft.extra
    if let outcome = draft.payoff(monthly) {
      VStack(alignment: .leading, spacing: 6) {
        Overline("With \(monthly.usd) a month", tone: .kelp)
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
          Text(outcome.months == 0 ? "Already clear" : "Clears in \(worthDuration(outcome.months))")
            .font(.system(.title3, design: .rounded).weight(.bold)).foregroundStyle(Palette.ink)
          Spacer(minLength: Space.s)
          Money(outcome.interest, size: .title, tone: .coral).fixedSize()
          Text("interest").font(Typo.small).foregroundStyle(Palette.ink2)
        }
        Text(
          outcome.months == 0
            ? "Nothing is owed."
            : outcome.months == 1 ? "One monthly payment." : "\(outcome.months) monthly payments."
        )
        .font(Typo.small).foregroundStyle(Palette.ink2)
        if draft.extra > 0, let base = draft.payoff(draft.payment) {
          Label(
            "The extra saves \(base.months - outcome.months) months and \((base.interest - outcome.interest).usd).",
            systemImage: "leaf.fill"
          )
          .font(Typo.small).foregroundStyle(Tone.kelp.ink).fixedSize(horizontal: false, vertical: true)
        }
        if draft.limit > 0 {
          Text("Uses \(decimalText(debtUtilization(draft)))% of the \(draft.limit.usd) limit.")
            .font(Typo.small).foregroundStyle(Palette.ink2)
        }
      }
      .well(.kelp, padding: Space.m + 2)
      .accessibilityElement(children: .combine)
      .accessibilityIdentifier("debt.result")
    } else {
      let interest = Int((Double(draft.amount) * Double(draft.apr) / 120000).rounded())
      Callout(
        "Does not pay off within 100 years",
        message: "The first month adds \(interest.usd) in interest. Raise the payment above that to make progress.",
        tone: .coral
      )
      .accessibilityIdentifier("debt.result")
    }
  }

  private func save() {
    var debt = draft
    debt.name = trimmed
    let added = debt.card == nil && !exists
    model.checkpoint()
    if let card = debt.card {
      model.finances.cardPlans[card] = debt
    } else if let i = model.finances.debts.firstIndex(where: { $0.id == debt.id }) {
      model.finances.debts[i] = debt
    } else {
      model.finances.debts.append(debt)
    }
    let detail =
      debt.payoff(debt.payment + debt.extra).map {
        "Clears in \(worthDuration($0.months)) with \($0.interest.usd) in interest."
      } ?? "At this payment it never clears."
    model.say(
      added ? "Added \(debt.name)" : "Saved \(debt.name)", detail,
      tone: debt.payoff(debt.payment + debt.extra) == nil ? .coral : .kelp, undo: true)
  }
  private func remove() {
    let name = trimmed.isEmpty ? "the debt" : trimmed
    model.checkpoint()
    model.finances.debts.removeAll { $0.id == draft.id }
    model.say(
      "Deleted \(name)", "Net worth is now \(model.statement.worth.usd).", tone: .neutral,
      icon: "trash.circle.fill", undo: true)
  }
}

// Balance as a share of the limit, in basis points for two-decimal display.
func debtUtilization(_ debt: Debt) -> Int {
  debt.limit > 0 ? Int((Double(debt.amount) * 10000 / Double(debt.limit)).rounded()) : 0
}
