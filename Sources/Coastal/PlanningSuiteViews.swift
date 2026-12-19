import Charts
import SwiftUI

// MARK: - Shared Planning Chrome & Helpers

private func planningPersonName(_ id: Int, in plan: Plan) -> String {
  plan.members.first { $0.id == id }?.name ?? "Member"
}

@MainActor
private func planningSelectedMembers(in store: AppStore) -> [Member] {
  let owner = store.selectedOwner
  return store.plan.members.filter { owner == nil || $0.id == owner }
}

@MainActor
private func planningProfileBinding(for id: Int, in store: AppStore) -> Binding<Profile> {
  Binding(
    get: { store.finances.profiles[id] ?? Profile() },
    set: { store.finances.profiles[id] = $0 }
  )
}

private func planningRunwayText(_ months: Double?) -> String {
  guard let months else { return "—" }
  return months >= 1200 ? "100+ yr" : String(format: "%.2f mo", months)
}

private extension AssetKind {
  var iconName: String {
    switch self {
    case .cash: "banknote"
    case .market: "chart.line.uptrend.xyaxis"
    case .retirement: "sun.horizon"
    case .vehicle: "car"
    case .other: "shippingbox"
    }
  }

  var chartColor: Color {
    switch self {
    case .cash: CoastalPalette.fjordTeal
    case .market: CoastalPalette.atlanticBlue
    case .retirement: CoastalPalette.duskIndigo
    case .vehicle: CoastalPalette.beaconAmber
    case .other: CoastalPalette.seaMoss
    }
  }
}

/// Shared Household vs Member view switcher with member avatars.
struct PlanningOwnerBar: View {
  @EnvironmentObject var store: AppStore
  #if os(iOS)
  @Environment(\.horizontalSizeClass) var horizontalSizeClass
  #endif

  let title: String
  var subtitle: String? = nil

  private var isCompact: Bool {
    #if os(iOS)
    horizontalSizeClass == .compact
    #else
    false
    #endif
  }

  var body: some View {
    Group {
      if isCompact {
        VStack(alignment: .leading, spacing: 12) {
          headerText
          ownerPills
        }
      } else {
        HStack(alignment: .center, spacing: 16) {
          headerText
          Spacer(minLength: 12)
          ownerPills
        }
      }
    }
  }

  private var headerText: some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(title)
        .font(.title2.weight(.bold))
        .foregroundStyle(CoastalPalette.ink)
        .accessibilityAddTraits(.isHeader)
      if let subtitle, !subtitle.isEmpty {
        Text(subtitle)
          .font(.subheadline)
          .foregroundStyle(CoastalPalette.inkSecondary)
      }
    }
  }

  private var ownerPills: some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: 8) {
        ownerPill(
          title: "Household",
          isSelected: store.selectedOwner == nil,
          avatarName: nil,
          colorIndex: nil
        ) {
          store.selectedOwner = nil
        }

        ForEach(store.plan.members) { member in
          ownerPill(
            title: member.name,
            isSelected: store.selectedOwner == member.id,
            avatarName: member.name,
            colorIndex: member.id
          ) {
            store.selectedOwner = member.id
          }
        }
      }
      .padding(.vertical, 2)
    }
    .fixedSize(horizontal: !isCompact, vertical: true)
  }

  private func ownerPill(
    title: String,
    isSelected: Bool,
    avatarName: String?,
    colorIndex: Int?,
    action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      HStack(spacing: 6) {
        if let avatarName {
          CoastalMemberAvatar(name: avatarName, colorIndex: colorIndex, size: 22)
        } else {
          Image(systemName: "person.2.fill")
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(isSelected ? Color.white : CoastalPalette.fjordTeal)
            .frame(width: 22, height: 22)
            .background(
              (isSelected ? Color.white.opacity(0.18) : CoastalPalette.surfaceTint),
              in: Circle()
            )
        }
        Text(title)
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(isSelected ? Color.white : CoastalPalette.ink)
          .lineLimit(1)
      }
      .padding(.leading, 6)
      .padding(.trailing, 12)
      .padding(.vertical, 6)
      .frame(minHeight: pillMinHeight)
      .background(
        Capsule(style: .continuous)
          .fill(isSelected ? CoastalPalette.fjordTeal : CoastalPalette.surface)
      )
      .overlay(
        Capsule(style: .continuous)
          .strokeBorder(
            isSelected ? CoastalPalette.fjordTeal : CoastalPalette.hairline,
            lineWidth: 1
          )
      )
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(isSelected ? [.isSelected] : [])
  }

  private var pillMinHeight: CGFloat {
    #if os(iOS)
    CoastalMetrics.minTouchTarget
    #else
    34
    #endif
  }
}

/// Adaptive 3-metric hero summary card with crisp dividers and zero nested cards.
private struct PlanningHeroTrio<First: View, Second: View, Third: View>: View {
  #if os(iOS)
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass
  #endif

  let first: First
  let second: Second
  let third: Third

  init(
    @ViewBuilder first: () -> First,
    @ViewBuilder second: () -> Second,
    @ViewBuilder third: () -> Third
  ) {
    self.first = first()
    self.second = second()
    self.third = third()
  }

  private var isCompact: Bool {
    #if os(iOS)
    horizontalSizeClass == .compact
    #else
    false
    #endif
  }

  var body: some View {
    Group {
      if isCompact {
        VStack(alignment: .leading, spacing: 14) {
          first
          Divider().overlay(CoastalPalette.hairline)
          HStack(alignment: .top, spacing: 14) {
            second
            Divider().overlay(CoastalPalette.hairline)
            third
          }
          .fixedSize(horizontal: false, vertical: true)
        }
      } else {
        HStack(alignment: .top, spacing: 20) {
          first
          Divider().overlay(CoastalPalette.hairline)
          second
          Divider().overlay(CoastalPalette.hairline)
          third
        }
        .fixedSize(horizontal: false, vertical: true)
      }
    }
    .ledgerCard()
  }
}

/// Reusable scroll container for all planning views.
private struct PlanningPageCanvas<Content: View>: View {
  #if os(iOS)
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass
  #endif

  private let content: Content

  init(@ViewBuilder content: () -> Content) {
    self.content = content()
  }

  private var isCompact: Bool {
    #if os(iOS)
    horizontalSizeClass == .compact
    #else
    false
    #endif
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: CoastalMetrics.sectionSpacing) {
        content
      }
      .frame(maxWidth: 1080, alignment: .leading)
      .padding(.horizontal, isCompact ? 16 : 28)
      .padding(.vertical, isCompact ? 16 : 24)
      .frame(maxWidth: .infinity, alignment: .center)
    }
    .background(CoastalPalette.canvas.ignoresSafeArea())
  }
}

/// Flat semantic callout strip (never a nested card) for warnings and savings highlights.
private struct PlanningCalloutStrip: View {
  let text: String
  let icon: String
  let tone: CoastalBadge.Tone

  var body: some View {
    HStack(alignment: .top, spacing: 10) {
      Image(systemName: icon)
        .font(.system(size: 14, weight: .semibold))
        .foregroundStyle(tone.foreground)
        .padding(.top, 1)
        .accessibilityHidden(true)
      Text(text)
        .font(.subheadline.weight(.medium))
        .foregroundStyle(CoastalPalette.ink)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 10)
    .background(
      RoundedRectangle(cornerRadius: CoastalMetrics.controlRadius, style: .continuous)
        .fill(tone.background)
    )
    .overlay(
      RoundedRectangle(cornerRadius: CoastalMetrics.controlRadius, style: .continuous)
        .strokeBorder(tone.border, lineWidth: 1)
    )
  }
}

// MARK: - 1. NetWorthView

struct NetWorthView: View {
  @EnvironmentObject var store: AppStore
  #if os(iOS)
  @Environment(\.horizontalSizeClass) var horizontalSizeClass
  #endif

  private var isCompact: Bool {
    #if os(iOS)
    horizontalSizeClass == .compact
    #else
    false
    #endif
  }

