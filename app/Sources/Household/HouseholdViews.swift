// SPDX-License-Identifier: MPL-2.0
import SwiftUI

struct HouseholdEditor: View {
  @Binding var model: Plan
  @State var people: [Member]
  let book: TabBook
  @State var opening: Bool
  var protectedMembers: Set<Int> = []
  @Environment(\.dismiss) private var dismiss
  @State private var shared = Set<Int>()
  @State private var sync = false
  @State private var loaded = false
  @FocusState private var naming: Int?

  private func inUse(_ id: Int) -> Bool {
    protectedMembers.contains(id) || model.charges.contains { $0.involves(id) }
      || model.settlements.contains { $0.member == id }
      || model.expenses.contains { $0.payer == id || $0.shares[id] != nil }
  }

  private var participants: [Member] { people.filter { shared.contains($0.id) && $0.id != 0 } }
  private var trimmed: [Member] {
    people.map {
      var person = $0
      person.name = person.name.trimmingCharacters(in: .whitespacesAndNewlines)
      // Someone new here can be someone you already know from an event.
      if !model.members.contains(where: { $0.id == person.id }),
        let guest = book.person(named: person.name), guest.member == nil
      {
        person.sharingID = guest.id
      }
      return person
    }
  }
  private var valid: Bool {
    let names = trimmed.map { $0.name.lowercased() }
    return !names.contains("") && Set(names).count == names.count
  }

  private func addPerson() {
    let id = max(people.map(\.id).max() ?? 0, model.members.map(\.id).max() ?? 0) + 1
    people.append(Member(id: id, name: ""))
    naming = id
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text("People").font(.editorial(30)).padding(20).accessibilityAddTraits(.isHeader)
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          VStack(alignment: .leading, spacing: 10) {
            ForEach($people) { $person in
              let id = person.id
              HStack(spacing: 10) {
                PersonBadge(name: person.name, id: id)
                TextField("Name", text: $person.name).textFieldStyle(.paper)
                  .focused($naming, equals: id)
                  .accessibilityLabel(id == 0 ? "Your name" : "Name")
                if id == 0 {
                  Text("You").font(.callout).foregroundStyle(Color.subtle)
                } else if inUse(id) {
                  Label("In use", systemImage: "lock").font(.caption)
                } else {
                  Button("Remove \(person.name)", systemImage: "minus.circle", role: .destructive) {
                    people.removeAll { $0.id == id }
                  }.labelStyle(.iconOnly).roomToTap().frame(minWidth: 44, minHeight: 44)
                    .help("Remove \(person.name)")
                }
              }
              if model.isDemo && id != 0 {
                Picker(
                  "Access for \(person.name)",
                  selection: Binding(
                    get: { shared.contains(id) },
                    set: { if $0 { shared.insert(id) } else { shared.remove(id) } }
                  )
                ) {
                  Text("Private").tag(false)
                  Text("Shared").tag(true)
                }.pickerStyle(.segmented).labelsHidden()
              }
              Divider()
            }
            Button("Add someone", systemImage: "person.badge.plus") { addPerson() }.buttonStyle(
              .secondary)
            if !valid {
              Text("Give each person a different name.").foregroundStyle(Color.coral)
            }
            if people.contains(where: { $0.id != 0 && inUse($0.id) }) {
              Text("“In use” means you share purchases, payments or accounts, so they have to stay.")
                .font(.callout).foregroundStyle(Color.subtle)
            }
            if model.members.contains(where: { old in !people.contains { $0.id == old.id } }) {
              Text(
                model.isDemo
                  ? "Saving clears the sample accounts, loans and plans of anyone you removed."
                  : "Saving clears the savings and debt plans of anyone you removed."
              ).foregroundStyle(Color.coral)
            }
            #if BUDGETPUFFIN_CLOUD
              if !model.isDemo
                && model.members.contains(where: { !trimmed.contains($0) && $0.id != 0 })
              {
                Text(
                  "Removing or renaming someone pauses automatic updates. To end an invitation, stop sharing under Statement files and iCloud."
                ).foregroundStyle(Color.coral)
              }
            #endif
          }.folio()
          if model.isDemo {
            if people.count > 1 { sharing }
            if let second = people.first(where: { $0.id == 1 }) {
              Toggle("Include sample opening balances for \(second.name)", isOn: $opening)
            }
          }
        }.padding(.horizontal, 20).padding(.bottom, 20)
      }
      Divider()
      ButtonRow(.edges) {
        Button { dismiss() } label: { Text("Cancel").tappable() }.keyboardShortcut(.cancelAction)
        Button("Save") {
          if !model.isDemo {
            for member in model.members where !trimmed.contains(member) {
              HouseholdSharing.shared.pause(member.sharingID)
            }
          }
          model.includeOpening = model.isDemo && opening
          model.setHousehold(trimmed)
          if model.isDemo {
            model.sharedMembers = Set(participants.map(\.id))
            model.householdSync = sync && !participants.isEmpty
          }
          dismiss()
        }.buttonStyle(.primary).keyboardShortcut(.defaultAction).disabled(!valid)
      }.controlSize(.large).padding(18)
    }.background(Color.paper).interactiveDismissDisabled()
      #if os(macOS)
        .frame(width: 520, height: 610)
      #endif
      .onAppear {
        guard !loaded else { return }
        loaded = true
        shared = model.sharedMembers
        sync = model.householdSync
      }
  }

  private var sharing: some View {
    VStack(alignment: .leading, spacing: 10) {
      Toggle(
        "Simulate household sync",
        isOn: Binding(
          get: { sync && !participants.isEmpty }, set: { sync = $0 }
        )
      ).font(.headline).disabled(participants.isEmpty)
      Text(
        "Each person uses a separate Apple Account. Shared members see only their own shared purchases. Private members stay on this device."
      ).font(.callout)
      if participants.isEmpty {
        Text("Choose Shared for someone to preview sync.")
      } else if sync {
        ForEach(participants) { member in
          let charges = model.charges.filter { ($0.allocations[member.id] ?? 0) != 0 }
          Divider()
          Text("\(member.name)’s preview").font(.headline)
          if charges.isEmpty { Text("No shared purchases yet.").foregroundStyle(Color.subtle) }
          ForEach(charges) { charge in
            LabeledContent(charge.name, value: (charge.allocations[member.id] ?? 0).usd)
              .monospacedDigit()
          }
        }
      }
      Label("Local demo only. No invitations or data are sent.", systemImage: "lock")
        .font(.footnote).foregroundStyle(Color.subtle)
    }.folio()
  }
}

