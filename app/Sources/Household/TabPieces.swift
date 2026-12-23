// SPDX-License-Identifier: MPL-2.0
import SwiftUI

extension Int {
  var tabColor: Color { self > 0 ? .inkAccent : self < 0 ? .amber : .subtle }
}

struct AddPersonForm: View {
  @Binding var plan: Plan
  let book: TabBook
  let added: (Member) -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var name = ""
  @FocusState private var focused: Bool

  private var clean: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
  // Someone from an event joins your people as the same person, with their balance.
  private var known: TabPerson? { book.person(named: clean) }
  private var taken: Bool {
    known?.member != nil || plan.members[0].name.lowercased() == clean.lowercased()
  }

  var body: some View {
    let taken = taken
    let known = known
    return VStack(alignment: .leading, spacing: 16) {
      Text("Add someone").font(.editorial(27)).accessibilityAddTraits(.isHeader)
      TextField("Name", text: $name).textFieldStyle(.paper).font(.title3)
        .focused($focused).onSubmit(save)
        #if os(iOS)
          .textContentType(.givenName).textInputAutocapitalization(.words).submitLabel(.done)
        #endif
      Text(
        taken
          ? "You already have someone called \(clean). Use a different name."
          : known != nil
            ? "\(clean) is already in one of your events. This adds the same person."
            : "Only you see this. They don’t get a message or an account."
      )
      .font(.callout).foregroundStyle(taken ? Color.coral : Color.subtle)
      .fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 0)
      ButtonRow(.edges) {
        Button { dismiss() } label: { Text("Cancel").tappable() }.keyboardShortcut(.cancelAction)
        Button("Add", action: save).buttonStyle(.primary)
          .keyboardShortcut(.defaultAction).disabled(clean.isEmpty || taken)
      }.controlSize(.large)
    }.padding(22).background(Color.paper).onAppear { focused = true }
      #if os(macOS)
        .frame(width: 400)
      #else
        .presentationDetents([.medium, .large])
      #endif
  }

  private func save() {
    guard !clean.isEmpty, !taken else { return }
    let id = plan.join(known?.id ?? UUID(), name: known?.name ?? clean)
    if let member = plan.members.first(where: { $0.id == id }) { added(member) }
    dismiss()
  }
}
