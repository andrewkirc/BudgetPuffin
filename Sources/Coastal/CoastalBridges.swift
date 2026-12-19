import SwiftUI

extension PuffinState {
  init(mood: PuffinMood) {
    self.init(moodName: mood.rawValue)
  }
}

extension NoticeKind {
  var badgeTone: CoastalBadge.Tone {
    switch self {
    case .info: .blue
    case .success: .teal
    case .warning: .amber
    }
  }
  var iconName: String {
    switch self {
    case .info: "info.circle.fill"
    case .success: "checkmark.circle.fill"
    case .warning: "exclamationmark.triangle.fill"
    }
  }
}
