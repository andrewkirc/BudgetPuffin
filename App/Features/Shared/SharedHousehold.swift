import SwiftUI

// Who is in the household, how each person signs in, and what they can see.
// Everything is a draft until Save, and Save is one undoable change.
struct HouseholdEditor: View {
  @Environment(AppModel.self) private var model
  @Environment(\.deck) private var deck
  @State private var draft = Plan()
  @State private var loaded = false
  var body: some View {
    let names = draft.members.map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
    let valid = !names.contains("") && Set(names).count == names.count
    let removed = model.plan.members.filter { prior in !draft.members.contains { $0.id == prior.id } }
    SheetScaffold(
      "Household",
      subtitle: "You hold the card. Add people to share purchases, or keep only yourself for a personal budget.",
      icon: "person.2.fill", tone: .sea, width: 600,
      primary: SheetAction("Save", enabled: valid && loaded) { save() }
    ) {
      presets
      people(valid: valid)
      if !removed.isEmpty {
        Callout(
          "Removing \(removed.map(\.name).joined(separator: " and ")) also removes their planning accounts, loans and assumptions.",
          message: "Event ledgers stay separate. Undo is available right after you save.", tone: .coral,
          icon: "person.crop.circle.badge.minus")
      }
      if let index = draft.members.firstIndex(where: { $0.id == 1 }) {
        SharedToggle(
          "Include sample opening balances for \(draft.members[index].name)",
          subtitle: "\(BudgetSeed.december.usd) due Dec 21, \(BudgetSeed.january.usd) on Jan 21 and \(BudgetSeed.future.usd) later, owed from before the plan began.",
          isOn: $draft.includeOpening, tone: .sea
        )
        .well()
        .accessibilityIdentifier("household.opening")
      }
      if draft.members.count > 1 {
        accounts
        privacy
      }
    }
    .onAppear {
      guard !loaded else { return }
      loaded = true
      draft = model.plan
      draft.seatEveryone()
    }
    .accessibilityIdentifier("sheet.household")
  }

  // MARK: Size presets

  private var presets: some View {
    VStack(alignment: .leading, spacing: Space.s) {
      SharedFormLabel("Household size")
      HStack(spacing: Space.s) {
        ForEach(HouseholdKind.allCases) { kind in
          preset(kind)
        }
      }
      ForEach(HouseholdKind.allCases) { kind in
        let blockers = draft.blockers(for: kind)
        if !blockers.isEmpty && draft.kind != kind {
          HStack(alignment: .top, spacing: Space.s) {
            Image(systemName: "lock.fill").font(.caption).foregroundStyle(Tone.sun.ink).accessibilityHidden(true)
            Text(
              "\(kind.rawValue) is not available yet. \(blockers.map(\.name).joined(separator: " and ")) \(blockers.count == 1 ? "is" : "are") part of shared charges. Change those charges first."
            )
            .font(Typo.small).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
          }
        }
      }
    }
  }

