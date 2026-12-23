// SPDX-License-Identifier: MPL-2.0
import Charts
import SwiftUI

// What was recorded is a solid line. What might happen is dashed, starting at Today.
struct SavingsChart: View {
  let past: [DayTotal]
  let outlook: SavingsOutlook
  var alternative: SavingsOutlook?
  let today: Date
  var alternativeName = ""
  @State private var selected: Date?
  @Environment(\.compactCanvas) private var compact

  // Room for the Today label under the readout.
  @ScaledMetric(relativeTo: .caption) private var labelRoom = 14.0

  private struct Point: Identifiable {
    let id: Date
    let cents: Int
    var dollars: Double { Double(cents) / 100 }
  }

  private var months: Int { outlook.balances.count - 1 }
  private func date(_ month: Int) -> Date {
    cal.date(byAdding: .month, value: month, to: today) ?? today
  }
  // Show recorded history next to the forecast without squeezing either one.
  private var first: Date {
    let reach = date(-max(12, months / 3))
    return min(date(-1), max(reach, past.first?.day ?? today))
  }
  private func forecast(_ line: SavingsOutlook) -> [Point] {
    line.plotted.map { Point(id: date($0), cents: line.balances[$0]) }
  }

  private var spoken: String {
    func ending(_ line: SavingsOutlook) -> String {
      "\(line.balances.last?.wholeUSD ?? "") by \(date(months).formatted(.dateTime.month(.wide).year()))"
    }
    let now = "\(outlook.balances.first?.wholeUSD ?? "") now, about \(ending(outlook))"
    guard let alternative else { return now }
    return "\(now). \(alternativeName): about \(ending(alternative))"
  }

  private var ticks: [Date] {
    let years = Double(cal.dateComponents([.month], from: first, to: date(months)).month ?? 12) / 12
    let room = compact ? 4.0 : 7.0
    var result = [Date]()
    if years <= 3 {
      let step = max(1, Int((years * 12 / room).rounded(.up)))
      var next = cal.dateInterval(of: .month, for: first)!.end
      while next <= date(months) {
        result.append(next)
        next = cal.date(byAdding: .month, value: step, to: next)!
      }
    } else {
      let step = max(1, Int((years / room).rounded(.up)))
      var next = cal.dateInterval(of: .year, for: first)!.end
      while next <= date(months) {
        result.append(next)
        next = cal.date(byAdding: .year, value: step, to: next)!
      }
    }
    return result
  }

