// SPDX-License-Identifier: MPL-2.0
import Charts
import SwiftUI

// The day someone is looking at. Only the chart's labels and caption watch it, so moving
// across the chart never redraws the list.
@MainActor @Observable final class DayPick {
  var kept: Date?  // Chosen. It stays until it's cleared.
  var preview: Date?  // Under the pointer on Mac.
}

// The balance as steps: solid while the budget knows the amounts, dashed once it
// relies on the everyday estimate, and coral wherever it falls below zero.
struct RegisterChart: View {
  let register: Register
  var height: CGFloat
  let pick: DayPick
  #if os(iOS)
    @State private var touching: Date?
  #endif
  @State private var plot = CGRect.zero
  @Environment(\.compactCanvas) private var compact
  @Environment(\.dynamicTypeSize) private var type

  private struct Point {
    let date: Date
    let balance: Int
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
        close.date != register.low.date, close.date != register.today,
        close.date != register.laterFrom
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
    let large = type.isAccessibilitySize
    let top = Double(max(10_000, keep, points.map(\.balance).max() ?? 0)) / 100
    let bottom = Double(min(0, points.map(\.balance).min() ?? 0)) / 100
    let range = top - bottom
    // Leave room for the labels above the highest and below the lowest point.
    let upper = top + range * 0.16
    let lower = bottom - range * (large ? 0.3 : 0.17)
    let zero = min(1, max(0, upper / (upper - lower)))
    let line = LinearGradient(
      stops: [
        .init(color: .inkAccent, location: 0), .init(color: .inkAccent, location: zero),
        .init(color: .coral, location: zero), .init(color: .coral, location: 1),
      ], startPoint: .top, endPoint: .bottom)
    // The line turns dashed on the first estimated day, at the balance it starts with.
    let later = register.laterFrom ?? .distantFuture
    let turn = register.laterFrom.flatMap { day in
      register.balance(on: day.plus(-1)).map { Point(date: day, balance: $0) }
    }.flatMap { $0.date > from ? [$0] : nil } ?? []
    let known = points.filter { $0.date < later } + turn
    let estimate = turn + points.filter { $0.date >= later }

