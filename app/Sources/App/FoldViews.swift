// SPDX-License-Identifier: MPL-2.0
import SwiftUI

// The system says where a screen folds and which side it puts bars on. Both need the
// iOS 27.1 SDK to compile and iOS 27.1 to run. Without them, pages lay out as before.

extension GeometryProxy {
  // In this view's own space.
  var fold: Fold? {
    #if os(iOS) && compiler(>=6.4)
      if #available(iOS 27.1, *) {
        return reservedRegions(kind: .division, options: .includeInactive).first
          .map { Fold(frame: $0.frame, bent: $0.isActive) }
      }
    #endif
    return nil
  }

  // In the space of the whole window, for views that start further down.
  var windowFold: Fold? {
    let origin = frame(in: .global).origin
    return fold.map { Fold(frame: $0.frame.offsetBy(dx: origin.x, dy: origin.y), bent: $0.bent) }
  }
}

extension EnvironmentValues {
  var barsAtSide: Bool {
    #if os(iOS) && compiler(>=6.4)
      if #available(iOS 27.1, *) { return toolbarVerticalEdge != nil }
    #endif
    return false
  }
  @Entry var foldSplit: FoldSplit?
  @Entry var windowFold: Fold?
  @Entry var pagePart: PagePart?
  // How tall this half is while a page is in two, one above the other. Nil otherwise, and at
  // very large text sizes, where every half has to scroll anyway.
  @Entry var paneHeight: CGFloat?
  // Changes each time a page is sent to one of its rows.
  @Entry var pageJump: UUID?
  @Entry fileprivate var pagePlace: PagePlace?
}

// On a folding screen a page can show in two panes that meet at the fold, each with its own
// scrolling: the summary in one, the rest in the other. Mark every piece of a page with its
// part. An unmarked piece would show in both.
enum PagePart { case first, rest }

extension View {
  // Put several views in a stack first. This lays them out as one.
  // `below` is for controls that belong in the lower half when one half is above the other.
  func part(_ part: PagePart, below: Bool = false) -> some View {
    modifier(OnlyInPart(usual: part, below: below))
  }

  // A sheet as tall as the screen would cross a fold bent across it. Half that height fits
  // below, and a keyboard moves it above. The background also shows beside a keyboard.
  func foldSheet(_ heights: Set<PresentationDetent> = [.large]) -> some View {
    modifier(FoldSheet(heights: heights))
  }

  // For a field in the second part. A fold makes a new one in the other pane, so carry on
  // typing there.
  func keepsTyping(_ typing: FocusState<Bool>.Binding) -> some View {
    modifier(KeepsTyping(typing: typing))
  }

  // Shown only while a page is in two panes, or only while it isn't.
  func whenApart(_ apart: Bool) -> some View { modifier(WhenApart(apart: apart)) }

  // Shown only while one half is above the other, or only while it isn't.
  func whenStacked(_ stacked: Bool) -> some View { modifier(WhenStacked(stacked: stacked)) }

  // A chart's usual height. In a half that's shorter, it takes what's left there, so its lowest
  // point shows without scrolling.
  func chartHeight(_ usual: CGFloat) -> some View { modifier(ChartHeight(usual: usual)) }
}

private struct OnlyInPart: ViewModifier {
  let usual: PagePart
  let below: Bool
  @Environment(\.pagePart) private var shown
  @Environment(\.paneHeight) private var pane
  @Environment(\.pagePlace) private var place
  @State private var id = UUID()
  private var part: PagePart { below && pane != nil ? .rest : usual }
  func body(content: Content) -> some View {
    if shown == nil || shown == part {
      content.onGeometryChange(for: CGFloat.self) {
        $0.frame(in: .named(PagePlace.space)).minY
      } action: {
        // One page in one piece also says where its second part begins.
        if shown == nil && part == .rest { place?.rest[id] = $0 }
      }.onDisappear { place?.rest[id] = nil }
    }
  }
}

