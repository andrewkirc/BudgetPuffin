// SPDX-License-Identifier: MPL-2.0
import ImageIO
import Vision

#if os(macOS)
  import AppKit
#else
  import UIKit
#endif

struct ScanResult {
  var merchant = ""
  var total: Int?
  var items = [ReceiptItem]()
  var text = ""
}
enum ReceiptScan {
  enum Failure: Error { case invalidImage }
  static func read(_ data: Data) throws -> ScanResult {
    guard let src = CGImageSourceCreateWithData(data as CFData, nil),
      let image = CGImageSourceCreateThumbnailAtIndex(
        src, 0,
        [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceCreateThumbnailWithTransform: true,
          kCGImageSourceThumbnailMaxPixelSize: 4096,
        ] as CFDictionary)
    else { throw Failure.invalidImage }
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.recognitionLanguages = ["en-US"]
    request.usesLanguageCorrection = false
    request.minimumTextHeight = 0.004
    try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
    // A receipt's item and its right-aligned price often arrive as separate observations.
    var rows = [[(CGRect, String)]]()
    for observation in (request.results ?? []).sorted(by: {
      $0.boundingBox.midY > $1.boundingBox.midY
    }) {
      guard let word = observation.topCandidates(1).first?.string else { continue }
      let box = observation.boundingBox
      if let anchor = rows.last?.first?.0,
        abs(box.midY - anchor.midY) < 0.52 * min(box.height, anchor.height)
      {
        rows[rows.count - 1].append((box, word))
      } else {
        rows.append([(box, word)])
      }
    }
    let lines = rows.map { $0.sorted { $0.0.minX < $1.0.minX }.map { $0.1 }.joined(separator: " ") }
    return parseLines(lines)
  }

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

  private static let entries = [
    ("Mushroom pasta", "24.00"), ("Salmon", "32.00"), ("Garlic bread", "8.00"),
    ("Lemonade", "10.00"), ("Subtotal", "74.00"), ("Sales tax", "6.00"), ("Tip", "16.00"),
    ("Total", "96.00"),
  ]

  static var sampleResult: ScanResult {
    parseLines(["Market Street Cafe", "Order #184"] + entries.map { $0.0 + " $" + $0.1 })
  }

  // Exercise the same local OCR path without requiring a private receipt.
  @MainActor static func sample() -> Data {
    #if os(macOS)
      let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 800, pixelsHigh: 824, bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
      )!
      NSGraphicsContext.saveGraphicsState()
      NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
      NSColor.white.setFill()
      NSRect(x: 0, y: 0, width: 800, height: 824).fill()
      func write(_ text: String, _ y: Int, _ size: Int, _ right: Bool = false, _ bold: Bool = false)
      {
        let attrs: [NSAttributedString.Key: Any] = [
          .font: NSFont.systemFont(ofSize: CGFloat(size), weight: bold ? .bold : .regular),
          .foregroundColor: NSColor.black,
        ]
        let x = right ? 744 - (text as NSString).size(withAttributes: attrs).width : 56
        (text as NSString).draw(at: NSPoint(x: x, y: CGFloat(y)), withAttributes: attrs)
      }
      drawSample(write)
      NSGraphicsContext.restoreGraphicsState()
      return rep.representation(using: .png, properties: [:])!
    #else
      let format = UIGraphicsImageRendererFormat()
      format.scale = 1
      let renderer = UIGraphicsImageRenderer(size: CGSize(width: 800, height: 824), format: format)
      return renderer.pngData { context in
        UIColor.white.setFill()
        context.fill(CGRect(x: 0, y: 0, width: 800, height: 824))
        drawSample { text, y, size, right, bold in
          let attrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: CGFloat(size), weight: bold ? .bold : .regular),
            .foregroundColor: UIColor.black,
          ]
          let bounds = (text as NSString).size(withAttributes: attrs)
          let x = right ? 744 - bounds.width : 56
          (text as NSString).draw(
            at: CGPoint(x: x, y: 824 - CGFloat(y) - bounds.height), withAttributes: attrs)
        }
      }
    #endif
  }

  @MainActor private static func drawSample(_ write: (String, Int, Int, Bool, Bool) -> Void) {
    write("Market Street Cafe", 706, 47, false, true)
    write("Order #184", 646, 28, false, false)
    for (index, row) in entries.enumerated() {
      let y = 548 - index * 64 - (index >= 4 ? 20 : 0)
      write(row.0, y, 32, false, index == 7)
      write("$" + row.1, y, 32, true, index == 7)
    }
  }
}
