// SPDX-License-Identifier: MPL-2.0
import SwiftUI

// Small pieces every page shares, so forms and empty pages behave the same way.

// Forms sit on the same paper as the pages behind them.
struct PaperForm<Content: View>: View {
  @ViewBuilder let content: () -> Content
  var body: some View {
    Form {
      #if os(iOS)
        content().listRowBackground(Color.panel)
      #else
        content()
      #endif
    }.formStyle(.grouped).scrollContentBackground(.hidden).background(Color.paper)
      .presentationBackground(Color.paper).environment(\.inForm, true)
  }
}
extension EnvironmentValues {
  // A field in a form has no box of its own on Mac.
  @Entry fileprivate var inForm = false
}

// Outside a form, the Mac puts a value right beside its label. This lines values up at the
// right edge, as iPhone and iPad already do.
private struct EdgeToEdge: LabeledContentStyle {
  func makeBody(configuration: Configuration) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 8) {
      configuration.label
      Spacer(minLength: 0)
      configuration.content
    }
  }
}
extension View {
  func valuesAtEdge() -> some View {
    #if os(macOS)
      labeledContentStyle(EdgeToEdge())
    #else
      self
    #endif
  }
}

// Text boxes in the app's own colors. The system style turns black in dark mode on iPhone.
struct PaperFieldStyle: TextFieldStyle {
  func _body(configuration: TextField<Self._Label>) -> some View {
    #if os(iOS)
      configuration.textFieldStyle(.plain).padding(.horizontal, 11).padding(.vertical, 9)
        .background(Color.paper, in: RoundedRectangle(cornerRadius: 9))
        .overlay { RoundedRectangle(cornerRadius: 9).stroke(Color.subtle.opacity(0.35)) }
    #else
      configuration.textFieldStyle(.roundedBorder)
    #endif
  }
}
extension TextFieldStyle where Self == PaperFieldStyle {
  static var paper: PaperFieldStyle { PaperFieldStyle() }
}

// A labeled dollar amount with the right keypad and a reason when it can't be used.
struct MoneyField: View {
  let title: String
  @Binding var text: String
  var note: String?
  var allowsNegative = false
  var allowsZero = true
  @FocusState private var focused: Bool
  @Environment(\.inForm) private var inForm

  init(
    _ title: String, text: Binding<String>, note: String? = nil, allowsNegative: Bool = false,
    allowsZero: Bool = true
  ) {
    self.title = title
    _text = text
    self.note = note
    self.allowsNegative = allowsNegative
    self.allowsZero = allowsZero
  }

  private func addCommas() {
    guard !focused, let cents = parse(text), cents.magnitude >= 100_000 else { return }
    let tidy = grouped(cents)
    if tidy != text { text = tidy }
  }

  private var problem: String? {
    guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
    guard let cents = parse(text) else { return "Enter an amount such as 1,250.50." }
    if cents < 0 && !allowsNegative {
      return allowsZero ? "Enter zero or a positive amount." : "Enter an amount above zero."
    }
    if cents == 0 && !allowsZero {
      return allowsNegative ? "Enter an amount other than zero." : "Enter an amount above zero."
    }
    return nil
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      LabeledContent {
        HStack(spacing: 3) {
          Text("$").foregroundStyle(Color.subtle).accessibilityHidden(true)
          TextField("", text: $text, prompt: Text("0.00"))
            .labelsHidden().multilineTextAlignment(.trailing).monospacedDigit()
            .focused($focused).accessibilityLabel(title)
            // Without a box around it, it grows with the amount, so the $ stays beside it.
            #if os(iOS)
              .keyboardType(allowsNegative ? .numbersAndPunctuation : .decimalPad)
              .fixedSize()
            #else
              .fixedSize(horizontal: inForm, vertical: false)
              .frame(minWidth: inForm ? nil : 90, maxWidth: inForm ? nil : 150)
            #endif
        }
      } label: {
        // The field has this name already. Mac would say it twice.
        Text(title).accessibilityHidden(true)
      }
      // An amount filled in for you gets commas. One being typed is left alone.
      .onChange(of: text, initial: true) { addCommas() }
      .onChange(of: focused) { addCommas() }
      // The whole row starts typing, since the amount itself can be small.
      .contentShape(Rectangle()).onTapGesture { focused = true }
      if let problem {
        Label(problem, systemImage: "exclamationmark.circle").font(.callout)
          .foregroundStyle(Color.coral)
      } else if let note {
        Text(note).font(.callout).foregroundStyle(Color.subtle)
      }
    }
  }
}

extension String {
  // A line can end with the dot between two facts, but never start with it. A range such as
  // "Dec 24–27" stays whole.
  var tied: String {
    replacingOccurrences(of: " · ", with: "\u{A0}· ")
      .replacingOccurrences(of: "–", with: "\u{2060}–\u{2060}")
  }
  // A label's last word keeps its unit beside it. One long word needs the whole line.
  var unitTied: String {
    split(separator: " ").count > 2 ? replacingOccurrences(of: " (", with: "\u{A0}(") : self
  }
}