  var body: some View {
    let s = store.finances.summary(store.plan, owner: store.selectedOwner)
    let homeEquity = s.property - s.mortgage
    let allocation = allocationSegments(for: s, homeEquity: homeEquity)

    PlanningPageCanvas {
      PlanningOwnerBar(
        title: "What you own and owe",
        subtitle: "Posted balances, investment accounts, loans, and home equity"
      )

      PlanningHeroTrio {
        CoastalMetricTile(
          title: "Net worth",
          cents: s.worth,
          caption: "After posted balances",
          style: .hero,
          colored: true
        )
      } second: {
        CoastalMetricTile(
          title: "Assets",
          cents: s.assets,
          caption: "Includes property",
          style: .standard
        )
      } third: {
        CoastalMetricTile(
          title: "Liabilities",
          cents: s.liabilities,
          caption: "Includes home loan",
          style: .standard,
          accent: s.liabilities > 0 ? CoastalPalette.puffinCoral : CoastalPalette.ink
        )
      }

      // Visual allocation bar comparing Cash, Investments, Retirement, Vehicles, and Home Equity
      VStack(alignment: .leading, spacing: 14) {
        CoastalSectionHeader(
          "Asset mix",
          subtitle: "Cash, investments, retirement, vehicles, and home equity"
        )

        if allocation.total > 0 {
          CoastalSegmentedBar(
            segments: allocation.segments,
            total: allocation.total,
            height: 12,
            showLegend: false
          )

          let columns = [
            GridItem(.adaptive(minimum: isCompact ? 135 : 165), spacing: 10, alignment: .leading)
          ]
          LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
            ForEach(allocation.items) { item in
              let sharePct =
                allocation.total > 0
                ? Int((item.value / allocation.total * 100).rounded())
                : 0
              HStack(spacing: 8) {
                Circle()
                  .fill(item.color)
                  .frame(width: 9, height: 9)
                VStack(alignment: .leading, spacing: 1) {
                  Text(item.label)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(CoastalPalette.inkSecondary)
                    .lineLimit(1)
                  HStack(spacing: 4) {
                    Text(coastalCompactUSD(item.cents))
                      .font(.subheadline.weight(.semibold))
                      .monospacedDigit()
                      .foregroundStyle(CoastalPalette.ink)
                    Text("· \(sharePct)%")
                      .font(.caption)
                      .monospacedDigit()
                      .foregroundStyle(CoastalPalette.inkTertiary)
                  }
                }
              }
            }
          }
        } else {
          Text("Add accounts or property equity to see your asset mix.")
            .font(.subheadline)
            .foregroundStyle(CoastalPalette.inkSecondary)
        }
      }
      .ledgerCard()

      // Breakdown card
      VStack(alignment: .leading, spacing: 12) {
        CoastalSectionHeader("Balance sheet breakdown")
        CoastalKeyValueRow(
          "Invested across brokerage and retirement",
          cents: s.invested,
          strong: true
        )
        Divider().overlay(CoastalPalette.hairline)
        CoastalKeyValueRow(
          "Home equity",
          cents: homeEquity,
          colored: true
        )
        CoastalKeyValueRow(
          "Loans and other debt",
          cents: s.loans,
          negativeTint: false
        )
        CoastalKeyValueRow(
          "Posted cards",
          cents: s.cards,
          negativeTint: false
        )
        Divider().overlay(CoastalPalette.hairline)
        Text(
          "\(s.pending.usd) pending is excluded. Card debt belongs to the cardholder. Household tabs and event IOUs are excluded."
        )
        .font(.caption)
        .foregroundStyle(CoastalPalette.inkSecondary)
        .fixedSize(horizontal: false, vertical: true)
      }
      .ledgerCard()

      // Grouped Accounts Ledger
      VStack(alignment: .leading, spacing: 16) {
        CoastalSectionHeader(
          "Accounts",
          subtitle: "\(s.accounts.count) tracked \(s.accounts.count == 1 ? "account" : "accounts")"
        ) {
          Button {
            store.activeSheet = .account(
              Account(name: "", owner: store.selectedOwner ?? 0, kind: .cash)
            )
          } label: {
            Label("Add account", systemImage: "plus")
          }
          .buttonStyle(CoastalPrimaryButtonStyle(compact: true))
        }

        let visibleKinds = AssetKind.allCases.filter { kind in
          let hasRows = s.accounts.contains { $0.kind == kind }
          let hasChecking =
            kind == .cash && (store.selectedOwner == nil || store.selectedOwner == 0)
          return hasRows || hasChecking
        }

        if visibleKinds.isEmpty {
          CoastalEmptyState(
            icon: "building.columns",
            title: "No accounts for this view",
            message: "Add a cash, investment, retirement, or vehicle account to track net worth.",
            actionTitle: "Add account"
          ) {
            store.activeSheet = .account(
              Account(name: "", owner: store.selectedOwner ?? 0, kind: .cash)
            )
          }
        } else {
          ForEach(Array(visibleKinds.enumerated()), id: \.element) { kindIndex, kind in
            let rows = s.accounts.filter { $0.kind == kind }
            let showChecking =
              kind == .cash && (store.selectedOwner == nil || store.selectedOwner == 0)
            let subtotal = rows.reduce(showChecking ? s.checking : 0) { $0 + $1.value }

            if kindIndex > 0 {
              Divider().overlay(CoastalPalette.hairline)
            }

            VStack(alignment: .leading, spacing: 10) {
              HStack(spacing: 8) {
                Image(systemName: kind.iconName)
                  .font(.system(size: 13, weight: .semibold))
                  .foregroundStyle(kind.chartColor)
                  .frame(width: 24, height: 24)
                  .background(kind.chartColor.opacity(0.14), in: Circle())
                  .accessibilityHidden(true)
                Text(kind.rawValue)
                  .font(.headline.weight(.semibold))
                  .foregroundStyle(CoastalPalette.ink)
                Spacer(minLength: 8)
                CoastalMoneyText(subtotal, size: 15, weight: .bold)
              }

              if showChecking {
                openingCheckingRow
              }

              ForEach(rows) { account in
                accountRow(account)
              }
            }
          }
        }
      }
      .ledgerCard()

      // Property & Mortgage Summary Card
      VStack(alignment: .leading, spacing: 12) {
        CoastalSectionHeader(
          "Property & mortgage",
          subtitle: "Current home feeds Net Worth and Retirement"
        ) {
          if !isCompact {
            mortgageJumpButton
          }
        }

        CoastalKeyValueRow("Property value", cents: s.property, strong: true)
        CoastalKeyValueRow("Mortgage outstanding", cents: s.mortgage, negativeTint: false)
        Divider().overlay(CoastalPalette.hairline)
        CoastalKeyValueRow("Home equity", cents: homeEquity, strong: true, colored: true)

        if isCompact {
          mortgageJumpButton
            .padding(.top, 4)
        }
      }
      .ledgerCard()
    }
  }

  private var openingCheckingRow: some View {
    HStack(spacing: 10) {
      CoastalMemberAvatar(
        name: planningPersonName(0, in: store.plan),
        colorIndex: 0,
        size: 28
      )
      VStack(alignment: .leading, spacing: 2) {
        Text("Opening checking")
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(CoastalPalette.ink)
        Text("\(planningPersonName(0, in: store.plan)) · Linked to Spending Plan")
          .font(.caption)
          .foregroundStyle(CoastalPalette.inkSecondary)
      }
      Spacer(minLength: 8)
      CoastalMoneyText(store.plan.checking, size: 15, weight: .semibold)
      Button("Edit") {
        store.activeSheet = .budget
      }
      .buttonStyle(CoastalSecondaryButtonStyle(compact: true))
    }
    .padding(.vertical, 6)
    .contentShape(Rectangle())
    .onTapGesture {
      store.activeSheet = .budget
    }
  }

  private func accountRow(_ account: Account) -> some View {
    let ownerName = planningPersonName(account.owner, in: store.plan)
    let holdingsTotal = account.holdings.reduce(0) { $0 + $1.value }

    return VStack(alignment: .leading, spacing: 6) {
      HStack(alignment: .center, spacing: 10) {
        CoastalMemberAvatar(name: ownerName, colorIndex: account.owner, size: 28)

        VStack(alignment: .leading, spacing: 2) {
          Text(account.name)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(CoastalPalette.ink)
          Text(ownerName)
            .font(.caption)
            .foregroundStyle(CoastalPalette.inkSecondary)
        }

        Spacer(minLength: 8)

        CoastalMoneyText(account.value, size: 15, weight: .semibold)

        Button("Edit") {
          store.activeSheet = .account(account)
        }
        .buttonStyle(CoastalSecondaryButtonStyle(compact: true))
      }

      let hasBadges =
        !account.holdings.isEmpty || account.locked > 0 || account.target > 0
      if hasBadges {
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: 6) {
            if !account.holdings.isEmpty {
              let tickerSummary = account.holdings.map(\.symbol).joined(separator: " · ")
              CoastalBadge(
                "\(tickerSummary) · \(holdingsTotal.usd)",
                icon: "chart.bar.fill",
                tone: .blue
              )
            }
            if account.locked > 0 {
              CoastalBadge(
                "Set aside \(account.locked.usd)",
                icon: "lock.fill",
                tone: .amber
              )
            }
            if account.target > 0 {
              CoastalBadge(
                account.gap == 0
                  ? "Target funded (\(account.target.usd))"
                  : "Target \(account.target.usd)",
                icon: "target",
                tone: account.gap == 0 ? .teal : .neutral
              )
            }
          }
          .padding(.leading, 38)
        }
      }
    }
    .padding(.vertical, 4)
  }

  private var mortgageJumpButton: some View {
    Button {
      store.navigate(to: .mortgage)
    } label: {
      HStack(spacing: 6) {
        Text("Review mortgage & ownership")
        Image(systemName: "arrow.right")
          .font(.caption.weight(.semibold))
      }
    }
    .buttonStyle(CoastalSecondaryButtonStyle(compact: !isCompact))
  }

  private struct AllocationItem: Identifiable {
    let id: String
    let label: String
    let cents: Int
    let color: Color
    var value: Double { Double(max(0, cents)) }
  }

  private func allocationSegments(
    for s: Statement,
    homeEquity: Int
  ) -> (items: [AllocationItem], segments: [CoastalSegmentedBar.Segment], total: Double) {
    let market = s.accounts.filter { $0.kind == .market }.reduce(0) { $0 + $1.value }
    let retirement = s.accounts.filter { $0.kind == .retirement }.reduce(0) { $0 + $1.value }
    let vehicles = s.accounts.filter { $0.kind == .vehicle }.reduce(0) { $0 + $1.value }
    let other = s.accounts.filter { $0.kind == .other }.reduce(0) { $0 + $1.value }

    var items: [AllocationItem] = [
      AllocationItem(id: "cash", label: "Cash", cents: max(0, s.cash), color: CoastalPalette.fjordTeal),
      AllocationItem(id: "market", label: "Investments", cents: max(0, market), color: CoastalPalette.atlanticBlue),
      AllocationItem(id: "retirement", label: "Retirement", cents: max(0, retirement), color: CoastalPalette.duskIndigo),
      AllocationItem(id: "vehicles", label: "Vehicles", cents: max(0, vehicles), color: CoastalPalette.beaconAmber),
      AllocationItem(id: "equity", label: "Home equity", cents: max(0, homeEquity), color: CoastalPalette.puffinCoral),
    ]
    if other > 0 {
      items.append(
        AllocationItem(id: "other", label: "Other assets", cents: other, color: CoastalPalette.seaMoss)
      )
    }

    let positiveItems = items.filter { $0.cents > 0 }
    let total = positiveItems.reduce(0.0) { $0 + $1.value }
    let segments = positiveItems.map {
      CoastalSegmentedBar.Segment(id: $0.id, label: $0.label, value: $0.value, color: $0.color)
    }
    return (positiveItems, segments, total)
  }
}

