// SPDX-License-Identifier: MPL-2.0
import SwiftUI

// A button's words stay on one line. When space is short the buttons move, never the words.
//
//   .primary, .secondary, .quiet   how a button looks, with one-line words built in
//   ButtonRow      buttons that belong together
//   SideAction     words with one button beside them
//   HeadingRow     a heading with a small action at its far end
//   MenuButton     a menu that sits with other buttons
//   ShortName      a name inside a button

// MARK: One line of words

extension EnvironmentValues {
  // Set by the layouts below, so their buttons fill the width they're given.
  @Entry fileprivate var fillsButtons = false
}

private struct OneLine: ViewModifier {
  @Environment(\.dynamicTypeSize) private var type
  func body(content: Content) -> some View {
    // The largest text sizes can need a second line. The button is full width by then.
    content.lineLimit(type.isAccessibilitySize ? 2 : 1).minimumScaleFactor(0.9)
      .multilineTextAlignment(.center)
  }
}

private struct ButtonWords: ViewModifier {
  @Environment(\.fillsButtons) private var fills
  func body(content: Content) -> some View {
    content.modifier(OneLine()).frame(maxWidth: fills ? .infinity : nil)
  }
}

extension View {
  // For the label of a button or menu that can't use the styles below.
  func buttonWords() -> some View { modifier(ButtonWords()) }
}

// A system style with one-line words. The button gets its room before any text beside it.
struct OneLineButton<Base: PrimitiveButtonStyle>: PrimitiveButtonStyle {
  let base: Base
  // A stack puts the most important button first.
  let rank: Double
  func makeBody(configuration: Configuration) -> some View {
    Button(role: configuration.role, action: configuration.trigger) {
      configuration.label.buttonWords()
    }.buttonStyle(base).layoutPriority(rank)
  }
}

extension PrimitiveButtonStyle where Self == OneLineButton<BorderedButtonStyle> {
  static var secondary: Self { Self(base: .bordered, rank: 2) }
}
extension PrimitiveButtonStyle where Self == OneLineButton<BorderlessButtonStyle> {
  static var quiet: Self { Self(base: .borderless, rank: 1) }
}

// The accent turns light in dark mode. iPhone and iPad still draw white text on it, which
// is hard to read. The page color contrasts with the accent in both. Mac picks its own.
#if os(iOS)
  struct PrimaryButton: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
      Styled(configuration: configuration)
    }

    private struct Styled: View {
      let configuration: Configuration
      @Environment(\.isEnabled) private var enabled

      var body: some View {
        Button(role: configuration.role, action: configuration.trigger) {
          Group {
            if enabled {
              configuration.label.foregroundStyle(Color.paper)
            } else {
              configuration.label
            }
          }.buttonWords()
        }.buttonStyle(.borderedProminent).layoutPriority(3)
      }
    }
  }

  extension PrimitiveButtonStyle where Self == PrimaryButton {
    static var primary: PrimaryButton { PrimaryButton() }
  }
#else
  extension PrimitiveButtonStyle where Self == OneLineButton<BorderedProminentButtonStyle> {
    static var primary: Self { Self(base: .borderedProminent, rank: 3) }
  }
#endif

// System menus ignore a custom button style. This one matches the buttons next to it.
struct MenuButton<Items: View>: View {
  let title: String
  var icon: String?
  let items: Items

  init(_ title: String, systemImage: String? = nil, @ViewBuilder items: () -> Items) {
    self.title = title
    icon = systemImage
    self.items = items()
  }

  var body: some View {
    Menu {
      items
    } label: {
      Group {
        if let icon { Label(title, systemImage: icon) } else { Text(title) }
      }.buttonWords()
    }.menuStyle(.button).buttonStyle(.bordered).layoutPriority(2)
  }
}

// MARK: Buttons together

// Buttons that belong together act as one group. They share a line when they all fit.
// Otherwise every line is full: one wide button, or two of equal width. No button is ever
// left over at the end of a line, and none is taller than its neighbor.
struct ButtonRow<Content: View>: View {
  // Where the buttons sit when they share a line. `edges` keeps the first at the start and
  // the rest at the end, as at the bottom of a sheet.
  enum Place { case leading, trailing, edges }
  var place: Place
  let content: Content

