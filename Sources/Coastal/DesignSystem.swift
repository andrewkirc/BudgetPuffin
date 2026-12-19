import SwiftUI

#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

// MARK: - North Atlantic Field Ledger · Coastal Palette

/// Adaptive Light & Dark color tokens for BudgetPuffin · Coastal.
/// Every color resolves dynamically from the active macOS / iOS / iPadOS trait environment.
public enum CoastalPalette {
  // Surfaces & Canvas
  /// Warm North-Atlantic limestone paper (Light) / Deep fjord slate (Dark).
  public static let canvas = adaptive(light: 0xF6F3EC, dark: 0x0F151C)
  /// Crisp ledger sheet (Light) / Elevated hull charcoal (Dark).
  public static let surface = adaptive(light: 0xFFFFFF, dark: 0x18212B)
  /// Sea-fog rail & inset surface (Light) / Recessed slate (Dark).
  public static let surfaceSecondary = adaptive(light: 0xEFECE4, dark: 0x121A22)

  // Semantic Tints
  /// Soft sea-glass wash (Light) / Deep tidal teal wash (Dark).
  public static let surfaceTint = adaptive(light: 0xE8F3F2, dark: 0x142A2E)
  /// Soft puffin-coral wash (Light) / Deep ember wash (Dark).
  public static let warmTint = adaptive(light: 0xFDF1EC, dark: 0x2C1B16)
  /// Soft beacon wash (Light) / Deep beacon wash (Dark).
  public static let amberTint = adaptive(light: 0xFEF6E7, dark: 0x2A2213)
  /// Soft crimson wash (Light) / Deep crimson wash (Dark).
  public static let crimsonTint = adaptive(light: 0xFDEEEE, dark: 0x2D1719)
  /// Soft Atlantic blue wash (Light) / Deep Atlantic blue wash (Dark).
  public static let blueTint = adaptive(light: 0xEAF2FA, dark: 0x152536)
  /// Soft dusk indigo wash (Light) / Deep dusk indigo wash (Dark).
  public static let indigoTint = adaptive(light: 0xEFEEFA, dark: 0x211D38)

  // Borders & Rules
  /// Crisp 1pt ledger rule and card outline.
  public static let hairline = adaptive(light: 0xDFDBD2, dark: 0x2A3644)

  // Typography Ink
  /// Primary high-contrast ink.
  public static let ink = adaptive(light: 0x15202B, dark: 0xF2F5F8)
  /// Secondary descriptive ink.
  public static let inkSecondary = adaptive(light: 0x536270, dark: 0x9BA9B8)
  /// Muted tertiary ink for captions and axis labels.
  public static let inkTertiary = adaptive(light: 0x758391, dark: 0x6E7D8C)

  // Signature Semantic Accents
  /// Liquidity, healthy runway, positive waters.
  public static let fjordTeal = adaptive(light: 0x0C7C7B, dark: 0x2CC7C2)
  /// Signature Puffin beak accent, primary actions, active highlight.
  public static let puffinCoral = adaptive(light: 0xE55A32, dark: 0xFF744A)
  /// Warnings, pending holds, attention needed.
  public static let beaconAmber = adaptive(light: 0xC97A12, dark: 0xF2AE40)
  /// Negative checking, over-budget, destructive actions.
  public static let cliffCrimson = adaptive(light: 0xC83737, dark: 0xF25F60)
  /// Investments, secondary chart series.
  public static let atlanticBlue = adaptive(light: 0x2D669B, dark: 0x5EA0DF)
  /// Alternative projection series.
  public static let duskIndigo = adaptive(light: 0x5D50B8, dark: 0x9488F0)
  /// Sea-moss green for household member differentiation.
  public static let seaMoss = adaptive(light: 0x2F7D57, dark: 0x4CC38A)

  /// Six harmonious, accessible colors for household member avatars and shared split series.
  public static let memberColors: [Color] = [
    fjordTeal,
    puffinCoral,
    atlanticBlue,
    duskIndigo,
    beaconAmber,
    seaMoss,
  ]

  /// Returns a deterministic member color by numeric index.
  public static func memberColor(for index: Int) -> Color {
    guard !memberColors.isEmpty else { return fjordTeal }
    let normalized = ((index % memberColors.count) + memberColors.count) % memberColors.count
    return memberColors[normalized]
  }

  /// Returns a deterministic member color from a stable string key (such as a member's name or ID).
  public static func memberColor(forKey key: String) -> Color {
    var hash: UInt64 = 14_695_981_039_346_656_037
    for byte in key.lowercased().utf8 {
      hash ^= UInt64(byte)
      hash &*= 1_099_511_628_211
    }
    return memberColor(for: Int(hash % UInt64(memberColors.count)))
  }

  /// Creates an adaptive `Color` from Light and Dark sRGB hex values (e.g. `0xF6F3EC`).
  public static func adaptive(light: UInt32, dark: UInt32, alpha: CGFloat = 1.0) -> Color {
    let l = rgbComponents(light)
    let d = rgbComponents(dark)
    #if canImport(AppKit)
    let nsColor = NSColor(name: nil) { appearance in
      let match = appearance.bestMatch(from: [
        .darkAqua,
        .vibrantDark,
        .accessibilityHighContrastDarkAqua,
        .accessibilityHighContrastVibrantDark,
        .aqua,
        .vibrantLight,
      ])
      let isDark =
        match == .darkAqua
        || match == .vibrantDark
        || match == .accessibilityHighContrastDarkAqua
        || match == .accessibilityHighContrastVibrantDark
      let c = isDark ? d : l
      return NSColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: alpha)
    }
    return Color(nsColor: nsColor)
    #elseif canImport(UIKit)
    let uiColor = UIColor { traits in
      let c = traits.userInterfaceStyle == .dark ? d : l
      return UIColor(red: c.r, green: c.g, blue: c.b, alpha: alpha)
    }
    return Color(uiColor: uiColor)
    #else
    return Color(.sRGB, red: Double(l.r), green: Double(l.g), blue: Double(l.b), opacity: Double(alpha))
    #endif
  }

  private static func rgbComponents(_ hex: UInt32) -> (r: CGFloat, g: CGFloat, b: CGFloat) {
    let r = CGFloat((hex >> 16) & 0xFF) / 255.0
    let g = CGFloat((hex >> 8) & 0xFF) / 255.0
    let b = CGFloat(hex & 0xFF) / 255.0
    return (r, g, b)
  }
}