// MARK: - 2. SavingsGoalsView

struct SavingsGoalsView: View {
  @EnvironmentObject var store: AppStore
  #if os(iOS)
  @Environment(\.horizontalSizeClass) var horizontalSizeClass
  #endif

  private var isCompact: Bool {
    #if os(iOS)
    horizontalSizeClass == .compact
    #else
    false
    #endif
  }

  var body: some View {
    let s = store.finances.summary(store.plan, owner: store.selectedOwner)
    let n = store.finances.goalMonths
    let totalTargets = s.goals.reduce(0) { $0 + $1.target }
    let fundedCount = s.goals.filter { $0.gap == 0 }.count

    PlanningPageCanvas {
      PlanningOwnerBar(
        title: "Funding your goals",
        subtitle: "Monthly savings pace across targeted accounts"
      )

      PlanningHeroTrio {
        CoastalMetricTile(
          title: "Save each month",
          cents: s.pace(n, pooled: store.finances.pooled),
          caption: "For \(n) months",
          style: .hero,
          accent: CoastalPalette.fjordTeal
        )
      } second: {
        CoastalMetricTile(
          title: "Still needed",
          cents: s.gap(pooled: store.finances.pooled),
          caption: "Across \(s.goals.count) \(s.goals.count == 1 ? "goal" : "goals")",
          style: .standard
        )
      } third: {
        CoastalMetricTile(
          title: "Targets",
          cents: totalTargets,
          caption: "Before returns",
          style: .standard
        )
      }

      // Horizon & Pooling controls
      VStack(alignment: .leading, spacing: 14) {
        if isCompact {
          VStack(alignment: .leading, spacing: 12) {
            horizonPicker
            Divider().overlay(CoastalPalette.hairline)
            poolToggle
          }
        } else {
          HStack(alignment: .center, spacing: 20) {
            horizonPicker
              .frame(maxWidth: 420)
            Spacer(minLength: 12)
            poolToggle
          }
        }

        Text(
          store.finances.pooled
            ? "Excess above one target offsets other gaps in the headline only. Each row still shows the standalone pace."
            : "Each target stands alone. Untargeted balances stay out of the calculation. These amounts don’t schedule transfers."
        )
        .font(.caption)
        .foregroundStyle(CoastalPalette.inkSecondary)
        .fixedSize(horizontal: false, vertical: true)
      }
      .ledgerCard()

      // Account targets list
      VStack(alignment: .leading, spacing: 14) {
        CoastalSectionHeader(
          "Account targets",
          subtitle: s.goals.isEmpty
            ? "Set targets on any account"
            : "\(fundedCount) of \(s.goals.count) funded"
        ) {
          Button {
            store.activeSheet = .account(
              Account(name: "", owner: store.selectedOwner ?? 0, kind: .cash, target: 100000)
            )
          } label: {
            Label("Add goal", systemImage: "plus")
          }
          .buttonStyle(CoastalPrimaryButtonStyle(compact: true))
        }

        if s.goals.isEmpty {
          CoastalEmptyState(
            icon: "target",
            title: "No savings targets yet",
            message: "Add a goal or set a target on an account in Net Worth to calculate your monthly pace.",
            actionTitle: "Add goal"
          ) {
            store.activeSheet = .account(
              Account(name: "", owner: store.selectedOwner ?? 0, kind: .cash, target: 100000)
            )
          }
        } else {
          ForEach(Array(s.goals.enumerated()), id: \.element.id) { index, account in
            if index > 0 {
              Divider().overlay(CoastalPalette.hairline)
            }
            goalRow(account, months: n)
          }
        }
      }
      .ledgerCard()
    }
  }

  private var horizonPicker: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text("Funding horizon")
        .font(.caption.weight(.semibold))
        .foregroundStyle(CoastalPalette.inkSecondary)
      Picker("Horizon", selection: $store.finances.goalMonths) {
        ForEach([3, 6, 9, 12, 18], id: \.self) { m in
          Text("\(m) mo").tag(m)
        }
      }
      .pickerStyle(.segmented)
      .labelsHidden()
    }
  }

  private var poolToggle: some View {
    Toggle(isOn: $store.finances.pooled) {
      Text("Pool goal surpluses")
        .font(.subheadline.weight(.medium))
        .foregroundStyle(CoastalPalette.ink)
    }
    .tint(CoastalPalette.fjordTeal)
  }

  private func goalRow(_ account: Account, months: Int) -> some View {
    let ownerName = planningPersonName(account.owner, in: store.plan)
    let isFunded = account.gap == 0
    let fraction = account.target > 0 ? min(1.0, max(0.0, Double(account.value) / Double(account.target))) : 0
    let pctText = "\(Int((fraction * 100).rounded()))%"

    return VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .center, spacing: 10) {
        CoastalMemberAvatar(name: ownerName, colorIndex: account.owner, size: 28)

        VStack(alignment: .leading, spacing: 2) {
          Text(account.name)
            .font(.headline.weight(.semibold))
            .foregroundStyle(CoastalPalette.ink)
          Text("\(ownerName) · \(account.kind.rawValue)")
            .font(.caption)
            .foregroundStyle(CoastalPalette.inkSecondary)
        }

        Spacer(minLength: 8)

        if !isCompact {
          statusPill(for: account, isFunded: isFunded, months: months)
        }

        Button("Edit") {
          store.activeSheet = .account(account)
        }
        .buttonStyle(CoastalSecondaryButtonStyle(compact: true))
      }

      if isCompact {
        statusPill(for: account, isFunded: isFunded, months: months)
      }

      // Custom capsule progress bar
      GeometryReader { proxy in
        ZStack(alignment: .leading) {
          Capsule(style: .continuous)
            .fill(CoastalPalette.surfaceSecondary)
          Capsule(style: .continuous)
            .fill(isFunded ? CoastalPalette.fjordTeal : CoastalPalette.atlanticBlue)
            .frame(width: max(fraction > 0 ? 8 : 0, proxy.size.width * fraction))
        }
      }
      .frame(height: 9)
      .accessibilityLabel("\(account.name) \(pctText) funded")

      HStack(alignment: .firstTextBaseline, spacing: 8) {
        Text("\(account.value.usd) of \(account.target.usd)")
          .font(.caption.weight(.medium))
          .monospacedDigit()
          .foregroundStyle(CoastalPalette.inkSecondary)
        Text("· \(pctText)")
          .font(.caption)
          .monospacedDigit()
          .foregroundStyle(CoastalPalette.inkTertiary)
        Spacer(minLength: 8)
        if account.value > account.target {
          Text("\((account.value - account.target).usd) over target")
            .font(.caption.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(CoastalPalette.fjordTeal)
        } else if isFunded {
          Text("Target reached")
            .font(.caption.weight(.semibold))
            .foregroundStyle(CoastalPalette.fjordTeal)
        } else {
          Text("\(account.gap.usd) to go")
            .font(.caption.weight(.medium))
            .monospacedDigit()
            .foregroundStyle(CoastalPalette.inkSecondary)
        }
      }
    }
    .padding(.vertical, 4)
  }

  private func statusPill(for account: Account, isFunded: Bool, months: Int) -> some View {
    CoastalBadge(
      isFunded ? "Funded" : "\(account.pace(months).usd)/mo",
      icon: isFunded ? "checkmark.circle.fill" : "calendar",
      tone: isFunded ? .teal : .blue
    )
  }
}

// MARK: - 3. DebtPayoffView

struct DebtPayoffView: View {
  @EnvironmentObject var store: AppStore
  #if os(iOS)
  @Environment(\.horizontalSizeClass) var horizontalSizeClass
  #endif

  private var isCompact: Bool {
    #if os(iOS)
    horizontalSizeClass == .compact
    #else
    false
    #endif
  }

  private struct PayoffPoint: Identifiable {
    let id: String
    let month: Int
    let balanceDollars: Double
    let series: String
  }

