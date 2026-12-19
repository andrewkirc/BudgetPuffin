import SwiftUI

struct HouseholdEditor: View {
  @Binding var model: Plan
  @State var people: [Member]
  @State var opening: Bool
  @Environment(\.dismiss) var dismiss
  var body: some View {
    let names = people.map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
    let valid = !names.contains("") && Set(names).count == names.count
    VStack(alignment: .leading, spacing: 16) {
      Text("Household").font(.title2.bold())
      Text(
        "You hold the card. Add people to share purchases, or keep only yourself for a personal budget."
      ).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      ScrollView {
        VStack(spacing: 12) {
          ForEach($people) { $person in
            HStack {
              Image(systemName: person.id == 0 ? "person.crop.circle.fill" : "person.crop.circle")
              TextField("Display name", text: $person.name)
              if person.id == 0 {
                Text("Cardholder").foregroundStyle(.secondary)
              } else if model.charges.contains(where: { $0.involves(person.id) }) {
                Text("In use").help("Reassign this person’s charges before removing them.")
              } else {
                Button("Remove", role: .destructive) {
                  let id = person.id
                  people.removeAll { $0.id == id }
                }
              }
            }
          }
        }.padding(4)
      }.frame(height: min(210, CGFloat(people.count * 38 + 10)))
      if model.members.contains(where: { prior in !people.contains(where: { $0.id == prior.id }) })
      {
        Text(
          "Removing a member also removes their planning accounts, loans and assumptions. Event ledgers stay separate."
        ).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
      }
      Button("Add person", systemImage: "person.badge.plus") {
        let id = max(1, (people + model.members).map(\.id).max() ?? 0) + 1
        people.append(Member(id: id, name: "Member \(id+1)"))
      }
      if let second = people.first(where: { $0.id == 1 }) {
        Toggle("Include sample opening balances for \(second.name)", isOn: $opening)
      }
      Text(
        valid
          ? "New members can be added to card rules or selected on individual items."
          : "Use a different, nonempty name for each person."
      ).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      HStack {
        Spacer()
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Button("Save") {
          model.includeOpening = opening
          model.setHousehold(
            people.map {
              Member(id: $0.id, name: $0.name.trimmingCharacters(in: .whitespacesAndNewlines))
            })
          dismiss()
        }.keyboardShortcut(.defaultAction).disabled(!valid)
      }
    }.padding(24).frame(width: 460)
  }
}

struct SplitChoice: View {
  let members: [Member]
  @Binding var split: Split
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Menu("People") {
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
                systemImage: split.people.contains(person.id) ? "checkmark.circle.fill" : "circle")
            }.disabled(split.people == [person.id])
          }
        }.fixedSize()
        Text(split.title(members)).lineLimit(2)
      }
      HStack {
        Button("Mine") { split = .personal }
        Button("Everyone equally") { split = Split(people: Set(members.map(\.id))) }
        if members.count == 2 {
          Button(members[1].name + " only") { split = Split(people: [members[1].id]) }.lineLimit(1)
        }
      }
      if split.people.contains(0) && split.people.count > 1 {
        Toggle(
          "Custom percentage",
          isOn: Binding(
            get: { split.otherPercent != nil }, set: { split.otherPercent = $0 ? 50 : nil }))
        if let pct = split.otherPercent {
          HStack {
            Slider(
              value: Binding(
                get: { Double(split.otherPercent ?? pct) },
                set: { split.otherPercent = Int($0.rounded()) }), in: 1...100, step: 1
            ).accessibilityLabel("Others’ percentage")
            Stepper(
              "Others \(pct)%",
              value: Binding(get: { split.otherPercent ?? pct }, set: { split.otherPercent = $0 }),
              in: 1...100
            ).fixedSize()
          }
          if split.people.count > 2 {
            Text("The selected members divide the others’ percentage equally.").font(.callout)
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
    VStack(alignment: .leading, spacing: 16) {
      Text("Auto-split new charges").font(.title2.bold())
      Label(card.rawValue, systemImage: "creditcard").font(.headline)
      SplitChoice(members: model.members, split: $split)
      Text("Existing charges keep their split, including pending charges that post later.")
        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      HStack {
        if model.cardSplits[card] != nil {
          Button("Turn off auto-split", role: .destructive) {
            model.cardSplits[card] = nil
            dismiss()
          }
        }
        Spacer()
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Button("Save") {
          model.cardSplits[card] = split
          dismiss()
        }.keyboardShortcut(.defaultAction).disabled(split.people == [Member.owner])
      }
    }.padding(24).frame(width: 480)
  }
}
