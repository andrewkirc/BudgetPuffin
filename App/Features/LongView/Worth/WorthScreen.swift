import SwiftUI

// Everything the household owns and owes, for everyone or one member.
struct NetWorthScreen: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    let s = model.statement
    Page(.dusk) {
      PageHeader(eyebrow: "The long view", title: "Net worth", narrative: narrative(s)) {
        OwnerPicker()
      }
      Board {
        WaterlineCard().boardFull
        PropertyCard()
        ReachCard()
        HeadingCard()
        AccountsCard().boardFull
      }
    }
    .accessibilityIdentifier("screen.worth")
  }
  private func narrative(_ s: Statement) -> [Narrative.Part] {
    let who = model.worthSubject
    return [
      .t("\(who) \(worthVerb(who, "own", "owns")) "), .f(s.assets.dollars, .dusk),
      .t(" and \(worthVerb(who, "owe", "owes")) "), .f(s.liabilities.dollars, .plum),
      .t(". Net worth is "), .f(s.worth.dollars, s.worth < 0 ? .coral : .dusk), .t("."),
    ]
  }
}

// MARK: The waterline and the headline figures

private struct WaterlineCard: View {
  @Environment(AppModel.self) private var model
  @Environment(\.deck) private var deck
  @Environment(\.pageWidth) private var width
  var body: some View {
    let s = model.statement
    let wide = width >= 760
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader(
        "Above and below the waterline",
        subtitle: "What you own floats, stacked by kind. What you owe hangs below. The bracket is what stays above water.",
        icon: "water.waves", tone: .dusk)
      if wide {
        HStack(alignment: .top, spacing: Space.xl) {
          picture(s)
          Figures(statement: s).frame(width: min(380, width * 0.36))
        }
      } else {
        picture(s)
        Hairline()
        Figures(statement: s)
      }
    }
    .card()
  }
  private func picture(_ s: Statement) -> some View {
    Group {
      if s.assets == 0 && s.liabilities == 0 {
        EmptyState(
          "Nothing above or below the line yet",
          message: "Add an account or a debt for this person to see the waterline.", mood: .sleepy)
      } else {
        WorthWaterline(statement: s, barHeight: deck == .phone ? 250 : 330)
      }
    }
    .frame(maxWidth: .infinity)
    .id(model.owner ?? -1)
  }
}

private struct Figures: View {
  let statement: Statement
  var body: some View {
    let s = statement
    VStack(alignment: .leading, spacing: Space.m) {
      StatTile(
        "Net worth", cents: s.worth, caption: "After posted card balances",
        tone: s.worth < 0 ? .coral : .dusk, size: .hero
      )
      .accessibilityIdentifier("worth.networth")
      HStack(alignment: .top, spacing: Space.m) {
        StatTile("Assets", cents: s.assets, caption: "Includes property", size: .title)
          .accessibilityIdentifier("worth.assets")
        StatTile("Liabilities", cents: s.liabilities, caption: "Includes the home loan", size: .title)
          .accessibilityIdentifier("worth.liabilities")
      }
      VStack(alignment: .leading, spacing: 8) {
        LedgerLine("Invested across brokerage and retirement", s.invested, strong: true)
        LedgerLine("Home equity", s.property - s.mortgage, tone: s.property < s.mortgage ? .coral : .kelp)
        LedgerLine("Loans and other debt", s.loans)
        LedgerLine("Posted cards", s.cards)
      }
      .well()
      Label {
        Text(note(s)).fixedSize(horizontal: false, vertical: true)
      } icon: {
        Image(systemName: "info.circle")
      }
      .font(Typo.small).foregroundStyle(Palette.ink2)
    }
  }
  private func note(_ s: Statement) -> String {
    let pending =
      s.pending > 0
      ? "\(s.pending.usd) in pending holds is left out until it posts."
      : "Pending holds are left out until they post."
    return pending
      + " Card debt belongs to the cardholder. Household tabs and event IOUs are left out."
  }
}

// MARK: Within reach

private struct ReachCard: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    let s = model.statement
    let sum = { (kinds: [AssetKind]) in
      s.accounts.filter { kinds.contains($0.kind) }.reduce(0) { $0 + $1.value }
    }
    let ready = s.available
    let aside = s.cash - s.available
    let market = sum([.market])
    let retirement = sum([.retirement])
    let fixed = sum([.vehicle, .other]) + s.property
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader(
        "Within reach", subtitle: "From money you can use today to value you cannot spend.",
        icon: "hand.raised.fill", tone: .sea
      ) {
        LinkButton("Safety net", tone: .sea) { model.go(.safety) }
      }
      VStack(alignment: .leading, spacing: 2) {
        Overline("Ready cash", tone: .sea)
        Money(ready, size: .large, tone: ready < 0 ? .coral : nil)
        Text("Before the safety net's reserve for card balances").font(Typo.small)
          .foregroundStyle(Palette.ink2)
      }
      .accessibilityElement(children: .combine)
      .accessibilityIdentifier("worth.ready")
      MeterBar(
        parts: [
          .init("Ready", max(0, ready), .sea),
          .init("Set aside", aside, .sun),
          .init("Invested", market, .dusk),
          .init("Retirement", retirement, .plum),
          .init("Home and vehicles", fixed, .kelp, faint: true),
        ], height: 12)
      Text("Only ready cash counts toward the safety net. Set-asides stay in net worth.")
        .font(Typo.small).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
    }
    .card()
  }
}

