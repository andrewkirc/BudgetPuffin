// SPDX-License-Identifier: MPL-2.0
import Foundation

// Money that shows up on a card is either a payment you made or money you got back.
// A payment only moves money. A refund lowers what you spent. Taking one for the other gives
// a wrong amount to spend, so anything that could be both is `unclear` and gets asked.
enum CardCredit: Equatable { case payment, refund, unclear }

enum CardText {
  static func words(_ text: String) -> [String] {
    text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
  }

  static func squashed(_ text: String) -> String {
    text.lowercased().filter { $0.isLetter || $0.isNumber }
  }

  private static let paying: Set<String> = [
    "payment", "payments", "pymt", "pymnt", "pmt", "paymt", "autopay", "epay", "epayment", "epymt",
    "directpay", "billpay",
  ]
  private static let moving: Set<String> = ["transfer", "xfer", "trnsfr"]
  private static let returning: Set<String> = [
    "refund", "refunds", "refunded", "return", "returns", "returned", "reversal", "reversed",
    "reverse", "rebate", "reward", "rewards", "redeem", "redeemed", "redemption", "cashback",
    "credits", "adjustment", "dispute", "disputed", "chargeback", "promo", "promotion",
    "promotional", "bonus", "offer", "fee", "fees", "interest",
  ]
  // Words a bank puts around a payment. They name nobody.
  private static let plain: Set<String> = [
    "thank", "thanks", "you", "online", "mobile", "web", "internet", "electronic", "automatic",
    "auto", "pay", "bill", "direct", "e", "ach", "eft", "deposit", "from", "to", "account", "acct",
    "checking", "chk", "savings", "sav", "bank", "ending", "in", "card", "cards", "credit", "crd",
    "cc", "cardmember", "customer", "received", "recd", "rcvd", "posted", "scheduled", "recurring",
    "one", "time", "by", "phone", "app", "at", "branch", "via", "your", "for", "on", "of", "the",
    "and", "no", "ref", "number", "conf", "confirmation", "trace", "id", "ppd", "ccd", "tel",
  ]

  static func isMoving(_ words: [String]) -> Bool { !moving.isDisjoint(with: words) }

  static func isPaying(_ words: [String]) -> Bool {
    !paying.isDisjoint(with: words) || has(["auto", "pay"], in: words)
      || has(["bill", "pay"], in: words) || has(["direct", "pay"], in: words)
      || has(["e", "pay"], in: words)
  }

  // "Statement credit" gives money back. "Credit card" and "ACH credit" say nothing.
  static func isReturning(_ words: [String]) -> Bool {
    if !returning.isDisjoint(with: words) || has(["cash", "back"], in: words) { return true }
    return words.indices.contains { i in
      guard words[i] == "credit" else { return false }
      let next = i + 1 < words.count ? words[i + 1] : ""
      let last = i > 0 ? words[i - 1] : ""
      return !["card", "cards", "crd"].contains(next) && !paying.contains(next)
        && !["ach", "direct", "electronic", ""].contains(last)
    }
  }

  // "CRCARDPMT" and "CREDIT CRD" are cards too. A loan paid by debit card isn't.
  static func namesCard(_ text: String) -> Bool {
    let name = text.lowercased()
    return (name.contains("card") || name.contains("crd")) && !namesLoan(name)
  }

  private static func has(_ phrase: [String], in words: [String]) -> Bool {
    guard words.count >= phrase.count else { return false }
    return (0...(words.count - phrase.count)).contains {
      Array(words[$0..<($0 + phrase.count)]) == phrase
    }
  }

  // What is left once a payment's usual words, codes and the card's own bank are gone.
  static func names(in words: [String], bank: [String]) -> [String] {
    words.filter { word in
      !paying.contains(word) && !moving.contains(word) && !plain.contains(word)
        && !word.contains(where: \.isNumber) && word.contains { $0 != "x" }
        && !bank.contains {
          // Banks shorten their own names.
          $0 == word || (min($0.count, word.count) >= 4 && ($0.hasPrefix(word) || word.hasPrefix($0)))
        }
    }
  }
}

extension BankTransaction {
  var text: String { name + " " + (payee ?? "") }

  // The feed's own label ("Payment") is the best clue, then the bank's text. A name that isn't
  // the card's bank could be a shop with "payment" in its name.
  func cardCredit(at bank: String = "") -> CardCredit {
    if payment { return .payment }
    let text = CardText.words(name)
    let label = CardText.words(payee ?? "")
    let bank = CardText.words(bank)
    func pays(_ words: [String]) -> Bool { CardText.isPaying(words) || CardText.isMoving(words) }
    let paying = pays(text) || pays(label)
    if CardText.isReturning(text) || CardText.isReturning(label) { return paying ? .unclear : .refund }
    let inText = CardText.names(in: text, bank: bank)
    let inLabel = CardText.names(in: label, bank: bank)
    if paying {
      if pays(label) && inLabel.isEmpty { return .payment }
      return inText.isEmpty && inLabel.isEmpty ? .payment : .unclear
    }
    return inText.isEmpty && inLabel.isEmpty ? .unclear : .refund
  }
}

