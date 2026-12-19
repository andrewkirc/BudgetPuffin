import SwiftUI

// Small pieces shared by the three long-view pages in this folder. Every type
// starts with "Future" so it cannot clash with another feature.

extension AppModel {
  // Edits one person's runway and retirement assumptions in place.
  func futureProfile(_ id: Int) -> Binding<Profile> {
    Binding(
      get: { self.finances.profiles[id] ?? Profile() },
      set: { self.finances.profiles[id] = $0 })
  }
  var futureSafety: Safety { finances.safety(statement, owner: owner) }
  // The home the page is looking at: the current one or the second-home scenario.
  var futureHome: Binding<Home> {
    Binding(
      get: { self.secondHome ? self.finances.second : self.finances.home },
      set: { if self.secondHome { self.finances.second = $0 } else { self.finances.home = $0 } })
  }
}

// Months as the figure tiles show them, like "3.21 mo".
func futureLength(_ months: Double?) -> String {
  guard let months else { return "—" }
  return months >= 1200 ? "100+ yr" : String(format: "%.2f mo", months)
}
// Months in a sentence, like "3.2 months".
func futureMonths(_ months: Double?) -> String {
  guard let months else { return "an unknown time" }
  if months >= 1200 { return "more than 100 years" }
  return String(format: "%.1f months", months)
}
// 315 becomes "26 years 3 months".
func futureSpan(_ months: Int) -> String {
  let years = months / 12
  let rest = months % 12
  var parts = [String]()
  if years > 0 { parts.append("\(years) \(years == 1 ? "year" : "years")") }
  if rest > 0 || years == 0 { parts.append("\(rest) \(rest == 1 ? "month" : "months")") }
  return parts.joined(separator: " ")
}
// The calendar year that is `years` after the demo day.
func futureYear(_ years: Int) -> Int { cal.component(.year, from: snapshot) + years }

// MARK: Two panes

// On a wide canvas the figures and charts sit beside a column of inputs. On a
// narrow one everything stacks, with the answer first and the inputs below.
struct FutureSplit<Main: View, Side: View>: View {
  @Environment(\.pageWidth) private var width
  @ViewBuilder var main: Main
  @ViewBuilder var side: Side
  init(@ViewBuilder main: () -> Main, @ViewBuilder side: () -> Side) {
    self.main = main()
    self.side = side()
  }
  var body: some View {
    if width >= 860 {
      HStack(alignment: .top, spacing: Space.l) {
        VStack(alignment: .leading, spacing: Space.l) { main }
          .frame(maxWidth: .infinity, alignment: .topLeading)
        VStack(alignment: .leading, spacing: Space.l) { side }
          .frame(width: width >= 1100 ? 380 : 340, alignment: .topLeading)
      }
    } else {
      VStack(alignment: .leading, spacing: Space.l) {
        main
        side
      }
    }
  }
}

// Two fields on one line. They share the width equally.
struct FuturePair<A: View, B: View>: View {
  @ViewBuilder var first: A
  @ViewBuilder var second: B
  init(@ViewBuilder _ first: () -> A, @ViewBuilder _ second: () -> B) {
    self.first = first()
    self.second = second()
  }
  var body: some View {
    HStack(alignment: .top, spacing: Space.m) {
      first.frame(maxWidth: .infinity, alignment: .topLeading)
      second.frame(maxWidth: .infinity, alignment: .topLeading)
    }
  }
}

// A typed number with an optional slider underneath, so a what-if can be
// dragged with a thumb as well as typed. Values stay integers.
struct FutureDial: View {
  let label: String
  @Binding var value: Int
  var places = 0
  var range = 0...999_999_999
  var slide: ClosedRange<Int>?
  var prefix: String?
  var suffix: String?
  var hint: String?
  var tone = Tone.dusk
  var id: String?
  init(
    _ label: String, value: Binding<Int>, places: Int = 0, range: ClosedRange<Int> = 0...999_999_999,
    slide: ClosedRange<Int>? = nil, prefix: String? = nil, suffix: String? = nil,
    hint: String? = nil, tone: Tone = .dusk, id: String? = nil
  ) {
    self.label = label
    _value = value
    self.places = places
    self.range = range
    self.slide = slide
    self.prefix = prefix
    self.suffix = suffix
    self.hint = hint
    self.tone = tone
    self.id = id
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      NumberField(label, value: $value, places: places, range: range, prefix: prefix, suffix: suffix)
        .accessibilityIdentifier(id ?? "")
      if let slide {
        Slider(
          value: Binding(
            get: { Double(min(max(value, slide.lowerBound), slide.upperBound)) },
            set: { value = min(max(Int($0.rounded()), range.lowerBound), range.upperBound) }),
          in: Double(slide.lowerBound)...Double(slide.upperBound)
        )
        .tint(tone.fill).accessibilityLabel("\(label) slider")
        .accessibilityValue((prefix ?? "") + decimalText(value, places) + (suffix ?? ""))
        .frame(minHeight: 28)
      }
      if let hint {
        Text(hint).font(Typo.small).foregroundStyle(Palette.ink2)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }
}

// A person's name above their fields.
struct FutureWho: View {
  let member: Member
  var body: some View {
    HStack(spacing: Space.s) {
      Avatar(member, size: 26, ring: false)
      Text(member.name).font(Typo.round(.subheadline)).foregroundStyle(Palette.ink)
    }
    .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
  }
}

// MARK: Legend

// A legend that does not rely on color: each entry also shows the line style.
struct FutureLegend: View {
  struct Entry: Identifiable {
    let id = UUID()
    var label: String
    var color: Color
    var dash: [CGFloat] = []
    var width: CGFloat = 2.5
  }
  let entries: [Entry]
  var body: some View {
    FlowRow(spacing: 14, lineSpacing: 4) {
      ForEach(entries) { entry in
        HStack(spacing: 6) {
          Capsule().fill(.clear).frame(width: 26, height: 4)
            .overlay {
              Line().stroke(
                entry.color,
                style: StrokeStyle(lineWidth: entry.width, lineCap: .round, dash: entry.dash))
            }
          Text(entry.label).font(Typo.small).foregroundStyle(Palette.ink2)
        }
      }
    }
    .accessibilityHidden(true)
  }
  private struct Line: Shape {
    func path(in rect: CGRect) -> Path {
      var p = Path()
      p.move(to: CGPoint(x: rect.minX, y: rect.midY))
      p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
      return p
    }
  }
}

// A small chart label that follows the finger or pointer.
struct FutureFlag: View {
  let title: String
  let lines: [(String, String, Tone)]
  var body: some View {
    VStack(alignment: .leading, spacing: 1) {
      Text(title).font(.system(.caption2, design: .rounded).weight(.semibold))
        .foregroundStyle(Palette.ink2)
      ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
        HStack(spacing: 4) {
          Text(line.0).font(.system(.caption2, design: .rounded)).foregroundStyle(Palette.ink2)
          Text(line.1).font(.system(.caption, design: .rounded).weight(.bold)).monospacedDigit()
            .foregroundStyle(line.2.ink)
        }
      }
    }
    .padding(.horizontal, 7).padding(.vertical, 4)
    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.raised))
    .overlay(
      RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Palette.line))
  }
}

