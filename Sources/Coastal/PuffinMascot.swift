import SwiftUI

#if canImport(UIKit)
import UIKit
#endif

// MARK: - Puffin State

/// Visual mood and contextual posture for Pip, the BudgetPuffin Atlantic Puffin mascot.
public enum PuffinState: String, CaseIterable, Equatable, Sendable {
  /// Healthy daily allowance and smooth checking runway.
  case calmWaters
  /// Upcoming checking shortfall or low balance ahead on the horizon.
  case watchfulTide
  /// Pending card hold or unposted authorization being tracked.
  case jugglingHold
  /// Spending comfortably below allowance pace.
  case underBudgetCatch
  /// Receipt item, bank match, or shared split waiting for review.
  case needsReview
  /// Daily allowance exceeded or negative balance active.
  case overBudget
  /// Shared household tabs or recent items cleanly settled.
  case settled

  /// Flexible initializer mapping raw values or external mood names cleanly into `PuffinState`.
  public init(moodName: String) {
    let normalized = moodName
      .trimmingCharacters(in: .whitespacesAndNewlines)
      .replacingOccurrences(of: "_", with: "")
      .replacingOccurrences(of: "-", with: "")
      .replacingOccurrences(of: " ", with: "")
      .lowercased()

    switch normalized {
    case "calmwaters", "calm", "steady", "healthy", "normal":
      self = .calmWaters
    case "watchfultide", "watchful", "shortfall", "warning", "caution":
      self = .watchfulTide
    case "jugglinghold", "juggling", "pending", "hold":
      self = .jugglingHold
    case "underbudgetcatch", "underbudget", "catch", "ahead", "surplus":
      self = .underBudgetCatch
    case "needsreview", "review", "unmatched", "question":
      self = .needsReview
    case "overbudget", "over", "negative", "deficit", "alert":
      self = .overBudget
    case "settled", "clear", "done", "balanced", "celebrate":
      self = .settled
    default:
      self = Self(rawValue: moodName) ?? .calmWaters
    }
  }

  /// Semantic accent color harmonized with `CoastalPalette`.
  public var accentColor: Color {
    switch self {
    case .calmWaters, .underBudgetCatch, .settled:
      CoastalPalette.fjordTeal
    case .watchfulTide, .jugglingHold, .needsReview:
      CoastalPalette.beaconAmber
    case .overBudget:
      CoastalPalette.cliffCrimson
    }
  }

  /// Subtle tinted wash for halos and companion cards.
  public var surfaceWash: Color {
    switch self {
    case .calmWaters, .underBudgetCatch, .settled:
      CoastalPalette.surfaceTint
    case .watchfulTide, .jugglingHold, .needsReview:
      CoastalPalette.amberTint
    case .overBudget:
      CoastalPalette.crimsonTint
    }
  }

  /// Matching `CoastalBadge.Tone` for companion strips.
  public var badgeTone: CoastalBadge.Tone {
    switch self {
    case .calmWaters, .underBudgetCatch, .settled:
      .teal
    case .watchfulTide, .jugglingHold, .needsReview:
      .amber
    case .overBudget:
      .crimson
    }
  }

  /// Concise VoiceOver description of Pip's current visual state.
  public var accessibilityDescription: String {
    switch self {
    case .calmWaters:
      "Pip the puffin resting calmly by steady waters"
    case .watchfulTide:
      "Pip the puffin beside a glowing amber lighthouse beacon"
    case .jugglingHold:
      "Pip the puffin tracking a floating pending hold slip"
    case .underBudgetCatch:
      "Pip the puffin celebrating with a silver-teal catch"
    case .needsReview:
      "Pip the puffin peering through an amber review glass"
    case .overBudget:
      "Pip the puffin sheltered calmly above a crimson tide line"
    case .settled:
      "Pip the puffin lifting a wing beside a sea-glass checkmark"
    }
  }
}

// MARK: - PuffinMascotView

