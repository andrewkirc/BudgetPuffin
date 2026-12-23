// SPDX-License-Identifier: MPL-2.0
import SwiftUI

// Shown on Today once, right after connecting a bank: what was found and one next step.
struct SetupSummary: View {
  let p: Plan
  let nothingToSpend: Bool
  let matchAccounts: Bool
  let go: (Page) -> Void
  let dismiss: () -> Void

  private var found: String {
    let pay = p.schedules.filter { $0.rule.amount > 0 }.count
    let saved = p.schedules.filter { $0.saveTo != nil || $0.saveToBank != nil }.count
    let bills = p.schedules.count - pay - saved
    // Paid-off cards have nothing to pay, so they'd only make the number look wrong.
    let cards = p.feed.accounts.filter {
      guard case .card = p.feed.mapping[$0.id] else { return false }
      return $0.balance < 0
    }.count
    let parts = [
      pay > 0 ? plural(pay, "paycheck") : nil, bills > 0 ? plural(bills, "bill") : nil,
      saved > 0 ? plural(saved, "savings transfer") : nil,
      cards > 0 ? "\(plural(cards, "card")) to pay" : nil,
    ].compactMap { $0 }
    return "Your plan has \(parts.formatted(.list(type: .and)))."
  }

  // One step, the most useful first.
  private var step: (title: String, page: Page) {
    if p.feed.reviewCount > 0 {
      return ("Check \(plural(p.feed.reviewCount, "bank entry", "bank entries"))", .bank)
    }
    return matchAccounts ? ("Match your bank accounts", .worth) : ("See what’s coming up", .cash)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .firstTextBaseline) {
        Text("You’re set up").font(.editorial(23)).accessibilityAddTraits(.isHeader)
        Spacer()
        Button(action: dismiss) {
          Label("Dismiss", systemImage: "xmark").labelStyle(.iconOnly).tappable()
        }.buttonStyle(.plain).foregroundStyle(Color.subtle).help("Dismiss")
      }
      VStack(alignment: .leading, spacing: 6) {
        Text(found)
        if nothingToSpend {
          Text("This period’s bills and card payments leave nothing extra to spend. “How we got this” shows the math.")
            .foregroundStyle(Color.subtle)
        }
      }.font(.callout).fixedSize(horizontal: false, vertical: true)
      Button(step.title) {
        dismiss()
        go(step.page)
      }.buttonStyle(.secondary).controlSize(.large)
    }.folio()
  }
}
