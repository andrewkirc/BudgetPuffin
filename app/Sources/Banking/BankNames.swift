// SPDX-License-Identifier: MPL-2.0
import Foundation

// A bank sends its own text ("SQ *CORNER BAKERY 0417") and often a tidier payee
// ("Corner Bakery"). The bank's text is kept as is, because it proves what an entry was.
// `title` is what people read. `merchant` decides which entries are from the same place.
extension BankTransaction {
  var title: String { BankName.title(name, payee: payee, memo: memo) }
  // A purchase can appear on a statement shared with the household. The bank's note can be
  // private, so it never becomes part of a purchase's name.
  var purchaseName: String { BankName.title(name, payee: payee) }
  var merchant: String { BankName.key(name, payee: payee) }

  // Saved bills can carry the bank's text from an earlier version, or today's shorter name.
  func isFrom(_ saved: String) -> Bool {
    BankName.same(saved, name) || BankName.same(saved, title)
  }

  // A planned payment remembers its payee, so a new name here still matches.
  func isFrom(_ rule: Rule) -> Bool {
    if let merchant = rule.merchant {
      if merchant == self.merchant { return true }
      // The bank names both. "Apple" isn't "Apple Cash".
      if payee != nil {
        return normalizedRecurringName(title) == normalizedRecurringName(rule.name)
      }
    }
    return isFrom(rule.name)
  }

  func isFrom(_ other: BankTransaction) -> Bool {
    merchant == other.merchant || BankName.same(name, other.name)
  }
}

enum BankName {
  // MARK: What people read

  private static let titles = NSCache<NSString, NSString>()
  private static let keys = NSCache<NSString, NSString>()

  // Reading a name is slow, and the same rows are drawn over and over.
  static func title(_ raw: String, payee: String?, memo: String? = nil) -> String {
    let id = [raw, payee ?? "", memo ?? ""].joined(separator: "\n") as NSString
    if let known = titles.object(forKey: id) { return known as String }
    let title = makeTitle(raw, payee: payee, memo: memo)
    titles.setObject(title as NSString, forKey: id)
    return title
  }

  private static func makeTitle(_ raw: String, payee: String?, memo: String?) -> String {
    let text = tidySpaces(raw)
    let payee = withoutWallet(tidySpaces(payee ?? ""))
    if let app = paymentApp(text, payee: payee) { return app }
    if isGeneric(payee) || isService(payee) || isBareTransfer(payee, in: text) {
      if isCardThanks(text) { return "Card payment" }
      if let memo = memo.map(tidySpaces), words(memo).count > 1 { return calmed(memo) }
      return tidied(text)
    }
    var name = calmed(withoutTail(payee, in: text))
    if let mask = mask(in: text), !name.contains(mask) { name += " ·" + mask }
    return name
  }

  // Older saved entries and statement files have no payee, so tidy the bank's text instead.
  static func tidied(_ raw: String) -> String {
    let original = tidySpaces(raw)
    var text = withoutWallet(original)
    for pattern in noise {
      text = pattern.stringByReplacingMatches(
        in: text, range: NSRange(text.startIndex..., in: text), withTemplate: " ")
    }
    text = tidySpaces(text.replacingOccurrences(of: "*", with: " "))
      .trimmingCharacters(in: CharacterSet(charactersIn: " -#/.:,"))
    // Too little left to recognize. The bank's own words are better.
    guard text.filter(\.isLetter).count >= 3 else { return original }
    return calmed(text)
  }

  // MARK: Which entries belong together

  static func key(_ raw: String, payee: String?) -> String {
    let id = [raw, payee ?? ""].joined(separator: "\n") as NSString
    if let known = keys.object(forKey: id) { return known as String }
    let key = makeKey(raw, payee: payee)
    keys.setObject(key as NSString, forKey: id)
    return key
  }

  private static func makeKey(_ raw: String, payee: String?) -> String {
    let payee = withoutWallet(tidySpaces(payee ?? ""))
    guard !isGeneric(payee), !isService(payee), !isBareTransfer(payee, in: raw) else {
      return rawKey(raw)
    }
    let base = withoutMonth(words(payee).filter { !isCode($0) }).joined(separator: " ")
    guard !base.isEmpty else { return rawKey(raw) }
    // Two loans or cards at one bank share a payee. Their account numbers tell them apart.
    guard let mask = mask(in: raw), !base.contains(mask) else { return base }
    return base + " " + mask
  }