/// Bespoke, multi-layered geometric Atlantic Puffin (`Fratercula arctica`) rendered in pure SwiftUI vector paths.
public struct PuffinMascotView: View {
  public let state: PuffinState
  public var size: CGFloat
  public var interactive: Bool
  public var onTap: (() -> Void)?

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.colorScheme) private var colorScheme

  @State private var isBlinking = false
  @State private var tapBounce: CGFloat = 0
  @State private var wingFlutter: Double = 0
  @State private var beakChirp: CGFloat = 0
  @State private var gentleFloat = false
  @State private var beaconPulse = false

  public init(
    state: PuffinState,
    size: CGFloat = 76,
    interactive: Bool = true,
    onTap: (() -> Void)? = nil
  ) {
    self.state = state
    self.size = size
    self.interactive = interactive
    self.onTap = onTap
  }

  private var baseWingAngle: Double {
    switch state {
    case .settled: -17
    case .underBudgetCatch: -13
    case .watchfulTide: -5
    case .overBudget: 7
    case .calmWaters, .jugglingHold, .needsReview: 0
    }
  }

  private var headTiltDegrees: Double {
    switch state {
    case .needsReview: -4
    case .overBudget: 3
    case .settled, .underBudgetCatch: -2
    default: 0
    }
  }

  public var body: some View {
    let artwork = Canvas { context, canvasSize in
      let side = min(canvasSize.width, canvasSize.height)
      let scale = side / 100.0
      context.translateBy(
        x: (canvasSize.width - side) / 2,
        y: (canvasSize.height - side) / 2
      )
      context.scaleBy(x: scale, y: scale)

      let palette = PuffinColors(isDark: colorScheme == .dark)
      let floatOffset: CGFloat = (!reduceMotion && gentleFloat) ? -1.4 : 0
      let bounceOffset: CGFloat = -tapBounce * 4.5

      // 1. Ambient circular halo + coastal perch / tide ripple
      drawBackdropAndPerch(in: &context, colors: palette, pulse: !reduceMotion && beaconPulse)

      // 2. Puffin figure (with gentle vertical float + tap bounce)
      context.drawLayer { layer in
        layer.translateBy(x: 0, y: floatOffset + bounceOffset)

        // Feet resting on perch
        drawWebbedFeet(in: &layer, colors: palette)

        // Slight posture tilt around torso center
        let tilt = headTiltDegrees + (tapBounce > 0 ? -3.5 * Double(tapBounce) : 0)
        if tilt != 0 {
          layer.translateBy(x: 49, y: 60)
          layer.rotate(by: .degrees(tilt))
          layer.translateBy(x: -49, y: -60)
        }

        // Tail, dark pelagic back, ivory chest, classic charcoal collar
        drawBodyAndPlumage(in: &layer, colors: palette)

        // Expressive articulated wing
        drawWing(
          in: &layer,
          colors: palette,
          angleDegrees: baseWingAngle + wingFlutter
        )

        // Iconic Fratercula arctica sea-mist cheek patch
        drawFacialMask(in: &layer, colors: palette)

        // Signature ridged Atlantic Puffin triangular beak
        drawRidgedBeak(in: &layer, colors: palette, chirp: beakChirp)

        // Expressive eye, natural blink, and state-aware brow
        drawEyeAndExpression(in: &layer, colors: palette, blinking: isBlinking)

        // Catch fish sits neatly in the beak if state is .underBudgetCatch
        if state == .underBudgetCatch {
          drawCatchFish(in: &layer, colors: palette)
        }
      }

      // 3. Purposeful vector state props
      drawStateProp(
        in: &context,
        colors: palette,
        floatPhase: (!reduceMotion && gentleFloat) ? 1.0 : 0.0,
        pulse: !reduceMotion && beaconPulse
      )
    }
    .frame(width: size, height: size)
    .contentShape(Circle())
    .task(id: reduceMotion) {
      guard !reduceMotion else {
        isBlinking = false
        gentleFloat = false
        beaconPulse = false
        return
      }
      withAnimation(.easeInOut(duration: 2.8).repeatForever(autoreverses: true)) {
        gentleFloat = true
      }
      withAnimation(.easeInOut(duration: 1.9).repeatForever(autoreverses: true)) {
        beaconPulse = true
      }
      await runBlinkLoop()
    }

    if interactive {
      artwork
        .onTapGesture {
          triggerTapInteraction()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(state.accessibilityDescription)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Double-tap to greet Pip")
    } else {
      artwork
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(state.accessibilityDescription)
    }
  }

  // MARK: - Interaction & Blink Loop

  private func runBlinkLoop() async {
    var cycle = 0
    while !Task.isCancelled {
      let pauseMs = (cycle % 3 == 1) ? 4400 : 3400
      do {
        try await Task.sleep(for: .milliseconds(pauseMs))
      } catch {
        break
      }
      guard !Task.isCancelled else { break }
      withAnimation(.easeInOut(duration: 0.07)) {
        isBlinking = true
      }
      do {
        try await Task.sleep(for: .milliseconds(120))
      } catch {
        break
      }
      guard !Task.isCancelled else { break }
      withAnimation(.easeOut(duration: 0.1)) {
        isBlinking = false
      }
      cycle += 1
    }
  }

  private func triggerTapInteraction() {
    #if canImport(UIKit)
    let generator = UIImpactFeedbackGenerator(style: .light)
    generator.impactOccurred()
    #endif

    if !reduceMotion {
      withAnimation(.spring(response: 0.22, dampingFraction: 0.55)) {
        tapBounce = 1.0
        wingFlutter = -24
        beakChirp = 1.0
      }
      Task { @MainActor in
        try? await Task.sleep(for: .milliseconds(190))
        withAnimation(.spring(response: 0.36, dampingFraction: 0.65)) {
          tapBounce = 0
          wingFlutter = 0
          beakChirp = 0
        }
      }
    }
    onTap?()
  }

  // MARK: - Vector Drawing Layers (100 × 100 Coordinate Space)

  private func drawBackdropAndPerch(
    in context: inout GraphicsContext,
    colors: PuffinColors,
    pulse: Bool
  ) {
    // Soft ambient circular sea-glass / state halo
    let haloRect = CGRect(x: 10, y: 12, width: 78, height: 78)
    let haloPath = Path(ellipseIn: haloRect)
    context.fill(haloPath, with: .color(colors.haloFill(for: state)))

    // Subtle hairline ring framing the ambient halo
    context.stroke(
      haloPath,
      with: .color(colors.stateAccent(for: state).opacity(colors.isDark ? 0.22 : 0.15)),
      lineWidth: 1
    )

    // Smooth coastal stone ledge under Pip's feet
    var perch = Path()
    perch.move(to: CGPoint(x: 20, y: 86.5))
    perch.addQuadCurve(to: CGPoint(x: 78, y: 86.5), control: CGPoint(x: 49, y: 81.5))
    perch.addQuadCurve(to: CGPoint(x: 20, y: 86.5), control: CGPoint(x: 49, y: 90.0))
    perch.closeSubpath()
    context.fill(perch, with: .color(colors.perchFill))

    // Primary tidal water arc colored by state
    var tideArc = Path()
    tideArc.move(to: CGPoint(x: 17, y: 88.5))
    tideArc.addQuadCurve(to: CGPoint(x: 81, y: 88.5), control: CGPoint(x: 49, y: 94.5))
    context.stroke(
      tideArc,
      with: .color(colors.stateAccent(for: state).opacity(colors.isDark ? 0.72 : 0.62)),
      style: StrokeStyle(lineWidth: 2.2, lineCap: .round)
    )

    // Secondary delicate ripple
    var ripple = Path()
    ripple.move(to: CGPoint(x: 31, y: 93.8))
    ripple.addQuadCurve(to: CGPoint(x: 67, y: 93.8), control: CGPoint(x: 49, y: 96.4))
    context.stroke(
      ripple,
      with: .color(colors.stateAccent(for: state).opacity(pulse ? 0.45 : 0.26)),
      style: StrokeStyle(lineWidth: 1.4, lineCap: .round)
    )
  }

  private func drawWebbedFeet(in context: inout GraphicsContext, colors: PuffinColors) {
    func footPath(centerX: CGFloat, baseY: CGFloat) -> Path {
      var p = Path()
      p.move(to: CGPoint(x: centerX - 1.5, y: baseY - 5.5))
      p.addLine(to: CGPoint(x: centerX + 1.8, y: baseY - 5.5))
      p.addLine(to: CGPoint(x: centerX + 5.6, y: baseY + 0.2))
      p.addQuadCurve(
        to: CGPoint(x: centerX + 1.2, y: baseY + 1.1),
        control: CGPoint(x: centerX + 3.5, y: baseY + 1.8)
      )
      p.addQuadCurve(
        to: CGPoint(x: centerX - 3.6, y: baseY + 0.5),
        control: CGPoint(x: centerX - 1.2, y: baseY + 1.7)
      )
      p.addQuadCurve(
        to: CGPoint(x: centerX - 1.5, y: baseY - 5.5),
        control: CGPoint(x: centerX - 3.0, y: baseY - 2.4)
      )
      p.closeSubpath()
      return p
    }

    // Back foot slightly darker for depth
    let leftFoot = footPath(centerX: 41.5, baseY: 84.5)
    context.fill(leftFoot, with: .color(colors.coralDeep))

    // Front foot in signature puffin coral
    let rightFoot = footPath(centerX: 54.0, baseY: 85.0)
    context.fill(rightFoot, with: .color(colors.coral))
  }

  private func drawBodyAndPlumage(in context: inout GraphicsContext, colors: PuffinColors) {
    // Neat short tail feathers
    var tail = Path()
    tail.move(to: CGPoint(x: 31, y: 65))
    tail.addLine(to: CGPoint(x: 19.5, y: 71.5))
    tail.addQuadCurve(to: CGPoint(x: 24.5, y: 76.5), control: CGPoint(x: 20.5, y: 75.5))
    tail.addLine(to: CGPoint(x: 35, y: 74.5))
    tail.closeSubpath()
    context.fill(tail, with: .color(colors.plumageDeep))

    // Sculpted Atlantic Puffin crown, back, and torso silhouette
    var body = Path()
    body.move(to: CGPoint(x: 50, y: 17.5))
    // Crown curving down back of neck and dorsal ridge
    body.addCurve(
      to: CGPoint(x: 27.5, y: 49),
      control1: CGPoint(x: 35.5, y: 17.5),
      control2: CGPoint(x: 29.5, y: 32)
    )
    // Lower back into round puffin hip
    body.addCurve(
      to: CGPoint(x: 47.5, y: 82.2),
      control1: CGPoint(x: 25.0, y: 67.5),
      control2: CGPoint(x: 34.5, y: 82.2)
    )
    // Full ivory belly curving up to chest
    body.addCurve(
      to: CGPoint(x: 66.5, y: 58.0),
      control1: CGPoint(x: 61.5, y: 82.2),
      control2: CGPoint(x: 68.2, y: 71.5)
    )
    // Neck & front throat up to brow
    body.addCurve(
      to: CGPoint(x: 62.5, y: 29.0),
      control1: CGPoint(x: 64.8, y: 45.5),
      control2: CGPoint(x: 66.0, y: 36.5)
    )
    // Forehead to crown apex
    body.addCurve(
      to: CGPoint(x: 50, y: 17.5),
      control1: CGPoint(x: 60.0, y: 21.0),
      control2: CGPoint(x: 56.0, y: 17.5)
    )
    body.closeSubpath()

    context.fill(body, with: .color(colors.plumage))

    // Moonlit dorsal rim highlight (keeps Pip crisp & sculptural in Dark Mode too)
    var rim = Path()
    rim.move(to: CGPoint(x: 52.5, y: 18.8))
    rim.addCurve(
      to: CGPoint(x: 29.0, y: 48.5),
      control1: CGPoint(x: 37.5, y: 18.8),
      control2: CGPoint(x: 31.2, y: 32.5)
    )
    context.stroke(
      rim,
      with: .color(colors.plumageRim),
      style: StrokeStyle(lineWidth: 1.6, lineCap: .round)
    )

    // Warm ivory chest clipped cleanly inside the body silhouette
    context.drawLayer { chestLayer in
      chestLayer.clip(to: body)

      var chest = Path()
      chest.move(to: CGPoint(x: 52.5, y: 44.5))
      chest.addCurve(
        to: CGPoint(x: 42.5, y: 66.5),
        control1: CGPoint(x: 43.0, y: 47.5),
        control2: CGPoint(x: 40.5, y: 57.5)
      )
      chest.addCurve(
        to: CGPoint(x: 56.5, y: 83.0),
        control1: CGPoint(x: 44.2, y: 75.5),
        control2: CGPoint(x: 49.0, y: 83.0)
      )
      chest.addLine(to: CGPoint(x: 72.0, y: 83.0))
      chest.addLine(to: CGPoint(x: 72.0, y: 44.5))
      chest.closeSubpath()
      chestLayer.fill(chest, with: .color(colors.chestIvory))

      // Subtle cool under-belly shading for gentle sculptural volume
      var bellyShade = Path()
      bellyShade.move(to: CGPoint(x: 41.0, y: 75.5))
      bellyShade.addQuadCurve(
        to: CGPoint(x: 68.0, y: 73.5),
        control: CGPoint(x: 54.0, y: 82.0)
      )
      bellyShade.addLine(to: CGPoint(x: 68.0, y: 84.0))
      bellyShade.addLine(to: CGPoint(x: 41.0, y: 84.0))
      bellyShade.closeSubpath()
      chestLayer.fill(bellyShade, with: .color(colors.chestShadow))

      // Iconic dark Atlantic Puffin neck collar sweeping cleanly above the chest
      var collar = Path()
      collar.move(to: CGPoint(x: 34.0, y: 39.5))
      collar.addQuadCurve(
        to: CGPoint(x: 65.5, y: 43.0),
        control: CGPoint(x: 50.5, y: 48.0)
      )
      collar.addLine(to: CGPoint(x: 65.5, y: 47.8))
      collar.addQuadCurve(
        to: CGPoint(x: 34.0, y: 45.0),
        control: CGPoint(x: 50.5, y: 52.5)
      )
      collar.closeSubpath()
      chestLayer.fill(collar, with: .color(colors.plumageDeep))
    }
  }

  private func drawWing(
    in context: inout GraphicsContext,
    colors: PuffinColors,
    angleDegrees: Double
  ) {
    context.drawLayer { wingLayer in
      // Rotate gracefully around Pip's shoulder pivot
      wingLayer.translateBy(x: 37.5, y: 48.5)
      wingLayer.rotate(by: .degrees(angleDegrees))
      wingLayer.translateBy(x: -37.5, y: -48.5)

      var wing = Path()
      wing.move(to: CGPoint(x: 38.5, y: 46.5))
      wing.addCurve(
        to: CGPoint(x: 27.5, y: 69.5),
        control1: CGPoint(x: 30.0, y: 49.5),
        control2: CGPoint(x: 26.2, y: 60.5)
      )
      wing.addCurve(
        to: CGPoint(x: 48.5, y: 65.5),
        control1: CGPoint(x: 29.0, y: 76.5),
        control2: CGPoint(x: 43.5, y: 74.5)
      )
      wing.addCurve(
        to: CGPoint(x: 38.5, y: 46.5),
        control1: CGPoint(x: 52.5, y: 58.0),
        control2: CGPoint(x: 46.0, y: 45.0)
      )
      wing.closeSubpath()

      wingLayer.fill(wing, with: .color(colors.wingFill))
      wingLayer.stroke(
        wing,
        with: .color(colors.plumageRim.opacity(0.85)),
        style: StrokeStyle(lineWidth: 1.1, lineJoin: .round)
      )

      // Subtle inner feather-edge sheen
      var featherArc = Path()
      featherArc.move(to: CGPoint(x: 35.5, y: 54.0))
      featherArc.addQuadCurve(
        to: CGPoint(x: 34.5, y: 68.5),
        control: CGPoint(x: 31.8, y: 61.5)
      )
      wingLayer.stroke(
        featherArc,
        with: .color(colors.plumageRim.opacity(0.45)),
        style: StrokeStyle(lineWidth: 1.0, lineCap: .round)
      )
    }
  }

  private func drawFacialMask(in context: inout GraphicsContext, colors: PuffinColors) {
    // Classic Atlantic Puffin pale dove-mist cheek patch
    var mask = Path()
    mask.move(to: CGPoint(x: 55.0, y: 24.5))
    mask.addCurve(
      to: CGPoint(x: 41.2, y: 34.5),
      control1: CGPoint(x: 46.0, y: 24.0),
      control2: CGPoint(x: 41.0, y: 28.5)
    )
    mask.addCurve(
      to: CGPoint(x: 56.5, y: 44.2),
      control1: CGPoint(x: 41.4, y: 41.0),
      control2: CGPoint(x: 48.0, y: 44.8)
    )
    mask.addCurve(
      to: CGPoint(x: 63.2, y: 33.8),
      control1: CGPoint(x: 62.0, y: 43.6),
      control2: CGPoint(x: 64.0, y: 39.0)
    )
    mask.addCurve(
      to: CGPoint(x: 55.0, y: 24.5),
      control1: CGPoint(x: 62.6, y: 28.0),
      control2: CGPoint(x: 59.5, y: 24.8)
    )
    mask.closeSubpath()

    context.fill(mask, with: .color(colors.cheekPatch))

    // Delicate puffin cheek-furrow line curving back from the eye
    var furrow = Path()
    furrow.move(to: CGPoint(x: 51.0, y: 33.8))
    furrow.addQuadCurve(
      to: CGPoint(x: 44.2, y: 36.2),
      control: CGPoint(x: 47.4, y: 35.6)
    )
    context.stroke(
      furrow,
      with: .color(colors.cheekFurrow),
      style: StrokeStyle(lineWidth: 1.0, lineCap: .round)
    )
  }

  private func drawRidgedBeak(
    in context: inout GraphicsContext,
    colors: PuffinColors,
    chirp: CGFloat
  ) {
    // Full plump Atlantic Puffin triangular bill outline
    var beak = Path()
    beak.move(to: CGPoint(x: 60.8, y: 27.6))
    // Curved upper culmen sweeping forward to the hooked vermilion tip
    beak.addCurve(
      to: CGPoint(x: 84.5, y: 38.6),
      control1: CGPoint(x: 72.5, y: 26.8),
      control2: CGPoint(x: 82.5, y: 31.5)
    )
    // Gently rounded tip & lower mandible
    beak.addCurve(
      to: CGPoint(x: 60.5, y: 42.6 + chirp * 1.4),
      control1: CGPoint(x: 82.0, y: 42.8 + chirp * 0.8),
      control2: CGPoint(x: 70.0, y: 44.2 + chirp * 1.3)
    )
    // Vertical basal curve meeting the cheek patch
    beak.addQuadCurve(
      to: CGPoint(x: 60.8, y: 27.6),
      control: CGPoint(x: 63.0, y: 35.0)
    )
    beak.closeSubpath()

    // Clip three iconic color bands into the triangular beak silhouette
    context.drawLayer { beakLayer in
      beakLayer.clip(to: beak)

      // 1. Vibrant coral-vermilion outer tip
      beakLayer.fill(
        Path(CGRect(x: 60, y: 25, width: 28, height: 22)),
        with: .color(colors.coral)
      )

      // 2. Golden-amber vertical ridge band in the middle
      var amberBand = Path()
      amberBand.move(to: CGPoint(x: 66.5, y: 25.5))
      amberBand.addQuadCurve(
        to: CGPoint(x: 65.8, y: 45.0),
        control: CGPoint(x: 70.0, y: 35.0)
      )
      amberBand.addLine(to: CGPoint(x: 73.2, y: 45.0))
      amberBand.addQuadCurve(
        to: CGPoint(x: 73.5, y: 25.5),
        control: CGPoint(x: 76.5, y: 35.0)
      )
      amberBand.closeSubpath()
      beakLayer.fill(amberBand, with: .color(colors.beakGold))

      // 3. Slate-blue basal plate closest to the face
      var slateBase = Path()
      slateBase.move(to: CGPoint(x: 59.5, y: 25.5))
      slateBase.addLine(to: CGPoint(x: 67.8, y: 25.5))
      slateBase.addQuadCurve(
        to: CGPoint(x: 67.2, y: 45.0),
        control: CGPoint(x: 70.6, y: 35.0)
      )
      slateBase.addLine(to: CGPoint(x: 59.5, y: 45.0))
      slateBase.closeSubpath()
      beakLayer.fill(slateBase, with: .color(colors.beakSlate))

      // Crisp ivory ridge grooves (signature Atlantic Puffin summer bill detail)
      var groove1 = Path()
      groove1.move(to: CGPoint(x: 74.2, y: 28.0))
      groove1.addQuadCurve(
        to: CGPoint(x: 73.2, y: 42.2),
        control: CGPoint(x: 76.4, y: 35.0)
      )
      beakLayer.stroke(
        groove1,
        with: .color(Color.white.opacity(0.68)),
        style: StrokeStyle(lineWidth: 1.1, lineCap: .round)
      )

      var groove2 = Path()
      groove2.move(to: CGPoint(x: 78.2, y: 30.5))
      groove2.addQuadCurve(
        to: CGPoint(x: 77.2, y: 41.2),
        control: CGPoint(x: 79.8, y: 35.8)
      )
      beakLayer.stroke(
        groove2,
        with: .color(Color.white.opacity(0.45)),
        style: StrokeStyle(lineWidth: 0.9, lineCap: .round)
      )

      // Subtle bill parting / smile line
      var mouthLine = Path()
      mouthLine.move(to: CGPoint(x: 61.5, y: 37.8))
      mouthLine.addQuadCurve(
        to: CGPoint(x: 83.2, y: 38.8),
        control: CGPoint(x: 73.0, y: 38.6 + chirp * 1.4)
      )
      beakLayer.stroke(
        mouthLine,
        with: .color(colors.plumageDeep.opacity(0.48)),
        style: StrokeStyle(lineWidth: 0.95 + chirp * 0.7, lineCap: .round)
      )
    }

    // Crisp hairline contour around beak
    context.stroke(
      beak,
      with: .color(colors.plumageDeep.opacity(colors.isDark ? 0.45 : 0.25)),
      style: StrokeStyle(lineWidth: 0.9, lineJoin: .round)
    )

    // Signature golden rictal rosette dot at corner of the puffin's mouth
    let rosette = Path(ellipseIn: CGRect(x: 59.3, y: 36.4, width: 3.2, height: 3.2))
    context.fill(rosette, with: .color(colors.beakGold))
  }

  private func drawEyeAndExpression(
    in context: inout GraphicsContext,
    colors: PuffinColors,
    blinking: Bool
  ) {
    let eyeCenter = CGPoint(x: 54.4, y: 31.2)

    // Classic tiny coral-vermilion puffin eye ring
    let eyeRing = Path(
      ellipseIn: CGRect(x: eyeCenter.x - 3.2, y: eyeCenter.y - 3.2, width: 6.4, height: 6.4)
    )
    context.stroke(eyeRing, with: .color(colors.coral.opacity(0.75)), lineWidth: 0.9)

    if blinking {
      // Gentle curved blink lid
      var lid = Path()
      lid.move(to: CGPoint(x: eyeCenter.x - 2.6, y: eyeCenter.y + 0.3))
      lid.addQuadCurve(
        to: CGPoint(x: eyeCenter.x + 2.6, y: eyeCenter.y + 0.3),
        control: CGPoint(x: eyeCenter.x, y: eyeCenter.y + 1.8)
      )
      context.stroke(
        lid,
        with: .color(colors.eyeDark),
        style: StrokeStyle(lineWidth: 1.5, lineCap: .round)
      )
    } else {
      // Expressive dark iris
      let iris = Path(
        ellipseIn: CGRect(x: eyeCenter.x - 2.5, y: eyeCenter.y - 2.5, width: 5.0, height: 5.0)
      )
      context.fill(iris, with: .color(colors.eyeDark))

      // Crisp specular highlight
      let glint = Path(
        ellipseIn: CGRect(x: eyeCenter.x + 0.3, y: eyeCenter.y - 1.8, width: 1.6, height: 1.6)
      )
      context.fill(glint, with: .color(Color.white))
    }

    // State-specific brow / cheek expression
    switch state {
    case .watchfulTide, .overBudget:
      var brow = Path()
      brow.move(to: CGPoint(x: 50.8, y: 26.8))
      brow.addLine(to: CGPoint(x: 57.6, y: 28.4))
      context.stroke(
        brow,
        with: .color(colors.plumageDeep),
        style: StrokeStyle(lineWidth: 1.45, lineCap: .round)
      )

    case .needsReview:
      var curiousBrow = Path()
      curiousBrow.move(to: CGPoint(x: 51.0, y: 27.6))
      curiousBrow.addQuadCurve(
        to: CGPoint(x: 57.5, y: 26.8),
        control: CGPoint(x: 54.4, y: 25.4)
      )
      context.stroke(
        curiousBrow,
        with: .color(colors.plumageDeep),
        style: StrokeStyle(lineWidth: 1.35, lineCap: .round)
      )

    case .underBudgetCatch, .settled:
      if !blinking {
        // Subtle happy upturned lower-cheek crescent
        var smileArc = Path()
        smileArc.move(to: CGPoint(x: 51.8, y: 34.8))
        smileArc.addQuadCurve(
          to: CGPoint(x: 57.2, y: 34.5),
          control: CGPoint(x: 54.5, y: 33.4)
        )
        context.stroke(
          smileArc,
          with: .color(colors.cheekPatch),
          style: StrokeStyle(lineWidth: 1.6, lineCap: .round)
        )
      }

    case .calmWaters, .jugglingHold:
      break
    }
  }

  // MARK: - Purposeful State Props

  private func drawCatchFish(in context: inout GraphicsContext, colors: PuffinColors) {
    // Sleek silver-teal North Atlantic sand-eel / fish held neatly across Pip's beak
    context.drawLayer { fishLayer in
      fishLayer.translateBy(x: 80.5, y: 40.5)
      fishLayer.rotate(by: .degrees(14))
      fishLayer.translateBy(x: -80.5, y: -40.5)

      var fishBody = Path()
      fishBody.move(to: CGPoint(x: 71.0, y: 40.5))
      fishBody.addQuadCurve(
        to: CGPoint(x: 88.5, y: 40.5),
        control: CGPoint(x: 79.5, y: 36.2)
      )
      fishBody.addQuadCurve(
        to: CGPoint(x: 71.0, y: 40.5),
        control: CGPoint(x: 79.5, y: 44.8)
      )
      fishBody.closeSubpath()

      // Forked tail fin
      var tailFin = Path()
      tailFin.move(to: CGPoint(x: 87.2, y: 40.5))
      tailFin.addLine(to: CGPoint(x: 92.6, y: 37.3))
      tailFin.addLine(to: CGPoint(x: 90.8, y: 40.5))
      tailFin.addLine(to: CGPoint(x: 92.6, y: 43.7))
      tailFin.closeSubpath()

      fishLayer.fill(tailFin, with: .color(colors.teal))
      fishLayer.fill(fishBody, with: .color(colors.fishSilver))
      fishLayer.stroke(
        fishBody,
        with: .color(colors.teal),
        style: StrokeStyle(lineWidth: 1.0, lineJoin: .round)
      )

      // Tiny fish eye
      let fishEye = Path(ellipseIn: CGRect(x: 73.6, y: 39.4, width: 1.6, height: 1.6))
      fishLayer.fill(fishEye, with: .color(colors.eyeDark))
    }
  }

  private func drawStateProp(
    in context: inout GraphicsContext,
    colors: PuffinColors,
    floatPhase: CGFloat,
    pulse: Bool
  ) {
    switch state {
    case .calmWaters:
      // Quiet twin water shimmer dashes
      var d1 = Path()
      d1.move(to: CGPoint(x: 75, y: 81.5))
      d1.addLine(to: CGPoint(x: 81.5, y: 81.5))
      context.stroke(
        d1,
        with: .color(colors.teal.opacity(0.45)),
        style: StrokeStyle(lineWidth: 1.6, lineCap: .round)
      )
      var d2 = Path()
      d2.move(to: CGPoint(x: 78, y: 78.2))
      d2.addLine(to: CGPoint(x: 82.2, y: 78.2))
      context.stroke(
        d2,
        with: .color(colors.teal.opacity(0.32)),
        style: StrokeStyle(lineWidth: 1.3, lineCap: .round)
      )

    case .watchfulTide:
      // Glowing coastal lighthouse beacon beside Pip
      let cx: CGFloat = 83.0
      let cy: CGFloat = 65.5

      // Soft pulsing beacon halo
      let outerRadius: CGFloat = pulse ? 13.5 : 10.8
      let glow = Path(
        ellipseIn: CGRect(
          x: cx - outerRadius,
          y: cy - outerRadius,
          width: outerRadius * 2,
          height: outerRadius * 2
        )
      )
      context.fill(glow, with: .color(colors.amber.opacity(pulse ? 0.28 : 0.16)))

      // Subtle light rays
      for angleDeg in [-150.0, -30.0, 0.0, 180.0] {
        let rad = angleDeg * .pi / 180.0
        var ray = Path()
        ray.move(to: CGPoint(x: cx + cos(rad) * 6.4, y: cy + sin(rad) * 6.4))
        ray.addLine(to: CGPoint(x: cx + cos(rad) * 9.8, y: cy + sin(rad) * 9.8))
        context.stroke(
          ray,
          with: .color(colors.amber.opacity(0.82)),
          style: StrokeStyle(lineWidth: 1.3, lineCap: .round)
        )
      }

      // Lantern base & slate cap
      let base = Path(
        roundedRect: CGRect(x: cx - 5.0, y: cy + 4.8, width: 10.0, height: 3.8),
        cornerRadius: 1.5
      )
      context.fill(base, with: .color(colors.plumage))

      let glass = Path(
        roundedRect: CGRect(x: cx - 4.1, y: cy - 3.8, width: 8.2, height: 8.8),
        cornerRadius: 1.8
      )
      context.fill(glass, with: .color(colors.amber))
      context.stroke(glass, with: .color(colors.plumage), lineWidth: 1.15)

      // Lantern inner warm core
      let core = Path(ellipseIn: CGRect(x: cx - 2.0, y: cy - 1.4, width: 4.0, height: 4.0))
      context.fill(core, with: .color(Color.white.opacity(0.95)))

      var roof = Path()
      roof.move(to: CGPoint(x: cx - 5.4, y: cy - 3.6))
      roof.addLine(to: CGPoint(x: cx, y: cy - 8.6))
      roof.addLine(to: CGPoint(x: cx + 5.4, y: cy - 3.6))
      roof.closeSubpath()
      context.fill(roof, with: .color(colors.plumage))

    case .jugglingHold:
      // Floating pending receipt / hold ticket bobbing calmly near Pip's beak
      let yBob = -floatPhase * 2.2
      context.drawLayer { slipLayer in
        slipLayer.translateBy(x: 82.0, y: 21.0 + yBob)
        slipLayer.rotate(by: .degrees(8))
        slipLayer.translateBy(x: -82.0, y: -(21.0 + yBob))

        let rect = CGRect(x: 75.0, y: 13.5 + yBob, width: 13.6, height: 15.2)
        let slip = Path(roundedRect: rect, cornerRadius: 2.6)
        slipLayer.fill(slip, with: .color(colors.ticketFill))
        slipLayer.stroke(slip, with: .color(colors.amber), lineWidth: 1.25)

        // Ledger text lines on the hold slip
        for idx in 0..<3 {
          let lineY = rect.minY + 4.4 + CGFloat(idx) * 3.3
          let lineW: CGFloat = idx == 2 ? 5.6 : 8.2
          var l = Path()
          l.move(to: CGPoint(x: rect.minX + 2.6, y: lineY))
          l.addLine(to: CGPoint(x: rect.minX + 2.6 + lineW, y: lineY))
          slipLayer.stroke(
            l,
            with: .color(colors.ticketLine),
            style: StrokeStyle(lineWidth: 1.15, lineCap: .round)
          )
        }

        // Amber pending indicator pip at top-right corner
        let dot = Path(ellipseIn: CGRect(x: rect.maxX - 3.2, y: rect.minY - 1.6, width: 4.8, height: 4.8))
        slipLayer.fill(dot, with: .color(colors.amber))
      }

    case .underBudgetCatch:
      // Crisp 4-point sea-glass sparkle celebrating the under-budget catch
      let sx: CGFloat = 83.0
      let sy: CGFloat = 19.5 - floatPhase * 1.4
      let r: CGFloat = 5.4
      var star = Path()
      star.move(to: CGPoint(x: sx, y: sy - r))
      star.addQuadCurve(to: CGPoint(x: sx + r, y: sy), control: CGPoint(x: sx + 1.0, y: sy - 1.0))
      star.addQuadCurve(to: CGPoint(x: sx, y: sy + r), control: CGPoint(x: sx + 1.0, y: sy + 1.0))
      star.addQuadCurve(to: CGPoint(x: sx - r, y: sy), control: CGPoint(x: sx - 1.0, y: sy + 1.0))
      star.addQuadCurve(to: CGPoint(x: sx, y: sy - r), control: CGPoint(x: sx - 1.0, y: sy - 1.0))
      star.closeSubpath()
      context.fill(star, with: .color(colors.teal))

      let miniDot = Path(ellipseIn: CGRect(x: sx - 8.5, y: sy + 4.5, width: 2.6, height: 2.6))
      context.fill(miniDot, with: .color(colors.teal.opacity(0.65)))

    case .needsReview:
      // Crisp amber magnifying glass pip
      let mx: CGFloat = 82.0
      let my: CGFloat = 21.0 - floatPhase * 1.4
      let lensRect = CGRect(x: mx - 5.8, y: my - 5.8, width: 11.6, height: 11.6)
      let lens = Path(ellipseIn: lensRect)
      context.fill(lens, with: .color(colors.amber.opacity(0.18)))
      context.stroke(lens, with: .color(colors.amber), lineWidth: 1.8)

      var handle = Path()
      handle.move(to: CGPoint(x: mx + 4.2, y: my + 4.2))
      handle.addLine(to: CGPoint(x: mx + 8.4, y: my + 8.4))
      context.stroke(
        handle,
        with: .color(colors.amber),
        style: StrokeStyle(lineWidth: 2.2, lineCap: .round)
      )

      // Specular lens arc
      var sheen = Path()
      sheen.move(to: CGPoint(x: mx - 3.0, y: my - 1.6))
      sheen.addQuadCurve(
        to: CGPoint(x: mx - 0.5, y: my - 3.4),
        control: CGPoint(x: mx - 2.4, y: my - 3.2)
      )
      context.stroke(
        sheen,
        with: .color(Color.white.opacity(0.85)),
        style: StrokeStyle(lineWidth: 1.1, lineCap: .round)
      )

    case .settled:
      // Luminous sea-glass checkmark medallion
      let cx: CGFloat = 82.0
      let cy: CGFloat = 20.5 - floatPhase * 1.4
      let badge = Path(ellipseIn: CGRect(x: cx - 7.5, y: cy - 7.5, width: 15.0, height: 15.0))
      context.fill(badge, with: .color(colors.teal))

      var check = Path()
      check.move(to: CGPoint(x: cx - 3.4, y: cy + 0.2))
      check.addLine(to: CGPoint(x: cx - 0.8, y: cy + 2.8))
      check.addLine(to: CGPoint(x: cx + 3.8, y: cy - 2.6))
      context.stroke(
        check,
        with: .color(Color.white),
        style: StrokeStyle(lineWidth: 1.9, lineCap: .round, lineJoin: .round)
      )

    case .overBudget:
      // Calm crimson tide marker above waterline
      let cx: CGFloat = 82.5
      let cy: CGFloat = 75.5
      let badge = Path(ellipseIn: CGRect(x: cx - 6.8, y: cy - 6.8, width: 13.6, height: 13.6))
      context.fill(badge, with: .color(colors.crimson.opacity(colors.isDark ? 0.28 : 0.16)))
      context.stroke(badge, with: .color(colors.crimson), lineWidth: 1.3)

      // Crisp exclamation mark inside marker
      var stem = Path()
      stem.move(to: CGPoint(x: cx, y: cy - 3.4))
      stem.addLine(to: CGPoint(x: cx, y: cy + 0.6))
      context.stroke(
        stem,
        with: .color(colors.crimson),
        style: StrokeStyle(lineWidth: 1.7, lineCap: .round)
      )
      let dot = Path(ellipseIn: CGRect(x: cx - 0.95, y: cy + 2.3, width: 1.9, height: 1.9))
      context.fill(dot, with: .color(colors.crimson))
    }
  }
}

