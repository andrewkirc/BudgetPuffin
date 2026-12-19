import SwiftUI

// The mascot. Its mood mirrors the state of the household's money.
enum PuffinMood: String, CaseIterable {
  case content, happy, alert, sleepy, proud, curious
}

// MARK: - Mascot

// A stout, friendly Atlantic puffin drawn entirely in vector paths. It keeps
// its own colors in light and dark, with a soft slate rim so the black back
// reads on the navy cards. Decorative only.
struct Puffin: View {
  var mood: PuffinMood
  var size: CGFloat
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  init(mood: PuffinMood = .content, size: CGFloat = 64) {
    self.mood = mood
    self.size = size
  }

  var body: some View {
    Group {
      if reduceMotion || size < 40 {
        PuffinFigure(mood: mood, size: size)
      } else {
        idle
      }
    }
    .frame(width: size, height: size)
    .accessibilityHidden(true)
  }

  // A slow bob and an occasional blink. Only offset and opacity animate, so
  // the drawings themselves are not repainted each frame.
  private var idle: some View {
    let eyes = PuffinPose(mood).eyes
    let blinks = eyes == .open || eyes == .wide
    return KeyframeAnimator(initialValue: PuffinIdle(), repeating: true) { value in
      ZStack {
        PuffinFigure(mood: mood, size: size, layer: .ground)
        ZStack {
          PuffinFigure(mood: mood, size: size, layer: .bird)
          if blinks {
            PuffinFigure(mood: mood, size: size, layer: .lids).opacity(value.lid)
          }
        }
        .offset(y: value.bob * size)
      }
    } keyframes: { _ in
      KeyframeTrack(\.bob) {
        CubicKeyframe(-0.012, duration: 1.5)
        CubicKeyframe(0, duration: 1.5)
        CubicKeyframe(-0.012, duration: 1.5)
        CubicKeyframe(0, duration: 1.5)
      }
      KeyframeTrack(\.lid) {
        LinearKeyframe(0, duration: 3.7)
        LinearKeyframe(1, duration: 0.07)
        LinearKeyframe(1, duration: 0.08)
        LinearKeyframe(0, duration: 0.09)
        LinearKeyframe(0, duration: 2.06)
      }
    }
  }
}

private struct PuffinIdle {
  var bob: CGFloat = 0
  var lid: Double = 0
}

// The simpler head-and-beak mark for small places such as the sidebar.
struct PuffinMark: View {
  var size: CGFloat
  init(size: CGFloat = 28) { self.size = size }
  var body: some View {
    Canvas { ctx, canvas in
      let painter = PuffinPainter(
        pose: PuffinPose(.content), size: size * 1.5, dark: ctx.environment.colorScheme == .dark)
      var g = ctx
      g.scaleBy(x: canvas.width / 100, y: canvas.height / 100)
      // Fit the head (x 23...80, y 7...58) into the square with a small margin.
      let k: CGFloat = 1.66
      g.translateBy(x: 50 - 51.5 * k, y: 50 - 32.5 * k)
      g.scaleBy(x: k, y: k)
      painter.drawHeadOnly(g)
    }
    .frame(width: size, height: size)
    .accessibilityHidden(true)
  }
}

// The static drawing. `Puffin` layers it for the idle animation; the icon
// script renders it directly.
struct PuffinFigure: View {
  enum Layer { case all, ground, bird, lids }
  var mood: PuffinMood
  var size: CGFloat
  var layer: Layer = .all
  var rim = true  // the soft outline that keeps the bird visible on any card

  var body: some View {
    Canvas { ctx, canvas in
      let painter = PuffinPainter(
        pose: PuffinPose(mood), size: size, dark: ctx.environment.colorScheme == .dark, rim: rim)
      var g = ctx
      g.scaleBy(x: canvas.width / 100, y: canvas.height / 100)
      switch layer {
      case .all:
        painter.drawGround(g)
        painter.drawBird(g)
      case .ground: painter.drawGround(g)
      case .bird: painter.drawBird(g)
      case .lids: painter.drawLids(g)
      }
    }
    .frame(width: size, height: size)
    .accessibilityHidden(true)
  }
}

// MARK: - Colors

