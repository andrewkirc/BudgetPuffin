import SwiftUI

// Budget, plan window and weekday/weekend weighting, with a live preview.
struct BudgetEditor: View {
  @Environment(AppModel.self) private var model
  @State private var cap = 0
  @State private var checking = 0
  @State private var end = horizon
  @State private var percent = 75.0
  @State private var loaded = false
  private var draft: Plan {
    var p = model.plan
    p.cap = cap
    p.checking = checking
    p.end = end
    p.weekendPercent = Int(percent)
    return p
  }
  var body: some View {
    let plan = draft
    let view = plan.outlook
    // The share of days that fall on a weekend, for an even split by day.
    let even = Int((Double(plan.weekends) * 100 / Double(max(1, plan.days.count))).rounded())
    SheetScaffold(
      "Budget and dates",
      subtitle: "Change the total, the window or how much goes to weekends. The figures update as you go.",
      icon: "slider.horizontal.3", tone: .beak, width: 560,
      primary: SheetAction("Apply", enabled: cap > 0) {
        model.checkpoint()
        model.plan.cap = cap
        model.plan.checking = checking
        model.plan.end = end
        model.plan.weekendPercent = Int(percent)
        model.say(
          "Budget updated", "\(model.plan.weekday.usd) per weekday and \(model.plan.weekend.usd) per weekend.",
          undo: true)
      }
    ) {
      VStack(alignment: .leading, spacing: Space.m) {
        HStack(alignment: .top, spacing: Space.s) {
          StatTile("Per weekday", cents: plan.weekday, caption: "\(plan.weekdays) weekdays", tone: .beak)
          StatTile("Per weekend", cents: plan.weekend, caption: "two days")
          StatTile("Daily average", cents: plan.average, caption: "\(plan.days.count) days")
        }
        Hairline()
        LedgerLine(plan.remaining < 0 ? "Over budget" : "Available to spend", plan.remaining, strong: true, tone: plan.remaining < 0 ? .coral : nil)
        LedgerLine(
          view.covered ? "Checking stays above zero" : "Checking low point · \(view.low.date.monthDay)",
          view.low.balance, tone: view.covered ? .kelp : .coral)
      }
      .well(.sun, padding: Space.m + 2)
      .accessibilityIdentifier("budget.preview")

      AmountField("Total budget", cents: $cap, hint: "Covers your share of card charges and every planned expense in the window.")
        .accessibilityIdentifier("budget.cap")
      DateRow("Plan through", date: $end, range: day(1, 21)...horizon)
      Text("The plan counts from tomorrow, as the workbook did. A shorter window keeps the total and spreads card payments across fewer 21sts.")
        .font(Typo.small).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)

      VStack(alignment: .leading, spacing: 6) {
        HStack {
          Text("Weekends get \(Int(percent))%").font(.system(.body, design: .rounded).weight(.semibold))
            .foregroundStyle(Palette.ink)
          Spacer()
          Text("Weekdays \(100 - Int(percent))%").font(Typo.note).foregroundStyle(Palette.ink2)
        }.monospacedDigit()
        Slider(value: $percent, in: 0...100, step: 5).tint(Tone.beak.fill)
          .accessibilityLabel("Weekend share").accessibilityValue("\(Int(percent)) percent")
          .accessibilityIdentifier("budget.weekend")
        FlowRow(spacing: 8) {
          preset("Even by day · \(even)%", Double(even / 5 * 5))
          preset("Half and half", 50)
          preset("Workbook · 75%", 75)
        }
      }
      .well()

      AmountField(
        "Checking balance today", cents: $checking, allowNegative: true,
        hint: "The starting point for the forecast. It does not change your spending money.")
    }
    .onAppear {
      guard !loaded else { return }
      loaded = true
      cap = model.plan.cap
      checking = model.plan.checking
      end = model.plan.end
      percent = Double(model.plan.weekendPercent)
    }
    .accessibilityIdentifier("sheet.budget")
  }
  private func preset(_ title: String, _ value: Double) -> some View {
    Button(title) { withAnimation(.snappy) { percent = value } }
      .buttonStyle(.puffin(.secondary, compact: true))
  }
}
