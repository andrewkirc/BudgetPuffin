import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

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
        #"^(estimated tax|sales tax|tax|total tax|tip|delivery tip|gratuity|shipping|delivery|service fee|service charge|fees?|discount|member discount|loyalty discount|coupon|promo|order discount)\b"#
      )
      let credit = negative || matches(#"^(discount|member discount|loyalty discount|coupon|promo|order discount)\b"#)
      guard amount > 0 else { continue }
      result.items.append(
        ReceiptItem(
          name: label.isEmpty ? "Item \(result.items.count+1)" : label,
          cents: credit ? -amount : amount, split: extra ? .proportional : .original))
    }
    return result
  }

  // Exercise the same local OCR path without requiring a private receipt.
  @MainActor static func sample() -> Data {
    renderReceipt(
      width: 800,
      height: 824,
      title: "Market Street Cafe",
      subtitle: "Order #184",
      entries: [
        ("Mushroom pasta", "$24.00", false),
        ("Salmon", "$32.00", false),
        ("Garlic bread", "$8.00", false),
        ("Lemonade", "$10.00", false),
        ("Subtotal", "$74.00", false),
        ("Sales tax", "$6.00", false),
        ("Tip", "$16.00", false),
        ("Total", "$96.00", true),
      ],
      dividerBeforeIndex: 4
    )
  }

  // Realistic email order confirmation screenshot exercising discounts, tax, and delivery tip.
  @MainActor static func emailSample() -> Data {
    renderReceipt(
      width: 800,
      height: 952,
      title: "Harbor Market Delivery",
      subtitle: "Order #4821",
      entries: [
        ("Organic produce", "$34.50", false),
        ("Sourdough & cheese", "$18.00", false),
        ("Coffee beans", "$22.00", false),
        ("Member discount", "-$6.50", false),
        ("Subtotal", "$68.00", false),
        ("Sales tax", "$5.44", false),
        ("Delivery tip", "$8.56", false),
        ("Order total", "$82.00", true),
      ],
      dividerBeforeIndex: 4
    )
  }

  private static func renderReceipt(
    width: Int,
    height: Int,
    title: String,
    subtitle: String,
    entries: [(label: String, price: String, bold: Bool)],
    dividerBeforeIndex: Int
  ) -> Data {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
    guard let ctx = CGContext(
      data: nil,
      width: width,
      height: height,
      bitsPerComponent: 8,
      bytesPerRow: 0,
      space: colorSpace,
      bitmapInfo: bitmapInfo
    ) else {
      return Data()
    }

    let white = CGColor(colorSpace: colorSpace, components: [1, 1, 1, 1])!
    let black = CGColor(colorSpace: colorSpace, components: [0.06, 0.06, 0.08, 1])!
    let subtle = CGColor(colorSpace: colorSpace, components: [0.35, 0.37, 0.42, 1])!
    let ruleColor = CGColor(colorSpace: colorSpace, components: [0.82, 0.84, 0.87, 1])!

    ctx.setFillColor(white)
    ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    ctx.textMatrix = .identity

    func drawText(
      _ text: String,
      y: CGFloat,
      size: CGFloat,
      rightAligned: Bool = false,
      bold: Bool = false,
      color: CGColor = black
    ) {
      let fontName = (bold ? "HelveticaNeue-Bold" : "HelveticaNeue") as CFString
      let font = CTFontCreateWithName(fontName, size, nil)
      let attributes: [CFString: Any] = [
        kCTFontAttributeName: font,
        kCTForegroundColorAttributeName: color,
      ]
      let attributed = CFAttributedStringCreate(
        kCFAllocatorDefault, text as CFString, attributes as CFDictionary)!
      let line = CTLineCreateWithAttributedString(attributed)
      let widthPoints = CTLineGetTypographicBounds(line, nil, nil, nil)
      let x: CGFloat = rightAligned ? CGFloat(width - 56) - CGFloat(widthPoints) : 56
      ctx.textPosition = CGPoint(x: x, y: y)
      CTLineDraw(line, ctx)
    }

    let topY = CGFloat(height - 110)
    drawText(title, y: topY, size: 44, bold: true)
    drawText(subtitle, y: topY - 56, size: 28, color: subtle)

    let firstRowY = topY - 148
    let rowStep: CGFloat = 68
    for (index, row) in entries.enumerated() {
      let extraGap: CGFloat = index >= dividerBeforeIndex ? 28 : 0
      let y = firstRowY - CGFloat(index) * rowStep - extraGap
      if index == dividerBeforeIndex {
        let lineY = y + 48
        ctx.setStrokeColor(ruleColor)
        ctx.setLineWidth(2)
        ctx.move(to: CGPoint(x: 56, y: lineY))
        ctx.addLine(to: CGPoint(x: CGFloat(width - 56), y: lineY))
        ctx.strokePath()
      }
      drawText(row.label, y: y, size: 32, rightAligned: false, bold: row.bold)
      drawText(row.price, y: y, size: 32, rightAligned: true, bold: row.bold)
    }

    guard let image = ctx.makeImage(),
      let mutableData = CFDataCreateMutable(kCFAllocatorDefault, 0),
      let destination = CGImageDestinationCreateWithData(
        mutableData, UTType.png.identifier as CFString, 1, nil)
    else {
      return Data()
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { return Data() }
    return mutableData as Data
  }
}