// Labels on the left, switches in one column on the right, on every platform.
struct RowToggleStyle: ToggleStyle {
  func makeBody(configuration: Configuration) -> some View {
    HStack(spacing: 12) {
      configuration.label.accessibilityHidden(true)
      Spacer(minLength: 8)
      Toggle(isOn: configuration.$isOn) { configuration.label }
        .toggleStyle(.switch).labelsHidden()
    }
  }
}
extension ToggleStyle where Self == RowToggleStyle {
  static var row: RowToggleStyle { RowToggleStyle() }
}

// One sentence and one next step in place of a page of zeros.
struct PuffinEmptyState<Actions: View>: View {
  // Match the height of a taller card beside it.
  var fills = false
  let title: String
  let message: String
  @ViewBuilder var actions: () -> Actions

  var body: some View {
    VStack(spacing: 14) {
      Coast(portrait: true).frame(width: 104, height: 92)
        .background(Color.tide).clipShape(Circle())
      Text(title).font(.editorial(25)).multilineTextAlignment(.center)
        .accessibilityAddTraits(.isHeader)
      Text(message).foregroundStyle(Color.subtle).multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 430)
      actions().controlSize(.large).oneLine().frame(maxWidth: 430)
    }.padding(.vertical, 18).frame(maxWidth: .infinity, maxHeight: fills ? .infinity : nil).folio()
  }
}

extension View {
  // Put the cursor in a field as its page opens. Mac ignores this until the field is in the
  // window, one step after it appears.
  func startsTyping(_ focus: @escaping () -> Void) -> some View {
    onAppear { DispatchQueue.main.async(execute: focus) }
  }

  // Use inside the label of a small text or icon button, so a fingertip can hit it.
  // Say where the words sit when they line up with an edge.
  func tappable(_ words: Alignment = .center) -> some View {
    #if os(iOS)
      frame(minWidth: 44, minHeight: 44, alignment: words).contentShape(Rectangle())
    #else
      contentShape(Rectangle())
    #endif
  }

  // Use on the button when its larger target leaves too much space around the words.
  func closeTargetGap(_ gap: CGFloat = 8) -> some View {
    #if os(iOS)
      padding(.vertical, -gap)
    #else
      self
    #endif
  }
}

// Makes a quick change from any part of a page, with a message and an Undo.
struct ChangeAction {
  var run: (String, () -> Void) -> Void = { _, work in work() }
  func callAsFunction(_ message: String, _ work: () -> Void) { run(message, work) }
}

extension EnvironmentValues {
  @Entry var change = ChangeAction()
}

// Initials on a steady color, so a person looks the same on every page.
struct PersonBadge: View {
  let name: String
  let id: Int
  var size: CGFloat = 34
  @ScaledMetric(relativeTo: .body) private var scale = 1.0
  private static let colors = [
    Color.adaptive(0x00664F, 0x80E4BC), .adaptive(0x2F6690, 0x8FC7EE),
    .adaptive(0x8A5A12, 0xF9C574), .adaptive(0x7A3E78, 0xE3B4E1),
    .adaptive(0x9A3B52, 0xFFB0BF), .adaptive(0x4F5D1E, 0xCBDD8B),
  ]
  private var initials: String {
    let words = name.split(whereSeparator: \.isWhitespace)
    let letters = words.count > 1 ? words.prefix(2).compactMap(\.first) : Array(name.prefix(1))
    return String(letters).uppercased()
  }
  var body: some View {
    // Grow with large text, but stay small enough to sit beside a name.
    let size = size * min(scale, 1.6)
    return Text(initials)
      .font(.system(size: size * (initials.count > 1 ? 0.38 : 0.46), weight: .semibold))
      .foregroundStyle(Color.paper).frame(width: size, height: size)
      .background(Self.colors[abs(id) % Self.colors.count], in: Circle())
      .accessibilityHidden(true)
  }
}

// A one-tap choice. The check mark, not only the color, shows which is picked.
struct Chip: View {
  let title: String
  var person: TabPerson?
  var selected = false
  let action: () -> Void
  var body: some View {
    Button(action: action) {
      HStack(spacing: 7) {
        if let person {
          PersonBadge(name: person.name, id: person.tint, size: 24)
        }
        ShortName(title).font(.callout.weight(selected ? .semibold : .regular))
        if selected { Image(systemName: "checkmark").font(.caption.bold()).accessibilityHidden(true) }
      }
      .padding(.leading, person == nil ? 14 : 8).padding(.trailing, 14)
      #if os(iOS)
        .frame(minHeight: 44)
      #else
        .frame(minHeight: 34)
      #endif
      .foregroundStyle(selected ? Color.deep : Color.primary)
      .background(selected ? Color.tide : Color.panel, in: Capsule(style: .circular))
      .overlay(
        Capsule(style: .circular).strokeBorder(
          selected ? Color.inkAccent : .primary.opacity(0.18), lineWidth: selected ? 1.5 : 1))
      .contentShape(Capsule(style: .circular))
    }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
  }
}

