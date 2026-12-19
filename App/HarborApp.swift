import SwiftUI

@main struct HarborApp: App {
  var body: some Scene {
    WindowGroup("BudgetPuffin · Harbor") {
      VStack(spacing: 12) {
        Text("BudgetPuffin · Harbor").font(.largeTitle.bold())
        Text("Build spike · remaining \(Plan().remaining.usd)")
      }.padding(40)
    }
  }
}
