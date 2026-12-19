import Charts
import SwiftUI

struct TodayView: View {
  @EnvironmentObject var store: AppStore
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  #if os(iOS)
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass
  #endif

  @State private var showQuickSpend = false
  @State private var quickSpendCents = 0
  @State private var containerWidth: CGFloat = 900

  private var isCompact: Bool {
    #if os(iOS)
    return horizontalSizeClass == .compact
    #else
    return false
    #endif
  }

  private var useNarrowLayout: Bool {
    isCompact || containerWidth < 720
  }

  private var diag: ShortfallDiagnostic {
    store.shortfallDiagnostic
  }

  private var showAttentionStrip: Bool {
    store.attentionCount > 0 || store.pendingChargesCount > 0 || store.pendingSuggestionsCount > 0
  }

  private var dinnerPostedAt96: Bool {
    store.plan.charges.contains { $0.id == store.plan.meal && !$0.pending && $0.amount == 9600 }
  }

  private var weekendPercentBinding: Binding<Double> {
    Binding(
      get: { Double(store.plan.weekendPercent) },
      set: { newValue in
        let stepped = Int((newValue / 5.0).rounded()) * 5
        store.plan.weekendPercent = min(100, max(0, stepped))
      }
    )
  }

  var body: some View {
    VStack(alignment: .leading, spacing: CoastalMetrics.sectionSpacing) {
      ritualHeader
      twoAnswersGrid

      if showAttentionStrip {
        needsAttentionStrip
      }

      spendingAndSharedSplit
      guidedScenariosDeck
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(
      GeometryReader { geo in
        Color.clear
          .onAppear { containerWidth = geo.size.width }
          .onChange(of: geo.size.width) { _, width in
            if width > 0 { containerWidth = width }
          }
      }
    )
  }

  // MARK: - 1. Top Ritual Header & Pip Companion

  private var ritualHeader: some View {
    VStack(alignment: .leading, spacing: 14) {
      if useNarrowLayout {
        VStack(alignment: .leading, spacing: 10) {
          HStack(alignment: .center, spacing: 10) {
            Text("Friday, December 18")
              .font(.title2.weight(.bold))
              .foregroundStyle(CoastalPalette.ink)
              .lineLimit(1)
              .minimumScaleFactor(0.85)
            Spacer(minLength: 8)
            Button("Edit plan…") {
              store.activeSheet = .budget
            }
            .buttonStyle(CoastalSecondaryButtonStyle(compact: true))
          }
          statusBadgesRow
        }
      } else {
        HStack(alignment: .center, spacing: 12) {
          Text("Friday, December 18")
            .font(.title.weight(.bold))
            .foregroundStyle(CoastalPalette.ink)
            .fixedSize(horizontal: true, vertical: false)
          statusBadgesRow
          Spacer(minLength: 12)
          Button("Edit plan…") {
            store.activeSheet = .budget
          }
          .buttonStyle(CoastalSecondaryButtonStyle(compact: true))
        }
      }

      let cta = companionCTA
      PuffinCompanionCard(
        state: PuffinState(mood: store.puffinMood),
        headline: companionHeadline,
        message: store.puffinMessage,
        actionTitle: cta.title,
        actionIcon: cta.icon,
        onAction: cta.action,
        onMascotTap: {
          store.triggerCelebration()
        },
        compact: useNarrowLayout
      )
    }
  }

  private var statusBadgesRow: some View {
    HStack(spacing: 6) {
      CoastalBadge("Dec 18 snapshot", icon: "calendar", tone: .neutral)
      CoastalBadge("Simulated feed", icon: "waveform.path.ecg", tone: .teal)
    }
  }

  private var companionHeadline: String {
    switch store.puffinMood {
    case .calmWaters: "Calm waters"
    case .watchfulTide: "Watchful tide ahead"
    case .jugglingHold: "Tracking pending holds"
    case .underBudgetCatch: "Under-budget catch"
    case .needsReview: "Quick review waiting"
    case .overBudget: "Spending cap exceeded"
    case .settled: "All settled up"
    }
  }

  private var companionCTA: (title: String, icon: String, action: () -> Void) {
    if diag.hasShortfall {
      return (
        "Model \(diag.shortfallAmount.usd) transfer",
        "arrow.left.arrow.right",
        { store.modelCoverShortfall() }
      )
    }
    if store.plan.remaining < 0 {
      return (
        "Review planned",
        "repeat",
        { store.navigate(to: .planned) }
      )
    }
    if store.unresolvedMatchesCount > 0 {
      return (
        "Review matches",
        "checklist",
        { store.navigate(to: .activity) }
      )
    }
    if store.needsReconnectCount > 0 {
      return (
        "Check connections",
        "building.columns",
        { store.navigate(to: .activity) }
      )
    }
    return (
      "Simulate bank update",
      "arrow.triangle.2.circlepath",
      { store.runNextSyncStep() }
    )
  }

  // MARK: - 2. The "Two Answers" Hero Grid

  @ViewBuilder
  private var twoAnswersGrid: some View {
    if useNarrowLayout {
      VStack(spacing: 16) {
        allowanceStageCard
        checkingTideCard
      }
    } else {
      HStack(alignment: .top, spacing: 16) {
        allowanceStageCard
          .frame(maxWidth: .infinity, alignment: .topLeading)
        checkingTideCard
          .frame(maxWidth: .infinity, alignment: .topLeading)
      }
    }
  }

  // MARK: Card A — "What can I spend?" (Allowance Stage)

  private var allowanceStageCard: some View {
    CoastalSurface {
      VStack(alignment: .leading, spacing: 14) {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
          Text("What can I spend?")
            .font(.headline.weight(.bold))
            .foregroundStyle(CoastalPalette.ink)
          Spacer(minLength: 6)
          CoastalBadge(
            store.excludeToday ? "Numbers mode" : "Includes today",
            icon: store.excludeToday ? "calendar.badge.clock" : "calendar",
            tone: store.excludeToday ? .teal : .blue
          )
        }

        // Hero Today Allowance
        VStack(alignment: .leading, spacing: 6) {
          HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
              Text("Today")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(CoastalPalette.inkSecondary)

              CoastalMoneyText(
                store.todayAllowance,
                size: isCompact ? 34 : 38,
                weight: .bold,
                colored: true,
                dimCents: true
              )
              .contentTransition(.numericText(value: Double(store.todayAllowance)))
              .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: store.todayAllowance)
            }

            Spacer(minLength: 8)

            Button {
              withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) {
                showQuickSpend.toggle()
              }
            } label: {
              HStack(spacing: 5) {
                Image(systemName: showQuickSpend ? "xmark" : "plus")
                  .font(.system(size: 11, weight: .bold))
                Text(showQuickSpend ? "Close" : "Log today spend")
                  .lineLimit(1)
              }
            }
            .buttonStyle(CoastalSecondaryButtonStyle(compact: true))
          }