// One thing to pick from a few, such as a purchase from the bank. It's a row, so a long name
// may wrap. The short word at the end says what picking it does.
struct PickButton: View {
  let verb: String
  let name: String
  let detail: String
  let action: () -> Void
  @Environment(\.dynamicTypeSize) private var type

  init(_ verb: String, _ name: String, detail: String, action: @escaping () -> Void) {
    self.verb = verb
    self.name = name
    self.detail = detail
    self.action = action
  }

  var body: some View {
    // Very large text puts the short word under the name.
    let large = type.isAccessibilitySize
    let layout =
      large
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
      : AnyLayout(HStackLayout(spacing: 12))
    Button(action: action) {
      layout {
        VStack(alignment: .leading, spacing: 2) {
          Text(name.tied).fontWeight(.medium).foregroundStyle(Color.primary)
          Text(detail.tied).font(.callout).monospacedDigit().foregroundStyle(Color.subtle)
        }.lineLimit(nil).fixedSize(horizontal: false, vertical: true)
        if !large { Spacer(minLength: 0) }
        Text(verb).fontWeight(.semibold).foregroundStyle(Color.inkAccent).lineLimit(1).fixedSize()
      }.multilineTextAlignment(.leading).padding(.horizontal, 14).padding(.vertical, 9)
        .frame(maxWidth: large ? .infinity : nil, minHeight: 44, alignment: .leading)
        .background(Color.rail, in: RoundedRectangle(cornerRadius: 12))
        .contentShape(RoundedRectangle(cornerRadius: 12))
    }.buttonStyle(.plain).accessibilityElement(children: .ignore)
      .accessibilityAddTraits(.isButton).accessibilityLabel("\(verb) \(name), \(detail)")
  }
}

// Puts a few choices across the whole width and shares out the spare room evenly, so a long
// one isn't squeezed to match a short one.
struct EvenRow: Layout {
  var spacing: CGFloat = 0

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
    let natural = sizes.reduce(0) { $0 + $1.width } + spacing * CGFloat(max(0, sizes.count - 1))
    let room = proposal.width.map { $0.isFinite ? $0 : natural } ?? natural
    return CGSize(width: room, height: sizes.map(\.height).max() ?? 0)
  }

  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    let widths = subviews.map { $0.sizeThatFits(.unspecified).width }
    let used = widths.reduce(0, +) + spacing * CGFloat(max(0, widths.count - 1))
    let extra = (bounds.width - used) / CGFloat(max(1, widths.count))
    var x = bounds.minX
    for (view, width) in zip(subviews, widths) {
      view.place(
        at: CGPoint(x: x, y: bounds.minY),
        proposal: ProposedViewSize(width: max(0, width + extra), height: bounds.height))
      x += width + extra + spacing
    }
  }
}

// Small tools or links of equal weight, such as the ones under a chart. Each keeps its icon
// and its own width, and flows onto the next line. Real actions go in a ButtonRow.
struct ToolRow<Content: View>: View {
  let content: Content
  init(@ViewBuilder content: () -> Content) { self.content = content() }

  var body: some View {
    Wrap { content }.labelStyle(Tight()).environment(\.yieldsIcons, true)
  }

  // Keeps the icon close, so two short tools share a line on the narrowest phone.
  private struct Tight: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
      HStack(spacing: 5) {
        configuration.icon
        configuration.title
      }
    }
  }
}

// Lines up chips and moves to the next row when one doesn't fit.
struct Wrap: Layout {
  var spacing: CGFloat = 8

  private struct Spot {
    var point: CGPoint
    var size: CGSize
    var proposal: ProposedViewSize
  }

  private func spots(_ width: CGFloat, _ subviews: Subviews) -> [Spot] {
    var point = CGPoint.zero
    var height: CGFloat = 0
    var line = 0
    var spots = [Spot]()
    // Words beside a taller button sit at its middle.
    func center() {
      for index in line..<spots.count { spots[index].point.y += (height - spots[index].size.height) / 2 }
      line = spots.count
    }
    for view in subviews {
      var size = view.sizeThatFits(.unspecified)
      var proposal = ProposedViewSize.unspecified
      // One that's wider than the whole row still gets a row of its own.
      if size.width > width {
        proposal = ProposedViewSize(width: width, height: nil)
        size = view.sizeThatFits(proposal)
        size.width = min(size.width, width)
      }
      if point.x > 0 && point.x + size.width > width {
        center()
        point = CGPoint(x: 0, y: point.y + height + spacing)
        height = 0
      }
      spots.append(Spot(point: point, size: size, proposal: proposal))
      point.x += size.width + spacing
      height = max(height, size.height)
    }
    center()
    return spots
  }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let spots = spots(proposal.width ?? .infinity, subviews)
    return CGSize(
      width: proposal.width ?? spots.map { $0.point.x + $0.size.width }.max() ?? 0,
      height: spots.map { $0.point.y + $0.size.height }.max() ?? 0)
  }

  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    for (view, spot) in zip(subviews, spots(bounds.width, subviews)) {
      view.place(
        at: CGPoint(x: bounds.minX + spot.point.x, y: bounds.minY + spot.point.y),
        proposal: spot.proposal)
    }
  }
}