/// Shared layout geometry constants for the North Atlantic Field Ledger system.
public enum CoastalMetrics {
  public static let cardRadius: CGFloat = 14
  public static let controlRadius: CGFloat = 10
  public static let cardPadding: CGFloat = 16
  public static let sectionSpacing: CGFloat = 20
  public static let minTouchTarget: CGFloat = 44
}

// MARK: - Formatting & Parsing Helpers

/// Formats a scaled integer with exact fixed decimal places (e.g. `10164, 2 -> "101.64"`).
public func coastalDecimalText(_ n: Int, _ places: Int = 2) -> String {
  guard places > 0 else { return String(n) }
  let sign = n < 0 ? "-" : ""
  let magnitude = UInt64(n.magnitude)
  var scale: UInt64 = 1
  for _ in 0..<min(places, 18) {
    scale *= 10
  }
  let whole = magnitude / scale
  let fraction = magnitude % scale
  let fracRaw = String(fraction)
  let padding = max(0, places - fracRaw.count)
  let fracPadded = String(repeating: "0", count: padding) + fracRaw
  return "\(sign)\(whole).\(fracPadded)"
}

/// Parses a human-entered dollar string (e.g. `"$1,234.56"`, `"-45.5"`, `".99"`) into integer cents.
public func coastalParseCents(_ s: String) -> Int? {
  let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
  guard !trimmed.isEmpty else { return nil }

  let clean =
    trimmed
    .replacingOccurrences(of: "$", with: "")
    .replacingOccurrences(of: ",", with: "")
    .replacingOccurrences(of: "_", with: "")
    .trimmingCharacters(in: .whitespaces)
  guard !clean.isEmpty else { return nil }

  var isNegative = false
  var body = clean[...]
  if body.first == "-" {
    isNegative = true
    body = body.dropFirst()
  } else if body.first == "+" {
    body = body.dropFirst()
  }
  guard !body.isEmpty else { return nil }

  let parts = body.split(separator: ".", omittingEmptySubsequences: false)
  guard parts.count <= 2 else { return nil }

  let wholeStr = parts[0]
  let fracStr = parts.count == 2 ? parts[1] : ""[...]
  guard !(wholeStr.isEmpty && fracStr.isEmpty) else { return nil }
  guard wholeStr.allSatisfy(\.isNumber), fracStr.allSatisfy(\.isNumber) else { return nil }
  guard wholeStr.count <= 13 else { return nil }

  let wholeVal = wholeStr.isEmpty ? 0 : (Int(wholeStr) ?? -1)
  guard wholeVal >= 0 else { return nil }

  let fracCents: Int
  var carry = 0
  if fracStr.isEmpty {
    fracCents = 0
  } else if fracStr.count == 1 {
    fracCents = (Int(fracStr) ?? 0) * 10
  } else if fracStr.count == 2 {
    fracCents = Int(fracStr) ?? 0
  } else {
    let firstTwo = Int(fracStr.prefix(2)) ?? 0
    let thirdDigit = Int(String(fracStr[fracStr.index(fracStr.startIndex, offsetBy: 2)])) ?? 0
    if thirdDigit >= 5 {
      if firstTwo == 99 {
        fracCents = 0
        carry = 1
      } else {
        fracCents = firstTwo + 1
      }
    } else {
      fracCents = firstTwo
    }
  }

  let (dollarsAsCents, overflow1) = (wholeVal + carry).multipliedReportingOverflow(by: 100)
  guard !overflow1 else { return nil }
  let (total, overflow2) = dollarsAsCents.addingReportingOverflow(fracCents)
  guard !overflow2 else { return nil }
  return isNegative ? -total : total
}

/// Formats integer cents as standard US currency (e.g. `10164 -> "$101.64"`, `-4500 -> "-$45.00"`).
public func coastalRawDollars(_ cents: Int) -> String {
  let sign = cents < 0 ? "-" : ""
  let magnitude = UInt64(cents.magnitude)
  let whole = magnitude / 100
  let frac = magnitude % 100
  let groupedWhole = coastalGroupedInteger(whole)
  let fracText = frac < 10 ? "0\(frac)" : "\(frac)"
  return "\(sign)$\(groupedWhole).\(fracText)"
}