// MARK: Where it is heading

private struct HeadingCard: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    let s = model.statement
    let debts = model.worthDebts
    let results = debts.map { $0.payoff($0.payment + $0.extra) }
    let clear = results.allSatisfy { $0 != nil } ? results.compactMap { $0?.months }.max() ?? 0 : nil
    VStack(alignment: .leading, spacing: Space.s) {
      CardHeader("Where it is heading", icon: "binoculars.fill", tone: .plum)
      row(
        .goals, "Goals",
        s.goals.isEmpty ? "No goals yet" : "\(model.worthGoalPace.usd) a month for \(model.finances.goalMonths) months")
      Hairline()
      row(
        .debt, "Debt",
        debts.isEmpty
          ? "Nothing to pay off"
          : clear.map { "\(model.worthDebtTotal.usd) clears in \(worthDuration($0))" }
            ?? "A balance never clears at its payment")
      Hairline()
      row(.retire, "Retirement", "Two futures, side by side")
    }
    .card()
  }
  private func row(_ place: Place, _ title: String, _ detail: String) -> some View {
    Button {
      model.go(place)
    } label: {
      HStack(spacing: Space.m) {
        IconTile(place.icon, tone: .plum, size: 34)
        VStack(alignment: .leading, spacing: 1) {
          Text(title).font(.system(.body, design: .rounded).weight(.semibold))
            .foregroundStyle(Palette.ink)
          Text(detail).font(Typo.small).foregroundStyle(Palette.ink2)
            .fixedSize(horizontal: false, vertical: true)
        }
        Spacer(minLength: 4)
        Image(systemName: "chevron.right").font(.caption.weight(.bold))
          .foregroundStyle(Palette.ink3)
      }
      .frame(minHeight: 44).contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .combine)
    .accessibilityHint("Opens \(place.title)")
    .accessibilityIdentifier("worth.next.\(place.rawValue)")
  }
}

// MARK: Property

private struct PropertyCard: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    let s = model.statement
    let equity = s.property - s.mortgage
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader("Home", subtitle: ownership, icon: "house.fill", tone: .kelp) {
        LinkButton("Mortgage", tone: .dusk) { model.go(.home) }
          .accessibilityIdentifier("worth.home")
      }
      if s.property == 0 && s.mortgage == 0 {
        Text("No share of the home in this view.").font(Typo.note).foregroundStyle(Palette.ink2)
      } else {
        LedgerLine("Property value", s.property)
        LedgerLine("Mortgage outstanding", -s.mortgage, tone: .coral)
        Hairline()
        LedgerLine("Equity", equity, strong: true, tone: equity < 0 ? .coral : .kelp)
        LedgerLine(
          "Monthly payment",
          text: model.finances.part(
            model.finances.home.payment
              + (model.finances.home.loan.amount > 0 ? model.finances.home.loan.extra : 0),
            model.owner
          ).usd)
        LedgerLine("Paid off in", text: worthDuration(model.finances.home.schedule.count))
        MeterBar(parts: [
          .init("Equity", max(0, equity), .kelp),
          .init("Owed", s.mortgage, .plum, faint: true),
        ], height: 10, legend: false)
        Text(
          equity < 0
            ? "The loan is larger than the value, by \((-equity).usd)."
            : s.property > 0
              ? "\(Int((Double(equity) * 100 / Double(s.property)).rounded()))% of the value is equity. The rest is still owed."
              : "No property value is set."
        )
        .font(Typo.small).foregroundStyle(Palette.ink2)
      }
      Button("Review mortgage and ownership") { model.go(.home) }
        .buttonStyle(.puffin(.secondary, compact: true, wide: true))
        .accessibilityIdentifier("worth.reviewHome")
    }
    .card()
  }
  private var ownership: String {
    let f = model.finances
    guard let owner = model.owner else {
      return f.coOwner == nil ? "Owned by \(model.plan.name(of: Member.owner))" : "Shared by ownership"
    }
    if owner == Member.owner {
      return "\(worthPossessive(model.plan.name(of: owner))) \(f.coOwner == nil ? 100 : f.ownership)% share"
    }
    if owner == f.coOwner { return "\(worthPossessive(model.plan.name(of: owner))) \(100 - f.ownership)% share" }
    return "\(model.plan.name(of: owner)) is not a co-owner"
  }
}

// MARK: Accounts

