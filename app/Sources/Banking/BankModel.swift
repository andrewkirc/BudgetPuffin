// SPDX-License-Identifier: MPL-2.0
import Foundation

extension Plan {
  func hasRefund(_ charge: Charge) -> Bool {
    charges.contains { $0.reversalOf == charge.id }
  }

  func canItemize(_ charge: Charge) -> Bool {
    charge.amount > 0 && !hasRefund(charge)
  }

  // Reverse the exact original penny allocations, including custom receipt lines.
  // Keep the original's match occupied. A refund doesn't create another planned purchase.
  @discardableResult
  mutating func refund(_ id: UUID) -> Bool {
    guard let original = charges.first(where: { $0.id == id }), !original.pending,
      canItemize(original)
    else { return false }
    var credit = original
    credit.id = UUID()
    credit.name = "Refund · " + original.name
    credit.source = "Local refund"
    credit.amount = -original.amount
    credit.reversalOf = original.id
    credit.refundShares = original.allocations.mapValues { -$0 }
    credit.items = []
    credit.match = nil
    credit.bankEntry = nil
    credit.leftChecking = nil
    credit.purchaseDate = max(today, original.purchaseDate)
    charges.insert(credit, at: 0)
    return true
  }

  mutating func removeActivity(_ id: UUID) {
    guard let charge = charges.first(where: { $0.id == id }), !hasRefund(charge) else { return }
    if !isDemo {
      for record in feed.records.values where record.chargeID == id {
        feed.records[record.id]?.status = .ignored
      }
    }
    checking -= tookByBank(charge)
    charges.removeAll { $0.id == id }
    // Its bank entry can belong to another purchase, and a removed refund reopens one.
    if charge.card == .checking { matchCheckingPurchases() }
    // The next scripted event settles this hold. Don't re-create a released hold.
    if phase == 1 && id == meal { phase = 2 }
  }
}

// The simulator only uses the fixed Dec 18 snapshot. No provider APIs or token entry.
struct BankDemo {
  enum Connection { case preview, linked, disconnected }

  enum Import {
    case dinner, groceries, apple

    var card: Card {
      switch self {
      case .dinner: .sampleShared
      case .groceries: .primary
      case .apple: .apple
      }
    }
    var name: String {
      switch self {
      case .dinner: "Dinner"
      case .groceries: "Groceries"
      case .apple: "Family Shop"
      }
    }
    var amount: Int {
      switch self {
      case .dinner: 8000
      case .groceries: 18650
      case .apple: 21950
      }
    }
    func possibleMatches(in plan: Plan) -> [Charge] {
      plan.charges.filter {
        $0.card == card && plan.canItemize($0)
          && ($0.pending || $0.amount == amount || $0.name.localizedCaseInsensitiveContains(name)
            || (self == .dinner && $0.amount == 9600))
      }
    }
    func reserve(in plan: Plan) -> Booking? {
      switch self {
      case .dinner: nil
      case .groceries: plan.bookings.first { $0.name == "Groceries" && $0.date == day(12, 20) }
      case .apple: plan.bookings.first { $0.name == "Family gifts" && $0.date == snapshot }
      }
    }
  }

  static let cards = BudgetSeed.cards.map(\.id).filter { $0 != .apple }
  private(set) var connection = Connection.preview
  private(set) var expired: Card?
  private(set) var updated = [Card: Date]()
  private(set) var checkingUpdated: Date?
  private(set) var review: Import?
  private(set) var appleID: UUID?
  private var clock = snapshot.addingTimeInterval(9 * 3600)

  mutating func connect() {
    connection = .linked
    expired = nil
    refresh()
  }

  mutating func disconnect() {
    connection = .disconnected
    expired = nil
    if review != .apple { review = nil }
  }

  mutating func expire(_ card: Card) {
    guard connection == .linked, Self.cards.contains(card) else { return }
    expired = card
    if review?.card == card { review = nil }
  }

  private mutating func refresh() {
    clock.addTimeInterval(60)
    checkingUpdated = clock
    for card in Self.cards where card != expired { updated[card] = clock }
  }

  private func advance(_ plan: inout Plan) -> String {
    let phase = plan.phase
    let message = plan.sync()
    if phase == 0 || phase == 2 { plan.charges[0].source = "SimpleFIN demo" }
    return message
  }

  mutating func sync(_ plan: inout Plan) -> String {
    guard connection != .disconnected else { return "Reconnect to resume the sample feed." }
    guard review == nil else { return "Review the possible match in Activity first." }
    connection = .linked
    refresh()
    if plan.phase == 1, !plan.charges.contains(where: { $0.id == plan.meal && $0.pending }) {
      plan.phase = 2
    }
    if plan.phase < 3 {
      let event: Import = plan.phase == 2 ? .groceries : .dinner
      if expired == event.card {
        return "Reconnect \(plan.cardName(event.card)) to continue. Other accounts refreshed."
      }
      if plan.phase != 1 && !event.possibleMatches(in: plan).isEmpty {
        review = event
        return "Possible duplicate in Activity. Review before adding \(event.name)."
      }
    }
    return advance(&plan)
  }

  mutating func importApple() -> String {
    guard review == nil else { return "Resolve the current match first." }
    clock.addTimeInterval(60)
    updated[.apple] = clock
    guard appleID == nil else { return "Already imported this statement. No duplicate added." }
    review = .apple
    return "Review one sample Apple Card transaction before importing."
  }

  mutating func cancelReview() { review = nil }

  // Stable IDs survive edits and reconnects. An existing manual purchase keeps
  // its date, receipt, overrides and reserve when the user confirms a match.
  mutating func accept(_ plan: inout Plan, matching id: UUID? = nil, useReserve: Bool = false)
    -> String
  {
    guard let event = review else { return "No pending review." }
    let reserve = event.reserve(in: plan)
    if let id {
      guard let index = plan.charges.firstIndex(where: { $0.id == id }),
        event.possibleMatches(in: plan).contains(where: { $0.id == id })
      else { return "Entry changed. Check the match again." }
      var existing = plan.charges[index]
      existing.source = event == .apple ? "Sample statement" : "SimpleFIN demo"
      if event != .dinner { existing.post(event.amount) }
      if existing.match == nil && useReserve { existing.match = reserve?.key }
      plan.charges[index] = existing
      switch event {
      case .dinner:
        plan.meal = id
        plan.phase = existing.pending ? 1 : 2
      case .groceries:
        plan.grocery = id
        plan.phase = 3
      case .apple: appleID = id
      }
      review = nil
      return "Matched \(existing.name). Kept one charge and its split."
    }

    review = nil
    if event != .apple {
      let message = advance(&plan)
      if event == .groceries && !useReserve {
        plan.charges[0].match = nil
        return "Groceries posted separately. Your planned expenses are unchanged."
      }
      return message
    }
    var purchase = plan.newCharge(
      on: event.card, name: event.name, amount: event.amount, match: useReserve ? reserve?.key : nil
    )
    purchase.source = "Sample statement"
    appleID = purchase.id
    plan.charges.insert(purchase, at: 0)
    return useReserve && reserve != nil
      ? "Apple Card import matched to Family gifts." : "Added one Apple Card purchase."
  }
}