/// Formats integer cents into compact chart-axis USD notation (e.g. `$1.2M`, `$350k`, `$14.4k`, `$950`).
public func coastalCompactUSD(_ cents: Int) -> String {
  let sign = cents < 0 ? "-" : ""
  let absDollars = Double(cents.magnitude) / 100.0

  if absDollars >= 1_000_000_000 {
    return "\(sign)$\(coastalCompactScaled(absDollars / 1_000_000_000, maxDecimals: 1))B"
  }
  if absDollars >= 1_000_000 {
    return "\(sign)$\(coastalCompactScaled(absDollars / 1_000_000, maxDecimals: 1))M"
  }
  if absDollars >= 100_000 {
    let rounded = Int((absDollars / 1_000).rounded())
    if rounded >= 1000 {
      return "\(sign)$1M"
    }
    return "\(sign)$\(rounded)k"
  }
  if absDollars >= 1_000 {
    let scaled = absDollars / 1_000
    if scaled >= 99.95 {
      return "\(sign)$100k"
    }
    return "\(sign)$\(coastalCompactScaled(scaled, maxDecimals: 1))k"
  }
  if absDollars == 0 {
    return "$0"
  }
  if absDollars < 10 && cents % 100 != 0 {
    return "\(sign)$\(String(format: "%.2f", absDollars))"
  }
  return "\(sign)$\(Int(absDollars.rounded()))"
}

private func coastalCompactScaled(_ value: Double, maxDecimals: Int) -> String {
  let formatted = String(format: "%.*f", maxDecimals, value)
  if formatted.hasSuffix(".0") {
    return String(formatted.dropLast(2))
  }
  return formatted
}

private func coastalGroupedInteger(_ value: UInt64) -> String {
  let digits = String(value)
  guard digits.count > 3 else { return digits }
  var result = ""
  result.reserveCapacity(digits.count + (digits.count - 1) / 3)
  for (index, ch) in digits.enumerated() {
    let remaining = digits.count - index
    if index > 0 && remaining % 3 == 0 {
      result.append(",")
    }
    result.append(ch)
  }
  return result
}

// MARK: - Surface & Elevation Grammar

/// Single-elevation ledger card modifier: crisp surface contrast + 1pt hairline border, zero competing heavy shadow.
public struct CoastalLedgerCardModifier: ViewModifier {
  public var padding: CGFloat
  public var cornerRadius: CGFloat
  public var tint: Color?
  public var borderColor: Color?

  public init(
    padding: CGFloat = CoastalMetrics.cardPadding,
    cornerRadius: CGFloat = CoastalMetrics.cardRadius,
    tint: Color? = nil,
    borderColor: Color? = nil
  ) {
    self.padding = padding
    self.cornerRadius = cornerRadius
    self.tint = tint
    self.borderColor = borderColor
  }

  public func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    content
      .padding(padding)
      .background(tint ?? CoastalPalette.surface, in: shape)
      .overlay(
        shape.strokeBorder(borderColor ?? CoastalPalette.hairline, lineWidth: 1)
      )
  }
}

extension View {
  /// Applies the North Atlantic Field Ledger card surface: continuous 14pt radius, clean fill, and 1pt hairline stroke.
  public func ledgerCard(
    padding: CGFloat = CoastalMetrics.cardPadding,
    cornerRadius: CGFloat = CoastalMetrics.cardRadius,
    tint: Color? = nil,
    borderColor: Color? = nil
  ) -> some View {
    modifier(
      CoastalLedgerCardModifier(
        padding: padding,
        cornerRadius: cornerRadius,
        tint: tint,
        borderColor: borderColor
      )
    )
  }
}

/// Container view wrapping arbitrary content in the single-elevation `ledgerCard` grammar.
public struct CoastalSurface<Content: View>: View {
  public var padding: CGFloat
  public var cornerRadius: CGFloat
  public var tint: Color?
  public var borderColor: Color?
  private let content: Content

  public init(
    padding: CGFloat = CoastalMetrics.cardPadding,
    cornerRadius: CGFloat = CoastalMetrics.cardRadius,
    tint: Color? = nil,
    borderColor: Color? = nil,
    @ViewBuilder content: () -> Content
  ) {
    self.padding = padding
    self.cornerRadius = cornerRadius
    self.tint = tint
    self.borderColor = borderColor
    self.content = content()
  }

  public var body: some View {
    content.ledgerCard(
      padding: padding,
      cornerRadius: cornerRadius,
      tint: tint,
      borderColor: borderColor
    )
  }
}

// MARK: - CoastalMoneyText

/// Precision tabular monetary text with rounded design, semantic tinting, and optional dimmed cents.
public struct CoastalMoneyText: View {
  public let cents: Int
  public var size: CGFloat
  public var weight: Font.Weight
  public var colored: Bool
  public var positiveColor: Color?
  public var color: Color?
  public var showPlus: Bool
  public var dimCents: Bool

  public init(
    _ cents: Int,
    size: CGFloat = 16,
    weight: Font.Weight = .semibold,
    colored: Bool = false,
    positiveColor: Color? = nil,
    color: Color? = nil,
    showPlus: Bool = false,
    dimCents: Bool = false
  ) {
    self.cents = cents
    self.size = size
    self.weight = weight
    self.colored = colored
    self.positiveColor = positiveColor
    self.color = color
    self.showPlus = showPlus
    self.dimCents = dimCents
  }

  public init(
    cents: Int,
    size: CGFloat = 16,
    weight: Font.Weight = .semibold,
    colored: Bool = false,
    positiveColor: Color? = nil,
    color: Color? = nil,
    showPlus: Bool = false,
    dimCents: Bool = false
  ) {
    self.init(
      cents,
      size: size,
      weight: weight,
      colored: colored,
      positiveColor: positiveColor,
      color: color,
      showPlus: showPlus,
      dimCents: dimCents
    )
  }

  private var resolvedColor: Color {
    if let color {
      return color
    }
    if colored {
      if cents < 0 { return CoastalPalette.cliffCrimson }
      if cents > 0 { return positiveColor ?? CoastalPalette.fjordTeal }
      return CoastalPalette.inkSecondary
    }
    if cents < 0 {
      return CoastalPalette.cliffCrimson
    }
    return positiveColor ?? CoastalPalette.ink
  }

