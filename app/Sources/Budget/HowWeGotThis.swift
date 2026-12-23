// SPDX-License-Identifier: MPL-2.0
import SwiftUI

// Where each line of the explanation leads.
enum EstimateLink {
  case schedules, forecast, plan, activity, budget
  case items(PeriodItem.Part)
}

// The arithmetic behind today's figure, one line at a time.
struct HowWeGotThis: View {
  let p: Plan
  let estimate: AutomaticBudget?
  var later: String?
  let go: (EstimateLink) -> Void
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text("How we got this").font(.editorial(27)).padding(20)
        .accessibilityAddTraits(.isHeader)
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          if let estimate { personal(estimate) } else { sample }
        }.padding(.horizontal, 20).padding(.bottom, 20)
      }
      Divider()
      HStack {
        Spacer()
        Button("Done") { dismiss() }.buttonStyle(.primary)
          .keyboardShortcut(.defaultAction)
      }.controlSize(.large).padding(18)
    }.background(Color.paper)
      #if os(macOS)
        .frame(width: 470, height: 600)
      #endif
  }

  @ViewBuilder private func personal(_ estimate: AutomaticBudget) -> some View {
    group("This period, \(p.periodStart.brief) – \(p.end.brief)") {
      ForEach(estimate.parts, id: \.self) { part in
        row(
          part == .income ? part.title : (part == .otherIncome ? "Plus " : "Minus ") + part.title.lowercased(),
          estimate.amount(part).usd, .items(part))
      }
      total("Income left", estimate.remaining)
    }
    group("What limits it") {
      if estimate.lowestBalance < p.minimumChecking {
        row(
          "Checking could fall to \(estimate.lowestBalance.usd) even with no more spending.", "",
          .forecast)
      } else if p.days.isEmpty {
        row("No spending days are left in this period.", "", .budget)
      } else if let date = estimate.limitingDate, estimate.available < estimate.remaining {
        row(
          "Checking on \(date.brief). Spending more would take it below \(p.minimumChecking.usd).",
          "", .forecast)
      } else if estimate.income == 0 {
        row(noIncome, "", .schedules)
      } else if estimate.remaining <= 0 {
        row("Bills, plans and purchases use all of this period’s income.", "", .activity)
      } else if estimate.available == 0 && estimate.spentToday > estimate.todayLimit {
        row("Today’s spending used what was left for this period.", "", .activity)
      } else if estimate.available < estimate.remaining {
        row("Checking has to stay above \(p.minimumChecking.usd) until more pay arrives.", "", .forecast)
      } else {
        row("Nothing else holds it back. Checking stays covered this period.", "", .forecast)
      }
      if let later { row(later, "", .forecast) }
      row("Always keep in checking", p.minimumChecking.usd, .budget)
    }
    group("Days left") {
      row(
        "\(plural(p.days.count, "day")), through \(p.end.brief). Weekends get \(p.weekendPercent)%.",
        "", .budget)
      total("Left to spend", estimate.available)
      if p.days.first == p.today {
        line("Today’s share", estimate.todayLimit.usd)
        if estimate.spentToday > 0 { line("Spent today", estimate.spentToday.usd) }
        total("Left today", estimate.today)
      }
    }
  }

  private var noIncome: String {
    guard let pay = p.upcoming(40).first(where: { $0.schedule != nil && $0.amount > 0 }) else {
      return "No pay is counted in this period. Add your pay or check its dates."
    }
    return "No payday lands in this period. Your next one is \(pay.date.brief)."
  }

  @ViewBuilder private var sample: some View {
    group("Sample budget, through \(p.end.brief)") {
      row("Spending budget", p.cap.usd, .budget)
      row("Minus planned purchases", p.planned.usd, .plan)
      row("Minus already spent", p.spent.usd, .activity)
    }
    group("Days left") {
      row("\(plural(p.days.count, "day")). Weekends get \(p.weekendPercent)%.", "", .budget)
      // The same figures Today shows, so the sheet ends where Today starts.
      total("Left to spend", p.remaining)
      line("Each weekday", p.weekday.usd)
      line("Each two-day weekend", p.weekend.usd)
      row("Checking is forecast separately.", "", .forecast)
      if let later { row(later, "", .forecast) }
    }
  }

  private func group<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content)
    -> some View
  {
    VStack(alignment: .leading, spacing: 4) {
      Text(title).font(.headline).accessibilityAddTraits(.isHeader).padding(.bottom, 4)
      content()
    }.folio()
  }

  private func row(_ name: String, _ value: String, _ link: EstimateLink) -> some View {
    Button {
      dismiss()
      go(link)
    } label: {
      HStack(spacing: 8) {
        pair(name, value)
        Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Color.subtle)
          .accessibilityHidden(true)
      }.frame(minHeight: 44).contentShape(Rectangle())
    }.buttonStyle(.plain)
      .accessibilityHint("Shows the items")
  }

  private func line(_ name: String, _ value: String) -> some View {
    pair(name, value).frame(minHeight: 32)
  }

  private func total(_ name: String, _ amount: Int) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Divider()
      pair(name, amount.usd).fontWeight(.semibold)
        .foregroundStyle(amount < 0 ? Color.coral : Color.primary)
    }.padding(.top, 4).accessibilityElement(children: .combine)
  }

  private func pair(_ name: String, _ value: String) -> some View {
    ViewThatFits(in: .horizontal) {
      HStack(alignment: .firstTextBaseline) {
        Text(name)
        Spacer(minLength: 8)
        Text(value).monospacedDigit()
      }
      VStack(alignment: .leading, spacing: 2) {
        Text(name).fixedSize(horizontal: false, vertical: true)
        if !value.isEmpty { Text(value).monospacedDigit() }
      }.frame(maxWidth: .infinity, alignment: .leading)
    }.multilineTextAlignment(.leading)
  }
}