// MARK: - Resolved Canvas Color Palette

private struct PuffinColors {
  let isDark: Bool

  var plumage: Color {
    isDark
      ? Color(.sRGB, red: 0.15, green: 0.22, blue: 0.30, opacity: 1)
      : Color(.sRGB, red: 0.10, green: 0.16, blue: 0.22, opacity: 1)
  }

  var plumageDeep: Color {
    isDark
      ? Color(.sRGB, red: 0.10, green: 0.15, blue: 0.21, opacity: 1)
      : Color(.sRGB, red: 0.07, green: 0.11, blue: 0.16, opacity: 1)
  }

  var wingFill: Color {
    isDark
      ? Color(.sRGB, red: 0.18, green: 0.26, blue: 0.35, opacity: 1)
      : Color(.sRGB, red: 0.14, green: 0.21, blue: 0.29, opacity: 1)
  }

  var plumageRim: Color {
    isDark
      ? Color(.sRGB, red: 0.45, green: 0.58, blue: 0.70, opacity: 0.55)
      : Color(.sRGB, red: 0.32, green: 0.44, blue: 0.54, opacity: 0.35)
  }

  var chestIvory: Color {
    isDark
      ? Color(.sRGB, red: 0.93, green: 0.95, blue: 0.96, opacity: 1)
      : Color(.sRGB, red: 0.99, green: 0.98, blue: 0.96, opacity: 1)
  }