  private var signPrefix: String {
    if cents < 0 { return "-" }
    if showPlus && cents > 0 { return "+" }
    return ""
  }

  private var wholeText: String {
    let whole = UInt64(cents.magnitude) / 100
    return "\(signPrefix)$\(coastalGroupedInteger(whole))"
  }

  private var centsText: String {
    let frac = cents.magnitude % 100
    return frac < 10 ? ".0\(frac)" : ".\(frac)"
  }

  public var body: some View {
    Group {
      if dimCents {
        let centsSize = max(11, (size * 0.64).rounded())
        let wholePart = Text(wholeText)
          .font(.system(size: size, weight: weight, design: .rounded))
          .foregroundStyle(resolvedColor)
        let centsPart = Text(centsText)
          .font(.system(size: centsSize, weight: weight, design: .rounded))
          .foregroundStyle(resolvedColor.opacity(0.56))
        Text("\(wholePart)\(centsPart)")
      } else {
        Text(wholeText + centsText)
          .font(.system(size: size, weight: weight, design: .rounded))
          .foregroundStyle(resolvedColor)
      }
    }
    .monospacedDigit()
    .lineLimit(1)
    .minimumScaleFactor(0.75)
    .accessibilityLabel(accessibleString)
  }

  private var accessibleString: String {
    let formatted = coastalRawDollars(cents)
    if showPlus && cents > 0 {
      return "+\(formatted)"
    }
    return formatted
  }
}

// MARK: - CoastalBadge

/// Compact capsule status pill with optional SF Symbol and semantic North Atlantic palette tone.
public struct CoastalBadge: View {
  public enum Tone: String, CaseIterable, Equatable, Sendable {
    case neutral
    case teal
    case coral
    case amber
    case crimson
    case blue
    case indigo

    public var foreground: Color {
      switch self {
      case .neutral: CoastalPalette.inkSecondary
      case .teal: CoastalPalette.fjordTeal
      case .coral: CoastalPalette.puffinCoral
      case .amber: CoastalPalette.beaconAmber
      case .crimson: CoastalPalette.cliffCrimson
      case .blue: CoastalPalette.atlanticBlue
      case .indigo: CoastalPalette.duskIndigo
      }
    }

    public var background: Color {
      switch self {
      case .neutral: CoastalPalette.surfaceSecondary
      case .teal: CoastalPalette.surfaceTint
      case .coral: CoastalPalette.warmTint
      case .amber: CoastalPalette.amberTint
      case .crimson: CoastalPalette.crimsonTint
      case .blue: CoastalPalette.blueTint
      case .indigo: CoastalPalette.indigoTint
      }
    }

    public var border: Color {
      switch self {
      case .neutral: CoastalPalette.hairline
      default: foreground.opacity(0.24)
      }
    }
  }

  public let text: String
  public var icon: String?
  public var tone: Tone

  public init(_ text: String, icon: String? = nil, tone: Tone = .neutral) {
    self.text = text
    self.icon = icon
    self.tone = tone
  }

  public var body: some View {
    HStack(spacing: 4) {
      if let icon, !icon.isEmpty {
        Image(systemName: icon)
          .font(.system(size: 10, weight: .semibold))
          .accessibilityHidden(true)
      }
      Text(text)
        .font(.caption.weight(.semibold))
        .lineLimit(1)
    }
    .foregroundStyle(tone.foreground)
    .padding(.horizontal, 8)
    .padding(.vertical, 3.5)
    .background(tone.background, in: Capsule(style: .continuous))
    .overlay(
      Capsule(style: .continuous)
        .strokeBorder(tone.border, lineWidth: 0.75)
    )
    .fixedSize(horizontal: true, vertical: true)
  }
}

// MARK: - CoastalSectionHeader

/// Clean bold section heading with optional subtitle and trailing action. Never uses eyebrow kickers.
public struct CoastalSectionHeader<Trailing: View>: View {
  public let title: String
  public var subtitle: String?
  private let trailing: Trailing

  public init(
    _ title: String,
    subtitle: String? = nil,
    @ViewBuilder trailing: () -> Trailing
  ) {
    self.title = title
    self.subtitle = subtitle
    self.trailing = trailing()
  }

  public var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 12) {
      VStack(alignment: .leading, spacing: 2) {
        Text(title)
          .font(.title3.weight(.bold))
          .foregroundStyle(CoastalPalette.ink)
          .accessibilityAddTraits(.isHeader)
        if let subtitle, !subtitle.isEmpty {
          Text(subtitle)
            .font(.subheadline)
            .foregroundStyle(CoastalPalette.inkSecondary)
        }
      }
      Spacer(minLength: 8)
      trailing
    }
  }
}

extension CoastalSectionHeader where Trailing == EmptyView {
  public init(_ title: String, subtitle: String? = nil) {
    self.init(title, subtitle: subtitle) { EmptyView() }
  }
}

// MARK: - CoastalKeyValueRow

/// Aligned ledger key-value row with monospaced digits, optional status badge, and emphasis styling.
public struct CoastalKeyValueRow: View {
  public enum Value {
    case cents(Int)
    case text(String)
  }

  public let label: String
  public var detail: String?
  public let value: Value
  public var badge: String?
  public var badgeTone: CoastalBadge.Tone
  public var strong: Bool
  public var colored: Bool
  public var showPlus: Bool
  public var negativeTint: Bool