  init(_ place: Place = .leading, @ViewBuilder content: () -> Content) {
    self.place = place
    self.content = content()
  }

  var body: some View {
    ButtonRowLayout(place: place) { content }
      .environment(\.fillsButtons, true)
      // For buttons that keep the system's own style, such as Cancel.
      .modifier(OneLine())
  }

  private struct ButtonRowLayout: Layout {
    var place: Place
    var spacing: CGFloat = 10

    private func order(_ views: Subviews) -> [Int] {
      views.indices.sorted { (views[$0].priority, $1) > (views[$1].priority, $0) }
    }

    private func frames(_ room: CGFloat?, _ views: Subviews) -> (frames: [CGRect], size: CGSize) {
      let sizes = views.map { $0.sizeThatFits(.unspecified) }
      let widths = sizes.map { $0.width.rounded(.up) }
      let lines = ButtonLines.fit(widths, in: room ?? .infinity, spacing: spacing)
      var frames = Array(repeating: CGRect.zero, count: views.count)
      if lines.count < 2, ButtonLines.width(widths, spacing) <= room ?? .infinity {
        let height = sizes.map(\.height).max() ?? 0
        let natural = ButtonLines.width(widths, spacing)
        let full = place != .leading && room?.isFinite == true
        let extra = full ? max(0, (room ?? 0) - natural) : 0
        var x: CGFloat = place == .trailing || views.count == 1 ? extra : 0
        for (index, width) in widths.enumerated() {
          if place == .edges && index == 1 { x += extra }
          frames[index] = CGRect(x: x, y: 0, width: width, height: height)
          x += width + spacing
        }
        return (frames, CGSize(width: natural + extra, height: height))
      }
      let (room, order) = (room ?? 0, order(views))
      var y: CGFloat = 0
      for line in lines {
        let width = (room - spacing * CGFloat(line.count - 1)) / CGFloat(line.count)
        let line = line.map { order[$0] }
        let height = line.map { views[$0].sizeThatFits(.init(width: width, height: nil)).height }
          .max() ?? 0
        for (column, index) in line.enumerated() {
          frames[index] = CGRect(
            x: CGFloat(column) * (width + spacing), y: y, width: width, height: height)
        }
        y += height + spacing
      }
      return (frames, CGSize(width: room, height: max(0, y - spacing)))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
      frames(proposal.width, subviews).size
    }

    func placeSubviews(
      in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
      for (view, frame) in zip(subviews, frames(bounds.width, subviews).frames) {
        view.place(
          at: CGPoint(x: bounds.minX + frame.midX, y: bounds.minY + frame.midY), anchor: .center,
          proposal: ProposedViewSize(width: frame.width, height: nil))
      }
    }
  }
}

// Which buttons share a line, from the width each one needs. Kept apart from the drawing
// so ButtonChecks can test it.
enum ButtonLines {
  static func width(_ widths: [CGFloat], _ spacing: CGFloat) -> CGFloat {
    widths.reduce(0, +) + spacing * CGFloat(max(0, widths.count - 1))
  }

  static func fit(_ widths: [CGFloat], in room: CGFloat, spacing: CGFloat) -> [[Int]] {
    guard width(widths, spacing) > room else { return [Array(widths.indices)] }
    // An odd one out goes first, across the full width. The rest pair up below it.
    let first = widths.count % 2
    let half = (room - spacing) / 2
    guard widths.count > 2, widths.dropFirst(first).allSatisfy({ $0 <= half }) else {
      return widths.indices.map { [$0] }
    }
    return (first == 1 ? [[0]] : [])
      + stride(from: first, to: widths.count, by: 2).map { [$0, $0 + 1] }
  }
}

// MARK: One button beside words

// Words with one button beside them. The button keeps its line and the words wrap. When
// that would leave the words a narrow column, the button moves below them, full width.
struct SideAction<Words: View, Action: View>: View {
  @ScaledMetric private var least: CGFloat
  let words: Words
  let action: Action

