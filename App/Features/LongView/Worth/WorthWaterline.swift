import SwiftUI

// The signature picture for net worth. What you own floats above a waterline,
// stacked by kind. What you owe hangs below it. A bracket marks the part that
// stays above water once the debts are matched: that is net worth.
struct WorthSegment: Identifiable {
  let id: String
  let label: String
  let cents: Int
  let tone: Tone
  let icon: String
  var owed = false
}

extension Statement {
  // Every asset segment, adding up to `assets` exactly.
  var worthAssetSegments: [WorthSegment] {
    var list = AssetKind.allCases.map { kind -> WorthSegment in
      let total = accounts.filter { $0.kind == kind }.reduce(kind == .cash ? checking : 0) {
        $0 + $1.value
      }
      return WorthSegment(
        id: kind.rawValue, label: kind.rawValue, cents: total, tone: kind.worthTone,
        icon: kind.worthIcon)
    }
    list.append(
      WorthSegment(id: "property", label: "Property", cents: property, tone: .kelp, icon: "house.fill"))
    return list
  }
  // Every liability segment, adding up to `liabilities` exactly.
  var worthDebtSegments: [WorthSegment] {
    [
      WorthSegment(id: "cards", label: "Posted cards", cents: cards, tone: .beak, icon: "creditcard.fill", owed: true),
      WorthSegment(id: "loans", label: "Loans", cents: loans, tone: .coral, icon: "doc.text.fill", owed: true),
      WorthSegment(id: "mortgage", label: "Mortgage", cents: mortgage, tone: .plum, icon: "house.lodge.fill", owed: true),
    ]
  }
}

struct WorthWaterline: View {
  let statement: Statement
  var barHeight: CGFloat = 300
  @Environment(\.deck) private var deck
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var risen = false

  private struct Placed {
    let segment: WorthSegment
    let top: CGFloat
    let bottom: CGFloat
    var label: CGFloat
  }
  private struct Layout {
    var above = [Placed]()
    var below = [Placed]()
    var water: CGFloat = 0
    var height: CGFloat = 0
    var assetTop: CGFloat = 0
    var reflect: CGFloat = 0
  }

  @ScaledMetric(relativeTo: .footnote) private var labelGap: CGFloat = 37

  // Proportional bars with a minimum height, labels spread so they never collide.
  private func layout() -> Layout {
    let ups = statement.worthAssetSegments.filter { $0.cents > 0 }
    let downs = statement.worthDebtSegments.filter { $0.cents > 0 }
    let total = Double(max(1, statement.assets + statement.liabilities))
    let scale = Double(barHeight) / total
    func size(_ cents: Int) -> CGFloat { max(4, CGFloat(Double(cents) * scale)) }
    let aboveH = ups.reduce(CGFloat(0)) { $0 + size($1.cents) }
    let belowH = downs.reduce(CGFloat(0)) { $0 + size($1.cents) }
    let gap = labelGap
    let pad: CGFloat = 16
    let aboveSpace = max(aboveH, belowH, CGFloat(ups.count) * gap) + pad
    let belowSpace = max(belowH, CGFloat(downs.count) * gap) + pad
    var out = Layout()
    out.water = aboveSpace
    out.height = aboveSpace + belowSpace
    out.assetTop = out.water - aboveH
    out.reflect = out.water - belowH
    var y = out.assetTop
    for segment in ups {
      let h = size(segment.cents)
      out.above.append(Placed(segment: segment, top: y, bottom: y + h, label: y + h / 2))
      y += h
    }
    y = out.water
    for segment in downs {
      let h = size(segment.cents)
      out.below.append(Placed(segment: segment, top: y, bottom: y + h, label: y + h / 2))
      y += h
    }
    spread(&out.above, low: gap / 2 + 2, high: out.water - gap / 2 - 2)
    spread(&out.below, low: out.water + gap / 2 + 2, high: out.height - gap / 2)
    return out
  }
  private func spread(_ items: inout [Placed], low: CGFloat, high: CGFloat) {
    guard !items.isEmpty else { return }
    let gap = labelGap
    for i in items.indices {
      let floor = i == 0 ? low : items[i - 1].label + gap
      items[i].label = max(items[i].label, floor)
    }
    for i in items.indices.reversed() {
      let ceiling = i == items.count - 1 ? high : items[i + 1].label - gap
      items[i].label = min(items[i].label, ceiling)
    }
    for i in items.indices {
      let floor = i == 0 ? low : items[i - 1].label + gap
      items[i].label = max(items[i].label, floor)
    }
  }

