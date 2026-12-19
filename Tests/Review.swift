// Opt-in, local QA only. A standard build does not compile this file.
import SwiftUI

extension Workspace {
  @MainActor func runReview() async {
    let args = ProcessInfo.processInfo.arguments
    if args.contains("dark") { scheme = .dark }
    if args.contains("light") { scheme = .light }
    if args.contains("post") {
      for _ in 1...3 { sync() }
      note = ""
      precondition(p.charges.count == 2 && p.remaining == 735750)
    }
    for item in Page.allCases where args.contains(item.rawValue) {
      page = item
    }
    #if os(macOS)
      if let path = ProcessInfo.processInfo.environment["EDITORIAL_SNAPSHOTS"] {
        // Render only the prototype's own content view. Never capture the desktop.
        do {
          try await Task.sleep(for: .milliseconds(750))
          guard let window = NSApp.windows.first(where: { $0.title.contains("BudgetPuffin") }),
            let content = window.contentView
          else { fatalError("Editorial window not found") }
          window.setContentSize(.init(width: 1310, height: 845))
          for item in Page.allCases {
            page = item
            try await Task.sleep(for: .milliseconds(480))
            let rep = content.bitmapImageRepForCachingDisplay(in: content.bounds)!
            content.cacheDisplay(in: content.bounds, to: rep)
            let data = rep.representation(using: .png, properties: [:])!
            try data.write(
              to: URL(fileURLWithPath: path).appendingPathComponent("Mac-" + item.rawValue + ".png")
            )
          }
          NSApp.terminate(nil)
        } catch { fatalError(error.localizedDescription) }
      }
    #endif
  }
}