  init(
    leaving least: CGFloat = 130, @ViewBuilder words: () -> Words, @ViewBuilder action: () -> Action
  ) {
    _least = ScaledMetric(wrappedValue: least)
    self.words = words()
    self.action = action()
  }

  var body: some View {
    SideLayout(least: least) {
      words.frame(maxWidth: .infinity, alignment: .leading)
      action.environment(\.fillsButtons, true)
    }
  }

  private struct SideLayout: Layout {
    let least: CGFloat
    var spacing: CGFloat = 12

    private func sizes(_ room: CGFloat?, _ views: Subviews) -> (beside: Bool, words: CGSize, action: CGSize) {
      let ideal = views[1].sizeThatFits(.unspecified)
      guard let room, room.isFinite else {
        return (true, views[0].sizeThatFits(.unspecified), ideal)
      }
      let left = room - spacing - ideal.width.rounded(.up)
      if left >= min(least, views[0].sizeThatFits(.unspecified).width) {
        let words = views[0].sizeThatFits(.init(width: left, height: nil))
        return (true, CGSize(width: left, height: words.height), ideal)
      }
      let full = ProposedViewSize(width: room, height: nil)
      return (false, views[0].sizeThatFits(full), views[1].sizeThatFits(full))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
      guard subviews.count == 2 else { return .zero }
      let (beside, words, action) = sizes(proposal.width, subviews)
      return beside
        ? CGSize(
          width: words.width + spacing + action.width, height: max(words.height, action.height))
        : CGSize(width: proposal.width ?? words.width, height: words.height + spacing + action.height)
    }

    func placeSubviews(
      in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
      guard subviews.count == 2 else { return }
      let (beside, words, action) = sizes(bounds.width, subviews)
      subviews[0].place(
        at: CGPoint(x: bounds.minX, y: beside ? bounds.midY : bounds.minY),
        anchor: beside ? .leading : .topLeading,
        proposal: .init(width: beside ? words.width : bounds.width, height: nil))
      subviews[1].place(
        at: CGPoint(x: beside ? bounds.maxX : bounds.midX, y: beside ? bounds.midY : bounds.maxY),
        anchor: beside ? .trailing : .bottom,
        proposal: .init(width: beside ? action.width.rounded(.up) : bounds.width, height: nil))
    }
  }
}

// A heading with one small action at its far end. When both don't fit, the action shows
// only its icon and keeps its name for VoiceOver. Give it a tooltip with .help.
struct HeadingRow<Heading: View, Action: View>: View {
  @Environment(\.dynamicTypeSize) private var type
  let heading: Heading
  let action: Action

  init(@ViewBuilder heading: () -> Heading, @ViewBuilder action: () -> Action) {
    self.heading = heading()
    self.action = action()
  }

  var body: some View {
    if type.isAccessibilitySize {
      VStack(alignment: .leading, spacing: 8) {
        heading
        action
      }
    } else {
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 0) {
          heading.fixedSize()
          Spacer(minLength: 12)
          action
        }
        HStack(spacing: 0) {
          heading
          Spacer(minLength: 12)
          action.labelStyle(.iconOnly)
        }
      }
    }
  }
}

// MARK: Names inside buttons

// A person, shop or card inside a button. A name too long for its line drops its last words
// instead of breaking or ending in dots. VoiceOver and the tooltip keep the full name.
struct ShortName: View {
  let name: String
  var before = ""

  init(_ name: String, before: String = "") {
    self.name = name
    self.before = before
  }

  // The name, then the same name with fewer and fewer words.
  static func choices(_ name: String) -> [String] {
    let words = name.split(separator: " ")
    guard words.count > 1 else { return [name] }
    return [name]
      + (1..<words.count).reversed().map { count in
        var kept = words.prefix(count)
        // Don't stop on a joining word or a mark.
        while kept.count > 1, let last = kept.last, last.count < 4, last.lowercased() == last {
          kept.removeLast()
        }
        return kept.joined(separator: " ")
      }
  }

  var body: some View {
    ViewThatFits(in: .horizontal) {
      ForEach(Array(Self.choices(name).enumerated()), id: \.offset) { choice in
        Text(before + choice.element).lineLimit(1)
      }
    }.accessibilityLabel(before + name).help(before + name)
  }
}