// MARK: Annual table

// One table for the home schedule and the retirement table. Wide screens get a
// full-width grid with aligned figures. Narrow ones get compact two-line rows,
// with a button to show every year.
struct FutureTable: View {
  struct Row: Identifiable {
    let id: Int
    var title: String
    var values: [String]
    // Shown in the compact list before it is expanded.
    var keep = true
    var note: String?
  }
  let headers: [String]
  let rows: [Row]
  // The value that leads each compact row.
  var headline = 0
  var unit = "years"
  var identifier = "future.table"
  @State private var expanded = false
  @Environment(\.deck) private var deck

  var body: some View {
    ViewThatFits(in: .horizontal) {
      grid
      compact
    }
    .accessibilityIdentifier(identifier)
  }

  private var grid: some View {
    Grid(alignment: .trailing, horizontalSpacing: Space.m, verticalSpacing: 0) {
      GridRow {
        ForEach(Array(headers.enumerated()), id: \.offset) { index, text in
          Text(text.uppercased()).font(.system(.caption, design: .rounded).weight(.bold))
            .tracking(0.7).foregroundStyle(Palette.ink3).lineLimit(1).fixedSize()
            .frame(maxWidth: .infinity, alignment: index == 0 ? .leading : .trailing)
            .padding(.bottom, 8)
        }
      }
      Hairline()
      ForEach(rows) { row in
        GridRow {
          Text(row.title).font(Typo.round(.callout)).foregroundStyle(Palette.ink)
            .lineLimit(1).fixedSize().frame(maxWidth: .infinity, alignment: .leading)
          ForEach(Array(row.values.enumerated()), id: \.offset) { index, text in
            Text(text).font(Typo.round(.callout, index == headline ? .bold : .medium))
              .monospacedDigit().foregroundStyle(index == headline ? Palette.ink : Palette.ink2)
              .lineLimit(1).fixedSize().frame(maxWidth: .infinity, alignment: .trailing)
          }
        }
        .padding(.vertical, 7)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(spoken(row))
        Hairline().opacity(0.5)
      }
    }
  }

  private var compact: some View {
    let shown = expanded ? rows : rows.filter(\.keep)
    return VStack(alignment: .leading, spacing: 0) {
      ForEach(shown) { row in
        VStack(alignment: .leading, spacing: 4) {
          HStack(alignment: .firstTextBaseline) {
            Text(row.title).font(Typo.round(.callout)).foregroundStyle(Palette.ink)
            Spacer(minLength: Space.s)
            Text(headers[headline + 1]).font(Typo.small).foregroundStyle(Palette.ink3)
            Text(row.values[headline]).font(Typo.round(.callout, .bold)).monospacedDigit()
              .foregroundStyle(Palette.ink)
          }
          FlowRow(spacing: 12, lineSpacing: 2) {
            ForEach(Array(row.values.enumerated()), id: \.offset) { index, text in
              if index != headline {
                HStack(spacing: 4) {
                  Text(headers[index + 1]).foregroundStyle(Palette.ink3)
                  Text(text).monospacedDigit().foregroundStyle(Palette.ink2)
                }
                .font(Typo.small)
              }
            }
          }
        }
        .padding(.vertical, 9)
        .accessibilityElement(children: .combine).accessibilityLabel(spoken(row))
        Hairline().opacity(0.5)
      }
      if shown.count < rows.count || expanded {
        Button {
          withAnimation(.snappy) { expanded.toggle() }
        } label: {
          Text(expanded ? "Show fewer \(unit)" : "Show all \(rows.count) \(unit)")
        }
        .buttonStyle(.puffin(.secondary, compact: true, wide: true, tone: .dusk))
        .padding(.top, Space.m).accessibilityIdentifier("\(identifier).expand")
      }
    }
  }

  private func spoken(_ row: Row) -> String {
    var parts = [row.title]
    for (index, text) in row.values.enumerated() { parts.append("\(headers[index + 1]) \(text)") }
    return parts.joined(separator: ", ")
  }
}
