import SwiftUI

// MARK: Buttons

struct PuffinButton: ButtonStyle {
  enum Kind { case primary, secondary, quiet, danger }
  var kind = Kind.primary
  var compact = false
  var wide = false
  var tone = Tone.beak
  func makeBody(configuration: Configuration) -> some View {
    Face(style: self, label: configuration.label, pressed: configuration.isPressed)
  }
  private struct Face<Label: View>: View {
    let style: PuffinButton
    let label: Label
    let pressed: Bool
    @Environment(\.deck) private var deck
    @Environment(\.isEnabled) private var enabled
    var body: some View {
      let touch = deck != .desk
      let height: CGFloat = touch ? (style.compact ? 38 : 50) : (style.compact ? 26 : 34)
      let shape = RoundedRectangle(cornerRadius: touch ? 15 : 10, style: .continuous)
      label
        .font(
          .system(touch && !style.compact ? .body : .subheadline, design: .rounded).weight(.semibold)
        )
        .lineLimit(1).minimumScaleFactor(0.8)
        .padding(.horizontal, style.compact ? 12 : 18)
        .frame(maxWidth: style.wide ? .infinity : nil, minHeight: height)
        .foregroundStyle(foreground)
        .background(shape.fill(background))
        .overlay(shape.strokeBorder(border, lineWidth: 1))
        .contentShape(shape)
        .opacity(enabled ? 1 : 0.45)
        .scaleEffect(pressed ? 0.97 : 1)
        .animation(.snappy(duration: 0.18), value: pressed)
    }
    private var foreground: Color {
      switch style.kind {
      case .primary: Palette.onAction
      case .secondary, .quiet: style.tone == .beak ? Palette.ink : style.tone.ink
      case .danger: Tone.coral.ink
      }
    }
    private var background: Color {
      switch style.kind {
      case .primary: style.tone == .beak ? Palette.action : style.tone.fill
      case .secondary: Palette.raised
      case .quiet: pressed ? Palette.well : .clear
      case .danger: Tone.coral.wash
      }
    }
    private var border: Color {
      switch style.kind {
      case .secondary: Palette.line
      case .danger: Tone.coral.fill.opacity(0.3)
      default: .clear
      }
    }
  }
}
extension ButtonStyle where Self == PuffinButton {
  static var puffin: PuffinButton { PuffinButton() }
  static func puffin(
    _ kind: PuffinButton.Kind, compact: Bool = false, wide: Bool = false, tone: Tone = .beak
  ) -> PuffinButton {
    PuffinButton(kind: kind, compact: compact, wide: wide, tone: tone)
  }
}

// A round icon button with a comfortable touch target.
struct IconButton: View {
  let icon: String
  let label: String
  var tone = Tone.neutral
  var filled = true
  let action: () -> Void
  @Environment(\.deck) private var deck
  init(_ icon: String, label: String, tone: Tone = .neutral, filled: Bool = true, action: @escaping () -> Void) {
    self.icon = icon
    self.label = label
    self.tone = tone
    self.filled = filled
    self.action = action
  }
  var body: some View {
    let side: CGFloat = deck == .desk ? 30 : 44
    Button(action: action) {
      Image(systemName: icon).font(.system(deck == .desk ? .subheadline : .body, weight: .semibold))
        .foregroundStyle(tone == .neutral ? Palette.ink : tone.ink)
        .frame(width: side, height: side)
        .background(Circle().fill(filled ? Palette.raised : .clear))
        .overlay(Circle().strokeBorder(filled ? Palette.line : .clear, lineWidth: 1))
        .contentShape(Circle())
    }
    .buttonStyle(.plain).accessibilityLabel(label)
    #if os(macOS)
      .help(label)
    #endif
  }
}

// MARK: Chips and stamps