  var body: some View {
    let s = store.finances.summary(store.plan, owner: store.selectedOwner)
    let debts = store.finances.payoffDebts(store.plan, owner: store.selectedOwner)
    let results = debts.map { $0.payoff($0.payment + $0.extra) }
    let allValid = results.allSatisfy { $0 != nil }
    let totalBalance = debts.reduce(0) { $0 + $1.amount }
    let maxMonths = results.compactMap { $0?.months }.max() ?? 0
    let totalInterest = results.reduce(0) { $0 + ($1?.interest ?? 0) }
    let hasExtra = debts.contains { $0.extra > 0 }
    let chartData = buildPayoffTimeline(for: debts, includeExtraSeries: hasExtra)

    PlanningPageCanvas {
      PlanningOwnerBar(
        title: "Payoff plan",
        subtitle: "Parallel payment schedules for loans and modeled cards"
      )

      PlanningHeroTrio {
        CoastalMetricTile(
          title: "Balances",
          cents: totalBalance,
          caption: "Excludes mortgage",
          style: .hero
        )
      } second: {
        CoastalMetricTile(
          title: "Time to clear",
          value: allValid ? "\(maxMonths) mo" : "Review",
          caption: "Parallel payments",
          style: .standard,
          accent: allValid ? CoastalPalette.fjordTeal : CoastalPalette.beaconAmber
        )
      } third: {
        CoastalMetricTile(
          title: "Total interest",
          value: allValid ? totalInterest.usd : "—",
          caption: "With extra payments",
          style: .standard,
          accent: allValid ? CoastalPalette.ink : CoastalPalette.inkSecondary
        )
      }

      // Card modeling toggle & assumption notes
      VStack(alignment: .leading, spacing: 10) {
        if store.selectedOwner == nil || store.selectedOwner == 0 {
          Toggle(isOn: $store.finances.modelCards) {
            VStack(alignment: .leading, spacing: 2) {
              Text("Model payoff of posted cards (\(s.cards.usd))")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(CoastalPalette.ink)
              Text("Uses live posted balances from Card Activity without double-counting.")
                .font(.caption)
                .foregroundStyle(CoastalPalette.inkSecondary)
            }
          }
          .tint(CoastalPalette.fjordTeal)
          Divider().overlay(CoastalPalette.hairline)
        }

        Text(
          "Fixed APR, monthly interest and no new borrowing. Sample card terms start at 0% and $200 a month. Projected payments leave Cash Flow unchanged."
        )
        .font(.caption)
        .foregroundStyle(CoastalPalette.inkSecondary)
        .fixedSize(horizontal: false, vertical: true)
      }
      .ledgerCard()

      // Visual Payoff Timeline Chart
      if !debts.isEmpty && totalBalance > 0 && !chartData.points.isEmpty {
        VStack(alignment: .leading, spacing: 12) {
          CoastalSectionHeader(
            "Payoff timeline",
            subtitle: hasExtra
              ? "Combined balance: regular payments vs extra monthly payments"
              : "Combined remaining balance month by month"
          )

          Chart(chartData.points) { point in
            if !hasExtra {
              AreaMark(
                x: .value("Month", point.month),
                y: .value("Balance ($)", point.balanceDollars)
              )
              .foregroundStyle(
                LinearGradient(
                  colors: [CoastalPalette.fjordTeal.opacity(0.22), CoastalPalette.fjordTeal.opacity(0.02)],
                  startPoint: .top,
                  endPoint: .bottom
                )
              )
            }
            LineMark(
              x: .value("Month", point.month),
              y: .value("Balance ($)", point.balanceDollars)
            )
            .foregroundStyle(by: .value("Plan", point.series))
            .lineStyle(
              StrokeStyle(
                lineWidth: point.series == "Base" && hasExtra ? 2 : 2.5,
                dash: point.series == "Base" && hasExtra ? [5, 4] : []
              )
            )
          }
          .chartForegroundStyleScale(
            hasExtra
              ? [
                "Base": CoastalPalette.atlanticBlue,
                "With extra payments": CoastalPalette.fjordTeal,
              ]
              : ["Base": CoastalPalette.fjordTeal]
          )
          .chartLegend(hasExtra ? .visible : .hidden)
          .chartYAxis {
            AxisMarks(position: .leading) { value in
              AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                .foregroundStyle(CoastalPalette.hairline)
              if let dollars = value.as(Double.self) {
                AxisValueLabel(coastalCompactUSD(Int((dollars * 100).rounded())))
                  .font(.caption2.monospacedDigit())
                  .foregroundStyle(CoastalPalette.inkTertiary)
              }
            }
          }
          .chartXAxis {
            AxisMarks { value in
              AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                .foregroundStyle(CoastalPalette.hairline.opacity(0.6))
              if let month = value.as(Int.self) {
                AxisValueLabel("\(month) mo")
                  .font(.caption2.monospacedDigit())
                  .foregroundStyle(CoastalPalette.inkTertiary)
              }
            }
          }
          .frame(height: isCompact ? 185 : 210)

          if chartData.truncated {
            Text("Timeline view capped at \(chartData.horizonMonths) months. Increase payments on stalled balances to clear faster.")
              .font(.caption)
              .foregroundStyle(CoastalPalette.beaconAmber)
          }
        }
        .ledgerCard()
      }

      // Debts List
      VStack(alignment: .leading, spacing: 14) {
        CoastalSectionHeader(
          "Loans and revolving debt",
          subtitle: "\(debts.count) \(debts.count == 1 ? "balance" : "balances") tracked"
        ) {
          Button {
            store.activeSheet = .loan(
              Debt(name: "", owner: store.selectedOwner ?? 0, amount: 0, apr: 0, payment: 0)
            )
          } label: {
            Label("Add debt", systemImage: "plus")
          }
          .buttonStyle(CoastalPrimaryButtonStyle(compact: true))
        }

        if debts.isEmpty {
          CoastalEmptyState(
            icon: "checkmark.seal",
            title: "No loans or modeled cards",
            message: "Add a loan or enable posted card payoff modeling above to simulate payoff timelines.",
            actionTitle: "Add debt"
          ) {
            store.activeSheet = .loan(
              Debt(name: "", owner: store.selectedOwner ?? 0, amount: 0, apr: 0, payment: 0)
            )
          }
        } else {
          ForEach(Array(debts.enumerated()), id: \.element.id) { index, debt in
            if index > 0 {
              Divider().overlay(CoastalPalette.hairline)
            }
            debtRow(debt)
          }
        }
      }
      .ledgerCard()
    }
  }

  private func debtRow(_ debt: Debt) -> some View {
    let ownerName = planningPersonName(debt.owner, in: store.plan)
    let payoff = debt.payoff(debt.payment + debt.extra)
    let basePayoff = debt.extra > 0 ? debt.payoff(debt.payment) : nil

    return VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .center, spacing: 10) {
        CoastalMemberAvatar(name: ownerName, colorIndex: debt.owner, size: 28)

        VStack(alignment: .leading, spacing: 3) {
          HStack(spacing: 6) {
            Text(debt.name)
              .font(.headline.weight(.semibold))
              .foregroundStyle(CoastalPalette.ink)
            if debt.card != nil {
              CoastalBadge("Posted card", icon: "creditcard", tone: .blue)
            }
          }
          HStack(spacing: 6) {
            Text(ownerName)
              .font(.caption)
              .foregroundStyle(CoastalPalette.inkSecondary)
            CoastalBadge(
              "\(coastalDecimalText(debt.apr))% APR",
              tone: debt.apr >= 1500 ? .coral : .neutral
            )
          }
        }

        Spacer(minLength: 8)

        CoastalMoneyText(debt.amount, size: 17, weight: .bold)

        Button("Edit") {
          store.activeSheet = .loan(debt)
        }
        .buttonStyle(CoastalSecondaryButtonStyle(compact: true))
      }

      // Credit utilization bar when limit > 0
      if debt.limit > 0 {
        let ratio = min(1.0, max(0.0, Double(debt.amount) / Double(debt.limit)))
        let bp = Int((Double(debt.amount) * 10000 / Double(debt.limit)).rounded())
        let barColor: Color =
          ratio >= 0.7
          ? CoastalPalette.cliffCrimson
          : (ratio >= 0.3 ? CoastalPalette.beaconAmber : CoastalPalette.fjordTeal)

        VStack(alignment: .leading, spacing: 5) {
          HStack {
            Text("Credit utilization")
              .font(.caption.weight(.medium))
              .foregroundStyle(CoastalPalette.inkSecondary)
            Spacer()
            Text("\(coastalDecimalText(bp))% of \(debt.limit.usd) used")
              .font(.caption.weight(.semibold))
              .monospacedDigit()
              .foregroundStyle(barColor)
          }
          GeometryReader { proxy in
            ZStack(alignment: .leading) {
              Capsule(style: .continuous)
                .fill(CoastalPalette.surfaceSecondary)
              Capsule(style: .continuous)
                .fill(barColor)
                .frame(width: max(ratio > 0 ? 6 : 0, proxy.size.width * ratio))
            }
          }
          .frame(height: 7)
        }
      }

      // Payoff result or inadequate-payment warning
      if let result = payoff {
        CoastalKeyValueRow(
          "\(debt.payment.usd) + \(debt.extra.usd) extra per month",
          value: "\(result.months) mo · \(result.interest.usd) interest",
          strong: true
        )

        if debt.extra > 0, let base = basePayoff {
          PlanningCalloutStrip(
            text:
              "Saves \(base.months - result.months) months and \((base.interest - result.interest).usd) in interest.",
            icon: "sparkles",
            tone: .teal
          )
        }
      } else {
        PlanningCalloutStrip(
          text: "Increase payment to clear this balance within 100 years.",
          icon: "exclamationmark.triangle.fill",
          tone: .amber
        )
      }