  private func preset(_ kind: HouseholdKind) -> some View {
    let on = draft.kind == kind
    let blocked = !draft.blockers(for: kind).isEmpty
    let shape = RoundedRectangle(cornerRadius: Radius.inner + 2, style: .continuous)
    let icon = kind == .solo ? "person.fill" : kind == .couple ? "person.2.fill" : "person.3.fill"
    return Button {
      guard !on else { return }
      withAnimation(.snappy) {
        draft.apply(kind)
        // Going down to one person and back keeps the saved choice for the
        // sample opening balances instead of silently dropping them.
        if draft.members.contains(where: { $0.id == 1 }) && model.plan.members.contains(where: { $0.id == 1 }) {
          draft.includeOpening = model.plan.includeOpening
        }
      }
    } label: {
      VStack(alignment: .leading, spacing: 6) {
        HStack {
          Image(systemName: icon).font(.title3.weight(.semibold)).foregroundStyle(on ? Tone.sea.ink : Palette.ink2)
          Spacer(minLength: 0)
          if on {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Tone.sea.ink)
          } else if blocked {
            Image(systemName: "lock.fill").font(.caption).foregroundStyle(Palette.ink3)
          }
        }
        Text(kind.rawValue).font(.system(.subheadline, design: .rounded).weight(.semibold))
          .foregroundStyle(Palette.ink).lineLimit(1).minimumScaleFactor(0.8)
        Text(kind.size == 1 ? "1 person" : kind == .family && draft.members.count > 4 ? "4 or more" : "\(kind.size) people")
          .font(.caption).foregroundStyle(Palette.ink2)
      }
      .padding(Space.m).frame(maxWidth: .infinity, alignment: .leading)
      .background(shape.fill(on ? Tone.sea.wash : Palette.well))
      .overlay(shape.strokeBorder(on ? Tone.sea.fill.opacity(0.7) : Palette.line, lineWidth: on ? 1.5 : 1))
      .contentShape(shape)
      .opacity(blocked && !on ? 0.55 : 1)
    }
    .buttonStyle(.plain).disabled(blocked)
    .accessibilityLabel("\(kind.rawValue), \(kind.size) \(kind.size == 1 ? "person" : "people")")
    .accessibilityValue(on ? "Selected" : blocked ? "Not available while charges involve a member" : "")
    .accessibilityAddTraits(on ? .isSelected : [])
    .accessibilityIdentifier("household.kind.\(kind.size)")
  }

  // MARK: People

  private func people(valid: Bool) -> some View {
    VStack(alignment: .leading, spacing: Space.s) {
      SharedFormLabel("People")
      ForEach($draft.members) { $person in
        personRow($person)
      }
      HStack {
        Button("Add a person", systemImage: "person.badge.plus") { addPerson() }
          .buttonStyle(.puffin(.secondary, compact: true)).accessibilityIdentifier("household.add")
        Spacer()
      }
      Text(
        valid
          ? "New people can join a card rule or be picked on single items. The first person is the cardholder."
          : "Give each person a different name, and leave none empty."
      )
      .font(Typo.small).foregroundStyle(valid ? Palette.ink2 : Tone.coral.ink)
      .fixedSize(horizontal: false, vertical: true)
      .accessibilityIdentifier("household.hint")
    }
  }

  private func personRow(_ person: Binding<Member>) -> some View {
    let member = person.wrappedValue
    let inUse = model.plan.charges.contains { $0.involves(member.id) }
    return HStack(alignment: .center, spacing: Space.s) {
      Avatar(member, size: deck == .desk ? 30 : 36)
      Field("") {
        TextField("Display name", text: person.name).textFieldStyle(.plain).font(.body)
          .foregroundStyle(Palette.ink).accessibilityLabel("Display name for \(member.name)")
      }
      .accessibilityIdentifier("household.name.\(member.id)")
      Group {
        if member.id == Member.owner {
          Chip("Cardholder", icon: "creditcard.fill", tone: .beak)
        } else if inUse {
          Chip("In use", icon: "lock.fill", tone: .sun)
            .accessibilityHint("This person is part of shared charges. Change those charges before removing them.")
          #if os(macOS)
            .help("This person is part of shared charges. Change those charges before removing them.")
          #endif
        } else {
          IconButton("person.crop.circle.badge.minus", label: "Remove \(member.name)", tone: .coral, filled: false) {
            withAnimation(.snappy) { draft.members.removeAll { $0.id == member.id } }
          }
          .accessibilityIdentifier("household.remove.\(member.id)")
        }
      }
      .frame(minWidth: 96, alignment: .trailing)
    }
  }

  // Reuse id 1 only when neither the draft nor the saved household has it, so
  // the sample opening balances stay tied to the original second member.
  private func addPerson() {
    let used = Set((draft.members + model.plan.members).map(\.id))
    let id = used.contains(1) ? (used.max() ?? 0) + 1 : 1
    var name = "Member \(id + 1)"
    var n = id + 1
    while draft.members.contains(where: { $0.name.lowercased() == name.lowercased() }) {
      n += 1
      name = "Member \(n)"
    }
    withAnimation(.snappy) {
      draft.members.append(Member(id: id, name: name))
      if draft.sharing.seats[id] == nil {
        draft.sharing.seats[id] = Seat(account: "member\(id + 1)@example.com", joined: false)
      }
    }
  }

  // MARK: Apple Accounts

  private var accounts: some View {
    VStack(alignment: .leading, spacing: Space.s) {
      HStack {
        SharedFormLabel("Separate Apple Accounts")
        Spacer()
        SimBadge()
      }
      Text("Each person signs in with their own Apple Account. No one shares a password or a login.")
        .font(Typo.small).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
      VStack(spacing: Space.s) {
        ForEach(draft.members) { member in
          let seat = draft.sharing.seats[member.id] ?? Seat(account: "member\(member.id + 1)@example.com", joined: false)
          HStack(spacing: Space.s) {
            Avatar(member, size: 28)
            VStack(alignment: .leading, spacing: 0) {
              Text(member.name).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.ink).lineLimit(1)
              Text(seat.account).font(.caption).foregroundStyle(Palette.ink2).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 4)
            if member.id == Member.owner {
              Chip("This device", icon: "laptopcomputer.and.iphone")
            } else if seat.joined {
              Chip("Joined", icon: "checkmark", tone: .kelp)
            } else {
              Button("Send invite (simulated)") {
                withAnimation(.snappy) {
                  var updated = seat
                  updated.joined = true
                  draft.sharing.seats[member.id] = updated
                }
              }
              .buttonStyle(.puffin(.secondary, compact: true, tone: .sea))
              .accessibilityIdentifier("household.invite.\(member.id)")
            }
          }
          .accessibilityElement(children: .contain)
        }
      }
      .well()
    }
  }

  // MARK: Shared or private

  private var privacy: some View {
    VStack(alignment: .leading, spacing: Space.s) {
      SharedFormLabel("What the others can see")
      HStack(alignment: .top, spacing: Space.s) {
        Image(systemName: "eye.fill").foregroundStyle(Tone.sea.ink).accessibilityHidden(true)
        Text("The shared tab and each person’s own share are always visible to them. Choose what else to share.")
          .font(Typo.small).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
      }
      VStack(alignment: .leading, spacing: Space.s) {
        SharedToggle(
          "Your daily allowance", subtitle: "What you can spend per weekday and weekend, and the budget behind it.",
          isOn: $draft.sharing.access.allowance, tone: .sea)
        Hairline()
        SharedToggle(
          "Checking forecast", subtitle: "The checking balance ahead and its lowest point.",
          isOn: $draft.sharing.access.checking, tone: .sea)
        Hairline()
        SharedToggle(
          "Card balances", subtitle: "What each card owes, without the personal purchases behind it.",
          isOn: $draft.sharing.access.cards, tone: .sea)
        Hairline()
        SharedToggle(
          "The long view", subtitle: "Net worth, savings goals, debt payoff and retirement.",
          isOn: $draft.sharing.access.longView, tone: .sea)
        Hairline()
        SharedToggle(
          "Group ledgers", subtitle: "Trips, the wedding and family costs they take part in.",
          isOn: $draft.sharing.access.events, tone: .sea)
      }
      .well()
      .accessibilityIdentifier("household.access")
      Text("Your own purchases stay private either way.")
        .font(Typo.small).foregroundStyle(Palette.ink2)
    }
  }

  // MARK: Save

  private func save() {
    let people = draft.members.map {
      Member(id: $0.id, name: $0.name.trimmingCharacters(in: .whitespacesAndNewlines))
    }
    let opening = draft.includeOpening
    let access = draft.sharing.access
    let seats = draft.sharing.seats
    let count = people.count
    model.act(
      "Household saved",
      count == 1
        ? "A personal budget. Everything you spend counts as yours."
        : "\(count) people. Card rules and existing charges keep their split.",
      tone: .sea, icon: "person.2.circle.fill"
    ) { plan in
      plan.includeOpening = opening
      plan.setHousehold(people)
      plan.seatEveryone()
      for member in plan.members {
        if let seat = seats[member.id] { plan.sharing.seats[member.id] = seat }
      }
      plan.sharing.access = access
    }
    model.reconcileHousehold()
  }
}

