import SwiftUI

struct BankActivityView: View {
  @EnvironmentObject var store: AppStore
  @Environment(\.horizontalSizeClass) var horizontalSizeClass

  @State private var syncLogExpanded = false

  private var isCompact: Bool {
    horizontalSizeClass == .compact
  }

  private var useCompactButtons: Bool {
    #if os(iOS)
    return false
    #else
    return true
    #endif
  }

  private var touchMinHeight: CGFloat {
    #if os(iOS)
    return CoastalMetrics.minTouchTarget
    #else
    return 30
    #endif
  }

  private var pendingMatches: [UncertainMatch] {
    store.uncertainMatches.filter { !$0.resolved }
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: CoastalMetrics.sectionSpacing) {
        headerAndConnectionsSection
        feedSimulatorSection
        if !pendingMatches.isEmpty {
          uncertainMatchQueueSection
        }
        cardBalancesSection
        recentActivitySection
        syncLogSection
      }
      .padding(.horizontal, isCompact ? 16 : 28)
      .padding(.vertical, isCompact ? 16 : 24)
      .frame(maxWidth: 1080, alignment: .leading)
      .frame(maxWidth: .infinity)
    }
    .background(CoastalPalette.canvas)
  }

  // MARK: - 1. Simulated Bank Connection & Onboarding Strip

  private var headerAndConnectionsSection: some View {
    VStack(alignment: .leading, spacing: 14) {
      CoastalSectionHeader(
        "Card activity & feeds",
        subtitle: "Local simulation — no live bank credentials, logins, or transfers."
      ) {
        if !isCompact {
          CoastalBadge("Simulated feeds", icon: "checkmark.shield", tone: .teal)
        }
      }

      if isCompact {
        CoastalBadge("Local simulation · no live credentials", icon: "checkmark.shield", tone: .teal)
      }

      BankFlowLayout(horizontalSpacing: 10, verticalSpacing: 10) {
        Button {
          store.runNextSyncStep()
        } label: {
          Label("Simulate bank update", systemImage: "arrow.triangle.2.circlepath")
        }
        .buttonStyle(CoastalPrimaryButtonStyle())

        Button {
          store.activeSheet = .simpleFINOnboarding
        } label: {
          Label("Connect bank (SimpleFIN)", systemImage: "building.columns")
        }
        .buttonStyle(CoastalSecondaryButtonStyle())

        Button {
          store.activeSheet = .appleCardImport
        } label: {
          Label("Apple Card import", systemImage: "creditcard.and.123")
        }
        .buttonStyle(CoastalSecondaryButtonStyle())

        Button {
          store.activeSheet = .charge(store.plan.newCharge())
        } label: {
          Label("Add charge", systemImage: "plus")
        }
        .buttonStyle(CoastalSecondaryButtonStyle())
      }

      LazyVGrid(
        columns: [GridItem(.adaptive(minimum: isCompact ? 260 : 290), spacing: 12)],
        spacing: 12
      ) {
        ForEach(store.connections) { connection in
          connectionCard(connection)
        }
      }
    }
  }

  private func connectionCard(_ connection: BankConnection) -> some View {
    let needsAttention = connection.health == .needsReconnect
    let borderTint: Color? = needsAttention ? CoastalPalette.beaconAmber.opacity(0.45) : nil

    return VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .top, spacing: 10) {
        Image(systemName: connection.isChecking ? "building.columns.fill" : connection.source.icon)
          .font(.system(size: 15, weight: .semibold))
          .foregroundStyle(connectionAccent(connection))
          .frame(width: 34, height: 34)
          .background(connectionTint(connection), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
          .accessibilityHidden(true)

        VStack(alignment: .leading, spacing: 2) {
          Text(connection.accountName)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(CoastalPalette.ink)
            .lineLimit(1)
          Text(connection.institution)
            .font(.caption)
            .foregroundStyle(CoastalPalette.inkSecondary)
            .lineLimit(1)
        }

        Spacer(minLength: 6)

        HStack(spacing: 5) {
          Circle()
            .fill(connectionStatusDotColor(connection))
            .frame(width: 7, height: 7)
          Text(connection.freshnessLabel)
            .font(.caption.weight(.medium))
            .monospacedDigit()
            .foregroundStyle(CoastalPalette.inkSecondary)
        }
      }

      BankFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
        CoastalBadge(
          sourceBadgeLabel(connection.source),
          icon: connection.source.icon,
          tone: connection.source == .appleCardImport ? .blue : .neutral
        )

        CoastalBadge(
          connection.pendingCoverage.rawValue,
          icon: pendingCoverageIcon(connection.pendingCoverage),
          tone: pendingCoverageTone(connection.pendingCoverage)
        )

        CoastalBadge(
          connection.isSharedWithHousehold ? "Shared" : "Private",
          icon: connection.isSharedWithHousehold ? "person.2.fill" : "lock.fill",
          tone: connection.isSharedWithHousehold ? .indigo : .neutral
        )

        if needsAttention {
          CoastalBadge("Consent expired", icon: "exclamationmark.triangle.fill", tone: .amber)
        }
      }

      if connection.pendingCoverage == .unavailable {
        Text("Issuer sends posted activity only — add holds manually so your daily allowance stays current.")
          .font(.caption)
          .foregroundStyle(CoastalPalette.inkSecondary)
          .fixedSize(horizontal: false, vertical: true)
      }

      if needsAttention || connection.pendingCoverage == .unavailable || connection.source == .appleCardImport {
        Divider()
        BankFlowLayout(horizontalSpacing: 8, verticalSpacing: 8) {
          if needsAttention {
            Button {
              store.reconnectBank(connectionID: connection.id)
            } label: {
              Label("Reconnect", systemImage: "arrow.clockwise")
            }
            .buttonStyle(CoastalPrimaryButtonStyle(tint: CoastalPalette.beaconAmber, compact: useCompactButtons))
          }

          if connection.pendingCoverage == .unavailable {
            Button {
              store.activeSheet = .manualHold(connection.card ?? .capitalOne)
            } label: {
              Label("Add manual hold", systemImage: "clock.badge.plus")
            }
            .buttonStyle(CoastalSecondaryButtonStyle(compact: useCompactButtons))
          }

          if connection.source == .appleCardImport {
            Button {
              store.activeSheet = .appleCardImport
            } label: {
              Label("Import statement", systemImage: "square.and.arrow.down")
            }
            .buttonStyle(CoastalSecondaryButtonStyle(compact: useCompactButtons))
          }
        }
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .ledgerCard(borderColor: borderTint)
  }

  private func sourceBadgeLabel(_ source: BankSource) -> String {
    switch source {
    case .simpleFIN: "SimpleFIN · Simulated"
    case .appleCardImport: "Apple Card Import"
    case .manual: "Manual"
    }
  }

  private func pendingCoverageIcon(_ coverage: PendingCoverage) -> String {
    switch coverage {
    case .supported: "clock.badge.checkmark"
    case .unavailable: "clock.badge.exclamationmark"
    case .importOnly: "square.and.arrow.down"
    }
  }

  private func pendingCoverageTone(_ coverage: PendingCoverage) -> CoastalBadge.Tone {
    switch coverage {
    case .supported: .teal
    case .unavailable: .amber
    case .importOnly: .blue
    }
  }

  private func connectionAccent(_ connection: BankConnection) -> Color {
    if connection.health == .needsReconnect { return CoastalPalette.beaconAmber }
    if connection.source == .appleCardImport { return CoastalPalette.atlanticBlue }
    return CoastalPalette.fjordTeal
  }

  private func connectionTint(_ connection: BankConnection) -> Color {
    if connection.health == .needsReconnect { return CoastalPalette.amberTint }
    if connection.source == .appleCardImport { return CoastalPalette.blueTint }
    return CoastalPalette.surfaceTint
  }

  private func connectionStatusDotColor(_ connection: BankConnection) -> Color {
    switch connection.health {
    case .connected: CoastalPalette.fjordTeal
    case .needsReconnect: CoastalPalette.beaconAmber
    case .disconnected: CoastalPalette.cliffCrimson
    }
  }

  // MARK: - 2. Next Bank Feed Event & Sandbox Controls

  private var feedSimulatorSection: some View {
    let phase = store.plan.phase
    let steps: [(number: Int, title: String, detail: String)] = [
      (1, "$80 pending dinner", "Marriott AMEX · 50/50"),
      (2, "$96 posted w/ tip", "Replaces hold cleanly"),
      (3, "$186.50 groceries", "Matches Dec 20 reserve"),
      (4, "Duplicate replay", "Idempotent feed check"),
    ]

    return VStack(alignment: .leading, spacing: 14) {
      HStack(alignment: .center, spacing: 10) {
        VStack(alignment: .leading, spacing: 2) {
          HStack(spacing: 8) {
            Text("Next bank feed event")
              .font(.headline.weight(.semibold))
              .foregroundStyle(CoastalPalette.ink)
            CoastalBadge(
              phase >= 3 ? "Feed complete" : "Step \(phase + 1) of 4",
              icon: phase >= 3 ? "checkmark.circle.fill" : "waveform.path",
              tone: phase >= 3 ? .teal : .coral
            )
          }
          Text(nextPhaseDescription(phase))
            .font(.subheadline)
            .foregroundStyle(CoastalPalette.inkSecondary)
            .fixedSize(horizontal: false, vertical: true)
        }

        if !isCompact {
          Spacer(minLength: 10)
          Button {
            store.runNextSyncStep()
          } label: {
            Label(
              phase >= 3 ? "Replay duplicate check" : "Run next update",
              systemImage: phase >= 3 ? "arrow.clockwise.circle" : "play.fill"
            )
          }
          .buttonStyle(CoastalPrimaryButtonStyle(tint: phase >= 3 ? CoastalPalette.fjordTeal : CoastalPalette.puffinCoral))
        }
      }

      if isCompact {
        Button {
          store.runNextSyncStep()
        } label: {
          Label(
            phase >= 3 ? "Replay duplicate check" : "Run next update",
            systemImage: phase >= 3 ? "arrow.clockwise.circle" : "play.fill"
          )
          .frame(maxWidth: .infinity)
        }
        .buttonStyle(CoastalPrimaryButtonStyle(tint: phase >= 3 ? CoastalPalette.fjordTeal : CoastalPalette.puffinCoral))
      }

      LazyVGrid(
        columns: [GridItem(.adaptive(minimum: isCompact ? 145 : 190), spacing: 10)],
        spacing: 10
      ) {
        ForEach(steps, id: \.number) { step in
          let stepIndex = step.number - 1
          let isDone = stepIndex < phase
          let isCurrent = (phase < 3 && stepIndex == phase) || (phase >= 3 && stepIndex == 3)
          feedStepCell(
            number: step.number,
            title: step.title,
            detail: step.detail,
            isDone: isDone,
            isCurrent: isCurrent
          )
        }
      }

      Divider()

      VStack(alignment: .leading, spacing: 8) {
        Text("Simulate edge cases")
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(CoastalPalette.ink)

        BankFlowLayout(horizontalSpacing: 8, verticalSpacing: 8) {
          Button {
            store.activeSheet = .simulateRefund(.chase)
          } label: {
            Label("Simulate refund", systemImage: "arrow.uturn.backward.circle")
          }
          .buttonStyle(CoastalSecondaryButtonStyle(compact: useCompactButtons))

          Button {
            store.activeSheet = .manualHold(.capitalOne)
          } label: {
            Label("Manual hold", systemImage: "clock.badge.plus")
          }
          .buttonStyle(CoastalSecondaryButtonStyle(compact: useCompactButtons))

          Button {
            store.activeSheet = .appleCardImport
          } label: {
            Label("Import Apple Card", systemImage: "creditcard.and.123")
          }
          .buttonStyle(CoastalSecondaryButtonStyle(compact: useCompactButtons))

          Button {
            store.runNextSyncStep()
          } label: {
            Label("Replay duplicate check", systemImage: "checkmark.shield")
          }
          .buttonStyle(CoastalSecondaryButtonStyle(compact: useCompactButtons))
          .disabled(phase < 3)
          .opacity(phase < 3 ? 0.5 : 1.0)
        }

        if phase < 3 {
          Text("Run the 3 sample feed steps first to unlock duplicate replay verification.")
            .font(.caption)
            .foregroundStyle(CoastalPalette.inkTertiary)
        }
      }
    }
    .ledgerCard()
  }

  private func feedStepCell(
    number: Int,
    title: String,
    detail: String,
    isDone: Bool,
    isCurrent: Bool
  ) -> some View {
    let bgColor: Color =
      isDone
      ? CoastalPalette.surfaceTint
      : isCurrent ? CoastalPalette.warmTint : CoastalPalette.surfaceSecondary
    let badgeColor: Color =
      isDone
      ? CoastalPalette.fjordTeal
      : isCurrent ? CoastalPalette.puffinCoral : CoastalPalette.inkTertiary

    return HStack(alignment: .top, spacing: 8) {
      ZStack {
        Circle()
          .fill(badgeColor.opacity(isDone || isCurrent ? 1.0 : 0.22))
          .frame(width: 22, height: 22)
        if isDone {
          Image(systemName: "checkmark")
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(Color.white)
        } else {
          Text("\(number)")
            .font(.system(size: 11, weight: .bold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(isCurrent ? Color.white : CoastalPalette.inkSecondary)
        }
      }
      .padding(.top, 1)

      VStack(alignment: .leading, spacing: 2) {
        Text(title)
          .font(.caption.weight(.semibold))
          .foregroundStyle(CoastalPalette.ink)
          .lineLimit(1)
        Text(detail)
          .font(.caption2)
          .foregroundStyle(CoastalPalette.inkSecondary)
          .lineLimit(2)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, 10)
    .padding(.vertical, 9)
    .background(bgColor, in: RoundedRectangle(cornerRadius: CoastalMetrics.controlRadius, style: .continuous))
  }

  private func nextPhaseDescription(_ phase: Int) -> String {
    switch phase {
    case 0:
      return "Next update adds an $80.00 pending dinner on Marriott AMEX Business using the 50/50 card rule."
    case 1:
      return "Next update replaces the $80.00 hold with the $96.00 final bill with tip without double counting."
    case 2:
      return "Next update posts $186.50 Groceries on Chase and releases the $200.00 Dec 20 reserve (+$13.50 freed)."
    default:
      return "Sample feed complete. Replaying the feed verifies duplicate prevention leaves all totals unchanged."
    }
  }

  // MARK: - 3. Uncertain Match Review Queue

  private var uncertainMatchQueueSection: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(alignment: .center, spacing: 12) {
        PuffinMascotView(state: .needsReview, size: 52, interactive: true)
        VStack(alignment: .leading, spacing: 2) {
          HStack(spacing: 8) {
            Text("Needs match review")
              .font(.title3.weight(.bold))
              .foregroundStyle(CoastalPalette.ink)
              .accessibilityAddTraits(.isHeader)
            CoastalBadge(
              "\(pendingMatches.count) waiting",
              icon: "exclamationmark.circle.fill",
              tone: .amber
            )
          }
          Text("Uncertain imports wait for your confirmation so reserves are never wrongly matched or double counted.")
            .font(.subheadline)
            .foregroundStyle(CoastalPalette.inkSecondary)
            .fixedSize(horizontal: false, vertical: true)
        }
      }

      ForEach(pendingMatches) { match in
        uncertainMatchCard(match)
      }
    }
  }

  private func uncertainMatchCard(_ match: UncertainMatch) -> some View {
    let delta = match.amountDelta
    let deltaText: String = {
      if delta < 0 { return "-\(abs(delta).usd) vs reserve" }
      if delta > 0 { return "+\(delta.usd) vs reserve" }
      return "Exact reserve match"
    }()

    return VStack(alignment: .leading, spacing: 12) {
      HStack(alignment: .top, spacing: 12) {
        VStack(alignment: .leading, spacing: 4) {
          Text(match.merchant)
            .font(.headline.weight(.semibold))
            .foregroundStyle(CoastalPalette.ink)
          BankFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
            CoastalBadge(match.card.rawValue, icon: "creditcard", tone: .neutral)
            CoastalBadge(match.date.brief, icon: "calendar", tone: .neutral)
          }
        }
        Spacer(minLength: 8)
        CoastalMoneyText(match.amount, size: 20, weight: .bold)
      }

      VStack(alignment: .leading, spacing: 6) {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
          Image(systemName: "link.circle.fill")
            .font(.subheadline)
            .foregroundStyle(CoastalPalette.beaconAmber)
            .accessibilityHidden(true)
          Text("Candidate reserve: \(match.candidateRuleName) · \(match.candidateDate.brief) · \(match.candidateAmount.usd)")
            .font(.subheadline.weight(.medium))
            .monospacedDigit()
            .foregroundStyle(CoastalPalette.ink)
          Spacer(minLength: 6)
          if !isCompact {
            CoastalBadge(deltaText, tone: delta <= 0 ? .teal : .amber)
          }
        }

        if isCompact {
          CoastalBadge(deltaText, tone: delta <= 0 ? .teal : .amber)
        }

        Text(match.confidenceNote)
          .font(.caption)
          .monospacedDigit()
          .foregroundStyle(CoastalPalette.inkSecondary)
      }
      .padding(.horizontal, 12)
      .padding(.vertical, 10)
      .background(
        CoastalPalette.amberTint,
        in: RoundedRectangle(cornerRadius: CoastalMetrics.controlRadius, style: .continuous)
      )

      BankFlowLayout(horizontalSpacing: 8, verticalSpacing: 8) {
        Button {
          store.resolveUncertainMatch(matchID: match.id, asMatch: true)
        } label: {
          Label("Match to reserve", systemImage: "checkmark.circle.fill")
        }
        .buttonStyle(CoastalPrimaryButtonStyle(tint: CoastalPalette.fjordTeal, compact: useCompactButtons))

        Button {
          store.resolveUncertainMatch(matchID: match.id, asMatch: false)
        } label: {
          Label("Keep unplanned", systemImage: "plus.circle")
        }
        .buttonStyle(CoastalSecondaryButtonStyle(compact: useCompactButtons))

        Button {
          store.dismissUncertainMatch(matchID: match.id)
        } label: {
          Text("Dismiss")
            .font(.subheadline.weight(.medium))
            .foregroundStyle(CoastalPalette.inkSecondary)
            .padding(.horizontal, 12)
            .frame(minHeight: touchMinHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
      }
    }
    .ledgerCard(borderColor: CoastalPalette.beaconAmber.opacity(0.45))
  }

  // MARK: - 4. Card Balances Ledger

  private var cardBalancesSection: some View {
    VStack(alignment: .leading, spacing: 12) {
      CoastalSectionHeader(
        "Card balances",
        subtitle: "Dec 18 opening totals plus simulated posted and pending activity."
      ) {
        Button {
          store.navigate(to: .today)
        } label: {
          HStack(spacing: 4) {
            Text("Remaining \(store.plan.remaining.usd)")
              .font(.subheadline.weight(.semibold))
              .monospacedDigit()
            Image(systemName: "chevron.right")
              .font(.caption.weight(.semibold))
          }
          .foregroundStyle(CoastalPalette.fjordTeal)
          .frame(minHeight: touchMinHeight)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
      }

      VStack(alignment: .leading, spacing: 0) {
        if isCompact {
          compactCardBalancesList
        } else {
          regularCardBalancesTable
        }

        Divider()
          .padding(.vertical, 12)

        VStack(spacing: 10) {
          CoastalKeyValueRow(
            "Your share including pending",
            cents: store.plan.spent,
            detail: "Includes all opening balances and your share of new charges",
            strong: true
          )
          CoastalKeyValueRow(
            "Other members' share of new charges",
            cents: store.plan.split,
            detail: store.plan.isSolo ? "Personal budget mode" : "Tracked separately in Shared Tab"
          )
        }
      }
      .ledgerCard()
    }
  }

  private var regularCardBalancesTable: some View {
    VStack(spacing: 0) {
      HStack(spacing: 12) {
        Text("Card")
          .frame(maxWidth: .infinity, alignment: .leading)
        Text("Posted")
          .frame(width: 104, alignment: .trailing)
        Text("Pending")
          .frame(width: 124, alignment: .trailing)
        Text("Incl. holds")
          .frame(width: 112, alignment: .trailing)
      }
      .font(.caption.weight(.semibold))
      .foregroundStyle(CoastalPalette.inkTertiary)
      .padding(.bottom, 10)

      ForEach(Card.allCases) { card in
        let posted = store.plan.posted(card)
        let pending = store.plan.pending(card)
        let total = posted + pending

        Divider()

        HStack(spacing: 12) {
          HStack(spacing: 8) {
            Text(card.rawValue)
              .font(.subheadline.weight(.medium))
              .foregroundStyle(CoastalPalette.ink)
            if let split = store.plan.cardSplits[card], !store.plan.isSolo {
              Button {
                store.activeSheet = .split(card)
              } label: {
                CoastalBadge(split.title(store.plan.members), icon: "person.2", tone: .indigo)
                  .frame(minHeight: touchMinHeight)
                  .contentShape(Rectangle())
              }
              .buttonStyle(.plain)
              .accessibilityLabel("Edit auto-split for \(card.rawValue)")
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)

          CoastalMoneyText(posted, size: 14, weight: .regular, color: CoastalPalette.inkSecondary)
            .frame(width: 104, alignment: .trailing)

          pendingCellText(card: card, pending: pending)
            .frame(width: 124, alignment: .trailing)

          CoastalMoneyText(total, size: 15, weight: .bold)
            .frame(width: 112, alignment: .trailing)
        }
        .padding(.vertical, 10)
      }
    }
  }

  private var compactCardBalancesList: some View {
    VStack(spacing: 0) {
      ForEach(Array(Card.allCases.enumerated()), id: \.element.id) { index, card in
        let posted = store.plan.posted(card)
        let pending = store.plan.pending(card)
        let total = posted + pending

        if index > 0 {
          Divider()
        }

        VStack(alignment: .leading, spacing: 6) {
          HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(card.rawValue)
              .font(.subheadline.weight(.semibold))
              .foregroundStyle(CoastalPalette.ink)
            if let split = store.plan.cardSplits[card], !store.plan.isSolo {
              CoastalBadge(split.title(store.plan.members), icon: "person.2", tone: .indigo)
            }
            Spacer(minLength: 6)
            CoastalMoneyText(total, size: 16, weight: .bold)
          }

          HStack(spacing: 10) {
            Text("Posted \(posted.usd)")
              .font(.caption)
              .monospacedDigit()
              .foregroundStyle(CoastalPalette.inkSecondary)

            Text("·")
              .font(.caption)
              .foregroundStyle(CoastalPalette.inkTertiary)

            if card == .capitalOne {
              if pending > 0 {
                Text("Manual hold \(pending.usd)")
                  .font(.caption.weight(.medium))
                  .monospacedDigit()
                  .foregroundStyle(CoastalPalette.beaconAmber)
              } else {
                Text("Pending unavailable")
                  .font(.caption.weight(.medium))
                  .foregroundStyle(CoastalPalette.beaconAmber)
              }
            } else {
              Text("Pending \(pending.usd)")
                .font(.caption.weight(pending > 0 ? .semibold : .regular))
                .monospacedDigit()
                .foregroundStyle(pending > 0 ? CoastalPalette.beaconAmber : CoastalPalette.inkSecondary)
            }
          }
        }
        .padding(.vertical, 10)
      }
    }
  }

  @ViewBuilder
  private func pendingCellText(card: Card, pending: Int) -> some View {
    if card == .capitalOne {
      if pending > 0 {
        Text("\(pending.usd) · manual")
          .font(.caption.weight(.semibold))
          .monospacedDigit()
          .foregroundStyle(CoastalPalette.beaconAmber)
      } else {
        Text("Unavailable")
          .font(.caption.weight(.semibold))
          .foregroundStyle(CoastalPalette.beaconAmber)
      }
    } else if pending > 0 {
      CoastalMoneyText(pending, size: 14, weight: .semibold, color: CoastalPalette.beaconAmber)
    } else {
      CoastalMoneyText(0, size: 14, weight: .regular, color: CoastalPalette.inkTertiary)
    }
  }

  // MARK: - 5. Recent Activity Stream

  private var recentActivitySection: some View {
    VStack(alignment: .leading, spacing: 12) {
      CoastalSectionHeader(
        "Recent activity",
        subtitle: "Pending holds, posted charges, refunds, and receipt splits."
      ) {
        Button {
          store.activeSheet = .charge(store.plan.newCharge())
        } label: {
          Label("Add charge", systemImage: "plus")
        }
        .buttonStyle(CoastalSecondaryButtonStyle(compact: useCompactButtons))
      }

      if store.plan.charges.isEmpty {
        VStack(spacing: 10) {
          CoastalEmptyState(
            icon: "creditcard",
            title: "No simulated card activity yet",
            message: "Run a simulated bank update to test pending holds, tip adjustments, and reserve matching — or log a charge manually.",
            actionTitle: "Run simulated bank update"
          ) {
            store.runNextSyncStep()
          }

          Button {
            store.activeSheet = .charge(store.plan.newCharge())
          } label: {
            Label("Add charge manually", systemImage: "plus")
          }
          .buttonStyle(CoastalSecondaryButtonStyle())
          .padding(.bottom, 16)
        }
        .ledgerCard(padding: 8)
      } else {
        VStack(spacing: 0) {
          ForEach(Array(store.plan.charges.enumerated()), id: \.element.id) { index, charge in
            if index > 0 {
              Divider()
                .padding(.horizontal, CoastalMetrics.cardPadding)
            }
            chargeRow(charge)
          }
        }
        .ledgerCard(padding: 0)
      }
    }
  }

  private func chargeRow(_ charge: Charge) -> some View {
    let isRefund = charge.amount < 0
    let breakdown = memberBreakdown(for: charge)

    return VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .top, spacing: 12) {
        VStack(alignment: .leading, spacing: 6) {
          Text(charge.name)
            .font(.headline.weight(.semibold))
            .foregroundStyle(CoastalPalette.ink)

          BankFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
            CoastalBadge(charge.card.rawValue, icon: "creditcard", tone: .neutral)

            if isRefund {
              CoastalBadge("Refund", icon: "arrow.uturn.backward", tone: .blue)
            } else if charge.pending {
              CoastalBadge("Pending", icon: "clock.fill", tone: .amber)
            } else {
              CoastalBadge("Posted", icon: "checkmark.circle.fill", tone: .teal)
            }

            if !charge.items.isEmpty {
              CoastalBadge("Itemized (\(charge.items.count))", icon: "list.bullet.rectangle", tone: .indigo)
            } else if charge.autoSplit {
              CoastalBadge("Auto-split", icon: "person.2.fill", tone: .indigo)
            } else if charge.overrideShare != nil {
              CoastalBadge("Manual override", icon: "slider.horizontal.3", tone: .coral)
            }

            if charge.match != nil {
              CoastalBadge("Matched to plan", icon: "link", tone: .teal)
            }
          }
        }

        Spacer(minLength: 8)

        CoastalMoneyText(
          charge.amount,
          size: 18,
          weight: .bold,
          color: isRefund ? CoastalPalette.atlanticBlue : CoastalPalette.ink
        )
      }

      HStack(alignment: .center, spacing: 10) {
        Text(breakdown)
          .font(.caption.weight(.medium))
          .monospacedDigit()
          .foregroundStyle(CoastalPalette.inkSecondary)

        if !isCompact {
          Spacer(minLength: 8)
          chargeActions(charge)
        }
      }

      if isCompact {
        chargeActions(charge)
      }
    }
    .padding(CoastalMetrics.cardPadding)
  }

  private func memberBreakdown(for charge: Charge) -> String {
    let parts = store.plan.members.compactMap { member -> String? in
      let shareAmount = charge.allocations[member.id] ?? 0
      if shareAmount == 0 && member.id != Member.owner { return nil }
      return "\(member.name) \(shareAmount.usd)"
    }
    if parts.isEmpty {
      return "You \(charge.mine.usd)"
    }
    return parts.joined(separator: " · ")
  }

  private func chargeActions(_ charge: Charge) -> some View {
    BankFlowLayout(horizontalSpacing: 8, verticalSpacing: 8) {
      if charge.pending {
        Button {
          store.activeSheet = .adjustHold(charge)
        } label: {
          Label("Adjust hold", systemImage: "slider.horizontal.3")
        }
        .buttonStyle(CoastalSecondaryButtonStyle(compact: useCompactButtons))

        Button {
          store.dropPendingHold(chargeID: charge.id)
        } label: {
          HStack(spacing: 4) {
            Image(systemName: "trash")
              .font(.caption.weight(.semibold))
            Text("Drop hold")
              .font(useCompactButtons ? .caption.weight(.semibold) : .subheadline.weight(.semibold))
          }
          .foregroundStyle(CoastalPalette.cliffCrimson)
          .padding(.horizontal, useCompactButtons ? 10 : 14)
          .frame(minHeight: touchMinHeight)
          .background(CoastalPalette.crimsonTint, in: Capsule(style: .continuous))
          .overlay(
            Capsule(style: .continuous)
              .strokeBorder(CoastalPalette.cliffCrimson.opacity(0.24), lineWidth: 1)
          )
        }
        .buttonStyle(.plain)
      }

      Button {
        store.activeSheet = .receipt(charge.id)
      } label: {
        Label(
          charge.items.isEmpty ? "Itemize" : "Items (\(charge.items.count))",
          systemImage: "doc.viewfinder"
        )
      }
      .buttonStyle(CoastalSecondaryButtonStyle(compact: useCompactButtons))

      Button {
        store.activeSheet = .charge(charge)
      } label: {
        Label("Edit", systemImage: "pencil")
      }
      .buttonStyle(CoastalSecondaryButtonStyle(compact: useCompactButtons))
    }
  }

  // MARK: - 6. Collapsible Sync Activity Log

  private var syncLogSection: some View {
    DisclosureGroup(isExpanded: $syncLogExpanded) {
      VStack(alignment: .leading, spacing: 0) {
        Text("All entries reflect local simulation events. No live bank credentials or network transfers are performed.")
          .font(.caption)
          .foregroundStyle(CoastalPalette.inkTertiary)
          .padding(.top, 10)
          .padding(.bottom, 12)

        ForEach(Array(store.syncLogs.enumerated()), id: \.element.id) { index, entry in
          if index > 0 {
            Divider()
          }
          VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
              CoastalBadge(
                entry.source.shortTitle,
                icon: entry.source.icon,
                tone: entry.source == .appleCardImport
                  ? .blue
                  : entry.source == .simpleFIN ? .teal : .neutral
              )
              Text(entry.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(CoastalPalette.ink)
              Spacer(minLength: 8)
              Text(entry.timestamp.brief)
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(CoastalPalette.inkTertiary)
            }

            Text(entry.detail)
              .font(.caption)
              .foregroundStyle(CoastalPalette.inkSecondary)
              .fixedSize(horizontal: false, vertical: true)
          }
          .padding(.vertical, 10)
        }
      }
    } label: {
      HStack(spacing: 8) {
        Image(systemName: "clock.arrow.circlepath")
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(CoastalPalette.fjordTeal)
        Text("Recent sync log (\(store.syncLogs.count))")
          .font(.headline.weight(.semibold))
          .foregroundStyle(CoastalPalette.ink)
        Spacer(minLength: 8)
        CoastalBadge("Local log", tone: .neutral)
      }
      .frame(minHeight: touchMinHeight)
      .contentShape(Rectangle())
    }
    .tint(CoastalPalette.inkSecondary)
    .ledgerCard()
  }
}

