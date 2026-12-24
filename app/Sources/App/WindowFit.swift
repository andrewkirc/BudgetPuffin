// SPDX-License-Identifier: MPL-2.0
import SwiftUI

// The system scrolls a field just above the keyboard. In a short window, that hides what the
// field is for, such as its button or the search results under it.
extension EnvironmentValues {
  @Entry var scroller: ScrollViewProxy?
  // The corner the window's own buttons cover. Zero when it has none.
  @Entry var windowButtons = CGSize.zero
}

extension GeometryProxy {
  var windowButtons: CGSize {
    #if os(iOS)
      if #available(iOS 26.0, *) { return containerCornerInsets.topLeading }
    #endif
    return .zero
  }
}

private struct ClearWindowButtons: ViewModifier {
  @Environment(\.windowButtons) private var buttons
  @Environment(\.barsAtSide) private var barsAtSide
  @State private var start = CGPoint.zero

  func body(content: Content) -> some View {
    #if os(iOS)
      // A header in a centered column can already start past them, and one under the tabs is
      // already below them.
      let past = start.y < buttons.height ? max(0, buttons.width - start.x) : 0
      // With the bars at the side there are no buttons, only the curve of the screen. A
      // little lower clears it and keeps the header in line with the page.
      content.padding(.leading, barsAtSide ? 0 : past).padding(.top, barsAtSide && past > 0 ? 12 : 0)
        .onGeometryChange(for: CGPoint.self, of: { $0.frame(in: .global).origin }) { start = $0 }
    #else
      content
    #endif
  }
}

extension View {
  // A resized iPad window draws its close and resize buttons over the top corner. Use on a
  // header there, so its title or Back button starts beside them.
  func clearsWindowButtons() -> some View { modifier(ClearWindowButtons()) }

  // Put this on the part that should stay in view. `.top` leaves room for what's below it.
  func staysInView(whileTyping typing: Bool, anchor: UnitPoint) -> some View {
    modifier(StayInView(typing: typing, anchor: anchor))
  }
}

private struct StayInView: ViewModifier {
  let typing: Bool
  let anchor: UnitPoint
  @Environment(\.scroller) private var scroller
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Namespace private var id

  func body(content: Content) -> some View {
    #if os(iOS)
      content.id(id)
        // Sent once the keyboard is up and the page has made room for it.
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) {
          _ in
          guard typing else { return }
          withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
            scroller?.scrollTo(id, anchor: anchor)
          }
        }
    #else
      content
    #endif
  }
}

#if os(iOS)
  // Hides the tab bar while a sidebar takes its place. An iPad keeps the bar when it's hidden
  // with `toolbarVisibility`, and shows it again after each tab if both are used. So this asks
  // the system's own tab controller.
  struct TabBarSwitch: UIViewControllerRepresentable {
    let hidden: Bool

    func makeUIViewController(context: Context) -> Finder { Finder() }
    func updateUIViewController(_ finder: Finder, context: Context) {
      finder.hidden = hidden
      finder.apply()
    }

    final class Finder: UIViewController {
      var hidden = false

      func apply() {
        guard let tabs = tabBarController, tabs.isTabBarHidden != hidden else { return }
        tabs.setTabBarHidden(hidden, animated: false)
      }
      // The controller isn't there yet the first time a page is made.
      override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        apply()
      }
    }
  }
#endif
