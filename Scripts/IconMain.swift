// Renders the BudgetPuffin · Harbor app icon from the same vector puffin the
// app draws (App/Design/Puffin.swift). Compiled and run by Scripts/icon.sh.
//
//   icon <AppIcon.appiconset folder>
//
// iOS gets one opaque, full-bleed 1024 px square. macOS gets the rounded tile
// with a transparent margin at every size from 16 to 1024 px. Each size is
// drawn directly, so the small sizes use the puffin's simplified detail level
// instead of a blurry downscale.
import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

private struct IconArt: View {
  let canvas: CGFloat  // the whole image, in pixels
  let tile: Bool  // macOS: a rounded tile inside a transparent margin

  var body: some View {
    let side = tile ? canvas * 824 / 1024 : canvas
    let radius = tile ? side * 185 / 824 : 0
    let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
    artwork(side)
      .clipShape(shape)
      .overlay {
        if tile {
          // A faint lip of light along the top edge, as on a physical tile.
          shape.strokeBorder(
            LinearGradient(
              colors: [Color.white.opacity(0.45), Color.white.opacity(0)], startPoint: .top,
              endPoint: .center), lineWidth: max(0.5, side * 0.006))
        }
      }
      .shadow(color: Color.black.opacity(tile ? 0.22 : 0), radius: canvas * 0.012, y: canvas * 0.008)
      .frame(width: canvas, height: canvas)
  }

  // A warm dawn: sun yellow above, beak orange below, with a soft halo
  // behind the head. The puffin is shown head and shoulders; the tiniest
  // sizes come in closer so the head and beak carry the silhouette.
  private func artwork(_ side: CGFloat) -> some View {
    let close = canvas <= 32
    let bird = side * (close ? 1.62 : 1.2)
    let at = close ? CGPoint(x: 0.47, y: 0.5) : CGPoint(x: 0.47, y: 0.45)
    return ZStack {
      LinearGradient(
        colors: [Color(hex: 0xFFDB73), Color(hex: 0xF9A94E), Color(hex: 0xEE6B2F)],
        startPoint: UnitPoint(x: 0.2, y: 0), endPoint: UnitPoint(x: 0.8, y: 1))
      RadialGradient(
        colors: [Color(hex: 0xFFF3CF).opacity(0.9), Color(hex: 0xFFF3CF).opacity(0)],
        center: UnitPoint(x: 0.5, y: 0.42), startRadius: side * 0.18, endRadius: side * 0.5)
    }
    .frame(width: side, height: side)
    .overlay(alignment: .topLeading) {
      PuffinFigure(mood: .content, size: bird, layer: .bird, rim: false)
        .offset(x: side * at.x - bird * 0.49, y: side * at.y - bird * 0.325)
    }
  }
}

@MainActor
private func render(px: Int, tile: Bool, to url: URL) throws {
  let view = IconArt(canvas: CGFloat(px), tile: tile).environment(\.colorScheme, .light)
  let renderer = ImageRenderer(content: view)
  renderer.scale = 1
  guard var image = renderer.cgImage else { throw IconError.render(px) }
  guard image.width == px, image.height == px else { throw IconError.size(px, image.width) }
  if !tile {
    // The iOS icon must have no alpha channel.
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    guard
      let ctx = CGContext(
        data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: space,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { throw IconError.render(px) }
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: px, height: px))
    guard let flat = ctx.makeImage() else { throw IconError.render(px) }
    image = flat
  }
  guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
  else { throw IconError.write(url.path) }
  CGImageDestinationAddImage(dest, image, nil)
  guard CGImageDestinationFinalize(dest) else { throw IconError.write(url.path) }
}

private enum IconError: Error {
  case render(Int), size(Int, Int), write(String)
}

@main
struct IconMain {
  @MainActor static func main() throws {
    let args = CommandLine.arguments
    guard args.count == 2 else {
      FileHandle.standardError.write("usage: icon <AppIcon.appiconset>\n".data(using: .utf8)!)
      exit(2)
    }
    let folder = URL(fileURLWithPath: args[1], isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

    var images: [[String: String]] = []
    try render(px: 1024, tile: false, to: folder.appendingPathComponent("icon-ios-1024.png"))
    images.append([
      "filename": "icon-ios-1024.png", "idiom": "universal", "platform": "ios", "size": "1024x1024",
    ])
    for points in [16, 32, 128, 256, 512] {
      for scale in [1, 2] {
        let name = "icon-mac-\(points)\(scale == 2 ? "@2x" : "").png"
        try render(px: points * scale, tile: true, to: folder.appendingPathComponent(name))
        images.append([
          "filename": name, "idiom": "mac", "scale": "\(scale)x", "size": "\(points)x\(points)",
        ])
      }
    }

    let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
    let json = try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
    try json.write(to: folder.appendingPathComponent("Contents.json"))
    print("wrote \(images.count) icons to \(folder.path)")
  }
}
