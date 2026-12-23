// SPDX-License-Identifier: MPL-2.0
import Foundation

// A card's identity stays fixed across renames, including in bank records and split rules.
struct Card: Identifiable, Hashable, Codable {
  let id: UUID
  init(id: UUID = UUID()) { self.id = id }

  static let primary = Card(id: UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1)))
  static let sampleShared = Card()
  static let apple = Card()
  // Purchases can also come straight from checking or from cash. These fixed
  // sources never carry a balance, a payment date or a linked account.
  static let checking = Card(id: UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2)))
  static let cash = Card(id: UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 3)))
  var isCredit: Bool { self != .checking && self != .cash }

  var opening: Int { BudgetSeed.cardBalances[self, default: 0] }
}

struct CardAccount: Identifiable, Codable, Equatable {
  let id: Card
  var name: String
}

extension Plan {
  var cards: [Card] { cardAccounts.map(\.id) }
  var paymentSources: [Card] { [.checking, .cash] + cards }
  func cardName(_ card: Card) -> String {
    if card == .checking { return "Checking" }
    if card == .cash { return "Cash" }
    return cardAccounts.first { $0.id == card }?.name ?? "Card"
  }

  // After disconnecting, a purchase leaves the balance by itself. The starting balance adds
  // back what the bank had already taken for it. Editing or removing the purchase can't
  // return that money.
  func tookByBank(_ charge: Charge) -> Int {
    guard !isDemo, !feed.checkingLinked, charge.leaves >= checkingDate,
      charge.leaves < today.plus(1), let row = bankEntry(for: charge), !row.pending
    else { return 0 }
    return -row.amount
  }

  // Save a purchase and look for the bank's copy of it.
  mutating func record(_ charge: Charge) {
    var entry = charge
    if entry.card != .checking || !keepsBankEntry(entry) { entry.bankEntry = nil }
    // Only a card holds a purchase before it's final.
    if !entry.card.isCredit { entry.pending = false }
    if let index = charges.firstIndex(where: { $0.id == entry.id }) {
      // Choosing the posted entry by hand replaces the hold it came from.
      if let old = bankEntry(for: charges[index]), old.pending, let new = entry.bankEntry,
        !new.isEmpty, new != old.id
      {
        feed.records[old.id]?.status = .superseded
      }
      // A form can hold a copy from before the bank was disconnected.
      entry.leftChecking = charges[index].leftChecking
      let before = tookByBank(charges[index])
      charges[index] = entry
      checking += tookByBank(entry) - before
    } else {
      charges.insert(entry, at: 0)
    }
    matchBankEntries()
  }

  // Start with whatever paid for the last manual purchase. A new budget starts
  // with checking, because everyone has it and not everyone has a card.
  var usualSource: Card {
    if let last = charges.first(where: { $0.source == nil && $0.amount > 0 }) { return last.card }
    return isDemo || feed.linkedCards.contains(.primary) ? .primary : .checking
  }

  // Filters list only what something was paid with.
  var usedSources: [Card] {
    let used = Set(charges.map(\.card))
    return paymentSources.filter(used.contains)
  }

  // The cards used last, for a short list of choices. New cards fill any space left.
  func recentCards(_ limit: Int) -> [Card] {
    var seen = Set<Card>()
    let used = charges.map(\.card).filter { $0.isCredit && seen.insert($0).inserted }
    return Array((used + cards.filter { !seen.contains($0) }).prefix(limit))
  }

  // "Big Bank · Big Bank Gold Card (51003)" doesn't fit a phone. It reads "Gold ·1003",
  // unless another card would read the same.
  func shortCardName(_ card: Card) -> String {
    let full = cardName(card)
    guard card.isCredit else { return full }
    let short = Self.shortName(full)
    let clash = cardAccounts.contains {
      $0.id != card && Self.shortName($0.name).caseInsensitiveCompare(short) == .orderedSame
    }
    return clash ? full : short
  }