  private static func rawKey(_ raw: String) -> String {
    withoutMonth(normalizedRecurringName(tidied(raw)).split(separator: " ").map(String.init))
      .joined(separator: " ")
  }

  // "RENT MAY" and "RENT JUNE" are one bill. "June Vale" and "to May Chen" are people.
  private static func withoutMonth(_ words: [String]) -> [String] {
    let months: Set<String> = [
      "jan", "january", "feb", "february", "mar", "apr", "jun", "jul", "july", "aug", "sep",
      "sept", "september", "oct", "october", "nov", "november", "dec", "december",
    ]
    let names: Set<String> = ["march", "april", "may", "june", "august"]
    let rest = words.enumerated().filter { i, word in
      if names.contains(word) { return i == 0 || ["to", "from"].contains(words[i - 1]) }
      return !months.contains(word)
    }.map(\.element)
    return rest.contains { $0.count >= 3 } ? rest : words
  }

  static func same(_ a: String, _ b: String) -> Bool {
    let a = normalizedRecurringName(a)
    let b = normalizedRecurringName(b)
    guard !a.isEmpty, !b.isEmpty else { return false }
    if a == b || " \(a) ".contains(" \(b) ") || " \(b) ".contains(" \(a) ") { return true }
    return min(a.count, b.count) >= 4 && (a.contains(b) || b.contains(a))
  }

  // MARK: Pieces

  private static func regex(_ pattern: String) -> NSRegularExpression {
    try! NSRegularExpression(pattern: pattern, options: .caseInsensitive)
  }

