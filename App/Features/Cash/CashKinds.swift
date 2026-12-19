import SwiftUI

// How each kind of checking entry is drawn and named.
extension FlowKind {
  var cashIcon: String {
    switch self {
    case .opening: "building.columns.fill"
    case .income: "arrow.down.circle.fill"
    case .bill: "arrow.up.circle.fill"
    case .cardPayment: "creditcard.fill"
    case .household: "person.2.fill"
    case .shared: "arrow.triangle.branch"
    case .transfer: "arrow.left.arrow.right.circle.fill"
    case .whatIf: "wand.and.stars"
    }
  }
  var cashTone: Tone {
    switch self {
    case .opening: .sea
    case .income: .kelp
    case .bill: .beak
    case .cardPayment: .plum
    case .household: .sea
    case .shared: .plum
    case .transfer: .dusk
    case .whatIf: .sea
    }
  }
  var cashLabel: String {
    switch self {
    case .opening: "Opening balance"
    case .income: "Income"
    case .bill: "Bill"
    case .cardPayment: "Card payment"
    case .household: "Household"
    case .shared: "Shared spending"
    case .transfer: "Transfer"
    case .whatIf: "What-if"
    }
  }
}

extension Plan {
  // The plan with no extra what-if transfer, for the before line.
  var cashBaseline: Plan {
    var p = self
    p.buffer = 0
    return p
  }
  // Checking at the close of a day.
  func cashClosing(on date: Date, in flows: [Flow]) -> Int {
    flows.last { $0.date <= date }?.balance ?? (flows.first?.balance ?? checking)
  }
  // Card payments: the budget, or more when charges and plans exceed it, paid
  // across the 21sts in the window.
  var cashCardPayments: (count: Int, total: Int) {
    ((1...6).filter { day($0, 21) <= end }.count, max(cap, spent + planned))
  }
}

func cashDays(_ a: Date, _ b: Date) -> Int {
  abs(cal.dateComponents([.day], from: cal.startOfDay(for: a), to: cal.startOfDay(for: b)).day ?? 0)
}

// A label and an amount on one line. The amount never shrinks to fit.
struct CashLine: View {
  let label: String
  let cents: Int
  var strong = false
  var tone: Tone?
  init(_ label: String, _ cents: Int, strong: Bool = false, tone: Tone? = nil) {
    self.label = label
    self.cents = cents
    self.strong = strong
    self.tone = tone
  }
  var body: some View {
    HStack(alignment: .firstTextBaseline) {
      Text(label).font(strong ? .body.weight(.semibold) : .body)
        .foregroundStyle(strong ? Palette.ink : Palette.ink2)
        .fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: Space.m)
      Money(cents, size: .body, tone: tone, weight: strong ? .bold : .medium).fixedSize()
    }
    .accessibilityElement(children: .combine)
  }
}

// A short note with a sea-colored icon.
struct CashNoteLabel: LabelStyle {
  func makeBody(configuration: Configuration) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 6) {
      configuration.icon.foregroundStyle(Tone.sea.ink)
      configuration.title
    }
  }
}