// The bird's own colors. They stay the same in light and dark.
private enum Ink {
  static let black = Color(hex: 0x1D2631)
  static let blackLift = Color(hex: 0x3B4859)
  static let blackDeep = Color(hex: 0x0F141A)
  static let wing = Color(hex: 0x2A3441)
  static let wingLift = Color(hex: 0x465568)
  static let rim = Color(hex: 0x7A8BA0)
  static let face = Color(hex: 0xFCFAF5)
  static let faceShade = Color(hex: 0xD9D4CA)
  static let belly = Color(hex: 0xFFFEFA)
  static let bellyShade = Color(hex: 0xE2DCCF)
  static let eye = Color(hex: 0x131920)
  static let mark = Color(hex: 0x5A6573)
  static let beak = Color(hex: 0xF0602D)
  static let beakTip = Color(hex: 0xD8402A)
  static let beakLine = Color(hex: 0x9E3519)
  static let beakGlow = Color(hex: 0xFFA57A)
  static let ridge = Color(hex: 0xF8D468)
  static let plate = Color(hex: 0x8193AA)
  static let plateDeep = Color(hex: 0x66788F)
  static let mouth = Color(hex: 0x5A1C13)
  static let rosette = Color(hex: 0xF7B448)
  static let foot = Color(hex: 0xF37C37)
  static let footDeep = Color(hex: 0xC75820)
  static let blush = Color(hex: 0xF49A86)
  static let fish = Color(hex: 0xEEF4F8)
  static let fishBack = Color(hex: 0x4F86B0)
  static let fishLine = Color(hex: 0x3D5F7E)
  static let spark = Color(hex: 0xE8612A)
  static let zee = Color(hex: 0x8496AD)
}

// MARK: - Pose

// Everything a mood changes, in the drawing's 100-unit square.
private struct PuffinPose {
  enum Eyes { case open, wide, drowsy, smiling }
  enum Prop { case none, spark, zees, fish }
  var tilt: Double = 0  // head rotation in degrees, about the neck
  var stretch: CGFloat = 1  // body height, about the feet
  var chest: CGFloat = 1  // belly size
  var leftWing: Double = 8  // degrees; positive swings outward
  var rightWing: Double = 8
  var beakOpen: Double = 0  // degrees
  var smile: CGFloat = 0.45
  var eyes = Eyes.open
  var leftEye: CGFloat = 3.4
  var rightEye: CGFloat = 3.4
  var leftBrow: CGFloat = 0
  var rightBrow: CGFloat = 0
  var browTilt: Double = 0
  var blush: Double = 0.4
  var prop = Prop.none

  init(_ mood: PuffinMood) {
    switch mood {
    case .content:
      break
    case .happy:
      leftWing = 138
      smile = 1
      leftEye = 3.8
      rightEye = 3.8
      leftBrow = 0.8
      rightBrow = 0.8
      blush = 0.6
    case .alert:
      eyes = .wide
      stretch = 1.035
      leftWing = 26
      rightWing = 26
      beakOpen = 13
      smile = 0
      leftBrow = 2.6
      rightBrow = 2.6
      browTilt = 14
      blush = 0.2
      prop = .spark
    case .sleepy:
      eyes = .drowsy
      stretch = 0.975
      tilt = 6
      leftWing = 2
      rightWing = 2
      leftBrow = -0.6
      rightBrow = -0.6
      smile = 0.35
      blush = 0.5
      prop = .zees
    case .proud:
      eyes = .smiling
      chest = 1.07
      tilt = -5
      leftWing = -4
      rightWing = -4
      smile = 0.8
      blush = 0.55
      prop = .fish
    case .curious:
      tilt = -10
      leftEye = 3.0
      rightEye = 4.3
      leftBrow = -0.3
      rightBrow = 2.4
      smile = 0.2
      rightWing = 18
    }
  }
}

// MARK: - Painter

private struct PuffinPainter {
  let pose: PuffinPose
  let size: CGFloat  // on-screen points, to choose the level of detail
  var dark = false  // only the rim strength follows the appearance
  var rim = true
  private var rimShade: GraphicsContext.Shading {
    .color(Ink.rim.opacity(rim ? (dark ? 0.85 : 0.45) : 0))
  }

  private var detail: Bool { size >= 52 }
  private var small: Bool { size < 36 }
  private var tiny: Bool { size < 24 }
  // A width in drawing units that is never thinner than `pt` points on screen.
  private func line(_ units: CGFloat, min pt: CGFloat) -> CGFloat { max(units, pt * 100 / size) }

  private let neck = CGPoint(x: 49, y: 55)
  private let feet = CGPoint(x: 49, y: 96)
  private let leftEye = CGPoint(x: 38.5, y: 33)
  private let rightEye = CGPoint(x: 60, y: 30.6)
  private let gape = CGPoint(x: 49, y: 47.4)

  // MARK: Layers

  func drawGround(_ ctx: GraphicsContext) {
    var g = ctx
    g.translateBy(x: 49, y: 97.4)
    g.scaleBy(x: 1, y: 0.11)
    g.fill(
      Path(ellipseIn: CGRect(x: -26, y: -26, width: 52, height: 52)),
      with: .radialGradient(
        Gradient(colors: [Color.black.opacity(0.22), Color.black.opacity(0)]), center: .zero,
        startRadius: 0, endRadius: 26))
  }

