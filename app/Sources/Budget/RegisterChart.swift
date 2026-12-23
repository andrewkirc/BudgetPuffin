// SPDX-License-Identifier: MPL-2.0
import Charts
import SwiftUI

// The balance as steps: solid while the budget knows the amounts, dashed once it
// relies on the everyday estimate, and coral wherever it falls below zero.
struct RegisterChart: View {
  let register: Register
  var height: CGFloat
  @Binding var selected: Date?
  @State private var touching: Date?
  @State private var plot = CGRect.zero
  @Environment(\.compactCanvas) private var compact

  private struct Point: Identifiable {
    let date: Date
    let balance: Int
    var id: Date { date }
    var dollars: Double { Double(balance) / 100 }
  }

  // Lead in with a little history, never more than a quarter of what's ahead.
  private var from: Date {
    let days = cal.dateComponents([.day], from: register.today, to: register.end).day ?? 0
    return max(register.start, register.today.plus(-max(7, days / 4)))
  }

  private var points: [Point] {
    let start = from
    var rows = [Point(date: start, balance: register.balance(on: start) ?? register.current)]
    let closes = register.closes.filter { $0.date > start }
    let range = max(1, (closes.map(\.balance).max() ?? 0) - (closes.map(\.balance).min() ?? 0))
    for (i, close) in closes.enumerated() {
      // Two years of daily steps is more than a screen can show. Keep each week,
      // every real move and the days the page talks about.
      if closes.count > 240, i + 1 < closes.count, let last = rows.last,
        close.date < last.date.plus(7), abs(close.balance - last.balance) * 100 < range,
        close.date != register.low.date, close.date != register.today
      {
        continue
      }
      rows.append(Point(date: close.date, balance: close.balance))
    }
    if let last = rows.last, last.date < register.end {
      rows.append(Point(date: register.end, balance: last.balance))
    }
    return rows
  }

