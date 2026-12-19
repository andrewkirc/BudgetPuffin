import SwiftUI

// Checking, day by day. The page answers the second question, will checking
// cover the bills, and shows why the answer can differ from spending money.
struct CashFlowScreen: View {
  @Environment(AppModel.self) private var model
  @Environment(\.deck) private var deck
  @Environment(\.pageWidth) private var width
  @State private var selected: Date?
  var body: some View {
    let plan = model.plan
    let flows = plan.flows
    let view = plan.outlook
    Page(.shore) {
      PageHeader(
        eyebrow: "Checking through \(plan.end.monthDay)", title: "Cash flow",
        narrative: narrative(plan, view)
      ) {
        if plan.buffer > 0 {
          Chip("What-if on", icon: "wand.and.stars", tone: .sea, style: .outline)
        }
      }
      CashBoard(plan: plan, flows: flows, view: view, selected: $selected)
    }
    .accessibilityIdentifier("screen.cash")
  }
  private func narrative(_ plan: Plan, _ view: Outlook) -> [Narrative.Part] {
    if let first = view.first {
      var parts: [Narrative.Part] = [
        .t("Checking first runs "), .f((-first.balance).usd + " short", .coral), .t(" on "),
        .f(first.date.monthDay, .coral), .t(", "),
      ]
      if plan.remaining > 0 {
        parts += [.t("even with "), .f(plan.remaining.usd, .beak), .t(" left to spend. ")]
      } else {
        parts += [.t("and the budget is used up. ")]
      }
      parts += [.t("It ends at "), .f(view.end.usd, view.end < 0 ? .coral : .sea), .t(".")]
      return parts
    }
    return [
      .t("Checking stays covered through "), .f(plan.end.monthDay, .kelp), .t(". Its lowest point is "),
      .f(view.low.balance.usd, .sea), .t(" on \(view.low.date.monthDay), and it ends at "),
      .f(view.end.usd, .sea), .t("."),
    ]
  }
}

private struct CashBoard: View {
  let plan: Plan
  let flows: [Flow]
  let view: Outlook
  @Binding var selected: Date?
  @Environment(\.pageWidth) private var width
  var body: some View {
    let columns = Board().columns(for: width)
    Board {
      if columns >= 3 {
        CashTideCard(plan: plan, flows: flows, selected: $selected).boardSpan(2)
        CashShortfallCard(plan: plan, view: view)
        CashSchedulesCard(wide: true).boardSpan(2)
        CashWhatIfCard()
      } else {
        CashTideCard(plan: plan, flows: flows, selected: $selected).boardFull
        CashShortfallCard(plan: plan, view: view)
        CashWhatIfCard()
        CashSchedulesCard(wide: columns == 2).boardFull
      }
      CashEntriesCard(plan: plan, flows: flows, view: view).boardFull
    }
  }
}

// MARK: The tide