  func drawBird(_ ctx: GraphicsContext) {
    let body = bodySpace(ctx)
    let head = headSpace(ctx)

    // Feet sit behind the body.
    drawFeet(body)

    // A soft rim around the whole silhouette, painted first so that the fills
    // below cover its inner edges.
    let rimWidth = line(2.6, min: 1.5)
    let rim = rimShade
    body.stroke(bodyPath, with: rim, lineWidth: rimWidth)
    for side in [Side.left, .right] {
      wingSpace(body, side).stroke(wingPath, with: rim, lineWidth: rimWidth)
    }
    head.stroke(headPath, with: rim, lineWidth: rimWidth)
    if pose.prop == .fish { drawFishRim(head, width: rimWidth) }

    // Body and belly.
    body.fill(
      bodyPath,
      with: .linearGradient(
        Gradient(colors: [Ink.blackLift, Ink.black, Ink.blackDeep]),
        startPoint: CGPoint(x: 26, y: 48), endPoint: CGPoint(x: 72, y: 94)))
    drawBelly(body)
    for side in [Side.left, .right] { drawWing(wingSpace(body, side)) }

    drawHead(head)
    drawProp(head)
  }

  func drawLids(_ ctx: GraphicsContext) {
    let head = headSpace(ctx)
    for (center, radius) in [(leftEye, eyeRadius(pose.leftEye)), (rightEye, eyeRadius(pose.rightEye))] {
      let r = pose.eyes == .wide ? radius * 1.32 : radius
      head.fill(
        Path(ellipseIn: CGRect(x: center.x - r * 1.2, y: center.y - r * 1.25, width: r * 2.4, height: r * 2.5)),
        with: .color(Ink.face))
      var lid = Path()
      lid.move(to: CGPoint(x: center.x - r, y: center.y + r * 0.1))
      lid.addQuadCurve(
        to: CGPoint(x: center.x + r, y: center.y + r * 0.1),
        control: CGPoint(x: center.x, y: center.y + r * 0.95))
      head.stroke(
        lid, with: .color(Ink.eye),
        style: StrokeStyle(lineWidth: line(1.4, min: 1), lineCap: .round))
    }
  }

  // The mark: just the head and beak, with the same parts.
  func drawHeadOnly(_ ctx: GraphicsContext) {
    ctx.stroke(headPath, with: rimShade, lineWidth: line(2.6, min: 1.2))
    drawHead(ctx)
  }

  // MARK: Spaces

  private enum Side { case left, right }

  private func bodySpace(_ ctx: GraphicsContext) -> GraphicsContext {
    var g = ctx
    g.translateBy(x: feet.x, y: feet.y)
    g.scaleBy(x: 1 + (pose.chest - 1) * 0.5, y: pose.stretch)
    g.translateBy(x: -feet.x, y: -feet.y)
    return g
  }

  private func headSpace(_ ctx: GraphicsContext) -> GraphicsContext {
    var g = ctx
    g.translateBy(x: neck.x, y: neck.y - (pose.stretch - 1) * 41)
    g.rotate(by: .degrees(pose.tilt))
    g.translateBy(x: -neck.x, y: -neck.y)
    return g
  }

  private func wingSpace(_ ctx: GraphicsContext, _ side: Side) -> GraphicsContext {
    var g = ctx
    switch side {
    case .left:
      g.translateBy(x: 25.5, y: 57)
      g.rotate(by: .degrees(pose.leftWing))
    case .right:
      g.translateBy(x: 72.5, y: 57)
      g.scaleBy(x: -1, y: 1)
      g.rotate(by: .degrees(pose.rightWing))
    }
    return g
  }

  // MARK: Paths

  private func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

  private var bodyPath: Path {
    var path = Path()
    path.move(to: p(49, 40))
    path.addCurve(to: p(77, 71), control1: p(66, 40), control2: p(77, 55))
    path.addCurve(to: p(49, 95.5), control1: p(77, 88), control2: p(65, 95.5))
    path.addCurve(to: p(21, 71), control1: p(33, 95.5), control2: p(21, 88))
    path.addCurve(to: p(49, 40), control1: p(21, 55), control2: p(32, 40))
    path.closeSubpath()
    return path
  }

  private var bellyPath: Path {
    var path = Path()
    path.move(to: p(50, 55.5))
    path.addCurve(to: p(69, 75), control1: p(61, 55.5), control2: p(69, 64))
    path.addCurve(to: p(50, 93.5), control1: p(69, 87), control2: p(60, 93.5))
    path.addCurve(to: p(31, 75), control1: p(40, 93.5), control2: p(31, 87))
    path.addCurve(to: p(50, 55.5), control1: p(31, 64), control2: p(39, 55.5))
    path.closeSubpath()
    return path
  }

