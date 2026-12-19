import SwiftUI

// Small shared pieces for the long-view pages: net worth, goals and debt.

extension AssetKind {
  var worthTone: Tone {
    switch self {
    case .cash: .sea
    case .market: .dusk
    case .retirement: .plum
    case .vehicle: .sun
    case .other: .neutral
    }
  }
  var worthIcon: String {
    switch self {
    case .cash: "banknote.fill"
    case .market: "chart.line.uptrend.xyaxis"
    case .retirement: "sun.horizon.fill"
    case .vehicle: "car.fill"
    case .other: "shippingbox.fill"
    }
  }
}

extension AppModel {
  // Who the long-view figures are about, in words for a sentence.
  var worthSubject: String {
    if let owner { return plan.name(of: owner) }
    return plan.isSolo ? plan.name(of: Member.owner) : "Together you"
  }
  // True when the opening checking balance and the cards belong in the view.
  var worthIncludesPrimary: Bool { owner == nil || owner == Member.owner }
  // The figures every long-view page and the hub agree on.
  var worthDebts: [Debt] { finances.payoffDebts(plan, owner: owner) }
  var worthDebtTotal: Int { worthDebts.reduce(0) { $0 + $1.amount } }
  var worthGoalPace: Int { statement.pace(finances.goalMonths, pooled: finances.pooled) }
}

// "You" reads better with plural verbs. Every other name takes the singular.
func worthVerb(_ subject: String, _ plural: String, _ singular: String) -> String {
  subject == "You" || subject == "Together you" ? plural : singular
}

// "Your" for the generic "You", otherwise the name with an apostrophe.
func worthPossessive(_ name: String) -> String { name == "You" ? "Your" : "\(name)'s" }

// Months as "3 yr 8 mo" for a payoff or a horizon.
func worthDuration(_ months: Int) -> String {
  if months == 0 { return "Now" }
  if months < 12 { return "\(months) mo" }
  let years = months / 12
  let rest = months % 12
  return rest == 0 ? "\(years) yr" : "\(years) yr \(rest) mo"
}

// A member's avatar and name, used beside each account and debt.
struct WorthOwnerTag: View {
  let owner: Int
  @Environment(AppModel.self) private var model
  var body: some View {
    let member = model.plan.members.first { $0.id == owner } ?? Member(id: owner, name: "Member")
    HStack(spacing: 5) {
      Avatar(member, size: 18, ring: false)
      Text(member.name).font(Typo.small).foregroundStyle(Palette.ink2).lineLimit(1)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Owner \(member.name)")
  }
}

// A row of choices that reads like a segmented control but keeps a
// comfortable touch target and the Harbor colors.
struct LongViewSegments<Value: Hashable>: View {
  let label: String
  @Binding var selection: Value
  let options: [(value: Value, title: String)]
  var tone = Tone.dusk
  @Environment(\.deck) private var deck
  var body: some View {
    let height: CGFloat = deck == .desk ? 30 : 44
    HStack(spacing: 3) {
      ForEach(options, id: \.value) { option in
        let on = option.value == selection
        Button {
          withAnimation(.snappy(duration: 0.25)) { selection = option.value }
        } label: {
          Text(option.title)
            .font(.system(.subheadline, design: .rounded).weight(.semibold)).monospacedDigit()
            .lineLimit(1).minimumScaleFactor(0.75)
            .foregroundStyle(on ? tone.onFill : Palette.ink2)
            .frame(maxWidth: .infinity, minHeight: height)
            .background {
              if on {
                RoundedRectangle(cornerRadius: deck == .desk ? 8 : 12, style: .continuous)
                  .fill(tone.fill)
              }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(option.title)
        .accessibilityAddTraits(on ? [.isSelected] : [])
      }
    }
    .padding(3)
    .background(
      RoundedRectangle(cornerRadius: deck == .desk ? 10 : 15, style: .continuous).fill(Palette.well)
    )
    .overlay(
      RoundedRectangle(cornerRadius: deck == .desk ? 10 : 15, style: .continuous)
        .strokeBorder(Palette.line)
    )
    .accessibilityElement(children: .contain)
    .accessibilityLabel(label)
  }
}

// A thin progress track with an optional mark for the target.
struct WorthProgress: View {
  let value: Int
  let target: Int
  var tone = Tone.dusk
  var height: CGFloat = 10
  var body: some View {
    let fraction = target > 0 ? min(1, max(0, Double(value) / Double(target))) : 0
    GeometryReader { geo in
      ZStack(alignment: .leading) {
        Capsule().fill(Palette.well)
        Capsule().strokeBorder(Palette.line, lineWidth: 1)
        Capsule().fill(tone.fill)
          .frame(width: fraction == 0 ? 0 : max(height, geo.size.width * fraction))
      }
    }
    .frame(height: height)
    .animation(.snappy, value: fraction)
    .accessibilityHidden(true)
  }
}

// The legacy confirmation, shared by both editors.
struct WorthDeleteConfirm: ViewModifier {
  @Binding var isPresented: Bool
  let title: String
  let remove: () -> Void
  @Environment(\.dismiss) private var dismiss
  func body(content: Content) -> some View {
    content.confirmationDialog(title, isPresented: $isPresented, titleVisibility: .visible) {
      Button("Delete", role: .destructive) {
        remove()
        dismiss()
      }
      Button("Keep it", role: .cancel) {}
    } message: {
      Text("This removes it from the long view. You can undo right after.")
    }
  }
}
