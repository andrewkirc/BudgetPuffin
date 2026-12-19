import SwiftUI

// MARK: Card balances

struct ActivityBalancesCard: View {
  var showTotals = true
  @Environment(AppModel.self) private var model
  var body: some View {
    let plan = model.plan
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader(
        "Card balances", subtitle: "Posted, pending, and the total with holds", icon: "creditcard.and.123",
        tone: .plum)
      if showTotals {
        VStack(alignment: .leading, spacing: 8) {
          LedgerLine("Your share, including pending", plan.spent, strong: true)
            .accessibilityIdentifier("activity.spent")
          if !plan.isSolo {
            LedgerLine("Others' share of new charges", plan.split, tone: .sea)
              .accessibilityIdentifier("activity.split")
          }
          LedgerLine("Held in pending charges", plan.pendingTotal, tone: .sun)
        }
        .well()
      }
      VStack(spacing: 0) {
        ForEach(Array(Card.allCases.enumerated()), id: \.element) { index, card in
          if index > 0 { Hairline().padding(.vertical, 10) }
          ActivityBalanceRow(card: card)
        }
        Hairline().padding(.vertical, 10)
        ActivityCheckingRow()
      }
      Text("Balances are sample data and the bank is simulated. A missing feed does not mean zero spending, so the last balance stays until the next update.")
        .font(Typo.small).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
      FlowRow(spacing: 8, lineSpacing: 8) {
        if plan.feed.linked {
          Button("Review accounts", systemImage: "list.bullet.rectangle") { model.present(.connect) }
            .buttonStyle(.puffin(.secondary, compact: true)).accessibilityIdentifier("activity.accounts")
          Button("Disconnect", systemImage: "minus.circle") {
            model.act(
              "Accounts disconnected", "Charges stay. Add new ones by hand, or connect again any time.",
              tone: .neutral, icon: "link.circle.fill"
            ) { $0.setLinked(false) }
          }
          .buttonStyle(.puffin(.quiet, compact: true)).accessibilityIdentifier("activity.disconnect")
        } else {
          Button("Connect accounts", systemImage: "link") { model.present(.connect) }
            .buttonStyle(.puffin(.primary, compact: true))
        }
      }
    }
    .card()
    .accessibilityIdentifier("activity.balances")
  }
}

private struct ActivityBalanceRow: View {
  let card: Card
  @Environment(AppModel.self) private var model
  @Environment(\.deck) private var deck
  var body: some View {
    let plan = model.plan
    let connection = plan.connection(for: card)
    let state = ActivityLinkState(connection, linked: plan.feed.linked)
    let posted = plan.posted(card)
    let pending = plan.pending(card)
    let supports = plan.supportsPending(card)
    HStack(alignment: .top, spacing: Space.m) {
      IconTile("creditcard.fill", tone: Palette.tone(for: card), size: deck == .desk ? 32 : 38)
      VStack(alignment: .leading, spacing: 4) {
        Text(card.rawValue).font(.system(.body, design: .rounded).weight(.semibold))
          .foregroundStyle(Palette.ink).fixedSize(horizontal: false, vertical: true)
        ActivityStatusLine(state: state)
        if supports {
          (Text("Posted \(posted.usd) · ")
            + Text("Pending \(pending.usd)").foregroundStyle(pending > 0 ? Tone.sun.ink : Palette.ink2))
            .font(Typo.small).foregroundStyle(Palette.ink2).monospacedDigit()
            .fixedSize(horizontal: false, vertical: true)
        } else {
          Text("Posted \(posted.usd)").font(Typo.small).foregroundStyle(Palette.ink2).monospacedDigit()
          Chip("Pending unavailable", icon: "eye.slash", tone: .neutral, style: .outline)
        }
        if state.needsReconnect {
          Button("Reconnect", systemImage: "bolt.horizontal.fill") {
            guard let id = connection?.id else { return }
            model.act(
              "\(card.rawValue) reconnected", "Read-only access was renewed in the simulation. No password was entered.",
              tone: .kelp, icon: "bolt.horizontal.circle.fill"
            ) { $0.reconnect(id) }
          }
          .buttonStyle(.puffin(.primary, compact: true, tone: .coral)).padding(.top, 2)
          .accessibilityIdentifier("activity.reconnect.\(connection?.id ?? "")")
        }
      }
      Spacer(minLength: 4)
      VStack(alignment: .trailing, spacing: 2) {
        Money(posted + pending, size: .body, weight: .bold)
        Text(pending > 0 ? "with holds" : "total").font(.caption).foregroundStyle(Palette.ink3)
      }
      .fixedSize().layoutPriority(1)
    }
    .accessibilityElement(children: .contain)
    .accessibilityLabel(
      "\(card.rawValue). Posted \(posted.usd). \(supports ? "Pending \(pending.usd)" : "Pending unavailable"). Total \((posted + pending).usd). \(state.text)"
    )
    .accessibilityIdentifier("activity.balance.\(card.id.rawValue)")
  }
}

