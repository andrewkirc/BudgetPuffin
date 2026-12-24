// SPDX-License-Identifier: MPL-2.0
import Foundation

// What an account's activity says it is, for names such as "PLUS ACCT" that don't.
struct AccountClue: Equatable {
  let use: BankUse
  let reason: String
  // Good enough to choose for someone. Otherwise it's only a hint to confirm.
  let certain: Bool
}

// The last 89 days for every account, from two requests. Setup reads this once. It tells
// accounts apart, and the review of income and bills uses the same copy.
struct BankActivity {
  let earlier: BankBatch
  let recent: BankBatch
  let read: Date
  let rows: [BankTransaction]
  private let byAccount: [String: [BankTransaction]]

  init(earlier: BankBatch, recent: BankBatch, read: Date) {
    self.earlier = earlier
    self.recent = recent
    self.read = read
    // The two replies overlap. The newer copy of an entry is the one to trust.
    var seen = Set<String>()
    rows = (recent.transactions + earlier.transactions).filter { seen.insert($0.id).inserted }
    byAccount = Dictionary(grouping: rows, by: \.account)
  }

  func isCurrent(_ now: Date) -> Bool { cal.isDate(read, inSameDayAs: now) }
  func rows(for id: String) -> [BankTransaction] { byAccount[id] ?? [] }

  // Two or more paydays. A single deposit can be a one-off.
  func receivesPay(_ id: String) -> Bool {
    let days = rows(for: id).filter {
      $0.amount > 0 && (isPayrollDescription($0.name) || isPayrollDescription($0.payee ?? ""))
    }.map(\.date)
    return Set(days).count >= 2
  }

  func holdings(of id: String) -> [BankHolding]? {
    recent.accounts.first { $0.id == id }?.holdings
  }

  func clues(for accounts: [BankAccount]) -> [String: AccountClue] {
    let named = usesInOtherAccounts(accounts)
    return accounts.reduce(into: [:]) { result, account in
      guard account.selectable else { return }
      result[account.id] = clue(for: account, named: named[account.id])
    }
  }

  private func clue(for account: BankAccount, named: BankUse?) -> AccountClue? {
    let rows = rows(for: account.id)
    let payments =
      account.balance <= 0 && rows.contains { $0.amount > 0 && Self.thanksForPayment($0.name) }
    // Loans charge interest and fees. Only a card has shops.
    let charges: Set<String> = ["interest", "principal", "escrow", "fee", "fees"]
    // Reading a shop's name is slow, so only do it where the answer matters.
    let shops = !payments ? 0 : Set(
      rows.filter { $0.amount < 0 && charges.isDisjoint(with: AccountName.words($0.name)) }
        .map(\.merchant)
    ).count
    let trades = rows.filter {
      let words = Set(AccountName.words($0.name))
      return words.contains("shares") && !words.isDisjoint(with: ["buy", "bought", "sell", "sold"])
    }.count
    // A few banks send a card's credit limit as money below zero.
    let limit = account.balance <= 0 && (account.available ?? 0) < min(0, account.balance)

    var sure = [AccountClue]()
    if receivesPay(account.id) {
      sure.append(.init(use: .checking, reason: "Your pay lands here.", certain: true))
    }
    if holdings(of: account.id)?.isEmpty == false || trades >= 2 {
      sure.append(.init(use: .investment, reason: "It holds investments.", certain: true))
    }
    if let named {
      let word = [BankUse.checking: "checking", .savings: "savings", .loan: "a loan"][named]
      sure.append(
        .init(
          use: named, reason: "Another account’s activity calls it \(word ?? "a card").",
          certain: true))
    }
    if payments && (limit || shops >= 2) {
      sure.append(.init(use: .newCard, reason: "It gets card payments.", certain: true))
    }
    if let first = sure.first {
      // Clues that disagree settle nothing. Offer the first and let the person decide.
      let agree = sure.allSatisfy { $0.use == first.use }
      return AccountClue(use: first.use, reason: first.reason, certain: agree)
    }

    if payments { return .init(use: .newCard, reason: "It gets card payments.", certain: false) }
    if limit {
      return .init(use: .newCard, reason: "It seems to have a credit limit.", certain: false)
    }
    // Credit unions pay dividends on plain savings too.
    if rows.filter({ AccountName.words($0.name).contains("dividend") }).count >= 2 {
      return .init(use: .investment, reason: "It receives dividends.", certain: false)
    }
    let deposits = rows.filter { $0.amount > 0 }.count
    if account.balance > 0 && deposits >= 2 && rows.count - deposits >= 8 {
      return .init(use: .checking, reason: "It has regular deposits and spending.", certain: false)
    }
    return nil
  }

  private static func thanksForPayment(_ name: String) -> Bool {
    let words = Set(AccountName.words(name))
    return !words.isDisjoint(with: ["payment", "autopay"])
      && !words.isDisjoint(with: ["thank", "thanks", "autopay"])
  }

  // "Payment to card ending in 1234" in checking names the account that ends with 1234. The
  // digits must belong to exactly one account, and every such entry must agree.
  private func usesInOtherAccounts(_ accounts: [BankAccount]) -> [String: BankUse] {
    let masks = Dictionary(grouping: accounts.filter { $0.mask != nil }) { $0.mask! }
      .compactMapValues { $0.count == 1 ? $0[0].id : nil }
    guard !masks.isEmpty else { return [:] }
    var found = [String: Set<BankUse>]()
    for row in rows where row.name.contains(where: \.isNumber) {
      let words = AccountName.words(row.name)
      for (index, word) in words.enumerated() {
        let digits = String(word.drop { $0 == "x" })
        guard let id = masks[digits], id != row.account,
          let use = Self.use(before: index, in: words)
        else { continue }
        found[id, default: []].insert(use)
      }
    }
    return found.compactMapValues { $0.count == 1 ? $0.first : nil }
  }

  private static func use(before index: Int, in words: [String]) -> BankUse? {
    let filler: Set<String> = ["account", "acct", "ending", "in", "no", "number"]
    var place = index - 1
    while place >= 0, filler.contains(words[place]) { place -= 1 }
    guard place >= 0 else { return nil }
    switch words[place] {
    case "checking", "chk", "chkg": return .checking
    case "savings", "sav", "svgs": return .savings
    case "loan", "mortgage": return .loan
    case "card":
      let kind = place > 0 ? words[place - 1] : ""
      return ["debit", "atm", "check", "gift", "prepaid"].contains(kind) ? nil : .newCard
    default: return nil
    }
  }
}
