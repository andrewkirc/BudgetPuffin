// SPDX-License-Identifier: MPL-2.0
import SwiftUI

// Lines up chips and wraps them, so names of any length fit at any text size.
struct FlowLayout: Layout {
  var spacing: CGFloat = 8

  private func place(_ width: CGFloat, _ views: Subviews) -> (points: [CGPoint], size: CGSize) {
    var points = [CGPoint]()
    var x: CGFloat = 0
    var y: CGFloat = 0
    var line: CGFloat = 0
    var widest: CGFloat = 0
    for view in views {
      let size = view.sizeThatFits(ProposedViewSize(width: width, height: nil))
      if x > 0 && x + size.width > width {
        x = 0
        y += line + spacing
        line = 0
      }
      points.append(CGPoint(x: x, y: y))
      x += size.width + spacing
      widest = max(widest, x - spacing)
      line = max(line, size.height)
    }
    return (points, CGSize(width: widest, height: y + line))
  }
  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    place(proposal.width ?? .infinity, subviews).size
  }
  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    for (view, point) in zip(subviews, place(bounds.width, subviews).points) {
      view.place(
        at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y),
        proposal: ProposedViewSize(width: bounds.width, height: nil))
    }
  }
}

// A choice that shows its state with a check and an outline, not only color.
struct Chip: View {
  let title: String
  var person: TabPerson?
  let selected: Bool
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

extension Int {
  var tabColor: Color { self > 0 ? .inkAccent : self < 0 ? .amber : .subtle }
}

struct AddPersonForm: View {
  @Binding var plan: Plan
  let book: TabBook
  let added: (Member) -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var name = ""
  @FocusState private var focused: Bool

  private var clean: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
  // Someone from an event joins your people as the same person, with their balance.
  private var known: TabPerson? { book.person(named: clean) }
  private var taken: Bool {
    known?.member != nil || plan.members[0].name.lowercased() == clean.lowercased()
  }

  var body: some View {
    let taken = taken
    let known = known
    return VStack(alignment: .leading, spacing: 16) {
      Text("Add someone").font(.editorial(27)).accessibilityAddTraits(.isHeader)
      TextField("Name", text: $name).textFieldStyle(.roundedBorder).font(.title3)
        .focused($focused).onSubmit(save)
        #if os(iOS)
          .textContentType(.givenName).textInputAutocapitalization(.words).submitLabel(.done)
        #endif
      Text(
        taken
          ? "You already have someone called \(clean). Use a different name."
          : known != nil
            ? "\(clean) is already in one of your events. This adds the same person."
            : "Only you see this. They don’t get a message or an account."
      )
      .font(.callout).foregroundStyle(taken ? Color.coral : Color.subtle)
      .fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 0)
      HStack {
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Spacer()
        Button("Add", action: save).buttonStyle(.primary)
          .keyboardShortcut(.defaultAction).disabled(clean.isEmpty || taken)
      }.controlSize(.large)
    }.padding(22).background(Color.paper).onAppear { focused = true }
      #if os(macOS)
        .frame(width: 400)
      #else
        .presentationDetents([.medium, .large])
      #endif
  }

  private func save() {
    guard !clean.isEmpty, !taken else { return }
    let id = plan.join(known?.id ?? UUID(), name: known?.name ?? clean)
    if let member = plan.members.first(where: { $0.id == id }) { added(member) }
    dismiss()
  }
}

// The accent turns light in dark mode, where white text on it is hard to read. The
// page color contrasts with the accent in both.
struct PrimaryButton: PrimitiveButtonStyle {
  func makeBody(configuration: Configuration) -> some View { Styled(configuration: configuration) }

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
