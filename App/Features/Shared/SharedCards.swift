import SwiftUI

// MARK: Payments received

struct SharedPaymentsCard: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    let plan = model.plan
    let payments = plan.payments.sorted { $0.date > $1.date }
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader(
        "Payments received",
        subtitle: "Local records only. No money moves.",
        icon: "tray.and.arrow.down.fill", tone: .kelp)
      if payments.isEmpty {
        Text("Nothing recorded yet. When someone pays you back, record it here and their oldest date is filled first.")
          .font(Typo.note).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
      } else {
        ForEach(Array(payments.enumerated()), id: \.element.id) { index, payment in
          if index > 0 { Hairline() }
          row(payment, plan)
        }
        Hairline()
        SharedLine("Received so far", plan.paidBack, strong: true, tone: .kelp)
      }
    }
    .card()
    .accessibilityIdentifier("shared.payments")
  }
  private func row(_ payment: Payment, _ plan: Plan) -> some View {
    let member = plan.members.first { $0.id == payment.member }
    return HStack(alignment: .center, spacing: Space.m) {
      if let member { Avatar(member, size: 32) }
      VStack(alignment: .leading, spacing: 2) {
        Text("\(plan.name(of: payment.member)) · \(payment.date.monthDay)")
          .font(.system(.body, design: .rounded).weight(.semibold)).foregroundStyle(Palette.ink)
        Text(payment.note.isEmpty ? "No note" : payment.note).font(Typo.small)
          .foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 4)
      Money(payment.amount, size: .body, tone: .kelp, sign: .always, weight: .semibold)
      IconButton("trash", label: "Remove payment of \(payment.amount.usd)", tone: .coral, filled: false) {
        model.act(
          "Payment removed", "\(plan.name(of: payment.member)) owes \(payment.amount.usd) more again.",
          tone: .neutral, icon: "trash.circle.fill"
        ) { plan in plan.payments.removeAll { $0.id == payment.id } }
      }
      .accessibilityIdentifier("shared.payment.remove.\(payment.id)")
    }
    .accessibilityElement(children: .contain)
  }
}

// MARK: Auto-split by card

struct SharedRulesCard: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    let plan = model.plan
    let ruled = Card.allCases.filter { plan.cardSplits[$0] != nil }
    let open = Card.allCases.filter { plan.cardSplits[$0] == nil }
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader(
        "Auto-split by card", subtitle: "A rule splits each new charge on that card.",
        icon: "arrow.triangle.branch", tone: .plum
      ) {
        if !open.isEmpty {
          Menu {
            ForEach(open) { card in
              Button(card.rawValue) { model.present(.cardRule(card)) }
            }
          } label: {
            HStack(spacing: 3) {
              Image(systemName: "plus").font(.caption.weight(.bold))
              Text("Add a rule")
            }
            .font(.system(.subheadline, design: .rounded).weight(.semibold)).foregroundStyle(Tone.plum.ink)
            .padding(.vertical, 6).contentShape(Rectangle())
          }
          .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
          .accessibilityIdentifier("shared.addRule")
        }
      }
      if ruled.isEmpty {
        Text("No card splits itself yet. Add a rule, or split single charges in their editor.")
          .font(Typo.note).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
      }
      ForEach(ruled) { card in
        if let split = plan.cardSplits[card] { row(card, split, plan) }
      }
      HStack(alignment: .top, spacing: Space.s) {
        Image(systemName: "info.circle").foregroundStyle(Palette.ink3).accessibilityHidden(true)
        Text("Rules apply to new charges only. To change one charge, open it and pick a different split.")
          .font(Typo.small).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
      }
    }
    .card()
    .accessibilityIdentifier("shared.rules")
  }
  private func row(_ card: Card, _ split: Split, _ plan: Plan) -> some View {
    let tone = Palette.tone(for: card)
    return VStack(alignment: .leading, spacing: Space.s) {
      HStack(alignment: .center, spacing: Space.m) {
        IconTile("creditcard.fill", tone: tone, size: 34)
        VStack(alignment: .leading, spacing: 1) {
          Text(card.rawValue).font(.system(.body, design: .rounded).weight(.semibold))
            .foregroundStyle(Palette.ink).fixedSize(horizontal: false, vertical: true)
          Text(split.title(plan.members)).font(Typo.round(.subheadline, .semibold)).monospacedDigit()
            .foregroundStyle(tone.ink)
        }
        .accessibilityElement(children: .combine)
        Spacer(minLength: 4)
        Button("Edit") { model.present(.cardRule(card)) }
          .buttonStyle(.puffin(.secondary, compact: true))
          .accessibilityLabel("Edit split for \(card.rawValue)")
          .accessibilityIdentifier("shared.rule.\(card.id)")
      }
      SplitBar(
        amounts: apportion(10000, weights: split.weights), members: plan.members, height: 8,
        legend: false)
      .padding(.leading, 46)
    }
    .well()
    .accessibilityElement(children: .contain)
  }
}

