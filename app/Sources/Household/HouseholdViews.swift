// SPDX-License-Identifier: MPL-2.0
import SwiftUI

struct HouseholdEditor: View {
  @Binding var model: Plan
  @State var people: [Member]
  @State var opening: Bool
  var protectedMembers: Set<Int> = []
  @Environment(\.dismiss) private var dismiss
  @State private var shared = Set<Int>()
  @State private var sync = false
  @State private var loaded = false
  @State private var removedPeople = [Member]()
  @State private var statements = false

  private func inUse(_ id: Int) -> Bool {
    protectedMembers.contains(id) || model.charges.contains { $0.involves(id) }
      || model.settlements.contains { $0.member == id }
  }

  private var participants: [Member] { people.filter { shared.contains($0.id) && $0.id != 0 } }
  private var trimmed: [Member] {
    people.map {
      var person = $0
      person.name = person.name.trimmingCharacters(in: .whitespacesAndNewlines)
      return person
    }
  }
  private var valid: Bool {
    let names = trimmed.map { $0.name.lowercased() }
    return !names.contains("") && Set(names).count == names.count
  }

  private func addPerson() {
    if let removed = removedPeople.popLast() {
      people.append(removed)
    } else {
      let id = (people.map(\.id).max() ?? 0) + 1
      people.append(Member(id: id, name: "Member \(id + 1)"))
    }
  }

  private func resize(_ size: Int) {
    guard size != min(people.count, 3) else { return }
    while people.count < size { addPerson() }
    while people.count > size, let index = people.lastIndex(where: { $0.id != 0 && !inUse($0.id) })
    {
      removedPeople.append(people.remove(at: index))
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text("Household").font(.editorial(30)).padding(20)
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          let required = 1 + people.filter { $0.id != 0 && inUse($0.id) }.count
          Picker("Household size", selection: Binding(get: { min(people.count, 3) }, set: resize)) {
            Text("Solo").tag(1).disabled(required > 1)
            Text("Couple").tag(2).disabled(required > 2)
            Text("Family").tag(3)
          }.pickerStyle(.segmented).labelsHidden()
          VStack(alignment: .leading, spacing: 10) {
            ForEach($people) { $person in
              let id = person.id
              HStack {
                Image(systemName: id == 0 ? "person.crop.circle.fill" : "person.crop.circle")
                  .font(.title2).foregroundStyle(Color.inkAccent)
                TextField("Display name", text: $person.name).textFieldStyle(.roundedBorder)
                if id == 0 {
                  Text("Cardholder").font(.callout).foregroundStyle(Color.subtle)
                } else if inUse(id) {
                  Label("In use", systemImage: "lock").font(.caption)
                } else {
                  Button("Remove \(person.name)", systemImage: "minus.circle", role: .destructive) {
                    removedPeople.append(person)
                    people.removeAll { $0.id == id }
                  }.labelStyle(.iconOnly).frame(minWidth: 40, minHeight: 40)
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
            Button("Add person", systemImage: "person.badge.plus") { addPerson() }.buttonStyle(
              .bordered)
            if !valid {
              Text("Give each person a unique display name.").foregroundStyle(Color.coral)
            }
            if required > 1 {
              Text(
                "Members with charges, settlements or linked accounts must stay in the household."
              )
              .font(.callout)
              .foregroundStyle(Color.subtle)
            }
            if model.members.contains(where: { old in !people.contains { $0.id == old.id } }) {
              Text(
                model.isDemo
                  ? "Saving clears the removed members’ sample accounts, loans and planning assumptions."
                  : "Saving clears any planning assumptions for removed members."
              ).foregroundStyle(Color.coral)
            }
            #if BUDGETPUFFIN_CLOUD
              if !model.isDemo
                && model.members.contains(where: { !trimmed.contains($0) && $0.id != 0 })
              {
                Text(
                  "Removing or renaming a member pauses automatic updates. Stop sharing in Statements to revoke an existing invitation."
                ).foregroundStyle(Color.coral)
              }
            #endif
          }.folio()
          if model.isDemo {
            if people.count > 1 { sharing }
            if let second = people.first(where: { $0.id == 1 }) {
              Toggle("Include sample opening balances for \(second.name)", isOn: $opening)
            }
          } else {
            VStack(alignment: .leading, spacing: 10) {
              Button("Statements", systemImage: "person.2.badge.key") { statements = true }
                .buttonStyle(.bordered).controlSize(.large).disabled(trimmed != model.members)
              Text(
                trimmed == model.members
                  ? "Private by default. Review one member’s statement, share it or open one you received."
                  : "Save your household before managing statements."
              ).font(.callout)
                .foregroundStyle(Color.subtle)
            }.folio()
          }
        }.padding(.horizontal, 20).padding(.bottom, 20)
      }
      Divider()
      HStack {
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Spacer()
        Button("Save household") {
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
        }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(!valid)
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
      .sheet(isPresented: $statements) { StatementCenter(plan: model) }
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
      HStack {
        Button("Mine") { split = .personal }
        Button("Everyone") { split = Split(people: Set(members.map(\.id))) }
        Menu("People") {
          Section("Assign to one person") {
            ForEach(members) { person in
              Button(person.name) { split = Split(people: [person.id]) }
            }
          }
          Section("Split equally") {
            ForEach(members) { person in
              Button {
                if split.people.contains(person.id) {
                  split.people.remove(person.id)
                } else {
                  split.people.insert(person.id)
                }
                split.otherPercent = nil
              } label: {
                Label(
                  person.name,
                  systemImage: split.people.contains(person.id) ? "checkmark.circle.fill" : "circle"
                )
              }.disabled(split.people == [person.id])
            }
          }
        }.fixedSize()
      }.buttonStyle(.bordered)
      if split.people.contains(0) && split.people.count > 1 {
        Toggle(
          "Custom percentage",
          isOn: Binding(
            get: { split.otherPercent != nil }, set: { split.otherPercent = $0 ? 50 : nil }))
        if let pct = split.otherPercent {
          Stepper(
            "Others \(pct)%",
            value: Binding(get: { split.otherPercent ?? pct }, set: { split.otherPercent = $0 }),
            in: 1...100)
          Slider(
            value: Binding(
              get: { Double(split.otherPercent ?? pct) },
              set: { split.otherPercent = Int($0.rounded()) }), in: 1...100, step: 1
          ).accessibilityLabel("Others’ percentage")
          if split.people.count > 2 {
            Text("Others divide their percentage equally.").font(.callout)
          }
        }
      }
    }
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
          Text("Auto-split").font(.editorial(30))
          Label(model.cardName(card), systemImage: "creditcard").font(.headline)
          SplitChoice(members: model.members, split: $split).frame(
            maxWidth: .infinity, alignment: .leading
          ).folio()
          Text(
            "Only new charges use this split. Pending charges keep their original split when they post."
          )
          .foregroundStyle(Color.subtle)
          if model.cardSplits[card] != nil {
            Button("Turn off auto-split", role: .destructive) {
              model.cardSplits[card] = nil
              dismiss()
            }.buttonStyle(.bordered)
          }
        }.padding(20)
      }
      Divider()
      HStack {
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Spacer()
        Button("Save split") {
          model.cardSplits[card] = split
          dismiss()
        }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(
          split.people == [Member.owner])
      }.controlSize(.large).padding(18)
    }.background(Color.paper).interactiveDismissDisabled()
      #if os(macOS)
        .frame(width: 460, height: 480)
      #endif
  }
}