private struct KeepsTyping: ViewModifier {
  let typing: FocusState<Bool>.Binding
  @Environment(\.pagePart) private var part
  @Environment(\.pagePlace) private var place
  func body(content: Content) -> some View {
    content.focused(typing)
      .onChange(of: typing.wrappedValue) { _, on in
        // After a fold, this also hears that the field in the old pane stopped. That field's
        // note is for this one to read, so leave it.
        if on {
          place?.typing = .init(part: part)
        } else if place?.typing?.part == part {
          place?.typing = nil
        }
      }
      .onAppear {
        guard let was = place?.typing, was.part != part else { return }
        DispatchQueue.main.async { typing.wrappedValue = true }
      }
  }
}

private struct FoldSheet: ViewModifier {
  let heights: Set<PresentationDetent>
  @Environment(\.windowFold) private var fold
  func body(content: Content) -> some View {
    #if os(iOS)
      let across = fold.map { $0.bent && !$0.upright } ?? false
      content.presentationDetents(across ? heights.union([.medium]) : heights)
        .presentationBackground(Color.paper)
    #else
      content.presentationBackground(Color.paper)
    #endif
  }
}

private struct WhenApart: ViewModifier {
  let apart: Bool
  @Environment(\.pagePart) private var shown
  func body(content: Content) -> some View {
    if (shown != nil) == apart { content }
  }
}

private struct WhenStacked: ViewModifier {
  let stacked: Bool
  @Environment(\.paneHeight) private var pane
  func body(content: Content) -> some View {
    if (pane != nil) == stacked { content }
  }
}

private struct ChartHeight: ViewModifier {
  let usual: CGFloat
  @Environment(\.paneHeight) private var pane
  // Where the chart starts on its page.
  @State private var top: CGFloat?
  func body(content: Content) -> some View {
    content.frame(height: PageLayout.chart(usual, from: top, in: pane))
      .onGeometryChange(for: CGFloat.self) {
        $0.frame(in: .named(PagePlace.space)).minY
      } action: { new in
        // The new height can move the chart by a fraction of a pixel. Following that would
        // never end.
        if abs(new - (top ?? -.infinity)) > 1 { top = new }
      }
  }
}

// Figures above a chart. Half of a bent screen is wide but short, so there they sit beside it.
struct ChartStack<Figures: View, Picture: View>: View {
  @ViewBuilder let figures: () -> Figures
  @ViewBuilder let chart: () -> Picture
  @Environment(\.paneHeight) private var pane
  @Environment(\.compactCanvas) private var compact

  var body: some View {
    let layout =
      pane == nil
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
      : AnyLayout(HStackLayout(alignment: .top, spacing: 24))
    layout {
      VStack(alignment: .leading, spacing: 16, content: figures)
        .frame(width: pane == nil ? nil : 264, alignment: .leading)
      // Without a chart, nothing is left here to space.
      Group(subviews: chart()) { parts in
        if !parts.isEmpty { VStack(alignment: .leading, spacing: 16) { parts } }
      }
    }.environment(\.compactCanvas, compact || pane != nil)
  }
}

// Two columns when `aside` gives the second a width. Otherwise they stack. The same views
// stay on screen either way, so nothing open in them closes.
struct PageColumns<Main: View, Aside: View>: View {
  var aside: CGFloat?
  var spacing: CGFloat?
  var first = PagePart.first
  // Both columns end together, so a card can fill the shorter one.
  var level = false
  @ViewBuilder let main: () -> Main
  @ViewBuilder let side: () -> Aside
  @Environment(\.compactCanvas) private var compact

  var body: some View {
    let spacing = spacing ?? (compact ? 16 : 22)
    let level = level && aside != nil
    let layout =
      aside == nil
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: spacing))
      : AnyLayout(HStackLayout(alignment: .top, spacing: 22))
    layout {
      // Each column takes the height it needs. Offered the other's, it can cut off a line.
      // VoiceOver reads one column to its end before the other.
      VStack(alignment: .leading, spacing: spacing) { main() }
        .fixedSize(horizontal: false, vertical: !level)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain).part(first)
      VStack(alignment: .leading, spacing: spacing) { side() }
        .fixedSize(horizontal: false, vertical: !level)
        .frame(maxWidth: aside ?? .infinity, alignment: .leading)
        .accessibilityElement(children: .contain).part(.rest)
    }.fixedSize(horizontal: false, vertical: level)
  }
}

