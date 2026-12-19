import SwiftUI

// Who a line belongs to, in words and faces.
extension ItemSplit {
  func receiptPeople(_ original: Split, _ members: [Member]) -> [Member] {
    switch self {
    case .original: members.filter { original.people.contains($0.id) }
    case .group(let ids): members.filter { ids.contains($0.id) }
    case .proportional: []
    }
  }
  func receiptTitle(_ original: Split, _ members: [Member]) -> String {
    switch self {
    case .original: "Default · " + original.title(members)
    case .proportional: "By items"
    case .group(let ids):
      ids.count == members.count && members.count > 1
        ? "Everyone" : Split(people: ids).title(members)
    }
  }
  var receiptIDs: Set<Int>? {
    if case .group(let ids) = self { return ids }
    return nil
  }
}

// The choices for one line: the charge default, everyone, one person, a
// chosen group (three or more people) or proportional to the other items.
struct ReceiptAssignMenu: View {
  let label: String
  let members: [Member]
  let original: Split
  let split: ItemSplit
  var compact = false
  let set: (ItemSplit) -> Void
  @Environment(\.deck) private var deck
  private var everyone: Set<Int> { Set(members.map(\.id)) }
  private var selected: Set<Int> {
    switch split {
    case .group(let ids): ids
    case .original: original.people
    case .proportional: []
    }
  }
  var body: some View {
    Menu {
      Button {
        set(.original)
      } label: {
        check("Card default · \(original.title(members))", split == .original)
      }
      if members.count > 1 {
        Button {
          set(.group(everyone))
        } label: {
          check("Everyone equally", split == .group(everyone))
        }
      }
      Button {
        set(.proportional)
      } label: {
        check("Proportional to the items", split == .proportional)
      }
      Section("One person") {
        ForEach(members) { m in
          Button {
            set(.group([m.id]))
          } label: {
            check(m.name, split == .group([m.id]))
          }
        }
      }
      if members.count > 2 {
        Section("Split among selected people") {
          ForEach(members) { m in
            Button {
              var ids = selected
              if ids.contains(m.id) { ids.remove(m.id) } else { ids.insert(m.id) }
              set(.group(ids))
            } label: {
              Label(m.name, systemImage: selected.contains(m.id) ? "checkmark.circle.fill" : "circle")
            }
            .disabled(selected == [m.id])
          }
        }
      }
    } label: {
      face
    }
    .menuIndicator(.hidden)
    .buttonStyle(.plain)
    .fixedSize(horizontal: compact, vertical: false)
    .accessibilityLabel("\(label), shared with")
    .accessibilityValue(split.receiptTitle(original, members))
    .accessibilityHint("Choose who this line belongs to")
    #if os(macOS)
      .help(split.receiptTitle(original, members))
    #endif
  }
  @ViewBuilder private func check(_ title: String, _ on: Bool) -> some View {
    if on { Label(title, systemImage: "checkmark") } else { Text(title) }
  }
  private var face: some View {
    let people = split.receiptPeople(original, members)
    let touch = deck != .desk
    let tone: Tone = split == .proportional ? .sun : people.count == 1 ? people[0].tone : .neutral
    return HStack(spacing: 6) {
      if split == .proportional {
        Image(systemName: "chart.pie.fill").font(.caption.weight(.bold)).foregroundStyle(Tone.sun.ink)
      } else {
        HStack(spacing: -6) {
          ForEach(people.prefix(3)) { Avatar($0, size: touch ? 22 : 18, ring: true) }
        }
      }
      Text(split.receiptTitle(original, members))
        .font(.system(.footnote, design: .rounded).weight(.semibold))
        .foregroundStyle(tone == .neutral ? Palette.ink : tone.ink).lineLimit(1)
      Spacer(minLength: 0)
      Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.bold))
        .foregroundStyle(Palette.ink3)
    }
    .padding(.leading, 6).padding(.trailing, 9)
    .frame(minHeight: touch ? 40 : 26)
    .background(Capsule().fill(tone == .neutral ? Palette.well : tone.wash))
    .overlay(
      Capsule().strokeBorder(
        tone == .neutral ? Palette.line : tone.fill.opacity(0.45),
        style: StrokeStyle(lineWidth: 1, dash: split == .proportional ? [3, 3] : [])))
    .contentShape(Capsule())
  }
}