struct Chip: View {
  enum Style { case soft, solid, outline, dashed }
  let text: String
  var icon: String?
  var tone = Tone.neutral
  var style = Style.soft
  init(_ text: String, icon: String? = nil, tone: Tone = .neutral, style: Style = .soft) {
    self.text = text
    self.icon = icon
    self.tone = tone
    self.style = style
  }
  var body: some View {
    let shape = RoundedRectangle(cornerRadius: Radius.chip, style: .continuous)
    HStack(spacing: 4) {
      if let icon { Image(systemName: icon).font(.caption2.weight(.bold)) }
      Text(text).lineLimit(1)
    }
    .font(.system(.caption, design: .rounded).weight(.semibold))
    .padding(.horizontal, 8).padding(.vertical, 4)
    .foregroundStyle(style == .solid ? tone.onFill : tone.ink)
    .background(shape.fill(style == .solid ? tone.fill : style == .soft ? tone.wash : .clear))
    .overlay {
      if style == .outline || style == .dashed {
        shape.strokeBorder(
          tone.fill.opacity(0.7),
          style: StrokeStyle(lineWidth: 1, dash: style == .dashed ? [3, 3] : []))
      }
    }
  }
}

// Every simulated bank or sync surface carries this label.
struct SimBadge: View {
  var text = "Simulated"
  var body: some View {
    Chip(text, icon: "testtube.2", tone: .dusk, style: .outline)
      .accessibilityLabel("\(text). No real bank or account is contacted.")
  }
}

// An inked rubber stamp for a state that has just been decided.
struct Stamp: View {
  let text: String
  var tone = Tone.kelp
  init(_ text: String, tone: Tone = .kelp) {
    self.text = text
    self.tone = tone
  }
  var body: some View {
    Text(text.uppercased()).font(.system(.caption2, design: .rounded).weight(.heavy)).tracking(1.2)
      .foregroundStyle(tone.ink).padding(.horizontal, 7).padding(.vertical, 3)
      .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(tone.ink.opacity(0.8), lineWidth: 1.5))
      .padding(2)
      .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(tone.ink.opacity(0.35), lineWidth: 1))
      .rotationEffect(.degrees(-5))
  }
}

// MARK: Money and number entry

func parseCents(_ text: String) -> Int? {
  let str = text.trimmingCharacters(in: .whitespacesAndNewlines)
    .replacingOccurrences(of: "$", with: "").replacingOccurrences(of: ",", with: "")
    .replacingOccurrences(of: "−", with: "-")
  guard str.range(of: "^-?[0-9]{1,7}([.][0-9]{0,2})?$", options: .regularExpression) != nil,
    let n = Double(str)
  else { return nil }
  return Int((n * 100).rounded())
}
func rawCents(_ n: Int) -> String { n == 0 ? "" : String(format: "%.2f", Double(n) / 100) }
func decimalText(_ n: Int, _ places: Int = 2) -> String {
  String(format: "%.*f", places, Double(n) / pow(10, Double(places)))
}
// The same value with thousands separators, for money at rest: 1,650.00.
func groupedText(_ n: Int, _ places: Int = 2) -> String {
  let plain = decimalText(abs(n), places)
  let parts = plain.split(separator: ".", omittingEmptySubsequences: false)
  var whole = ""
  for (i, digit) in (parts.first ?? "0").reversed().enumerated() {
    if i > 0 && i % 3 == 0 { whole.append(",") }
    whole.append(digit)
  }
  let head = (n < 0 ? "-" : "") + String(whole.reversed())
  return parts.count > 1 ? head + "." + parts[1] : head
}

// A labeled value in a soft well. The base for every form control.
struct Field<Content: View>: View {
  let label: String
  var hint: String?
  @ViewBuilder var content: Content
  init(_ label: String, hint: String? = nil, @ViewBuilder content: () -> Content) {
    self.label = label
    self.hint = hint
    self.content = content()
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      if !label.isEmpty {
        Text(label).font(.system(.footnote, design: .rounded).weight(.semibold))
          .foregroundStyle(Palette.ink2)
      }
      content.padding(.horizontal, 12).frame(minHeight: FieldMetrics.height)
        .background(
          RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Palette.well)
        )
        .overlay(
          RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Palette.line))
      if let hint {
        Text(hint).font(Typo.small).foregroundStyle(Palette.ink2)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }
}
enum FieldMetrics {
  #if os(macOS)
    static let height: CGFloat = 34
  #else
    static let height: CGFloat = 48
  #endif
}

