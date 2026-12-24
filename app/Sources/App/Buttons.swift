// SPDX-License-Identifier: MPL-2.0
import SwiftUI

// A button's words stay on one line. When space is short the buttons move, never the words.
//
//   .primary, .secondary, .quiet   how a button looks, with one-line words built in
//   ButtonRow      actions that belong together
//   ButtonColumn   small actions one above the other
//   ToolRow        small tools of equal weight (Kit.swift)
//   SideAction     words with one button beside them
//   HeadingRow     a heading with a small action at its far end
//   MenuButton     a menu that sits with other buttons
//   NamePicker     a menu that chooses between names
//   ShortName      a name inside a button

// MARK: One line of words

extension EnvironmentValues {
  // Set by the layouts below, so their buttons fill the width they're given.
  @Entry fileprivate var fillsButtons = false
  // Set by ToolRow. An icon goes only when its own button would be wider than the page.
  @Entry var yieldsIcons = false
}

private struct OneLine: ViewModifier {
  @Environment(\.dynamicTypeSize) private var type
  // The largest text shrinks to fit a full-width button, but never below the usual 17 points.
  // These are the sizes of callout text, the smallest a button uses.
  private var least: CGFloat {
    switch type {
    case .accessibility1: 17 / 26
    case .accessibility2: 17 / 32
    case .accessibility3: 17 / 38
    case .accessibility4: 17 / 44
    case .accessibility5: 17 / 51
    default: 0.9
    }
  }
  func body(content: Content) -> some View {
    content.lineLimit(1).minimumScaleFactor(least).allowsTightening(type.isAccessibilitySize)
      .multilineTextAlignment(.center)
  }
}

private struct RowWords: ViewModifier {
  private struct Beside: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
      HStack(spacing: 10) {
        // The words need the room more than their icon does.
        configuration.icon.font(.body).dynamicTypeSize(...DynamicTypeSize.accessibility1)
        configuration.title
      }
    }
  }
  @Environment(\.dynamicTypeSize) private var type
  @ViewBuilder func body(content: Content) -> some View {
    if type.isAccessibilitySize { content.labelStyle(Beside()).oneLine() } else { content.oneLine() }
  }
}

private struct ButtonWords: ViewModifier {
  @Environment(\.fillsButtons) private var fills
  @Environment(\.yieldsIcons) private var yields
  @Environment(\.controlSize) private var size
  @Environment(\.dynamicTypeSize) private var type
  // The system's own padding brings this to 44 points. Larger buttons are already there.
  private var least: CGFloat? {
    #if os(iOS)
      size == .regular ? 32 : nil
    #else
      nil
    #endif
  }
  func body(content: Content) -> some View {
    if fills {
      content.iconYields().oneLine().levelIcon().frame(maxWidth: .infinity, minHeight: least)
    } else if yields || type.isAccessibilitySize {
      content.iconYields().oneLine().levelIcon().frame(minHeight: least)
    } else {
      content.oneLine().levelIcon()
    }
  }
}

// A button is as tall as what's inside, and each icon has a height of its own. This gives an
// icon the height of one line of words, so neighbors match. The second view is that line.
private struct OneLineTall: Layout {
  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    var size = subviews[0].sizeThatFits(proposal)
    let line = subviews[1].sizeThatFits(.unspecified).height
    if abs(size.height - line) <= line / 4 { size.height = line }
    return size
  }
  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    for view in subviews {
      view.place(
        at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center,
        proposal: ProposedViewSize(width: bounds.width, height: nil))
    }
  }
}

extension View {
  fileprivate func levelIcon() -> some View {
    OneLineTall {
      self
      #if os(macOS)
        Text(" ").font(.body).hidden()
      #else
        Text(" ").hidden()
      #endif
    }
  }
}

extension View {
  // For a button with the system's own style, or a few of them.
  func oneLine() -> some View { modifier(OneLine()) }
  // An icon beside words gives up its room before the words do.
  func iconYields() -> some View {
    ViewThatFits(in: .horizontal) {
      self
      labelStyle(.titleOnly)
    }
  }
  // For a row with an icon. In a form, the system wraps the largest text around the icon, so
  // words kept on one line would cover it.
  func rowWords() -> some View { modifier(RowWords()) }
  // For the system's own picker in a form. It breaks or cuts a choice that's too long for its
  // line, and only stops growing when told to.
  func wholeChoice() -> some View { dynamicTypeSize(...DynamicTypeSize.accessibility1) }
  // For the label of a button or menu that can't use the styles below.
  func buttonWords() -> some View { modifier(ButtonWords()) }
  // For one button, or a few, across the whole width.
  func fullWidth() -> some View { environment(\.fillsButtons, true) }
}

