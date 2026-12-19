import SwiftUI

@main struct HarborApp: App {
  @State private var model = Launch.model()
  var body: some Scene {
    WindowGroup("BudgetPuffin · Harbor") {
      RootView().environment(model)
        #if os(macOS)
          .frame(minWidth: 1080, minHeight: 700)
          .task { await Snapshot.run() }
        #endif
    }
    #if os(macOS)
      .defaultSize(width: 1440, height: 920)
      .commands { HarborCommands(model: model) }
    #endif
  }
}

// Launch arguments put the app in a known sample state for screenshots and
// UI tests: -harborState busy -harborSection cash -harborAppearance dark
// -harborSheet budget
enum Launch {
  static func value(_ name: String) -> String? {
    let args = ProcessInfo.processInfo.arguments
    guard let i = args.firstIndex(of: "-" + name), i + 1 < args.count else { return nil }
    return args[i + 1]
  }
  // A flag counts when present, with or without a value. Give it a value on
  // the Mac ("-harborWelcomed 1"): AppKit reads a stray word as a file to open
  // and then shows no window.
  static func flag(_ name: String) -> Bool {
    ProcessInfo.processInfo.arguments.contains("-" + name)
  }
  // -harborReceipt sample opens the receipt studio with the bundled sample
  // already read, for renders.
  static var receiptPreset: ReceiptStudioPreset {
    guard value("harborReceipt") == "sample" else { return .none }
    guard let path = Bundle.main.path(forResource: "SampleReceipt", ofType: "png") else {
      return .sample
    }
    return .scanned(path)
  }
  static func model() -> AppModel {
    let model = AppModel.preview(value("harborState") ?? "fresh")
    if let section = value("harborSection").flatMap(Place.init(rawValue:)) { model.go(section) }
    switch value("harborAppearance") {
    case "dark": model.appearance = .dark
    case "light": model.appearance = .light
    default: break
    }
    switch value("harborSheet") {
    case "budget": model.sheet = .budget
    case "receipt": model.sheet = .receipt(nil)
    case "household": model.sheet = .household
    case "connect": model.sheet = .connect
    case "welcome": model.sheet = .welcome
    case "charge": model.sheet = .charge(model.plan.charges.first ?? model.plan.newCharge())
    case "rule": model.sheet = .rule(model.plan.rules[0])
    case "settle": model.sheet = .settle(1)
    case "member": model.sheet = .memberView(1)
    case "apple": model.sheet = .appleImport
    default: break
    }
    if value("harborTab") == "more" {
      model.phoneTab = .more
      model.morePath = []
    }
    if flag("harborWelcomed") || value("harborState") != nil { model.welcomed = true }
    return model
  }
}