// One scrolling page, or two panes that keep clear of the fold: side by side on a wide
// screen, one above the other when a tall one is bent.
struct FoldStack<Page: View>: View {
  let gutter: CGFloat
  // A short page with a line length of its own sits in the middle of the room it has.
  var column: CGFloat?
  var centered = true
  // Which of its views the page shows, if it has several. Another one starts at its top.
  var view = 0
  // Holds a long list of rows.
  var long = false
  // For a list that names its rows: whether it still has this one.
  var holds: (String) -> Bool = { _ in false }
  // Built once and shown in both panes, so its figures aren't worked out twice.
  @ViewBuilder let page: Page
  @Environment(\.foldSplit) private var split
  @Environment(\.windowFold) private var fold
  @Environment(\.dynamicTypeSize) private var type
  @State private var place = PagePlace()
  @State private var span: ClosedRange<CGFloat> = 0...0
  // Where the page would end without a keyboard.
  @State private var end: CGFloat = 0
  @FocusState private var typing: Bool

  var body: some View {
    // Leave the keyboard out of this. Joining the panes for it would close the field.
    let panes = FoldPanes(from: span.lowerBound, to: end, fold: fold)
    // The keyboard covers most of the lower pane, so while you type there it moves above.
    let raised = typing && panes != nil && span.upperBound < end - 100
    let apart = split != nil || panes != nil
    let large = type.isAccessibilitySize
    let layout =
      split == nil ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
    layout {
      // Panes side by side have the fold between them in place of a margin.
      scroll(trailing: split == nil ? gutter : 0).environment(\.pagePart, apart ? .first : nil)
        .environment(\.paneHeight, large ? nil : panes?.top)
        .frame(width: split.map { gutter + $0.main }, height: raised ? 0 : panes?.top)
        .opacity(raised ? 0 : 1)
      if apart {
        Color.clear.frame(width: split?.gap, height: raised ? 0 : panes?.gap)
        scroll(leading: split == nil ? gutter : 0).environment(\.pagePart, .rest)
          .environment(\.paneHeight, large ? nil : panes?.bottom)
          .focused($typing).frame(height: raised ? panes?.top : nil)
      }
    }
    .frame(maxHeight: .infinity, alignment: .top)
    .environment(\.pagePlace, place)
    .onGeometryChange(for: ClosedRange<CGFloat>.self) {
      let frame = $0.frame(in: .global)
      return frame.minY...max(frame.minY, frame.maxY)
    } action: { span = $0 }
    .background {
      Color.clear.onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { end = $0 }
        .ignoresSafeArea(.keyboard)
    }
  }

  private func scroll(leading: CGFloat? = nil, trailing: CGFloat? = nil) -> some View {
    ScrollView {
      page.frame(maxWidth: column, alignment: .leading)
        .padding(.leading, leading ?? gutter).padding(.trailing, trailing ?? gutter)
        .padding(.top, column == nil ? 8 : gutter).padding(.bottom, column == nil ? 32 : gutter)
        .frame(maxWidth: .infinity, alignment: column == nil ? .leading : .center)
        .coordinateSpace(.named(PagePlace.space))
    }.scrollDismissesKeyboard(.interactively)
      .defaultScrollAnchor(column != nil && centered ? .center : .top, for: .alignment)
      .modifier(KeepsPlace(place: place, view: view, long: long, holds: holds))
  }
}