      // 12/24/36/48-month quick monthly payment options strip
      VStack(alignment: .leading, spacing: 6) {
        Text("Monthly payoff options")
          .font(.caption.weight(.medium))
          .foregroundStyle(CoastalPalette.inkSecondary)

        let optionColumns = Array(
          repeating: GridItem(.flexible(), spacing: 8),
          count: isCompact ? 2 : 4
        )
        LazyVGrid(columns: optionColumns, spacing: 8) {
          ForEach([12, 24, 36, 48], id: \.self) { months in
            HStack {
              Text("\(months) mo")
                .font(.caption)
                .foregroundStyle(CoastalPalette.inkSecondary)
              Spacer(minLength: 4)
              Text(debt.payment(for: months).usd)
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(CoastalPalette.ink)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
              RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(CoastalPalette.surfaceSecondary)
            )
          }
        }
      }
    }
    .padding(.vertical, 6)
  }

  private func buildPayoffTimeline(
    for debts: [Debt],
    includeExtraSeries: Bool
  ) -> (points: [PayoffPoint], horizonMonths: Int, truncated: Bool) {
    guard !debts.isEmpty else { return ([], 0, false) }

    let baseSchedules = debts.map { (debt: $0, rows: $0.schedule($0.payment)) }
    let extraSchedules = debts.map { (debt: $0, rows: $0.schedule($0.payment + $0.extra)) }

    let maxBase = baseSchedules.map { $0.rows.count }.max() ?? 0
    let maxExtra = extraSchedules.map { $0.rows.count }.max() ?? 0
    let rawHorizon = max(1, max(maxBase, maxExtra))
    let horizon = min(rawHorizon, 180)
    let truncated = rawHorizon > 180
    let step = horizon > 72 ? 3 : 1

    func balanceAt(
      month: Int,
      schedules: [(debt: Debt, rows: [Debt.Period])]
    ) -> Double {
      let cents = schedules.reduce(0) { sum, item in
        if month == 0 { return sum + item.debt.amount }
        if month <= item.rows.count { return sum + item.rows[month - 1].left }
        if item.rows.last?.left == 0 { return sum }
        return sum + (item.rows.last?.left ?? item.debt.amount)
      }
      return Double(cents) / 100.0
    }

    var monthsToPlot = Array(stride(from: 0, through: horizon, by: step))
    if monthsToPlot.last != horizon { monthsToPlot.append(horizon) }

    var points = [PayoffPoint]()
    for m in monthsToPlot {
      points.append(
        PayoffPoint(
          id: "base-\(m)",
          month: m,
          balanceDollars: balanceAt(month: m, schedules: baseSchedules),
          series: "Base"
        )
      )
      if includeExtraSeries {
        points.append(
          PayoffPoint(
            id: "extra-\(m)",
            month: m,
            balanceDollars: balanceAt(month: m, schedules: extraSchedules),
            series: "With extra payments"
          )
        )
      }
    }
    return (points, horizon, truncated)
  }
}

// MARK: - 4. EmergencyFundView

struct EmergencyFundView: View {
  @EnvironmentObject var store: AppStore
  #if os(iOS)
  @Environment(\.horizontalSizeClass) var horizontalSizeClass
  #endif

  private var isCompact: Bool {
    #if os(iOS)
    horizontalSizeClass == .compact
    #else
    false
    #endif
  }

  private struct RunwayPoint: Identifiable {
    let id: String
    let month: Double
    let balanceDollars: Double
    let series: String
  }

  var body: some View {
    let s = store.finances.summary(store.plan, owner: store.selectedOwner)
    let safety = store.finances.safety(s, owner: store.selectedOwner)
    let people = planningSelectedMembers(in: store)
    let noBenefits = safety.runway(benefits: false)
    let withBenefits = safety.runway(benefits: true)
    let depletion = buildRunwayCurve(for: safety)

    PlanningPageCanvas {
      PlanningOwnerBar(
        title: "If income stops",
        subtitle: "Liquid cash reserves and month-by-month runway"
      )

      PlanningHeroTrio {
        CoastalMetricTile(
          title: "Cash left",
          cents: safety.cash,
          caption: "After reserves",
          style: .hero,
          colored: true
        )
      } second: {
        CoastalMetricTile(
          title: "Runway",
          value: planningRunwayText(noBenefits),
          caption: "No benefits",
          style: .standard,
          accent: CoastalPalette.fjordTeal
        )
      } third: {
        CoastalMetricTile(
          title: "With benefits",
          value: planningRunwayText(withBenefits),
          caption: "Limited by weeks",
          style: .standard,
          accent: CoastalPalette.atlanticBlue
        )
      }

      // Visual Runway Depletion Chart
      VStack(alignment: .leading, spacing: 12) {
        CoastalSectionHeader(
          "Runway depletion",
          subtitle: "Remaining liquid cash month by month until depletion"
        )

        if !depletion.points.isEmpty {
          Chart(depletion.points) { pt in
            if pt.series == "Without benefits" {
              AreaMark(
                x: .value("Months", pt.month),
                y: .value("Cash ($)", pt.balanceDollars)
              )
              .foregroundStyle(
                LinearGradient(
                  colors: [CoastalPalette.fjordTeal.opacity(0.20), CoastalPalette.fjordTeal.opacity(0.02)],
                  startPoint: .top,
                  endPoint: .bottom
                )
              )
            }
            LineMark(
              x: .value("Months", pt.month),
              y: .value("Cash ($)", pt.balanceDollars)
            )
            .foregroundStyle(by: .value("Scenario", pt.series))
            .lineStyle(StrokeStyle(lineWidth: 2.4))
          }
          .chartForegroundStyleScale([
            "Without benefits": CoastalPalette.fjordTeal,
            "With benefits": CoastalPalette.atlanticBlue,
          ])
          .chartYAxis {
            AxisMarks(position: .leading) { value in
              AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                .foregroundStyle(CoastalPalette.hairline)
              if let dollars = value.as(Double.self) {
                AxisValueLabel(coastalCompactUSD(Int((dollars * 100).rounded())))
                  .font(.caption2.monospacedDigit())
                  .foregroundStyle(CoastalPalette.inkTertiary)
              }
            }
          }
          .chartXAxis {
            AxisMarks { value in
              AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                .foregroundStyle(CoastalPalette.hairline.opacity(0.6))
              if let month = value.as(Double.self) {
                AxisValueLabel("\(Int(month.rounded())) mo")
                  .font(.caption2.monospacedDigit())
                  .foregroundStyle(CoastalPalette.inkTertiary)
              }
            }
          }
          .frame(height: isCompact ? 185 : 210)

          if depletion.capped {
            Text("Chart displays the first \(depletion.maxPlotMonths) months of runway.")
              .font(.caption)
              .foregroundStyle(CoastalPalette.inkSecondary)
          }
        } else {
          PlanningCalloutStrip(
            text: safety.cash <= 0
              ? "Increase available cash above $0 to plot a runway depletion curve."
              : "Enter monthly essentials below to plot how long cash lasts without income.",
            icon: "info.circle.fill",
            tone: .blue
          )
        }
      }
      .ledgerCard()

      // Liquid Reserves Breakdown
      VStack(alignment: .leading, spacing: 12) {
        CoastalSectionHeader("Liquid reserves") {
          if !isCompact {
            reviewCashButton
          }
        }

        CoastalKeyValueRow("Checking and cash accounts", cents: s.cash)
        CoastalKeyValueRow("Set aside in Net Worth", cents: s.cash - s.available, negativeTint: false)

        HStack(spacing: 12) {
          Toggle(isOn: $store.finances.holdCards) {
            Text("Reserve posted cards and pending holds")
              .font(.subheadline)
              .foregroundStyle(CoastalPalette.ink)
          }
          .tint(CoastalPalette.fjordTeal)
          Spacer(minLength: 8)
          CoastalMoneyText(s.cards + s.pending, size: 14, weight: .semibold)
        }

        Divider().overlay(CoastalPalette.hairline)

        CoastalKeyValueRow("Monthly essentials", cents: safety.bills, strong: true)

        if safety.cash < 0 {
          PlanningCalloutStrip(
            text: "Cash falls short by \((-safety.cash).usd).",
            icon: "exclamationmark.triangle.fill",
            tone: .amber
          )
        }

        if people.contains(where: { planningProfileBinding(for: $0.id, in: store).wrappedValue.bills == 0 }) {
          PlanningCalloutStrip(
            text: "Add monthly essentials for each person to estimate full coverage.",
            icon: "exclamationmark.triangle.fill",
            tone: .amber
          )
        }

        Text(
          "Cash excludes investments, retirement, vehicles, home equity and money owed to you. Savings goals only restrict cash when you enter a set-aside."
        )
        .font(.caption)
        .foregroundStyle(CoastalPalette.inkSecondary)
        .fixedSize(horizontal: false, vertical: true)

        if isCompact {
          reviewCashButton
            .padding(.top, 2)
        }
      }
      .ledgerCard()

      // 3 / 6 / 9 / 12-month monthly survival cash tiles
      VStack(alignment: .leading, spacing: 12) {
        CoastalSectionHeader(
          "Monthly cash available without income",
          subtitle: "Equal monthly spend if cash stretches across a target window"
        )

        let tileColumns = Array(
          repeating: GridItem(.flexible(), spacing: 10),
          count: isCompact ? 2 : 4
        )
        LazyVGrid(columns: tileColumns, spacing: 10) {
          ForEach([3, 6, 9, 12], id: \.self) { months in
            VStack(alignment: .leading, spacing: 4) {
              Text("\(months) months")
                .font(.caption.weight(.medium))
                .foregroundStyle(CoastalPalette.inkSecondary)
              CoastalMoneyText(max(0, safety.cash) / months, size: 19, weight: .bold)
              Text("per month")
                .font(.caption2)
                .foregroundStyle(CoastalPalette.inkTertiary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(
              RoundedRectangle(cornerRadius: CoastalMetrics.controlRadius, style: .continuous)
                .fill(CoastalPalette.surfaceSecondary)
            )
          }
        }
      }
      .ledgerCard()

      // Editable Runway Assumptions
      VStack(alignment: .leading, spacing: 16) {
        CoastalSectionHeader(
          "Runway assumptions",
          subtitle: "Include loan payments in essentials; prepaid months temporarily reduce those bills"
        )

        VStack(alignment: .leading, spacing: 10) {
          Text("Shared home prepayment")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(CoastalPalette.ink)

          adaptivePair {
            CoastalAmountField("Home payment prepaid", cents: $store.finances.mortgagePrepaid)
          } second: {
            CoastalDecimalField(
              "Months covered",
              value: $store.finances.mortgageMonths,
              places: 0,
              range: 0...120,
              suffix: "mo"
            )
          }

          Text("The home payment is shared by ownership. Other prepayments below apply individually. Weekly benefits are spread over the year and stop at the week limit.")
            .font(.caption)
            .foregroundStyle(CoastalPalette.inkSecondary)
            .fixedSize(horizontal: false, vertical: true)
        }

        ForEach(people) { member in
          let b = planningProfileBinding(for: member.id, in: store)
          Divider().overlay(CoastalPalette.hairline)

          VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
              CoastalMemberAvatar(name: member.name, colorIndex: member.id, size: 26)
              Text(member.name)
                .font(.headline.weight(.semibold))
                .foregroundStyle(CoastalPalette.ink)
            }

            CoastalAmountField("Monthly essentials", cents: b.bills)

            adaptivePair {
              CoastalAmountField("Weekly benefit", cents: b.weekly)
            } second: {
              CoastalDecimalField(
                "Weeks",
                value: b.weeks,
                places: 0,
                range: 0...104,
                suffix: "wk"
              )
            }

            adaptivePair {
              CoastalAmountField("Other prepaid bill", cents: b.prepaid)
            } second: {
              CoastalDecimalField(
                "Months covered",
                value: b.prepaidMonths,
                places: 0,
                range: 0...120,
                suffix: "mo"
              )
            }
          }
        }
      }
      .ledgerCard()
    }
  }