          HStack(spacing: 8) {
            if store.todaySpentCents > 0 {
              Text("Spent \(store.todaySpentCents.usd) of \(store.todayTarget.usd) today")
                .font(.caption.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(
                  store.todayAllowance < 0 ? CoastalPalette.cliffCrimson : CoastalPalette.inkSecondary
                )
              Button("Clear") {
                store.clearTodaySpend()
              }
              .font(.caption.weight(.semibold))
              .foregroundStyle(CoastalPalette.fjordTeal)
              .buttonStyle(.plain)
            } else {
              Text(
                store.excludeToday
                  ? "Tracked separately from tomorrow–\(store.plan.end.brief)."
                  : "Drawn from your \(store.effectiveDaysCount)-day plan through \(store.plan.end.brief)."
              )
              .font(.caption)
              .foregroundStyle(CoastalPalette.inkTertiary)
            }
          }
        }

        if showQuickSpend {
          quickSpendTray
            .transition(.opacity.combined(with: .move(edge: .top)))
        }

        Divider()
          .overlay(CoastalPalette.hairline)

        // Weekday / Weekend / Daily Average Breakdown
        allowanceBreakdownRow

        Divider()
          .overlay(CoastalPalette.hairline)

        // Live Inline Controls
        VStack(alignment: .leading, spacing: 10) {
          VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
              Text("Weekend share")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(CoastalPalette.ink)
              Spacer(minLength: 8)
              Text(
                "\(100 - store.plan.weekendPercent)% weekday · \(store.plan.weekendPercent)% weekend"
              )
              .font(.caption.weight(.semibold))
              .monospacedDigit()
              .foregroundStyle(CoastalPalette.fjordTeal)
            }