  var chestShadow: Color {
    isDark
      ? Color(.sRGB, red: 0.75, green: 0.81, blue: 0.86, opacity: 0.42)
      : Color(.sRGB, red: 0.86, green: 0.88, blue: 0.88, opacity: 0.55)
  }

  var cheekPatch: Color {
    isDark
      ? Color(.sRGB, red: 0.82, green: 0.86, blue: 0.90, opacity: 1)
      : Color(.sRGB, red: 0.89, green: 0.92, blue: 0.94, opacity: 1)
  }

  var cheekFurrow: Color {
    isDark
      ? Color(.sRGB, red: 0.42, green: 0.50, blue: 0.58, opacity: 0.55)
      : Color(.sRGB, red: 0.58, green: 0.65, blue: 0.71, opacity: 0.65)
  }

  var coral: Color {
    isDark
      ? Color(.sRGB, red: 1.00, green: 0.455, blue: 0.290, opacity: 1)
      : Color(.sRGB, red: 0.898, green: 0.353, blue: 0.196, opacity: 1)
  }

  var coralDeep: Color {
    isDark
      ? Color(.sRGB, red: 0.84, green: 0.34, blue: 0.20, opacity: 1)
      : Color(.sRGB, red: 0.74, green: 0.26, blue: 0.14, opacity: 1)
  }

