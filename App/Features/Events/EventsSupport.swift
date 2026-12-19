import SwiftUI

// Small helpers shared by the group ledger screen and its two editors.
// Everything here is named with an "events" prefix so it cannot clash with
// another feature's extensions.

extension EventKind {
  var eventsTone: Tone {
    switch self {
    case .travel: .sea
    case .wedding: .plum
    case .family: .kelp
    }
  }
}

extension EntryKind {
  var eventsTone: Tone {
    switch self {
    case .charge: .beak
    case .estimate: .sun
    case .refund: .kelp
    case .transfer: .sea
    }
  }
  var eventsIcon: String {
    switch self {
    case .charge: "creditcard.fill"
    case .estimate: "hourglass"
    case .refund: "arrow.uturn.backward"
    case .transfer: "arrow.left.arrow.right"
    }
  }
}

extension AppModel {
  // The selected event, or the first one when nothing is selected.
  var eventsCurrent: Ledger? { ledgers.first { $0.id == ledgerID } ?? ledgers.first }
  func eventsEdit(_ id: UUID, _ change: (inout Ledger) -> Void) {
    guard let index = ledgers.firstIndex(where: { $0.id == id }) else { return }
    change(&ledgers[index])
  }
  func eventsSelect(_ id: UUID) {
    withAnimation(.snappy) { ledgerID = id }
  }
}

extension Ledger {
  var eventsRemaining: Int { budget - spent - planned }
  var eventsOver: Bool { budget > 0 && eventsRemaining < 0 }
  // Whole-cent average, rounded half away from zero. No floating point.
  var eventsPerGuest: Int? {
    guard kind == .wedding, guests > 0 else { return nil }
    let total = spent + planned
    let quotient = (2 * abs(total) + guests) / (2 * guests)
    return total < 0 ? -quotient : quotient
  }
  // Each person's share of what was spent, after refunds.
  var eventsShares: Amounts {
    var result = Amounts()
    for entry in entries where entry.included && (entry.kind == .charge || entry.kind == .refund) {
      for (id, cents) in entry.allocation { result[id, default: 0] += cents }
    }
    return result
  }
  func eventsLocked(_ id: Int) -> Bool {
    entries.contains {
      $0.payer == id || ($0.kind == .transfer && $0.recipient == id)
        || ($0.kind != .transfer && $0.weights[id, default: 0] > 0)
    }
  }
  func eventsMember(_ id: Int) -> Member {
    people.first { $0.id == id } ?? Member(id: id, name: "Guest")
  }
  var eventsSubtitle: String { "\(kind.rawValue) · \(people.count) people" }
}

// "You owe" and "Member 2 owes".
func eventsOwes(_ name: String) -> String { name == "You" ? "owe" : "owes" }

// MARK: Narrative

func eventsNarrative(_ ledger: Ledger) -> [Narrative.Part] {
  var parts: [Narrative.Part] = [.t("\(ledger.name) has cost "), .f(ledger.spent.usd, .beak)]
  if ledger.budget > 0 {
    parts += [.t(" of a "), .f(ledger.budget.usd, .sea), .t(" budget.")]
  } else {
    parts += [.t(" so far.")]
  }
  if ledger.planned > 0 {
    parts += [.t(" "), .f(ledger.planned.usd, .sun), .t(" more is planned.")]
  }
  if ledger.eventsOver {
    parts += [.t(" That is "), .f((-ledger.eventsRemaining).usd + " over", .coral), .t(" budget.")]
  }
  if ledger.entries.isEmpty {
    parts += [.t(" Add the first entry to begin.")]
  } else if let lead = ledger.suggestions.max(by: { $0.amount < $1.amount }) {
    let from = ledger.person(lead.payer)
    let extra = ledger.suggestions.count - 1
    parts += [
      .t(" \(from) \(eventsOwes(from)) \(ledger.person(lead.recipient)) "), .f(lead.amount.usd, .sea),
      .t(extra > 0 ? ", with \(extra) more repayment\(extra == 1 ? "" : "s") to record." : "."),
    ]
  } else {
    parts += [.t(" Everyone is "), .f("settled up", .kelp), .t(".")]
  }
  return parts
}

