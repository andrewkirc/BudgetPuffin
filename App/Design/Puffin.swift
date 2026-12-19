import SwiftUI

// The mascot. Its mood mirrors the state of the household's money.
enum PuffinMood: String, CaseIterable {
  case content, happy, alert, sleepy, proud, curious
}

// Placeholder drawing. The illustration pass replaces this file and keeps
// the same API: Puffin(mood:size:) and PuffinMark(size:).
struct Puffin: View {
  var mood = PuffinMood.content
  var size: CGFloat = 64
  var body: some View {
    ZStack {
      Ellipse().fill(Color(hex: 0x1C2630)).frame(width: size * 0.78, height: size * 0.92)
      Ellipse().fill(Color(hex: 0xFFFDF8)).frame(width: size * 0.5, height: size * 0.6)
        .offset(y: size * 0.12)
      Circle().fill(Color(hex: 0xFFFDF8)).frame(width: size * 0.44).offset(y: -size * 0.16)
      Circle().fill(Color(hex: 0x1C2630)).frame(width: size * 0.08)
        .offset(x: -size * 0.07, y: -size * 0.2)
      Triangle().fill(Tone.beak.fill).frame(width: size * 0.3, height: size * 0.2)
        .offset(x: size * 0.2, y: -size * 0.12)
    }
    .frame(width: size, height: size).accessibilityHidden(true)
  }
  private struct Triangle: Shape {
    func path(in rect: CGRect) -> Path {
      var p = Path()
      p.move(to: CGPoint(x: rect.minX, y: rect.minY))
      p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
      p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
      p.closeSubpath()
      return p
    }
  }
}

struct PuffinMark: View {
  var size: CGFloat = 28
  var body: some View { Puffin(mood: .content, size: size) }
}
