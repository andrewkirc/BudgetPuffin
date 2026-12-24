// SPDX-License-Identifier: MPL-2.0
import Foundation

// Accept what people type or paste: "1200", "$1,200.50", "1 200" or "12,50" where
// a comma is the decimal separator. Nil means the text isn't an amount yet.
func parse(_ text: String, decimalComma: Bool = Locale.current.decimalSeparator == ",") -> Int? {
  var str = text.trimmingCharacters(in: .whitespacesAndNewlines)
    .replacingOccurrences(of: "\u{2212}", with: "-")
    .replacingOccurrences(of: "\u{00A0}", with: " ")
  func matches(_ pattern: String) -> Bool {
    str.range(of: pattern, options: .regularExpression) != nil
  }
  // One dollar sign may lead the number, before or after a minus sign.
  str = str.replacingOccurrences(of: "^(-?) ?[$] ?(-?)", with: "$1$2", options: .regularExpression)
  if matches("^-?[0-9]{1,3}([, ][0-9]{3})+([.][0-9]{0,2})?$") {
    str = str.replacingOccurrences(of: "[, ]", with: "", options: .regularExpression)
  } else if decimalComma && matches("^-?[0-9]{1,7},[0-9]{0,2}$") {
    str = str.replacingOccurrences(of: ",", with: ".")
  }
  guard matches("^-?[0-9]{1,7}([.][0-9]{0,2})?$"), let n = Double(str) else { return nil }
  return Int((n * 100).rounded())
}

func raw(_ n: Int) -> String { n == 0 ? "" : String(format: "%.2f", Double(n) / 100) }

// The same, with commas for an amount box. Where a comma marks decimals, leave them out.
func grouped(_ n: Int, decimalComma: Bool = Locale.current.decimalSeparator == ",") -> String {
  guard !decimalComma, n.magnitude >= 100_000 else { return raw(n) }
  let digits = String(n.magnitude / 100)
  var whole = ""
  for (i, digit) in digits.enumerated() {
    if i > 0 && (digits.count - i) % 3 == 0 { whole.append(",") }
    whole.append(digit)
  }
  let cents = n.magnitude % 100
  return (n < 0 ? "-" : "") + whole + (cents < 10 ? ".0" : ".") + "\(cents)"
}

func plural(_ n: Int, _ one: String, _ many: String? = nil) -> String {
  "\(n) " + (n == 1 ? one : many ?? one + "s")
}

extension Int {
  private func dollars(_ style: FloatingPointFormatStyle<Double>.Currency) -> String {
    (Double(self) / 100).formatted(style.locale(Locale(identifier: "en_US")))
  }
  // Long-range estimates read as whole dollars. Ledgers keep exact cents in `usd`.
  var wholeUSD: String { dollars(.currency(code: "USD").precision(.fractionLength(0))) }
  // Chart callouts and tight summaries, such as $4.95M.
  var compactUSD: String {
    abs(self) < 1_000_000
      ? wholeUSD
      : dollars(.currency(code: "USD").notation(.compactName).precision(.fractionLength(0...2)))
  }
  // Say the direction of a cash movement without relying on color.
  var signedUSD: String { (self > 0 ? "+" : "") + usd }
}