  // A wing hanging from the shoulder at the origin.
  private var wingPath: Path {
    var path = Path()
    path.move(to: .zero)
    path.addCurve(to: p(-2, 27), control1: p(-7, 6), control2: p(-7.5, 20))
    path.addCurve(to: p(5, 5), control1: p(1.5, 21.5), control2: p(5.8, 12.5))
    path.addCurve(to: .zero, control1: p(4.2, 2), control2: p(2, 0))
    path.closeSubpath()
    return path
  }

  private var headPath: Path { Path(ellipseIn: CGRect(x: 23, y: 8, width: 52, height: 49.5)) }

  // The face reaches the cheeks, between the black cap and the black collar.
  private var facePath: Path { Path(ellipseIn: CGRect(x: 21.5, y: 19.5, width: 57, height: 34.5)) }

  // The black cap dips to a soft point over the forehead.
  private var capPeak: Path {
    var path = Path()
    path.move(to: p(34, 14))
    path.addQuadCurve(to: p(50, 25.5), control: p(44, 19))
    path.addQuadCurve(to: p(66, 14), control: p(56, 19))
    path.closeSubpath()
    return path
  }

  private var upperBeak: Path {
    var path = Path()
    path.move(to: p(48.5, 34.5))
    path.addCurve(to: p(79, 47.5), control1: p(57.5, 32.6), control2: p(72.5, 38.5))
    path.addCurve(to: gape, control1: p(70, 47.4), control2: p(58, 46.8))
    path.addCurve(to: p(48.5, 34.5), control1: p(46.4, 43.5), control2: p(46.4, 37.5))
    path.closeSubpath()
    return path
  }

  private var lowerBeak: Path {
    var path = Path()
    path.move(to: gape)
    path.addCurve(to: p(76, 47.9), control1: p(58, 46.8), control2: p(69, 47.6))
    path.addCurve(to: p(49.5, 54), control1: p(70.5, 53), control2: p(58.5, 55.6))
    path.addCurve(to: gape, control1: p(47.8, 52.4), control2: p(47.8, 49.4))
    path.closeSubpath()
    return path
  }

  // MARK: Parts

  private func drawFeet(_ g: GraphicsContext) {
    for x in [CGFloat(39.5), 58.5] {
      var foot = Path()
      foot.move(to: p(x - 1.5, 89.5))
      foot.addCurve(to: p(x - 7.5, 97.6), control1: p(x - 4.5, 92.5), control2: p(x - 8, 95.5))
      foot.addQuadCurve(to: p(x + 7, 97.6), control: p(x, 99.8))
      foot.addCurve(to: p(x + 2, 89.5), control1: p(x + 6.5, 95), control2: p(x + 4, 92.5))
      foot.closeSubpath()
      g.fill(
        foot,
        with: .linearGradient(
          Gradient(colors: [Ink.foot, Ink.footDeep]), startPoint: p(x, 92), endPoint: p(x, 99)))
      if detail {
        var toes = Path()
        toes.move(to: p(x, 93))
        toes.addLine(to: p(x - 3.2, 97.4))
        toes.move(to: p(x + 0.5, 93))
        toes.addLine(to: p(x + 3.2, 97.6))
        g.stroke(toes, with: .color(Ink.footDeep.opacity(0.8)), style: StrokeStyle(lineWidth: 0.7, lineCap: .round))
      }
    }
  }

  private func drawBelly(_ body: GraphicsContext) {
    var g = body
    g.translateBy(x: 50, y: 75)
    g.scaleBy(x: pose.chest, y: pose.chest)
    g.translateBy(x: -50, y: -75)
    g.fill(
      bellyPath,
      with: .radialGradient(
        Gradient(colors: [Ink.belly, Ink.belly, Ink.bellyShade]), center: p(54, 66),
        startRadius: 0, endRadius: 30))
  }

  private func drawWing(_ g: GraphicsContext) {
    g.fill(
      wingPath,
      with: .linearGradient(
        Gradient(colors: [Ink.wingLift, Ink.wing, Ink.blackDeep]), startPoint: p(0, 0),
        endPoint: p(0, 27)))
    if detail {
      // A soft feather edge.
      var edge = Path()
      edge.move(to: p(-4.8, 9))
      edge.addCurve(to: p(-2, 24), control1: p(-5.8, 14.5), control2: p(-4.4, 20.5))
      g.stroke(edge, with: .color(Color.white.opacity(0.10)), style: StrokeStyle(lineWidth: 1, lineCap: .round))
    }
  }