private struct AccountsCard: View {
  @Environment(AppModel.self) private var model
  @Environment(\.pageWidth) private var width
  var body: some View {
    let s = model.statement
    let kinds = AssetKind.allCases.filter { kind in
      s.accounts.contains { $0.kind == kind } || (kind == .cash && model.worthIncludesPrimary)
    }
    VStack(alignment: .leading, spacing: Space.l) {
      CardHeader(
        "Accounts",
        subtitle: "\(s.accounts.count + (model.worthIncludesPrimary ? 1 : 0)) balances, grouped by kind. Tap one to edit it.",
        icon: "tray.full.fill", tone: .dusk
      ) {
        Button {
          model.present(.account(Account(name: "", owner: model.owner ?? 0, kind: .cash)))
        } label: {
          Label("Add account", systemImage: "plus")
        }
        .buttonStyle(.puffin(.primary, compact: true))
        .accessibilityIdentifier("worth.addAccount")
      }
      if kinds.isEmpty {
        EmptyState(
          "No accounts yet", message: "Add savings, investments or a vehicle to see them here.",
          mood: .curious)
      } else {
        Board(spacing: Space.l, minColumn: 300, maxColumns: 3) {
          ForEach(kinds, id: \.self) { kind in KindGroup(kind: kind) }
        }
      }
    }
    .card()
  }
}

private struct KindGroup: View {
  let kind: AssetKind
  @Environment(AppModel.self) private var model
  var body: some View {
    let s = model.statement
    let rows = s.accounts.filter { $0.kind == kind }
    let checking = kind == .cash && model.worthIncludesPrimary
    let total = rows.reduce(checking ? s.checking : 0) { $0 + $1.value }
    VStack(alignment: .leading, spacing: Space.s) {
      HStack(spacing: Space.s) {
        IconTile(kind.worthIcon, tone: kind.worthTone, size: 30)
        Text(kind.rawValue).font(Typo.cardTitle).foregroundStyle(Palette.ink)
        Spacer(minLength: Space.s)
        Money(total, size: .title, weight: .bold)
      }
      .accessibilityElement(children: .combine)
      .accessibilityAddTraits(.isHeader)
      .accessibilityIdentifier("worth.kind.\(kind.rawValue)")
      VStack(spacing: 0) {
        if checking {
          AccountRow(
            name: "Opening checking", owner: Member.owner, value: s.checking,
            detail: "Edit in Budget and dates", chips: [], tone: .sea
          ) { model.present(.budget) }
          .accessibilityIdentifier("worth.checking")
        }
        ForEach(rows) { account in
          if checking || account.id != rows.first?.id { Hairline().padding(.leading, 2) }
          AccountRow(
            name: account.name, owner: account.owner, value: account.value,
            detail: nil, chips: chips(account), tone: kind.worthTone
          ) { model.present(.account(account)) }
          .accessibilityIdentifier("worth.account.\(account.owner).\(account.name)")
        }
      }
      .padding(.horizontal, Space.m).padding(.vertical, 2)
      .background(
        RoundedRectangle(cornerRadius: Radius.inner + 2, style: .continuous).fill(Palette.well))
    }
  }
  private func chips(_ a: Account) -> [(String, String, Tone)] {
    var list = [(String, String, Tone)]()
    if !a.holdings.isEmpty {
      list.append((a.holdings.map(\.symbol).joined(separator: " · "), "chart.bar.fill", .dusk))
    }
    if a.target > 0 {
      list.append(
        a.gap == 0
          ? ("Goal funded", "checkmark.seal.fill", .kelp)
          : ("Goal \(a.target.compact)", "target", .kelp))
    }
    if a.locked > 0 { list.append(("\(a.locked.compact) set aside", "lock.fill", .sun)) }
    return list
  }
}

private struct AccountRow: View {
  let name: String
  let owner: Int
  let value: Int
  let detail: String?
  let chips: [(String, String, Tone)]
  let tone: Tone
  let action: () -> Void
  @Environment(\.deck) private var deck
  var body: some View {
    Button(action: action) {
      HStack(alignment: .center, spacing: Space.s) {
        VStack(alignment: .leading, spacing: 4) {
          Text(name.isEmpty ? "Untitled" : name)
            .font(.system(.body, design: .rounded).weight(.semibold)).foregroundStyle(Palette.ink)
            .lineLimit(2).multilineTextAlignment(.leading)
          FlowRow(spacing: 6, lineSpacing: 4) {
            WorthOwnerTag(owner: owner)
            if let detail {
              Text(detail).font(Typo.small).foregroundStyle(Palette.ink2)
            }
            ForEach(chips, id: \.0) { chip in Chip(chip.0, icon: chip.1, tone: chip.2) }
          }
        }
        Spacer(minLength: Space.s)
        Money(value, size: .body, weight: .semibold)
        Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(Palette.ink3)
          .accessibilityHidden(true)
      }
      .padding(.vertical, deck == .desk ? 9 : 11)
      .frame(minHeight: deck == .desk ? 40 : 52)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .combine)
    .accessibilityHint("Edit")
  }
}
