import SwiftUI

enum Radius {
  static let card: CGFloat = 24
  static let inner: CGFloat = 14
  static let chip: CGFloat = 9
}
enum Space {
  static let xs: CGFloat = 4
  static let s: CGFloat = 8
  static let m: CGFloat = 12
  static let l: CGFloat = 18
  static let xl: CGFloat = 28
}

enum CardStyle: Equatable {
  case plain
  case tinted(Tone)
  case sunk
  case outline
}

// A raised sheet of paper. Every group of content on a page sits on one.
struct CardSurface: ViewModifier {
  var style = CardStyle.plain
  var padding: CGFloat = Space.l
  @Environment(\.colorScheme) private var scheme
  func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
    content.padding(padding).frame(maxWidth: .infinity, alignment: .leading)
      .background {
        switch style {
        case .plain: shape.fill(Palette.card)
        case .tinted(let tone):
          shape.fill(Palette.card).overlay(shape.fill(tone.wash))
        case .sunk: shape.fill(Palette.well)
        case .outline: shape.fill(Palette.card.opacity(0.4))
        }
      }
      .overlay {
        shape.strokeBorder(
          borderColor, style: StrokeStyle(lineWidth: 1, dash: style == .outline ? [5, 4] : []))
      }
      .shadow(
        color: Palette.shadow.opacity(lifted ? (scheme == .dark ? 0.35 : 0.09) : 0),
        radius: 14, x: 0, y: 6)
  }
  private var lifted: Bool { style != .sunk && style != .outline }
  private var borderColor: Color {
    if case .tinted(let tone) = style { return tone.fill.opacity(0.28) }
    return Palette.line
  }
}
extension View {
  func card(_ style: CardStyle = .plain, padding: CGFloat = Space.l) -> some View {
    modifier(CardSurface(style: style, padding: padding))
  }
  // A small inset panel inside a card.
  func well(_ tone: Tone? = nil, padding: CGFloat = Space.m) -> some View {
    self.padding(padding).frame(maxWidth: .infinity, alignment: .leading)
      .background(
        RoundedRectangle(cornerRadius: Radius.inner, style: .continuous)
          .fill(tone?.wash ?? Palette.well))
  }
}

// Title row for a card, with an optional action on the trailing edge.
struct CardHeader<Trailing: View>: View {
  let title: String
  var subtitle: String?
  var icon: String?
  var tone = Tone.neutral
  @ViewBuilder var trailing: Trailing
  init(
    _ title: String, subtitle: String? = nil, icon: String? = nil, tone: Tone = .neutral,
    @ViewBuilder trailing: () -> Trailing = { EmptyView() }
  ) {
    self.title = title
    self.subtitle = subtitle
    self.icon = icon
    self.tone = tone
    self.trailing = trailing()
  }
  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: Space.s) {
      if let icon {
        Image(systemName: icon).font(.system(.subheadline, weight: .semibold))
          .foregroundStyle(tone == .neutral ? Palette.ink2 : tone.ink).accessibilityHidden(true)
      }
      VStack(alignment: .leading, spacing: 2) {
        Text(title).font(Typo.cardTitle).foregroundStyle(Palette.ink)
          .accessibilityAddTraits(.isHeader)
        if let subtitle {
          Text(subtitle).font(Typo.small).foregroundStyle(Palette.ink2)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      Spacer(minLength: Space.s)
      trailing
    }
  }
}

// A text button for the trailing edge of a card header.
struct LinkButton: View {
  let title: String
  var icon: String? = "chevron.right"
  var tone = Tone.beak
  let action: () -> Void
  init(_ title: String, icon: String? = "chevron.right", tone: Tone = .beak, action: @escaping () -> Void) {
    self.title = title
    self.icon = icon
    self.tone = tone
    self.action = action
  }
  var body: some View {
    Button(action: action) {
      HStack(spacing: 3) {
        Text(title)
        if let icon { Image(systemName: icon).font(.caption2.weight(.bold)) }
      }
      .font(.system(.subheadline, design: .rounded).weight(.semibold)).foregroundStyle(tone.ink)
      .padding(.vertical, 6).contentShape(Rectangle())
    }.buttonStyle(.plain)
  }
}