private struct ActivityCheckingRow: View {
  @Environment(AppModel.self) private var model
  @Environment(\.deck) private var deck
  var body: some View {
    let plan = model.plan
    let connection = plan.activityCheckingConnection
    let state = ActivityLinkState(connection, linked: plan.feed.linked)
    HStack(alignment: .top, spacing: Space.m) {
      IconTile("building.columns.fill", tone: .sea, size: deck == .desk ? 32 : 38)
      VStack(alignment: .leading, spacing: 4) {
        Text("Checking").font(.system(.body, design: .rounded).weight(.semibold)).foregroundStyle(Palette.ink)
        ActivityStatusLine(state: state)
        Text("The forecast on Cash flow starts here.").font(Typo.small).foregroundStyle(Palette.ink2)
          .fixedSize(horizontal: false, vertical: true)
        if state.needsReconnect, let id = connection?.id {
          Button("Reconnect", systemImage: "bolt.horizontal.fill") {
            model.act("Checking reconnected", "Read-only access was renewed in the simulation.", tone: .kelp) {
              $0.reconnect(id)
            }
          }
          .buttonStyle(.puffin(.primary, compact: true, tone: .coral))
        }
      }
      Spacer(minLength: 4)
      VStack(alignment: .trailing, spacing: 2) {
        Money(plan.checking, size: .body, tone: .sea, weight: .bold)
        Text("bank balance").font(.caption).foregroundStyle(Palette.ink3)
      }
      .fixedSize().layoutPriority(1)
    }
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("activity.balance.checking")
  }
}

// MARK: Feed log

struct ActivityLogCard: View {
  let wide: Bool
  @Environment(AppModel.self) private var model
  @State private var all = false
  var body: some View {
    let log = model.plan.feed.log
    let limit = 6
    let shown = all ? log : Array(log.prefix(limit))
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader(
        "What the feed did", subtitle: log.isEmpty ? "Each step, explained" : "Newest first · \(log.count) events",
        icon: "text.book.closed.fill", tone: .dusk
      ) { SimBadge() }
      if log.isEmpty {
        HStack(alignment: .top, spacing: Space.m) {
          Puffin(mood: .sleepy, size: 44)
          Text(
            model.plan.feed.linked
              ? "Nothing has arrived yet. Each simulated update lands here with what it did to your two answers."
              : "The feed is off. Charges you add by hand appear in New activity."
          )
          .font(Typo.note).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
        }
        .well()
      }
      VStack(alignment: .leading, spacing: 0) {
        ForEach(Array(shown.enumerated()), id: \.element.id) { index, note in
          if index > 0 { Hairline().padding(.leading, 42).padding(.vertical, 9) }
          ActivityNoteRow(note: note, wide: wide)
        }
      }
      if log.count > limit {
        Button(all ? "Show fewer" : "Show all \(log.count) events") { withAnimation(.snappy) { all.toggle() } }
          .buttonStyle(.puffin(.quiet, compact: true)).accessibilityIdentifier("activity.logAll")
      }
    }
    .card()
    .animation(.snappy, value: log.map(\.id))
    .accessibilityIdentifier("activity.log")
  }
}