struct TextEntry: View {
  let label: String
  @Binding var text: String
  var prompt = ""
  var hint: String?
  init(_ label: String, text: Binding<String>, prompt: String = "", hint: String? = nil) {
    self.label = label
    _text = text
    self.prompt = prompt
    self.hint = hint
  }
  var body: some View {
    Field(label, hint: hint) {
      TextField(label, text: $text, prompt: Text(prompt)).textFieldStyle(.plain)
        .font(.body).foregroundStyle(Palette.ink).accessibilityLabel(label)
    }
  }
}

// Whole or fixed-decimal numbers kept as integers: cents, basis points,
// millionths of a share. Typing never produces a value outside the range.
struct NumberField: View {
  let label: String
  @Binding var value: Int
  var places = 0
  var range = 0...999_999_999
  var prefix: String?
  var suffix: String?
  var hint: String?
  @State private var draft: String?
  @FocusState private var focused: Bool
  init(
    _ label: String, value: Binding<Int>, places: Int = 0, range: ClosedRange<Int> = 0...999_999_999,
    prefix: String? = nil, suffix: String? = nil, hint: String? = nil
  ) {
    self.label = label
    _value = value
    self.places = places
    self.range = range
    self.prefix = prefix
    self.suffix = suffix
    self.hint = hint
  }
  var body: some View {
    Field(label, hint: hint) {
      HStack(spacing: 4) {
        if let prefix { Text(prefix).foregroundStyle(Palette.ink2) }
        TextField(
          label,
          text: Binding(
            get: {
              draft ?? (prefix == "$" && !focused
                ? groupedText(value, places) : decimalText(value, places))
            },
            set: { typed in
              let clean = typed.replacingOccurrences(of: ",", with: "")
                .replacingOccurrences(of: "$", with: "").replacingOccurrences(of: "−", with: "-")
              let parts = clean.split(separator: ".", omittingEmptySubsequences: false)
              guard clean.count <= 17, parts.count <= (places == 0 ? 1 : 2),
                parts.count < 2 || parts[1].count <= places,
                clean.enumerated().allSatisfy({ i, c in
                  c.isNumber || c == "." || (i == 0 && c == "-" && range.lowerBound < 0)
                })
              else { return }
              let scaled = (Double(clean) ?? 0) * pow(10, Double(places))
              guard abs(scaled) <= 1e14 else { return }
              let converted = Int(scaled.rounded())
              guard converted <= range.upperBound, converted >= min(0, range.lowerBound) else {
                return
              }
              value = max(range.lowerBound, converted)
              draft = clean
            })
        )
        .textFieldStyle(.plain).focused($focused).multilineTextAlignment(.trailing)
        .font(Typo.round(.body, .medium)).monospacedDigit().foregroundStyle(Palette.ink)
        #if os(iOS)
          .keyboardType(places == 0 && range.lowerBound >= 0 ? .numberPad : .decimalPad)
        #endif
        .onChange(of: focused) { _, on in if !on { draft = nil } }
        .onSubmit { draft = nil }
        .accessibilityLabel(label)
        if let suffix { Text(suffix).foregroundStyle(Palette.ink2) }
      }
    }
  }
}

struct AmountField: View {
  let label: String
  @Binding var cents: Int
  var allowNegative = false
  var hint: String?
  init(_ label: String, cents: Binding<Int>, allowNegative: Bool = false, hint: String? = nil) {
    self.label = label
    _cents = cents
    self.allowNegative = allowNegative
    self.hint = hint
  }
  var body: some View {
    NumberField(
      label, value: $cents, places: 2,
      range: (allowNegative ? -999_999_999 : 0)...999_999_999, prefix: "$", hint: hint)
  }
}

