// SPDX-License-Identifier: MPL-2.0
import Foundation

// One entry behind a figure in "This period". Each figure is the sum of its entries, so the
// list someone opens always adds up to the number they tapped.
struct PeriodItem: Identifiable {
  enum Part { case income, otherIncome, bills, spending, transfers, planned, leftOut }
  let id: Int
  let part: Part
  let date: Date
  let name: String
  let amount: Int  // Money in is positive.
  let origin: FlowOrigin
  var note: String?
}

extension AutomaticBudget {
  // The entries for one figure, newest first.
  static func items(for plan: Plan, _ part: PeriodItem.Part) -> [PeriodItem] {
    items(for: plan).filter { $0.part == part }.sorted { ($0.date, $0.id) > ($1.date, $1.id) }
  }

  // The lines to show. Two of them only matter when there's something in them.
  var parts: [PeriodItem.Part] {
    [.income] + (otherIncome != 0 || leftOut != 0 ? [.otherIncome] : []) + [.bills]
      + (transfers != 0 ? [.transfers] : []) + [.spending, .planned]
  }

  func amount(_ part: PeriodItem.Part) -> Int {
    switch part {
    case .income: income
    case .otherIncome: otherIncome
    case .bills: bills
    case .spending: spending
    case .transfers: transfers
    case .planned: planned
    case .leftOut: leftOut
    }
  }
}

// Money that changes places instead of being spent: loan payments, savings, investments and
// cards that aren't in this budget. Paying a person through an app is spending.
struct MovedMoney {
  private let banks: [String]

  init(_ feed: BankFeed) {
    let saved = Set(feed.preferences.filter { $0.value != .skip }.keys)
    banks = feed.accounts.filter { feed.loans.contains($0.id) || saved.contains($0.id) }
      .map { CardText.squashed($0.bankName.components(separatedBy: "(")[0]) }
      .filter { $0.count >= 5 }
  }

  private static let loans: Set<String> = ["loan", "loans", "mortgage", "mtg", "mtge", "lending"]
  // A bill is a bill, even when it's paid with a transfer.
  private static let bills: Set<String> = [
    "rent", "lease", "hoa", "utility", "utilities", "electric", "water", "gas", "internet",
    "insurance", "tuition", "childcare",
  ]

  func includes(_ row: BankTransaction) -> Bool {
    guard !usesPaymentApp(row.name) else { return false }
    let words = CardText.words(row.name) + CardText.words(row.payee ?? "")
    guard Self.bills.isDisjoint(with: words) else { return false }
    if looksLikeAccountTransfer(row.name) || isSavingsDescription(words.joined(separator: " "))
      || !Self.loans.isDisjoint(with: words)
      // Banks run words together, as in "HOMELOAN".
      || words.contains(where: { $0.hasSuffix("loan") })
    {
      return true
    }
    let text = CardText.squashed(row.name)
    if ["creditcard", "creditcrd", "cardmember", "cardservices"].contains(where: text.contains) {
      return true
    }
    let pays = CardText.isPaying(words)
    return pays && (words.contains("card") || words.contains("crd") || banks.contains(where: text.contains))
  }
}
