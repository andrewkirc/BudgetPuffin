// SPDX-License-Identifier: MPL-2.0
// Compile with app/Sources/App/Coast.swift on macOS to regenerate the app icon from the masthead.
import SwiftUI

@main struct MakeIcon {
  @MainActor static func main() throws {
    let icon = ZStack {
      Color(rgb: 0xB3E6CE)
      Circle().fill(Color(rgb: 0xFFB255)).frame(width: 680).offset(x: 55, y: 20)
      Coast(portrait: true).frame(width: 885, height: 760).offset(x: -40, y: 12)
      Ellipse().fill(Color(rgb: 0x102E36)).frame(width: 760, height: 700).offset(x: 189, y: 535)
      Ellipse().fill(Color(rgb: 0xFFFAE7)).frame(width: 580, height: 590).offset(x: 65, y: 553)
    }.frame(width: 1024, height: 1024).clipped()
    let output = ImageRenderer(content: icon)
    let rep = NSBitmapImageRep(cgImage: output.cgImage!)
    try rep.representation(using: .png, properties: [:])!.write(
      to: URL(fileURLWithPath: "app/Art/Puffin.png"))
  }
}