  public init(
    _ label: String,
    cents: Int,
    detail: String? = nil,
    badge: String? = nil,
    badgeTone: CoastalBadge.Tone = .neutral,
    strong: Bool = false,
    colored: Bool = false,
    showPlus: Bool = false,
    negativeTint: Bool = true
  ) {
    self.label = label
    self.detail = detail
    self.value = .cents(cents)
    self.badge = badge
    self.badgeTone = badgeTone
    self.strong = strong
    self.colored = colored
    self.showPlus = showPlus
    self.negativeTint = negativeTint
  }

  public init(
    _ label: String,
    value: String,
    detail: String? = nil,
    badge: String? = nil,
    badgeTone: CoastalBadge.Tone = .neutral,
    strong: Bool = false,
    negativeTint: Bool = false
  ) {
    self.label = label
    self.detail = detail
    self.value = .text(value)
    self.badge = badge
    self.badgeTone = badgeTone
    self.strong = strong
    self.colored = false
    self.showPlus = false
    self.negativeTint = negativeTint
  }

  public var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 10) {
      VStack(alignment: .leading, spacing: 2) {
        HStack(spacing: 6) {
          Text(label)
            .font(strong ? .subheadline.weight(.semibold) : .subheadline)
            .foregroundStyle(strong ? CoastalPalette.ink : CoastalPalette.inkSecondary)
          if let badge, !badge.isEmpty {
            CoastalBadge(badge, tone: badgeTone)
          }
        }
        if let detail, !detail.isEmpty {
          Text(detail)
            .font(.caption)
            .foregroundStyle(CoastalPalette.inkTertiary)
        }
      }

      Spacer(minLength: 8)

      switch value {
      case .cents(let amount):
        CoastalMoneyText(
          amount,
          size: strong ? 15 : 14,
          weight: strong ? .bold : .medium,
          colored: colored,
          color: (!colored && !negativeTint) ? CoastalPalette.ink : nil,
          showPlus: showPlus
        )
      case .text(let string):
        Text(string)
          .font(strong ? .subheadline.weight(.semibold) : .subheadline.weight(.medium))
          .monospacedDigit()
          .foregroundStyle(negativeTint ? CoastalPalette.cliffCrimson : CoastalPalette.ink)
          .multilineTextAlignment(.trailing)
      }
    }
    .accessibilityElement(children: .combine)
  }
}

// MARK: - CoastalMemberAvatar

/// Circular household-member monogram badge with deterministic accessible tinting.
public struct CoastalMemberAvatar: View {
  public let name: String
  public var colorIndex: Int?
  public var color: Color?
  public var size: CGFloat

  public init(
    name: String,
    colorIndex: Int? = nil,
    color: Color? = nil,
    size: CGFloat = 28
  ) {
    self.name = name
    self.colorIndex = colorIndex
    self.color = color
    self.size = size
  }

  private var resolvedColor: Color {
    if let color { return color }
    if let colorIndex { return CoastalPalette.memberColor(for: colorIndex) }
    return CoastalPalette.memberColor(forKey: name)
  }

  private var initial: String {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let first = trimmed.first else { return "?" }
    return String(first).uppercased()
  }

  public var body: some View {
    Text(initial)
      .font(.system(size: max(11, (size * 0.44).rounded()), weight: .bold, design: .rounded))
      .foregroundStyle(resolvedColor)
      .frame(width: size, height: size)
      .background(resolvedColor.opacity(0.15), in: Circle())
      .overlay(
        Circle().strokeBorder(resolvedColor.opacity(0.36), lineWidth: 1)
      )
      .accessibilityLabel(name.isEmpty ? "Household member" : name)
  }
}

// MARK: - CoastalSegmentedBar

/// Animated horizontal proportional bar with smooth capsule segments (e.g. Spent / Reserved / Remaining).
public struct CoastalSegmentedBar: View {
  public struct Segment: Identifiable, Equatable {
    public let id: String
    public let label: String
    public let value: Double
    public let color: Color

    public init(id: String? = nil, label: String, value: Double, color: Color) {
      self.id = id ?? label
      self.label = label
      self.value = value
      self.color = color
    }
  }

  public let segments: [Segment]
  public var total: Double?
  public var height: CGFloat
  public var showLegend: Bool

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  public init(
    segments: [Segment],
    total: Double? = nil,
    height: CGFloat = 10,
    showLegend: Bool = false
  ) {
    self.segments = segments
    self.total = total
    self.height = height
    self.showLegend = showLegend
  }

  private var positiveSegments: [Segment] {
    segments.filter { $0.value > 0 }
  }

  private var denominator: Double {
    let sum = positiveSegments.reduce(0) { $0 + $1.value }
    if let total, total > sum {
      return total
    }
    return max(sum, 1)
  }

  public var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      GeometryReader { proxy in
        let active = positiveSegments
        let gap: CGFloat = active.count > 1 ? 2 : 0
        let totalGap = gap * CGFloat(max(0, active.count - 1))
        let usableWidth = max(0, proxy.size.width - totalGap)

        ZStack(alignment: .leading) {
          Capsule(style: .continuous)
            .fill(CoastalPalette.surfaceSecondary)

          HStack(spacing: gap) {
            ForEach(active) { segment in
              let fraction = min(1, max(0, segment.value / denominator))
              let width = max(fraction > 0 ? 4 : 0, usableWidth * fraction)
              RoundedRectangle(cornerRadius: height / 2, style: .continuous)
                .fill(segment.color)
                .frame(width: width, height: height)
            }
          }
          .animation(reduceMotion ? nil : .snappy(duration: 0.35), value: active.map(\.value))
        }
        .clipShape(Capsule(style: .continuous))
      }
      .frame(height: height)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(accessibilitySummary)