  private func drawHead(_ g: GraphicsContext) {
    let capShade = GraphicsContext.Shading.radialGradient(
      Gradient(colors: [Ink.blackLift, Ink.black, Ink.blackDeep]), center: p(40, 16), startRadius: 0,
      endRadius: 46)
    g.fill(headPath, with: capShade)

    // The white face disc with grey cheeks toward the back.
    var face = g
    face.clip(to: headPath)
    face.fill(
      facePath,
      with: .radialGradient(
        Gradient(colors: [Ink.face, Ink.face, Ink.faceShade]), center: p(52, 34), startRadius: 0,
        endRadius: 29))
    g.fill(capPeak, with: capShade)

    if pose.blush > 0 && !small {
      for c in [p(33.5, 40.5), p(67.8, 32.6)] {
        g.fill(
          Path(ellipseIn: CGRect(x: c.x - 3.6, y: c.y - 2, width: 7.2, height: 4)),
          with: .color(Ink.blush.opacity(pose.blush)))
      }
    }

    drawEye(g, at: leftEye, radius: eyeRadius(pose.leftEye), brow: pose.leftBrow, outward: -1)
    drawEye(g, at: rightEye, radius: eyeRadius(pose.rightEye), brow: pose.rightBrow, outward: 1)

    if pose.prop == .fish { drawFish(g) }
    drawBeak(g)
  }

  private func eyeRadius(_ r: CGFloat) -> CGFloat { small ? r * 1.18 : r }

  private func drawEye(_ g: GraphicsContext, at c: CGPoint, radius r: CGFloat, brow: CGFloat, outward: CGFloat) {
    // The puffin's small triangular marking above the eye doubles as a brow.
    if !small {
      var mark = g
      let base = c.y - (pose.eyes == .wide ? r * 1.32 : r) - 1.3 - brow
      mark.translateBy(x: c.x, y: base)
      mark.rotate(by: .degrees(pose.browTilt * Double(-outward)))
      var tri = Path()
      tri.move(to: p(-1.9, 0))
      tri.addQuadCurve(to: p(0, -2.7), control: p(-0.8, -1))
      tri.addQuadCurve(to: p(1.9, 0), control: p(0.8, -1))
      tri.closeSubpath()
      mark.fill(tri, with: .color(Ink.mark))
    }

    switch pose.eyes {
    case .open:
      openEye(g, c, r)
    case .wide:
      let w = r * 1.32
      g.fill(Path(ellipseIn: CGRect(x: c.x - w, y: c.y - w, width: w * 2, height: w * 2)), with: .color(.white))
      g.stroke(
        Path(ellipseIn: CGRect(x: c.x - w, y: c.y - w, width: w * 2, height: w * 2)), with: .color(Ink.eye),
        lineWidth: line(0.8, min: 0.6))
      openEye(g, c, r * 0.72)
    case .drowsy:
      // Heavy lids: a soft droop with a sliver of eye beneath.
      let top = c.y + r * 0.15
      var lower = Path()
      lower.move(to: p(c.x - r * 0.95, top))
      lower.addCurve(
        to: p(c.x + r * 0.95, top), control1: p(c.x - r * 0.8, c.y + r * 1.25),
        control2: p(c.x + r * 0.8, c.y + r * 1.25))
      lower.closeSubpath()
      g.fill(lower, with: .color(Ink.eye))
      var lid = Path()
      lid.move(to: p(c.x - r * 1.2, top + r * 0.25))
      lid.addQuadCurve(to: p(c.x + r * 1.2, top + r * 0.25), control: p(c.x, top - r * 0.35))
      g.stroke(lid, with: .color(Ink.eye), style: StrokeStyle(lineWidth: line(1.3, min: 0.9), lineCap: .round))
    case .smiling:
      var arc = Path()
      arc.move(to: p(c.x - r * 1.05, c.y + r * 0.45))
      arc.addQuadCurve(to: p(c.x + r * 1.05, c.y + r * 0.45), control: p(c.x, c.y - r * 1.25))
      g.stroke(arc, with: .color(Ink.eye), style: StrokeStyle(lineWidth: line(1.6, min: 1), lineCap: .round))
    }
  }

  private func openEye(_ g: GraphicsContext, _ c: CGPoint, _ r: CGFloat) {
    let rect = CGRect(x: c.x - r * 0.92, y: c.y - r, width: r * 1.84, height: r * 2)
    g.fill(Path(ellipseIn: rect), with: .color(Ink.eye))
    let h = r * 0.38
    g.fill(
      Path(ellipseIn: CGRect(x: c.x + r * 0.3 - h, y: c.y - r * 0.38 - h, width: h * 2, height: h * 2)),
      with: .color(.white))
    if !small {
      let s = r * 0.16
      g.fill(
        Path(ellipseIn: CGRect(x: c.x - r * 0.32 - s, y: c.y + r * 0.42 - s, width: s * 2, height: s * 2)),
        with: .color(.white.opacity(0.75)))
    }
  }

