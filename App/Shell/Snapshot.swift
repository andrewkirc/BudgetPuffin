#if os(macOS)
  import AppKit

  // The Mac build can draw its own window into a PNG, so renders of the real
  // app need no screen recording permission and never include another app.
  //   -harborSnapshot /path/out.png     write the window (and any open sheet)
  //   -harborSnapshotSize 1440x920      resize the window first
  //   -harborSnapshotDelay 2            seconds to wait before drawing
  //   -harborSnapshotQuit 1             quit when done
  enum Snapshot {
    @MainActor static func run() async {
      guard let path = Launch.value("harborSnapshot") else { return }
      try? await Task.sleep(for: .seconds(0.4))
      guard let window = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil })
      else { return }
      if let size = Launch.value("harborSnapshotSize")?.split(separator: "x").compactMap({ Double($0) }),
        size.count == 2
      {
        window.setContentSize(NSSize(width: size[0], height: size[1]))
      }
      let delay = Launch.value("harborSnapshotDelay").flatMap(Double.init) ?? 2
      try? await Task.sleep(for: .seconds(delay))
      write(window, to: path)
      if let sheet = window.attachedSheet {
        write(sheet, to: path.replacingOccurrences(of: ".png", with: "-sheet.png"))
      }
      // An open sheet would hold up a normal quit, so the render run just ends.
      if Launch.flag("harborSnapshotQuit") { exit(0) }
    }

    @MainActor private static func write(_ window: NSWindow, to path: String) {
      guard let view = window.contentView?.superview ?? window.contentView else { return }
      let mode = Launch.value("harborSnapshotMode") ?? "layer"
      guard let rep = mode == "layer" ? layered(view) ?? drawn(view) : drawn(view) else { return }
      try? rep.representation(using: .png, properties: [:])?
        .write(to: URL(fileURLWithPath: path))
    }

    // Renders the window's layer tree over the window background. Unlike a
    // cached display this keeps the sidebar, whose material has no drawing of
    // its own.
    @MainActor private static func layered(_ view: NSView) -> NSBitmapImageRep? {
      guard let layer = view.layer else { return nil }
      let scale = view.window?.backingScaleFactor ?? 2
      let size = view.bounds.size
      guard
        let rep = NSBitmapImageRep(
          bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale),
          pixelsHigh: Int(size.height * scale), bitsPerSample: 8, samplesPerPixel: 4,
          hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
          bitsPerPixel: 0), let context = NSGraphicsContext(bitmapImageRep: rep)
      else { return nil }
      rep.size = size
      let cg = context.cgContext
      cg.scaleBy(x: scale, y: scale)
      view.effectiveAppearance.performAsCurrentDrawingAppearance {
        cg.setFillColor(NSColor.windowBackgroundColor.cgColor)
        cg.fill(CGRect(origin: .zero, size: size))
      }
      if !layer.isGeometryFlipped && view.isFlipped {
        cg.translateBy(x: 0, y: size.height)
        cg.scaleBy(x: 1, y: -1)
      }
      layer.render(in: cg)
      return rep
    }

    @MainActor private static func drawn(_ view: NSView) -> NSBitmapImageRep? {
      guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
      view.cacheDisplay(in: view.bounds, to: rep)
      return rep
    }
  }
#endif