// MARK: - Responsive Wrapping Flow Layout

private struct BankFlowLayout: Layout {
  var horizontalSpacing: CGFloat = 8
  var verticalSpacing: CGFloat = 8

  func sizeThatFits(
    proposal: ProposedViewSize,
    subviews: Subviews,
    cache: inout ()
  ) -> CGSize {
    let maxWidth = proposal.width ?? .infinity
    let rows = arrangeRows(maxWidth: maxWidth, subviews: subviews)
    let width: CGFloat
    if maxWidth.isFinite {
      width = maxWidth
    } else {
      width = rows.map(\.width).max() ?? 0
    }
    let height = rows.reduce(CGFloat(0)) { partial, row in
      partial + row.height
    } + CGFloat(max(0, rows.count - 1)) * verticalSpacing
    return CGSize(width: width, height: height)
  }

  func placeSubviews(
    in bounds: CGRect,
    proposal: ProposedViewSize,
    subviews: Subviews,
    cache: inout ()
  ) {
    let rows = arrangeRows(maxWidth: bounds.width, subviews: subviews)
    var y = bounds.minY
    for row in rows {
      var x = bounds.minX
      for item in row.items {
        let itemY = y + (row.height - item.size.height) / 2
        item.subview.place(
          at: CGPoint(x: x, y: itemY),
          proposal: ProposedViewSize(width: item.size.width, height: item.size.height)
        )
        x += item.size.width + horizontalSpacing
      }
      y += row.height + verticalSpacing
    }
  }

  private struct RowItem {
    let subview: LayoutSubview
    let size: CGSize
  }

  private struct Row {
    var items: [RowItem] = []
    var width: CGFloat = 0
    var height: CGFloat = 0
  }

  private func arrangeRows(maxWidth: CGFloat, subviews: Subviews) -> [Row] {
    var rows: [Row] = []
    var current = Row()

    for subview in subviews {
      let size = subview.sizeThatFits(
        ProposedViewSize(width: maxWidth.isFinite ? maxWidth : nil, height: nil)
      )
      let addedWidth = current.items.isEmpty ? size.width : horizontalSpacing + size.width
      if !current.items.isEmpty && current.width + addedWidth > maxWidth {
        rows.append(current)
        current = Row(items: [RowItem(subview: subview, size: size)], width: size.width, height: size.height)
      } else {
        current.items.append(RowItem(subview: subview, size: size))
        current.width += addedWidth
        current.height = max(current.height, size.height)
      }
    }
    if !current.items.isEmpty {
      rows.append(current)
    }
    return rows
  }
}