struct ToggleRow: View {
  let title: String
  var subtitle: String?
  @Binding var isOn: Bool
  var tone = Tone.beak
  init(_ title: String, subtitle: String? = nil, isOn: Binding<Bool>, tone: Tone = .beak) {
    self.title = title
    self.subtitle = subtitle
    _isOn = isOn
    self.tone = tone
  }
  // The switch always sits at the trailing edge, on the Mac as on iPhone.
  var body: some View {
    HStack(alignment: .center, spacing: 12) {
      VStack(alignment: .leading, spacing: 2) {
        Text(title).font(.body).foregroundStyle(Palette.ink)
        if let subtitle {
          Text(subtitle).font(Typo.small).foregroundStyle(Palette.ink2)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      .accessibilityHidden(true)
      Spacer(minLength: 8)
      Toggle(title, isOn: $isOn).labelsHidden().toggleStyle(.switch).tint(tone.fill)
        .accessibilityLabel(title).accessibilityHint(subtitle ?? "")
    }
    .frame(minHeight: FieldMetrics.height - 8)
    .contentShape(Rectangle())
  }
}

struct DateRow: View {
  let title: String
  @Binding var date: Date
  var range = snapshot...horizon
  init(_ title: String, date: Binding<Date>, range: ClosedRange<Date> = snapshot...horizon) {
    self.title = title
    _date = date
    self.range = range
  }
  var body: some View {
    Field(title) {
      HStack {
        Text(date.long).foregroundStyle(Palette.ink).lineLimit(1).minimumScaleFactor(0.8)
        Spacer()
        DatePicker(title, selection: $date, in: range, displayedComponents: .date).labelsHidden()
      }
    }
  }
}

// A menu-backed choice presented like the other fields.
struct ChoiceField<Value: Hashable>: View {
  let label: String
  @Binding var selection: Value
  let options: [(value: Value, title: String)]
  var hint: String?
  init(
    _ label: String, selection: Binding<Value>, options: [(value: Value, title: String)],
    hint: String? = nil
  ) {
    self.label = label
    _selection = selection
    self.options = options
    self.hint = hint
  }
  var body: some View {
    Field(label, hint: hint) {
      Menu {
        Picker(label, selection: $selection) {
          ForEach(options, id: \.value) { Text($0.title).tag($0.value) }
        }.pickerStyle(.inline).labelsHidden()
      } label: {
        HStack {
          Text(options.first { $0.value == selection }?.title ?? "Choose")
            .foregroundStyle(Palette.ink).lineLimit(1)
          Spacer()
          Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.semibold))
            .foregroundStyle(Palette.ink2)
        }.contentShape(Rectangle())
      }
      .buttonStyle(.plain).accessibilityLabel(label)
    }
  }
}

// MARK: Sheets

struct SheetAction {
  var title: String
  var enabled = true
  var closes = true
  var action: () -> Void
  init(_ title: String, enabled: Bool = true, closes: Bool = true, action: @escaping () -> Void) {
    self.title = title
    self.enabled = enabled
    self.closes = closes
    self.action = action
  }
}

