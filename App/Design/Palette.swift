import SwiftUI

#if canImport(UIKit)
  import UIKit
  private typealias PlatformColor = UIColor
#else
  import AppKit
  private typealias PlatformColor = NSColor
#endif

extension Color {
  init(hex: UInt32, alpha: Double = 1) {
    self.init(
      .sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
      blue: Double(hex & 0xFF) / 255, opacity: alpha)
  }
  // One color that follows the light or dark appearance, without an asset catalog.
  init(light: UInt32, dark: UInt32) {
    func make(_ hex: UInt32) -> PlatformColor {
      PlatformColor(
        red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
    #if canImport(UIKit)
      self.init(uiColor: UIColor { $0.userInterfaceStyle == .dark ? make(dark) : make(light) })
    #else
      self.init(
        nsColor: NSColor(name: nil) {
          $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? make(dark) : make(light)
        })
    #endif
  }
}

// The Harbor palette: warm paper by day, deep sea by night, and the colors of a
// puffin's beak for emphasis. "Ink" variants are safe for text on paper.
enum Palette {
  static let paper = Color(light: 0xF8F2E6, dark: 0x0E1620)
  static let paperDeep = Color(light: 0xF0E7D5, dark: 0x0A1119)
  static let card = Color(light: 0xFFFDF8, dark: 0x172230)
  static let raised = Color(light: 0xFFFFFF, dark: 0x1F2C3B)
  static let well = Color(light: 0xF3EBDB, dark: 0x111B26)
  static let line = Color(light: 0xE5D9C3, dark: 0x2A3A4A)
  static let ink = Color(light: 0x1C2630, dark: 0xF4ECDD)
  static let ink2 = Color(light: 0x55606B, dark: 0xB7C0C9)
  static let ink3 = Color(light: 0x6F7A85, dark: 0x93A0AD)
  // Primary action: a fill that carries a readable label in both appearances.
  static let action = Color(light: 0xC6470F, dark: 0xFF8C4F)
  static let onAction = Color(light: 0xFFFFFF, dark: 0x24130A)
  static let shadow = Color(light: 0x6B4A1E, dark: 0x000000)
}

// A named accent with a fill for shapes, an ink for text and a soft wash.
enum Tone: String, CaseIterable, Hashable {
  case neutral, beak, sun, sea, kelp, coral, dusk, plum
  var fill: Color {
    switch self {
    case .neutral: Color(light: 0x7C8691, dark: 0x8A97A5)
    case .beak: Color(light: 0xE8612A, dark: 0xFF8C4F)
    case .sun: Color(light: 0xF2B33D, dark: 0xF7C65C)
    case .sea: Color(light: 0x1F7F8E, dark: 0x4CC3CF)
    case .kelp: Color(light: 0x2E8B63, dark: 0x5DD3A0)
    case .coral: Color(light: 0xD4412F, dark: 0xFF7563)
    case .dusk: Color(light: 0x5557A0, dark: 0xA3A6F7)
    case .plum: Color(light: 0x8E4B7F, dark: 0xDB9DCD)
    }
  }
  var ink: Color {
    switch self {
    case .neutral: Palette.ink2
    case .beak: Color(light: 0xAE400D, dark: 0xFFA774)
    case .sun: Color(light: 0x7F5200, dark: 0xF7C65C)
    case .sea: Color(light: 0x145F6C, dark: 0x7AD7E0)
    case .kelp: Color(light: 0x1C6947, dark: 0x7FE0B6)
    case .coral: Color(light: 0xAD2819, dark: 0xFF9384)
    case .dusk: Color(light: 0x3E4083, dark: 0xBEC0FB)
    case .plum: Color(light: 0x74376A, dark: 0xE5B4DA)
    }
  }
  var wash: Color { fill.opacity(0.14) }
  // Text or icons placed on top of the fill.
  var onFill: Color {
    switch self {
    case .sun: Color(light: 0x3B2A00, dark: 0x2B1F00)
    default: Color(light: 0xFFFFFF, dark: 0x101820)
    }
  }
}

extension Palette {
  // Each household member keeps one color everywhere.
  static func tone(for member: Int) -> Tone {
    let order: [Tone] = [.beak, .sea, .plum, .kelp, .sun, .dusk]
    return order[abs(member) % order.count]
  }
  static func tone(for card: Card) -> Tone {
    switch card {
    case .marriott: .plum
    case .chase: .sea
    case .amex: .dusk
    case .apple: .neutral
    case .capitalOne: .coral
    }
  }
}

// Form factor. The shell sets it, and a preview harness can override it.
enum Deck: String { case phone, pad, desk }
extension EnvironmentValues {
  @Entry var deck: Deck = .desk
  // Width available to the current page, used for adaptive layouts.
  @Entry var pageWidth: CGFloat = 1000
}

// The background mood shifts from warm everyday pages to the cool long view.
enum Mood { case dawn, shore, dusk, plain }

struct PaperBackground: View {
  var mood = Mood.dawn
  @Environment(\.colorScheme) private var scheme
  var body: some View {
    let dark = scheme == .dark
    ZStack {
      Palette.paper
      GeometryReader { geo in
        let w = geo.size.width
        ZStack {
          glow(first, dark ? 0.26 : 0.34).frame(width: w * 0.95, height: 460)
            .position(x: w * 0.18, y: 40)
          glow(second, dark ? 0.20 : 0.26).frame(width: w * 0.85, height: 400)
            .position(x: w * 0.92, y: 10)
        }
      }
    }.ignoresSafeArea().animation(.smooth(duration: 0.6), value: mood)
  }
  private func glow(_ color: Color, _ strength: Double) -> some View {
    Ellipse().fill(
      RadialGradient(
        colors: [color.opacity(strength), color.opacity(0)], center: .center, startRadius: 0,
        endRadius: 300)
    ).blur(radius: 40)
  }
  private var first: Color {
    switch mood {
    case .dawn: Tone.sun.fill
    case .shore: Tone.sea.fill
    case .dusk: Tone.dusk.fill
    case .plain: Palette.paper
    }
  }
  private var second: Color {
    switch mood {
    case .dawn: Tone.beak.fill
    case .shore: Tone.kelp.fill
    case .dusk: Tone.plum.fill
    case .plain: Palette.paper
    }
  }
}