// The people at the table, each with a plate that fills as lines land on it.
// On the Mac and iPad a line can be dragged onto a plate.
struct ReceiptPlates: View {
  let members: [Member]
  let amounts: Amounts
  let total: Int
  var dropEnabled = false
  var compact = false
  let assign: (UUID, ItemSplit) -> Void
  var body: some View {
    ViewThatFits(in: .horizontal) {
      row
      ScrollView(.horizontal, showsIndicators: false) { row.padding(.vertical, 2) }
    }
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Each person’s share")
  }
  private var row: some View {
    HStack(alignment: compact ? .center : .top, spacing: compact ? 10 : 10) {
      ForEach(members) { m in
        ReceiptPlate(
          member: m, cents: amounts[m.id] ?? 0, total: total, dropEnabled: dropEnabled,
          compact: compact
        ) { id in assign(id, .group([m.id])) }
      }
      if members.count > 1 && dropEnabled {
        ReceiptPlate(
          member: nil, cents: 0, total: total, dropEnabled: true, compact: compact
        ) { id in assign(id, .group(Set(members.map(\.id)))) }
      }
    }
  }
}

private struct ReceiptPlate: View {
  let member: Member?
  let cents: Int
  let total: Int
  let dropEnabled: Bool
  var compact = false
  let onDrop: (UUID) -> Void
  @State private var targeted = false
  @Environment(\.deck) private var deck
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  var body: some View {
    let side: CGFloat = compact ? 40 : deck == .desk ? 54 : 62
    Group {
      if compact {
        HStack(spacing: 6) {
          plate(side)
          if member != nil {
            VStack(alignment: .leading, spacing: 1) {
              name
              amount
            }
            .frame(maxWidth: 70, alignment: .leading)
          }
        }
      } else {
        VStack(spacing: 5) {
          plate(side)
          name
          amount
        }
        .frame(minWidth: side + 14, maxWidth: 96)
      }
    }
    .animation(reduceMotion ? nil : .spring(duration: 0.35, bounce: 0.4), value: targeted)
    .modifier(ReceiptPlateDrop(enabled: dropEnabled, targeted: $targeted, onDrop: onDrop))
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(member.map { "\($0.name), \(cents.usd)" } ?? "Everyone")
    .accessibilityHint(dropEnabled ? "Drop a receipt line here to assign it" : "")
    .accessibilityIdentifier("receipt.plate.\(member.map { String($0.id) } ?? "everyone")")
  }
  private var name: some View {
    Text(member?.name ?? "Everyone").font(.system(.caption, design: .rounded).weight(.semibold))
      .foregroundStyle(Palette.ink).lineLimit(1).minimumScaleFactor(0.8)
  }
  @ViewBuilder private var amount: some View {
    if member != nil {
      Money(cents, size: .small, tone: cents < 0 ? .coral : nil, weight: .bold)
    } else {
      Text("drop to share").font(.caption2).foregroundStyle(Palette.ink3).lineLimit(1)
    }
  }
  private func plate(_ side: CGFloat) -> some View {
    let share = total > 0 ? min(1, max(0, Double(cents) / Double(total))) : 0
    let tone = member?.tone ?? .neutral
    return ZStack {
      Circle().fill(targeted ? tone.wash : Palette.raised)
        .shadow(color: Palette.shadow.opacity(0.12), radius: 5, y: 2)
      Circle().strokeBorder(Palette.line, lineWidth: 3)
      Circle().trim(from: 0, to: share)
        .stroke(tone.fill, style: StrokeStyle(lineWidth: 3, lineCap: .round))
        .rotationEffect(.degrees(-90)).padding(1.5)
      Circle().inset(by: side * 0.15).strokeBorder(
        Palette.line, style: StrokeStyle(lineWidth: 1, dash: member == nil ? [3, 3] : []))
      if let member {
        Avatar(member, size: side * 0.52, ring: false)
      } else {
        Image(systemName: "person.3.fill").font(.system(size: side * 0.24, weight: .semibold))
          .foregroundStyle(Palette.ink2)
      }
    }
    .frame(width: side, height: side)
    .scaleEffect(targeted ? 1.12 : 1)
    .animation(reduceMotion ? nil : .snappy, value: share)
  }
}

private struct ReceiptPlateDrop: ViewModifier {
  let enabled: Bool
  @Binding var targeted: Bool
  let onDrop: (UUID) -> Void
  func body(content: Content) -> some View {
    if enabled {
      content.dropDestination(for: String.self) { items, _ in
        guard let raw = items.first, let id = UUID(uuidString: raw) else { return false }
        onDrop(id)
        return true
      } isTargeted: { targeted = $0 }
    } else {
      content
    }
  }
}