// MARK: Shared pieces

// Spent, planned and what is left, in one bar.
struct EventsMeter: View {
  let ledger: Ledger
  var legend = true
  var height: CGFloat = 12
  var body: some View {
    let over = ledger.eventsOver
    MeterBar(
      parts: [
        .init("Spent", ledger.spent, over ? .coral : .beak),
        .init("Planned", ledger.planned, .sun, faint: true),
        .init("Left", max(0, ledger.eventsRemaining), .kelp, faint: true),
      ].filter { $0.value > 0 || $0.label == "Spent" },
      height: height, legend: legend)
  }
}

// A single choice shown as a row of tactile tiles.
struct EventsChoiceTiles<Value: Hashable>: View {
  struct Option: Identifiable {
    let value: Value
    let title: String
    let icon: String
    let tone: Tone
    var id: Value { value }
  }
  let label: String
  @Binding var selection: Value
  let options: [Option]
  var columns = 3
  @ViewBuilder private func tileLabel(_ option: Option) -> some View {
    if columns <= 2 {
      HStack(spacing: 8) {
        Image(systemName: option.icon).font(.system(.body, weight: .semibold))
        Text(option.title).font(.system(.subheadline, design: .rounded).weight(.semibold))
          .lineLimit(1).minimumScaleFactor(0.8)
      }
    } else {
      VStack(spacing: 5) {
        Image(systemName: option.icon).font(.system(.title3, weight: .semibold))
        Text(option.title).font(.system(.footnote, design: .rounded).weight(.semibold))
          .lineLimit(1).minimumScaleFactor(0.8)
      }
    }
  }
  var body: some View {
    LazyVGrid(
      columns: Array(repeating: GridItem(.flexible(), spacing: Space.s), count: columns),
      spacing: Space.s
    ) {
      ForEach(options) { option in
        let on = option.value == selection
        Button {
          withAnimation(.snappy) { selection = option.value }
        } label: {
          tileLabel(option)
          .foregroundStyle(on ? option.tone.ink : Palette.ink2)
          .frame(maxWidth: .infinity, minHeight: columns <= 2 ? 50 : 62)
          .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
              .fill(on ? option.tone.wash : Palette.well)
          )
          .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
              .strokeBorder(on ? option.tone.fill : Palette.line, lineWidth: on ? 1.5 : 1)
          )
          .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(option.title).accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityHint(label)
      }
    }
  }
}

// One person from a short list, shown as a capsule with their color.
struct EventsPersonChoice: View {
  let label: String
  let people: [Member]
  @Binding var selection: Int
  var disabled: Set<Int> = []
  @Environment(\.deck) private var deck
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(label).font(.system(.footnote, design: .rounded).weight(.semibold))
        .foregroundStyle(Palette.ink2)
      FlowRow(spacing: 8, lineSpacing: 8) {
        ForEach(people) { person in
          let on = person.id == selection
          Button {
            withAnimation(.snappy) { selection = person.id }
          } label: {
            HStack(spacing: 7) {
              Avatar(person, size: deck == .desk ? 22 : 28, ring: false)
              Text(person.name).font(.system(.subheadline, design: .rounded).weight(.semibold))
                .foregroundStyle(on ? Palette.ink : Palette.ink2).lineLimit(1)
              if on {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(person.tone.ink)
              }
            }
            .padding(.leading, 5).padding(.trailing, 10).frame(minHeight: deck == .desk ? 30 : 44)
            .background(Capsule().fill(on ? person.tone.wash : Palette.well))
            .overlay(Capsule().strokeBorder(on ? person.tone.fill : Palette.line, lineWidth: on ? 1.5 : 1))
            .contentShape(Capsule())
            .opacity(disabled.contains(person.id) ? 0.4 : 1)
          }
          .buttonStyle(.plain).disabled(disabled.contains(person.id))
          .accessibilityLabel(person.name).accessibilityValue(on ? "Selected" : "")
          .accessibilityAddTraits(on ? .isSelected : [])
          .accessibilityHint(label)
        }
      }
    }
  }
}