  var beakGold: Color {
    isDark
      ? Color(.sRGB, red: 0.95, green: 0.71, blue: 0.26, opacity: 1)
      : Color(.sRGB, red: 0.94, green: 0.67, blue: 0.20, opacity: 1)
  }

  var beakSlate: Color {
    isDark
      ? Color(.sRGB, red: 0.34, green: 0.45, blue: 0.56, opacity: 1)
      : Color(.sRGB, red: 0.28, green: 0.38, blue: 0.47, opacity: 1)
  }

  var eyeDark: Color {
    Color(.sRGB, red: 0.06, green: 0.10, blue: 0.14, opacity: 1)
  }

  var perchFill: Color {
    isDark
      ? Color(.sRGB, red: 0.20, green: 0.27, blue: 0.34, opacity: 0.85)
      : Color(.sRGB, red: 0.84, green: 0.82, blue: 0.78, opacity: 0.90)
  }

  var teal: Color {
    isDark
      ? Color(.sRGB, red: 0.173, green: 0.780, blue: 0.761, opacity: 1)
      : Color(.sRGB, red: 0.047, green: 0.486, blue: 0.482, opacity: 1)
  }

  var amber: Color {
    isDark
      ? Color(.sRGB, red: 0.949, green: 0.682, blue: 0.251, opacity: 1)
      : Color(.sRGB, red: 0.788, green: 0.478, blue: 0.071, opacity: 1)
  }