private struct CashTideCard: View {
  let plan: Plan
  let flows: [Flow]
  @Binding var selected: Date?
  @Environment(\.deck) private var deck
  @Environment(\.pageWidth) private var width
  var body: some View {
    let baseline = plan.buffer > 0 ? plan.cashBaseline : nil
    let side = width >= 900 || (deck != .phone && width >= 640)
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader(
        "Checking, as a tide",
        subtitle: baseline != nil
          ? "The dashed line is checking without the what-if."
          : deck == .desk ? "Point at any day to read its balance." : "Touch and drag across any day to read it.",
        icon: "water.waves", tone: .sea
      ) {
        if selected != nil {
          LinkButton("Clear", icon: "xmark", tone: .sea) { selected = nil }
            .accessibilityIdentifier("cash.chart.clear")
        }
      }
      if side {
        HStack(alignment: .top, spacing: Space.l) {
          chart(baseline).frame(maxWidth: .infinity)
          VStack(alignment: .leading, spacing: Space.m) {
            CashDayPanel(plan: plan, flows: flows, selected: $selected)
            facts
          }
          .frame(width: 270)
        }
      } else {
        chart(baseline)
        CashDayPanel(plan: plan, flows: flows, selected: $selected)
      }
      FlowRow(spacing: 14) {
        swatch("Checking", Tone.sea.fill, dashed: false)
        swatch("Below zero", Tone.coral.fill, dashed: false)
        if baseline != nil { swatch("Before the what-if", Palette.ink3, dashed: true) }
      }
      .font(Typo.small).foregroundStyle(Palette.ink2)
    }
    .card()
  }
  // Three numbers that frame the window.
  private var facts: some View {
    let view = plan.outlook
    return VStack(alignment: .leading, spacing: 6) {
      fact("Today", plan.cashClosing(on: snapshot, in: flows), nil)
      fact("Lowest · \(view.low.date.monthDay)", view.low.balance, view.low.balance < 0 ? .coral : .kelp)
      fact("Ends · \(plan.end.monthDay)", view.end, nil)
    }
    .padding(.horizontal, 4)
  }
  private func fact(_ label: String, _ cents: Int, _ tone: Tone?) -> some View {
    HStack(alignment: .firstTextBaseline) {
      Text(label).font(Typo.note).foregroundStyle(Palette.ink2)
      Spacer(minLength: Space.s)
      Money(cents, size: .body, tone: tone, weight: .semibold).fixedSize()
    }
    .accessibilityElement(children: .combine)
  }
  private func chart(_ baseline: Plan?) -> some View {
    TideChart(
      plan: plan, baseline: baseline, height: deck == .phone ? 230 : deck == .pad ? 290 : 320,
      selection: $selected
    )
    .accessibilityIdentifier("cash.chart")
  }
  private func swatch(_ title: String, _ color: Color, dashed: Bool) -> some View {
    HStack(spacing: 5) {
      Capsule().stroke(color, style: StrokeStyle(lineWidth: 2.5, dash: dashed ? [3, 3] : []))
        .frame(width: 16, height: 2.5)
      Text(title)
    }
    .accessibilityElement(children: .combine)
  }
}

// The day under the finger, or the day that matters most when nothing is chosen.
private struct CashDayPanel: View {
  let plan: Plan
  let flows: [Flow]
  @Binding var selected: Date?
  var body: some View {
    let view = plan.outlook
    let focus = cal.startOfDay(for: selected ?? (view.first ?? view.low).date)
    let entries = flows.filter { cal.isDate($0.date, inSameDayAs: focus) }
    let closing = plan.cashClosing(on: focus, in: flows)
    let dates = Array(Set(flows.map(\.date))).sorted()
    let previous = dates.last { $0 < focus }
    let next = dates.first { $0 > focus }
    let caption =
      selected != nil ? "Selected day" : view.first != nil ? "First short day" : "Lowest day"
    VStack(alignment: .leading, spacing: Space.s) {
      HStack(alignment: .top) {
        VStack(alignment: .leading, spacing: 2) {
          Overline(caption, tone: closing < 0 ? .coral : .sea)
          Text(focus.long).font(Typo.serif(.title3, .semibold)).foregroundStyle(Palette.ink)
            .fixedSize(horizontal: false, vertical: true)
        }
        Spacer(minLength: 4)
        HStack(spacing: 6) {
          IconButton("chevron.left", label: "Previous day with entries") { selected = previous }
            .disabled(previous == nil)
          IconButton("chevron.right", label: "Next day with entries") { selected = next }
            .disabled(next == nil)
        }
      }
      HStack(alignment: .firstTextBaseline, spacing: 6) {
        if closing < 0 {
          Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Tone.coral.ink)
            .accessibilityHidden(true)
        }
        Money(closing, size: .large, tone: closing < 0 ? .coral : nil).fixedSize()
      }
      .accessibilityElement(children: .combine)
      .accessibilityLabel("Closing balance \(closing < 0 ? "minus " : "")\(abs(closing).usd)")
      .accessibilityIdentifier("cash.day.balance")
      Text("Closing balance").font(Typo.small).foregroundStyle(Palette.ink2)
      Hairline().padding(.vertical, 2)
      if entries.isEmpty {
        Text("Nothing moves in checking on this day.").font(Typo.note).foregroundStyle(Palette.ink2)
      } else {
        ForEach(entries) { flow in
          HStack(spacing: Space.s) {
            Image(systemName: flow.kind.cashIcon).foregroundStyle(flow.kind.cashTone.ink)
              .frame(width: 20).accessibilityHidden(true)
            Text(flow.name).font(Typo.note).foregroundStyle(Palette.ink).lineLimit(2)
              .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Money(flow.amount, size: .small, tone: flow.amount > 0 ? .kelp : nil, sign: .always, weight: .semibold)
              .fixedSize()
          }
          .accessibilityElement(children: .combine)
        }
      }
    }
    .well(closing < 0 ? .coral : nil, padding: Space.m + 2)
    .animation(.snappy, value: focus)
  }
}

