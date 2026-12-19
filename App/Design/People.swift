import SwiftUI

extension Member {
  // "You" becomes Y and "Member 2" becomes M2.
  var initials: String {
    let parts = name.split(separator: " ").prefix(2)
    let letters = parts.compactMap { $0.first }.map(String.init).joined().uppercased()
    return letters.isEmpty ? "?" : letters
  }
  var tone: Tone { Palette.tone(for: id) }
}

struct Avatar: View {
  let member: Member
  var size: CGFloat = 30
  var ring = true
  init(_ member: Member, size: CGFloat = 30, ring: Bool = true) {
    self.member = member
    self.size = size
    self.ring = ring
  }
  var body: some View {
    Text(member.initials).font(.system(size: size * 0.4, weight: .bold, design: .rounded))
      .foregroundStyle(member.tone.onFill).frame(width: size, height: size)
      .background(Circle().fill(member.tone.fill))
      .overlay(Circle().strokeBorder(Palette.card, lineWidth: ring ? max(1.5, size * 0.07) : 0))
      .accessibilityLabel(member.name)
  }
}

struct AvatarStack: View {
  let members: [Member]
  var size: CGFloat = 28
  var body: some View {
    HStack(spacing: -size * 0.28) {
      ForEach(members.prefix(5)) { Avatar($0, size: size) }
      if members.count > 5 {
        Text("+\(members.count - 5)").font(.system(size: size * 0.36, weight: .bold, design: .rounded))
          .foregroundStyle(Palette.ink2).frame(width: size, height: size)
          .background(Circle().fill(Palette.well))
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(members.map(\.name).joined(separator: ", "))
  }
}

// Who pays what, as one proportional bar and an exact-cent legend.
struct SplitBar: View {
  let amounts: Amounts
  let members: [Member]
  var height: CGFloat = 10
  var legend = true
  private var rows: [(Member, Int)] {
    members.compactMap { m in amounts[m.id].flatMap { $0 == 0 ? nil : (m, $0) } }
  }
  var body: some View {
    let total = max(1, rows.reduce(0) { $0 + abs($1.1) })
    VStack(alignment: .leading, spacing: 6) {
      GeometryReader { geo in
        HStack(spacing: 2) {
          ForEach(rows, id: \.0.id) { member, cents in
            Capsule().fill(member.tone.fill)
              .frame(width: max(4, (geo.size.width - CGFloat(rows.count - 1) * 2) * CGFloat(abs(cents)) / CGFloat(total)))
          }
        }
      }
      .frame(height: height).accessibilityHidden(true)
      if legend {
        FlowRow(spacing: 10) {
          ForEach(rows, id: \.0.id) { member, cents in
            HStack(spacing: 5) {
              Circle().fill(member.tone.fill).frame(width: 8, height: 8)
              Text(member.name).foregroundStyle(Palette.ink2)
              Money(cents, size: .small, weight: .semibold)
            }.font(Typo.small).accessibilityElement(children: .combine)
          }
        }
      }
    }
    .animation(.snappy, value: amounts)
  }
}

// Wraps its children onto as many lines as they need.
struct FlowRow: Layout {
  var spacing: CGFloat = 8
  var lineSpacing: CGFloat = 6
  private func arrange(_ width: CGFloat, _ subviews: Subviews) -> (points: [CGPoint], size: CGSize) {
    var x: CGFloat = 0
    var y: CGFloat = 0
    var line: CGFloat = 0
    var widest: CGFloat = 0
    var points = [CGPoint]()
    for view in subviews {
      let size = view.sizeThatFits(.unspecified)
      if x > 0 && x + size.width > width {
        x = 0
        y += line + lineSpacing
        line = 0
      }
      points.append(CGPoint(x: x, y: y))
      x += size.width + spacing
      line = max(line, size.height)
      widest = max(widest, x - spacing)
    }
    return (points, CGSize(width: widest, height: y + line))
  }
  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    arrange(proposal.width ?? .greatestFiniteMagnitude, subviews).size
  }
  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    let points = arrange(bounds.width, subviews).points
    for (view, point) in zip(subviews, points) {
      view.place(
        at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), anchor: .topLeading,
        proposal: .unspecified)
    }
  }
}

