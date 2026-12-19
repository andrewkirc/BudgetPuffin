import SwiftUI

// Create, change, reuse or delete one group ledger.
struct LedgerEditor: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  @State private var draft: Ledger
  @State private var confirmDelete = false
  init(ledger: Ledger) { _draft = State(initialValue: ledger) }

  private var exists: Bool { model.ledgers.contains { $0.id == draft.id } }
  private var reused: Bool { !exists && !draft.name.isEmpty }
  private var title: String { exists ? "Event details" : reused ? "Reuse this ledger" : "New group ledger" }
  private var subtitle: String {
    exists
      ? "Change the name, budget or who splits costs."
      : reused
        ? "The people, type, budget and guest count were copied. The history starts clean."
        : "Name the event, set an optional budget and choose who splits costs."
  }
  private var nameProblem: String? {
    let names = draft.people.map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
    if names.contains("") { return "Give every person a name." }
    if Set(names).count != names.count { return "Use a different name for each person." }
    return nil
  }

  var body: some View {
    SheetScaffold(
      title, subtitle: subtitle, icon: draft.kind.icon, tone: draft.kind.eventsTone, width: 540,
      primary: SheetAction("Save", enabled: draft.valid) { save() },
      destructive: exists ? SheetAction("Delete", closes: false) { confirmDelete = true } : nil
    ) {
      TextEntry("Event name", text: $draft.name, prompt: "Weekend away")
        .accessibilityIdentifier("ledger.name")
      VStack(alignment: .leading, spacing: 6) {
        Text("Type").font(.system(.footnote, design: .rounded).weight(.semibold))
          .foregroundStyle(Palette.ink2)
        EventsChoiceTiles(
          label: "Type", selection: $draft.kind.animation(.snappy),
          options: EventKind.allCases.map {
            .init(value: $0, title: $0.rawValue, icon: $0.icon, tone: $0.eventsTone)
          })
      }
      NumberField(
        "Budget · optional", value: $draft.budget, places: 2, range: 0...999_999_999, prefix: "$",
        hint: "Leave at $0.00 to track costs without a budget."
      )
      .accessibilityIdentifier("ledger.budget")
      if draft.kind == .wedding {
        NumberField(
          "Guest count", value: $draft.guests, places: 0, range: 0...9999,
          hint: "Used for the expected cost per guest."
        )
        .accessibilityIdentifier("ledger.guests")
        .transition(.opacity.combined(with: .move(edge: .top)))
      }
      people
      Callout(
        "Event members are independent of the household",
        message: "Use distinct names. People who appear in an entry stay on the ledger until the entry changes.",
        tone: .neutral, icon: "person.2.badge.gearshape.fill")
    }
    .confirmationDialog(
      "Delete \(draft.name.isEmpty ? "this event" : draft.name)?", isPresented: $confirmDelete,
      titleVisibility: .visible
    ) {
      Button("Delete event and entries", role: .destructive) { remove() }
      Button("Keep it", role: .cancel) {}
    } message: {
      Text("Its entries and balances are removed. You can undo this right after.")
    }
    .animation(.snappy, value: draft.kind)
    .accessibilityIdentifier("sheet.ledger")
  }

  // MARK: People

  private var people: some View {
    VStack(alignment: .leading, spacing: Space.s + 2) {
      HStack {
        Text("People splitting costs").font(Typo.cardTitle).foregroundStyle(Palette.ink)
          .accessibilityAddTraits(.isHeader)
        Spacer()
        Button {
          withAnimation(.snappy) {
            let id = (draft.people.map(\.id).max() ?? 0) + 1
            draft.people.append(Member(id: id, name: "Guest \(id + 1)"))
          }
        } label: {
          Label("Add person", systemImage: "plus")
        }
        .buttonStyle(.puffin(.secondary, compact: true)).accessibilityIdentifier("ledger.addPerson")
      }
      ForEach($draft.people) { $person in
        let locked = draft.eventsLocked(person.id)
        let blocked = draft.people.count <= 2 || locked
        VStack(alignment: .leading, spacing: 4) {
          HStack(spacing: Space.s) {
            Avatar(person, size: 34)
            Field("") {
              TextField("Name", text: $person.name).textFieldStyle(.plain)
                .font(.body).foregroundStyle(Palette.ink)
                .accessibilityLabel("Name of \(person.name.isEmpty ? "person" : person.name)")
            }
            IconButton("minus.circle.fill", label: "Remove \(person.name)", tone: .coral) {
              let id = person.id
              withAnimation(.snappy) {
                for i in draft.entries.indices { draft.entries[i].weights[id] = nil }
                draft.people.removeAll { $0.id == id }
              }
            }
            .disabled(blocked).opacity(blocked ? 0.35 : 1)
            .accessibilityIdentifier("ledger.remove.\(person.id)")
          }
          if locked {
            Label("On an entry, so they stay on the ledger", systemImage: "lock.fill")
              .font(Typo.small).foregroundStyle(Palette.ink2).padding(.leading, 42)
          }
        }
        .transition(.opacity.combined(with: .scale(scale: 0.96)))
      }
      if let problem = nameProblem {
        Label(problem, systemImage: "exclamationmark.circle.fill")
          .font(Typo.small).foregroundStyle(Tone.coral.ink)
      } else if draft.people.count <= 2 {
        Text("A ledger needs at least two people.").font(Typo.small).foregroundStyle(Palette.ink2)
      }
    }
    .well()
  }

  // MARK: Actions

  private func save() {
    var saved = draft
    saved.name = saved.name.trimmingCharacters(in: .whitespacesAndNewlines)
    for i in saved.people.indices {
      saved.people[i].name = saved.people[i].name.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    let existed = exists
    model.checkpoint()
    if let i = model.ledgers.firstIndex(where: { $0.id == saved.id }) {
      model.ledgers[i] = saved
    } else {
      model.ledgers.append(saved)
    }
    model.ledgerID = saved.id
    model.say(
      existed ? "Saved \(saved.name)" : "Added \(saved.name)",
      saved.budget > 0
        ? "\(saved.people.count) people and a \(saved.budget.usd) budget." : "\(saved.people.count) people. No budget set.",
      undo: true)
  }

  private func remove() {
    let name = draft.name
    let id = draft.id
    model.checkpoint()
    model.ledgers.removeAll { $0.id == id }
    model.ledgerID = model.ledgers.first?.id
    model.say("Deleted \(name)", "Its entries are gone. Undo brings them back.", tone: .neutral, icon: "trash.circle.fill", undo: true)
    dismiss()
  }
}
