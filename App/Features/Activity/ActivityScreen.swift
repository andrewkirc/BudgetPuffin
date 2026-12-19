import SwiftUI

// Cards, holds, the simulated bank feed and anything that needs a decision.
// Phone: one column with the review queue and holds near the top.
// iPad: the list beside a detail pane. Mac: balances, list and detail side by side.
struct ActivityScreen: View {
  @Environment(AppModel.self) private var model
  @Environment(\.deck) private var deck
  var body: some View {
    Page(.dawn) {
      PageHeader(eyebrow: "Everyday · cards and the bank feed", title: "Activity", narrative: narrative) {
        if deck == .phone {
          IconButton("plus", label: "Add charge", tone: .beak) { addCharge() }
            .accessibilityIdentifier("activity.add")
        } else {
          Button("Add charge", systemImage: "plus") { addCharge() }
            .buttonStyle(.puffin(.primary, compact: true)).accessibilityIdentifier("activity.add")
        }
      }
      ActivityColumns()
    }
    .accessibilityIdentifier("screen.activity")
  }
  private func addCharge() { model.present(.charge(model.plan.newCharge())) }
  private var narrative: [Narrative.Part] {
    let plan = model.plan
    let posted = plan.activityPostedTotal
    let pending = plan.pendingTotal
    let looks = model.activityAttention.count
    var parts: [Narrative.Part]
    if !plan.feed.linked {
      return [
        .t("Accounts are not connected. "), .f(posted.usd + " posted", .plum),
        .t(" stays as last seen, and charges you add by hand still count."),
      ]
    }
    parts = [.t("Your cards show "), .f(posted.usd + " posted", .plum)]
    parts += pending > 0 ? [.t(" and "), .f(pending.usd + " pending", .sun), .t(". ")] : [.t(" and no pending holds. ")]
    if looks == 0 {
      parts.append(.t("Nothing needs a look."))
    } else {
      parts += [.f(looks == 1 ? "1 item" : "\(looks) items", .coral), .t(looks == 1 ? " needs a look." : " need a look.")]
    }
    return parts
  }
}

// MARK: Layout

private struct ActivityColumns: View {
  @Environment(AppModel.self) private var model
  @Environment(\.deck) private var deck
  @Environment(\.pageWidth) private var width
  var body: some View {
    let wide = deck != .phone && width >= 700
    let gap: CGFloat = 16
    let review = !model.activityAttention.isEmpty
    let released = !model.plan.feed.released.isEmpty
    if !wide {
      VStack(alignment: .leading, spacing: gap) {
        ActivityFeedHero(wide: false)
        if review { ActivityReviewCard() }
        ActivityListCard(wide: false)
        ActivityBalancesCard(showTotals: true)
        ActivityLogCard(wide: false)
        if released { ActivityReleasedCard() }
      }
    } else if deck == .desk && width >= 1080 {
      let usable = width - gap * 2
      VStack(alignment: .leading, spacing: gap) {
        ActivityFeedHero(wide: true)
        HStack(alignment: .top, spacing: gap) {
          VStack(spacing: gap) {
            ActivityBalancesCard(showTotals: false)
            if released { ActivityReleasedCard() }
          }
          .frame(width: usable * 0.31)
          VStack(spacing: gap) {
            if review { ActivityReviewCard() }
            ActivityListCard(wide: true)
          }
          .frame(width: usable * 0.36)
          VStack(spacing: gap) {
            ActivityDetailPanel()
            ActivityLogCard(wide: true)
          }
          .frame(width: usable * 0.33)
        }
      }
    } else {
      let usable = width - gap
      VStack(alignment: .leading, spacing: gap) {
        ActivityFeedHero(wide: true)
        HStack(alignment: .top, spacing: gap) {
          VStack(spacing: gap) {
            if review { ActivityReviewCard() }
            ActivityListCard(wide: true)
            ActivityLogCard(wide: true)
          }
          .frame(width: usable * 0.53)
          VStack(spacing: gap) {
            ActivityDetailPanel()
            ActivityBalancesCard(showTotals: width < 820)
            if released { ActivityReleasedCard() }
          }
          .frame(width: usable * 0.47)
        }
      }
    }
  }
}

// MARK: The feed