// One frame for every editor. On the Mac it is a sized dialog with the
// actions at the bottom right. On touch devices the main action sits at the
// bottom edge, within reach of a thumb.
struct SheetScaffold<Content: View>: View {
  let title: String
  var subtitle: String?
  var icon: String?
  var tone = Tone.beak
  var width: CGFloat = 520
  var primary: SheetAction?
  var destructive: SheetAction?
  var cancel = "Cancel"
  @ViewBuilder var content: Content
  @Environment(\.dismiss) private var dismiss
  @Environment(\.deck) private var deck
  init(
    _ title: String, subtitle: String? = nil, icon: String? = nil, tone: Tone = .beak,
    width: CGFloat = 520, primary: SheetAction? = nil, destructive: SheetAction? = nil,
    cancel: String = "Cancel", @ViewBuilder content: () -> Content
  ) {
    self.title = title
    self.subtitle = subtitle
    self.icon = icon
    self.tone = tone
    self.width = width
    self.primary = primary
    self.destructive = destructive
    self.cancel = cancel
    self.content = content()
  }
  var body: some View {
    VStack(spacing: 0) {
      header.padding(.horizontal, pad).padding(.top, pad).padding(.bottom, Space.m)
      if deck == .desk {
        ViewThatFits(in: .vertical) {
          stack.padding(.horizontal, pad).padding(.bottom, Space.m)
          ScrollView { stack.padding(.horizontal, pad).padding(.bottom, Space.m) }
        }.frame(maxHeight: 600)
      } else {
        ScrollView { stack.padding(.horizontal, pad).padding(.bottom, Space.l) }
          .scrollDismissesKeyboard(.interactively)
      }
      footer
    }
    .frame(width: deck == .desk ? width : nil)
    .frame(maxWidth: .infinity, maxHeight: deck == .desk ? nil : .infinity, alignment: .top)
    .background(Palette.paper.ignoresSafeArea())
    .presentationBackground(Palette.paper)
    .presentationDragIndicator(.visible)
    // A container, so a sheet's own identifier names the sheet and leaves the
    // identifiers of its buttons alone.
    .accessibilityElement(children: .contain)
  }
  private var pad: CGFloat { deck == .desk ? 24 : 20 }
  private var stack: some View {
    VStack(alignment: .leading, spacing: Space.m + 2) { content }
      .frame(maxWidth: .infinity, alignment: .leading)
  }
  private var header: some View {
    HStack(alignment: .top, spacing: Space.m) {
      if let icon { IconTile(icon, tone: tone, size: 40) }
      VStack(alignment: .leading, spacing: 3) {
        Text(title).font(Typo.serif(.title2, .bold)).foregroundStyle(Palette.ink)
          .accessibilityAddTraits(.isHeader)
        if let subtitle {
          Text(subtitle).font(Typo.note).foregroundStyle(Palette.ink2)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      Spacer(minLength: Space.s)
      if deck != .desk {
        IconButton("xmark", label: cancel) { dismiss() }.accessibilityIdentifier("sheet.cancel")
      }
    }
  }
  @ViewBuilder private var footer: some View {
    if deck == .desk {
      HStack(spacing: Space.s) {
        if let destructive {
          Button(destructive.title) { run(destructive) }.buttonStyle(.puffin(.danger))
            .disabled(!destructive.enabled).accessibilityIdentifier("sheet.destructive")
        }
        Spacer()
        Button(primary == nil ? "Done" : cancel) { dismiss() }.buttonStyle(.puffin(.secondary))
          .keyboardShortcut(.cancelAction).accessibilityIdentifier("sheet.cancel")
        if let primary {
          Button(primary.title) { run(primary) }.buttonStyle(.puffin(.primary))
            .keyboardShortcut(.defaultAction).disabled(!primary.enabled)
            .accessibilityIdentifier("sheet.primary")
        }
      }
      .padding(.horizontal, pad).padding(.vertical, Space.m + 2)
      .background(Palette.paperDeep.opacity(0.6))
      .overlay(alignment: .top) { Hairline() }
    } else if primary != nil || destructive != nil {
      VStack(spacing: Space.s) {
        if let primary {
          Button(primary.title) { run(primary) }.buttonStyle(.puffin(.primary, wide: true))
            .disabled(!primary.enabled).accessibilityIdentifier("sheet.primary")
        }
        if let destructive {
          Button(destructive.title) { run(destructive) }
            .buttonStyle(.puffin(.danger, compact: true, wide: true)).disabled(!destructive.enabled)
            .accessibilityIdentifier("sheet.destructive")
        }
      }
      .padding(.horizontal, pad).padding(.top, Space.m).padding(.bottom, Space.s)
      .background(Palette.paper)
      .overlay(alignment: .top) { Hairline() }
    }
  }
  private func run(_ item: SheetAction) {
    item.action()
    if item.closes { dismiss() }
  }
}