// MARK: Shared charges

struct SharedChargesCard: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    let plan = model.plan
    let shared = plan.charges.filter { $0.owed != 0 }
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader(
        "Shared charges",
        subtitle: shared.isEmpty
          ? "Nothing shared since Dec 18"
          : "\(shared.count) \(shared.count == 1 ? "charge" : "charges") · others owe \(plan.split.usd)",
        icon: "creditcard.and.123", tone: .sea)
      HStack(alignment: .top, spacing: Space.s) {
        Image(systemName: "calendar.badge.plus").foregroundStyle(Tone.sea.ink).accessibilityHidden(true)
        Text("New shared charges join the January 21 settlement. Each share is exact to the cent.")
          .font(Typo.small).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
      }
      .well(.sea, padding: Space.s + 2)
      if shared.isEmpty {
        EmptyState(
          "No shared charges yet",
          message: "Charges on a card with a rule split themselves. You can also itemize a receipt.",
          mood: .curious)
      }
      ForEach(shared) { charge in
        VStack(alignment: .leading, spacing: 6) {
          ChargeTicket(charge: charge, members: plan.members) { model.present(.charge(charge)) }
          HStack(spacing: Space.m) {
            Text(owedLine(charge, plan)).font(Typo.small).foregroundStyle(Palette.ink2)
              .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            LinkButton(charge.items.isEmpty ? "Itemize" : "Items", icon: "list.bullet.rectangle", tone: .beak) {
              model.present(.receipt(charge.id))
            }
            .accessibilityLabel("Itemize \(charge.name)")
            .accessibilityIdentifier("shared.charge.itemize.\(charge.id)")
            LinkButton("Edit", icon: "pencil", tone: .beak) { model.present(.charge(charge)) }
              .accessibilityLabel("Edit \(charge.name)")
              .accessibilityIdentifier("shared.charge.edit.\(charge.id)")
          }
          .padding(.horizontal, 4)
        }
      }
    }
    .card()
    .accessibilityIdentifier("shared.charges")
  }
  private func owedLine(_ charge: Charge, _ plan: Plan) -> String {
    let source = !charge.items.isEmpty ? "Itemized" : charge.autoSplit ? "Auto-split" : "Set by hand"
    return "\(source) · joins Jan 21"
  }
}

// MARK: Sample opening balances

struct SharedOpeningCard: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    let plan = model.plan
    let name = plan.name(of: 1)
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader(
        "Sample opening balances", subtitle: "What \(name) already owed when the plan began.",
        icon: "tray.full.fill", tone: .sun)
      VStack(spacing: 6) {
        SharedLine("Dec 21 · December tab", BudgetSeed.december)
        SharedLine("Jan 21 · before new shares", BudgetSeed.january)
        SharedLine("Later · the future balance", BudgetSeed.future, strong: true)
      }
      Text("When should the future balance arrive?").font(.system(.subheadline, design: .rounded).weight(.semibold))
        .foregroundStyle(Palette.ink)
      HStack(spacing: Space.s) {
        option(
          title: "All on Feb 21", detail: "\(BudgetSeed.future.usd) at once", on: plan.early, id: "shared.opening.early"
        ) { set(true) }
        option(
          title: "Mar, Apr, May", detail: "\((BudgetSeed.future / 3).usd) a month", on: !plan.early,
          id: "shared.opening.monthly"
        ) { set(false) }
      }
      Text("The total stays the same. Only the dates move, so cash flow can change while spending money does not.")
        .font(Typo.small).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
    }
    .card()
    .accessibilityIdentifier("shared.opening")
  }
  private func set(_ early: Bool) {
    guard model.plan.early != early else { return }
    model.act(
      early ? "Future balance expected Feb 21" : "Future balance split over three months",
      early ? "Cash flow expects \(BudgetSeed.future.usd) on Feb 21." : "Cash flow expects a payment on Mar 21, Apr 21 and May 21.",
      tone: .sea, icon: "calendar.circle.fill"
    ) { $0.early = early }
  }
  private func option(title: String, detail: String, on: Bool, id: String, action: @escaping () -> Void)
    -> some View
  {
    let shape = RoundedRectangle(cornerRadius: Radius.inner, style: .continuous)
    return Button(action: action) {
      HStack(alignment: .top, spacing: 8) {
        Image(systemName: on ? "largecircle.fill.circle" : "circle")
          .foregroundStyle(on ? Tone.sea.ink : Palette.ink3)
        VStack(alignment: .leading, spacing: 2) {
          Text(title).font(.system(.subheadline, design: .rounded).weight(.semibold))
            .foregroundStyle(Palette.ink)
          Text(detail).font(.caption).foregroundStyle(Palette.ink2).monospacedDigit()
        }
        Spacer(minLength: 0)
      }
      .padding(Space.m).frame(maxWidth: .infinity, alignment: .leading)
      .background(shape.fill(on ? Tone.sea.wash : Palette.well))
      .overlay(shape.strokeBorder(on ? Tone.sea.fill.opacity(0.6) : Palette.line))
      .contentShape(shape)
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(on ? .isSelected : [])
    .accessibilityIdentifier(id)
  }
}