#if os(iOS)
  // At least 44 points each way, around the middle of what's drawn.
  private struct Fingertip: Shape {
    static let size: CGFloat = 44
    // How far touches reach past each edge of something this long.
    static func reach(_ length: CGFloat) -> CGFloat { max(0, (size - length) / 2) }
    func path(in rect: CGRect) -> Path {
      Path(rect.insetBy(dx: -Self.reach(rect.width), dy: -Self.reach(rect.height)))
    }
  }
#endif

extension View {
  // A button smaller than a fingertip takes touches a little past its edges. Nothing moves or
  // looks different. It has to go on the button. Inside its label, or on a menu, it does
  // nothing. A menu needs a taller label instead.
  func roomToTap() -> some View {
    #if os(iOS)
      contentShape(Fingertip())
    #else
      self
    #endif
  }
}

// A system style with one-line words. The button gets its room before any text beside it.
struct OneLineButton<Base: PrimitiveButtonStyle>: PrimitiveButtonStyle {
  let base: Base
  // A stack puts the most important button first.
  let rank: Double
  func makeBody(configuration: Configuration) -> some View {
    Button(role: configuration.role, action: configuration.trigger) {
      configuration.label.buttonWords()
    }.buttonStyle(base).roomToTap().layoutPriority(rank)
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
        }.buttonStyle(.borderedProminent).roomToTap().layoutPriority(3)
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
  @Environment(\.fillsButtons) private var fills

  init(_ title: String, systemImage: String? = nil, @ViewBuilder items: () -> Items) {
    self.title = title
    icon = systemImage
    self.items = items()
  }

  var body: some View {
    Menu {
      items
    } label: {
      // The Mac draws the icon right against the words.
      #if os(iOS)
        Group {
          if let icon { Label(title, systemImage: icon) } else { Text(title) }
        }.buttonWords()
      #else
        Text(title).buttonWords()
      #endif
    }.menuStyle(.button).buttonStyle(.bordered).modifier(Stretch(on: fills)).layoutPriority(2)
  }

  // A Mac menu ignores the width of its label.
  private struct Stretch: ViewModifier {
    let on: Bool
    func body(content: Self.Content) -> some View {
      #if os(macOS)
        if #available(macOS 26, *), on { content.buttonSizing(.flexible) } else { content }
      #else
        content
      #endif
    }
  }
}

// Chooses between names, such as people, cards or accounts. The system's own picker breaks a
// long name onto more lines. `shows` is the chosen name, without its amount or date.
// `labelsHidden()` leaves the title to the LabeledContent around it, or VoiceOver says it
// twice. Anywhere else, hide it on Mac only. iPhone never shows it.
struct NamePicker<Value: Hashable, Choices: View>: View {
  let title: String
  @Binding var selection: Value
  let shows: String
  let choices: Choices
  @Environment(\.labelsVisibility) private var labels
  @Environment(\.dynamicTypeSize) private var type

  init(
    _ title: String, selection: Binding<Value>, shows: String, @ViewBuilder choices: () -> Choices
  ) {
    self.title = title
    _selection = selection
    self.shows = shows
    self.choices = choices()
  }

  var body: some View {
    let picker = Picker(title, selection: $selection) { choices }
    #if os(macOS)
      picker.pickerStyle(.menu)
    #else
      let menu = Menu {
        picker.pickerStyle(.inline).labelsHidden()
      } label: {
        SpareRoom {
          HStack(spacing: 5) {
            ShortName(shows)
            Image(systemName: "chevron.up.chevron.down").font(.footnote).accessibilityHidden(true)
          }
        }.frame(minWidth: 44, minHeight: 44, alignment: .trailing).contentShape(Rectangle())
      }
      // Tall enough for a fingertip, without pushing the rows around it apart.
      .padding(.vertical, type.isAccessibilitySize ? 0 : -5)
      if labels == .hidden {
        menu
      } else {
        menu.accessibilityLabel(title).accessibilityValue(shows)
      }
    #endif
  }
}

#if os(iOS)
  // A menu gives its label a hair less than the width it asked for. A name that fit exactly
  // would lose a word, so ask for a little more.
  private struct SpareRoom: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
      let size = subviews[0].sizeThatFits(proposal)
      return CGSize(width: size.width.rounded(.up) + 1, height: size.height)
    }

    func placeSubviews(
      in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
      subviews[0].place(
        at: CGPoint(x: bounds.maxX, y: bounds.midY), anchor: .trailing,
        proposal: ProposedViewSize(bounds.size))
    }
  }