  var crimson: Color {
    isDark
      ? Color(.sRGB, red: 0.949, green: 0.373, blue: 0.376, opacity: 1)
      : Color(.sRGB, red: 0.784, green: 0.216, blue: 0.216, opacity: 1)
  }

  var fishSilver: Color {
    isDark
      ? Color(.sRGB, red: 0.84, green: 0.95, blue: 0.95, opacity: 1)
      : Color(.sRGB, red: 0.89, green: 0.96, blue: 0.96, opacity: 1)
  }

  var ticketFill: Color {
    isDark
      ? Color(.sRGB, red: 0.16, green: 0.21, blue: 0.27, opacity: 0.96)
      : Color(.sRGB, red: 1.00, green: 0.99, blue: 0.97, opacity: 0.98)
  }

  var ticketLine: Color {
    isDark
      ? Color(.sRGB, red: 0.85, green: 0.90, blue: 0.95, opacity: 0.58)
      : Color(.sRGB, red: 0.14, green: 0.21, blue: 0.29, opacity: 0.45)
  }

  func stateAccent(for state: PuffinState) -> Color {
    switch state {
    case .calmWaters, .underBudgetCatch, .settled: teal
    case .watchfulTide, .jugglingHold, .needsReview: amber
    case .overBudget: crimson
    }
  }