  var body: some View {
    let plan = layout()
    let empty = statement.assets == 0 && statement.liabilities == 0
    GeometryReader { geo in
      let w = geo.size.width
      let narrow = w < 520
      let gutter: CGFloat = narrow ? min(112, w * 0.3) : min(150, w * 0.26)
      let column: CGFloat = narrow ? min(92, w * 0.24) : min(170, w * 0.3)
      let columnX = gutter
      let labelX = columnX + column + (narrow ? 22 : 34)
      ZStack(alignment: .topLeading) {
        water(plan, width: w)
        if !empty {
          bars(plan, x: columnX, width: column, frame: w)
          leaders(plan, from: columnX + column, to: labelX - 4)
          labels(plan, x: labelX, width: max(60, w - labelX))
          bracket(plan, x: columnX - 12, columnEnd: columnX + column)
        }
      }
    }
    .frame(height: plan.height)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Net worth waterline")
    .accessibilityValue(summary)
    .accessibilityIdentifier("worth.waterline")
    .onAppear {
      if reduceMotion {
        risen = true
      } else {
        withAnimation(.spring(duration: 0.9, bounce: 0.2).delay(0.1)) { risen = true }
      }
    }
  }

  // Sky above, sea below, and a soft wave at the line itself.
  private func water(_ plan: Layout, width: CGFloat) -> some View {
    ZStack(alignment: .topLeading) {
      LinearGradient(
        colors: [Tone.dusk.fill.opacity(0.10), Tone.sea.fill.opacity(0.22)], startPoint: .top,
        endPoint: .bottom
      )
      .frame(width: width, height: plan.height - plan.water)
      .offset(y: plan.water)
      WorthWave(amplitude: 3, waves: max(3, Double(width / 70)))
        .stroke(Tone.sea.fill.opacity(0.85), style: StrokeStyle(lineWidth: 2, lineCap: .round))
        .frame(width: width, height: 10).offset(y: plan.water - 5)
      HStack(spacing: 4) {
        Image(systemName: "water.waves")
        Text("Waterline")
      }
      .font(.system(.caption, design: .rounded).weight(.bold)).foregroundStyle(Tone.sea.ink)
      .offset(x: 2, y: plan.water + 6)
    }
    .frame(width: width, height: plan.height, alignment: .topLeading)
    .clipShape(RoundedRectangle(cornerRadius: Radius.inner, style: .continuous))
  }

  private func bars(_ plan: Layout, x: CGFloat, width: CGFloat, frame: CGFloat) -> some View {
    ZStack(alignment: .topLeading) {
      ForEach(plan.above, id: \.segment.id) { item in
        block(item, width: width).offset(x: x, y: item.top)
      }
      ForEach(plan.below, id: \.segment.id) { item in
        block(item, width: width * 0.86).offset(x: x + width * 0.07, y: item.top)
      }
    }
    .frame(width: frame, height: plan.height, alignment: .topLeading)
    .scaleEffect(
      x: 1, y: risen ? 1 : 0.02,
      anchor: UnitPoint(x: 0, y: plan.height > 0 ? plan.water / plan.height : 0.5))
  }
  private func block(_ item: Placed, width: CGFloat) -> some View {
    let h = item.bottom - item.top
    let shape = RoundedRectangle(cornerRadius: min(6, h / 2), style: .continuous)
    return shape.fill(item.segment.tone.fill.opacity(item.segment.owed ? 0.55 : 0.9))
      .overlay {
        if item.segment.owed {
          WorthHatch().stroke(item.segment.tone.fill, lineWidth: 1.2).clipShape(shape)
        }
      }
      .overlay(shape.strokeBorder(Palette.card.opacity(0.9), lineWidth: 1))
      .frame(width: width, height: max(1, h - 1))
  }

  private func leaders(_ plan: Layout, from: CGFloat, to: CGFloat) -> some View {
    Path { path in
      for item in plan.above + plan.below {
        let mid = (item.top + item.bottom) / 2
        path.move(to: CGPoint(x: from + 3, y: mid))
        path.addLine(to: CGPoint(x: from + (to - from) * 0.45, y: mid))
        path.addLine(to: CGPoint(x: to, y: item.label))
      }
    }
    .stroke(Palette.ink3.opacity(0.6), style: StrokeStyle(lineWidth: 1, lineCap: .round, lineJoin: .round))
    .opacity(risen ? 1 : 0)
  }