#endif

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
    ViewThatFits(in: .horizontal) {
      ButtonLines(shape: .together, place: place) { content }
      ButtonLines(shape: .pairs) { content }
      // Icons go before the words do, and from every button at once.
      ButtonLines(shape: .pairs) { content }.labelStyle(.titleOnly)
      ButtonLines(shape: .stack) { content }
    }
    .fullWidth()
    // For buttons that keep the system's own style, such as Cancel.
    .oneLine()
  }

  private struct ButtonLines: Layout {
    let shape: ButtonShape
    var place = Place.leading
    private let spacing: CGFloat = 10

    // Asked without a width, a group answers with the width it needs to look right.
    private func frames(_ room: CGFloat?, _ views: Subviews) -> (frames: [CGRect], size: CGSize) {
      // A stack puts the most important button first.
      let order = views.indices.sorted {
        shape == .together
          ? $0 < $1 : (views[$0].priority, $1) > (views[$1].priority, $0)
      }
      let ideal = order.map { views[$0].sizeThatFits(.unspecified) }
      let widths = ideal.map { $0.width.rounded(.up) }
      let needed = shape.width(for: widths, spacing: spacing)
      var frames = Array(repeating: CGRect.zero, count: views.count)
      if shape == .together {
        let height = ideal.map(\.height).max() ?? 0
        let spare = place == .leading ? 0 : max(0, (room ?? 0) - needed)
        guard spare.isFinite else { return (frames, CGSize(width: needed, height: height)) }
        var x = place == .trailing || views.count == 1 ? spare : 0
        for index in views.indices {
          if place == .edges && index == 1 { x += spare }
          frames[index] = CGRect(x: x, y: 0, width: widths[index], height: height)
          x += widths[index] + spacing
        }
        return (frames, CGSize(width: needed + spare, height: height))
      }
      let full = room.map { $0.isFinite ? $0 : needed } ?? needed
      var y: CGFloat = 0
      var above: CGFloat?
      for line in shape.lines(views.count) {
        let width = (full - spacing * CGFloat(line.count - 1)) / CGFloat(line.count)
        let line = line.map { order[$0] }
        let height = line.map { views[$0].sizeThatFits(.init(width: width, height: nil)).height }
          .max() ?? 0
        if let above { y += gap(above, height) }
        above = height
        for (column, index) in line.enumerated() {
          frames[index] = CGRect(
            x: CGFloat(column) * (width + spacing), y: y, width: width, height: height)
        }
        y += height
      }
      return (frames, CGSize(width: full, height: y))
    }

    // Buttons with no background can be shorter than the area they take touches in. Two lines
    // of those sit further apart, so the areas never overlap.
    private func gap(_ above: CGFloat, _ below: CGFloat) -> CGFloat {
      #if os(iOS)
        max(spacing, Fingertip.reach(above) + Fingertip.reach(below))
      #else
        spacing
      #endif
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
          proposal: shape == .together
            ? .unspecified : ProposedViewSize(width: frame.width, height: nil))
      }
    }
  }
}

// Small buttons one above the other. Each takes up the height its touches need, so the areas
// meet and never overlap.
struct ButtonColumn<Content: View>: View {
  var alignment = HorizontalAlignment.leading
  @ViewBuilder let content: Content

  var body: some View {
    Group {
      #if os(iOS)
        VStack(alignment: alignment, spacing: 0) {
          Group { content }.frame(minHeight: Fingertip.size)
        }
      #else
        VStack(alignment: alignment, spacing: 10) { content }
      #endif
    }.labelStyle(LinedLabel())
  }
}

// Icons differ in width. Giving them all the same room lines up the words after them.
struct LinedLabel: LabelStyle {
  @ScaledMetric private var room: CGFloat

  init(room: CGFloat = 22) {
    #if os(iOS)
      _room = ScaledMetric(wrappedValue: room)
    #else
      _room = ScaledMetric(wrappedValue: room - 4)
    #endif
  }

  func makeBody(configuration: Configuration) -> some View {
    HStack(spacing: 8) {
      configuration.icon.frame(minWidth: room)
      configuration.title
    }
  }
}

// How a group of buttons is arranged, and the width that takes. Kept apart from the drawing
// so ButtonChecks can test it.
enum ButtonShape: CaseIterable {
  case together, pairs, stack

  // Which buttons share each line. An odd one out goes first, across the full width.
  func lines(_ count: Int) -> [[Int]] {
    let all = Array(0..<count)
    switch self {
    case .together: return [all]
    case .stack: return all.map { [$0] }
    case .pairs:
      let first = count % 2
      return (first == 1 ? [[0]] : [])
        + stride(from: first, to: count, by: 2).map { [$0, $0 + 1] }
    }
  }

  func width(for widths: [CGFloat], spacing: CGFloat) -> CGFloat {
    switch self {
    case .together: return widths.reduce(0, +) + spacing * CGFloat(max(0, widths.count - 1))
    case .stack: return widths.max() ?? 0
    case .pairs:
      // Two buttons that don't fit side by side are better off stacked.
      guard widths.count > 2 else { return .infinity }
      return lines(widths.count).map { line in
        (line.map { widths[$0] }.max() ?? 0) * CGFloat(line.count)
          + spacing * CGFloat(line.count - 1)
      }.max() ?? 0
    }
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
      action.fullWidth()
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