  private var reviewCashButton: some View {
    Button {
      store.navigate(to: .worth)
    } label: {
      HStack(spacing: 6) {
        Text("Review cash accounts")
        Image(systemName: "arrow.right")
          .font(.caption.weight(.semibold))
      }
    }
    .buttonStyle(CoastalSecondaryButtonStyle(compact: !isCompact))
  }

  @ViewBuilder
  private func adaptivePair<A: View, B: View>(
    @ViewBuilder first: () -> A,
    @ViewBuilder second: () -> B
  ) -> some View {
    if isCompact {
      VStack(spacing: 10) {
        first()
        second()
      }
    } else {
      HStack(spacing: 24) {
        first()
        second()
      }
    }
  }

  private func buildRunwayCurve(
    for safety: Safety
  ) -> (points: [RunwayPoint], capped: Bool, maxPlotMonths: Int) {
    guard safety.bills > 0, safety.cash > 0 else { return ([], false, 0) }
    let capMonths = 60
    var capped = false

    func simulate(benefits: Bool, label: String) -> [RunwayPoint] {
      var balance = safety.cash
      var pts = [
        RunwayPoint(
          id: "\(label)-0",
          month: 0,
          balanceDollars: Double(balance) / 100.0,
          series: label
        )
      ]
      for m in 1...capMonths {
        let cost = safety.people.reduce(0) {
          $0
            + max(
              0,
              $1.bills - (m <= $1.prepaidMonths ? $1.prepaid : 0)
                - (m <= $1.homeMonths ? $1.homeCredit : 0)
            )
        }
        let income =
          benefits
          ? safety.people.reduce(0) { $0 + $1.benefit(through: m) - $1.benefit(through: m - 1) }
          : 0
        let outflow = cost - income
        if outflow > balance {
          let exactMonth = Double(m - 1) + Double(balance) / Double(outflow)
          pts.append(
            RunwayPoint(
              id: "\(label)-end",
              month: exactMonth,
              balanceDollars: 0,
              series: label
            )
          )
          return pts
        }
        balance -= outflow
        pts.append(
          RunwayPoint(
            id: "\(label)-\(m)",
            month: Double(m),
            balanceDollars: Double(balance) / 100.0,
            series: label
          )
        )
      }
      if balance > 0 { capped = true }
      return pts
    }

    let withoutPts = simulate(benefits: false, label: "Without benefits")
    let withPts = simulate(benefits: true, label: "With benefits")
    return (withoutPts + withPts, capped, capMonths)
  }
}

// MARK: - 5. MortgageView

struct MortgageView: View {
  @EnvironmentObject var store: AppStore
  #if os(iOS)
  @Environment(\.horizontalSizeClass) var horizontalSizeClass
  #endif

  private var isCompact: Bool {
    #if os(iOS)
    horizontalSizeClass == .compact
    #else
    false
    #endif
  }

  private struct MortgageChartPoint: Identifiable {
    let id: String
    let year: Int
    let amountDollars: Double
    let series: String
  }

  var body: some View {
    let binding = store.secondHome ? $store.finances.second : $store.finances.home
    let h = binding.wrappedValue
    let rows = h.schedule
    let totalInterest = rows.reduce(0) { $0 + $1.interest }
    let baseRows = h.loan.schedule(h.payment, term: h.months)
    let termYears = max(1, (h.months + 11) / 12)
    let ownedCaption =
      h.value > 0
      ? "\(String(format: "%.1f", 100 * Double(h.equity) / Double(h.value)))% owned"
      : "No market value"
    let monthlyPayment = h.payment + (h.loan.amount > 0 ? h.loan.extra : 0)
    let chartPoints = buildMortgagePoints(home: h, schedule: rows, years: termYears)

    PlanningPageCanvas {
      // Header + Current / Second home switcher
      Group {
        if isCompact {
          VStack(alignment: .leading, spacing: 12) {
            mortgageHeading
            propertyPicker
          }
        } else {
          HStack(alignment: .center, spacing: 16) {
            mortgageHeading
            Spacer(minLength: 12)
            propertyPicker
              .frame(width: 280)
          }
        }
      }

      PlanningHeroTrio {
        CoastalMetricTile(
          title: "Equity today",
          cents: h.equity,
          caption: ownedCaption,
          style: .hero,
          colored: true
        )
      } second: {
        CoastalMetricTile(
          title: "Monthly P&I payment",
          cents: monthlyPayment,
          caption: "Principal and interest",
          style: .standard
        )
      } third: {
        CoastalMetricTile(
          title: "Total interest",
          cents: totalInterest,
          caption: "\(rows.count) payments left",
          style: .standard
        )
      }

      if h.loan.extra > 0 {
        let monthsSaved = max(0, baseRows.count - rows.count)
        let interestSaved = max(0, baseRows.reduce(0) { $0 + $1.interest } - totalInterest)
        PlanningCalloutStrip(
          text: "Extra payments save \(monthsSaved) months and \(interestSaved.usd) in interest.",
          icon: "sparkles",
          tone: .teal
        )
      }

      // Editable inputs card
      VStack(alignment: .leading, spacing: 14) {
        CoastalSectionHeader("Loan & property inputs")

        VStack(spacing: 12) {
          adaptivePair {
            CoastalAmountField("Property value", cents: binding.value)
          } second: {
            CoastalAmountField("Loan remaining", cents: binding.loan.amount)
          }

          adaptivePair {
            CoastalDecimalField(
              "Annual rate",
              value: binding.loan.apr,
              places: 2,
              range: 0...5000,
              suffix: "%"
            )
          } second: {
            CoastalDecimalField(
              "Term in months",
              value: binding.months,
              places: 0,
              range: 1...600,
              suffix: "mo"
            )
          }

          adaptivePair {
            CoastalAmountField("Extra per month", cents: binding.loan.extra)
          } second: {
            CoastalDecimalField(
              "Appreciation",
              value: binding.appreciation,
              places: 2,
              range: -2000...2000,
              suffix: "%"
            )
          }

          if !store.secondHome, let partner = store.finances.coOwner {
            Divider().overlay(CoastalPalette.hairline)
            adaptivePair {
              CoastalDecimalField(
                "Share for \(planningPersonName(0, in: store.plan))",
                value: $store.finances.ownership,
                places: 0,
                range: 0...100,
                suffix: "%"
              )
            } second: {
              HStack {
                Text("Other \(100 - store.finances.ownership)%")
                  .font(.subheadline)
                  .foregroundStyle(CoastalPalette.ink)
                Spacer(minLength: 8)
                Picker(
                  "Co-owner",
                  selection: Binding(
                    get: { partner },
                    set: { store.finances.coOwner = $0 }
                  )
                ) {
                  ForEach(store.plan.members.filter { $0.id != 0 }) { member in
                    Text(member.name).tag(member.id)
                  }
                }
                .labelsHidden()
              }
            }
          }
        }
        .id(store.secondHome)

        Text(
          store.secondHome
            ? "This purchase scenario stays out of current Net Worth and Retirement."
            : "Current home feeds Net Worth and Retirement. The payment uses current principal and the remaining term. Taxes and insurance are excluded."
        )
        .font(.caption)
        .foregroundStyle(CoastalPalette.inkSecondary)
        .fixedSize(horizontal: false, vertical: true)
      }
      .ledgerCard()

      // Equity vs Remaining Loan Chart
      VStack(alignment: .leading, spacing: 12) {
        CoastalSectionHeader(
          "Equity vs remaining loan",
          subtitle: "Projected over the \(termYears)-year remaining term"
        )

        Chart(chartPoints) { pt in
          if pt.series == "Equity" {
            AreaMark(
              x: .value("Year", pt.year),
              y: .value("Amount ($)", pt.amountDollars)
            )
            .foregroundStyle(
              LinearGradient(
                colors: [CoastalPalette.fjordTeal.opacity(0.18), CoastalPalette.fjordTeal.opacity(0.02)],
                startPoint: .top,
                endPoint: .bottom
              )
            )
          }
          LineMark(
            x: .value("Year", pt.year),
            y: .value("Amount ($)", pt.amountDollars)
          )
          .foregroundStyle(by: .value("Series", pt.series))
          .lineStyle(StrokeStyle(lineWidth: 2.4))
        }
        .chartForegroundStyleScale([
          "Equity": CoastalPalette.fjordTeal,
          "Loan remaining": CoastalPalette.puffinCoral,
        ])
        .chartXScale(domain: 0...termYears)
        .chartYAxis {
          AxisMarks(position: .leading) { value in
            AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
              .foregroundStyle(CoastalPalette.hairline)
            if let dollars = value.as(Double.self) {
              AxisValueLabel(coastalCompactUSD(Int((dollars * 100).rounded())))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(CoastalPalette.inkTertiary)
            }
          }
        }
        .chartXAxis {
          AxisMarks { value in
            AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
              .foregroundStyle(CoastalPalette.hairline.opacity(0.6))
            if let year = value.as(Int.self) {
              AxisValueLabel("Yr \(year)")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(CoastalPalette.inkTertiary)
            }
          }
        }
        .frame(height: isCompact ? 190 : 220)
      }
      .ledgerCard()

      // Annual Amortization Table
      VStack(alignment: .leading, spacing: 12) {
        CoastalSectionHeader(
          "Annual amortization",
          subtitle: "Years from today · payment totals use actual months left, including a short final year"
        )

        ScrollView(.horizontal, showsIndicators: isCompact) {
          VStack(spacing: 0) {
            amortizationRow(
              year: "Year",
              months: "Months",
              principal: "Principal",
              interest: "Interest",
              loanLeft: "Loan left",
              equity: "Equity",
              isHeader: true,
              striped: false
            )
            Divider().overlay(CoastalPalette.hairline)

            ForEach(1...termYears, id: \.self) { year in
              let slice = rows.dropFirst((year - 1) * 12).prefix(12)
              let principalSum = slice.reduce(0) { $0 + $1.principal }
              let interestSum = slice.reduce(0) { $0 + $1.interest }
              let loanLeft = slice.last?.left ?? 0
              let eq = h.equity(at: year, schedule: rows)

              amortizationRow(
                year: "\(year)",
                months: "\(slice.count)",
                principal: principalSum.usd,
                interest: interestSum.usd,
                loanLeft: loanLeft.usd,
                equity: eq.usd,
                isHeader: false,
                striped: year % 2 == 0
              )
            }
          }
          .frame(minWidth: isCompact ? 560 : nil)
        }
      }
      .ledgerCard()
    }
  }