// A small section label inside an editor.
struct SharedFormLabel: View {
  let text: String
  init(_ text: String) { self.text = text }
  var body: some View {
    Text(text).font(.system(.subheadline, design: .rounded).weight(.semibold)).foregroundStyle(Palette.ink)
      .accessibilityAddTraits(.isHeader)
  }
}

// A switch row whose switch always sits on the trailing edge, on the Mac too.
struct SharedToggle: View {
  let title: String
  var subtitle: String?
  @Binding var isOn: Bool
  var tone = Tone.sea
  init(_ title: String, subtitle: String? = nil, isOn: Binding<Bool>, tone: Tone = .sea) {
    self.title = title
    self.subtitle = subtitle
    _isOn = isOn
    self.tone = tone
  }
  var body: some View {
    HStack(alignment: .center, spacing: Space.m) {
      VStack(alignment: .leading, spacing: 2) {
        Text(title).font(.body).foregroundStyle(Palette.ink).fixedSize(horizontal: false, vertical: true)
        if let subtitle {
          Text(subtitle).font(Typo.small).foregroundStyle(Palette.ink2)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .accessibilityHidden(true)
      Toggle(title, isOn: $isOn).labelsHidden().toggleStyle(.switch).tint(tone.fill)
        .accessibilityLabel(title).accessibilityHint(subtitle ?? "")
    }
    .frame(minHeight: FieldMetrics.height - 8)
    .contentShape(Rectangle())
  }
}