  var body: some View {
    let points = points
    let keep = register.keep
    let top = Double(max(10_000, keep, points.map(\.balance).max() ?? 0)) / 100
    let bottom = Double(min(0, points.map(\.balance).min() ?? 0)) / 100
    let range = top - bottom
    // Leave room for the labels above the highest and below the lowest point.
    let upper = top + range * 0.16
    let lower = bottom - range * 0.17
    let zero = min(1, max(0, upper / (upper - lower)))
    let line = LinearGradient(
      stops: [
        .init(color: .inkAccent, location: 0), .init(color: .inkAccent, location: zero),
        .init(color: .coral, location: zero), .init(color: .coral, location: 1),
      ], startPoint: .top, endPoint: .bottom)
    let split = register.laterFrom.flatMap { date in points.firstIndex { $0.date >= date } }
    let known = split.map { Array(points[..<$0]) } ?? points
    let estimate = split.map { Array(points[max(0, $0 - 1)...]) } ?? []

    Chart {
      ForEach(points) { point in
        AreaMark(
          x: .value("Day", point.date), yStart: .value("Zero", 0),
          yEnd: .value("Balance", max(0, point.dollars)), series: .value("Part", "above")
        ).foregroundStyle(
          LinearGradient(
            colors: [.inkAccent.opacity(0.28), .inkAccent.opacity(0.04)], startPoint: .top,
            endPoint: .bottom))
      }.interpolationMethod(.stepEnd)
      if bottom < 0 {
        ForEach(points) { point in
          AreaMark(
            x: .value("Day", point.date), yStart: .value("Zero", 0),
            yEnd: .value("Balance", min(0, point.dollars)), series: .value("Part", "below")
          ).foregroundStyle(Color.coral.opacity(0.24))
        }.interpolationMethod(.stepEnd)
      }
      RuleMark(y: .value("Zero", 0)).lineStyle(StrokeStyle(lineWidth: 1))
        .foregroundStyle(Color.subtle.opacity(0.55))
      if keep > 0 {
        RuleMark(y: .value("Keep", Double(keep) / 100))
          .lineStyle(StrokeStyle(lineWidth: 1.4, dash: [6, 4])).foregroundStyle(Color.amber)
      }
      RuleMark(x: .value("Today", register.today)).lineStyle(StrokeStyle(lineWidth: 1))
        .foregroundStyle(Color.subtle.opacity(0.7))
      ForEach(known) { point in
        LineMark(
          x: .value("Day", point.date), y: .value("Balance", point.dollars),
          series: .value("Part", "known")
        ).lineStyle(StrokeStyle(lineWidth: 2.2, lineJoin: .round))
      }.interpolationMethod(.stepEnd).foregroundStyle(line).alignsMarkStylesWithPlotArea()
      ForEach(estimate) { point in
        LineMark(
          x: .value("Day", point.date), y: .value("Balance", point.dollars),
          series: .value("Part", "estimate")
        ).lineStyle(StrokeStyle(lineWidth: 2, lineJoin: .round, dash: [5, 3]))
      }.interpolationMethod(.stepEnd).foregroundStyle(line).alignsMarkStylesWithPlotArea()
      PointMark(
        x: .value("Low", register.low.date), y: .value("Balance", Double(register.low.balance) / 100)
      ).symbolSize(100).foregroundStyle(Color.panel)
      PointMark(
        x: .value("Low", register.low.date), y: .value("Balance", Double(register.low.balance) / 100)
      ).symbolSize(54).foregroundStyle(register.low.balance < 0 ? Color.coral : Color.inkAccent)
    }
    .chartXScale(domain: from...max(from.plus(1), register.end))
    .chartYScale(domain: lower...upper)
    .chartXAxis { dates }
    .chartYAxis {
      AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
        AxisValueLabel {
          if let amount = value.as(Double.self) {
            Text(
              amount.formatted(
                .currency(code: "USD").notation(.compactName).precision(.fractionLength(0...1))
                  .locale(Locale(identifier: "en_US")))
            ).foregroundStyle(Color.subtle)
          }
        }
      }
    }
    .chartXSelection(value: $touching)
    .onChange(of: touching) { _, date in if let date { choose(date) } }
    .chartOverlay { proxy in
      GeometryReader { geo in
        if let anchor = proxy.plotFrame {
          let frame = geo[anchor]
          labels(proxy, frame).onChange(of: frame, initial: true) { plot = $1 }
        }
      }.allowsHitTesting(false)
    }
    // Dragging selects on its own. A tap or a pointer picks a day too.
    #if os(macOS)
      .chartOverlay { _ in
        Color.clear.contentShape(Rectangle()).onContinuousHover { phase in
          if case .active(let point) = phase { choose(at: point) }
        }
      }
    #else
      .simultaneousGesture(SpatialTapGesture().onEnded { choose(at: $0.location) })
    #endif
    .frame(height: height)
    // One element with a summary, in place of hundreds of marks.
    .accessibilityHidden(true)
    .overlay {
      Color.clear.allowsHitTesting(false).accessibilityElement()
        .accessibilityLabel("Checking balance chart")
        .accessibilityValue(spoken)
        .accessibilityHint("Swipe up or down to hear the balance on other days")
        .accessibilityAdjustableAction { direction in
          let now = selected ?? register.today
          switch direction {
          case .increment:
            choose(register.closes.first { $0.date > now }?.date ?? register.end)
          case .decrement: choose(register.closes.last { $0.date < now }?.date ?? from)
          default: break
          }
        }
    }
  }

  private func choose(at point: CGPoint) {
    guard plot.width > 0, plot.contains(point) else { return }
    let span = register.end.timeIntervalSince(from)
    choose(from.addingTimeInterval(span * (point.x - plot.minX) / plot.width))
  }

  private func choose(_ date: Date) {
    let day = min(register.end, max(from, cal.startOfDay(for: date)))
    if selected != day { selected = day }
  }

  private var spoken: String {
    if let selected, let balance = register.balance(on: selected) {
      return "\(selected.formatted(date: .long, time: .omitted)), \(balance.usd)"
    }
    let low = register.low
    return
      "\(register.current.usd) today. Lowest \(low.balance.usd) on \(register.name(low.date))"
      + (low.cause.map { ", after \($0)" } ?? "")
      + ". \(register.ending.usd) on \(register.name(register.end))."
      + (register.laterFrom.map { " Everyday spending is an estimate from \($0.brief)." } ?? "")
  }

  // Name the lines on the chart itself. A marked point without a name reads as today.
  @ViewBuilder private func labels(_ proxy: ChartProxy, _ plot: CGRect) -> some View {
    let x = { (date: Date) in plot.minX + (proxy.position(forX: date) ?? 0) }
    let y = { (cents: Int) in plot.minY + (proxy.position(forY: Double(cents) / 100) ?? 0) }
    let picked = selected.flatMap { day in register.balance(on: day).map { (day, $0) } }
    ChartTag(
      text: "Low · \(register.name(register.low.date))", color: register.low.balance < 0 ? .coral : .deep,
      x: x(register.low.date), y: y(register.low.balance) + 14, within: plot)
    if let (day, balance) = picked {
      Path {
        $0.move(to: CGPoint(x: x(day), y: plot.minY + 18))
        $0.addLine(to: CGPoint(x: x(day), y: plot.maxY))
      }.stroke(Color.deep, style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
      Circle().fill(balance < 0 ? Color.coral : .inkAccent).stroke(Color.panel, lineWidth: 2)
        .frame(width: 11, height: 11).position(x: x(day), y: y(balance))
      ChartTag(
        text: "\(register.name(day)) · \(balance.usd)", color: .paper, fill: .deep, x: x(day),
        y: plot.minY + 9, within: plot)
    } else {
      ChartTag(
        text: "Today", color: .subtle, x: x(register.today), y: plot.minY + 9, within: plot)
    }
  }

  @AxisContentBuilder private var dates: some AxisContent {
    let days = cal.dateComponents([.day], from: from, to: register.end).day ?? 0
    if days < 62 {
      AxisMarks(values: .automatic(desiredCount: 4)) {
        AxisValueLabel(format: .dateTime.month(.abbreviated).day()).foregroundStyle(Color.subtle)
      }
    } else {
      let step = days < 130 ? 1 : days < 230 ? (compact ? 2 : 1) : days < 460 ? 3 : (compact ? 6 : 3)
      AxisMarks(values: monthStarts(every: step)) { value in
        AxisValueLabel {
          if let date = value.as(Date.self) {
            // January carries the year, so a long view stays clear.
            let january = cal.component(.month, from: date) == 1
            Text(date.formatted(january ? .dateTime.year() : .dateTime.month(.abbreviated)))
              .fontWeight(january ? .semibold : .regular).foregroundStyle(Color.subtle)
          }
        }
      }
    }
  }

  private func monthStarts(every step: Int) -> [Date] {
    var month = cal.dateInterval(of: .month, for: from)!.start
    var dates = [Date]()
    while month <= register.end {
      if month >= from && (cal.component(.month, from: month) - 1) % step == 0 { dates.append(month) }
      month = cal.date(byAdding: .month, value: 1, to: month)!
    }
    return dates
  }
}

