import SwiftUI

// The shared tab. It answers "who owes what, and when?" and shows how each
// shared purchase was split. Payments here are local records. No money moves.
struct SharedScreen: View {
  @Environment(AppModel.self) private var model
  @Environment(\.deck) private var deck
  var body: some View {
    let plan = model.plan
    Page(.dawn) {
      PageHeader(eyebrow: "Everyday · \(snapshot.long)", title: "Shared tab", narrative: narrative(plan)) {
        if deck != .phone {
          Button {
            model.present(.household)
          } label: {
            AvatarStack(members: plan.members, size: 34)
          }
          .buttonStyle(.plain).accessibilityLabel("Household")
          .accessibilityHint("Opens household setup")
        }
      }
      if plan.isSolo {
        SharedSoloLayout()
      } else {
        switch deck {
        case .phone: phone
        case .pad: pad
        case .desk: desk
        }
      }
    }
    .accessibilityIdentifier("screen.shared")
  }

  // One column. Who owes what and the next due date come first.
  private var phone: some View {
    VStack(alignment: .leading, spacing: 16) {
      SharedHero()
      SharedActions()
      members
      SharedChargesCard()
      SharedRulesCard()
      SharedPaymentsCard()
      if model.plan.includeOpening { SharedOpeningCard() }
      SharedSyncCard()
    }
  }

  // Two panes for two people at a table: the people on the left, how the
  // money was split on the right.
  private var pad: some View {
    VStack(alignment: .leading, spacing: 16) {
      SharedHero()
      SharedActions()
      HStack(alignment: .top, spacing: 16) {
        VStack(alignment: .leading, spacing: 16) {
          SharedPaneTitle("Who owes what", icon: "person.2.fill")
          members
          SharedPaymentsCard()
          if model.plan.includeOpening { SharedOpeningCard() }
        }
        .frame(maxWidth: .infinity, alignment: .top)
        VStack(alignment: .leading, spacing: 16) {
          SharedPaneTitle("How it was split", icon: "arrow.triangle.branch")
          SharedChargesCard()
          SharedRulesCard()
          SharedSyncCard()
        }
        .frame(maxWidth: .infinity, alignment: .top)
      }
    }
  }

  // The full Mac canvas: people and their dates, the charges, then the rules
  // and sync, side by side.
  private var desk: some View {
    VStack(alignment: .leading, spacing: 16) {
      SharedHero()
      SharedActions()
      SharedDeskColumns(members: members)
    }
  }

  private var members: some View {
    ForEach(model.plan.members.dropFirst()) { member in
      SharedMemberCard(member: member)
    }
  }

  private func narrative(_ plan: Plan) -> [Narrative.Part] {
    if plan.isSolo {
      return [
        .t("This is a personal budget. "), .t("Everything you spend counts as yours, "),
        .t("and there is "), .f("no one to settle up with", .sea), .t("."),
      ]
    }
    let others = plan.members.dropFirst()
    if plan.tab <= 0 {
      return [
        .t("Everyone is "), .f("settled up", .kelp),
        .t(". New shared charges join the "), .f("January 21", .sea), .t(" settlement."),
      ]
    }
    var parts: [Narrative.Part]
    if others.count == 1, let only = others.first {
      parts = [.t("\(only.name) owes you "), .f(plan.tab.usd, .sea), .t(". ")]
    } else {
      parts = [.t("The household owes you "), .f(plan.tab.usd, .sea), .t(". ")]
    }
    if let due = plan.nextDue {
      if others.count == 1 {
        parts += [.f(due.left.usd, .beak), .t(" is due "), .f(due.date.sharedDay, .beak), .t(".")]
      } else {
        parts += [
          .t("\(plan.name(of: due.member)) owes "), .f(due.left.usd, .beak), .t(" by "),
          .f(due.date.sharedDay, .beak), .t("."),
        ]
      }
    }
    return parts
  }
}

// Three columns that keep related cards together on a wide window. A narrower
// window falls back to two.
private struct SharedDeskColumns<Members: View>: View {
  let members: Members
  @Environment(AppModel.self) private var model
  @Environment(\.pageWidth) private var width
  var body: some View {
    let plan = model.plan
    if width >= 1020 {
      HStack(alignment: .top, spacing: 16) {
        column {
          members
          if plan.includeOpening { SharedOpeningCard() }
        }
        column {
          SharedChargesCard()
          SharedPaymentsCard()
        }
        column {
          SharedRulesCard()
          SharedSyncCard()
        }
      }
    } else {
      HStack(alignment: .top, spacing: 16) {
        column {
          members
          SharedPaymentsCard()
          if plan.includeOpening { SharedOpeningCard() }
        }
        column {
          SharedChargesCard()
          SharedRulesCard()
          SharedSyncCard()
        }
      }
    }
  }
  private func column<C: View>(@ViewBuilder _ content: () -> C) -> some View {
    VStack(alignment: .leading, spacing: 16) { content() }.frame(maxWidth: .infinity, alignment: .top)
  }
}