  static func shortName(_ name: String) -> String {
    let parts = name.components(separatedBy: " · ")
    let bank = parts.count > 1 ? parts[0] : nil
    var rest = parts.count > 1 ? parts.dropFirst().joined(separator: " · ") : name
    var digits: String?
    // Account digits at the end: "(1234)", "...1234", "- 1234" or "ending in 1234".
    let pattern = #"\s*(?:\(\s*[x*.]*\d{4,6}\s*\)|(?:\.{2,}|…|x{2,}|\*{2,}|[-–#·]|ending in)\s*\d{4,6})\s*$"#
    if let found = rest.range(of: pattern, options: [.regularExpression, .caseInsensitive]) {
      digits = String(rest[found].filter(\.isNumber).suffix(4))
      rest.removeSubrange(found)
    }
    guard bank != nil || digits != nil else { return name }
    rest = rest.filter { !"®™℠".contains($0) }
    if let bank, let found = rest.range(of: bank, options: [.caseInsensitive, .anchored]) {
      rest.removeSubrange(found)
    }
    let filler: Set<String> = ["card", "credit", "visa", "mastercard", "signature", "world", "elite"]
    // Some banks repeat the account number in the name.
    var words = rest.split(separator: " ").map(String.init).filter { word in
      !filler.contains(word.lowercased())
        && !(digits.map { word.allSatisfy(\.isNumber) && word.hasSuffix($0) } ?? false)
    }
    if !rest.contains(where: \.isLowercase) { words = words.map(\.capitalized) }
    var short = words.joined(separator: " ").trimmingCharacters(
      in: CharacterSet(charactersIn: " -–·,"))
    if short.isEmpty { short = bank ?? "Card" }
    return digits.map { short + " ·" + $0 } ?? short
  }

  // Everything bought from checking or with cash, never owed to a card.
  var offCard: [Charge] { charges.filter { !$0.card.isCredit } }

  static let cardLimit = 256

  var hasValidCards: Bool {
    guard cardAccounts.count <= Self.cardLimit else { return false }
    let ids = Set(cards)
    return ids.contains(.primary) && ids.count == cardAccounts.count
      && ids.allSatisfy(\.isCredit)
      && cardAccounts.allSatisfy {
        $0.name == $0.name.trimmingCharacters(in: .whitespacesAndNewlines)
          && canNameCard($0.name, replacing: $0.id)
      }
      && ids.isSuperset(of: cardBalances.keys) && ids.isSuperset(of: manualOpening.keys)
      && ids.isSuperset(of: paymentDay.keys) && ids.isSuperset(of: manualSchedules)
      && ids.isSuperset(of: cardSplits.keys) && ids.isSuperset(of: feed.linkedCards)
      && feed.statementCard.map(ids.contains) != false
      && charges.allSatisfy { ids.contains($0.card) || !$0.card.isCredit }
      && payments.allSatisfy { ids.contains($0.card) }
      && feed.records.values.allSatisfy {
        if case .card(let card) = $0.destination { return ids.contains(card) }
        return true
      }
  }

  func canNameCard(_ name: String, replacing card: Card? = nil) -> Bool {
    let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    return (card != nil || cardAccounts.count < Self.cardLimit)
      && !name.isEmpty && name.count <= 64 && name.lowercased() != "checking"
      && !cardAccounts.contains { $0.id != card && $0.name.lowercased() == name.lowercased() }
  }

  @discardableResult
  mutating func saveCard(_ card: Card? = nil, name: String) -> Card? {
    guard !isDemo, canNameCard(name, replacing: card) else { return nil }
    let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
    var updated = cardAccounts
    let id = card ?? Card()
    if let card {
      guard let i = updated.firstIndex(where: { $0.id == card }) else { return nil }
      updated[i].name = name
    } else {
      updated.append(CardAccount(id: id, name: name))
    }
    cardAccounts = updated
    return id
  }
}