      if showLegend && !segments.isEmpty {
        HStack(spacing: 12) {
          ForEach(segments) { segment in
            HStack(spacing: 5) {
              Circle()
                .fill(segment.color)
                .frame(width: 7, height: 7)
              Text(segment.label)
                .font(.caption)
                .foregroundStyle(CoastalPalette.inkSecondary)
                .lineLimit(1)
            }
          }
        }
      }
    }
  }

  private var accessibilitySummary: String {
    let active = positiveSegments
    guard !active.isEmpty else { return "Empty bar" }
    return active
      .map { seg in
        let pct = Int(((seg.value / denominator) * 100).rounded())
        return "\(seg.label) \(pct)%"
      }
      .joined(separator: ", ")
  }
}

// MARK: - CoastalMetricTile

/// Compact, scannable metric display supporting `.hero`, `.standard`, and `.compact` hierarchy levels.
public struct CoastalMetricTile: View {
  public enum Style: Equatable, Sendable {
    case hero
    case standard
    case compact
  }

  public enum MetricValue {
    case cents(Int)
    case text(String)
  }

  public let title: String
  public let value: MetricValue
  public var caption: String?
  public var style: Style
  public var accent: Color?
  public var colored: Bool
  public var showPlus: Bool
  public var dimCents: Bool?
  public var badge: String?
  public var badgeTone: CoastalBadge.Tone
  public var inCard: Bool

  public init(
    title: String,
    cents: Int,
    caption: String? = nil,
    style: Style = .standard,
    accent: Color? = nil,
    colored: Bool = false,
    showPlus: Bool = false,
    dimCents: Bool? = nil,
    badge: String? = nil,
    badgeTone: CoastalBadge.Tone = .neutral,
    inCard: Bool = false
  ) {
    self.title = title
    self.value = .cents(cents)
    self.caption = caption
    self.style = style
    self.accent = accent
    self.colored = colored
    self.showPlus = showPlus
    self.dimCents = dimCents
    self.badge = badge
    self.badgeTone = badgeTone
    self.inCard = inCard
  }

  public init(
    title: String,
    value: String,
    caption: String? = nil,
    style: Style = .standard,
    accent: Color? = nil,
    badge: String? = nil,
    badgeTone: CoastalBadge.Tone = .neutral,
    inCard: Bool = false
  ) {
    self.title = title
    self.value = .text(value)
    self.caption = caption
    self.style = style
    self.accent = accent
    self.colored = false
    self.showPlus = false
    self.dimCents = false
    self.badge = badge
    self.badgeTone = badgeTone
    self.inCard = inCard
  }

  private var valueSize: CGFloat {
    switch style {
    case .hero: 34
    case .standard: 22
    case .compact: 16
    }
  }

  private var valueWeight: Font.Weight {
    switch style {
    case .hero: .bold
    case .standard: .semibold
    case .compact: .semibold
    }
  }

  private var spacing: CGFloat {
    switch style {
    case .hero: 5
    case .standard: 4
    case .compact: 2
    }
  }

  private var shouldDimCents: Bool {
    dimCents ?? (style == .hero)
  }

  public var body: some View {
    let tile = VStack(alignment: .leading, spacing: spacing) {
      HStack(spacing: 6) {
        Text(title)
          .font(style == .hero ? .subheadline.weight(.medium) : .caption.weight(.medium))
          .foregroundStyle(CoastalPalette.inkSecondary)
          .lineLimit(1)
        if let badge, !badge.isEmpty {
          CoastalBadge(badge, tone: badgeTone)
        }
      }

      switch value {
      case .cents(let amount):
        CoastalMoneyText(
          amount,
          size: valueSize,
          weight: valueWeight,
          colored: colored,
          positiveColor: accent,
          color: colored ? nil : (amount < 0 ? CoastalPalette.cliffCrimson : accent),
          showPlus: showPlus,
          dimCents: shouldDimCents
        )
      case .text(let string):
        Text(string)
          .font(.system(size: valueSize, weight: valueWeight, design: .rounded))
          .monospacedDigit()
          .foregroundStyle(accent ?? CoastalPalette.ink)
          .lineLimit(1)
          .minimumScaleFactor(0.75)
      }

      if let caption, !caption.isEmpty {
        Text(caption)
          .font(style == .compact ? .caption2 : .caption)
          .foregroundStyle(CoastalPalette.inkTertiary)
          .lineLimit(2)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)

    if inCard {
      tile.ledgerCard(padding: style == .compact ? 12 : CoastalMetrics.cardPadding)
    } else {
      tile
    }
  }
}

// MARK: - Numeric Input Fields

/// Cross-platform numeric field editing a scaled integer (`value` scaled by `10^places`) with exact range & decimal validation.
public struct CoastalDecimalField: View {
  public let title: String
  @Binding public var value: Int
  public var places: Int
  public var range: ClosedRange<Int>
  public var prefix: String?
  public var suffix: String?
  public var accessibilityName: String?

  @State private var draft: String?
  @FocusState private var focused: Bool

  public init(
    _ title: String,
    value: Binding<Int>,
    places: Int = 2,
    range: ClosedRange<Int> = 0...999_999_999,
    prefix: String? = nil,
    suffix: String? = nil,
    accessibilityName: String? = nil
  ) {
    self.title = title
    _value = value
    self.places = places
    self.range = range
    self.prefix = prefix
    self.suffix = suffix
    self.accessibilityName = accessibilityName
  }

  public init(
    _ title: String,
    _ value: Binding<Int>,
    places: Int = 2,
    range: ClosedRange<Int> = 0...999_999_999,
    prefix: String? = nil,
    suffix: String? = nil,
    accessibilityName: String? = nil
  ) {
    self.init(
      title,
      value: value,
      places: places,
      range: range,
      prefix: prefix,
      suffix: suffix,
      accessibilityName: accessibilityName
    )
  }

