import Charts
import SwiftUI

// Checking drawn as a tide. Water above the line is money in the account.
// When the tide goes out below zero the exposed stretch turns coral, and the
// first day it happens is flagged.
struct TideChart: View {
  let plan: Plan
  // A fainter "before" line, used to compare a what-if with the saved plan.
  var baseline: Plan?
  var height: CGFloat = 190
  var interactive = true
  var selection: Binding<Date?>?
  @State private var local: Date?
  @Environment(\.deck) private var deck
  private var picked: Date? { selection?.wrappedValue ?? local }

  private struct Point: Identifiable {
    let id: Int
    let date: Date
    let balance: Int
  }
  private func points(_ p: Plan) -> [Point] {
    var rows = p.daily.enumerated().map { Point(id: $0.offset, date: $0.element.date, balance: $0.element.balance) }
    if let last = rows.last, last.date < p.end {
      rows.append(Point(id: rows.count, date: p.end, balance: last.balance))
    }
    return rows
  }
  private func balance(on date: Date, in rows: [Point]) -> Point? {
    rows.last { $0.date <= date } ?? rows.first
  }

  var body: some View {
    let rows = points(plan)
    let view = plan.outlook
    let before = baseline.map(points) ?? []
    let chosen = picked.flatMap { balance(on: cal.startOfDay(for: $0), in: rows) }
    Chart {
      ForEach(rows) { row in
        AreaMark(
          x: .value("Date", row.date), yStart: .value("Zero", 0),
          yEnd: .value("Above", Double(max(0, row.balance)) / 100), series: .value("Part", "above")
        )
        .interpolationMethod(.stepEnd)
        .foregroundStyle(
          LinearGradient(
            colors: [Tone.sea.fill.opacity(0.42), Tone.sea.fill.opacity(0.06)], startPoint: .top,
            endPoint: .bottom))
        AreaMark(
          x: .value("Date", row.date), yStart: .value("Zero", 0),
          yEnd: .value("Below", Double(min(0, row.balance)) / 100), series: .value("Part", "below")
        )
        .interpolationMethod(.stepEnd).foregroundStyle(Tone.coral.fill.opacity(0.5))
      }
      ForEach(before) { row in
        LineMark(
          x: .value("Date", row.date), y: .value("Before", Double(row.balance) / 100),
          series: .value("Line", "before")
        )
        .interpolationMethod(.stepEnd).foregroundStyle(Palette.ink3)
        .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [3, 3]))
      }
      ForEach(rows) { row in
        LineMark(
          x: .value("Date", row.date), y: .value("Checking", Double(row.balance) / 100),
          series: .value("Line", "now")
        )
        .interpolationMethod(.stepEnd).foregroundStyle(Tone.sea.fill)
        .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
      }
      RuleMark(y: .value("Zero", 0)).foregroundStyle(Palette.ink3)
        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
      if let first = view.first {
        PointMark(x: .value("Date", first.date), y: .value("Balance", Double(first.balance) / 100))
          .symbolSize(90).foregroundStyle(Tone.coral.fill)
          .annotation(
            position: .top, alignment: .trailing, spacing: 6,
            overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))
          ) {
            flag("First short · \(first.date.monthDay)", first.balance.dollars, .coral)
          }
      } else {
        PointMark(x: .value("Date", view.low.date), y: .value("Balance", Double(view.low.balance) / 100))
          .symbolSize(80).foregroundStyle(Tone.kelp.fill)
          .annotation(
            position: .top, alignment: .center, spacing: 6,
            overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))
          ) {
            flag("Lowest · \(view.low.date.monthDay)", view.low.balance.dollars, .kelp)
          }
      }
      if let chosen {
        RuleMark(x: .value("Date", chosen.date)).foregroundStyle(Palette.ink2)
          .lineStyle(StrokeStyle(lineWidth: 1))
          .annotation(
            position: .top, alignment: .center, spacing: 4,
            overflowResolution: .init(x: .fit(to: .chart), y: .disabled)
          ) {
            flag(chosen.date.monthDay, chosen.balance.usd, chosen.balance < 0 ? .coral : .sea)
          }
        PointMark(x: .value("Date", chosen.date), y: .value("Balance", Double(chosen.balance) / 100))
          .symbolSize(60).foregroundStyle(Palette.ink)
      }
    }
    .chartXScale(domain: snapshot...max(plan.end, snapshot.plus(1)))
    .chartYScale(domain: span(rows + before))
    .chartLegend(.hidden)
    .chartYAxis {
      AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
        AxisGridLine().foregroundStyle(Palette.line.opacity(0.7))
        AxisValueLabel {
          if let n = value.as(Double.self) {
            Text(Int(n * 100).dollars).font(.system(.caption2, design: .rounded))
              .foregroundStyle(Palette.ink2)
          }
        }
      }
    }
    .chartXAxis {
      AxisMarks(values: .stride(by: .month)) { _ in
        AxisGridLine().foregroundStyle(Palette.line.opacity(0.5))
        AxisValueLabel(format: .dateTime.month(.abbreviated), centered: false)
          .font(.system(.caption2, design: .rounded)).foregroundStyle(Palette.ink2)
      }
    }
    .chartXSelection(value: interactive ? (selection ?? $local) : .constant(nil))
    .frame(height: height)
    .animation(.smooth(duration: 0.5), value: view.low.balance)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Checking forecast chart")
    .accessibilityValue(summary(view))
  }
  // The scale hugs the data. A dip below zero gets room to show, without a
  // wide empty band under the line.
  private func span(_ rows: [Point]) -> ClosedRange<Double> {
    let low = Double(min(0, rows.map(\.balance).min() ?? 0)) / 100
    let high = Double(max(100_00, rows.map(\.balance).max() ?? 0)) / 100
    let room = high - low
    return (low < 0 ? low - room * 0.14 : 0)...(high + room * 0.08)
  }
  private func flag(_ title: String, _ value: String, _ tone: Tone) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(title).font(.system(.caption2, design: .rounded).weight(.semibold))
        .foregroundStyle(Palette.ink2)
      Text(value).font(.system(.caption, design: .rounded).weight(.bold)).monospacedDigit()
        .foregroundStyle(tone.ink)
    }
    .padding(.horizontal, 7).padding(.vertical, 4)
    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.raised))
    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(tone.fill.opacity(0.5)))
  }
  private func summary(_ view: Outlook) -> String {
    if let first = view.first {
      return
        "Checking first drops below zero on \(first.date.long), reaching \(view.low.balance.usd) at its lowest on \(view.low.date.long). It ends at \(view.end.usd)."
    }
    return "Checking stays above zero. The lowest closing balance is \(view.low.balance.usd) on \(view.low.date.long)."
  }
}
