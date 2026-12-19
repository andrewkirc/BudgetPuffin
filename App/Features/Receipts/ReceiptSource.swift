import SwiftUI

#if os(iOS)
  import UIKit
#endif

// Everything about the picture: where it came from, the image itself with
// zoom, the text recognition found, and what happens to it afterward.
struct ReceiptSourcePanel<Sources: View>: View {
  @Bindable var session: ReceiptSession
  var overDrop = false
  // Fixed height for the image viewer, or nil to fill the column.
  var viewerHeight: CGFloat? = 360
  // On the phone the picture folds away once the lines are read.
  var foldable = false
  @ViewBuilder var sources: Sources
  @State private var showText = false
  @State private var zoomed = false
  @State private var unfolded = false
  @Environment(\.deck) private var deck
  var body: some View {
    VStack(alignment: .leading, spacing: Space.m) {
      if session.reading {
        ReceiptReading(image: session.image, height: viewerHeight)
      } else if session.image != nil || !session.sourceText.isEmpty {
        if foldable && !unfolded {
          folded
        } else {
          viewer
        }
      } else {
        dropZone
      }
      notices
      if !(session.image == nil && session.sourceText.isEmpty && !session.reading) {
        sources
      }
      privacy
    }
  }

  // MARK: Empty

  private var dropZone: some View {
    VStack(spacing: Space.m) {
      Puffin(mood: overDrop ? .happy : .curious, size: deck == .phone ? 56 : 68)
      VStack(spacing: 4) {
        Text(deck == .desk ? "Drop a receipt here" : "Add a receipt")
          .font(Typo.serif(.title3, .bold)).foregroundStyle(Palette.ink)
        Text(
          deck == .desk
            ? "A photo or an email screenshot. You can also paste one with ⇧⌘V or open a file with ⌘O."
            : "A photo or an email screenshot. It is read on this device."
        )
        .font(Typo.note).foregroundStyle(Palette.ink2).multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
      }
      sources
    }
    .padding(Space.l)
    .frame(maxWidth: .infinity, minHeight: deck == .pad ? 420 : nil)
    .frame(maxHeight: viewerHeight == nil ? .infinity : nil)
    .background(
      RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        .fill(overDrop ? Tone.beak.wash : Palette.card.opacity(0.6))
    )
    .overlay(
      RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(
        overDrop ? Tone.beak.fill : Palette.ink3.opacity(0.5),
        style: StrokeStyle(lineWidth: overDrop ? 2 : 1.5, dash: [7, 5]))
    )
    .animation(.snappy, value: overDrop)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("receipt.dropZone")
  }

  // MARK: Loaded