// MARK: Household sync (simulated)

struct SharedSyncCard: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    @Bindable var model = model
    let plan = model.plan
    let sharing = plan.sharing
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader(
        "Household sync", subtitle: "Each person signs in with their own Apple Account.",
        icon: "arrow.triangle.2.circlepath.icloud.fill", tone: .sea
      ) { SimBadge() }
      SharedToggle(
        sharing.on ? "Sync is on" : "Sync is paused",
        subtitle: sharing.on ? "Shared changes would reach every device in the household." : "Changes stay on this device.",
        isOn: $model.plan.sharing.on, tone: .sea
      )
      .accessibilityIdentifier("shared.sync.toggle")
      VStack(spacing: 8) {
        ForEach(plan.members) { member in
          let seat = sharing.seats[member.id]
          HStack(spacing: Space.s) {
            Avatar(member, size: 28)
            VStack(alignment: .leading, spacing: 0) {
              Text(member.name).font(.subheadline.weight(.semibold)).foregroundStyle(Palette.ink)
              Text(seat?.account ?? "No account yet").font(.caption).foregroundStyle(Palette.ink2)
                .lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 4)
            if member.id == Member.owner {
              Chip("This device", icon: "laptopcomputer.and.iphone", tone: .neutral)
            } else if seat?.joined == true {
              Chip("Joined", icon: "checkmark", tone: .kelp)
            } else {
              Chip("Invite pending", icon: "envelope", tone: .sun, style: .dashed)
            }
          }
          .accessibilityElement(children: .combine)
        }
      }
      .well()
      if let proposal = sharing.proposal {
        Callout(
          "A new due date was requested", message: proposal.text, tone: .sea,
          icon: "calendar.badge.exclamationmark"
        ) {
          FlowRow(spacing: 8) {
            Button("Accept") {
              model.act(
                "Due date moved to \(proposal.date.monthDay)", "Cash flow now expects it then.", tone: .sea,
                icon: "calendar.circle.fill"
              ) { $0.answer(proposal, accept: true) }
            }
            .buttonStyle(.puffin(.primary, compact: true)).accessibilityIdentifier("shared.proposal.accept")
            Button("Decline") {
              model.act("Due date kept", tone: .neutral, icon: "calendar.circle.fill") {
                $0.answer(proposal, accept: false)
              }
            }
            .buttonStyle(.puffin(.secondary, compact: true)).accessibilityIdentifier("shared.proposal.decline")
          }
          .padding(.top, 2)
        }
      }
      Button("Simulate a change from another device", systemImage: "iphone.radiowaves.left.and.right") {
        model.checkpoint()
        let event = model.plan.syncHousehold()
        model.say(
          "Household sync (simulated)", event.text, tone: .sea,
          icon: "arrow.triangle.2.circlepath.icloud.fill", undo: true)
      }
      .buttonStyle(.puffin(.secondary, compact: true, wide: true, tone: .sea)).disabled(!sharing.on)
      .accessibilityIdentifier("shared.sync.simulate")
      if !sharing.log.isEmpty {
        VStack(alignment: .leading, spacing: 8) {
          Overline("Sync log")
          ForEach(sharing.log.prefix(5)) { event in
            HStack(alignment: .top, spacing: Space.s) {
              Image(systemName: event.member == Member.owner ? "laptopcomputer" : "iphone")
                .font(.caption.weight(.semibold)).foregroundStyle(Tone.sea.ink).frame(width: 16)
                .accessibilityHidden(true)
              VStack(alignment: .leading, spacing: 1) {
                Text(event.text).font(Typo.small).foregroundStyle(Palette.ink)
                  .fixedSize(horizontal: false, vertical: true)
                Text(event.device).font(.caption).foregroundStyle(Palette.ink3)
              }
            }
            .accessibilityElement(children: .combine)
          }
        }
      }
      Text("Nothing here contacts iCloud. Each step plays a sample change from another member’s device.")
        .font(Typo.small).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
    }
    .card()
    .accessibilityIdentifier("shared.sync")
  }
}

// A ledger line whose amount never shrinks to make room for a long label.
struct SharedLine: View {
  let label: String
  let cents: Int
  var strong = false
  var tone: Tone?
  init(_ label: String, _ cents: Int, strong: Bool = false, tone: Tone? = nil) {
    self.label = label
    self.cents = cents
    self.strong = strong
    self.tone = tone
  }
  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: Space.m) {
      Text(label).font(strong ? .body.weight(.semibold) : .body)
        .foregroundStyle(strong ? Palette.ink : Palette.ink2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
      Money(cents, size: .body, tone: tone, weight: strong ? .bold : .medium).fixedSize()
    }
    .accessibilityElement(children: .combine)
  }
}