  private func labels(_ plan: Layout, x: CGFloat, width: CGFloat) -> some View {
    ZStack(alignment: .topLeading) {
      ForEach(plan.above + plan.below, id: \.segment.id) { item in
        VStack(alignment: .leading, spacing: 0) {
          HStack(spacing: 4) {
            Image(systemName: item.segment.icon).font(.caption2.weight(.bold))
              .foregroundStyle(item.segment.tone.ink)
            Text(item.segment.label).font(Typo.small.weight(.semibold)).foregroundStyle(Palette.ink2)
              .lineLimit(1).minimumScaleFactor(0.8)
          }
          Money(
            item.segment.owed ? -item.segment.cents : item.segment.cents, size: .small,
            tone: item.segment.owed ? .coral : nil, weight: .semibold)
        }
        .frame(width: width, alignment: .leading)
        .frame(height: labelGap)
        .offset(x: x, y: item.label - labelGap / 2)
      }
    }
  }

  // Net worth is the part of the stack that stays above once the debts are
  // matched against it, so the bracket spans from the top to the reflection.
  private func bracket(_ plan: Layout, x: CGFloat, columnEnd: CGFloat) -> some View {
    let worth = statement.worth
    let tone: Tone = worth < 0 ? .coral : .dusk
    let top = min(plan.assetTop, plan.reflect)
    let bottom = max(plan.assetTop, plan.reflect)
    let mid = (top + bottom) / 2
    return ZStack(alignment: .topLeading) {
      Path { path in
        path.move(to: CGPoint(x: x + 6, y: top))
        path.addLine(to: CGPoint(x: x, y: top))
        path.addLine(to: CGPoint(x: x, y: bottom))
        path.addLine(to: CGPoint(x: x + 6, y: bottom))
      }
      .stroke(tone.fill, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
      Path { path in
        path.move(to: CGPoint(x: x + 6, y: plan.reflect))
        path.addLine(to: CGPoint(x: columnEnd + 6, y: plan.reflect))
      }
      .stroke(tone.ink.opacity(0.8), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
      VStack(alignment: .trailing, spacing: 0) {
        Text("Net worth").font(.system(.caption, design: .rounded).weight(.bold))
          .foregroundStyle(tone.ink)
        Text(worth.compact).font(.system(.headline, design: .rounded).weight(.bold))
          .monospacedDigit().foregroundStyle(tone.ink).lineLimit(1).minimumScaleFactor(0.6)
      }
      .frame(width: max(40, x - 8), alignment: .trailing)
      .offset(y: max(0, min(plan.height - 34, mid - 17)))
    }
    .opacity(risen ? 1 : 0)
  }

  private var summary: String {
    let ups = statement.worthAssetSegments.filter { $0.cents > 0 }
      .map { "\($0.label) \($0.cents.usd)" }.joined(separator: ", ")
    let downs = statement.worthDebtSegments.filter { $0.cents > 0 }
      .map { "\($0.label) \($0.cents.usd)" }.joined(separator: ", ")
    return
      "Above the waterline, assets of \(statement.assets.usd): \(ups.isEmpty ? "none" : ups). "
      + "Below it, liabilities of \(statement.liabilities.usd): \(downs.isEmpty ? "none" : downs). "
      + "Net worth is \(statement.worth.usd)."
  }
}

// A gentle sine wave across the width.
struct WorthWave: Shape {
  var amplitude: CGFloat = 3
  var waves: Double = 6
  func path(in rect: CGRect) -> Path {
    var path = Path()
    let steps = 120
    for i in 0...steps {
      let t = Double(i) / Double(steps)
      let x = rect.minX + rect.width * t
      let y = rect.midY + amplitude * sin(t * waves * 2 * .pi)
      if i == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
    }
    return path
  }
}

// Diagonal lines that mark money owed, so the picture reads without color.
struct WorthHatch: Shape {
  var spacing: CGFloat = 7
  func path(in rect: CGRect) -> Path {
    var path = Path()
    var x = rect.minX - rect.height
    while x < rect.maxX {
      path.move(to: CGPoint(x: x, y: rect.maxY))
      path.addLine(to: CGPoint(x: x + rect.height, y: rect.minY))
      x += spacing
    }
    return path
  }
}
