// SPDX-License-Identifier: MPL-2.0
import Foundation

// Banks repeat themselves: "Harbor Bank · HARBOR BANK REWARDS CARD ...1234 (1234)". The
// bank's own text is kept. These are the names people read.
extension BankAccount {
  var accountName: String {
    guard let institution, name.hasPrefix(institution + " · ") else { return name }
    return String(name.dropFirst(institution.count + 3))
  }

  // The last four digits, when the name ends with the account's number.
  var mask: String? { AccountName.parts(accountName).mask }

  // For lists that already name the bank: "Rewards Card ·1234".
  var label: String { AccountName.label(accountName, bank: institution) }

  // Some connections add a note after the bank's name: "Harbor Bank (Personal login)".
  var bankLabel: String { AccountName.bank(institution) ?? "Other accounts" }

  // For places that don't name the bank. "Credit Card ·1234" alone could be anyone's.
  var cardLabel: String { AccountName.card(accountName, bank: institution) }

  // An account's own name, without its number. The bank is shown beside it.
  var title: String { AccountName.parts(AccountName.label(accountName, bank: nil)).name }

  // Which bank it's at and the last digits: "Harbor Bank ·0001".
  var origin: String? {
    let parts = [AccountName.bank(institution), mask.map { "·" + $0 }].compactMap { $0 }
    return parts.isEmpty ? nil : parts.joined(separator: " ")
  }

  // The bank too, for two accounts that would otherwise read the same.
  var fullLabel: String { AccountName.full(accountName, bank: institution) }
}

enum AccountName {
  // "(1234)", "...1234", "- 1234", "·1234" or a longer number, at the end of a name.
  private static let ending = try! NSRegularExpression(
    pattern: #"(?:^|[\s\-–.…•*#·:(]+x*|\bx+)(\d{4,})\s*\)?\s*$"#, options: .caseInsensitive)

  static func parts(_ raw: String) -> (name: String, mask: String?) {
    var text = clean(raw)
    var mask: String?
    // Some banks end with the same digits twice.
    while let match = ending.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
      let whole = Range(match.range, in: text), let digits = Range(match.range(at: 1), in: text),
      mask == nil || text[digits].hasSuffix(mask!),
      // "Vacation 2027" is a year.
      !(text[whole].allSatisfy { $0 == " " || $0.isNumber } && (1900...2099).contains(Int(text[digits]) ?? 0))
    {
      mask = String(text[digits].suffix(4))
      text = text[..<whole.lowerBound].trimmingCharacters(in: CharacterSet(charactersIn: " -–·:,"))
    }
    return (text, mask)
  }

  static func label(_ raw: String, bank: String?) -> String {
    let parts = parts(raw)
    var name = withoutBank(BankName.calmed(parts.name), Self.bank(bank))
    // Everyone writes these plans with a small letter: 401(k), 403b.
    if let plan = name.range(of: #"\b4(01|03|57)\(?[A-Z]\b"#, options: .regularExpression) {
      name.replaceSubrange(plan, with: name[plan].lowercased())
    }
    // "Nest Egg - Steady Mix - Employer 403b" says what it is only at the end.
    if name.count > 30, let last = name.components(separatedBy: " - ").last,
      !Set(words(last)).isDisjoint(with: ["ira", "roth", "401k", "403b"])
    {
      name = last
    }
    return fit(name.isEmpty ? "Account" : name, mask: parts.mask)
  }

  static func full(_ raw: String, bank: String?) -> String {
    let label = label(raw, bank: bank)
    guard let bank = Self.bank(bank) else { return label }
    let parts = parts(label)
    return fit(bank + " " + parts.name, mask: parts.mask)
  }

  static func card(_ raw: String, bank: String?) -> String {
    let label = label(raw, bank: bank)
    let names = words(label)
    if let bank = Self.bank(bank), words(bank).contains("card"), !names.contains("card") {
      return fit(bank, mask: parts(raw).mask)
    }
    let plain: Set<String> = [
      "account", "business", "card", "consumer", "credit", "mastercard", "personal", "rewards",
      "signature", "visa",
    ]
    return names.allSatisfy { plain.contains($0) || $0.allSatisfy(\.isNumber) }
      ? full(raw, bank: bank) : label
  }

  // Cards saved by an earlier version are called "Harbor Bank · Harbor Bank Rewards (1234)".
  // A name someone typed stays as it is.
  static func saved(_ name: String) -> String {
    let pieces = name.components(separatedBy: " · ")
    guard pieces.count > 1 || parts(name).mask != nil else { return name }
    return pieces.count > 1
      ? card(pieces.dropFirst().joined(separator: " · "), bank: pieces[0]) : card(name, bank: nil)
  }

  // A card's name holds 64 characters. The digits tell two cards apart, so the words give way.
  static func fit(_ name: String, mask: String?) -> String {
    let room = 48
    var name = name
    if name.count > room {
      let cut = name.prefix(room)
      name = String(cut[..<(cut.lastIndex(of: " ") ?? cut.endIndex)]) + "…"
    }
    return mask.map { "\(name) ·\($0)" } ?? name
  }

  static func bank(_ institution: String?) -> String? {
    let name = clean(institution ?? "")
    let short = name.prefix { $0 != "(" }.trimmingCharacters(in: .whitespaces)
    return short.isEmpty ? name.isEmpty ? nil : name : short
  }

  static func words(_ text: String) -> [String] {
    text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
  }

  // Characters a bank's system garbled arrive as "\u{FFFD}".
  private static func clean(_ text: String) -> String {
    String(text.map { "®™℠©\u{FFFD}".contains($0) ? " " : $0 })
      .split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }

  // "Harbor Bank Rewards Card" at Harbor Bank is its Rewards Card.
  private static func withoutBank(_ name: String, _ bank: String?) -> String {
    let whole = words(bank ?? "")
    let kinds: Set<String> = ["bank", "credit", "union", "financial", "n", "a", "na", "usa"]
    var brand = whole
    while brand.count > 1, kinds.contains(brand[brand.count - 1]) { brand.removeLast() }
    for start in [whole, brand] where !start.isEmpty {
      guard let rest = rest(of: name, after: start) else { continue }
      // Too little left to recognize. A card can be called "Harbor Go".
      guard let first = words(rest).first, first.count >= 3 else { return name }
      return rest.prefix(1).uppercased() + rest.dropFirst()
    }
    return name
  }

  private static func rest(of name: String, after start: [String]) -> String? {
    var rest = name[...]
    for word in start {
      let trimmed = rest.drop { !$0.isLetter && !$0.isNumber }
      let next = trimmed.prefix { $0.isLetter || $0.isNumber }
      guard next.lowercased() == word else { return nil }
      rest = trimmed.dropFirst(next.count)
    }
    return rest.trimmingCharacters(in: CharacterSet(charactersIn: " -–·:,"))
  }
}