  private var fieldWidth: CGFloat {
    places == 0 && range.upperBound < 10_000 ? 74 : 118
  }

  private var resolvedAccessibilityLabel: String {
    if let accessibilityName, !accessibilityName.isEmpty {
      return accessibilityName
    }
    return title.isEmpty ? "Amount" : title
  }

  public var body: some View {
    HStack(spacing: 10) {
      if !title.isEmpty {
        Text(title)
          .font(.subheadline)
          .foregroundStyle(CoastalPalette.ink)
        Spacer(minLength: 6)
      }

      HStack(spacing: 4) {
        if let prefix, !prefix.isEmpty {
          Text(prefix)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(CoastalPalette.inkTertiary)
            .accessibilityHidden(true)
        }

        inputTextField

        if let suffix, !suffix.isEmpty {
          Text(suffix)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(CoastalPalette.inkTertiary)
            .accessibilityHidden(true)
        }
      }
      .padding(.horizontal, 10)
      .padding(.vertical, inputVerticalPadding)
      .frame(minWidth: fieldWidth, minHeight: inputMinHeight)
      .fixedSize(horizontal: title.isEmpty ? false : true, vertical: false)
      .background(
        RoundedRectangle(cornerRadius: CoastalMetrics.controlRadius, style: .continuous)
          .fill(CoastalPalette.surface)
      )
      .overlay(
        RoundedRectangle(cornerRadius: CoastalMetrics.controlRadius, style: .continuous)
          .strokeBorder(
            focused ? CoastalPalette.fjordTeal : CoastalPalette.hairline,
            lineWidth: focused ? 1.5 : 1
          )
      )
    }
  }

  private var inputMinHeight: CGFloat {
    #if os(iOS)
    CoastalMetrics.minTouchTarget
    #else
    32
    #endif
  }

  private var inputVerticalPadding: CGFloat {
    #if os(iOS)
    8
    #else
    5
    #endif
  }

  @ViewBuilder
  private var inputTextField: some View {
    let field = TextField(
      resolvedAccessibilityLabel,
      text: Binding(
        get: { draft ?? coastalDecimalText(value, places) },
        set: { applyEdit($0) }
      )
    )
    .textFieldStyle(.plain)
    .focused($focused)
    .multilineTextAlignment(.trailing)
    .font(.system(.body, design: .rounded).weight(.medium))
    .monospacedDigit()
    .foregroundStyle(CoastalPalette.ink)
    .onChange(of: focused) { _, isFocused in
      if !isFocused { draft = nil }
    }
    .onSubmit { draft = nil }
    .accessibilityLabel(resolvedAccessibilityLabel)
    .accessibilityValue(accessibleFormattedValue)
    #if os(macOS)
    .help("Range \(coastalDecimalText(range.lowerBound, places)) to \(coastalDecimalText(range.upperBound, places))")
    #endif

    #if os(iOS)
    field
      .keyboardType(places == 0 ? .numberPad : .decimalPad)
      .textInputAutocapitalization(.never)
      .autocorrectionDisabled()
    #else
    field
    #endif
  }

  private var accessibleFormattedValue: String {
    let core = coastalDecimalText(value, places)
    return "\(prefix ?? "")\(core)\(suffix ?? "")"
  }

  private func applyEdit(_ raw: String) {
    let clean = raw
      .replacingOccurrences(of: ",", with: "")
      .replacingOccurrences(of: "$", with: "")
      .trimmingCharacters(in: .whitespaces)
    let parts = clean.split(separator: ".", omittingEmptySubsequences: false)
    guard
      clean.count <= 17,
      parts.count <= (places == 0 ? 1 : 2),
      parts.count < 2 || parts[1].count <= places,
      clean.enumerated().allSatisfy({ index, ch in
        ch.isNumber || ch == "." || (index == 0 && ch == "-" && range.lowerBound < 0)
      })
    else { return }

    let multiplier = pow(10.0, Double(places))
    let parsed = (Double(clean) ?? 0) * multiplier
    guard parsed.isFinite, abs(parsed) <= 1e14 else { return }
    let converted = Int(parsed.rounded())
    guard converted <= range.upperBound, converted >= min(0, range.lowerBound) else {
      return
    }
    value = max(range.lowerBound, converted)
    draft = clean
  }
}

/// Cross-platform USD dollar-and-cents editor backed by integer cents.
public struct CoastalAmountField: View {
  public let title: String
  @Binding public var cents: Int
  public var range: ClosedRange<Int>
  public var accessibilityName: String?

  public init(
    _ title: String,
    cents: Binding<Int>,
    range: ClosedRange<Int> = 0...999_999_999,
    accessibilityName: String? = nil
  ) {
    self.title = title
    _cents = cents
    self.range = range
    self.accessibilityName = accessibilityName
  }

  public init(
    _ title: String,
    _ cents: Binding<Int>,
    range: ClosedRange<Int> = 0...999_999_999,
    accessibilityName: String? = nil
  ) {
    self.init(title, cents: cents, range: range, accessibilityName: accessibilityName)
  }

  public var body: some View {
    CoastalDecimalField(
      title,
      value: $cents,
      places: 2,
      range: range,
      prefix: "$",
      accessibilityName: accessibilityName
    )
  }
}

// MARK: - CoastalNoticeBanner

/// Calm, dismissible feedback banner for status confirmations, simulation notices, and warnings.
public struct CoastalNoticeBanner: View {
  public let message: String
  public var icon: String
  public var tone: CoastalBadge.Tone
  public var onDismiss: (() -> Void)?