  private func drawBeak(_ g: GraphicsContext) {
    let open = pose.beakOpen
    if open > 0 {
      var mouth = Path()
      mouth.move(to: gape)
      mouth.addLine(to: p(76, 47.9))
      let rad = open * .pi / 180
      let dx: CGFloat = 27, dy: CGFloat = 0.5
      mouth.addLine(to: p(gape.x + dx * cos(rad) - dy * sin(rad), gape.y + dx * sin(rad) + dy * cos(rad)))
      mouth.closeSubpath()
      g.fill(mouth, with: .color(Ink.mouth))
    }

    var lower = g
    lower.translateBy(x: gape.x, y: gape.y)
    lower.rotate(by: .degrees(open))
    lower.translateBy(x: -gape.x, y: -gape.y)
    drawMandible(lower, lowerBeak)
    drawMandible(g, upperBeak, ridge: true)

    // The line where the halves meet, curling into a small smile at the gape.
    if open == 0 && !tiny {
      var seam = Path()
      seam.move(to: p(74, 47.8))
      seam.addCurve(to: p(50, 47.6), control1: p(66, 47.5), control2: p(57, 47))
      g.stroke(seam, with: .color(Ink.beakLine.opacity(0.85)), style: StrokeStyle(lineWidth: line(0.8, min: 0.5), lineCap: .round))
    }
    if !small {
      g.fill(
        Path(ellipseIn: CGRect(x: gape.x - 1.9, y: gape.y - 1.2, width: 3.8, height: 3.4)),
        with: .color(Ink.rosette))
    }
    if pose.smile > 0.3 && open == 0 && !small {
      var curl = Path()
      curl.move(to: p(gape.x - 0.8, gape.y + 0.6))
      curl.addQuadCurve(to: p(gape.x - 4.2, gape.y - 1.6 * pose.smile), control: p(gape.x - 3, gape.y + 1.4))
      g.stroke(curl, with: .color(Ink.eye.opacity(0.85)), style: StrokeStyle(lineWidth: line(1.1, min: 0.7), lineCap: .round))
    }
  }