    Chart {
      ForEach(points, id: \.date) { point in
        AreaMark(
          x: .value("Day", point.date), yStart: .value("Zero", 0),
          yEnd: .value("Balance", max(0, point.dollars)), series: .value("Part", "above")
        ).foregroundStyle(
          LinearGradient(
            colors: [.inkAccent.opacity(0.28), .inkAccent.opacity(0.04)], startPoint: .top,
            endPoint: .bottom))
      }.interpolationMethod(.stepEnd)
      if bottom < 0 {
        ForEach(points, id: \.date) { point in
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
      ForEach(known, id: \.date) { point in
        LineMark(
          x: .value("Day", point.date), y: .value("Balance", point.dollars),
          series: .value("Part", "known")
        ).lineStyle(StrokeStyle(lineWidth: 2.2, lineJoin: .round))
      }.interpolationMethod(.stepEnd).foregroundStyle(line).alignsMarkStylesWithPlotArea()
      // Two points share the day it turns.
      ForEach(estimate.indices, id: \.self) { i in
        let point = estimate[i]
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
      AxisMarks(position: .leading, values: .automatic(desiredCount: large ? 2 : 4)) { value in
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
    .chartOverlay { proxy in
      GeometryReader { geo in
        if let anchor = proxy.plotFrame {
          let frame = geo[anchor]
          ChartLabels(register: register, pick: pick, from: from, proxy: proxy, plot: frame)
            .onChange(of: frame, initial: true) { plot = $1 }
        }
      }.allowsHitTesting(false)
    }
    #if os(macOS)
      // Point at a day to see it. Click to keep it, and click it again to let go.
      .chartOverlay { _ in
        Color.clear.contentShape(Rectangle()).onContinuousHover { phase in
          if case .active(let point) = phase { preview(day(at: point)) } else { preview(nil) }
        }.gesture(
          SpatialTapGesture().onEnded {
            if let day = day(at: $0.location) { pick.kept = pick.kept == day ? nil : day }
          })
      }
    #else
      // Dragging and tapping both pick a day. Tap the same day again to let go.
      .chartXSelection(value: $touching)
      .onChange(of: touching) { _, date in if let date { pick.kept = day(for: date) } }
      .simultaneousGesture(
        SpatialTapGesture().onEnded {
          if let day = day(at: $0.location) { pick.kept = pick.kept == day ? nil : day }
        })
    #endif
    // Very large labels need more room, or they cover each other.
    .frame(height: large ? height * 1.6 : height)
    .accessibilityHidden(true)
    .overlay { ChartVoice(register: register, pick: pick, from: from) }
  }

  private func day(at point: CGPoint) -> Date? {
    guard plot.width > 0, plot.contains(point) else { return nil }
    let span = register.end.timeIntervalSince(from)
    return day(for: from.addingTimeInterval(span * (point.x - plot.minX) / plot.width))
  }

  private func day(for date: Date) -> Date {
    min(register.end, max(from, cal.startOfDay(for: date)))
  }

  #if os(macOS)
    private func preview(_ day: Date?) { if pick.preview != day { pick.preview = day } }
  #endif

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

// Name the lines on the chart itself. A marked point without a name reads as today.
// Anything outside the chart's own dates stays off it.
private struct ChartLabels: View {
  let register: Register
  let pick: DayPick
  let from: Date
  let proxy: ChartProxy
  let plot: CGRect

  private func point(_ date: Date, _ cents: Int) -> CGPoint? {
    guard date >= from, date <= register.end, let x = proxy.position(forX: date),
      let y = proxy.position(forY: Double(cents) / 100)
    else { return nil }
    return CGPoint(x: plot.minX + x, y: plot.minY + y)
  }

  var body: some View {
    let low = register.low
    let day = pick.preview ?? pick.kept
    let balance = day.flatMap(register.balance)
    if let at = point(low.date, low.balance) {
      ChartTag(
        text: "Low · \(register.name(low.date))", color: low.balance < 0 ? .coral : .deep,
        x: at.x, y: at.y + 14, within: plot)
    }
    if let day, let balance, let at = point(day, balance) {
      Path {
        $0.move(to: CGPoint(x: at.x, y: plot.minY + 18))
        $0.addLine(to: CGPoint(x: at.x, y: plot.maxY))
      }.stroke(Color.deep, style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
      Circle().fill(balance < 0 ? Color.coral : .inkAccent).stroke(Color.panel, lineWidth: 2)
        .frame(width: 11, height: 11).position(at)
      ChartTag(
        text: "\(register.name(day)) · \(balance.usd)", color: .paper, fill: .deep, x: at.x,
        y: plot.minY + 9, within: plot)
    } else if let at = point(register.today, register.current) {
      ChartTag(text: "Today", color: .subtle, x: at.x, y: plot.minY + 9, within: plot)
    }
  }
}

// One element with a summary, in place of hundreds of marks.
private struct ChartVoice: View {
  let register: Register
  let pick: DayPick
  let from: Date

  var body: some View {
    Color.clear.allowsHitTesting(false).accessibilityElement()
      .accessibilityLabel("Checking balance chart")
      .accessibilityValue(spoken)
      #if os(iOS)
        .accessibilityHint("Swipe up or down to hear the balance on other days")
      #else
        .accessibilityHint("Adjust it to hear the balance on other days")
      #endif
      .accessibilityAdjustableAction { direction in
        let now = min(register.end, max(from, pick.kept ?? register.today))
        switch direction {
        case .increment:
          pick.kept = register.closes.first { $0.date > now }?.date ?? register.end
        case .decrement:
          pick.kept = max(from, register.closes.last { $0.date < now }?.date ?? from)
        default: break
        }
      }
  }

  private var spoken: String {
    if let day = pick.kept, let balance = register.balance(on: day) {
      return "\(day.formatted(date: .long, time: .omitted)), \(balance.usd)"
    }
    let low = register.low
    return
      "\(register.current.usd) today. Lowest \(low.balance.usd) on \(register.name(low.date))"
      + (low.cause.map { ", after \($0)" } ?? "")
      + ". \(register.ending.usd) on \(register.name(register.end))."
      + (register.laterFrom.map { " Everyday spending is an estimate from \($0.brief)." } ?? "")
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
    } else {
      #if os(macOS)
        Text("Point at a day to see its balance.").font(.callout).foregroundStyle(Color.subtle)
      #else
        Text("Touch a day to see its balance.").font(.callout).foregroundStyle(Color.subtle)
      #endif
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
