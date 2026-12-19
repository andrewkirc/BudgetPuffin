import Foundation

// Text-to-lines parsing for receipts. Recognition itself lives in the app
// target (Vision), so this file stays Foundation-only and testable.
struct ScanResult {
  var merchant = ""
  var total: Int?
  var items = [ReceiptItem]()
  var text = ""
  // True when the lines came from the built-in sample instead of Vision.
  var simulated = false
}
enum ReceiptScan {
  enum Failure: Error { case invalidImage }

  static func parseLines(_ lines: [String]) -> ScanResult {
    var result = ScanResult(text: lines.joined(separator: "\n"))
    let price = try! NSRegularExpression(
      pattern:
        #"(?i)(?:^|\s)([-−(]?\s*\$?\s*[-−]?\s*(?:\d{1,3}(?:,\d{3})+|\d{1,7})\.\s*\d{2}\s*[-−)]?)(?:\s+(?:USD|[A-Z]))?\s*$"#
    )
    var previous = ""
    for raw in lines {
      let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !line.isEmpty else { continue }
      guard let hit = price.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
        let range = Range(hit.range(at: 1), in: line)
      else {
        previous = line
        if result.merchant.isEmpty && line.rangeOfCharacter(from: .letters) != nil {
          result.merchant = line
        }
        continue
      }
      let value = line[range]
      guard let amount = Int(value.filter(\.isNumber)), amount <= 999_999_999 else { continue }
      let negative = value.contains(where: { "-−(".contains($0) })
      var label = String(line[..<range.lowerBound]).trimmingCharacters(
        in: CharacterSet(charactersIn: " :\t."))
      if label.isEmpty { label = previous }
      previous = ""
      let key = label.lowercased().replacingOccurrences(
        of: #"\s+"#, with: " ", options: .regularExpression)
      func matches(_ pattern: String) -> Bool {
        key.range(of: pattern, options: .regularExpression) != nil
      }
      if matches(
        #"^(sub[ -]?total|items? total|merchandise total|total before|taxable|savings|total savings|change|cash|tender|visa|amex|mastercard|credit card|debit|payment|paid with|balance|suggested tip|amount paid|card ending)\b"#
      ) {
        continue
      }
      if matches(
        #"^(grand total|order total|total(?: due| paid| amount)?|amount due|final total|receipt total|total charged)(?:\s*\(usd\)|\s+usd)?$"#
      ) {
        result.total = amount
        continue
      }
      let extra = matches(
        #"^(estimated tax|sales tax|tax|total tax|tip|gratuity|shipping|delivery|service fee|service charge|fees?|discount|coupon|promo|order discount)\b"#
      )
      let credit = negative || matches(#"^(discount|coupon|promo|order discount)\b"#)
      guard amount > 0 else { continue }
      result.items.append(
        ReceiptItem(
          name: label.isEmpty ? "Item \(result.items.count+1)" : label,
          cents: credit ? -amount : amount, split: extra ? .proportional : .original))
    }
    return result
  }

  // The lines printed on the bundled sample receipt. Used when Vision is
  // unavailable (for example in some Simulator runtimes) and clearly labeled.
  static let sampleLines = [
    "Market Street Cafe", "Order #184", "Mushroom pasta $24.00", "Salmon $32.00",
    "Garlic bread $8.00", "Lemonade $10.00", "Subtotal $74.00", "Sales tax $6.00", "Tip $16.00",
    "Total $96.00",
  ]
  static func sampleFallback() -> ScanResult {
    var result = parseLines(sampleLines)
    result.simulated = true
    return result
  }
}
