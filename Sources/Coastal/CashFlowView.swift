import Charts
import SwiftUI

struct CashFlowView: View {
  @EnvironmentObject var store: AppStore
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  #if os(iOS)
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass
  #endif

  @State private var selectedCategory: CashCategory? = nil
  @State private var selectedDate: Date? = nil

  private var isCompact: Bool {
    #if os(iOS)
    return horizontalSizeClass == .compact
    #else
    return false
    #endif
  }

  private var diag: ShortfallDiagnostic {
    store.shortfallDiagnostic
  }

  private var dailyRows: [EnhancedFlow] {
    store.enhancedDaily
  }

  private var allFlows: [EnhancedFlow] {
    store.enhancedFlows
  }

  private var filteredFlows: [EnhancedFlow] {
    let lowDate = diag.lowestPoint.date
    return allFlows.filter { row in
      if store.focusLow {
        guard row.date >= lowDate.plus(-10) && row.date <= lowDate.plus(10) else {
          return false
        }
      }
      if let selectedCategory, row.category != selectedCategory {
        return false
      }
      return true
    }
  }

  /// Resolves the scrubbed chart date using `.stepEnd` semantics (latest daily point on or before selectedDate).
  private var selectedDailyPoint: EnhancedFlow? {
    guard let selectedDate, !dailyRows.isEmpty else { return nil }
    if let match = dailyRows.last(where: { $0.date <= selectedDate }) {
      return match
    }
    return dailyRows.first
  }

  private var sliderUpperBound: Double {
    let minCap = 300_000
    let needed = max(store.plan.buffer, diag.shortfallAmount)
    let roundedUp = ((needed + 49_999) / 50_000) * 50_000
    return Double(max(minCap, roundedUp))
  }

  private var bufferSliderBinding: Binding<Double> {
    Binding(
      get: { Double(store.plan.buffer) },
      set: { newValue in
        let stepped = Int((newValue / 5_000.0).rounded()) * 5_000
        store.plan.buffer = max(0, stepped)
      }
    )
  }

  private static let categoryFilterOrder: [CashCategory] = [
    .income,
    .bill,
    .cardPayment,
    .household,
    .savings,
  ]