private struct ActivityNoteRow: View {
  let note: FeedNote
  let wide: Bool
  @Environment(AppModel.self) private var model
  var body: some View {
    let kind = note.kind
    let target = note.charge.flatMap { id in model.plan.charges.first { $0.id == id } }
    let row = HStack(alignment: .top, spacing: Space.s + 2) {
      IconTile(kind.activityIcon, tone: kind.activityTone, size: 32)
      VStack(alignment: .leading, spacing: 3) {
        Text(kind.activityLabel.uppercased())
          .font(.system(.caption2, design: .rounded).weight(.heavy)).tracking(0.8)
          .foregroundStyle(kind == .duplicate || kind == .skipped ? Palette.ink3 : kind.activityTone.ink)
        Text(note.title).font(.system(.subheadline, design: .rounded).weight(.semibold))
          .foregroundStyle(kind == .duplicate ? Palette.ink2 : Palette.ink)
          .fixedSize(horizontal: false, vertical: true)
        Text(note.detail).font(Typo.small).foregroundStyle(Palette.ink2)
          .fixedSize(horizontal: false, vertical: true)
        if kind == .duplicate {
          Chip("Not counted again", icon: "equal", tone: .neutral, style: .dashed).padding(.top, 2)
        }
      }
      Spacer(minLength: 0)
      if target != nil {
        Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Palette.ink3)
          .padding(.top, 8).accessibilityHidden(true)
      }
    }
    .contentShape(Rectangle())
    if let target {
      Button {
        if wide {
          withAnimation(.snappy) { model.selectedCharge = target.id }
        } else {
          model.present(.charge(target))
        }
      } label: {
        row
      }
      .buttonStyle(.plain)
      .accessibilityElement(children: .combine)
      .accessibilityHint(wide ? "Shows the charge" : "Opens the charge")
    } else {
      row.accessibilityElement(children: .combine)
    }
  }
}

// MARK: Released holds

struct ActivityReleasedCard: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    let released = model.plan.feed.released
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader(
        "Released holds", subtitle: "Dropped before posting. Nothing stays counted.",
        icon: "arrow.uturn.left.circle.fill", tone: .sea)
      ForEach(released) { hold in
        HStack(spacing: Space.m) {
          IconTile("hourglass.bottomhalf.filled", tone: .neutral, size: 32)
          VStack(alignment: .leading, spacing: 2) {
            Text(hold.name).font(.system(.subheadline, design: .rounded).weight(.semibold))
              .foregroundStyle(Palette.ink2)
            Text(hold.card.rawValue).font(Typo.small).foregroundStyle(Palette.ink3)
          }
          Spacer(minLength: 4)
          VStack(alignment: .trailing, spacing: 3) {
            Text(hold.amount.usd).font(Typo.round(.body, .medium)).monospacedDigit().strikethrough()
              .foregroundStyle(Palette.ink3)
            Chip("Not counted", icon: "checkmark", tone: .sea)
          }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(hold.name), \(hold.amount.usd) hold released, not counted")
      }
    }
    .card()
    .accessibilityIdentifier("activity.released")
  }
}

// MARK: Detail

struct ActivityDetailPanel: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    if let charge = model.activitySelection {
      ActivityDetail(charge: charge)
        .id(charge.id)
        .transition(.opacity.combined(with: .scale(scale: 0.98)))
    } else {
      ActivityCountingCard()
    }
  }
}