  private func drawMandible(_ g: GraphicsContext, _ shape: Path, ridge: Bool = false) {
    var m = g
    m.clip(to: shape)
    m.fill(
      shape,
      with: .linearGradient(
        Gradient(colors: [Ink.beak, Ink.beakTip]), startPoint: p(56, 40), endPoint: p(79, 47)))
    // Blue-grey plate at the base, then the pale yellow ridge.
    var plate = Path()
    plate.move(to: p(40, 28))
    plate.addLine(to: p(54, 28))
    plate.addQuadCurve(to: p(54, 58), control: p(51.4, 43))
    plate.addLine(to: p(40, 58))
    plate.closeSubpath()
    m.fill(
      plate,
      with: .linearGradient(
        Gradient(colors: [Ink.plate, Ink.plateDeep]), startPoint: p(50, 34), endPoint: p(50, 52)))
    var band = Path()
    band.move(to: p(54, 28))
    band.addLine(to: p(57, 28))
    band.addQuadCurve(to: p(57, 58), control: p(54.4, 43))
    band.addLine(to: p(54, 58))
    band.addQuadCurve(to: p(54, 28), control: p(51.4, 43))
    band.closeSubpath()
    if !tiny { m.fill(band, with: .color(Ink.ridge)) }
    if detail {
      for x in [CGFloat(63.5), 69.5] {
        var groove = Path()
        groove.move(to: p(x, 28))
        groove.addQuadCurve(to: p(x, 58), control: p(x - 2.4, 43))
        m.stroke(groove, with: .color(Ink.beakGlow.opacity(0.75)), lineWidth: 0.8)
      }
    }
    if ridge && !small {
      var top = Path()
      top.move(to: p(57.5, 34.2))
      top.addCurve(to: p(77, 45.6), control1: p(64.5, 35.2), control2: p(72.5, 39.5))
      m.stroke(top, with: .color(Color.white.opacity(0.35)), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
    }
    g.stroke(shape, with: .color(Ink.beakLine.opacity(0.7)), lineWidth: line(0.6, min: 0.35))
  }

  private var fishTransform: (CGPoint, Double) { (p(67.5, 57), -10) }

  private var fishPath: Path {
    // A slim sandeel, held crosswise, its tail hanging below the beak.
    var path = Path()
    path.move(to: p(0, -12))
    path.addCurve(to: p(0.4, 9.5), control1: p(5.4, -7), control2: p(4.2, 5))
    path.addLine(to: p(4.8, 15))
    path.addQuadCurve(to: p(-0.2, 13.2), control: p(2, 13.1))
    path.addQuadCurve(to: p(-4.6, 15.2), control: p(-2.2, 13.4))
    path.addLine(to: p(-0.6, 9.5))
    path.addCurve(to: p(0, -12), control1: p(-4.2, 5), control2: p(-5.4, -7))
    path.closeSubpath()
    return path
  }

  private func fishSpace(_ g: GraphicsContext) -> GraphicsContext {
    var f = g
    let (at, angle) = fishTransform
    f.translateBy(x: at.x, y: at.y)
    f.rotate(by: .degrees(angle))
    return f
  }

  private func drawFishRim(_ head: GraphicsContext, width: CGFloat) {
    fishSpace(head).stroke(fishPath, with: rimShade, lineWidth: width * 0.6)
  }

  private func drawFish(_ g: GraphicsContext) {
    let f = fishSpace(g)
    f.fill(
      fishPath,
      with: .linearGradient(
        Gradient(colors: [Ink.fishBack, Ink.fish, Ink.fish]), startPoint: p(4, 0), endPoint: p(-4, 0)))
    f.stroke(fishPath, with: .color(Ink.fishLine), lineWidth: line(0.5, min: 0.4))
    f.fill(Path(ellipseIn: CGRect(x: -1.3, y: -5.2, width: 2.6, height: 2.6)), with: .color(Ink.eye))
  }

  private func drawProp(_ g: GraphicsContext) {
    switch pose.prop {
    case .none, .fish:
      break
    case .spark:
      var ticks = Path()
      ticks.move(to: p(68.5, 10.5))
      ticks.addLine(to: p(71.5, 5))
      ticks.move(to: p(74, 15))
      ticks.addLine(to: p(79.5, 11.5))
      ticks.move(to: p(76.5, 21.5))
      ticks.addLine(to: p(82.5, 20.5))
      g.stroke(ticks, with: .color(Ink.spark), style: StrokeStyle(lineWidth: line(2, min: 1.2), lineCap: .round))
    case .zees:
      for (x, y, s) in [(CGFloat(71), CGFloat(15), CGFloat(6)), (79, 6.5, 4.2)] {
        var z = Path()
        z.move(to: p(x, y))
        z.addLine(to: p(x + s, y))
        z.addLine(to: p(x, y + s))
        z.addLine(to: p(x + s, y + s))
        g.stroke(
          z, with: .color(Ink.zee),
          style: StrokeStyle(lineWidth: line(1.4, min: 0.9), lineCap: .round, lineJoin: .round))
      }
    }
  }
}

// MARK: - Decorative scenery

// A wide banner for long-view headers: a low sun settling on a layered sea.
struct HorizonArt: View {
  var height: CGFloat
  @Environment(\.colorScheme) private var scheme
  init(height: CGFloat = 120) { self.height = height }