  private var mortgageHeading: some View {
    VStack(alignment: .leading, spacing: 3) {
      Text("Property equity")
        .font(.title2.weight(.bold))
        .foregroundStyle(CoastalPalette.ink)
        .accessibilityAddTraits(.isHeader)
      Text(
        store.secondHome
          ? "Isolated second-home purchase scenario"
          : "Current home equity, mortgage schedule, and ownership split"
      )
      .font(.subheadline)
      .foregroundStyle(CoastalPalette.inkSecondary)
    }
  }

  private var propertyPicker: some View {
    Picker("Property", selection: $store.secondHome) {
      Text("Current home").tag(false)
      Text("Second home").tag(true)
    }
    .pickerStyle(.segmented)
    .labelsHidden()
  }

  @ViewBuilder
  private func adaptivePair<A: View, B: View>(
    @ViewBuilder first: () -> A,
    @ViewBuilder second: () -> B
  ) -> some View {
    if isCompact {
      VStack(spacing: 10) {
        first()
        second()
      }
    } else {
      HStack(spacing: 24) {
        first()
        second()
      }
    }
  }

  private func buildMortgagePoints(
    home: Home,
    schedule: [Debt.Period],
    years: Int
  ) -> [MortgageChartPoint] {
    var points = [MortgageChartPoint]()
    for y in 0...years {
      let equityCents = home.equity(at: y, schedule: schedule)
      let monthIndex = min(y * 12, schedule.count)
      let remainingCents = monthIndex == 0 ? home.loan.amount : schedule[monthIndex - 1].left
      points.append(
        MortgageChartPoint(
          id: "eq-\(y)",
          year: y,
          amountDollars: Double(equityCents) / 100.0,
          series: "Equity"
        )
      )
      points.append(
        MortgageChartPoint(
          id: "loan-\(y)",
          year: y,
          amountDollars: Double(remainingCents) / 100.0,
          series: "Loan remaining"
        )
      )
    }
    return points
  }

  private func amortizationRow(
    year: String,
    months: String,
    principal: String,
    interest: String,
    loanLeft: String,
    equity: String,
    isHeader: Bool,
    striped: Bool
  ) -> some View {
    HStack(spacing: 10) {
      Text(year)
        .frame(width: 44, alignment: .leading)
      Text(months)
        .frame(width: 56, alignment: .trailing)
      Text(principal)
        .frame(maxWidth: .infinity, alignment: .trailing)
      Text(interest)
        .frame(maxWidth: .infinity, alignment: .trailing)
      Text(loanLeft)
        .frame(maxWidth: .infinity, alignment: .trailing)
      Text(equity)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .foregroundStyle(isHeader ? CoastalPalette.inkSecondary : CoastalPalette.fjordTeal)
    }
    .font(isHeader ? .caption.weight(.semibold) : .subheadline)
    .monospacedDigit()
    .foregroundStyle(isHeader ? CoastalPalette.inkSecondary : CoastalPalette.ink)
    .padding(.horizontal, 10)
    .padding(.vertical, isHeader ? 8 : 7)
    .background(striped ? CoastalPalette.surfaceSecondary.opacity(0.55) : Color.clear)
  }
}

// MARK: - 6. RetirementView

struct RetirementView: View {
  @EnvironmentObject var store: AppStore
  #if os(iOS)
  @Environment(\.horizontalSizeClass) var horizontalSizeClass
  #endif

  @State private var showTodaysDollars = false

  private var isCompact: Bool {
    #if os(iOS)
    horizontalSizeClass == .compact
    #else
    false
    #endif
  }

  private struct RetirementChartPoint: Identifiable {
    let id: String
    let year: Int
    let dollars: Double
    let series: String
  }