struct SplitChoice: View {
  let members: [Member]
  @Binding var split: Split
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(split.title(members)).font(.headline).foregroundStyle(Color.inkAccent)
      ToolRow {
        Button("Mine") { split = .personal }
        Button("Everyone") { split = Split(people: Set(members.map(\.id))) }
        MenuButton("People") {
          Section("Assign to one person") {
            ForEach(members) { person in
              Button(person.name) { split = Split(people: [person.id]) }
            }
          }
          Section("Split equally") {
            ForEach(members) { person in
              Button {
                split = split.toggling(person.id)
              } label: {
                Label(
                  person.name,
                  systemImage: split.people.contains(person.id) ? "checkmark.circle.fill" : "circle"
                )
              }.disabled(split.people == [person.id])
            }
          }
        }
      }.buttonStyle(.secondary)
      if split.people.contains(0) && split.people.count > 1 {
        Toggle(
          "Set each person’s percentage",
          isOn: Binding(
            get: { split.otherPercent != nil || split.custom != nil },
            set: { split = Split(people: split.people, custom: $0 ? percents : nil) }))
        if split.otherPercent != nil || split.custom != nil {
          ForEach(members.filter { split.people.contains($0.id) }) { person in
            let part = percents[person.id, default: 0]
            if person.id == Member.owner {
              LabeledContent("\(person.name) · the rest", value: "\(part)%")
            } else {
              Stepper(
                value: Binding(get: { part }, set: { set(person.id, $0) }),
                in: 0...(part + percents[Member.owner, default: 0])
              ) {
                LabeledContent(person.name, value: "\(part)%")
              }
              Slider(
                value: Binding(
                  get: { Double(part) }, set: { set(person.id, Int($0.rounded())) }),
                in: 0...100, step: 1
              ).accessibilityLabel("\(person.name)’s percentage")
            }
          }.monospacedDigit()
        }
      }
    }.frame(maxWidth: .infinity, alignment: .leading)
  }

  // Whole percentages that always reach 100. Your part takes up the rest, so
  // 50/30/20 needs two moves and can't be left unfinished.
  private var percents: Amounts {
    let parts = apportion(100, weights: split.weights)
    return Dictionary(uniqueKeysWithValues: split.people.map { ($0, parts[$0] ?? 0) })
  }
  private func set(_ person: Int, _ value: Int) {
    var parts = percents
    let others = parts.filter { $0.key != person && $0.key != Member.owner }.values.reduce(0, +)
    let part = min(max(0, value), 100 - others)
    parts[person] = part
    parts[Member.owner] = 100 - others - part
    split = Split(people: split.people, custom: parts)
  }
}

struct SplitForm: View {
  @Environment(\.dismiss) var dismiss
  @Binding var model: Plan
  let card: Card
  @State var split: Split
  var body: some View {
    VStack(spacing: 0) {
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          Text("Always split this card").font(.editorial(28)).accessibilityAddTraits(.isHeader)
          Label(model.cardName(card), systemImage: "creditcard").font(.headline)
          SplitChoice(members: model.members, split: $split).frame(
            maxWidth: .infinity, alignment: .leading
          ).folio()
          Text(
            "Only new purchases use this split. Ones that aren’t final yet keep the split they have."
          )
          .foregroundStyle(Color.subtle)
          if model.cardSplits[card] != nil {
            Button("Stop splitting this card", role: .destructive) {
              model.cardSplits[card] = nil
              dismiss()
            }.buttonStyle(.secondary)
          }
        }.padding(20)
      }
      Divider()
      ButtonRow(.edges) {
        Button { dismiss() } label: { Text("Cancel").tappable() }.keyboardShortcut(.cancelAction)
        Button("Save split") {
          model.cardSplits[card] = split
          dismiss()
        }.buttonStyle(.primary).keyboardShortcut(.defaultAction).disabled(
          split.people == [Member.owner])
      }.controlSize(.large).padding(18)
    }.background(Color.paper).interactiveDismissDisabled()
      #if os(macOS)
        .frame(width: 460, height: 480)
      #endif
  }
}
