import SwiftUI

// Shown for a destination or editor that has not been built yet.
struct ComingSoon: View {
  let place: Place
  var body: some View {
    Page(place.mood) {
      PageHeader(eyebrow: place.group.rawValue, title: place.title)
      EmptyState("Under construction", message: place.blurb).card()
    }
  }
}
struct ComingSoonSheet: View {
  let title: String
  var body: some View {
    SheetScaffold(title, subtitle: "This editor is being built.", icon: "hammer.fill") {
      EmptyState("Under construction")
    }
  }
}