  var body: some View {
    let shown = past.since(first)
    let ahead = forecast(outlook)
    let other = alternative.map(forecast) ?? []
    let amounts = (ahead + other).map(\.dollars) + shown.map { Double($0.cents) / 100 }
    let low = min(0, amounts.min() ?? 0)
    let high = max(100, amounts.max() ?? 0)
    let span = months <= 36
    VStack(alignment: .leading, spacing: 10) {
      readout.frame(maxWidth: .infinity, alignment: .leading)
      Chart {
        ForEach(shown, id: \.day) { row in
          AreaMark(
            x: .value("Date", row.day), yStart: .value("Zero", 0),
            yEnd: .value("Balance", Double(row.cents) / 100), series: .value("Line", "Recorded")
          )
          .foregroundStyle(Color.inkAccent.opacity(0.16)).accessibilityHidden(true)
          LineMark(
            x: .value("Date", row.day), y: .value("Balance", Double(row.cents) / 100),
            series: .value("Line", "Recorded")
          )
          .foregroundStyle(Color.inkAccent)
          .lineStyle(StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round))
        }
        ForEach(ahead) { point in
          AreaMark(
            x: .value("Date", point.id), yStart: .value("Zero", 0),
            yEnd: .value("Balance", point.dollars), series: .value("Line", "Forecast")
          )
          .foregroundStyle(Color.inkAccent.opacity(0.07)).accessibilityHidden(true)
          LineMark(
            x: .value("Date", point.id), y: .value("Balance", point.dollars),
            series: .value("Line", "Forecast")
          )
          .foregroundStyle(Color.inkAccent)
          .lineStyle(StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round, dash: [6, 6]))
        }
        ForEach(other) { point in
          LineMark(
            x: .value("Date", point.id), y: .value("Balance", point.dollars),
            series: .value("Line", "Comparison")
          )
          .foregroundStyle(Color.sea)
          .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round, dash: [2, 5]))
        }
        RuleMark(x: .value("Today", today))
          .foregroundStyle(Color.subtle.opacity(0.7)).lineStyle(StrokeStyle(lineWidth: 1))
          .annotation(
            position: .top, spacing: 3, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)
          ) {
            Text("Today").font(.caption.weight(.semibold)).foregroundStyle(Color.subtle)
          }.accessibilityHidden(true)
        if let selected {
          let active = active(selected)
          RuleMark(x: .value("Selected", active.date))
            .foregroundStyle(Color.subtle).lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
          dot(active.date, active.cents, .inkAccent)
          if let cents = active.other { dot(active.date, cents, .sea) }
        } else {
          dot(today, outlook.start, .inkAccent)
        }
      }
      .chartXScale(domain: first...date(months))
      .chartYScale(domain: (low * 1.05)...(high * 1.06))
      .chartXAxis {
        AxisMarks(values: ticks) { tick in
          AxisTick(stroke: StrokeStyle(lineWidth: 0.6))
          AxisValueLabel(
            format: span
              ? .dateTime.month(.abbreviated).year(.twoDigits) : .dateTime.year()
          ).foregroundStyle(Color.subtle)
        }
      }
      .chartYAxis {
        AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { tick in
          AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6, dash: [3, 3]))
          AxisValueLabel {
            if let y = tick.as(Double.self) {
              Text(
                y.formatted(
                  .currency(code: "USD").locale(Locale(identifier: "en_US"))
                    .notation(.compactName).precision(.fractionLength(0...1)))
              ).foregroundStyle(Color.subtle)
            }
          }
        }
      }
      .chartLegend(.hidden)
      .chartXSelection(value: $selected)
      #if os(macOS)
        .chartOverlay { proxy in
          GeometryReader { geo in
            Color.clear.contentShape(Rectangle()).onContinuousHover { phase in
              guard case .active(let point) = phase, let frame = proxy.plotFrame,
                geo[frame].contains(point)
              else {
                selected = nil
                return
              }
              selected = proxy.value(atX: point.x - geo[frame].minX, as: Date.self)
            }
          }
        }
      #endif
      .frame(height: compact ? 210 : 252)
      .padding(.top, labelRoom)
      .accessibilityLabel("Recorded balance and forecast")
      .accessibilityValue(spoken)
      key(recorded: shown.count > 1)
    }
  }

  @ChartContentBuilder private func dot(_ date: Date, _ cents: Int, _ color: Color)
    -> some ChartContent
  {
    PointMark(x: .value("Date", date), y: .value("Balance", Double(cents) / 100))
      .symbolSize(100).foregroundStyle(Color.panel)
    PointMark(x: .value("Date", date), y: .value("Balance", Double(cents) / 100))
      .symbolSize(54).foregroundStyle(color)
  }

  // The recorded day or forecast month closest to the pointer.
  private func active(_ date: Date) -> (date: Date, cents: Int, other: Int?, forecast: Bool) {
    if date < today, let row = past.last(where: { $0.day <= date }) ?? past.first {
      return (max(first, row.day), row.cents, nil, false)
    }
    let days = date.timeIntervalSince(today) / 86400
    let month = min(months, max(0, Int((days / 30.44).rounded())))
    return (self.date(month), outlook.balances[month], alternative?.balances[month], month > 0)
  }

  private var readout: some View {
    let at = active(selected ?? date(months))
    let when =
      at.forecast
      ? at.date.formatted(.dateTime.month(.abbreviated).year())
      : at.date.formatted(date: .abbreviated, time: .omitted)
    return ViewThatFits(in: .horizontal) {
      HStack(spacing: 10) { reading(when, at.cents, at.other, at.forecast) }
      VStack(alignment: .leading, spacing: 3) { reading(when, at.cents, at.other, at.forecast) }
    }.font(.callout).monospacedDigit().accessibilityElement(children: .combine)
  }

  @ViewBuilder private func reading(_ when: String, _ cents: Int, _ other: Int?, _ forecast: Bool)
    -> some View
  {
    Text(when).fontWeight(.semibold)
    Text(forecast ? "Forecast \(cents.wholeUSD)" : "Recorded \(cents.usd)")
      .foregroundStyle(Color.inkAccent)
    if let other { Text("\(alternativeName) \(other.wholeUSD)").foregroundStyle(Color.sea) }
  }

  private func key(recorded: Bool) -> some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 16) { keys(recorded) }
      VStack(alignment: .leading, spacing: 4) { keys(recorded) }
    }.font(.caption).foregroundStyle(Color.subtle).accessibilityHidden(true)
  }

  @ViewBuilder private func keys(_ recorded: Bool) -> some View {
    if recorded { sample("Recorded", .inkAccent, []) }
    sample("Forecast", .inkAccent, [6, 5])
    if alternative != nil { sample(alternativeName, .sea, [2, 4]) }
  }

  private func sample(_ name: String, _ color: Color, _ dash: [CGFloat]) -> some View {
    HStack(spacing: 6) {
      Path { path in
        path.move(to: CGPoint(x: 0, y: 5))
        path.addLine(to: CGPoint(x: 24, y: 5))
      }.stroke(color, style: StrokeStyle(lineWidth: 2.4, lineCap: .round, dash: dash))
        .frame(width: 24, height: 10)
      Text(name)
    }.fixedSize()
  }
}

// A few choices in one row, large enough to tap. A menu takes over when they don't all fit.
struct ChoiceStrip<Choice: Hashable>: View {
  let title: String
  let choices: [(value: Choice, name: String)]
  @Binding var selection: Choice
  @Environment(\.dynamicTypeSize) private var type

  var body: some View {
    if type.isAccessibilitySize {
      menu
    } else {
      ViewThatFits(in: .horizontal) {
        strip(padding: 10, font: .callout)
        strip(padding: 4, font: .subheadline)
        menu
      }
    }
  }

  private var menu: some View {
    Picker(title, selection: $selection) {
      ForEach(choices, id: \.value) { Text($0.name).tag($0.value) }
    }.pickerStyle(.menu).labelsHidden().frame(maxWidth: .infinity, alignment: .leading)
  }

  private func strip(padding: CGFloat, font: Font) -> some View {
    EvenRow(spacing: 2) {
      ForEach(choices, id: \.value) { choice in
        let on = selection == choice.value
        Button {
          selection = choice.value
        } label: {
          Text(choice.name).font(font.weight(on ? .semibold : .regular)).lineLimit(1)
            .foregroundStyle(on ? Color.paper : Color.primary)
            .padding(.horizontal, padding)
            #if os(iOS)
              .frame(maxWidth: .infinity, minHeight: 44)
            #else
              .frame(maxWidth: .infinity, minHeight: 28)
            #endif
            .background(on ? Color.inkAccent : .clear, in: Capsule())
            .contentShape(Capsule())
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
      }
    }
    .padding(3).background(Color.rail, in: Capsule())
    .accessibilityElement(children: .contain).accessibilityLabel(title)
  }
}