// A step of setup: what it's about, then what to do. Each gets its own half of a folding
// screen. They sit side by side where there's no height to stack them, and one above the
// other everywhere else.
struct SetupPage<About: View, Steps: View>: View {
  var gutter: CGFloat = 22
  var spacing: CGFloat = 18
  // Side by side from this width, however tall the page is.
  var wide = CGFloat.infinity
  var centered = true
  var typing = false
  @ViewBuilder let about: (SetupRoom) -> About
  @ViewBuilder let steps: () -> Steps
  @Environment(\.dynamicTypeSize) private var type
  // Without a keyboard, so opening one doesn't move everything.
  @State private var height = CGFloat.infinity

  var body: some View {
    GeometryReader { geo in
      let room = geo.size.width
      let split = FoldSplit(from: gutter, to: room - gutter, fold: geo.fold)
      let beside =
        split == nil && type <= .xxLarge
        && PageLayout.setupBeside(width: room, height: height, roomy: wide)
      let layout =
        beside
        ? AnyLayout(HStackLayout(alignment: centered ? .center : .top, spacing: room > wide ? 44 : 28))
        : AnyLayout(VStackLayout(spacing: spacing))
      ScrollViewReader { proxy in
        FoldStack(gutter: gutter, column: beside ? 870 : 440, centered: centered || split == nil) {
          layout {
            VStack(alignment: .leading, spacing: 18) {
              about(
                SetupRoom(
                  roomy: room > wide || split != nil,
                  tight: typing && !beside && split == nil && geo.size.height < 560))
            }
            // Buttons need the width more than the picture does.
            .frame(maxWidth: beside && room <= wide ? room * 0.4 : .infinity, alignment: .leading)
            .part(.first)
            VStack(alignment: .leading, spacing: 18, content: steps)
              .frame(maxWidth: .infinity, alignment: .leading).part(.rest)
          }
        }.environment(\.scroller, proxy)
      }
      .environment(\.foldSplit, split).environment(\.windowFold, geo.windowFold)
    }
    .background {
      Color.clear.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .ignoresSafeArea(.keyboard)
    }
  }
}

struct SetupRoom {
  let roomy: Bool
  // The picture would push the field you're typing in off the screen.
  let tight: Bool
}

// How far down each part of a page you were, so opening, closing or turning a phone brings
// you back however often it happens. These are notes, not view state. Scrolling from inside
// a layout pass could go round forever, since a lazy list guesses its length again each time.
private final class PagePlace {
  static let space = "page"
  // Where the second part starts while the page is in one piece, by view.
  var rest: [UUID: CGFloat] = [:]
  private var kept: [PagePart: (points: CGFloat, share: CGFloat)] = [:]
  // The part you scrolled last.
  var latest = PagePart.first
  // The list row at the top, for a list that names its rows and that you're well into. Its
  // guessed length can put a distance from the start months away from where you were.
  private(set) var row: String?
  // The part someone is typing in.
  var typing: Typing?
  struct Typing { let part: PagePart? }

  // Another view took this one's place, so nothing noted about it holds now.
  func startOver() {
    kept = [:]
    latest = .first
    row = nil
    typing = nil
  }

  func note(_ offset: CGFloat, of length: CGFloat, in part: PagePart?, row: String?) {
    guard length > 0 else { return }
    func keep(_ part: PagePart, _ points: CGFloat, of length: CGFloat) {
      kept[part] = (points, length > 0 ? points / length : 0)
    }
    if let part {
      latest = part
      keep(part, offset, of: length)
      if part == .rest { self.row = row }
    } else {
      let start = rest.values.min() ?? length
      latest = offset < start ? .first : .rest
      self.row = latest == .rest ? row : nil
      // Past the summary, a pane of its own shows it from the top.
      keep(.first, latest == .first ? offset : 0, of: start)
      keep(.rest, max(0, offset - start), of: length - start)
    }
  }

  // Text takes more or fewer lines at another width, so go as far down as before. A lazy list
  // only guesses how long it is, and guesses again in a new pane. There, count from its start.
  func offset(in part: PagePart?, of length: CGFloat, long: Bool) -> CGFloat {
    func place(_ part: PagePart, _ length: CGFloat) -> CGFloat {
      kept[part].map { long ? $0.points : $0.share * length } ?? 0
    }
    if let part { return place(part, length) }
    let start = rest.values.min() ?? length
    return latest == .first ? min(place(.first, start), start) : start + place(.rest, length - start)
  }
}