  func haloFill(for state: PuffinState) -> Color {
    switch state {
    case .calmWaters, .underBudgetCatch, .settled:
      isDark
        ? Color(.sRGB, red: 0.08, green: 0.21, blue: 0.23, opacity: 0.85)
        : Color(.sRGB, red: 0.91, green: 0.95, blue: 0.95, opacity: 0.95)
    case .watchfulTide, .jugglingHold, .needsReview:
      isDark
        ? Color(.sRGB, red: 0.20, green: 0.16, blue: 0.09, opacity: 0.85)
        : Color(.sRGB, red: 0.99, green: 0.96, blue: 0.90, opacity: 0.95)
    case .overBudget:
      isDark
        ? Color(.sRGB, red: 0.22, green: 0.11, blue: 0.12, opacity: 0.85)
        : Color(.sRGB, red: 0.99, green: 0.93, blue: 0.93, opacity: 0.95)
    }
  }
}

// MARK: - PuffinCompanionCard

/// Horizontal companion strip combining Pip the Puffin, a 1–2 line plain-English financial insight, and an optional action.
public struct PuffinCompanionCard: View {
  public let state: PuffinState
  public var headline: String?
  public let message: String
  public var actionTitle: String?
  public var actionIcon: String?
  public var onAction: (() -> Void)?
  public var onMascotTap: (() -> Void)?
  public var compact: Bool

