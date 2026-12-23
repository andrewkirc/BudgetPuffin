// SPDX-License-Identifier: MPL-2.0
import CoreGraphics

// Page sizes for phones, folding phones, iPad and Mac, worked out without a screen.
@main struct LayoutChecks {
  // Where iPhone Duo reports its fold, in points inside the safe area.
  static func upright(_ bent: Bool, x: CGFloat = 455.5) -> Fold {
    Fold(frame: CGRect(x: x, y: 0, width: 40, height: 669), bent: bent)
  }
  static func across(_ bent: Bool) -> Fold {
    Fold(frame: CGRect(x: 0, y: 373.5, width: 669, height: 40), bent: bent)
  }

  static func main() {
    usual()
    open()
    tall()
    shared()
    panes()
    sideways()
    charts()
    print("Page sizes, columns at a fold, panes around it and charts in them passed")
  }

  // Nothing changes for screens that don't fold.
  static func usual() {
    let phone = PageLayout(width: 393)
    precondition(phone.phone && phone.rail == 0 && phone.width == 361 && phone.compact)
    precondition(phone.split == nil)
    let mini = PageLayout(width: 744)
    precondition(!mini.phone && mini.rail == 82 && mini.width == 618 && mini.compact)
    let pad = PageLayout(width: 834)
    precondition(!pad.phone && pad.width == 708 && !pad.compact)
    let wide = PageLayout(width: 1310)
    precondition(wide.rail == 224 && wide.gutter == 34 && wide.width == 1018 && !wide.compact)
    let large = PageLayout(width: 1310, largeText: true)
    precondition(large.phone && large.compact && large.rail == 0)
  }

  // Open and wide, the tab bar stays at the side and two columns meet at the fold.
  static func open() {
    let flat = PageLayout(width: 867, barsAtSide: true, fold: upright(false))
    precondition(flat.phone && flat.rail == 0 && flat.width == 835 && flat.compact)
    let split = flat.split!
    precondition(split.gap == 22 && split.main + split.gap + split.side == flat.width)
    // Bending it widens the gap to the fold and moves each column by the same little bit.
    let bent = PageLayout(width: 867, barsAtSide: true, fold: upright(true)).split!
    precondition(bent.gap == 40 && split.main - bent.main == 9 && split.side - bent.side == 9)
    precondition(16 + bent.main == 455.5 && 867 - 16 - bent.side == 495.5)
    // Turned the other way, the narrower half comes first.
    let turned = PageLayout(width: 867, barsAtSide: true, fold: upright(true, x: 371.5)).split!
    precondition(turned.main < turned.side && turned.main >= 300)
    // Partway through a turn or an unfold, the bars or the fold can still be the old ones.
    // The page keeps its tabs, so a search or a half-filled form isn't lost.
    precondition(PageLayout(width: 867, fold: upright(false)) == flat)
    precondition(PageLayout(width: 951, fold: across(true)).phone)
    // Very large text gets one wide column, and two only where the screen is bent.
    let large = PageLayout(width: 867, largeText: true, barsAtSide: true, fold: upright(false))
    precondition(large.split == nil && large.compact && large.width == flat.width)
    let largeBent = PageLayout(width: 867, largeText: true, barsAtSide: true, fold: upright(true))
    precondition(largeBent.split == bent)
  }

  // Open and tall, there's room for the roomier type, still with tabs.
  static func tall() {
    let page = PageLayout(width: 669, fold: across(false))
    precondition(page.phone && page.width == 637 && !page.compact && page.split == nil)
    // A fold across the page never makes columns, bent or not.
    precondition(PageLayout(width: 669, fold: across(true)).split == nil)
    let shut = PageLayout(width: 382, barsAtSide: true)
    precondition(shut.phone && shut.compact && shut.split == nil)
  }

  // Beside another app the fold is at the window's edge, so the page is a single column.
  static func shared() {
    for x in [CGFloat(-20), 371.5] {
      let half = PageLayout(width: 391, barsAtSide: true, fold: upright(true, x: x))
      precondition(half.phone && half.compact && half.split == nil)
    }
    precondition(PageLayout(width: 580, fold: upright(true, x: 270)).split == nil)
  }

  static func panes() {
    // The page starts under its title and ends at the tab bar.
    let bent = FoldPanes(from: 60, to: 786, fold: across(true))!
    precondition(bent.top == 313.5 && bent.gap == 40)
    precondition(FoldPanes(from: 60, to: 786, fold: across(false)) == nil)
    precondition(FoldPanes(from: 60, to: 786, fold: upright(true)) == nil)
    precondition(FoldPanes(from: 60, to: 786, fold: nil) == nil)
    // With a keyboard over the lower half, one pane is all that fits.
    precondition(FoldPanes(from: 60, to: 480, fold: across(true)) == nil)
    precondition(FoldPanes(from: 250, to: 786, fold: across(true)) == nil)
  }

  // An ordinary iPhone on its side, 874 by 402 and 956 by 440 points. The camera and the
  // corners take 62 points off each end, and the home indicator 21 off the bottom.
  static func sideways() {
    let pro = PageLayout(width: 874 - 124)
    precondition(!pro.phone && pro.rail == 82 && pro.width == 624 && pro.compact)
    let max = PageLayout(width: 956 - 124)
    precondition(!max.phone && max.rail == 82 && max.width == 706 && !max.compact)
    // No fold, so no columns, panes or changes to a chart.
    precondition(pro.split == nil && max.split == nil)
    precondition(FoldPanes(from: 60, to: 381, fold: nil) == nil)
    precondition(PageLayout.chart(230, from: 300, in: nil) == 230)
    precondition(PageLayout(width: 874 - 124, largeText: true).phone)
    // Setup is too short to stack. Upright, it stacks. A wide iPad keeps both side by side.
    for (width, height) in [(750, 381), (832, 419)] as [(CGFloat, CGFloat)] {
      precondition(PageLayout.setupBeside(width: width, height: height, roomy: .infinity))
      precondition(PageLayout.setupBeside(width: width, height: height, roomy: 810))
    }
    precondition(!PageLayout.setupBeside(width: 402, height: 778, roomy: 810))
    precondition(!PageLayout.setupBeside(width: 820, height: 1136, roomy: .infinity))
    precondition(PageLayout.setupBeside(width: 1180, height: 776, roomy: 810))
  }

  static func charts() {
    // One that fits, or isn't in half a screen, keeps its height.
    precondition(PageLayout.chart(230, from: 132, in: nil) == 230)
    precondition(PageLayout.chart(230, from: nil, in: 316) == 230)
    precondition(PageLayout.chart(156, from: 130, in: 372) == 156)
    // One that would cross the fold ends just above it.
    precondition(PageLayout.chart(230, from: 132, in: 316) == 172)
    // Further down it has to be scrolled to anyway, so it isn't flattened.
    precondition(PageLayout.chart(230, from: 240, in: 316) == 230)
    precondition(PageLayout.chart(230, from: 900, in: 316) == 230)
  }
}
