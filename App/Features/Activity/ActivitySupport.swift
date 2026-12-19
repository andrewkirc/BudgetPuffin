import SwiftUI

// Shared helpers for the Activity screen and its sheets. Everything here is
// prefixed so it cannot collide with another feature.

extension FeedNote.Kind {
  var activityIcon: String {
    switch self {
    case .added: "plus.circle.fill"
    case .hold: "hourglass.circle.fill"
    case .posted: "checkmark.seal.fill"
    case .adjusted: "arrow.up.arrow.down.circle.fill"
    case .matched: "link.circle.fill"
    case .duplicate: "equal.circle.fill"
    case .released: "arrow.uturn.left.circle.fill"
    case .refund: "arrow.uturn.backward.circle.fill"
    case .review: "questionmark.circle.fill"
    case .reconnect: "bolt.horizontal.circle.fill"
    case .skipped: "minus.circle.fill"
    case .info: "info.circle.fill"
    }
  }
  var activityTone: Tone {
    switch self {
    case .added: .beak
    case .hold: .sun
    case .posted: .kelp
    case .adjusted: .beak
    case .matched: .kelp
    case .duplicate: .neutral
    case .released: .sea
    case .refund: .kelp
    case .review: .sun
    case .reconnect: .coral
    case .skipped: .neutral
    case .info: .dusk
    }
  }
  var activityLabel: String {
    switch self {
    case .added: "New charge"
    case .hold: "Hold"
    case .posted: "Posted"
    case .adjusted: "Changed"
    case .matched: "Matched"
    case .duplicate: "Duplicate"
    case .released: "Released"
    case .refund: "Refund"
    case .review: "Needs a look"
    case .reconnect: "Reconnect"
    case .skipped: "Left out"
    case .info: "Note"
    }
  }
}

// How one account's feed is doing, in words and a tone.
struct ActivityLinkState {
  let text: String
  let tone: Tone
  let icon: String
  let needsReconnect: Bool
  init(_ connection: Connection?, linked: Bool) {
    guard let connection else {
      text = "Entered by hand"
      tone = .neutral
      icon = "hand.point.up.left.fill"
      needsReconnect = false
      return
    }
    if !linked && connection.source != .appleCard {
      text = "Not connected · last balance kept"
      tone = .neutral
      icon = "link.badge.plus"
      needsReconnect = false
    } else if connection.status == .reconnect {
      text = "Needs reconnect · last balance kept"
      tone = .coral
      icon = "bolt.horizontal.circle.fill"
      needsReconnect = true
    } else if connection.status == .importOnly {
      text = "File import · \(connection.freshness)\(connection.stale ? " · stale" : "")"
      tone = connection.stale ? .sun : .kelp
      icon = "doc.text.fill"
      needsReconnect = false
    } else {
      text = "SimpleFIN · \(connection.freshness)\(connection.stale ? " · stale" : "")"
      tone = connection.stale ? .sun : .kelp
      icon = connection.stale ? "clock.badge.exclamationmark.fill" : "dot.radiowaves.left.and.right"
      needsReconnect = false
    }
  }
}

extension Plan {
  // The planned expense a match key points at. A charge's own match is not in
  // `bookings`, because bookings leave out taken occurrences, so look it up in
  // a copy with that match cleared.
  func activityBooking(for key: String) -> Booking? {
    var copy = self
    for i in copy.charges.indices where copy.charges[i].match == key { copy.charges[i].match = nil }
    return copy.bookings.first { $0.key == key }
  }
  var activityPostedTotal: Int { Card.allCases.reduce(0) { $0 + posted($1) } }
  var activityCheckingConnection: Connection? { feed.connections.first { $0.id == "checking" } }
  // Charges that need a look, pending holds first, then posted, newest first.
  var activityOrdered: [Charge] { charges.filter(\.pending) + charges.filter { !$0.pending } }
}

extension AppModel {
  // Review questions and reconnects: the feed's own "needs a look".
  var activityAttention: [Attention] {
    attention.filter {
      switch $0.kind {
      case .review: true
      case .reconnect: plan.feed.linked
      default: false
      }
    }
  }
}

// A small label with an icon and a colored dot, used for feed state.
struct ActivityStatusLine: View {
  let state: ActivityLinkState
  var body: some View {
    HStack(spacing: 5) {
      Image(systemName: state.icon).font(.caption.weight(.bold)).foregroundStyle(state.tone.ink)
        .accessibilityHidden(true)
      Text(state.text).font(Typo.small).foregroundStyle(state.tone == .neutral ? Palette.ink2 : state.tone.ink)
        .fixedSize(horizontal: false, vertical: true)
    }
  }
}
