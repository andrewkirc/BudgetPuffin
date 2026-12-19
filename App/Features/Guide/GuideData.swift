import SwiftUI

// The checklist. One static list, so it stays easy to keep up to date.
enum GuideStatus {
  case works, simulated, gap
  var text: String {
    switch self {
    case .works: "Works"
    case .simulated: "Simulated"
    case .gap: "Gap"
    }
  }
  var tone: Tone {
    switch self {
    case .works: .kelp
    case .simulated: .dusk
    case .gap: .sun
    }
  }
  var icon: String {
    switch self {
    case .works: "checkmark"
    case .simulated: "testtube.2"
    case .gap: "exclamationmark.triangle"
    }
  }
}

enum GuideTarget {
  case page(Place)
  case budget, connect, appleImport, household, receipt
  var label: String {
    switch self {
    case .page(let place): "Open \(place.title)"
    case .budget: "Open budget"
    case .connect: "Open bank connection"
    case .appleImport: "Open Apple Card import"
    case .household: "Open household"
    case .receipt: "Open receipt scanner"
    }
  }
}

struct GuideItem: Identifiable {
  var id: String { name }
  var name: String
  var text: String
  var status: GuideStatus
  var target: GuideTarget
}

struct GuideGroup: Identifiable {
  var id: String { title }
  var title: String
  var icon: String
  var tone: Tone
  var items: [GuideItem]
}

enum GuideCatalog {
  static let groups: [GuideGroup] = [
    GuideGroup(
      title: "Daily spending", icon: "sun.max.fill", tone: .beak,
      items: [
        GuideItem(name: "Today's amount", text: "Today, per weekday, per weekend and the daily average.", status: .works, target: .page(.today)),
        GuideItem(name: "Two answers", text: "Spending money and whether checking covers bills, side by side.", status: .works, target: .page(.today)),
        GuideItem(name: "Budget and weighting", text: "Edit the budget, the date range and the weekday and weekend weighting.", status: .works, target: .budget),
        GuideItem(name: "Holds and reserves", text: "Pending holds, reserves and the review queue on one page.", status: .works, target: .page(.today)),
      ]),
    GuideGroup(
      title: "Checking and cash flow", icon: "water.waves", tone: .sea,
      items: [
        GuideItem(name: "Tide chart", text: "The first shortfall is flagged, with a running balance.", status: .works, target: .page(.cash)),
        GuideItem(name: "What-if transfers", text: "Try transfers and timing. Nothing moves.", status: .works, target: .page(.cash)),
        GuideItem(name: "Income and bills", text: "Edit schedules. Skip single dates.", status: .works, target: .page(.cash)),
      ]),
    GuideGroup(
      title: "Bank feed", icon: "creditcard.fill", tone: .plum,
      items: [
        GuideItem(name: "Read-only onboarding", text: "Connect the sample SimpleFIN accounts. No password is asked for.", status: .simulated, target: .connect),
        GuideItem(name: "Freshness and reconnect", text: "Per-account freshness, pending coverage and reconnect.", status: .simulated, target: .page(.activity)),
        GuideItem(name: "Holds, refunds, duplicates", text: "Holds post, adjust or drop. Refunds land. Duplicates are ignored.", status: .simulated, target: .page(.activity)),
        GuideItem(name: "Uncertain matches", text: "Review a match the app is not sure about.", status: .simulated, target: .page(.activity)),
        GuideItem(name: "Apple Card import", text: "Import a statement file. This uses a sample file.", status: .simulated, target: .appleImport),
      ]),
    GuideGroup(
      title: "Recurring expenses", icon: "repeat.circle.fill", tone: .sun,
      items: [
        GuideItem(name: "Suggestions", text: "Ideas from history and price changes.", status: .works, target: .page(.plan)),
        GuideItem(name: "Editable repeats", text: "Change a repeat, pause it and resume it.", status: .works, target: .page(.plan)),
        GuideItem(name: "Plan meets charge", text: "A plan is matched to the real charge. Nothing counts twice.", status: .works, target: .page(.plan)),
      ]),
    GuideGroup(
      title: "Household and shared tab", icon: "person.2.fill", tone: .sea,
      items: [
        GuideItem(name: "Household setup", text: "Solo, couple or family, with editable names.", status: .works, target: .household),
        GuideItem(name: "Apple Accounts and privacy", text: "Separate sign-ins, and shared versus private choices.", status: .simulated, target: .household),
        GuideItem(name: "Card splits", text: "Marriott AMEX Business at 50/50, with an override on any charge.", status: .works, target: .page(.shared)),
        GuideItem(name: "Settling up", text: "Due dates, carryover, reimbursements and partial payments. Local records only.", status: .works, target: .page(.shared)),
        GuideItem(name: "Household sync", text: "See changes arrive from another device.", status: .simulated, target: .page(.shared)),
      ]),
    GuideGroup(
      title: "Receipts", icon: "doc.text.viewfinder", tone: .beak,
      items: [
        GuideItem(name: "Itemize a receipt", text: "Read a photo or screenshot on this device, correct it, then split discounts, tax and tip to the exact cent. A sample is used where Vision is unavailable.", status: .works, target: .receipt),
        GuideItem(name: "Bring a receipt in", text: "File, drop and paste on Mac. Photos, Files and paste on iPhone and iPad.", status: .works, target: .receipt),
      ]),
    GuideGroup(
      title: "The long view", icon: "chart.pie.fill", tone: .dusk,
      items: [
        GuideItem(name: "Net worth", text: "Investments and holdings.", status: .works, target: .page(.worth)),
        GuideItem(name: "Savings goals", text: "What to set aside each month.", status: .works, target: .page(.goals)),
        GuideItem(name: "Debt payoff", text: "When each balance reaches zero.", status: .works, target: .page(.debt)),
        GuideItem(name: "Safety net", text: "Liquid reserves and emergency runway.", status: .works, target: .page(.safety)),
        GuideItem(name: "Home", text: "Equity and the amortization schedule.", status: .works, target: .page(.home)),
        GuideItem(name: "Retirement", text: "Two futures, compared.", status: .works, target: .page(.retire)),
      ]),
    GuideGroup(
      title: "Events", icon: "person.3.fill", tone: .kelp,
      items: [
        GuideItem(name: "Group ledgers", text: "Travel, wedding and family ledgers with budgets, estimates, guests, weighted splits, treats, currency conversion, refunds and repayments.", status: .works, target: .page(.events))
      ]),
  ]
  static var count: Int { groups.reduce(0) { $0 + $1.items.count } }
  static func count(_ status: GuideStatus) -> Int {
    groups.reduce(0) { $0 + $1.items.filter { $0.status == status }.count }
  }

  static let simulated = [
    "No bank, card issuer, SimpleFIN, Apple Card, iCloud or payment service is contacted.",
    "No credentials are requested or stored.",
    "No money moves.",
    "The clock is fixed at Dec 18, 2026.",
    "Changes live in memory and reset when you quit.",
  ]
  static let gaps = [
    "Nothing is saved between launches.",
    "No real connections or quotes.",
    "One cardholder pays every shared charge.",
    "New shared charges all settle on the January date.",
    "The camera opens where a device has one. Taking a real photo was not tried.",
    "Inventory, donations, PTO, rewards and travel history are out of scope.",
  ]
  static let keys: [(String, String)] = [
    ("⌘N", "New charge"), ("⌘R", "Receipt"), ("⇧⌘N", "Plan an expense"),
    ("⌘U", "Simulate a bank update"), ("⌘B", "Budget"), ("⌘Z", "Undo"),
    ("⌘1–⌘9", "Go to a page"),
  ]
}