// A small label that stays inside the plot.
private struct ChartTag: View {
  let text: String
  let color: Color
  var fill: Color?
  let x: CGFloat
  let y: CGFloat
  let within: CGRect
  @State private var width: CGFloat = 0

  var body: some View {
    Text(text).font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(color)
      .lineLimit(1).fixedSize().padding(.horizontal, 7).padding(.vertical, 2)
      .background(fill ?? Color.panel.opacity(0.82), in: Capsule())
      .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
      .position(
        x: min(max(x, within.minX + width / 2), max(within.minX + width / 2, within.maxX - width / 2)),
        y: y)
  }
}

// Say what the line styles mean, with the same strokes.
struct RegisterLegend: View {
  let register: Register

  var body: some View {
    if register.laterFrom != nil || register.keep > 0 {
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 16) { entries }
        VStack(alignment: .leading, spacing: 5) { entries }
      }.font(.caption).foregroundStyle(Color.subtle).accessibilityElement(children: .combine)
    }
  }

  @ViewBuilder private var entries: some View {
    if let from = register.laterFrom {
      entry("Estimate from \(from.brief)", .inkAccent, [5, 3])
    }
    if register.keep > 0 { entry("\(register.keep.wholeUSD) you always keep", .amber, [6, 4]) }
  }

  private func entry(_ text: String, _ color: Color, _ dash: [CGFloat]) -> some View {
    HStack(spacing: 6) {
      Path {
        $0.move(to: CGPoint(x: 0, y: 4))
        $0.addLine(to: CGPoint(x: 22, y: 4))
      }.stroke(color, style: StrokeStyle(lineWidth: 2, dash: dash)).frame(width: 22, height: 8)
      Text(text).lineLimit(1).fixedSize()
    }
  }
}