private struct ActivityFeedHero: View {
  let wide: Bool
  @Environment(AppModel.self) private var model
  @Environment(\.pageWidth) private var width
  var body: some View {
    let linked = model.plan.feed.linked
    Group {
      if wide && width >= 820 {
        HStack(alignment: .center, spacing: Space.xl) {
          lead(linked).frame(maxWidth: 620, alignment: .leading)
          Spacer(minLength: 0)
          ActivityTotals(vertical: width < 1080).frame(maxWidth: width < 1080 ? 260 : 440)
        }
      } else {
        lead(linked)
      }
    }
    .padding(Space.l + 2)
    .background {
      let shape = RoundedRectangle(cornerRadius: Radius.card + 4, style: .continuous)
      shape.fill(Palette.card)
        .overlay(
          shape.fill(
            LinearGradient(
              colors: [Tone.plum.fill.opacity(0.20), Tone.beak.fill.opacity(0.08), .clear],
              startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .overlay(alignment: .bottomTrailing) {
          Circle().fill(Tone.plum.fill.opacity(0.14)).frame(width: 220, height: 220)
            .offset(x: 60, y: 90).blur(radius: 6)
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(Tone.plum.fill.opacity(0.32)))
        .shadow(color: Palette.shadow.opacity(0.10), radius: 16, y: 8)
    }
    .animation(.snappy, value: model.plan.feed.cursor)
  }
  @ViewBuilder private func lead(_ linked: Bool) -> some View {
    if linked { ActivityFeedControls() } else { ActivityUnlinked() }
  }
}

private struct ActivityFeedControls: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    let feed = model.plan.feed
    let total = BankFeed.script.count
    let done = min(feed.cursor, total)
    let complete = feed.cursor >= total
    VStack(alignment: .leading, spacing: Space.m) {
      HStack(spacing: Space.s) {
        Overline("Bank feed · read-only", tone: .plum)
        SimBadge()
        Spacer(minLength: 0)
      }
      Text(feed.preview).font(Typo.serif(.title3, .semibold)).foregroundStyle(Palette.ink)
        .fixedSize(horizontal: false, vertical: true)
        .contentTransition(.opacity)
        .accessibilityIdentifier("activity.preview")
      VStack(alignment: .leading, spacing: 6) {
        HStack(spacing: 4) {
          ForEach(0..<total, id: \.self) { i in
            Capsule().fill(i < done ? Tone.plum.fill : Palette.ink3.opacity(0.22))
              .frame(height: 6)
          }
        }
        .frame(maxWidth: 320).accessibilityHidden(true)
        Text(complete ? "Sample feed complete · replays change nothing" : "Sample update \(done) of \(total)")
          .font(Typo.small).foregroundStyle(Palette.ink2)
      }
      .accessibilityElement(children: .combine)
      FlowRow(spacing: 8, lineSpacing: 8) {
        Button(complete ? "Replay the feed" : "Simulate bank update", systemImage: "arrow.triangle.2.circlepath") {
          model.syncBank()
        }
        .buttonStyle(.puffin(.primary, compact: true)).accessibilityIdentifier("activity.sync")
        Button("Import Apple Card", systemImage: "doc.badge.plus") { model.present(.appleImport) }
          .buttonStyle(.puffin(.secondary, compact: true)).accessibilityIdentifier("activity.import")
      }
      Text(freshness).font(Typo.small).foregroundStyle(Palette.ink2)
        .fixedSize(horizontal: false, vertical: true)
    }
  }
  private var freshness: String {
    let plan = model.plan
    let live = plan.feed.connections.filter { $0.status == .live }
    let late = plan.needsReconnect.count
    var text = "Checking updated \(plan.activityCheckingConnection?.freshness.lowercased() ?? "just now")."
    text += " \(live.count) accounts live"
    text += late > 0 ? ", \(late) waiting to reconnect." : "."
    return text
  }
}

private struct ActivityUnlinked: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    HStack(alignment: .top, spacing: Space.m) {
      Puffin(mood: .curious, size: 60)
      VStack(alignment: .leading, spacing: Space.s) {
        HStack(spacing: Space.s) {
          Overline("Bank feed · off", tone: .dusk)
          SimBadge()
        }
        Text("Accounts are not connected").font(Typo.serif(.title3, .semibold))
          .foregroundStyle(Palette.ink)
        Text("Charges you add by hand still count. The last balances stay in place, because a missing feed does not mean zero spending.")
          .font(Typo.note).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
        FlowRow(spacing: 8, lineSpacing: 8) {
          Button("Connect accounts", systemImage: "link") { model.present(.connect) }
            .buttonStyle(.puffin(.primary, compact: true)).accessibilityIdentifier("activity.connect")
          Button("Add by hand", systemImage: "square.and.pencil") {
            model.present(.charge(model.plan.newCharge()))
          }
          .buttonStyle(.puffin(.secondary, compact: true))
          Button("Import Apple Card", systemImage: "doc.badge.plus") { model.present(.appleImport) }
            .buttonStyle(.puffin(.secondary, compact: true)).accessibilityIdentifier("activity.import")
        }
        .padding(.top, 2)
      }
    }
  }
}

