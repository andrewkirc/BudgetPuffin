// SPDX-License-Identifier: MPL-2.0
import Charts
import SwiftUI

extension Workspace {
  // Keep the controls beside a projection when both fit, so changes stay in view.
  @ViewBuilder func wealthColumns<Main: View, Aside: View>(
    @ViewBuilder main: () -> Main, @ViewBuilder aside: () -> Aside
  ) -> some View {
    if twoColumns {
      HStack(alignment: .top, spacing: 22) {
        VStack(alignment: .leading, spacing: 22) { main() }
        aside().frame(width: sideWidth).environment(\.compactCanvas, true)
      }.fixedSize(horizontal: false, vertical: true)
    } else {
      main()
      aside()
    }
  }
}

// Switch pairs of controls and figures to a vertical stack in a narrow detail pane.
extension View {
  // Bordered buttons add their own padding, which brings this to 44 points.
  @ViewBuilder func tapHeight() -> some View {
    #if os(iOS)
      frame(minHeight: 32)
    #else
      self
    #endif
  }
}

struct WealthPair<Content: View>: View {
  var alignment = VerticalAlignment.center
  @Environment(\.compactCanvas) private var compact
  @Environment(\.dynamicTypeSize) private var type
  @ViewBuilder var content: () -> Content

  var body: some View {
    let layout =
      compact || type.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
      : AnyLayout(HStackLayout(alignment: alignment, spacing: 28))
    layout { content() }
  }
}

struct WealthMetrics: View {
  typealias Metric = (value: String, title: String, note: String)
  let main: Metric
  let second: Metric
  let third: Metric
  var warning = false
  @Environment(\.compactCanvas) private var compact
  @Environment(\.dynamicTypeSize) private var type

  init(_ main: Metric, _ second: Metric, _ third: Metric, warning: Bool = false) {
    self.main = main
    self.second = second
    self.third = third
    self.warning = warning
  }

  var body: some View {
    if compact || type.isAccessibilitySize {
      VStack(alignment: .leading, spacing: 14) {
        figure(main, primary: true)
        Divider()
        if type.isAccessibilitySize {
          figure(second)
          figure(third)
        } else {
          HStack(alignment: .top, spacing: 14) {
            figure(second)
            figure(third)
          }
        }
      }
    } else {
      HStack(alignment: .top, spacing: 18) {
        figure(main, primary: true)
        Divider()
        figure(second)
        Divider()
        figure(third)
      }.fixedSize(horizontal: false, vertical: true)
    }
  }

  private func figure(_ item: Metric, primary: Bool = false) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(item.title).font(.subheadline.weight(.semibold))
      Text(item.value)
        .font(.editorial(primary ? 35 : (compact ? 23 : 29)))
        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.55)
        .foregroundStyle(primary ? (warning ? Color.coral : Color.inkAccent) : Color.primary)
        .frame(minHeight: compact && !primary ? 27 : 42, alignment: .leading)
      Text(item.note).font(.callout).foregroundStyle(Color.subtle)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
  }
}

// Two portions capped at the same limit. Labels and exact amounts live alongside the track.
struct WealthTrack: View {
  let part: Int
  let total: Int
  var reserved = 0
  var color = Color.inkAccent
  var reservedColor = Color.amber

  var body: some View {
    GeometryReader { geo in
      let fraction = min(1, CGFloat(max(0, part)) / CGFloat(max(1, total)))
      let next = min(1 - fraction, CGFloat(max(0, reserved)) / CGFloat(max(1, total)))
      HStack(spacing: 0) {
        color.frame(width: geo.size.width * fraction)
        reservedColor.frame(width: geo.size.width * next)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(.secondary.opacity(0.14))
      .clipShape(Capsule())
    }
    .frame(height: 9)
    .accessibilityHidden(true)
  }
}

struct WealthChart: View {
  let values: [Int]
  var comparison: [Int] = []
  var monthly = false
  var year = cal.component(.year, from: Date())
  @State private var selected: Int?
  @Environment(\.compactCanvas) private var compact

  private func label(_ index: Int) -> String {
    if monthly { return index == 0 ? "Now" : "\(index) mo" }
    return String(year + index)
  }

  private var ticks: [Int] {
    let last = values.count - 1
    let n = min(last, compact ? 3 : 5)
    return (0...n).map { $0 * last / max(1, n) }
  }

  private func amount(_ cents: Int) -> Double { Double(cents) / 100 }

