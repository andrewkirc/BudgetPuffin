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
      .presentationBackground(Color.paper)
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
          TextField(title, text: $text, prompt: Text("0.00"))
            .labelsHidden().multilineTextAlignment(.trailing).monospacedDigit()
            .focused($focused).accessibilityLabel(title)
            #if os(iOS)
              .keyboardType(allowsNegative ? .numbersAndPunctuation : .decimalPad)
              // Grow with the amount, so the $ stays beside it.
              .fixedSize()
            #else
              .frame(minWidth: 90, maxWidth: 150)
            #endif
        }
      } label: {
        Text(title)
      }
      // An amount filled in for you gets commas. One being typed is left alone.
      .onChange(of: text, initial: true) { addCommas() }
      .onChange(of: focused) { addCommas() }
      #if os(iOS)
        // The whole row starts typing, since the amount itself can be small.
        .contentShape(Rectangle()).onTapGesture { focused = true }
      #endif
      if let problem {
        Label(problem, systemImage: "exclamationmark.circle").font(.callout)
          .foregroundStyle(Color.coral)
      } else if let note {
        Text(note).font(.callout).foregroundStyle(Color.subtle)
      }
    }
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
      actions().controlSize(.large)
    }.padding(.vertical, 18).frame(maxWidth: .infinity, maxHeight: fills ? .infinity : nil).folio()
  }
}

// The accent turns light in dark mode. iPhone and iPad still draw white text on it, which
// is hard to read. The page color contrasts with the accent in both. Mac picks its own.
#if os(iOS)
  struct PrimaryButton: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
      Styled(configuration: configuration)
    }

    private struct Styled: View {
      let configuration: Configuration
      @Environment(\.isEnabled) private var enabled

      var body: some View {
        Button(role: configuration.role, action: configuration.trigger) {
          if enabled {
            configuration.label.foregroundStyle(Color.paper)
          } else {
            configuration.label
          }
        }.buttonStyle(.borderedProminent)
      }
    }
  }

  extension PrimitiveButtonStyle where Self == PrimaryButton {
    static var primary: PrimaryButton { PrimaryButton() }
  }
#else
  extension PrimitiveButtonStyle where Self == BorderedProminentButtonStyle {
    static var primary: BorderedProminentButtonStyle { BorderedProminentButtonStyle() }
  }
#endif

extension View {
  // Use inside the label of a small text or icon button, so a fingertip can hit it.
  func tappable() -> some View {
    #if os(iOS)
      frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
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

// A choice whose answer can be long. A menu-style picker lets a wrapped answer run over the
// row below, so this lays the answer out itself.
struct LongPicker<Value: Hashable, Choices: View>: View {
  let title: String
  let answer: String
  @Binding var selection: Value
  @ViewBuilder let choices: () -> Choices
  @Environment(\.dynamicTypeSize) private var type

  var body: some View {
    let layout =
      type.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
      : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 16))
    Menu {
      Picker(title, selection: $selection, content: choices).pickerStyle(.inline).labelsHidden()
    } label: {
      layout {
        Text(title).foregroundStyle(Color.primary).layoutPriority(1)
        HStack(spacing: 5) {
          Text(answer).multilineTextAlignment(type.isAccessibilitySize ? .leading : .trailing)
            .fixedSize(horizontal: false, vertical: true)
          Image(systemName: "chevron.up.chevron.down").font(.caption.bold())
        }.foregroundStyle(Color.inkAccent)
          .frame(maxWidth: .infinity, alignment: type.isAccessibilitySize ? .leading : .trailing)
      }.padding(.vertical, 4).tappable().accessibilityHidden(true)  // The menu says all of this.
    }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
      .accessibilityLabel(title).accessibilityValue(answer)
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
        Text(title).font(.callout.weight(selected ? .semibold : .regular)).lineLimit(2)
        if selected { Image(systemName: "checkmark").font(.caption.bold()) }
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

// Places children in rows, moving to the next row when one doesn't fit.
struct Wrap: Layout {
  var spacing: CGFloat = 8

  private func rows(_ width: CGFloat, _ subviews: Subviews) -> [(CGPoint, CGSize)] {
    var point = CGPoint.zero
    var height: CGFloat = 0
    return subviews.map { view in
      var size = view.sizeThatFits(.unspecified)
      size.width = min(size.width, width)
      if point.x > 0 && point.x + size.width > width {
        point = CGPoint(x: 0, y: point.y + height + spacing)
        height = 0
      }
      defer {
        point.x += size.width + spacing
        height = max(height, size.height)
      }
      return (point, size)
    }
  }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let width = proposal.width ?? .infinity
    let places = rows(width, subviews)
    return CGSize(
      width: proposal.width ?? places.map { $0.0.x + $0.1.width }.max() ?? 0,
      height: places.map { $0.0.y + $0.1.height }.max() ?? 0)
  }

  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    for (view, place) in zip(subviews, rows(bounds.width, subviews)) {
      view.place(
        at: CGPoint(x: bounds.minX + place.0.x, y: bounds.minY + place.0.y),
        proposal: ProposedViewSize(place.1))
    }
  }
}