struct SharedPaneTitle: View {
  let text: String
  let icon: String
  init(_ text: String, icon: String) {
    self.text = text
    self.icon = icon
  }
  var body: some View {
    HStack(spacing: 6) {
      Image(systemName: icon).font(.caption.weight(.bold)).accessibilityHidden(true)
      Overline(text, tone: .sea)
    }
    .foregroundStyle(Tone.sea.ink).padding(.leading, 4).padding(.top, 2)
  }
}

// MARK: Hero

// The answer to "who owes what" in one glance, with the calendar of dates
// beside it.
private struct SharedHero: View {
  @Environment(AppModel.self) private var model
  @Environment(\.deck) private var deck
  @Environment(\.pageWidth) private var width
  var body: some View {
    let plan = model.plan
    let wide = width >= 720
    Group {
      if wide {
        HStack(alignment: .top, spacing: Space.xl) {
          summary(plan).frame(maxWidth: 420, alignment: .leading)
          SharedCalendar().frame(maxWidth: .infinity)
        }
      } else {
        VStack(alignment: .leading, spacing: Space.l) {
          summary(plan)
          SharedCalendar()
        }
      }
    }
    .padding(Space.l + 2)
    .background {
      let shape = RoundedRectangle(cornerRadius: Radius.card + 4, style: .continuous)
      shape.fill(Palette.card)
        .overlay(
          shape.fill(
            LinearGradient(
              colors: [Tone.sea.fill.opacity(0.24), Tone.kelp.fill.opacity(0.08), .clear],
              startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .overlay(alignment: .bottomTrailing) {
          Circle().fill(Tone.sea.fill.opacity(0.16)).frame(width: 280, height: 280)
            .offset(x: 90, y: 140).blur(radius: 10)
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(Tone.sea.fill.opacity(0.35)))
        .shadow(color: Palette.shadow.opacity(0.10), radius: 16, y: 8)
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("shared.hero")
  }

  @ViewBuilder private func summary(_ plan: Plan) -> some View {
    let others = Array(plan.members.dropFirst())
    VStack(alignment: .leading, spacing: Space.m) {
      HStack(spacing: 10) {
        AvatarStack(members: others, size: deck == .phone ? 34 : 38)
        Image(systemName: "arrow.right").font(.subheadline.weight(.bold))
          .foregroundStyle(Tone.sea.ink).accessibilityHidden(true)
        Avatar(plan.members[0], size: deck == .phone ? 34 : 38)
        Spacer(minLength: 0)
        Puffin(mood: plan.tab > 0 ? .content : .proud, size: deck == .phone ? 54 : 64)
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("\(others.map(\.name).joined(separator: ", ")) to \(plan.members[0].name)")
      VStack(alignment: .leading, spacing: 2) {
        Overline(plan.tab > 0 ? "Owed to you" : "All settled", tone: .sea)
        Money(plan.tab, size: .hero, tone: plan.tab > 0 ? nil : .kelp)
          .accessibilityIdentifier("shared.total")
      }
      if let due = plan.nextDue {
        HStack(alignment: .top, spacing: 10) {
          IconTile("calendar", tone: .beak, size: 34)
          VStack(alignment: .leading, spacing: 2) {
            Text("Next: \(due.left.usd) from \(plan.name(of: due.member))")
              .font(.system(.body, design: .rounded).weight(.semibold)).foregroundStyle(Palette.ink)
              .fixedSize(horizontal: false, vertical: true)
            Text("Due \(due.date.sharedDay) · \(due.date.away)")
              .font(Typo.small).foregroundStyle(Palette.ink2)
          }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("shared.nextDue")
      } else {
        Text("Nothing is waiting. New shared charges join the January 21 settlement.")
          .font(Typo.note).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
      }
      FlowRow(spacing: 8, lineSpacing: 8) {
        if let due = plan.nextDue {
          Button("Record a payment", systemImage: "tray.and.arrow.down.fill") {
            model.present(.settle(due.member))
          }
          .buttonStyle(.puffin(.primary, compact: true)).accessibilityIdentifier("shared.settle")
        }
        if let first = plan.members.dropFirst().first {
          Button(
            others.count == 1 ? "See what \(first.name) sees" : "See their view",
            systemImage: "eye"
          ) {
            model.present(.memberView((plan.nextDue?.member) ?? first.id))
          }
          .buttonStyle(.puffin(.secondary, compact: true)).accessibilityIdentifier("shared.memberView")
        }
      }
    }
  }
}

// MARK: Actions

private struct SharedActions: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    let plan = model.plan
    FlowRow(spacing: 8, lineSpacing: 8) {
      Button("Itemize a receipt", systemImage: "doc.viewfinder") { model.present(.receipt(nil)) }
        .buttonStyle(.puffin(.secondary, compact: true)).accessibilityIdentifier("shared.itemize")
      Button("Add a shared charge", systemImage: "plus") { addSharedCharge(plan) }
        .buttonStyle(.puffin(.secondary, compact: true)).disabled(plan.isSolo)
        .accessibilityIdentifier("shared.addCharge")
      Button("Household", systemImage: "person.2.badge.gearshape") { model.present(.household) }
        .buttonStyle(.puffin(.secondary, compact: true)).accessibilityIdentifier("shared.household")
      Button("Cash flow", systemImage: "water.waves") { model.go(.cash) }
        .buttonStyle(.puffin(.quiet, compact: true, tone: .sea)).accessibilityIdentifier("shared.cash")
    }
  }
  // Use the first card with a rule. Otherwise a Chase charge split evenly.
  private func addSharedCharge(_ plan: Plan) {
    if let card = Card.allCases.first(where: { plan.cardSplits[$0] != nil }) {
      model.present(.charge(plan.newCharge(on: card)))
    } else {
      var charge = plan.newCharge()
      charge.overrideShare = plan.everyone
      model.present(.charge(charge))
    }
  }
}

// MARK: Solo

private struct SharedSoloLayout: View {
  @Environment(AppModel.self) private var model
  @Environment(\.deck) private var deck
  var body: some View {
    Board {
      VStack(alignment: .leading, spacing: Space.m) {
        HStack(alignment: .top, spacing: Space.m) {
          Puffin(mood: .content, size: deck == .phone ? 64 : 84)
          VStack(alignment: .leading, spacing: 6) {
            Text("Just you, for now").font(Typo.serif(.title2, .bold)).foregroundStyle(Palette.ink)
            Text("Every purchase counts toward your own spending. Add a person when you want to share a card, split a receipt or settle up on the 21st.")
              .font(Typo.note).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
          }
        }
        Button("Add a person", systemImage: "person.badge.plus") { model.present(.household) }
          .buttonStyle(.puffin(.primary, compact: true)).accessibilityIdentifier("shared.addPerson")
        SharedActions()
      }
      .card(.tinted(.sea)).boardSpan(2)
      SharedWhatSharingAdds()
      if !model.plan.payments.isEmpty { SharedPaymentsCard() }
      SharedSyncCard()
    }
  }
}

private struct SharedWhatSharingAdds: View {
  var body: some View {
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader("What sharing adds", icon: "sparkles", tone: .sea)
      row("arrow.triangle.branch", "Auto-split by card", "A rule such as 50/50 splits each new charge to the cent.")
      row("calendar", "Dated settlements", "Each person's share lands on the 21st. Unpaid money rolls forward.")
      row("eye", "Their own view", "Each person sees their share. Your budget stays private unless you share it.")
    }
    .card()
  }
  private func row(_ icon: String, _ title: String, _ text: String) -> some View {
    HStack(alignment: .top, spacing: Space.m) {
      IconTile(icon, tone: .sea, size: 32)
      VStack(alignment: .leading, spacing: 2) {
        Text(title).font(.system(.body, design: .rounded).weight(.semibold)).foregroundStyle(Palette.ink)
        Text(text).font(Typo.small).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
      }
    }
    .accessibilityElement(children: .combine)
  }
}

// MARK: Shared helpers

extension Date {
  // "Monday, Dec 21", for due dates in sentences.
  var sharedDay: String { formatted(.dateTime.weekday(.wide).month(.abbreviated).day()) }
}

extension Bucket {
  // A plain name for each dated part of a member's tab.
  var sharedTitle: String {
    switch slot {
    case 0: "December settlement"
    case 1: "January settlement"
    case 2: "Future balance, in full"
    default: "\(due.formatted(.dateTime.month(.wide))) installment"
    }
  }
}
