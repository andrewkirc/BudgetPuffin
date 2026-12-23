// SPDX-License-Identifier: MPL-2.0
import CoreGraphics

/// Sizes a page from the room it has. It never asks which device this is, so a phone that
/// folds, Split View and iPad all follow the same rules.
struct PageLayout: Equatable {
  /// Tabs in place of the sidebar, with controls sized for a fingertip.
  let phone: Bool
  let rail: CGFloat
  let gutter: CGFloat
  /// What's left for the page itself.
  let width: CGFloat
  /// Phone-sized type and stacking, for a page or for each of two narrow columns.
  let compact: Bool
  let split: FoldSplit?

  init(width room: CGFloat, largeText: Bool = false, barsAtSide: Bool = false, fold: Fold? = nil) {
    // A tab bar at the side already uses that edge. A sidebar on the other would take the
    // room twice and move everything when the screen opens. A folding screen can report its
    // new width before its bars. A sidebar in between would start every page over.
    phone = room < (fold == nil ? 730 : 1050) || largeText || barsAtSide
    rail = phone ? 0 : (room < 1050 ? 82 : 224)
    gutter = phone ? 16 : (room < 1100 ? 22 : 34)
    width = room - rail - gutter * 2
    // Very large text needs a whole flat screen for one column. A bend still has to be avoided.
    split =
      largeText && fold?.bent != true
      ? nil : FoldSplit(from: rail + gutter, to: room - gutter, fold: fold)
    compact = split != nil || width < (phone ? 620 : 660) || largeText
  }

  /// Setup puts what a step is about beside what to do when the page is `roomy`, or when it's
  /// too short to stack them, such as a phone held sideways.
  static func setupBeside(width: CGFloat, height: CGFloat, roomy: CGFloat) -> Bool {
    width > roomy || (height < 460 && width > 560)
  }

  /// A chart that would cross the end of a short pane shrinks to fit it. One further down, or
  /// with too little room to read, keeps its usual height and scrolls.
  static func chart(_ usual: CGFloat, from top: CGFloat?, in pane: CGFloat?) -> CGFloat {
    guard let top, let pane else { return usual }
    let room = pane - top - 12
    return room < 110 ? usual : min(usual, room)
  }
}

/// Where the screen folds, in the space of the view that asked.
struct Fold: Equatable {
  let frame: CGRect
  /// Flat screens report the fold too, so a layout can be ready for it.
  let bent: Bool
  var upright: Bool { frame.height > frame.width }
}

/// Two columns that meet at an upright fold. They stay there when the screen lies flat, so
/// bending it only widens the gap.
struct FoldSplit: Equatable {
  let main: CGFloat
  let gap: CGFloat
  let side: CGFloat

  init?(from start: CGFloat, to end: CGFloat, fold: Fold?) {
    guard let fold, fold.upright else { return nil }
    gap = fold.bent ? fold.frame.width : 22
    main = fold.frame.midX - gap / 2 - start
    side = end - fold.frame.midX - gap / 2
    // Anything narrower than a small phone reads better as one column.
    guard min(main, side) >= 300 else { return nil }
  }
}

/// Two panes above and below a bent fold.
struct FoldPanes: Equatable {
  let top: CGFloat
  let gap: CGFloat
  let bottom: CGFloat

  /// The page runs from `start` to `end`, in the same space as the fold.
  init?(from start: CGFloat, to end: CGFloat, fold: Fold?) {
    guard let fold, fold.bent, !fold.upright else { return nil }
    top = fold.frame.minY - start
    gap = fold.frame.height
    // A pane needs room for a few rows. A keyboard can leave less than that.
    bottom = end - fold.frame.maxY
    guard min(top, bottom) >= 160 else { return nil }
  }
}
