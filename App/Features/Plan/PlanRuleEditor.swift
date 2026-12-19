import SwiftUI

// Add or change one planned expense. A minus amount makes a credit. The
// result line updates as you type: dates still to come, minus any a charge
// already paid for, times the amount.
struct RuleEditor: View {
  let rule: Rule
  @Environment(AppModel.self) private var model
  @State private var draft: Rule
  init(rule: Rule) {
    self.rule = rule
    _draft = State(initialValue: rule)
  }
  private var existing: Bool { model.plan.rules.contains { $0.id == rule.id } }
  private var named: Bool { !draft.name.trimmingCharacters(in: .whitespaces).isEmpty }
  private var ordered: Bool { draft.frequency == .once || draft.start <= draft.until }
  // The rule as it would be saved.
  private var saved: Rule {
    var r = draft
    r.name = r.name.trimmingCharacters(in: .whitespaces)
    if r.frequency == .once { r.until = horizon }
    return r
  }
  var body: some View {
    let plan = model.plan
    let dates = remaining(in: plan)
    let count = draft.active ? dates.count : 0
    let total = count * draft.amount
    let after: Plan = {
      var p = plan
      if let i = p.rules.firstIndex(where: { $0.id == rule.id }) { p.rules[i] = saved } else { p.rules.append(saved) }
      return p
    }()
    let change = after.remaining - plan.remaining
    let credit = draft.amount < 0
    SheetScaffold(
      existing ? "Edit planned expense" : "Plan an expense",
      subtitle: credit
        ? "A credit adds back to your spending money on its date."
        : "Money for this is held back from your daily number until the charge arrives.",
      icon: credit ? "arrow.uturn.backward.circle.fill" : "calendar.badge.clock",
      tone: credit ? .kelp : .sun, width: 540,
      primary: SheetAction("Save", enabled: named && draft.amount != 0 && ordered) {
        let r = saved
        model.act(
          r.name, r.active ? "\(count) \(count == 1 ? "date" : "dates") in this budget, \(total.usd) in all." : "Saved and paused. Nothing is reserved.",
          tone: .sun, icon: "calendar.badge.checkmark"
        ) { plan in
          if let i = plan.rules.firstIndex(where: { $0.id == r.id }) { plan.rules[i] = r } else { plan.rules.append(r) }
        }
      },
      destructive: existing
        ? SheetAction("Remove") {
          let id = rule.id
          let name = rule.name
          model.act("Removed \(name)", "Its remaining dates are released.", tone: .neutral, icon: "trash.circle.fill") { plan in
            plan.rules.removeAll { $0.id == id }
          }
        } : nil
    ) {
      result(count: count, total: total, change: change, dates: dates, credit: credit)
      TextEntry("Name", text: $draft.name, prompt: "Groceries, a trip, a renewal")
        .accessibilityIdentifier("rule.name")
      AmountField(
        "Amount", cents: $draft.amount, allowNegative: true,
        hint: "Use a minus for a credit, such as a refund or an installment adjustment.")
        .accessibilityIdentifier("rule.amount")
      ChoiceField(
        "Repeat", selection: $draft.frequency,
        options: Frequency.allCases.map { (value: $0, title: $0.rawValue) })
        .accessibilityIdentifier("rule.repeat")
      DateRow(draft.frequency == .once ? "Date" : "First date", date: $draft.start)
      if draft.frequency != .once {
        DateRow("Last date", date: $draft.until)
        if !ordered {
          Text("The first date must come before the last date.").font(Typo.small)
            .foregroundStyle(Tone.coral.ink)
        }
      }
      ToggleRow(
        "Include in budget",
        subtitle: draft.active ? "Reserved from your spending money." : "Paused. Its remaining amount is released.",
        isOn: $draft.active, tone: .sun)
        .accessibilityIdentifier("rule.active")
    }
    .onChange(of: draft.start) { _, start in
      if draft.until < start { draft.until = start }
    }
    .accessibilityIdentifier("sheet.rule")
  }

  // Dates still to come in the window, minus any a charge already paid for.
  private func remaining(in plan: Plan) -> [Date] {
    let taken = Set(plan.charges.compactMap(\.match))
    var counted = saved
    counted.active = true
    return counted.dates(through: plan.end).filter {
      !taken.contains(Booking(id: counted.id, date: $0, name: counted.name, amount: counted.amount).key)
    }
  }

  private func result(count: Int, total: Int, change: Int, dates: [Date], credit: Bool) -> some View {
    var all = saved
    all.active = true
    let paid = all.dates(through: model.plan.end).count - dates.count
    return VStack(alignment: .leading, spacing: Space.s) {
      HStack(alignment: .firstTextBaseline, spacing: Space.s) {
        VStack(alignment: .leading, spacing: 2) {
          Overline(credit ? "Credit through \(model.plan.end.monthDay)" : "Reserved through \(model.plan.end.monthDay)", tone: credit ? .kelp : .sun)
          Text("\(count) remaining × \(planSigned(draft.amount))")
            .font(Typo.round(.body, .semibold)).monospacedDigit().foregroundStyle(Palette.ink)
        }
        Spacer(minLength: Space.s)
        Money(total, size: .large, tone: credit ? .kelp : nil).fixedSize()
          .accessibilityIdentifier("rule.total")
      }
      .accessibilityElement(children: .combine)
      .accessibilityLabel("\(count) remaining times \(draft.amount.usd) equals \(total.usd)")
      if !dates.isEmpty && draft.active {
        FlowRow(spacing: 5, lineSpacing: 5) {
          ForEach(dates.prefix(6), id: \.self) { Chip($0.monthDay, tone: credit ? .kelp : .sun) }
          if dates.count > 6 { Chip("+\(dates.count - 6) more", tone: .neutral, style: .outline) }
        }
      }
      if paid > 0 {
        Label(
          paid == 1 ? "1 date was already paid by a charge, so it is not reserved again." : "\(paid) dates were already paid by charges, so they are not reserved again.",
          systemImage: "link"
        )
        .font(Typo.small).foregroundStyle(Palette.ink2).labelStyle(PlanNoteLabel(tone: .kelp))
        .fixedSize(horizontal: false, vertical: true)
      }
      if draft.amount == 0 {
        Text("Enter an amount to see what it holds back.").font(Typo.small).foregroundStyle(Palette.ink2)
      }
      if change != 0 {
        Text(
          change > 0
            ? "Saving this adds \(change.usd) to your spending money."
            : "Saving this takes \((-change).usd) from your spending money."
        )
        .font(Typo.small).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
      }
    }
    .well(credit ? .kelp : .sun, padding: Space.m + 2)
    .animation(.snappy, value: total)
  }
}