  var body: some View {
    let dark = scheme == .dark
    Canvas { ctx, size in
      let w = size.width
      let h = size.height
      let horizon = h * 0.58
      let sunX = w * 0.72

      // Sky: dusk overhead, warming toward the horizon.
      ctx.fill(
        Path(CGRect(x: 0, y: 0, width: w, height: horizon + 1)),
        with: .linearGradient(
          Gradient(stops: [
            .init(color: Tone.dusk.fill.opacity(dark ? 0.30 : 0.20), location: 0),
            .init(color: Tone.plum.fill.opacity(dark ? 0.24 : 0.16), location: 0.5),
            .init(color: Tone.sun.fill.opacity(dark ? 0.36 : 0.55), location: 1),
          ]), startPoint: .zero, endPoint: CGPoint(x: 0, y: horizon)))

      // Glow and sun.
      ctx.fill(
        Path(ellipseIn: CGRect(x: sunX - h * 1.1, y: horizon - h * 0.9, width: h * 2.2, height: h * 1.8)),
        with: .radialGradient(
          Gradient(colors: [Tone.sun.fill.opacity(dark ? 0.40 : 0.50), Tone.sun.fill.opacity(0)]),
          center: CGPoint(x: sunX, y: horizon), startRadius: 0, endRadius: h * 0.9))
      let r = h * 0.22
      var sky = ctx
      sky.clip(to: Path(CGRect(x: 0, y: 0, width: w, height: horizon + 0.5)))
      sky.fill(
        Path(ellipseIn: CGRect(x: sunX - r, y: horizon - r * 0.82, width: r * 2, height: r * 2)),
        with: .linearGradient(
          Gradient(colors: [Tone.sun.fill, Tone.beak.fill]),
          startPoint: CGPoint(x: sunX, y: horizon - r), endPoint: CGPoint(x: sunX, y: horizon + r * 0.4)))

      // Two far birds.
      for (bx, by, s) in [(w * 0.2, h * 0.24, h * 0.05), (w * 0.25, h * 0.16, h * 0.035)] {
        var bird = Path()
        bird.move(to: CGPoint(x: bx - s, y: by))
        bird.addQuadCurve(to: CGPoint(x: bx, y: by + s * 0.2), control: CGPoint(x: bx - s * 0.5, y: by - s * 0.6))
        bird.addQuadCurve(to: CGPoint(x: bx + s, y: by), control: CGPoint(x: bx + s * 0.5, y: by - s * 0.6))
        ctx.stroke(
          bird, with: .color(Tone.dusk.ink.opacity(0.55)),
          style: StrokeStyle(lineWidth: max(1.2, s * 0.22), lineCap: .round, lineJoin: .round))
      }

      // Three bands of sea, far to near.
      func wave(_ top: CGFloat, _ amp: CGFloat, _ length: CGFloat, _ phase: CGFloat) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: top + amp * sin(phase)))
        var x: CGFloat = 0
        while x <= w {
          x += 3
          path.addLine(to: CGPoint(x: x, y: top + amp * sin(phase + x / length * 2 * .pi)))
        }
        path.addLine(to: CGPoint(x: w, y: h))
        path.addLine(to: CGPoint(x: 0, y: h))
        path.closeSubpath()
        return path
      }
      ctx.fill(wave(horizon, h * 0.008, w / 10, 0), with: .color(Palette.paper))
      ctx.fill(wave(horizon, h * 0.008, w / 10, 0), with: .color(Tone.sea.fill.opacity(dark ? 0.30 : 0.30)))
      // The sun's path on the water.
      for (i, k) in [0.06, 0.12, 0.19].enumerated() {
        let y = horizon + h * k
        let half = r * (1.1 - CGFloat(i) * 0.25)
        var glint = Path()
        glint.move(to: CGPoint(x: sunX - half, y: y))
        glint.addLine(to: CGPoint(x: sunX + half, y: y))
        ctx.stroke(
          glint, with: .color(Tone.sun.fill.opacity(0.75 - Double(i) * 0.15)),
          style: StrokeStyle(lineWidth: max(1.5, h * 0.018), lineCap: .round))
      }
      ctx.fill(wave(horizon + h * 0.16, h * 0.022, w / 6.5, 1.2), with: .color(Tone.dusk.fill.opacity(dark ? 0.34 : 0.30)))
      let front = wave(horizon + h * 0.29, h * 0.035, w / 4.2, 2.4)
      ctx.fill(front, with: .color(Tone.sea.fill.opacity(dark ? 0.55 : 0.66)))
      var crest = Path()
      var x: CGFloat = 0
      crest.move(to: CGPoint(x: 0, y: horizon + h * 0.29 + h * 0.035 * sin(2.4)))
      while x <= w {
        x += 3
        crest.addLine(to: CGPoint(x: x, y: horizon + h * 0.29 + h * 0.035 * sin(2.4 + x / (w / 4.2) * 2 * .pi)))
      }
      ctx.stroke(crest, with: .color(Color.white.opacity(dark ? 0.28 : 0.7)), lineWidth: max(1, h * 0.012))
    }
    .frame(maxWidth: .infinity)
    .frame(height: height)
    .accessibilityHidden(true)
  }
}

// A thin repeating wave line that fills the width.
struct WaveDivider: View {
  var tone: Tone
  var height: CGFloat
  init(tone: Tone = .sea, height: CGFloat = 10) {
    self.tone = tone
    self.height = height
  }

  var body: some View {
    Canvas { ctx, size in
      let mid = size.height / 2
      let amp = size.height * 0.28
      let length = max(12, size.height * 1.8)
      var path = Path()
      path.move(to: CGPoint(x: 0, y: mid))
      var x: CGFloat = 0
      while x < size.width {
        x += 1.5
        path.addLine(to: CGPoint(x: x, y: mid - amp * sin(x / length * 2 * .pi)))
      }
      ctx.stroke(
        path, with: .color(tone.fill.opacity(0.75)),
        style: StrokeStyle(lineWidth: max(1.2, size.height * 0.15), lineCap: .round, lineJoin: .round))
    }
    .frame(maxWidth: .infinity)
    .frame(height: height)
    .mask(
      LinearGradient(
        stops: [
          .init(color: .clear, location: 0), .init(color: .black, location: 0.08),
          .init(color: .black, location: 0.92), .init(color: .clear, location: 1),
        ], startPoint: .leading, endPoint: .trailing)
    )
    .accessibilityHidden(true)
  }
}
