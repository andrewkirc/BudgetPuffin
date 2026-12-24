// SPDX-License-Identifier: MPL-2.0
import SwiftUI

extension Color {
  init(rgb: Int) {
    self.init(
      red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255,
      blue: Double(rgb & 255) / 255)
  }
  static func adaptive(_ day: Int, _ night: Int) -> Color {
    #if os(macOS)
      return Color(
        nsColor: NSColor(name: nil) { appearance in
          NSColor(
            Color(rgb: appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? night : day))
        })
    #else
      return Color(
        uiColor: UIColor { traits in
          UIColor(Color(rgb: traits.userInterfaceStyle == .dark ? night : day))
        })
    #endif
  }
  static let inkAccent = adaptive(0x00664F, 0x80E4BC)
  // Coral means a problem: a shortfall, an overdue bill or an error.
  static let coral = adaptive(0xAB3C20, 0xFF9777)
  static let subtle = adaptive(0x4B5E57, 0xBFD0C9)
  static let paper = adaptive(0xF8F8F2, 0x101B1A)
  static let panel = adaptive(0xFFFFFF, 0x192927)
  static let rail = adaptive(0xE8EFE8, 0x142421)
  static let tide = adaptive(0xCCECDD, 0x15463C)
  static let deep = adaptive(0x0C392F, 0xE1FAEA)
  // Amber means money spoken for: holds, planned costs and reserves.
  static let amber = adaptive(0x8A5A12, 0xF9C574)
  // Sea marks a second series, such as an alternative or a benefit.
  static let sea = adaptive(0x2F6690, 0x8FC7EE)
}
extension Font {
  // Grow headings and lead figures with the reader's text size. Stop at 1.5×
  // so a balance still fits on one line.
  static func editorial(_ size: CGFloat) -> Font {
    #if os(iOS)
      let scaled = UIFontMetrics(forTextStyle: .title1).scaledValue(for: size)
      return .system(
        size: min(max(size, scaled), size * 1.5), weight: .medium, design: .serif)
    #else
      return .system(size: size, weight: .medium, design: .serif)
    #endif
  }
}
extension View {
  func folio() -> some View {
    padding(18).frame(maxWidth: .infinity, alignment: .leading)
      .background(Color.panel, in: RoundedRectangle(cornerRadius: 18))
      .overlay(
        RoundedRectangle(cornerRadius: 18).strokeBorder(.primary.opacity(0.085), lineWidth: 1))
      .valuesAtEdge()
  }
}
extension EnvironmentValues {
  @Entry var compactCanvas = false
  // The narrowest phones, where a name and its amounts don't fit side by side.
  @Entry var narrowCanvas = false
}

