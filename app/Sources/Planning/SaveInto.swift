// SPDX-License-Identifier: MPL-2.0
import SwiftUI

extension EnvironmentValues {
  // The accounts a schedule can save into. Editors read these without needing the
  // whole financial plan.
  @Entry var savingsAccounts: [Account] = []
}

// Choose where a payment goes. Drop it into any schedule form. It hides itself for
// income and when there is no account to choose.
struct SaveIntoPicker: View {
  @Binding var schedule: CashSchedule?
  let plan: Plan
  var income = false
  @Environment(\.savingsAccounts) private var accounts

  private var choices: [Account] { accounts.filter { $0.kind.saved } }

  private func name(_ account: Account) -> String {
    let twin = choices.contains { $0.id != account.id && $0.name == account.name }
    guard twin, let person = plan.members.first(where: { $0.id == account.owner }) else {
      return account.name
    }
    return "\(account.name) · \(person.name)"
  }

  private var note: String {
    guard let account = choices.first(where: { $0.id == schedule?.saveTo }) else {
      return "Choose an account if this moves money into savings or investments."
    }
    let name = name(account)
    if plan.isDemo { return "Sets the monthly amount for \(name). The sample doesn’t move money." }
    if plan.feed.supplies(account) {
      return "\(name) gets its balance from your bank, so it changes when the bank reports it."
    }
    return plan.feed.checkingLinked
      ? "Added to \(name) when the payment posts to checking or you mark it cleared."
      : "Added to \(name) when you mark the payment cleared."
  }

  var body: some View {
    if schedule != nil && !income && !choices.isEmpty {
      VStack(alignment: .leading, spacing: 5) {
        LabeledContent("Save into") {
          NamePicker(
            "Save into",
            selection: Binding(get: { schedule?.saveTo }, set: { schedule?.saveTo = $0 }),
            shows: choices.first { $0.id == schedule?.saveTo }.map(name) ?? "Not savings"
          ) {
            Text("Not savings").tag(nil as UUID?)
            ForEach(choices) { Text(name($0)).tag(Optional($0.id)) }
          }.labelsHidden()
        }
        Text(note).font(.callout).foregroundStyle(Color.subtle)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
  }
}