// Adaptive columns. Cards flow into the shortest column, so one page works on
// a phone, a tablet in either orientation and a wide Mac window.
struct Board: Layout {
  var spacing: CGFloat = 16
  var minColumn: CGFloat = 330
  var maxColumns = 3
  struct Span: LayoutValueKey { static let defaultValue = 1 }
  func columns(for width: CGFloat) -> Int {
    max(1, min(maxColumns, Int((width + spacing) / (minColumn + spacing))))
  }
  private func arrange(_ width: CGFloat, _ subviews: Subviews) -> (frames: [CGRect], height: CGFloat) {
    let n = columns(for: width)
    let column = (width - spacing * CGFloat(n - 1)) / CGFloat(n)
    var heights = Array(repeating: CGFloat(0), count: n)
    var frames = [CGRect]()
    for view in subviews {
      let wanted = view[Span.self]
      let span = wanted <= 0 ? n : min(n, wanted)
      var start = 0
      var top = CGFloat.greatestFiniteMagnitude
      for i in 0...(n - span) {
        let y = heights[i..<(i + span)].max() ?? 0
        if y < top - 0.5 {
          top = y
          start = i
        }
      }
      let w = column * CGFloat(span) + spacing * CGFloat(span - 1)
      let h = view.sizeThatFits(ProposedViewSize(width: w, height: nil)).height
      frames.append(CGRect(x: CGFloat(start) * (column + spacing), y: top, width: w, height: h))
      for i in start..<(start + span) { heights[i] = top + h + spacing }
    }
    return (frames, max(0, (heights.max() ?? 0) - spacing))
  }
  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let width = proposal.width ?? 700
    return CGSize(width: width, height: arrange(width, subviews).height)
  }
  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    let frames = arrange(bounds.width, subviews).frames
    for (view, frame) in zip(subviews, frames) {
      view.place(
        at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), anchor: .topLeading,
        proposal: ProposedViewSize(width: frame.width, height: frame.height))
    }
  }
}
extension View {
  // Number of board columns to cover. Zero means the full width.
  func boardSpan(_ columns: Int) -> some View { layoutValue(key: Board.Span.self, value: columns) }
  var boardFull: some View { boardSpan(0) }
}

// The scrolling canvas every screen uses. It sets the background mood, the
// side margins for the device, and publishes the usable width.
struct Page<Content: View>: View {
  var mood = Mood.dawn
  @ViewBuilder var content: Content
  @Environment(\.deck) private var deck
  init(_ mood: Mood = .dawn, @ViewBuilder content: () -> Content) {
    self.mood = mood
    self.content = content()
  }
  var body: some View {
    GeometryReader { geo in
      let margin: CGFloat = deck == .phone ? 16 : deck == .pad ? 24 : 30
      let width = min(geo.size.width - margin * 2, 1560)
      ScrollView {
        VStack(alignment: .leading, spacing: Space.l) { content }
          .frame(width: max(0, width), alignment: .leading)
          .padding(.top, deck == .phone ? 8 : 20)
          .padding(.bottom, deck == .desk ? 36 : 120)
          .frame(maxWidth: .infinity)
          .environment(\.pageWidth, width)
      }
      .scrollIndicators(deck == .desk ? .automatic : .hidden)
    }
    .background(PaperBackground(mood: mood))
  }
}

// Eyebrow, title and the page's one-sentence summary.
struct PageHeader<Accessory: View>: View {
  let eyebrow: String
  let title: String
  var narrative: [Narrative.Part] = []
  @ViewBuilder var accessory: Accessory
  @Environment(\.deck) private var deck
  init(
    eyebrow: String, title: String, narrative: [Narrative.Part] = [],
    @ViewBuilder accessory: () -> Accessory = { EmptyView() }
  ) {
    self.eyebrow = eyebrow
    self.title = title
    self.narrative = narrative
    self.accessory = accessory()
  }
  var body: some View {
    VStack(alignment: .leading, spacing: Space.s) {
      HStack(alignment: .top) {
        VStack(alignment: .leading, spacing: 2) {
          Overline(eyebrow)
          Text(title).font(deck == .phone ? Typo.serif(.title, .bold) : Typo.pageTitle)
            .foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
        }
        Spacer(minLength: Space.m)
        accessory
      }
      if !narrative.isEmpty {
        Narrative(narrative, font: deck == .phone ? Typo.serif(.title3, .medium) : Typo.narrative)
          .frame(maxWidth: 760, alignment: .leading)
      }
    }
  }
}

// A dotted tear line, as on a ticket.
struct Perforation: View {
  var vertical = false
  var body: some View {
    Line(vertical: vertical).stroke(
      Palette.line, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [1, 5])
    )
    .frame(width: vertical ? 2 : nil, height: vertical ? nil : 2).accessibilityHidden(true)
  }
  private struct Line: Shape {
    var vertical: Bool
    func path(in rect: CGRect) -> Path {
      var p = Path()
      if vertical {
        p.move(to: CGPoint(x: rect.midX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
      } else {
        p.move(to: CGPoint(x: rect.minX, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
      }
      return p
    }
  }
}

struct Hairline: View {
  var body: some View { Rectangle().fill(Palette.line).frame(height: 1).accessibilityHidden(true) }
}