  public init(
    _ message: String,
    icon: String = "checkmark.circle.fill",
    tone: CoastalBadge.Tone = .teal,
    onDismiss: (() -> Void)? = nil
  ) {
    self.message = message
    self.icon = icon
    self.tone = tone
    self.onDismiss = onDismiss
  }

  public var body: some View {
    HStack(spacing: 10) {
      Image(systemName: icon)
        .font(.system(size: 15, weight: .semibold))
        .foregroundStyle(tone.foreground)
        .accessibilityHidden(true)

      Text(message)
        .font(.subheadline.weight(.medium))
        .foregroundStyle(CoastalPalette.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)

      if let onDismiss {
        Button {
          onDismiss()
        } label: {
          Image(systemName: "xmark")
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(CoastalPalette.inkSecondary)
            .frame(width: dismissHitSize, height: dismissHitSize)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Dismiss notice")
      }
    }
    .padding(.horizontal, 14)
    .padding(.vertical, 10)
    .background(
      RoundedRectangle(cornerRadius: 12, style: .continuous)
        .fill(tone.background)
    )
    .overlay(
      RoundedRectangle(cornerRadius: 12, style: .continuous)
        .strokeBorder(tone.border, lineWidth: 1)
    )
    .transition(.move(edge: .top).combined(with: .opacity))
  }

  private var dismissHitSize: CGFloat {
    #if os(iOS)
    36
    #else
    24
    #endif
  }
}

// MARK: - CoastalEmptyState

/// Helpful empty state with a sea-glass icon medallion, explanation, and optional primary action.
public struct CoastalEmptyState: View {
  public let icon: String
  public let title: String
  public let message: String
  public var actionTitle: String?
  public var action: (() -> Void)?

  public init(
    icon: String,
    title: String,
    message: String,
    actionTitle: String? = nil,
    action: (() -> Void)? = nil
  ) {
    self.icon = icon
    self.title = title
    self.message = message
    self.actionTitle = actionTitle
    self.action = action
  }

  public var body: some View {
    VStack(spacing: 12) {
      Image(systemName: icon)
        .font(.system(size: 24, weight: .semibold))
        .foregroundStyle(CoastalPalette.fjordTeal)
        .frame(width: 52, height: 52)
        .background(CoastalPalette.surfaceTint, in: Circle())
        .overlay(
          Circle().strokeBorder(CoastalPalette.fjordTeal.opacity(0.22), lineWidth: 1)
        )
        .accessibilityHidden(true)

      VStack(spacing: 4) {
        Text(title)
          .font(.headline.weight(.semibold))
          .foregroundStyle(CoastalPalette.ink)
          .multilineTextAlignment(.center)
        Text(message)
          .font(.subheadline)
          .foregroundStyle(CoastalPalette.inkSecondary)
          .multilineTextAlignment(.center)
          .frame(maxWidth: 320)
      }

      if let actionTitle, let action {
        Button(actionTitle, action: action)
          .buttonStyle(CoastalPrimaryButtonStyle())
          .padding(.top, 4)
      }
    }
    .frame(maxWidth: .infinity)
    .padding(.vertical, 28)
    .padding(.horizontal, 20)
  }
}

// MARK: - Tactile Pill Button Styles

/// Primary pill CTA styled in signature Puffin Coral (or an optional semantic accent).
public struct CoastalPrimaryButtonStyle: ButtonStyle {
  public var tint: Color
  public var compact: Bool

  public init(tint: Color = CoastalPalette.puffinCoral, compact: Bool = false) {
    self.tint = tint
    self.compact = compact
  }

  public func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(compact ? .caption.weight(.semibold) : .subheadline.weight(.semibold))
      .foregroundStyle(Color.white)
      .padding(.horizontal, compact ? 12 : 16)
      .padding(.vertical, verticalPadding)
      .frame(minHeight: minHeight)
      .background(
        Capsule(style: .continuous)
          .fill(tint.opacity(configuration.isPressed ? 0.84 : 1.0))
      )
      .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
      .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
  }

  private var verticalPadding: CGFloat {
    if compact { return 6 }
    #if os(iOS)
    return 10
    #else
    return 7
    #endif
  }

  private var minHeight: CGFloat {
    if compact {
      #if os(iOS)
      return 36
      #else
      return 28
      #endif
    }
    #if os(iOS)
    return CoastalMetrics.minTouchTarget
    #else
    return 32
    #endif
  }
}

/// Secondary crisp hairline pill button for quiet ledger actions.
public struct CoastalSecondaryButtonStyle: ButtonStyle {
  public var compact: Bool

  public init(compact: Bool = false) {
    self.compact = compact
  }

  public func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(compact ? .caption.weight(.semibold) : .subheadline.weight(.semibold))
      .foregroundStyle(CoastalPalette.ink)
      .padding(.horizontal, compact ? 12 : 14)
      .padding(.vertical, compact ? 6 : 8)
      .frame(minHeight: minHeight)
      .background(
        Capsule(style: .continuous)
          .fill(configuration.isPressed ? CoastalPalette.surfaceSecondary : CoastalPalette.surface)
      )
      .overlay(
        Capsule(style: .continuous)
          .strokeBorder(CoastalPalette.hairline, lineWidth: 1)
      )
      .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
      .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
  }

  private var minHeight: CGFloat {
    if compact {
      #if os(iOS)
      return 36
      #else
      return 28
      #endif
    }
    #if os(iOS)
    return CoastalMetrics.minTouchTarget
    #else
    return 32
    #endif
  }
}