// A person you can tap to include or leave out.
struct PersonToggle: View {
  let member: Member
  let isOn: Bool
  var disabled = false
  let action: () -> Void
  @Environment(\.deck) private var deck
  var body: some View {
    Button(action: action) {
      HStack(spacing: 7) {
        Avatar(member, size: deck == .desk ? 22 : 28, ring: false).saturation(isOn ? 1 : 0)
          .opacity(isOn ? 1 : 0.55)
        Text(member.name).font(.system(.subheadline, design: .rounded).weight(.semibold))
          .foregroundStyle(isOn ? Palette.ink : Palette.ink2).lineLimit(1)
        Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
          .foregroundStyle(isOn ? member.tone.ink : Palette.ink3)
      }
      .padding(.leading, 5).padding(.trailing, 10).frame(minHeight: deck == .desk ? 30 : 44)
      .background(Capsule().fill(isOn ? member.tone.wash : Palette.well))
      .overlay(Capsule().strokeBorder(isOn ? member.tone.fill.opacity(0.5) : Palette.line))
      .contentShape(Capsule())
    }
    .buttonStyle(.plain).disabled(disabled)
    .accessibilityLabel(member.name).accessibilityValue(isOn ? "Included" : "Left out")
    .accessibilityAddTraits(isOn ? .isSelected : [])
  }
}

// Choose who shares a charge. Equal by default, with an optional custom
// percentage for the other people as a group. Used for card rules, single
// charges and receipts.
struct SplitPicker: View {
  let members: [Member]
  @Binding var split: Split
  // Shows the result for this amount when given.
  var preview: Int?
  var body: some View {
    VStack(alignment: .leading, spacing: Space.m) {
      FlowRow(spacing: 8, lineSpacing: 8) {
        ForEach(members) { person in
          PersonToggle(
            member: person, isOn: split.people.contains(person.id),
            disabled: split.people == [person.id]
          ) {
            if split.people.contains(person.id) {
              split.people.remove(person.id)
            } else {
              split.people.insert(person.id)
            }
            split.otherPercent = nil
          }
        }
      }
      FlowRow(spacing: 8) {
        quick("Just me", split == .personal) { split = .personal }
        if members.count > 1 {
          quick(
            members.count == 2 ? "50 / 50" : "Everyone equally",
            split == Split(people: Set(members.map(\.id)))
          ) { split = Split(people: Set(members.map(\.id))) }
        }
        if members.count == 2 {
          quick("\(members[1].name) only", split == Split(people: [members[1].id])) {
            split = Split(people: [members[1].id])
          }
        }
      }
      if split.people.contains(Member.owner) && split.people.count > 1 {
        let custom = Binding(
          get: { split.otherPercent != nil }, set: { split.otherPercent = $0 ? 50 : nil })
        ToggleRow(
          "Custom percentage",
          subtitle: split.people.count > 2
            ? "The others divide their part equally." : nil, isOn: custom)
        if let percent = split.otherPercent {
          VStack(alignment: .leading, spacing: 4) {
            HStack {
              Text("You \(100 - percent)%").foregroundStyle(members[0].tone.ink)
              Spacer()
              Text("Others \(percent)%").foregroundStyle(Palette.ink2)
            }.font(Typo.round(.subheadline)).monospacedDigit()
            Slider(
              value: Binding(
                get: { Double(percent) }, set: { split.otherPercent = Int($0.rounded()) }),
              in: 1...100, step: 1
            )
            .tint(members[0].tone.fill).accessibilityLabel("Others’ percentage")
            .accessibilityValue("\(percent) percent")
          }
        }
      }
      if let preview, preview != 0 {
        SplitBar(amounts: apportion(preview, weights: split.weights), members: members)
      }
    }
  }
  private func quick(_ title: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Text(title).font(.system(.footnote, design: .rounded).weight(.semibold))
        .foregroundStyle(on ? Tone.beak.ink : Palette.ink2)
        .padding(.horizontal, 11).frame(minHeight: 32)
        .background(Capsule().fill(on ? Tone.beak.wash : .clear))
        .overlay(Capsule().strokeBorder(on ? Tone.beak.fill.opacity(0.5) : Palette.line))
        .contentShape(Capsule())
    }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
  }
}
