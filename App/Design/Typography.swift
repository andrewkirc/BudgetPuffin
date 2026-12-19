import SwiftUI

// Three voices. Serif for the sentence that tells you where you stand,
// rounded tabular numerals for money, and the system face for everything else.
enum Typo {
  static func serif(_ style: Font.TextStyle, _ weight: Font.Weight = .semibold) -> Font {
    .system(style, design: .serif).weight(weight)
  }
  static func round(_ style: Font.TextStyle, _ weight: Font.Weight = .semibold) -> Font {
    .system(style, design: .rounded).weight(weight)
  }
  static let narrative = Font.system(.title2, design: .serif).weight(.medium)
  static let pageTitle = Font.system(.largeTitle, design: .serif).weight(.bold)
  static let cardTitle = Font.system(.headline, design: .rounded).weight(.semibold)
  static let body = Font.system(.body)
  static let note = Font.system(.subheadline)
  static let small = Font.system(.footnote)
}

// Small capitals label used above sections, like a specimen tag.
struct Overline: View {
  let text: String
  var tone = Tone.neutral
  init(_ text: String, tone: Tone = .neutral) {
    self.text = text
    self.tone = tone
  }
  var body: some View {
    Text(text.uppercased()).font(.system(.caption, design: .rounded).weight(.bold)).tracking(0.9)
      .foregroundStyle(tone == .neutral ? Palette.ink3 : tone.ink)
      .accessibilityAddTraits(.isHeader)
  }
}

// Money, always in tabular rounded digits. Large sizes shrink the cents so the
// dollars read first.
struct Money: View {
  enum Size { case hero, large, title, body, small }
  enum Sign { case auto, always, none }
  let cents: Int
  var size = Size.body
  var tone: Tone?
  var sign = Sign.auto
  var weight: Font.Weight?
  @ScaledMetric(relativeTo: .largeTitle) private var heroSize: CGFloat = 58
  @ScaledMetric(relativeTo: .title) private var largeSize: CGFloat = 34
  init(
    _ cents: Int, size: Size = .body, tone: Tone? = nil, sign: Sign = .auto,
    weight: Font.Weight? = nil
  ) {
    self.cents = cents
    self.size = size
    self.tone = tone
    self.sign = sign
    self.weight = weight
  }
  private var prefix: String {
    switch sign {
    case .none: ""
    case .auto: cents < 0 ? "−" : ""
    case .always: cents < 0 ? "−" : cents > 0 ? "+" : ""
    }
  }
  private var dollars: String { (abs(cents) / 100).formatted(.number.grouping(.automatic)) }
  private var fraction: String { String(format: ".%02d", abs(cents) % 100) }
  private var color: Color { tone?.ink ?? Palette.ink }
  var body: some View {
    Group {
      switch size {
      case .hero: split(heroSize, .bold)
      case .large: split(largeSize, .bold)
      case .title: flat(Typo.round(.title3, weight ?? .semibold))
      case .body: flat(Typo.round(.body, weight ?? .medium))
      case .small: flat(Typo.round(.footnote, weight ?? .medium))
      }
    }
    .monospacedDigit().foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.6)
    .contentTransition(.numericText(value: Double(cents)))
    .animation(.snappy(duration: 0.45), value: cents)
    .accessibilityLabel(Text(prefix + abs(cents).usd))
  }
  private func split(_ points: CGFloat, _ heavy: Font.Weight) -> some View {
    let big = Font.system(size: points, weight: weight ?? heavy, design: .rounded)
    let little = Font.system(size: points * 0.46, weight: .semibold, design: .rounded)
    return
      (Text(prefix + "$").font(little).baselineOffset(points * 0.36)
      + Text(dollars).font(big)
      + Text(fraction).font(little).baselineOffset(points * 0.36))
  }
  private func flat(_ font: Font) -> some View {
    Text(prefix + "$" + dollars + fraction).font(font)
  }
}

// The sentence at the top of a page. Plain words with the figures picked out.
struct Narrative: View {
  enum Part {
    case t(String)
    case f(String, Tone)
  }
  let parts: [Part]
  var font = Typo.narrative
  init(_ parts: [Part], font: Font = Typo.narrative) {
    self.parts = parts
    self.font = font
  }
  var body: some View {
    parts.reduce(Text("")) { text, part in
      switch part {
      case .t(let s): text + Text(s).foregroundStyle(Palette.ink)
      case .f(let s, let tone): text + Text(s).fontWeight(.bold).foregroundStyle(tone.ink)
      }
    }
    .font(font).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
  }
}

extension Int {
  // Whole dollars for tight places such as chart axes.
  var dollars: String {
    (Double(self) / 100).formatted(
      .currency(code: "USD").precision(.fractionLength(0)).locale(Locale(identifier: "en_US")))
  }
  // Thousands and millions for large long-view figures.
  var compact: String {
    let value = Double(self) / 100
    let magnitude = abs(value)
    let sign = value < 0 ? "−" : ""
    if magnitude >= 1_000_000 { return sign + String(format: "$%.2fM", magnitude / 1_000_000) }
    if magnitude >= 10_000 { return sign + String(format: "$%.0fK", magnitude / 1000) }
    return dollars
  }
}
extension Date {
  var weekdayName: String { formatted(.dateTime.weekday(.wide)) }
  var long: String { formatted(.dateTime.weekday(.wide).month(.wide).day()) }
  var monthDay: String { formatted(.dateTime.month(.abbreviated).day()) }
  var shortWeekday: String { formatted(.dateTime.weekday(.abbreviated)) }
  // Days from the demo day, in words.
  var away: String {
    let n = cal.dateComponents([.day], from: snapshot, to: self).day ?? 0
    switch n {
    case 0: return "today"
    case 1: return "tomorrow"
    case 2...13: return "in \(n) days"
    case 14...: return "in \(n / 7) weeks"
    default: return "\(-n) days ago"
    }
  }
}