            Slider(value: weekendPercentBinding, in: 0...100, step: 5)
              .tint(CoastalPalette.fjordTeal)
              .accessibilityLabel("Weekend share percentage")
              .accessibilityValue("\(store.plan.weekendPercent) percent")
          }

          VStack(alignment: .leading, spacing: 3) {
            Toggle(isOn: $store.excludeToday) {
              Text("Exclude today (Numbers mode)")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(CoastalPalette.ink)
            }
            .toggleStyle(.switch)
            .tint(CoastalPalette.fjordTeal)

            Text(
              store.excludeToday
                ? "Today's spend stays separate so tomorrow's allowance doesn't shift mid-day."
                : "Today counts inside the remaining \(store.effectiveDaysCount) days through \(store.plan.end.brief)."
            )
            .font(.caption)
            .foregroundStyle(CoastalPalette.inkTertiary)
            .fixedSize(horizontal: false, vertical: true)
          }
        }
      }
    }
  }

  private var quickSpendTray: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 8) {
        Text("Quick log")
          .font(.caption.weight(.semibold))
          .foregroundStyle(CoastalPalette.inkSecondary)

        ForEach([1000, 2500, 5000], id: \.self) { amount in
          Button("+\(amount / 100)") {
            store.addTodaySpend(amount)
          }
          .buttonStyle(CoastalSecondaryButtonStyle(compact: true))
          .accessibilityLabel("Add \(amount.usd) to today's spend")
        }
        Spacer(minLength: 0)
      }

      HStack(spacing: 8) {
        CoastalAmountField(
          "",
          cents: $quickSpendCents,
          range: 0...500_000,
          accessibilityName: "Custom today spend"
        )
        .frame(maxWidth: 150)

        Button("Add") {
          guard quickSpendCents > 0 else { return }
          store.addTodaySpend(quickSpendCents)
          quickSpendCents = 0
        }
        .buttonStyle(CoastalPrimaryButtonStyle(tint: CoastalPalette.fjordTeal, compact: true))
        .disabled(quickSpendCents <= 0)
      }
    }
    .padding(10)
    .background(
      RoundedRectangle(cornerRadius: CoastalMetrics.controlRadius, style: .continuous)
        .fill(CoastalPalette.surfaceSecondary)
    )
  }

  private var weekendCaption: String {
    let w = store.effectiveWeekendsCount
    if w % 2 == 0 {
      return "\(w / 2) two-day weekends"
    }
    return "\(w) days · 2-day rate"
  }

  @ViewBuilder
  private var allowanceBreakdownRow: some View {
    if isCompact {
      VStack(spacing: 12) {
        HStack(alignment: .top, spacing: 12) {
          allowanceMetricCell(
            title: "Per weekday",
            cents: store.weekdayAllowance,
            caption: "\(store.effectiveWeekdaysCount) weekdays",
            accent: CoastalPalette.fjordTeal
          )
          Divider().overlay(CoastalPalette.hairline)
          allowanceMetricCell(
            title: "Per weekend",
            cents: store.weekendAllowance,
            caption: weekendCaption,
            accent: nil
          )
        }
        Divider().overlay(CoastalPalette.hairline)
        allowanceMetricCell(
          title: "Daily average",
          cents: store.dailyAverage,
          caption: "\(store.effectiveDaysCount) days through \(store.plan.end.brief)",
          accent: nil
        )
      }
    } else {
      HStack(alignment: .top, spacing: 12) {
        allowanceMetricCell(
          title: "Per weekday",
          cents: store.weekdayAllowance,
          caption: "\(store.effectiveWeekdaysCount) weekdays",
          accent: CoastalPalette.fjordTeal
        )
        Divider().overlay(CoastalPalette.hairline)
        allowanceMetricCell(
          title: "Per weekend",
          cents: store.weekendAllowance,
          caption: weekendCaption,
          accent: nil
        )
        Divider().overlay(CoastalPalette.hairline)
        allowanceMetricCell(
          title: "Daily average",
          cents: store.dailyAverage,
          caption: "\(store.effectiveDaysCount) days through \(store.plan.end.brief)",
          accent: nil
        )
      }
      .fixedSize(horizontal: false, vertical: true)
    }
  }

  private func allowanceMetricCell(
    title: String,
    cents: Int,
    caption: String,
    accent: Color?
  ) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(title)
        .font(.caption.weight(.medium))
        .foregroundStyle(CoastalPalette.inkSecondary)
        .lineLimit(1)

      CoastalMoneyText(
        cents,
        size: 20,
        weight: .semibold,
        color: cents < 0 ? CoastalPalette.cliffCrimson : accent,
        dimCents: false
      )
      .contentTransition(.numericText(value: Double(cents)))
      .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: cents)

      Text(caption)
        .font(.caption2)
        .foregroundStyle(CoastalPalette.inkTertiary)
        .lineLimit(2)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
  }

  // MARK: Card B — "Will checking cover bills?" (Checking Tide Stage)

  private var checkingTideCard: some View {
    let low = diag.lowestPoint
    let hasShortfall = diag.hasShortfall

    return CoastalSurface {
      VStack(alignment: .leading, spacing: 14) {
        VStack(alignment: .leading, spacing: 6) {
          HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("Will checking cover bills?")
              .font(.headline.weight(.bold))
              .foregroundStyle(CoastalPalette.ink)
            Spacer(minLength: 6)
            if !diag.positiveSpendingDespiteShortfall {
              CoastalBadge(
                hasShortfall ? "Shortfall ahead" : "Stays positive",
                icon: hasShortfall ? "exclamationmark.triangle.fill" : "checkmark.circle.fill",
                tone: hasShortfall ? .crimson : .teal
              )
            }
          }

          if diag.positiveSpendingDespiteShortfall {
            CoastalBadge(
              "Shortfall despite +\(store.plan.remaining.usd) spending room",
              icon: "exclamationmark.triangle.fill",
              tone: .crimson
            )
          }
        }

        // Key liquidity figures
        HStack(alignment: .top, spacing: 12) {
          VStack(alignment: .leading, spacing: 3) {
            Text(diag.firstNegative != nil ? "Lowest point" : "Lowest balance")
              .font(.caption.weight(.medium))
              .foregroundStyle(CoastalPalette.inkSecondary)
            CoastalMoneyText(
              low.balance,
              size: 24,
              weight: .bold,
              colored: true,
              dimCents: true
            )
            .contentTransition(.numericText(value: Double(low.balance)))
            .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: low.balance)
            Text("On \(low.date.brief)")
              .font(.caption)
              .foregroundStyle(CoastalPalette.inkTertiary)
          }
          .frame(maxWidth: .infinity, alignment: .leading)

          Divider().overlay(CoastalPalette.hairline)

          VStack(alignment: .leading, spacing: 3) {
            Text(diag.causingEntry != nil ? "Causing entry" : "Period ending")
              .font(.caption.weight(.medium))
              .foregroundStyle(CoastalPalette.inkSecondary)
            if let cause = diag.causingEntry {
              Text(cause.name)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(CoastalPalette.ink)
                .lineLimit(1)
              Text("\(cause.effectiveAmount.usd) · ends \(diag.endingBalance.usd)")
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(CoastalPalette.inkTertiary)
                .lineLimit(2)
            } else {
              CoastalMoneyText(
                diag.endingBalance,
                size: 20,
                weight: .semibold,
                colored: true
              )
              .contentTransition(.numericText(value: Double(diag.endingBalance)))
              .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: diag.endingBalance)
              Text("Through \(store.plan.end.brief)")
                .font(.caption)
                .foregroundStyle(CoastalPalette.inkTertiary)
            }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)

        if diag.causingEntry != nil {
          CoastalKeyValueRow(
            "Period ending balance",
            cents: diag.endingBalance,
            detail: "Through \(store.plan.end.brief)",
            colored: true
          )
        }

        // Stepped Checking Tide Chart
        todayCheckingChart
          .frame(height: isCompact ? 124 : 140)

        // Footer quick actions
        HStack(spacing: 8) {
          Button {
            store.focusLow = true
            store.navigate(to: .cashFlow)
          } label: {
            HStack(spacing: 4) {
              Text("Inspect cash flow")
              Image(systemName: "arrow.right")
                .font(.system(size: 10, weight: .semibold))
            }
          }
          .buttonStyle(CoastalSecondaryButtonStyle(compact: true))

          Spacer(minLength: 4)

          if store.plan.buffer > 0 {
            Button("Undo transfer") {
              store.clearExtraTransfer()
            }
            .buttonStyle(CoastalSecondaryButtonStyle(compact: true))
          }

          if hasShortfall {
            Button("Cover \(diag.shortfallAmount.usd)") {
              store.modelCoverShortfall()
            }
            .buttonStyle(CoastalPrimaryButtonStyle(tint: CoastalPalette.puffinCoral, compact: true))
          }
        }
      }
    }
  }

  private var todayCheckingChart: some View {
    let rows = store.enhancedDaily
    let low = diag.lowestPoint

    return Chart {
      RuleMark(y: .value("Zero", 0))
        .foregroundStyle(CoastalPalette.inkTertiary.opacity(0.65))
        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))

      ForEach(rows) { row in
        AreaMark(
          x: .value("Date", row.date),
          yStart: .value("Zero", 0),
          yEnd: .value("Positive", max(0, Double(row.balance) / 100.0))
        )
        .interpolationMethod(.stepEnd)
        .foregroundStyle(
          LinearGradient(
            colors: [CoastalPalette.fjordTeal.opacity(0.18), CoastalPalette.fjordTeal.opacity(0.02)],
            startPoint: .top,
            endPoint: .bottom
          )
        )

        if row.balance < 0 {
          AreaMark(
            x: .value("Date", row.date),
            yStart: .value("Zero", 0),
            yEnd: .value("Negative", Double(row.balance) / 100.0)
          )
          .interpolationMethod(.stepEnd)
          .foregroundStyle(CoastalPalette.cliffCrimson.opacity(0.18))
        }

        LineMark(
          x: .value("Date", row.date),
          y: .value("Checking", Double(row.balance) / 100.0)
        )
        .interpolationMethod(.stepEnd)
        .foregroundStyle(CoastalPalette.fjordTeal)
        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
      }

      PointMark(
        x: .value("Low date", low.date),
        y: .value("Low balance", Double(low.balance) / 100.0)
      )
      .foregroundStyle(low.balance < 0 ? CoastalPalette.cliffCrimson : CoastalPalette.fjordTeal)
      .symbolSize(56)
    }
    .chartXScale(domain: snapshot...store.plan.end)
    .chartYAxis {
      AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.75))
          .foregroundStyle(CoastalPalette.hairline.opacity(0.75))
        AxisValueLabel {
          if let dollars = value.as(Double.self) {
            Text(coastalCompactUSD(Int((dollars * 100.0).rounded())))
              .font(.caption2)
              .monospacedDigit()
              .foregroundStyle(CoastalPalette.inkTertiary)
          }
        }
      }
    }
    .chartXAxis {
      AxisMarks(values: .automatic(desiredCount: isCompact ? 4 : 6)) { _ in
        AxisValueLabel(format: .dateTime.month(.abbreviated))
          .font(.caption2)
          .foregroundStyle(CoastalPalette.inkTertiary)
      }
    }
    .accessibilityLabel(
      "Checking balance chart. Lowest point \(low.balance.usd) on \(low.date.brief)."
    )
  }

  // MARK: - 3. Needs Attention Strip

  private var needsAttentionStrip: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 8) {
        Text("Needs attention")
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(CoastalPalette.ink)
        CoastalBadge("\(store.attentionCount + store.pendingChargesCount + store.pendingSuggestionsCount)", tone: .amber)
      }

      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 8) {
          if store.pendingChargesCount > 0 {
            attentionChip(
              icon: "clock.badge.exclamationmark",
              title: "\(store.pendingChargesCount) pending hold\(store.pendingChargesCount == 1 ? "" : "s")",
              tone: .amber
            ) {
              store.navigate(to: .activity)
            }
          }

          if store.unresolvedMatchesCount > 0 {
            attentionChip(
              icon: "questionmark.circle",
              title: "\(store.unresolvedMatchesCount) uncertain match\(store.unresolvedMatchesCount == 1 ? "" : "es")",
              tone: .coral
            ) {
              store.navigate(to: .activity)
            }
          }

          if store.needsReconnectCount > 0 {
            attentionChip(
              icon: "exclamationmark.arrow.triangle.2.circlepath",
              title: "\(store.needsReconnectCount) bank reconnect",
              tone: .crimson
            ) {
              store.navigate(to: .activity)
            }
          }

          if store.pendingSuggestionsCount > 0 {
            attentionChip(
              icon: "sparkles",
              title: "\(store.pendingSuggestionsCount) recurring suggestion\(store.pendingSuggestionsCount == 1 ? "" : "s")",
              tone: .blue
            ) {
              store.navigate(to: .planned)
            }
          }
        }
        .padding(.vertical, 2)
      }
    }
  }

  private func attentionChip(
    icon: String,
    title: String,
    tone: CoastalBadge.Tone,
    action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      HStack(spacing: 6) {
        Image(systemName: icon)
          .font(.system(size: 12, weight: .semibold))
          .foregroundStyle(tone.foreground)
        Text(title)
          .font(.caption.weight(.semibold))
          .foregroundStyle(CoastalPalette.ink)
          .lineLimit(1)
        Image(systemName: "chevron.right")
          .font(.system(size: 10, weight: .bold))
          .foregroundStyle(CoastalPalette.inkTertiary)
      }
      .padding(.horizontal, 12)
      .padding(.vertical, 8)
      .frame(minHeight: chipMinHeight)
      .background(tone.background, in: Capsule(style: .continuous))
      .overlay(
        Capsule(style: .continuous)
          .strokeBorder(tone.border, lineWidth: 1)
      )
    }
    .buttonStyle(.plain)
  }

  private var chipMinHeight: CGFloat {
    #if os(iOS)
    return CoastalMetrics.minTouchTarget
    #else
    return 32
    #endif
  }

  // MARK: - 4. Spending Plan & Shared Tab Split

  @ViewBuilder
  private var spendingAndSharedSplit: some View {
    if useNarrowLayout {
      VStack(spacing: 16) {
        spendingPlanCard
        sharedTabCard
      }
    } else {
      HStack(alignment: .top, spacing: 16) {
        spendingPlanCard
          .frame(maxWidth: .infinity, alignment: .topLeading)
        sharedTabCard
          .frame(maxWidth: .infinity, alignment: .topLeading)
      }
    }
  }

  private var spendingPlanCard: some View {
    let spent = max(0, store.plan.spent)
    let reserved = max(0, store.plan.planned)
    let available = max(0, store.plan.remaining)
    let overage = max(0, -store.plan.remaining)

    let segments: [CoastalSegmentedBar.Segment] =
      overage > 0
      ? [
        .init(label: "Spent", value: Double(spent), color: CoastalPalette.atlanticBlue),
        .init(label: "Reserved", value: Double(reserved), color: CoastalPalette.beaconAmber),
        .init(label: "Over cap", value: Double(overage), color: CoastalPalette.cliffCrimson),
      ]
      : [
        .init(label: "Spent", value: Double(spent), color: CoastalPalette.atlanticBlue),
        .init(label: "Reserved", value: Double(reserved), color: CoastalPalette.beaconAmber),
        .init(label: "Available", value: Double(available), color: CoastalPalette.fjordTeal),
      ]

    return CoastalSurface {
      VStack(alignment: .leading, spacing: 12) {
        HStack(alignment: .firstTextBaseline) {
          Text("Spending plan")
            .font(.headline.weight(.bold))
            .foregroundStyle(CoastalPalette.ink)
          Spacer(minLength: 8)
          Button {
            store.navigate(to: .planned)
          } label: {
            HStack(spacing: 4) {
              Text("Planned expenses")
              Image(systemName: "arrow.right")
                .font(.system(size: 10, weight: .semibold))
            }
          }
          .buttonStyle(CoastalSecondaryButtonStyle(compact: true))
        }

        VStack(spacing: 8) {
          CoastalKeyValueRow("Budget", cents: store.plan.cap, negativeTint: false)
          CoastalKeyValueRow("Your charges", cents: -store.plan.spent, negativeTint: false)
          CoastalKeyValueRow("Reserved", cents: -store.plan.planned, negativeTint: false)
          Divider().overlay(CoastalPalette.hairline)
          CoastalKeyValueRow(
            store.plan.remaining < 0 ? "Over budget" : "Available",
            cents: store.plan.remaining,
            strong: true,
            colored: true
          )
        }

        CoastalSegmentedBar(
          segments: segments,
          total: Double(max(store.plan.cap, spent + reserved)),
          height: 10,
          showLegend: true
        )
        .padding(.top, 2)
      }
    }
  }

  private var sharedTabCard: some View {
    CoastalSurface {
      VStack(alignment: .leading, spacing: 12) {
        HStack(alignment: .center, spacing: 8) {
          Text("Shared tab")
            .font(.headline.weight(.bold))
            .foregroundStyle(CoastalPalette.ink)
          Spacer(minLength: 8)
          HStack(spacing: -6) {
            ForEach(Array(store.plan.members.enumerated()), id: \.element.id) { index, member in
              CoastalMemberAvatar(name: member.name, colorIndex: index, size: 26)
            }
          }
        }

        if store.plan.isSolo {
          Text("Personal budget mode is active. Add a household member to split shared cards and itemized receipts.")
            .font(.subheadline)
            .foregroundStyle(CoastalPalette.inkSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 6)
        } else {
          VStack(spacing: 8) {
            CoastalKeyValueRow(
              "Dec 21 due",
              cents: store.effectiveDecemberDue,
              badge: store.plan.received
                ? "Received" : (store.carryoverDecember ? "Carried" : nil),
              badgeTone: store.plan.received ? .teal : .amber,
              negativeTint: false
            )
            CoastalKeyValueRow(
              "Jan 21 upcoming",
              cents: store.effectiveJanuaryDue,
              detail: store.plan.split > 0 ? "+\(store.plan.split.usd) new shared charges" : nil,
              negativeTint: false
            )
            CoastalKeyValueRow(
              "Future",
              cents: store.effectiveFutureDue,
              detail: store.plan.early ? "Expected Feb 21" : "Mar–May monthly",
              negativeTint: false
            )
            Divider().overlay(CoastalPalette.hairline)
            CoastalKeyValueRow(
              "Outstanding",
              cents: store.effectiveTotalTab,
              strong: true,
              negativeTint: false
            )
          }
        }

        HStack(spacing: 8) {
          Button {
            store.activeSheet = .receipt(nil)
          } label: {
            Label("Itemize receipt", systemImage: "doc.viewfinder")
          }
          .buttonStyle(CoastalSecondaryButtonStyle(compact: true))

          Spacer(minLength: 4)

          Button {
            store.navigate(to: .shared)
          } label: {
            HStack(spacing: 4) {
              Text("Review tab")
              Image(systemName: "arrow.right")
                .font(.system(size: 10, weight: .semibold))
            }
          }
          .buttonStyle(CoastalSecondaryButtonStyle(compact: true))
        }
        .padding(.top, 2)
      }
    }
  }

  // MARK: - 5. Interactive Guided Demo Scenarios Deck

  private var guidedScenariosDeck: some View {
    let activeIndex = min(max(store.activeTour, 0), AppStore.scenarioTitles.count - 1)
    let stepLabels = AppStore.scenarioStepLabels[activeIndex]

    return CoastalSurface {
      VStack(alignment: .leading, spacing: 14) {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
          Text("Guided scenarios")
            .font(.headline.weight(.bold))
            .foregroundStyle(CoastalPalette.ink)

          CoastalBadge(
            scenarioStageBadgeText,
            icon: store.tourStage >= 3 ? "checkmark.circle.fill" : "play.circle",
            tone: store.tourStage >= 3 ? .teal : (store.tourStage > 0 ? .coral : .neutral)
          )

          Spacer(minLength: 8)

          Button("Reset all demo data…") {
            store.activeSheet = .reset
          }
          .buttonStyle(CoastalSecondaryButtonStyle(compact: true))
        }

        Picker("Scenario", selection: $store.activeTour) {
          ForEach(Array(AppStore.scenarioTitles.enumerated()), id: \.offset) { index, title in
            Text(title).tag(index)
          }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .onChange(of: store.activeTour) { _, _ in
          store.tourStage = 0
        }

        Text(AppStore.scenarioDescriptions[activeIndex])
          .font(.subheadline)
          .foregroundStyle(CoastalPalette.inkSecondary)
          .fixedSize(horizontal: false, vertical: true)

        // Step progress track
        HStack(spacing: 8) {
          ForEach(Array(stepLabels.enumerated()), id: \.offset) { idx, label in
            let stepNumber = idx + 1
            let isDone = store.tourStage > stepNumber
            let isCurrent = store.tourStage == stepNumber

            HStack(spacing: 6) {
              Image(systemName: isDone ? "checkmark.circle.fill" : "\(stepNumber).circle.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(
                  isDone
                    ? CoastalPalette.fjordTeal
                    : (isCurrent ? CoastalPalette.puffinCoral : CoastalPalette.inkTertiary)
                )
              Text(label)
                .font(.caption.weight(isCurrent ? .semibold : .medium))
                .foregroundStyle(isCurrent ? CoastalPalette.ink : CoastalPalette.inkSecondary)
                .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
              Capsule(style: .continuous)
                .fill(
                  isDone
                    ? CoastalPalette.surfaceTint
                    : (isCurrent ? CoastalPalette.warmTint : CoastalPalette.surfaceSecondary)
                )
            )
          }
          Spacer(minLength: 0)
        }

        // Scenario CTA buttons
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 10) {
            scenarioControls(activeIndex: activeIndex, stepLabels: stepLabels)
          }
          VStack(alignment: .leading, spacing: 8) {
            scenarioControls(activeIndex: activeIndex, stepLabels: stepLabels)
          }
        }
      }
    }
  }

  private var scenarioStageBadgeText: String {
    switch store.tourStage {
    case 0: "Ready"
    case 1: "Step 1 of 2"
    case 2: "Step 2 of 2"
    default: "Complete"
    }
  }

  @ViewBuilder
  private func scenarioControls(activeIndex: Int, stepLabels: [String]) -> some View {
    Button(store.tourStage == 0 ? "Start scenario" : "Restart") {
      store.startScenario(activeIndex)
    }
    .buttonStyle(CoastalSecondaryButtonStyle())

    if store.tourStage >= 1 && store.tourStage <= stepLabels.count {
      Button {
        store.advanceScenario()
      } label: {
        HStack(spacing: 6) {
          Text(stepLabels[store.tourStage - 1])
          Image(systemName: "arrow.right")
            .font(.system(size: 11, weight: .bold))
        }
      }
      .buttonStyle(CoastalPrimaryButtonStyle(tint: CoastalPalette.puffinCoral))
    }

    if dinnerPostedAt96 {
      Button {
        store.activeSheet = .receipt(store.plan.meal)
      } label: {
        Label("Try Receipt OCR on $96 Dinner", systemImage: "doc.viewfinder")
      }
      .buttonStyle(CoastalPrimaryButtonStyle(tint: CoastalPalette.fjordTeal))
    }

    if store.tourStage == 0 {
      Text("Resets spending & cash flow to Dec 18; keeps card rules and long-term plans.")
        .font(.caption)
        .foregroundStyle(CoastalPalette.inkTertiary)
        .fixedSize(horizontal: false, vertical: true)
    } else if store.tourStage >= 3 {
      Text("Scenario complete — inspect Card Activity or Cash Flow to see the trail.")
        .font(.caption)
        .foregroundStyle(CoastalPalette.fjordTeal)
        .fixedSize(horizontal: false, vertical: true)
    }
  }
}