private struct KeepsPlace: ViewModifier {
  private struct Room: Equatable {
    let offset: CGFloat
    let length: CGFloat
    let size: CGSize
    let inset: CGFloat
  }
  private final class Notes {
    var room: Room?
    var settling: Task<Void, Never>?
    var scrolling = false
    // The list row at the top.
    var row: String?
  }
  let place: PagePlace
  let view: Int
  let long: Bool
  let holds: (String) -> Bool
  @Environment(\.pagePart) private var part
  @Environment(\.pageJump) private var jump
  @Environment(\.scroller) private var scroller
  @State private var position = ScrollPosition()
  @State private var notes = Notes()

  @ViewBuilder func body(content: Content) -> some View {
    #if os(iOS)
      keeping(content)
    #else
      // A Mac window keeps its own place as it's resized.
      content
    #endif
  }

  private func keeping(_ content: Content) -> some View {
    content.scrollPosition($position)
      .onScrollGeometryChange(for: Room.self) {
        Room(
          offset: max(0, $0.contentOffset.y + $0.contentInsets.top), length: $0.contentSize.height,
          size: $0.containerSize, inset: $0.contentInsets.bottom)
      } action: { old, new in
        notes.room = new
        if old.size.width != new.size.width {
          settle()
        } else if notes.settling == nil && notes.scrolling && old.offset != new.offset {
          // Only a scroll moves your place. A phone that's folding shifts the page by itself.
          note(new)
        }
      }
      .onScrollTargetVisibilityChange(idType: String.self) { rows in
        notes.row = rows.first
        if notes.settling == nil, notes.scrolling, let room = notes.room { note(room) }
      }
      .onScrollPhaseChange { _, phase in
        notes.scrolling = phase != .idle
        if phase == .interacting {
          notes.settling?.cancel()
          notes.settling = nil
        }
      }
      .onChange(of: part, initial: true) { old, new in if old != new || new == .rest { settle() } }
      .onChange(of: view) {
        place.startOver()
        // In one piece, you're still at the choice of view near the top.
        if part == nil { follow(from: nil) } else if part == .rest { position.scrollTo(edge: .top) }
      }
      .onChange(of: jump) { follow(from: notes.room?.offset) }
  }

  private func note(_ room: Room) {
    let list = part == nil ? place.rest.values.min() ?? 0 : 0
    place.note(
      room.offset, of: room.length, in: part,
      row: long && room.offset > list + room.size.height ? notes.row : nil)
  }

  // Sent to a row. Where that ends up is your place now, not the one you had.
  private func follow(from start: CGFloat?) {
    notes.settling?.cancel()
    notes.settling = Task { @MainActor in
      try? await Task.sleep(for: .seconds(0.4))
      guard !Task.isCancelled else { return }
      notes.settling = nil
      if let room = notes.room, room.offset != start {
        note(room)
      }
    }
  }

  // The new layout takes a moment to arrive, so look more than once.
  private func settle() {
    notes.settling?.cancel()
    notes.settling = Task { @MainActor in
      for wait in [0.02, 0.2, 0.4] {
        try? await Task.sleep(for: .seconds(wait))
        guard !Task.isCancelled else { return }
        // A shorter list may have lost the row. Then go as far down as before.
        if long, part == .rest || part == nil && place.latest == .rest, let row = place.row, holds(row) {
          scroller?.scrollTo(row, anchor: .top)
          continue
        }
        guard let room = notes.room else { continue }
        let most = max(0, room.length + room.inset - room.size.height)
        let offset = min(most, place.offset(in: part, of: room.length, long: long))
        if abs(offset - room.offset) > 1 { position.scrollTo(y: offset) }
      }
      try? await Task.sleep(for: .seconds(0.1))
      if !Task.isCancelled { notes.settling = nil }
    }
  }
}