// MARK: First shortfall

private struct CashShortfallCard: View {
  let plan: Plan
  let view: Outlook
  @Environment(AppModel.self) private var model
  var body: some View {
    if let first = view.first {
      short(first)
    } else {
      covered
    }
  }
  private func short(_ first: Flow) -> some View {
    let causes = plan.causes(on: first.date)
    return VStack(alignment: .leading, spacing: Space.m) {
      CardHeader("First shortfall", subtitle: first.date.long, icon: "exclamationmark.triangle.fill", tone: .coral)
      HStack(alignment: .center, spacing: Space.m) {
        VStack(alignment: .leading, spacing: 2) {
          Money(first.balance, size: .hero, tone: .coral).fixedSize()
            .accessibilityIdentifier("cash.shortfall.amount")
          Text("Checking closes the day below zero.").font(Typo.small).foregroundStyle(Palette.ink2)
        }
        Spacer(minLength: 0)
        Puffin(mood: .alert, size: 64)
      }
      if view.low.date != first.date {
        Text("It reaches its lowest, \(view.low.balance < 0 ? "−" + (-view.low.balance).usd : view.low.balance.usd), on \(view.low.date.monthDay).")
          .font(Typo.note).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
      }
      VStack(alignment: .leading, spacing: 6) {
        Overline("Leaving checking that day")
        ForEach(causes) { flow in
          HStack(spacing: Space.s) {
            Image(systemName: flow.kind.cashIcon).foregroundStyle(flow.kind.cashTone.ink)
              .frame(width: 20).accessibilityHidden(true)
            Text(flow.name).foregroundStyle(Palette.ink)
            Spacer()
            Money(flow.amount, size: .body, weight: .semibold).fixedSize()
          }
          .accessibilityElement(children: .combine)
        }
      }
      VStack(alignment: .leading, spacing: Space.s) {
        HStack(alignment: .firstTextBaseline) {
          Text("Smallest transfer that keeps checking at or above zero").font(Typo.note).foregroundStyle(Palette.ink2)
          Spacer()
          Money(view.needed, size: .title, tone: .sea, weight: .bold).fixedSize()
        }
        .accessibilityElement(children: .combine)
        Button("Model a \(view.needed.usd) transfer", systemImage: "arrow.left.arrow.right") {
          cashModelTransfer(model, needed: view.needed, before: first.date)
        }
        .buttonStyle(.puffin(.primary, compact: true, wide: true, tone: .sea))
        .accessibilityIdentifier("cash.cover")
      }
      .well(.sea)
      Text(
        plan.remaining > 0
          ? "Spending money is still \(plan.remaining.usd). The budget has room, but the cash arrives after the bills are due."
          : "The budget is also used up, so both answers say slow down."
      )
      .font(Typo.small).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
    }
    .card(.tinted(.coral))
    .accessibilityIdentifier("cash.shortfall")
  }
  private var covered: some View {
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader("Checking stays covered", subtitle: "Every closing balance through \(plan.end.monthDay) is at or above zero.", icon: "checkmark.seal.fill", tone: .kelp)
      HStack(alignment: .center, spacing: Space.m) {
        VStack(alignment: .leading, spacing: 2) {
          Overline("Lowest · \(view.low.date.long)", tone: .kelp)
          Money(view.low.balance, size: .hero, tone: .kelp).fixedSize()
            .accessibilityIdentifier("cash.low.amount")
        }
        Spacer(minLength: 0)
        Puffin(mood: .happy, size: 64)
      }
      CashLine("Ends · \(plan.end.monthDay)", view.end, strong: true)
      if plan.buffer > 0 {
        Label("Covered with a \(plan.buffer.usd) what-if transfer. No money has moved.", systemImage: "wand.and.stars")
          .font(Typo.small).foregroundStyle(Palette.ink2).labelStyle(CashNoteLabel())
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .card(.tinted(.kelp))
    .accessibilityIdentifier("cash.shortfall")
  }
}

// One tap that adds the smallest covering transfer. It lands no later than
// the first short day, or it would not help.
func cashModelTransfer(_ model: AppModel, needed: Int, before date: Date) {
  model.act(
    "Modeled a \(needed.usd) transfer from savings", "A what-if only. No money moves. Spending money did not change.",
    tone: .sea, icon: "arrow.left.arrow.right.circle.fill"
  ) {
    if $0.bufferDate > date { $0.bufferDate = snapshot }
    $0.buffer += needed
  }
}

// MARK: What if

private struct CashWhatIfCard: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    @Bindable var model = model
    let plan = model.plan
    let view = plan.outlook
    let before = plan.cashBaseline.outlook
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader("What if", subtitle: "Try a move before you make it. Nothing here moves money.", icon: "wand.and.stars", tone: .sea) {
        SimBadge(text: "Simulation")
      }
      ToggleRow(
        "Move \(BudgetSeed.savingsTransfer.usd) from savings today",
        subtitle: "The sample transfer the forecast counts on.", isOn: $model.plan.transfer, tone: .sea)
        .accessibilityIdentifier("cash.whatif.transfer")
      if plan.includeOpening {
        ToggleRow(
          "Future household balance arrives in February",
          subtitle: plan.early
            ? "\(BudgetSeed.future.usd) lands on Feb 21."
            : "Spread across Mar 21, Apr 21 and May 21.",
          isOn: $model.plan.early.animation(.smooth), tone: .sea)
          .accessibilityIdentifier("cash.whatif.early")
      }
      Hairline()
      AmountField("Extra transfer from savings", cents: $model.plan.buffer.animation(.smooth))
        .accessibilityIdentifier("cash.whatif.buffer")
      if plan.buffer > 0 {
        DateRow("Arrives", date: $model.plan.bufferDate, range: snapshot...max(snapshot, plan.end))
      }
      if !view.covered {
        Button("Model a \(view.needed.usd) transfer", systemImage: "arrow.left.arrow.right") {
          cashModelTransfer(model, needed: view.needed, before: (view.first ?? view.low).date)
        }
        .buttonStyle(.puffin(.secondary, compact: true, tone: .sea))
        .accessibilityIdentifier("cash.whatif.cover")
      }
      if plan.buffer > 0 {
        VStack(alignment: .leading, spacing: 6) {
          CashLine("Low point before", before.low.balance, tone: before.low.balance < 0 ? .coral : nil)
          CashLine("Low point with the what-if", view.low.balance, strong: true, tone: view.low.balance < 0 ? .coral : .kelp)
        }
        .well(.sea)
        Button("Remove the what-if", systemImage: "arrow.uturn.backward") {
          model.act("What-if removed", "Checking is back to the saved plan.", tone: .neutral, icon: "arrow.uturn.backward.circle.fill") {
            $0.buffer = 0
            $0.bufferDate = snapshot
          }
        }
        .buttonStyle(.puffin(.quiet, compact: true, tone: .sea))
        .accessibilityIdentifier("cash.whatif.remove")
      }
    }
    .card()
    .accessibilityIdentifier("cash.whatif")
  }
}