  private static let noise = [
    // Card processors in front of the shop's name.
    regex(#"^(?:sq|tst|sp|bt|pp|dd|in|py|cl|wl|ls|nyx|pzg|fsp|pnm)\s?\*+\s*"#),
    // Bank transfer details: "PPD ID: 9000000001", "transaction#: 123".
    regex(#"\b(?:ppd|web|ccd|tel)\s+id\s*:?\s*[a-z0-9x]+"#),
    regex(#"\btransaction\s*#\s*:?\s*[a-z0-9x]+"#),
    regex(#"\b(?:ref|conf|trace|auth|seq|txn)\s*[:#-]?\s*(?=[a-z]*\d)[a-z0-9]{3,}\b"#),
    // Phone numbers, store numbers, dates and other codes.
    regex(#"\(?\b\d{3}\)?[ -]?\d{3}[ -]?\d{4}\b"#),
    regex(#"\b\d{1,2}/\d{1,2}(?:/\d{2,4})?\b"#),
    regex(#"[#*]\s*(?=[a-z]*\d)[a-z0-9]{2,}\b"#),
    regex(#"\b(?=[a-z]*\d)[a-z0-9]{5,}\b"#),
    regex(#"\bx{4,}\d*\b"#),
  ]
  private static let wallet = regex(#"^(?:aplpay|apple pay|google pay|gpay)\b[\s-]*"#)
  // "ending in 1234", "...1234" and "******1234" name an account. "XXXX1234" is usually a
  // reference that changes every time.
  private static let account = regex(#"(?:\bending in\s+|\.{3}\s?|\*{4,})(\d{4})\b"#)
  private static let app = regex(#"^(paypal|venmo|cash app)\s?\*\s*(.+)$"#)
  private static let zelle = regex(#"^zelle (?:payment |transfer )?(from|to)\s+(.+)$"#)

  private static func tidySpaces(_ text: String) -> String {
    text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }

  private static func withoutWallet(_ text: String) -> String {
    wallet.stringByReplacingMatches(
      in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
  }

  private static func groups(_ pattern: NSRegularExpression, _ text: String) -> [String]? {
    guard let match = pattern.firstMatch(in: text, range: NSRange(text.startIndex..., in: text))
    else { return nil }
    return (1..<match.numberOfRanges).map {
      Range(match.range(at: $0), in: text).map { String(text[$0]) } ?? ""
    }
  }

  static func mask(in raw: String) -> String? { groups(account, raw)?.first }

  private static func words(_ text: String) -> [String] {
    text.lowercased().split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init)
  }

  // Five or more characters with a digit is a reference, not part of a name.
  private static func isCode(_ word: String) -> Bool {
    word.count >= 5 && word.contains(where: \.isNumber)
      && word.allSatisfy { $0.isASCII && ($0.isNumber || $0.isLetter) }
  }

  private static func isGeneric(_ payee: String) -> Bool {
    let generic: Set<String> = [
      "ach", "automatic", "autopay", "bank", "bill", "card", "cash", "check", "credit", "debit",
      "deposit", "direct", "electronic", "external", "fee", "from", "in", "inflow", "internet",
      "mobile", "of", "online", "outflow", "outlet", "pay", "payment", "pos", "preauthorized",
      "purchase", "received", "recurring", "sale", "shop", "store", "the", "to", "transaction",
      "transfer", "web", "withdrawal",
    ]
    return words(payee).allSatisfy { generic.contains($0) }
  }

  // "Zelle" or "PayPal transfer" says how it was paid. Who it went to is in the bank's text.
  private static func isService(_ payee: String) -> Bool {
    let services: Set<String> = ["zelle", "paypal", "venmo", "cashapp"]
    let words = words(payee)
    let rest = words.filter { !services.contains($0) && !["app", "inst", "instant", "xfer"].contains($0) }
    return (words.contains(where: services.contains) || words.starts(with: ["cash", "app"]))
      && isGeneric(rest.joined(separator: " "))
  }

  // Some payees keep the end of the bank's text: the "WEB" of "WEB ID", the state, or the
  // website, which is the same name again.
  private static func withoutTail(_ payee: String, in raw: String) -> String {
    let parts = payee.split(separator: " ")
    let text = words(raw)
    guard parts.count > 1, let tail = parts.last?.lowercased() else { return payee }
    if parts.dropLast().joined().lowercased() == tail {
      return parts.dropLast().joined(separator: " ")
    }
    let code = ["web", "ppd", "ccd"].contains(tail)
      && zip(text, text.dropFirst()).contains { $0 == tail && $1 == "id" }
    // Not "CO", which is as often a company.
    let states: Set<String> = [
      "al", "ak", "az", "ar", "ca", "ct", "de", "fl", "ga", "hi", "id", "il", "in", "ia", "ks",
      "ky", "la", "me", "md", "ma", "mi", "mn", "ms", "mo", "mt", "ne", "nv", "nh", "nj", "nm",
      "ny", "nc", "nd", "oh", "ok", "or", "pa", "ri", "sc", "sd", "tn", "tx", "ut", "vt", "va",
      "wa", "wv", "wi", "wy",
    ]
    let state = parts.count > 2 && states.contains(tail) && text.last == tail
    return code || state ? parts.dropLast().joined(separator: " ") : payee
  }

  // Some feeds call every payment to a bank a transfer. The bank's own text says which it was.
  private static func isBareTransfer(_ payee: String, in raw: String) -> Bool {
    let text = Set(words(raw))
    return words(payee).last == "transfer" && text.isDisjoint(with: ["transfer", "xfer", "tfr"])
      && !text.isDisjoint(with: ["pmt", "pymt", "payment", "pay"]) && !text.contains("zelle")
  }

  private static func isCardThanks(_ raw: String) -> Bool {
    let text = words(raw)
    return text.contains("payment") && (text.contains("thank") || text.contains("autopay"))
  }

  private static func paymentApp(_ raw: String, payee: String) -> String? {
    if let parts = groups(app, raw) {
      let service = ["paypal": "PayPal", "venmo": "Venmo"][parts[0].lowercased()] ?? "Cash App"
      let who = isGeneric(payee) || isService(payee) ? tidied(parts[1]) : calmed(payee)
      return service + " · " + who
    }
    guard let parts = groups(zelle, raw) else { return nil }
    let who = parts[1].split(separator: " ").filter { !isCode($0.lowercased()) }
    guard !who.isEmpty else { return nil }
    return "Zelle \(parts[0].lowercased()) \(calmed(who.joined(separator: " ")))"
  }

  // Banks shout. Keep initials such as "CVS" and state codes, and any name that already
  // has small letters.
  static func calmed(_ text: String) -> String {
    guard !text.contains(where: \.isLowercase) else { return text }
    let joining: Set<String> = ["of", "in", "on", "at", "to", "by", "de", "la", "el", "le", "my"]
    let initials: Set<String> = ["usa", "atm", "ach", "ira", "llc", "ups", "att"]
    return text.split(separator: " ").enumerated().map { index, word in
      let small = word.lowercased()
      let letters = small.filter(\.isLetter)
      if letters.count <= 2 { return joining.contains(small) && index > 0 ? small : String(word) }
      let short = letters.count == 3 && letters.allSatisfy { !"aeiouy".contains($0) }
      if short || word.contains("&") || initials.contains(small) { return String(word) }
      return word.prefix(1) + word.dropFirst().lowercased()
    }.joined(separator: " ")
  }
}