// The coastline and its resident are drawn in point space, so the lookout
// stays sharp at both the sidebar and full-width sizes.
struct Coast: View {
  var portrait = false
  var blink = false
  @Environment(\.colorScheme) private var scheme
  var body: some View {
    Canvas { context, size in
      let dark = scheme == .dark
      let scale =
        portrait
        ? min(size.height / 90, size.width / 105) : min(size.height / 220, size.width / 350)
      context.translateBy(
        x: size.width - (portrait ? 305 : 420) * scale,
        y: size.height - (portrait ? 111 : 220) * scale)
      context.scaleBy(x: scale, y: scale)
      func paint(_ color: Int, _ path: String) {
        var shape = Path()
        var parts = path.split(separator: " ").makeIterator()
        func point() -> CGPoint {
          CGPoint(x: Double(parts.next()!)!, y: Double(parts.next()!)!)
        }
        while let op = parts.next() {
          switch op {
          case "M": shape.move(to: point())
          case "L": shape.addLine(to: point())
          case "Q":
            let a = point()
            shape.addQuadCurve(to: point(), control: a)
          case "C":
            let a = point()
            let b = point()
            shape.addCurve(to: point(), control1: a, control2: b)
          default: shape.closeSubpath()
          }
        }
        context.fill(shape, with: .color(Color(rgb: color)))
      }
      func circle(_ color: Int, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
        context.fill(
          Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
          with: .color(Color(rgb: color)))
      }
      let ink = 0x102E36
      let cream = 0xFFFAE7
      let bill = 0xF86033
      let gold = 0xFFBB4B
      if !portrait {
        // Sunset, paired guillemots and the far side of the inlet.
        circle(dark ? 0xFFBA74 : 0xFFAE61, 323, 88, 63)
        paint(
          dark ? 0xABDBBC : 0x38786A,
          "M 89 56 Q 100 55 105 63 Q 107 55 121 52 Q 110 58 106 68 Q 100 60 89 56 M 135 37 Q 143 37 148 41 Q 152 35 160 35 Q 152 39 149 46 Q 144 40 135 37"
        )
        paint(
          dark ? 0x437E70 : 0x83C9B0,
          "M 70 146 Q 126 127 155 134 Q 196 115 223 120 L 228 158 Z M 288 124 L 340 101 L 360 102 L 370 90 L 420 74 L 420 151 L 278 152 Z"
        )
        paint(
          dark ? 0x215F59 : 0x4AA594,
          "M 316 139 L 340 126 L 355 123 L 365 119 L 379 119 L 402 104 L 420 102 L 420 142 Z")
        paint(
          dark ? 0x28786C : 0x6EBFB1, "M 44 147 Q 116 141 156 142 L 420 138 L 420 220 L 68 220 Z")
        paint(
          dark ? 0x1B5F59 : 0x3F998D,
          "M 0 220 Q 66 159 104 161 Q 138 167 201 152 L 215 220 Z M 302 185 Q 349 165 420 169 L 420 220 L 302 220 Z"
        )
        paint(
          0xFFDD95,
          "M 279 142 L 374 142 L 323 146 Z M 306 149 L 354 149 L 326 152 Z M 319 156 L 362 156 L 348 158 Z"
        )
        paint(
          0xAEDED1,
          "M 78 150 L 121 149 L 109 151 Z M 116 157 L 181 155 L 141 158 Z M 348 163 L 397 161 L 359 164 Z M 383 153 L 420 151 L 420 154 Z M 58 173 L 95 172 L 84 174 Z"
        )
        paint(
          dark ? 0x0E3333 : 0x19514A,
          "M 50 220 L 70 205 L 120 199 L 144 185 L 180 183 L 212 173 L 262 179 L 285 171 L 325 182 L 360 189 L 420 173 L 420 220 Z"
        )
        paint(
          dark ? 0x468368 : 0x669E63,
          "M 50 220 L 65 204 L 112 195 L 153 178 L 193 183 L 246 170 L 278 176 L 296 172 L 353 198 L 311 191 L 272 192 L 233 187 L 182 204 L 142 197 Z"
        )
        paint(
          bill,
          "M 267 159 L 267 173 Q 254 170 251 178 L 280 179 L 275 160 Z M 293 159 L 300 174 Q 284 172 281 180 L 314 181 L 299 158 Z"
        )
        paint(
          ink,
          "M 264 75 C 275 35 330 38 333 81 Q 337 105 355 136 L 393 175 L 352 165 Q 321 182 274 169 Q 241 161 242 129 Q 243 111 264 75"
        )
        paint(
          cream,
          "M 264 99 Q 288 119 319 116 Q 347 140 340 159 Q 311 182 265 164 C 239 151 242 123 264 99")
        paint(0x234956, "M 307 114 C 346 104 357 162 384 173 Q 318 171 307 114")
        paint(
          ink,
          "M 326 127 Q 358 154 372 160 L 390 173 Q 356 165 326 127 M 318 142 Q 345 160 375 172 Q 344 170 318 142"
        )
        paint(
          0xA6D376,
          "M 141 188 Q 130 160 111 161 Q 130 173 141 188 M 146 186 Q 150 165 170 157 Q 155 170 146 186 M 171 191 Q 174 154 186 146 L 175 190 M 373 200 Q 395 171 422 164 Q 399 187 373 200 M 394 205 L 418 192 L 420 202 Z"
        )
        paint(
          0x27735B,
          "M 142 188 Q 141 162 128 149 Q 150 157 142 188 M 159 185 Q 146 148 150 137 Q 162 151 159 185 M 167 191 Q 197 157 203 162 L 175 191 M 361 199 Q 391 190 420 190 L 420 220 L 301 220 Z"
        )
        for (x, y) in [(130, 154), (149, 141), (179, 158), (390, 184), (407, 175)] {
          circle(gold, CGFloat(x), CGFloat(y), 4)
        }
      }
      if portrait {
        context.translateBy(x: 37, y: -4)
        context.scaleBy(x: 0.78, y: 0.9)
        paint(ink, "M 258 93 Q 248 41 293 39 C 321 35 342 61 340 92 L 342 117 L 274 116 Z")
      }
      paint(ink, "M 254 82 C 253 32 334 24 335 81 L 335 108 L 278 112 Z")
      paint(cream, "M 258 77 C 275 49 323 61 321 88 C 317 113 287 112 272 95 L 260 94 Z")
      paint(0xBCD7C9, "M 275 68 Q 308 56 320 79 Q 308 61 275 68")
      paint(
        ink,
        "M 279 83 L 284 71 Q 286 68 290 73 L 296 81 Q 290 93 280 85 Z M 284 88 L 288 94 L 290 88 Z")
      circle(bill, 287, 80, 6)
      circle(ink, 287, 80, 4.6)
      if !blink {
        circle(cream, 288.3, 78.7, 1.9)
      } else {
        paint(cream, "M 276 74 L 298 73 L 298 82 L 276 82 Z")
      }
      paint(ink, "M 209 106 Q 220 73 259 66 Q 269 73 272 94 Q 248 108 209 106")
      paint(gold, "M 211 103 Q 221 77 256 67 Q 266 74 269 94 L 258 98 Z")
      paint(ink, "M 237 75 L 254 69 Q 264 76 266 92 L 249 98 Z")
      paint(
        bill,
        "M 209 105 Q 215 83 237 75 Q 247 86 248 99 Q 229 105 209 105 M 211 106 Q 244 106 266 95 Q 252 111 211 106"
      )
      paint(0xFFAB42, "M 224 83 Q 233 87 236 99 Q 232 91 222 85 Z")
      circle(gold, 269, 94, 5.8)
    }.accessibilityHidden(true)
  }
}