  var body: some View {
    let s = store.finances.summary(store.plan, owner: store.selectedOwner)
    let main = store.finances.projection(owner: store.selectedOwner, rate: store.finances.rate)
    let alt = store.finances.projection(owner: store.selectedOwner, rate: store.finances.alternative)
    let last = main[store.finances.years]
    let people = planningSelectedMembers(in: store)
    let chartPoints = buildRetirementPoints(main: main, alt: alt, includeReal: showTodaysDollars)

    PlanningPageCanvas {
      PlanningOwnerBar(
        title: "Retirement scenarios",
        subtitle: "Starting from \(s.invested.usd) invested across brokerage and retirement"
      )

      PlanningHeroTrio {
        CoastalMetricTile(
          title: "Portfolio in \(String(2026 + last.id))",
          cents: last.portfolio,
          caption: "At \(coastalDecimalText(store.finances.rate))%",
          style: .hero,
          accent: CoastalPalette.fjordTeal
        )
      } second: {
        CoastalMetricTile(
          title: "In today’s dollars",
          cents: last.real,
          caption: "After \(coastalDecimalText(store.finances.inflation))% inflation",
          style: .standard
        )
      } third: {
        CoastalMetricTile(
          title: "Alternative",
          cents: alt[last.id].portfolio,
          caption: "At \(coastalDecimalText(store.finances.alternative))%",
          style: .standard,
          accent: CoastalPalette.duskIndigo
        )
      }

      // Overflow & negative balance warnings
      if last.overflow || alt[last.id].overflow {
        PlanningCalloutStrip(
          text:
            "Projection exceeds the display limit of $10 quadrillion. Reduce the return or time horizon.",
          icon: "exclamationmark.triangle.fill",
          tone: .amber
        )
      }

      if main.contains(where: { $0.portfolio < 0 }) || alt.contains(where: { $0.portfolio < 0 }) {
        PlanningCalloutStrip(
          text:
            "A planned cost exceeds the portfolio. The shortfall carries forward without interest.",
          icon: "exclamationmark.triangle.fill",
          tone: .amber
        )
      }

      // Dual-series Retirement Comparison Chart
      VStack(alignment: .leading, spacing: 12) {
        CoastalSectionHeader(
          "Portfolio projection",
          subtitle: "Base vs alternative annual return"
        ) {
          Button {
            showTodaysDollars.toggle()
          } label: {
            Label(
              "Show today’s dollars",
              systemImage: showTodaysDollars ? "checkmark.circle.fill" : "circle"
            )
          }
          .buttonStyle(
            CoastalSecondaryButtonStyle(compact: true)
          )
          .foregroundStyle(showTodaysDollars ? CoastalPalette.atlanticBlue : CoastalPalette.ink)
        }

        Chart(chartPoints) { pt in
          if pt.series == "Base" {
            AreaMark(
              x: .value("Year", pt.year),
              y: .value("Balance ($)", pt.dollars)
            )
            .foregroundStyle(
              LinearGradient(
                colors: [CoastalPalette.fjordTeal.opacity(0.18), CoastalPalette.fjordTeal.opacity(0.02)],
                startPoint: .top,
                endPoint: .bottom
              )
            )
          }
          LineMark(
            x: .value("Year", pt.year),
            y: .value("Balance ($)", pt.dollars)
          )
          .foregroundStyle(by: .value("Scenario", pt.series))
          .lineStyle(
            StrokeStyle(
              lineWidth: pt.series == "Today’s dollars" ? 2 : 2.5,
              dash: pt.series == "Today’s dollars" ? [5, 4] : []
            )
          )
        }
        .chartForegroundStyleScale(
          showTodaysDollars
            ? [
              "Base": CoastalPalette.fjordTeal,
              "Alternative": CoastalPalette.duskIndigo,
              "Today’s dollars": CoastalPalette.atlanticBlue,
            ]
            : [
              "Base": CoastalPalette.fjordTeal,
              "Alternative": CoastalPalette.duskIndigo,
            ]
        )
        .chartXScale(domain: 2026...(2026 + store.finances.years))
        .chartYAxis {
          AxisMarks(position: .leading) { value in
            AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
              .foregroundStyle(CoastalPalette.hairline)
            if let dollars = value.as(Double.self) {
              AxisValueLabel(coastalCompactUSD(Int((dollars * 100).rounded())))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(CoastalPalette.inkTertiary)
            }
          }
        }
        .chartXAxis {
          AxisMarks { value in
            AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
              .foregroundStyle(CoastalPalette.hairline.opacity(0.6))
            if let yr = value.as(Int.self) {
              AxisValueLabel(String(yr))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(CoastalPalette.inkTertiary)
            }
          }
        }
        .frame(height: isCompact ? 195 : 230)

        Text(
          "Starts with \(s.invested.usd) invested. Deposits occur at the start of each month until the stop age. Returns compound monthly. No withdrawals or taxes are modeled."
        )
        .font(.caption)
        .foregroundStyle(CoastalPalette.inkSecondary)
        .fixedSize(horizontal: false, vertical: true)
      }
      .ledgerCard()

      // Editable Assumptions
      VStack(alignment: .leading, spacing: 16) {
        CoastalSectionHeader("Assumptions & contributions")

        VStack(spacing: 12) {
          adaptivePair {
            CoastalDecimalField(
              "Base return",
              value: $store.finances.rate,
              places: 2,
              range: -2000...2000,
              suffix: "%"
            )
          } second: {
            CoastalDecimalField(
              "Alternative",
              value: $store.finances.alternative,
              places: 2,
              range: -2000...2000,
              suffix: "%"
            )
          }

          adaptivePair {
            CoastalDecimalField(
              "Inflation",
              value: $store.finances.inflation,
              places: 2,
              range: 0...2000,
              suffix: "%"
            )
          } second: {
            CoastalDecimalField(
              "Years ahead",
              value: $store.finances.years,
              places: 0,
              range: 1...60,
              suffix: "yr"
            )
          }
        }

        ForEach(people) { member in
          let b = planningProfileBinding(for: member.id, in: store)
          Divider().overlay(CoastalPalette.hairline)

          VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
              CoastalMemberAvatar(name: member.name, colorIndex: member.id, size: 26)
              Text(member.name)
                .font(.headline.weight(.semibold))
                .foregroundStyle(CoastalPalette.ink)
            }

            adaptivePair {
              CoastalDecimalField("Age now", value: b.age, places: 0, range: 0...110)
            } second: {
              CoastalDecimalField("Stop saving at", value: b.stop, places: 0, range: 0...110)
            }

            adaptivePair {
              CoastalAmountField("Monthly deposit", cents: b.monthly, range: 0...9_999_999)
            } second: {
              CoastalDecimalField(
                "Annual change",
                value: b.raise,
                places: 2,
                range: -10000...1000,
                suffix: "%"
              )
            }
          }
        }

        Divider().overlay(CoastalPalette.hairline)

        VStack(alignment: .leading, spacing: 10) {
          Text("One-time household adjustment")
            .font(.headline.weight(.semibold))
            .foregroundStyle(CoastalPalette.ink)

          if isCompact {
            VStack(spacing: 10) {
              CoastalAmountField("Cost", cents: $store.finances.cost)
              CoastalAmountField("Windfall", cents: $store.finances.windfall)
              CoastalDecimalField("In year", value: $store.finances.eventYear, places: 0, range: 1...60)
            }
          } else {
            HStack(spacing: 20) {
              CoastalAmountField("Cost", cents: $store.finances.cost)
              CoastalAmountField("Windfall", cents: $store.finances.windfall)
              CoastalDecimalField("In year", value: $store.finances.eventYear, places: 0, range: 1...60)
            }
          }

          Text(
            store.finances.eventYear > store.finances.years
              ? "This adjustment falls outside the projection."
              : "Split equally among household members at the start of \(String(2026 + store.finances.eventYear))."
          )
          .font(.caption)
          .foregroundStyle(
            store.finances.eventYear > store.finances.years
              ? CoastalPalette.beaconAmber
              : CoastalPalette.inkSecondary
          )
        }
      }
      .ledgerCard()

      // Combined Base Portfolio + Home Equity & Annual Projection Table
      VStack(alignment: .leading, spacing: 12) {
        CoastalKeyValueRow(
          "Base portfolio plus current home equity",
          cents: last.portfolio + last.equity,
          detail:
            "Nominal projection in \(String(2026 + last.id)) · excludes cash, vehicles, other debts and the second home",
          strong: true,
          colored: true
        )

        Divider().overlay(CoastalPalette.hairline)

        ScrollView(.horizontal, showsIndicators: isCompact) {
          VStack(spacing: 0) {
            projectionRow(
              year: "Year",
              base: "Base",
              alt: "Alternative",
              equity: "Home equity",
              combined: "Base + home",
              isHeader: true,
              striped: false
            )
            Divider().overlay(CoastalPalette.hairline)

            ForEach(main) { pt in
              projectionRow(
                year: String(2026 + pt.id),
                base: pt.portfolio.usd,
                alt: alt[pt.id].portfolio.usd,
                equity: pt.equity.usd,
                combined: (pt.portfolio + pt.equity).usd,
                isHeader: false,
                striped: pt.id % 2 == 1
              )
            }
          }
          .frame(minWidth: isCompact ? 540 : nil)
        }
      }
      .ledgerCard()
    }
  }

  @ViewBuilder
  private func adaptivePair<A: View, B: View>(
    @ViewBuilder first: () -> A,
    @ViewBuilder second: () -> B
  ) -> some View {
    if isCompact {
      VStack(spacing: 10) {
        first()
        second()
      }
    } else {
      HStack(spacing: 24) {
        first()
        second()
      }
    }
  }

  private func buildRetirementPoints(
    main: [FuturePoint],
    alt: [FuturePoint],
    includeReal: Bool
  ) -> [RetirementChartPoint] {
    var points = [RetirementChartPoint]()
    for pt in main {
      let calendarYear = 2026 + pt.id
      points.append(
        RetirementChartPoint(
          id: "base-\(pt.id)",
          year: calendarYear,
          dollars: Double(pt.portfolio) / 100.0,
          series: "Base"
        )
      )
      if pt.id < alt.count {
        points.append(
          RetirementChartPoint(
            id: "alt-\(pt.id)",
            year: calendarYear,
            dollars: Double(alt[pt.id].portfolio) / 100.0,
            series: "Alternative"
          )
        )
      }
      if includeReal {
        points.append(
          RetirementChartPoint(
            id: "real-\(pt.id)",
            year: calendarYear,
            dollars: Double(pt.real) / 100.0,
            series: "Today’s dollars"
          )
        )
      }
    }
    return points
  }

  private func projectionRow(
    year: String,
    base: String,
    alt: String,
    equity: String,
    combined: String,
    isHeader: Bool,
    striped: Bool
  ) -> some View {
    HStack(spacing: 10) {
      Text(year)
        .frame(width: 52, alignment: .leading)
      Text(base)
        .frame(maxWidth: .infinity, alignment: .trailing)
      Text(alt)
        .frame(maxWidth: .infinity, alignment: .trailing)
      Text(equity)
        .frame(maxWidth: .infinity, alignment: .trailing)
      Text(combined)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .foregroundStyle(isHeader ? CoastalPalette.inkSecondary : CoastalPalette.fjordTeal)
    }
    .font(isHeader ? .caption.weight(.semibold) : .subheadline)
    .monospacedDigit()
    .foregroundStyle(isHeader ? CoastalPalette.inkSecondary : CoastalPalette.ink)
    .padding(.horizontal, 10)
    .padding(.vertical, isHeader ? 8 : 7)
    .background(striped ? CoastalPalette.surfaceSecondary.opacity(0.55) : Color.clear)
  }
}