// The three totals the old workbook kept beside the card table.
struct ActivityTotals: View {
  var vertical = false
  @Environment(AppModel.self) private var model
  var body: some View {
    let plan = model.plan
    let layout = vertical ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(alignment: .top, spacing: 14))
    layout {
      tile("Your share", plan.spent, "including pending", nil, "activity.spent")
      if !plan.isSolo {
        tile("Others' share", plan.split, "of new charges", .sea, "activity.split")
      }
      tile(
        "Held", plan.pendingTotal,
        plan.holds.isEmpty ? "no pending holds" : plan.holds.count == 1 ? "in 1 pending hold" : "in \(plan.holds.count) pending holds",
        .sun, "activity.held")
    }
  }
  private func tile(_ label: String, _ cents: Int, _ caption: String, _ tone: Tone?, _ id: String) -> some View {
    StatTile(label, cents: cents, caption: caption, tone: tone, size: vertical ? .title : .large)
      .accessibilityIdentifier(id)
  }
}

// MARK: Review queue

private struct ActivityReviewCard: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    let items = model.activityAttention
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader(
        "Needs a look", subtitle: items.count == 1 ? "1 decision" : "\(items.count) decisions",
        icon: "questionmark.circle.fill", tone: .sun)
      Text("Uncertain matches wait here. Both stay counted until you decide, so spending money is never overstated.")
        .font(Typo.note).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
      ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
        if index > 0 { Hairline() }
        AttentionRow(item: item)
      }
    }
    .card(.tinted(.sun))
    .accessibilityIdentifier("activity.review")
  }
}

// MARK: New activity

private struct ActivityListCard: View {
  let wide: Bool
  @Environment(AppModel.self) private var model
  var body: some View {
    let plan = model.plan
    let holds = plan.holds
    let posted = plan.charges.filter { !$0.pending }
    let selected = wide ? model.activitySelection?.id : nil
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader(
        "New activity",
        subtitle: plan.charges.isEmpty
          ? "Since the plan opened on \(snapshot.monthDay)"
          : "\(plan.charges.count) since \(snapshot.monthDay) · \(holds.count) pending",
        icon: "creditcard.fill", tone: .plum
      ) {
        LinkButton("Add", icon: "plus", tone: .plum) { model.present(.charge(plan.newCharge())) }
      }
      if plan.charges.isEmpty {
        EmptyState(
          "No new charges yet",
          message: plan.feed.linked
            ? "Simulate a bank update to bring in the sample dinner hold, or add a charge by hand."
            : "Add a charge by hand, or connect the sample accounts.",
          mood: .sleepy, actionTitle: "Add a charge"
        ) { model.present(.charge(plan.newCharge())) }
      }
      if !holds.isEmpty {
        HStack {
          Overline("Pending holds", tone: .sun)
          Spacer()
          Money(plan.pendingTotal, size: .small, tone: .sun, weight: .semibold)
        }
        ForEach(holds) { ticket($0, selected) }
      }
      if !posted.isEmpty {
        if !holds.isEmpty { Overline("Posted").padding(.top, 4) }
        ForEach(posted) { ticket($0, selected) }
      }
      if wide && !plan.charges.isEmpty {
        Text("Select a charge to see who pays what and what happened to it.")
          .font(Typo.small).foregroundStyle(Palette.ink3)
      }
    }
    .card()
    .animation(.snappy, value: plan.charges.map(\.id))
    .accessibilityIdentifier("activity.list")
  }
  private func ticket(_ charge: Charge, _ selected: UUID?) -> some View {
    ChargeTicket(charge: charge, members: model.plan.members, selected: selected == charge.id) {
      if wide {
        withAnimation(.snappy) { model.selectedCharge = charge.id }
      } else {
        model.present(.charge(charge))
      }
    }
    .contextMenu {
      Button("Edit", systemImage: "square.and.pencil") { model.present(.charge(charge)) }
      if charge.fixedWeights == nil && charge.amount > 0 {
        Button(charge.items.isEmpty ? "Itemize receipt" : "Receipt items", systemImage: "doc.text.viewfinder") {
          model.present(.receipt(charge.id))
        }
      }
      if charge.pending {
        Button("Release hold", systemImage: "arrow.uturn.left") { model.releaseHold(charge.id) }
      }
      Divider()
      Button("Remove", systemImage: "trash", role: .destructive) { model.remove(charge: charge.id) }
    }
    .transition(.asymmetric(insertion: .push(from: .top).combined(with: .opacity), removal: .opacity))
  }
}

extension AppModel {
  // The selected charge on wide layouts, falling back to the first hold or the
  // newest charge so the detail pane is never empty when there is something to show.
  var activitySelection: Charge? {
    if let id = selectedCharge, let c = plan.charges.first(where: { $0.id == id }) { return c }
    return plan.activityOrdered.first
  }
}