// Shown beside an empty list: the three promises the feed keeps.
private struct ActivityCountingCard: View {
  var body: some View {
    VStack(alignment: .leading, spacing: Space.m) {
      HStack(alignment: .center, spacing: Space.m) {
        Puffin(mood: .curious, size: 56)
        VStack(alignment: .leading, spacing: 3) {
          Overline("How counting works", tone: .plum)
          Text("Every purchase counts once").font(Typo.serif(.title3, .bold)).foregroundStyle(Palette.ink)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      promise("hourglass", .sun, "Holds count right away", "A pending charge counts at its hold amount. When it posts, the final amount replaces it and the split carries over.")
      promise("equal.circle.fill", .neutral, "Repeats are ignored", "The bank often sends the same charge twice. Each one has an ID, so a repeat is never counted again.")
      promise("questionmark.circle.fill", .sun, "You decide the unsure ones", "If a charge might be a planned expense, both stay counted until you choose. Spending money is never overstated.")
      Text("Select a charge once it arrives to see who pays what.").font(Typo.small).foregroundStyle(Palette.ink3)
    }
    .card(.outline)
    .accessibilityIdentifier("activity.detail")
  }
  private func promise(_ icon: String, _ tone: Tone, _ title: String, _ text: String) -> some View {
    HStack(alignment: .top, spacing: Space.m) {
      IconTile(icon, tone: tone, size: 30)
      VStack(alignment: .leading, spacing: 2) {
        Text(title).font(.system(.subheadline, design: .rounded).weight(.semibold)).foregroundStyle(Palette.ink)
        Text(text).font(Typo.small).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
      }
    }
    .accessibilityElement(children: .combine)
  }
}

private struct ActivityDetail: View {
  let charge: Charge
  @Environment(AppModel.self) private var model
  var body: some View {
    let plan = model.plan
    let tone = Palette.tone(for: charge.card)
    let refund = charge.amount < 0
    VStack(alignment: .leading, spacing: Space.m) {
      HStack(alignment: .top, spacing: Space.m) {
        IconTile(
          refund ? "arrow.uturn.backward" : charge.pending ? "hourglass" : "creditcard.fill",
          tone: refund ? .kelp : tone, size: 44)
        VStack(alignment: .leading, spacing: 2) {
          Overline(status, tone: charge.pending ? .sun : refund ? .kelp : .plum)
          Text(charge.name.isEmpty ? "Untitled charge" : charge.name).font(Typo.serif(.title3, .bold))
            .foregroundStyle(Palette.ink).fixedSize(horizontal: false, vertical: true)
          Text(charge.card.rawValue).font(Typo.small).foregroundStyle(Palette.ink2)
        }
        Spacer(minLength: 0)
      }
      Money(charge.amount, size: .large, tone: refund ? .kelp : nil)
        .accessibilityIdentifier("activity.detail.amount")
      ActivityTimeline(charge: charge)
      if !plan.isSolo {
        VStack(alignment: .leading, spacing: 8) {
          HStack {
            Overline("Who pays what")
            Spacer()
            Text(charge.defaultSplit.title(plan.members)).font(Typo.small).foregroundStyle(Palette.ink2)
          }
          SplitBar(amounts: charge.allocations, members: plan.members, height: 10)
          Text("Exact to the cent · adds up to \(charge.amount.usd)").font(.caption).foregroundStyle(Palette.ink3)
        }
        .well()
      }
      VStack(alignment: .leading, spacing: 7) {
        LedgerLine("Source", text: charge.source.rawValue)
        LedgerLine("Date", text: charge.date.monthDay)
        LedgerLine("Planned expense", text: planText(plan), tone: charge.match == nil ? nil : .kelp)
        LedgerLine("Receipt", text: charge.items.isEmpty ? "Not itemized" : "\(charge.items.count) items")
        if let original = charge.refundOf.flatMap({ id in plan.charges.first { $0.id == id } }) {
          LedgerLine("Reverses", text: original.name, tone: .kelp)
        }
      }
      FlowRow(spacing: 8, lineSpacing: 8) {
        Button("Edit", systemImage: "square.and.pencil") { model.present(.charge(charge)) }
          .buttonStyle(.puffin(.primary, compact: true)).accessibilityIdentifier("activity.edit")
        if charge.fixedWeights == nil && charge.amount > 0 {
          Button(charge.items.isEmpty ? "Itemize receipt" : "Receipt items", systemImage: "doc.text.viewfinder") {
            model.present(.receipt(charge.id))
          }
          .buttonStyle(.puffin(.secondary, compact: true)).accessibilityIdentifier("activity.itemize")
        }
        if charge.pending {
          Button("Release hold", systemImage: "arrow.uturn.left") { model.releaseHold(charge.id) }
            .buttonStyle(.puffin(.secondary, compact: true, tone: .sun))
            .accessibilityIdentifier("activity.release")
        }
        Button("Remove", systemImage: "trash") { model.remove(charge: charge.id) }
          .buttonStyle(.puffin(.danger, compact: true)).accessibilityIdentifier("activity.remove")
      }
    }
    .card()
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("activity.detail")
  }
  private var status: String {
    if charge.amount < 0 { return "Refund" }
    if charge.pending { return "Pending hold" }
    return charge.held == nil ? "Posted" : "Posted from a hold"
  }
  private func planText(_ plan: Plan) -> String {
    guard let key = charge.match else { return "Unplanned" }
    guard let b = plan.activityBooking(for: key) else { return "Matched" }
    return "\(b.name) · \(b.date.monthDay)"
  }
}

// Hold to posted, or a refund back to its purchase, as a small two-stop track.
private struct ActivityTimeline: View {
  let charge: Charge
  @Environment(AppModel.self) private var model
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .top, spacing: 0) {
        stops
      }
      Text(caption).font(Typo.small).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
    }
    .well()
    .accessibilityElement(children: .combine)
  }
  @ViewBuilder private var stops: some View {
    if let original = charge.refundOf.flatMap({ id in model.plan.charges.first { $0.id == id } }) {
      stop("Purchase", original.amount.usd, "creditcard.fill", .plum, done: true)
      track(done: true)
      stop("Refund", charge.amount.usd, "arrow.uturn.backward", .kelp, done: true)
    } else if charge.pending {
      stop("Hold", charge.amount.usd, "hourglass", .sun, done: true)
      track(done: false)
      stop("Posts", "Waiting", "checkmark", .neutral, done: false)
    } else if let held = charge.held {
      stop("Hold", held.usd, "hourglass", .sun, done: true)
      track(done: true)
      stop("Posted", charge.amount.usd, "checkmark", .kelp, done: true)
    } else {
      stop(charge.source == .manual ? "Entered" : "Arrived", charge.date.monthDay, "tray.and.arrow.down.fill", .plum, done: true)
      track(done: true)
      stop("Posted", charge.amount.usd, "checkmark", .kelp, done: true)
    }
  }
  private var caption: String {
    if charge.refundOf != nil { return "The refund follows the purchase's split, so each person gets their part back." }
    if charge.pending {
      return "It counts now at the hold amount, so spending money never runs ahead of the bank. Posting keeps the split."
    }
    if let held = charge.held {
      let delta = charge.amount - held
      if delta == 0 { return "The hold became the final charge. The split carried over." }
      return "The final amount was \(abs(delta).usd) \(delta > 0 ? "more" : "less") than the hold. The split carried over."
    }
    return charge.source == .manual
      ? "Added by hand. A bank copy of the same purchase would be offered for review, not counted twice."
      : "It arrived posted. There was no hold to replace."
  }
  private func stop(_ label: String, _ value: String, _ icon: String, _ tone: Tone, done: Bool) -> some View {
    VStack(spacing: 4) {
      Image(systemName: icon).font(.caption.weight(.bold))
        .foregroundStyle(done ? tone.onFill : Palette.ink3)
        .frame(width: 28, height: 28)
        .background(Circle().fill(done ? tone.fill : Palette.well))
        .overlay(Circle().strokeBorder(done ? .clear : Palette.line, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3])))
      Text(label).font(.caption.weight(.semibold)).foregroundStyle(Palette.ink2)
      Text(value).font(Typo.round(.subheadline, .bold)).monospacedDigit()
        .foregroundStyle(done ? Palette.ink : Palette.ink3).lineLimit(1).minimumScaleFactor(0.8)
    }
    .frame(minWidth: 76)
  }
  private func track(done: Bool) -> some View {
    Capsule()
      .fill(done ? Tone.kelp.fill.opacity(0.6) : Palette.line)
      .frame(height: 3)
      .overlay {
        if !done {
          Capsule().stroke(Tone.sun.fill, style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
        }
      }
      .frame(maxWidth: .infinity).padding(.top, 13).padding(.horizontal, -6)
  }
}