extension BankAccount {
  // The number a bank writes after an account's name.
  var digits: String? { AccountName.parts(name).mask }
  var bankName: String { institution ?? name.components(separatedBy: " · ").first ?? name }
}

// MARK: - Which checking entry paid which card

// Money leaving checking for a card, and how well its text says which card.
struct CardPayer {
  private struct Issuer {
    let card: Card
    let digits: String?
    let words: Set<String>
    let squashed: String
  }
  private let issuers: [Issuer]
  private let masks: Set<String>

  init(_ feed: BankFeed) {
    // "The Bank" and "Card" are in every name. "Updated monthly" isn't part of one.
    let common: Set<String> = ["bank", "card", "cards", "credit", "the", "of", "and", "us", "u", "s", "n", "a", "na"]
    issuers = feed.accounts.compactMap { account in
      guard case .card(let card) = feed.mapping[account.id] else { return nil }
      let bank = account.bankName.components(separatedBy: "(")[0]
      return Issuer(
        card: card, digits: account.digits, words: Set(CardText.words(bank)).subtracting(common),
        squashed: CardText.squashed(bank))
    }
    let loans = feed.accounts.filter { feed.loans.contains($0.id) }
    masks = Set((issuers.map(\.digits) + loans.map(\.digits)).compactMap { $0 })
  }

  // 0 names the card by number, 1 is a card payment to its bank, 2 is one or the other and
  // 3 doesn't say. Nil names a loan, another card or another card's bank.
  func rank(_ row: BankTransaction, for card: Card) -> Int? {
    guard !namesLoan(row.text) else { return nil }
    let pays = Self.paysSomeCard(row)
    guard let issuer = issuers.first(where: { $0.card == card }) else { return pays ? 2 : 3 }
    if let mask = BankName.mask(in: row.name), masks.contains(mask) {
      return mask == issuer.digits ? 0 : nil
    }
    if names(issuer, in: row) { return pays ? 1 : 2 }
    if issuers.contains(where: { names($0, in: row) }) { return nil }
    return pays ? 2 : 3
  }

  // Linked cards this entry clearly pays: the one it names, or every card at that bank.
  func cards(paidBy row: BankTransaction) -> [Card] {
    // Most entries are purchases. Only a card's number or the words of a payment get further.
    guard row.amount < 0,
      Self.paysSomeCard(row) || BankName.mask(in: row.name).map(masks.contains) == true
    else { return [] }
    let ranks = issuers.map { (card: $0.card, rank: rank(row, for: $0.card) ?? 9) }
    let best = ranks.map(\.rank).min() ?? 9
    return best <= 1 ? ranks.filter { $0.rank == best }.map(\.card) : []
  }

  // Does a bill with this name pay the card? It names the card or its bank, and nobody else.
  // When you schedule the card's payments yourself, "Card payment" is one too. So is any card's
  // name if this one has no bank here, because nobody can tell whose name that is.
  func pays(_ rule: Rule, _ card: Card, scheduled: Bool) -> Bool {
    let issuer = issuers.first { $0.card == card }
    return [rule.name, rule.merchant ?? ""].contains { name in
      let row = BankTransaction(
        id: "", account: "", date: rule.start, name: name, amount: rule.amount, pending: false)
      guard let rank = rank(row, for: card), rank < 3 else { return false }
      guard rank == 2 else { return true }
      guard let issuer else { return scheduled && CardText.namesCard(name) }
      return (scheduled || names(issuer, in: row))
        && CardText.names(in: CardText.words(name), bank: Array(issuer.words)).isEmpty
    }
  }

  private func names(_ issuer: Issuer, in row: BankTransaction) -> Bool {
    let text = CardText.words(row.text)
    if !issuer.words.isEmpty, issuer.words.isSubset(of: Set(text)) { return true }
    if issuer.words == ["american", "express"], text.contains("amex") { return true }
    return issuer.squashed.count >= 5
      && CardText.squashed(row.name).contains(issuer.squashed)
  }

  static func paysSomeCard(_ row: BankTransaction) -> Bool {
    if row.payment { return true }
    let words = CardText.words(row.text)
    let squashed = CardText.squashed(row.name)
    return CardText.isPaying(words) || words.contains("cardmember") || squashed.contains("creditcard")
      || squashed.contains("creditcrd") || squashed.contains("cardservices")
  }

  // "Online payment", and nothing about who got it.
  static func namesNobody(_ row: BankTransaction) -> Bool {
    let words = CardText.words(row.text)
    return paysSomeCard(row) && CardText.names(in: words, bank: []).isEmpty
  }
}

// MARK: - Before the first import

// Card activity from before the first import, as dates and amounts with no names. It shows how
// a card is usually paid and what was on its last statement. It never counts as activity.
struct EarlierRow: Codable, Equatable {
  let date: Date
  let amount: Int
  var card: Card?  // Nil for money that left checking to pay a card.
  var payment = false
  // The linked cards that checking entry could be for. Nil when only its amount says so.
  var pays: [Card]?
  // Only for payments, so one can be told it came from somewhere else.
  var id: UUID?
  var elsewhere: Bool?
  // For an account the card used before. A payment on it only explains what left checking, and
  // money that left checking for it is nobody else's payment.
  var former: Bool?
}