  var body: some View {
    VStack(alignment: .leading, spacing: CoastalMetrics.sectionSpacing) {
      shortfallHeroBanner
      forecastChartCard
      whatIfModelingPanel
      scheduleLedgerCard
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  // MARK: - 1. Shortfall & Liquidity Hero Banner

  private var shortfallHeroBanner: some View {
    let hasShortfall = diag.hasShortfall
    let borderTint: Color? = hasShortfall ? CoastalPalette.cliffCrimson.opacity(0.32) : nil
    let surfaceTint: Color? = hasShortfall ? CoastalPalette.crimsonTint.opacity(0.45) : nil

    return CoastalSurface(tint: surfaceTint, borderColor: borderTint) {
      VStack(alignment: .leading, spacing: 14) {
        HStack(alignment: .center, spacing: 10) {
          Text("Checking liquidity radar")
            .font(.title3.weight(.bold))
            .foregroundStyle(CoastalPalette.ink)

          CoastalBadge(
            hasShortfall ? "Shortfall detected" : "Positive runway",
            icon: hasShortfall ? "exclamationmark.triangle.fill" : "checkmark.circle.fill",
            tone: hasShortfall ? .crimson : .teal
          )

          Spacer(minLength: 8)

          if hasShortfall && !isCompact {
            Button("Cover \(diag.shortfallAmount.usd)") {
              store.modelCoverShortfall()
            }
            .buttonStyle(CoastalPrimaryButtonStyle(tint: CoastalPalette.puffinCoral, compact: true))
          }
        }

        if diag.positiveSpendingDespiteShortfall {
          HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
              .font(.system(size: 14, weight: .semibold))
              .foregroundStyle(CoastalPalette.beaconAmber)
              .padding(.top, 1)
            Text(
              "Checking drops \(diag.shortfallAmount.usd) below zero on \(diag.lowestPoint.date.brief) even though your spending budget still has \(store.plan.remaining.usd) available."
            )
            .font(.subheadline.weight(.medium))
            .foregroundStyle(CoastalPalette.ink)
            .fixedSize(horizontal: false, vertical: true)
          }
          .padding(.horizontal, 12)
          .padding(.vertical, 10)
          .frame(maxWidth: .infinity, alignment: .leading)
          .background(
            RoundedRectangle(cornerRadius: CoastalMetrics.controlRadius, style: .continuous)
              .fill(CoastalPalette.amberTint)
          )
          .overlay(
            RoundedRectangle(cornerRadius: CoastalMetrics.controlRadius, style: .continuous)
              .strokeBorder(CoastalPalette.beaconAmber.opacity(0.30), lineWidth: 1)
          )
        }

        heroMetricsGrid

        if hasShortfall && isCompact {
          Button("Cover \(diag.shortfallAmount.usd) shortfall") {
            store.modelCoverShortfall()
          }
          .buttonStyle(CoastalPrimaryButtonStyle(tint: CoastalPalette.puffinCoral))
        }
      }
    }
  }

  @ViewBuilder
  private var heroMetricsGrid: some View {
    if isCompact {
      VStack(spacing: 12) {
        HStack(alignment: .top, spacing: 12) {
          firstShortfallMetric
          Divider().overlay(CoastalPalette.hairline)
          lowestClosingMetric
        }
        Divider().overlay(CoastalPalette.hairline)
        HStack(alignment: .top, spacing: 12) {
          periodEndingMetric
          Divider().overlay(CoastalPalette.hairline)
          causingBillMetric
        }
      }
    } else {
      HStack(alignment: .top, spacing: 16) {
        firstShortfallMetric
        Divider().overlay(CoastalPalette.hairline)
        lowestClosingMetric
        Divider().overlay(CoastalPalette.hairline)
        periodEndingMetric
        Divider().overlay(CoastalPalette.hairline)
        causingBillMetric
      }
      .fixedSize(horizontal: false, vertical: true)
    }
  }

  private var firstShortfallMetric: some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(diag.firstNegative != nil ? "First shortfall" : "Healthy floor")
        .font(.caption.weight(.medium))
        .foregroundStyle(CoastalPalette.inkSecondary)

      if let firstNeg = diag.firstNegative {
        CoastalMoneyText(firstNeg.balance, size: 22, weight: .bold, colored: true, dimCents: true)
          .contentTransition(.numericText(value: Double(firstNeg.balance)))
          .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: firstNeg.balance)
        Text("Starts \(firstNeg.date.brief)")
          .font(.caption)
          .foregroundStyle(CoastalPalette.cliffCrimson)
      } else {
        CoastalMoneyText(
          diag.lowestPoint.balance,
          size: 22,
          weight: .bold,
          colored: true,
          dimCents: true
        )
        .contentTransition(.numericText(value: Double(diag.lowestPoint.balance)))
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: diag.lowestPoint.balance)
        Text("Never dips below $0")
          .font(.caption)
          .foregroundStyle(CoastalPalette.fjordTeal)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
  }

  private var lowestClosingMetric: some View {
    VStack(alignment: .leading, spacing: 3) {
      Text("Lowest closing balance")
        .font(.caption.weight(.medium))
        .foregroundStyle(CoastalPalette.inkSecondary)
      CoastalMoneyText(
        diag.lowestPoint.balance,
        size: 22,
        weight: .bold,
        colored: true,
        dimCents: true
      )
      .contentTransition(.numericText(value: Double(diag.lowestPoint.balance)))
      .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: diag.lowestPoint.balance)
      Text("On \(diag.lowestPoint.date.brief)")
        .font(.caption)
        .foregroundStyle(CoastalPalette.inkTertiary)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
  }

  private var periodEndingMetric: some View {
    VStack(alignment: .leading, spacing: 3) {
      Text("Period ending balance")
        .font(.caption.weight(.medium))
        .foregroundStyle(CoastalPalette.inkSecondary)
      CoastalMoneyText(
        diag.endingBalance,
        size: 22,
        weight: .bold,
        colored: true,
        dimCents: true
      )
      .contentTransition(.numericText(value: Double(diag.endingBalance)))
      .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: diag.endingBalance)
      Text("Through \(store.plan.end.brief)")
        .font(.caption)
        .foregroundStyle(CoastalPalette.inkTertiary)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
  }

  private var causingBillMetric: some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(diag.causingEntry != nil ? "Causing bill" : "Opening checking")
        .font(.caption.weight(.medium))
        .foregroundStyle(CoastalPalette.inkSecondary)

      if let cause = diag.causingEntry {
        Text(cause.name)
          .font(.subheadline.weight(.bold))
          .foregroundStyle(CoastalPalette.ink)
          .lineLimit(2)
        Text("\(cause.effectiveAmount.usd) on \(cause.date.brief)")
          .font(.caption)
          .monospacedDigit()
          .foregroundStyle(CoastalPalette.inkTertiary)
      } else {
        CoastalMoneyText(store.plan.checking, size: 22, weight: .bold, dimCents: true)
          .contentTransition(.numericText(value: Double(store.plan.checking)))
          .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: store.plan.checking)
        Text("Starting \(snapshot.brief)")
          .font(.caption)
          .foregroundStyle(CoastalPalette.inkTertiary)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
  }

  // MARK: - 2. Interactive Scrubbable Checking Forecast Chart

  private var forecastChartCard: some View {
    let low = diag.lowestPoint

    return CoastalSurface {
      VStack(alignment: .leading, spacing: 12) {
        if isCompact {
          VStack(alignment: .leading, spacing: 8) {
            Text("Checking balance forecast")
              .font(.headline.weight(.bold))
              .foregroundStyle(CoastalPalette.ink)
            scrubReadoutStrip
          }
        } else {
          HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
              Text("Checking balance forecast")
                .font(.headline.weight(.bold))
                .foregroundStyle(CoastalPalette.ink)
              Text("Drag across the chart to inspect any day's closing balance.")
                .font(.caption)
                .foregroundStyle(CoastalPalette.inkTertiary)
            }
            Spacer(minLength: 12)
            scrubReadoutStrip
          }
        }

        Chart {
          RuleMark(y: .value("Zero", 0))
            .foregroundStyle(CoastalPalette.inkTertiary.opacity(0.65))
            .lineStyle(StrokeStyle(lineWidth: 1, dash: [5, 3]))

          ForEach(dailyRows) { row in
            AreaMark(
              x: .value("Date", row.date),
              yStart: .value("Zero", 0),
              yEnd: .value("Positive", max(0, Double(row.balance) / 100.0))
            )
            .interpolationMethod(.stepEnd)
            .foregroundStyle(
              LinearGradient(
                colors: [
                  CoastalPalette.fjordTeal.opacity(0.22),
                  CoastalPalette.fjordTeal.opacity(0.02),
                ],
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
              .foregroundStyle(
                LinearGradient(
                  colors: [
                    CoastalPalette.cliffCrimson.opacity(0.08),
                    CoastalPalette.cliffCrimson.opacity(0.26),
                  ],
                  startPoint: .top,
                  endPoint: .bottom
                )
              )
            }

            LineMark(
              x: .value("Date", row.date),
              y: .value("Balance", Double(row.balance) / 100.0)
            )
            .interpolationMethod(.stepEnd)
            .foregroundStyle(CoastalPalette.fjordTeal)
            .lineStyle(StrokeStyle(lineWidth: 2.25, lineCap: .round, lineJoin: .round))
          }

          PointMark(
            x: .value("Low date", low.date),
            y: .value("Low balance", Double(low.balance) / 100.0)
          )
          .foregroundStyle(low.balance < 0 ? CoastalPalette.cliffCrimson : CoastalPalette.fjordTeal)
          .symbolSize(70)
          .annotation(position: low.balance < 0 ? .bottom : .top, spacing: 6) {
            if selectedDailyPoint == nil {
              HStack(spacing: 4) {
                Text(low.date.brief)
                  .font(.caption2.weight(.semibold))
                  .foregroundStyle(CoastalPalette.inkSecondary)
                Text(low.balance.usd)
                  .font(.caption2.weight(.bold))
                  .monospacedDigit()
                  .foregroundStyle(
                    low.balance < 0 ? CoastalPalette.cliffCrimson : CoastalPalette.fjordTeal
                  )
              }
              .padding(.horizontal, 7)
              .padding(.vertical, 3)
              .background(CoastalPalette.surface, in: Capsule(style: .continuous))
              .overlay(
                Capsule(style: .continuous)
                  .strokeBorder(
                    (low.balance < 0 ? CoastalPalette.cliffCrimson : CoastalPalette.fjordTeal).opacity(0.35),
                    lineWidth: 1
                  )
              )
            }
          }

          if let selected = selectedDailyPoint {
            RuleMark(x: .value("Selected date", selected.date))
              .foregroundStyle(CoastalPalette.puffinCoral.opacity(0.75))
              .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [3, 3]))

            PointMark(
              x: .value("Selected date", selected.date),
              y: .value("Selected balance", Double(selected.balance) / 100.0)
            )
            .foregroundStyle(CoastalPalette.puffinCoral)
            .symbolSize(84)
          }
        }
        .chartXScale(domain: snapshot...store.plan.end)
        .chartXSelection(value: $selectedDate)
        .chartYAxis {
          AxisMarks(position: .leading, values: .automatic(desiredCount: 5)) { value in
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
          AxisMarks(values: .automatic(desiredCount: isCompact ? 5 : 7)) { _ in
            AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
              .foregroundStyle(CoastalPalette.hairline.opacity(0.45))
            AxisValueLabel(format: .dateTime.month(.abbreviated).day())
              .font(.caption2)
              .foregroundStyle(CoastalPalette.inkTertiary)
          }
        }
        .frame(height: isCompact ? 190 : 220)
        .accessibilityLabel(
          "Interactive checking forecast chart from \(snapshot.brief) to \(store.plan.end.brief). Lowest balance \(low.balance.usd) on \(low.date.brief)."
        )
      }
    }
  }

  private var scrubReadoutStrip: some View {
    let inspected = selectedDailyPoint ?? diag.lowestPoint
    let isScrubbing = selectedDailyPoint != nil

    return HStack(spacing: 10) {
      VStack(alignment: .leading, spacing: 2) {
        Text(isScrubbing ? inspected.date.brief : "Low · \(inspected.date.brief)")
          .font(.caption2.weight(.semibold))
          .foregroundStyle(isScrubbing ? CoastalPalette.puffinCoral : CoastalPalette.inkTertiary)
        Text(inspected.name)
          .font(.caption)
          .foregroundStyle(CoastalPalette.inkSecondary)
          .lineLimit(1)
      }

      CoastalMoneyText(inspected.balance, size: 17, weight: .bold, colored: true)
        .contentTransition(.numericText(value: Double(inspected.balance)))
        .animation(reduceMotion ? nil : .snappy(duration: 0.16), value: inspected.balance)
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 7)
    .background(
      RoundedRectangle(cornerRadius: CoastalMetrics.controlRadius, style: .continuous)
        .fill(isScrubbing ? CoastalPalette.warmTint : CoastalPalette.surfaceSecondary)
    )
    .overlay(
      RoundedRectangle(cornerRadius: CoastalMetrics.controlRadius, style: .continuous)
        .strokeBorder(
          isScrubbing ? CoastalPalette.puffinCoral.opacity(0.35) : CoastalPalette.hairline,
          lineWidth: 1
        )
    )
  }

  // MARK: - 3. What-If Modeling Panel

  private var whatIfModelingPanel: some View {
    CoastalSurface {
      VStack(alignment: .leading, spacing: 14) {
        ViewThatFits(in: .horizontal) {
          HStack(alignment: .center, spacing: 10) {
            Text("What-if modeling")
              .font(.headline.weight(.bold))
              .foregroundStyle(CoastalPalette.ink)
            Spacer(minLength: 8)
            whatIfQuickActions
          }
          VStack(alignment: .leading, spacing: 10) {
            Text("What-if modeling")
              .font(.headline.weight(.bold))
              .foregroundStyle(CoastalPalette.ink)
            whatIfQuickActions
          }
        }

        if isCompact {
          VStack(alignment: .leading, spacing: 14) {
            assumptionsColumn
            Divider().overlay(CoastalPalette.hairline)
            extraTransferColumn
          }
        } else {
          HStack(alignment: .top, spacing: 20) {
            assumptionsColumn
              .frame(maxWidth: .infinity, alignment: .leading)
            Divider().overlay(CoastalPalette.hairline)
            extraTransferColumn
              .frame(maxWidth: .infinity, alignment: .leading)
          }
          .fixedSize(horizontal: false, vertical: true)
        }
      }
    }
  }

  private var whatIfQuickActions: some View {
    HStack(spacing: 8) {
      Button {
        store.activeSheet = .cashItem(nil)
      } label: {
        Label("Add income / bill…", systemImage: "plus")
      }
      .buttonStyle(CoastalSecondaryButtonStyle(compact: true))

      Button {
        store.activeSheet = .budget
      } label: {
        Label("Edit opening checking…", systemImage: "slider.horizontal.3")
      }
      .buttonStyle(CoastalSecondaryButtonStyle(compact: true))
    }
  }

  private var assumptionsColumn: some View {
    VStack(alignment: .leading, spacing: 12) {
      Toggle(isOn: $store.plan.transfer) {
        VStack(alignment: .leading, spacing: 2) {
          Text("Include \(BudgetSeed.savingsTransfer.usd) transfer from savings")
            .font(.subheadline.weight(.medium))
            .foregroundStyle(CoastalPalette.ink)
          Text("Baseline opening transfer on \(snapshot.brief).")
            .font(.caption)
            .foregroundStyle(CoastalPalette.inkTertiary)
        }
      }
      .toggleStyle(.switch)
      .tint(CoastalPalette.fjordTeal)

      if store.plan.includeOpening {
        Divider().overlay(CoastalPalette.hairline)

        Toggle(isOn: $store.plan.early) {
          VStack(alignment: .leading, spacing: 2) {
            Text("Receive future household tab early (Feb 21)")
              .font(.subheadline.weight(.medium))
              .foregroundStyle(CoastalPalette.ink)
            Text(
              store.plan.early
                ? "Single \(store.plan.future.usd) deposit on Feb 21."
                : "Three monthly deposits of \((store.plan.future / 3).usd) across Mar, Apr, and May."
            )
            .font(.caption)
            .foregroundStyle(CoastalPalette.inkTertiary)
          }
        }
        .toggleStyle(.switch)
        .tint(CoastalPalette.fjordTeal)
      }
    }
  }

  private var extraTransferColumn: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .firstTextBaseline) {
        Text("Extra savings transfer")
          .font(.subheadline.weight(.medium))
          .foregroundStyle(CoastalPalette.ink)
        Spacer(minLength: 8)
        CoastalMoneyText(
          store.plan.buffer,
          size: 18,
          weight: .bold,
          colored: store.plan.buffer > 0,
          positiveColor: CoastalPalette.fjordTeal
        )
        .contentTransition(.numericText(value: Double(store.plan.buffer)))
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: store.plan.buffer)
      }

      Slider(value: bufferSliderBinding, in: 0...sliderUpperBound, step: 5_000)
        .tint(CoastalPalette.fjordTeal)
        .accessibilityLabel("Extra savings transfer amount")
        .accessibilityValue(store.plan.buffer.usd)

      HStack(spacing: 8) {
        Button {
          store.modelCoverShortfall()
        } label: {
          Text(
            diag.hasShortfall
              ? "Cover exact shortfall (\(diag.shortfallAmount.usd))"
              : "Cover exact shortfall"
          )
        }
        .buttonStyle(CoastalPrimaryButtonStyle(tint: CoastalPalette.puffinCoral, compact: true))
        .disabled(!diag.hasShortfall)
        .opacity(diag.hasShortfall ? 1.0 : 0.45)

        Button("Clear") {
          store.clearExtraTransfer()
        }
        .buttonStyle(CoastalSecondaryButtonStyle(compact: true))
        .disabled(store.plan.buffer == 0)
        .opacity(store.plan.buffer == 0 ? 0.45 : 1.0)
      }
    }
  }

  // MARK: - 4. Interactive Date-by-Date Checking Schedule & Ledger

  private var scheduleLedgerCard: some View {
    CoastalSurface {
      VStack(alignment: .leading, spacing: 14) {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
          Text("Checking schedule")
            .font(.headline.weight(.bold))
            .foregroundStyle(CoastalPalette.ink)

          CoastalBadge("\(filteredFlows.count) entries", tone: .neutral)

          Spacer(minLength: 8)

          if store.cashOverrides.hasModifications {
            Button("Reset edits") {
              store.cashOverrides = CashScheduleOverrides()
              store.setNoticePublic("Restored default checking schedule.", kind: .info)
            }
            .buttonStyle(CoastalSecondaryButtonStyle(compact: true))
          }
        }

        // Filter Controls: Segmented Focus + Category Pills
        VStack(alignment: .leading, spacing: 10) {
          Picker("Focus", selection: $store.focusLow) {
            Text("All entries").tag(false)
            Text("Around low point").tag(true)
          }
          .pickerStyle(.segmented)
          .labelsHidden()

          ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
              categoryPill(title: "All", icon: "line.3.horizontal.decrease.circle", category: nil)
              ForEach(Self.categoryFilterOrder) { cat in
                categoryPill(title: shortCategoryLabel(cat), icon: cat.icon, category: cat)
              }
            }
            .padding(.vertical, 2)
          }
        }

        if filteredFlows.isEmpty {
          CoastalEmptyState(
            icon: "calendar.badge.exclamationmark",
            title: "No matching schedule entries",
            message: "Try showing all entries or switching back to all categories.",
            actionTitle: "Show all entries"
          ) {
            store.focusLow = false
            selectedCategory = nil
          }
        } else {
          VStack(spacing: 0) {
            if !isCompact {
              ledgerHeaderRow
              Divider().overlay(CoastalPalette.hairline)
            }

            ForEach(Array(filteredFlows.enumerated()), id: \.element.id) { index, row in
              if index > 0 {
                Divider().overlay(CoastalPalette.hairline.opacity(0.8))
              }
              scheduleRow(row)
            }
          }
        }

        Divider().overlay(CoastalPalette.hairline)

        HStack(alignment: .top, spacing: 8) {
          Image(systemName: "info.circle")
            .font(.caption.weight(.semibold))
            .foregroundStyle(CoastalPalette.inkTertiary)
            .padding(.top, 1)
          Text(
            "Closing balances combine checked workbook entries, grouped Dec 21 Amex payments, monthly card bills, and household settlements. All savings transfers and schedule overrides are local simulations — no real bank transfers occur."
          )
          .font(.caption)
          .foregroundStyle(CoastalPalette.inkTertiary)
          .fixedSize(horizontal: false, vertical: true)
        }
      }
    }
  }

  private func shortCategoryLabel(_ category: CashCategory) -> String {
    switch category {
    case .income: "Income"
    case .bill: "Bills"
    case .cardPayment: "Cards"
    case .household: "Household"
    case .savings: "Savings"
    }
  }

  private func categoryPill(title: String, icon: String, category: CashCategory?) -> some View {
    let isSelected = selectedCategory == category
    return Button {
      selectedCategory = category
    } label: {
      HStack(spacing: 5) {
        Image(systemName: icon)
          .font(.system(size: 11, weight: .semibold))
        Text(title)
          .font(.caption.weight(.semibold))
          .lineLimit(1)
      }
      .foregroundStyle(isSelected ? CoastalPalette.fjordTeal : CoastalPalette.inkSecondary)
      .padding(.horizontal, 11)
      .padding(.vertical, 6)
      .frame(minHeight: pillMinHeight)
      .background(
        Capsule(style: .continuous)
          .fill(isSelected ? CoastalPalette.surfaceTint : CoastalPalette.surfaceSecondary)
      )
      .overlay(
        Capsule(style: .continuous)
          .strokeBorder(
            isSelected ? CoastalPalette.fjordTeal.opacity(0.45) : CoastalPalette.hairline,
            lineWidth: 1
          )
      )
    }
    .buttonStyle(.plain)
  }

  private var pillMinHeight: CGFloat {
    #if os(iOS)
    return CoastalMetrics.minTouchTarget
    #else
    return 28
    #endif
  }

  private var ledgerHeaderRow: some View {
    HStack(spacing: 12) {
      Text("Include")
        .frame(width: 48, alignment: .center)
      Text("Date")
        .frame(width: 62, alignment: .leading)
      Text("Activity")
        .frame(maxWidth: .infinity, alignment: .leading)
      Text("Status")
        .frame(width: 88, alignment: .center)
      Text("Change")
        .frame(width: 102, alignment: .trailing)
      Text("Balance")
        .frame(width: 110, alignment: .trailing)
    }
    .font(.caption.weight(.semibold))
    .foregroundStyle(CoastalPalette.inkTertiary)
    .padding(.vertical, 8)
    .padding(.horizontal, 6)
  }

  @ViewBuilder
  private func scheduleRow(_ row: EnhancedFlow) -> some View {
    let isOpening = row.name == "Opening checking"
    let isNegative = row.balance < 0
    let isCause = diag.causingEntry?.id == row.id

    let rowBackground: Color =
      isNegative
      ? CoastalPalette.crimsonTint.opacity(0.42)
      : (isCause ? CoastalPalette.amberTint.opacity(0.35) : Color.clear)

    Group {
      if isCompact {
        compactScheduleRow(row, isOpening: isOpening)
      } else {
        regularScheduleRow(row, isOpening: isOpening)
      }
    }
    .padding(.horizontal, 6)
    .padding(.vertical, isCompact ? 10 : 8)
    .background(rowBackground)
  }

  private func regularScheduleRow(_ row: EnhancedFlow, isOpening: Bool) -> some View {
    HStack(spacing: 12) {
      includeToggleButton(row: row, isOpening: isOpening)
        .frame(width: 48, alignment: .center)

      Text(row.date.brief)
        .font(.subheadline)
        .monospacedDigit()
        .foregroundStyle(row.included ? CoastalPalette.inkSecondary : CoastalPalette.inkTertiary)
        .frame(width: 62, alignment: .leading)

      HStack(spacing: 8) {
        Image(systemName: row.category.icon)
          .font(.system(size: 13, weight: .medium))
          .foregroundStyle(row.included ? CoastalPalette.fjordTeal : CoastalPalette.inkTertiary)
          .frame(width: 18)

        Text(row.name)
          .font(.subheadline.weight(row.included ? .medium : .regular))
          .foregroundStyle(row.included ? CoastalPalette.ink : CoastalPalette.inkTertiary)
          .strikethrough(!row.included, color: CoastalPalette.inkTertiary)
          .lineLimit(1)

        if row.vital {
          CoastalBadge("Vital", tone: .amber)
        }
        if row.isCustom {
          CoastalBadge("Custom", tone: .indigo)
          customItemActions(row)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)

      statePillButton(row: row, isOpening: isOpening)
        .frame(width: 88, alignment: .center)

      changeAmountView(row)
        .frame(width: 102, alignment: .trailing)

      CoastalMoneyText(
        row.balance,
        size: 14,
        weight: row.balance < 0 ? .bold : .semibold,
        colored: row.balance < 0,
        color: row.balance < 0 ? CoastalPalette.cliffCrimson : CoastalPalette.ink
      )
      .frame(width: 110, alignment: .trailing)
    }
  }

  private func compactScheduleRow(_ row: EnhancedFlow, isOpening: Bool) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .top, spacing: 10) {
        includeToggleButton(row: row, isOpening: isOpening)

        VStack(alignment: .leading, spacing: 3) {
          HStack(spacing: 6) {
            Image(systemName: row.category.icon)
              .font(.system(size: 12, weight: .medium))
              .foregroundStyle(row.included ? CoastalPalette.fjordTeal : CoastalPalette.inkTertiary)
            Text(row.name)
              .font(.subheadline.weight(.semibold))
              .foregroundStyle(row.included ? CoastalPalette.ink : CoastalPalette.inkTertiary)
              .strikethrough(!row.included, color: CoastalPalette.inkTertiary)
              .lineLimit(2)
          }

          HStack(spacing: 6) {
            Text(row.date.brief)
              .font(.caption)
              .monospacedDigit()
              .foregroundStyle(CoastalPalette.inkTertiary)
            if row.vital {
              CoastalBadge("Vital", tone: .amber)
            }
            if row.isCustom {
              CoastalBadge("Custom", tone: .indigo)
            }
          }
        }

        Spacer(minLength: 8)

        VStack(alignment: .trailing, spacing: 2) {
          changeAmountView(row)
          HStack(spacing: 4) {
            Text("Bal")
              .font(.caption2)
              .foregroundStyle(CoastalPalette.inkTertiary)
            CoastalMoneyText(
              row.balance,
              size: 13,
              weight: row.balance < 0 ? .bold : .semibold,
              color: row.balance < 0 ? CoastalPalette.cliffCrimson : CoastalPalette.inkSecondary
            )
          }
        }
      }

      HStack(spacing: 8) {
        statePillButton(row: row, isOpening: isOpening)
        Spacer(minLength: 4)
        if row.isCustom {
          customItemActions(row)
        }
      }
      .padding(.leading, 34)
    }
  }

  private func includeToggleButton(row: EnhancedFlow, isOpening: Bool) -> some View {
    Button {
      store.toggleFlowIncluded(key: row.flowKey)
    } label: {
      Image(systemName: row.included ? "checkmark.square.fill" : "square")
        .font(.system(size: 17, weight: .medium))
        .foregroundStyle(
          isOpening
            ? CoastalPalette.inkTertiary
            : (row.included ? CoastalPalette.fjordTeal : CoastalPalette.inkTertiary)
        )
        .frame(minWidth: toggleHitSize, minHeight: toggleHitSize)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(isOpening)
    .accessibilityLabel(row.included ? "Exclude \(row.name)" : "Include \(row.name)")
  }

  private var toggleHitSize: CGFloat {
    #if os(iOS)
    return CoastalMetrics.minTouchTarget
    #else
    return 26
    #endif
  }

  private func statePillButton(row: EnhancedFlow, isOpening: Bool) -> some View {
    let tone: CoastalBadge.Tone = {
      switch row.state {
      case .included: .neutral
      case .expected: .blue
      case .cleared: .teal
      }
    }()

    return Button {
      store.cycleFlowState(key: row.flowKey)
    } label: {
      CoastalBadge(row.state.rawValue, tone: tone)
        .frame(minHeight: statePillHitHeight)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(isOpening)
    .accessibilityLabel("\(row.name) status: \(row.state.rawValue)")
    .accessibilityHint("Tap to cycle status between Included, Expected, and Cleared")
  }

  private var statePillHitHeight: CGFloat {
    #if os(iOS)
    return CoastalMetrics.minTouchTarget
    #else
    return 24
    #endif
  }

  private var iconButtonHitSize: CGFloat {
    #if os(iOS)
    return CoastalMetrics.minTouchTarget
    #else
    return 28
    #endif
  }

  @ViewBuilder
  private func changeAmountView(_ row: EnhancedFlow) -> some View {
    if row.included {
      CoastalMoneyText(
        row.effectiveAmount,
        size: 14,
        weight: .medium,
        colored: row.effectiveAmount > 0,
        positiveColor: CoastalPalette.fjordTeal,
        color: row.effectiveAmount < 0 ? CoastalPalette.ink : nil,
        showPlus: true
      )
    } else {
      Text(row.amount.usd)
        .font(.system(size: 13, weight: .regular, design: .rounded))
        .monospacedDigit()
        .strikethrough(true, color: CoastalPalette.inkTertiary)
        .foregroundStyle(CoastalPalette.inkTertiary)
    }
  }

  @ViewBuilder
  private func customItemActions(_ row: EnhancedFlow) -> some View {
    if let customID = row.customItemID {
      HStack(spacing: 4) {
        if let customItem = store.cashOverrides.customItems.first(where: { $0.id == customID }) {
          Button {
            store.activeSheet = .cashItem(customItem)
          } label: {
            Image(systemName: "pencil")
              .font(.system(size: 12, weight: .semibold))
              .foregroundStyle(CoastalPalette.inkSecondary)
              .frame(width: iconButtonHitSize, height: iconButtonHitSize)
              .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityLabel("Edit \(row.name)")
        }

        Button {
          store.removeCustomCashItem(id: customID)
        } label: {
          Image(systemName: "trash")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(CoastalPalette.cliffCrimson)
            .frame(width: iconButtonHitSize, height: iconButtonHitSize)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Delete \(row.name)")
      }
    }
  }
}