  var body: some View {
    let index = min(max(0, selected ?? (values.count - 1)), values.count - 1)
    VStack(alignment: .leading, spacing: 10) {
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 12) { readout(index) }
        VStack(alignment: .leading, spacing: 4) { readout(index) }
      }
      Chart {
        ForEach(values.indices, id: \.self) { i in
          AreaMark(x: .value("Period", i), y: .value("Balance", amount(values[i])))
            .foregroundStyle(
              LinearGradient(
                colors: [Color.inkAccent.opacity(0.19), Color.inkAccent.opacity(0.015)],
                startPoint: .top, endPoint: .bottom))
          LineMark(
            x: .value("Period", i), y: .value("Balance", amount(values[i])),
            series: .value("Scenario", "Base")
          )
          .foregroundStyle(Color.inkAccent)
          .lineStyle(StrokeStyle(lineWidth: 2.5, lineJoin: .round))
        }
        ForEach(comparison.indices, id: \.self) { i in
          LineMark(
            x: .value("Period", i), y: .value("Alternative", amount(comparison[i])),
            series: .value("Scenario", "Alternative")
          )
          .foregroundStyle(Color.sea)
          .lineStyle(StrokeStyle(lineWidth: 2, lineJoin: .round, dash: [5, 4]))
        }
        if selected != nil {
          RuleMark(x: .value("Selected", index)).foregroundStyle(Color.subtle)
        }
        PointMark(x: .value("Period", index), y: .value("Balance", amount(values[index])))
          .foregroundStyle(Color.inkAccent)
        if comparison.indices.contains(index) {
          PointMark(x: .value("Period", index), y: .value("Alternative", amount(comparison[index])))
            .foregroundStyle(Color.sea)
        }
      }
      .chartXAxis {
        AxisMarks(values: ticks) { tick in
          AxisValueLabel(
            centered: false,
            anchor: tick.index == 0
              ? .topLeading : (tick.index == ticks.count - 1 ? .topTrailing : .top)
          ) {
            if let i = tick.as(Int.self) { Text(label(i)).foregroundStyle(Color.subtle) }
          }
        }
      }
      .chartYAxis {
        AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { tick in
          AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6, dash: [3, 3]))
          AxisValueLabel {
            if let y = tick.as(Double.self) {
              Text(
                y.formatted(
                  .currency(code: "USD").notation(.compactName).precision(.fractionLength(0...1)))
              ).foregroundStyle(Color.subtle)
            }
          }
        }
      }
      .chartXSelection(value: $selected)
      .frame(height: compact ? 152 : 178)
      .accessibilityLabel("Forecast")
      .accessibilityValue(
        "\(values[0].wholeUSD) in \(label(0)), \(values[values.count - 1].wholeUSD) in \(label(values.count - 1))"
      )
    }
  }

  @ViewBuilder private func readout(_ index: Int) -> some View {
    Text(label(index)).font(.callout.weight(.semibold))
    Text(
      (comparison.isEmpty ? "" : "Base  ") + (monthly ? values[index].usd : values[index].wholeUSD)
    )
    .monospacedDigit().foregroundStyle(Color.inkAccent)
    if comparison.indices.contains(index) {
      Text("Alt.  " + comparison[index].usd).monospacedDigit().foregroundStyle(Color.sea)
    }
  }
}

struct WealthSheet<Content: View>: View {
  let title: String
  let footer: EditFooter
  @ViewBuilder var content: () -> Content

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(title).font(.editorial(26)).lineLimit(2).minimumScaleFactor(0.75)
        .padding(.horizontal, 22).padding(.vertical, 16)
        .accessibilityAddTraits(.isHeader)
      Divider()
      ScrollView {
        VStack(alignment: .leading, spacing: 15) {
          content()
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .scrollDismissesKeyboard(.interactively)
      Divider()
      footer.padding(.horizontal, 22).padding(.vertical, 15)
        #if os(iOS)
          .controlSize(.large)
        #endif
    }
    .background(Color.paper)
    .tint(Color.inkAccent)
    .textFieldStyle(.paper)
    .interactiveDismissDisabled()  // A stray swipe never discards an edit.
    #if os(macOS)
      .frame(width: 540, height: 570)
    #endif
  }
}

struct AnnualTable: View {
  let headings: [String]
  let rows: [[String]]
  @State private var width: CGFloat = 0
  @Environment(\.compactCanvas) private var compact
  @Environment(\.dynamicTypeSize) private var type

  var body: some View {
    if compact || type.isAccessibilitySize {
      VStack(alignment: .leading, spacing: 0) {
        HStack {
          Text(headings[0])
          Spacer()
          Text(headings.last ?? "")
        }
        .font(.callout.weight(.semibold)).foregroundStyle(Color.subtle)
        .padding(.bottom, 8)
        ForEach(rows.indices, id: \.self) { index in
          let row = rows[index]
          Divider()
          DisclosureGroup {
            ForEach(1..<(row.count - 1), id: \.self) { col in
              LabeledContent(headings[col], value: row[col]).padding(.vertical, 5)
            }
          } label: {
            HStack {
              Text(row[0]).fontWeight(.semibold)
              Spacer()
              Text(row.last ?? "").foregroundStyle(Color.inkAccent)
                .accessibilityLabel("\(headings.last ?? "") \(row.last ?? "")")
            }.frame(minHeight: 44)
          }
        }
      }.monospacedDigit()
    } else {
      ScrollView(.horizontal) {
        Grid(alignment: .trailing, horizontalSpacing: 18, verticalSpacing: 10) {
          GridRow {
            ForEach(headings, id: \.self) { title in Text(title).fontWeight(.semibold) }
          }.foregroundStyle(Color.subtle)
          ForEach(rows.indices, id: \.self) { index in
            Divider().gridCellUnsizedAxes(.horizontal)
            let row = rows[index]
            GridRow {
              ForEach(row.indices, id: \.self) { col in
                Text(row[col]).fixedSize()
                  .foregroundStyle(col == row.count - 1 ? Color.inkAccent : .primary)
                  .accessibilityLabel("\(headings[col]) \(row[col])")
                  .frame(maxWidth: col > 0 ? .infinity : nil, alignment: .trailing)
              }
            }
          }
        }
        .monospacedDigit()
        .frame(minWidth: width)
      }
      .scrollBounceBehavior(.basedOnSize)
      .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
    }
  }
}