  private var folded: some View {
    Button {
      withAnimation(.snappy) { unfolded = true }
    } label: {
      HStack(spacing: Space.m) {
        thumb
        VStack(alignment: .leading, spacing: 2) {
          Text(session.simulated ? "Sample lines" : "Receipt read on this device")
            .font(.system(.subheadline, design: .rounded).weight(.semibold))
            .foregroundStyle(Palette.ink)
          Text("\(session.sourceText.split(separator: "\n").count) lines of text · show the \(session.image == nil ? "text" : "picture")")
            .font(Typo.small).foregroundStyle(Palette.ink2)
        }
        Spacer(minLength: 4)
        Image(systemName: "chevron.down").font(.caption.weight(.bold)).foregroundStyle(Palette.ink3)
      }
      .padding(Space.s + 2)
      .background(RoundedRectangle(cornerRadius: Radius.inner + 2, style: .continuous).fill(Palette.card))
      .overlay(RoundedRectangle(cornerRadius: Radius.inner + 2, style: .continuous).strokeBorder(Palette.line))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("receipt.showSource")
  }

  @ViewBuilder private var thumb: some View {
    let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
    if let image = session.image {
      Image(decorative: image, scale: 1).resizable().scaledToFill()
        .frame(width: 48, height: 56).clipShape(shape)
        .overlay(shape.strokeBorder(Palette.line))
    } else {
      Image(systemName: "doc.plaintext").font(.title3).foregroundStyle(Tone.dusk.ink)
        .frame(width: 48, height: 56).background(shape.fill(Tone.dusk.wash))
    }
  }

  private var viewer: some View {
    VStack(alignment: .leading, spacing: Space.s) {
      HStack(spacing: Space.s) {
        if session.image != nil {
          ReceiptSegment(showText: $showText)
          Spacer(minLength: 4)
          if !showText {
            IconButton(
              zoomed ? "minus.magnifyingglass" : "plus.magnifyingglass",
              label: zoomed ? "Zoom out" : "Zoom in"
            ) { withAnimation(.snappy) { zoomed.toggle() } }
            .accessibilityIdentifier("receipt.zoom")
          }
        } else {
          Overline("Recognized text", tone: .dusk)
          Spacer(minLength: 4)
        }
        if foldable {
          IconButton("chevron.up", label: "Hide the receipt") {
            withAnimation(.snappy) { unfolded = false }
          }
        }
      }
      Group {
        if let image = session.image, !showText {
          GeometryReader { geo in
            ScrollView(zoomed ? [.horizontal, .vertical] : .vertical) {
              Image(decorative: image, scale: 1).resizable().interpolation(.high).scaledToFit()
                .frame(width: max(1, geo.size.width - 16) * (zoomed ? 2.2 : 1))
                .padding(8)
                .onTapGesture(count: 2) { withAnimation(.snappy) { zoomed.toggle() } }
            }
          }
          .accessibilityElement(children: .ignore)
          .accessibilityLabel("Receipt image")
          .accessibilityValue(zoomed ? "Zoomed in" : "Fit to width")
        } else {
          ScrollView {
            Text(session.sourceText.isEmpty ? "No text was recognized." : session.sourceText)
              .font(.system(.callout, design: .monospaced)).foregroundStyle(Palette.ink)
              .textSelection(.enabled)
              .frame(maxWidth: .infinity, alignment: .leading).padding(Space.m)
          }
          .accessibilityIdentifier("receipt.sourceText")
        }
      }
      .frame(height: viewerHeight)
      .frame(maxHeight: viewerHeight == nil ? .infinity : nil)
      .background(
        RoundedRectangle(cornerRadius: Radius.inner + 2, style: .continuous).fill(Palette.well))
      .clipShape(RoundedRectangle(cornerRadius: Radius.inner + 2, style: .continuous))
      .overlay(
        RoundedRectangle(cornerRadius: Radius.inner + 2, style: .continuous).strokeBorder(Palette.line))
    }
  }

  // MARK: Notices

  @ViewBuilder private var notices: some View {
    if session.simulated {
      Callout(
        "Sample lines shown",
        message:
          "Recognition is unavailable here, so these are the lines printed on the sample receipt.",
        tone: .dusk, icon: "testtube.2"
      ) { SimBadge(text: "Sample lines") }
      .accessibilityIdentifier("receipt.simulated")
    }
    if !session.message.isEmpty && !session.reading {
      Label {
        Text(session.message).fixedSize(horizontal: false, vertical: true)
      } icon: {
        Image(systemName: icon(session.messageTone)).foregroundStyle(session.messageTone.ink)
      }
      .font(Typo.small.weight(.medium)).foregroundStyle(Palette.ink)
      .padding(Space.s + 2).frame(maxWidth: .infinity, alignment: .leading)
      .background(
        RoundedRectangle(cornerRadius: Radius.inner, style: .continuous)
          .fill(session.messageTone == .neutral ? Palette.well : session.messageTone.wash))
      .accessibilityIdentifier("receipt.message")
    }
  }
  private func icon(_ tone: Tone) -> String {
    switch tone {
    case .kelp: "text.viewfinder"
    case .coral: "exclamationmark.triangle.fill"
    case .sun: "exclamationmark.circle.fill"
    default: "info.circle.fill"
    }
  }

  private var privacy: some View {
    Label {
      Text(
        "The image is read on this device and discarded when this sheet closes. Only the reviewed lines stay in the demo."
      )
      .fixedSize(horizontal: false, vertical: true)
    } icon: {
      Image(systemName: "lock.fill").foregroundStyle(Tone.kelp.ink)
    }
    .font(Typo.small).foregroundStyle(Palette.ink2)
    .accessibilityIdentifier("receipt.privacy")
  }
}

// Image or text, as two soft tabs.
private struct ReceiptSegment: View {
  @Binding var showText: Bool
  @Environment(\.deck) private var deck
  var body: some View {
    HStack(spacing: 2) {
      tab("Image", "photo", !showText) { showText = false }
      tab("Text", "text.alignleft", showText) { showText = true }
    }
    .padding(2)
    .background(Capsule().fill(Palette.well))
    .overlay(Capsule().strokeBorder(Palette.line))
  }
  private func tab(_ title: String, _ icon: String, _ on: Bool, _ action: @escaping () -> Void)
    -> some View
  {
    Button {
      withAnimation(.snappy) { action() }
    } label: {
      Label(title, systemImage: icon)
        .font(.system(.footnote, design: .rounded).weight(.semibold))
        .foregroundStyle(on ? Palette.ink : Palette.ink2)
        .padding(.horizontal, 12).frame(minHeight: deck == .desk ? 26 : 38)
        .background(Capsule().fill(on ? Palette.raised : .clear))
        .contentShape(Capsule())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(on ? .isSelected : [])
    .accessibilityIdentifier("receipt.view.\(title.lowercased())")
  }
}

// The picture under a soft scanning light while Vision reads it.
private struct ReceiptReading: View {
  let image: CGImage?
  let height: CGFloat?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var sweep = false
  var body: some View {
    let shape = RoundedRectangle(cornerRadius: Radius.inner + 2, style: .continuous)
    ZStack {
      shape.fill(Palette.well)
      if let image {
        Image(decorative: image, scale: 1).resizable().scaledToFit().padding(8).opacity(0.55)
      }
      GeometryReader { geo in
        LinearGradient(
          colors: [Tone.beak.fill.opacity(0), Tone.beak.fill.opacity(0.35), Tone.beak.fill.opacity(0)],
          startPoint: .top, endPoint: .bottom
        )
        .frame(height: 70)
        .offset(y: reduceMotion ? geo.size.height / 2 - 35 : (sweep ? geo.size.height - 35 : -35))
      }
      .allowsHitTesting(false)
      VStack(spacing: Space.s) {
        ProgressView().controlSize(.regular)
        Text("Reading on this device")
          .font(.system(.subheadline, design: .rounded).weight(.semibold)).foregroundStyle(Palette.ink)
      }
      .padding(.horizontal, Space.l).padding(.vertical, Space.m)
      .background(Capsule().fill(Palette.raised.opacity(0.92)))
    }
    .frame(height: height)
    .frame(maxHeight: height == nil ? .infinity : nil)
    .clipShape(shape)
    .overlay(shape.strokeBorder(Tone.beak.fill.opacity(0.4)))
    .onAppear {
      guard !reduceMotion else { return }
      withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) { sweep = true }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Reading the receipt on this device")
    .accessibilityIdentifier("receipt.reading")
  }
}

#if os(iOS)
  // The camera, for devices that have one. Hidden in the Simulator.
  struct ReceiptCamera: UIViewControllerRepresentable {
    let onImage: (Data) -> Void
    @Environment(\.dismiss) private var dismiss
    static var available: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
      let picker = UIImagePickerController()
      picker.sourceType = .camera
      picker.delegate = context.coordinator
      return picker
    }
    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
      let parent: ReceiptCamera
      init(_ parent: ReceiptCamera) { self.parent = parent }
      func imagePickerController(
        _ picker: UIImagePickerController,
        didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
      ) {
        if let image = info[.originalImage] as? UIImage, let data = image.jpegData(compressionQuality: 0.9) {
          parent.onImage(data)
        }
        parent.dismiss()
      }
      func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
  }
#endif