  #if os(iOS)
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass
  #endif

  public init(
    state: PuffinState,
    headline: String? = nil,
    message: String,
    actionTitle: String? = nil,
    actionIcon: String? = nil,
    onAction: (() -> Void)? = nil,
    onMascotTap: (() -> Void)? = nil,
    compact: Bool = false
  ) {
    self.state = state
    self.headline = headline
    self.message = message
    self.actionTitle = actionTitle
    self.actionIcon = actionIcon
    self.onAction = onAction
    self.onMascotTap = onMascotTap
    self.compact = compact
  }

  private var borderColor: Color {
    state.accentColor.opacity(0.28)
  }

  private var mascotSize: CGFloat {
    compact ? 54 : 68
  }

  private var useStackedLayout: Bool {
    if compact { return true }
    #if os(iOS)
    return horizontalSizeClass == .compact
    #else
    return false
    #endif
  }

  public var body: some View {
    Group {
      if useStackedLayout {
        stackedLayout
      } else {
        horizontalLayout
      }
    }
    .ledgerCard(
      padding: compact ? 12 : 14,
      cornerRadius: CoastalMetrics.cardRadius,
      tint: state.surfaceWash,
      borderColor: borderColor
    )
  }

  private var hasAction: Bool {
    actionTitle != nil && onAction != nil
  }

  private var horizontalLayout: some View {
    HStack(alignment: .center, spacing: compact ? 12 : 14) {
      PuffinMascotView(
        state: state,
        size: mascotSize,
        interactive: true,
        onTap: onMascotTap
      )

      copyBlock
        .frame(minWidth: 160, maxWidth: .infinity, alignment: .leading)

      if hasAction {
        actionButton
          .fixedSize()
      }
    }
  }

  private var stackedLayout: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .center, spacing: 12) {
        PuffinMascotView(
          state: state,
          size: compact ? 50 : 58,
          interactive: true,
          onTap: onMascotTap
        )
        copyBlock
          .frame(maxWidth: .infinity, alignment: .leading)
      }

      if hasAction {
        actionButton
      }
    }
  }

  private var copyBlock: some View {
    VStack(alignment: .leading, spacing: 3) {
      if let headline, !headline.isEmpty {
        Text(headline)
          .font(compact ? .subheadline.weight(.semibold) : .headline.weight(.semibold))
          .foregroundStyle(CoastalPalette.ink)
          .fixedSize(horizontal: false, vertical: true)
      }
      Text(message)
        .font(compact ? .caption : .subheadline)
        .foregroundStyle(headline == nil ? CoastalPalette.ink : CoastalPalette.inkSecondary)
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  @ViewBuilder
  private var actionButton: some View {
    if let actionTitle, let onAction {
      Button(action: onAction) {
        HStack(spacing: 5) {
          if let actionIcon, !actionIcon.isEmpty {
            Image(systemName: actionIcon)
              .font(.system(size: compact ? 11 : 12, weight: .semibold))
          }
          Text(actionTitle)
            .lineLimit(1)
        }
      }
      .buttonStyle(
        CoastalPrimaryButtonStyle(
          tint: state == .overBudget ? CoastalPalette.cliffCrimson : CoastalPalette.puffinCoral,
          compact: compact
        )
      )
    }
  }
}
