import CoreGraphics
import Foundation
import ImageIO
import Vision

// On-device recognition with Apple Vision. Nothing leaves the device. The
// parsing rules live in Core/ReceiptParse.swift so they stay testable.
extension ReceiptScan {
  // Decode with ImageIO so the same path works on the Mac, iPhone and iPad.
  // The thumbnail call also applies the photo's orientation.
  static func image(_ data: Data, maxPixels: Int = 4096) -> CGImage? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    return CGImageSourceCreateThumbnailAtIndex(
      source, 0,
      [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceThumbnailMaxPixelSize: maxPixels,
      ] as CFDictionary)
  }

  // Slow. Call it off the main thread.
  static func read(_ data: Data) throws -> ScanResult {
    guard let image = image(data) else { throw Failure.invalidImage }
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.recognitionLanguages = ["en-US"]
    request.usesLanguageCorrection = false
    request.minimumTextHeight = 0.004
    try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
    // A receipt's item and its right-aligned price often arrive as separate
    // observations. Group them into rows by their vertical centers.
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
}
