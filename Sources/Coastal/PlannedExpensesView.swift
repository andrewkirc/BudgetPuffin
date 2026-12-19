import SwiftUI

struct PlannedExpensesView: View {
  @EnvironmentObject var store: AppStore
  @Environment(\.horizontalSizeClass) var horizontalSizeClass

  private enum LedgerMode: String, CaseIterable, Identifiable {
    case byRule = "By rule"
    case timeline = "Upcoming timeline"
    var id: Self { self }
  }

  @State private var ledgerMode: LedgerMode = .byRule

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

  private var pendingSuggestions: [RecurringSuggestion] {
    store.suggestions.filter(\.isPending)
  }

  private var activeRulesCount: Int {
    store.plan.rules.filter(\.active).count
  }

  private var totalRulesCount: Int {
    store.plan.rules.count
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: CoastalMetrics.sectionSpacing) {
        topSummarySection
        if !pendingSuggestions.isEmpty {
          suggestionsShelfSection
        }
        plannedLedgerSection
        matchedReserveNoteCard
      }
      .padding(.horizontal, isCompact ? 16 : 28)
      .padding(.vertical, isCompact ? 16 : 24)
      .frame(maxWidth: 1080, alignment: .leading)
      .frame(maxWidth: .infinity)
    }
    .background(CoastalPalette.canvas)
  }

  // MARK: - 1. Top Summary Strip

  private var topSummarySection: some View {
    let bookingsCount = store.plan.bookings.count
    let pausedCount = max(0, totalRulesCount - activeRulesCount)

    return VStack(alignment: .leading, spacing: 14) {
      CoastalSectionHeader(
        "Planned expenses",
        subtitle: "Reserve upcoming bills, trips, and subscriptions through \(store.plan.end.brief) so daily spending stays realistic."
      ) {
        if !isCompact {
          HStack(spacing: 10) {
            Button {
              store.activeSheet = .budget
            } label: {
              Label("Edit budget…", systemImage: "slider.horizontal.3")
            }
            .buttonStyle(CoastalSecondaryButtonStyle())

            Button {
              openNewRuleSheet()
            } label: {
              Label("Plan expense", systemImage: "calendar.badge.plus")
            }
            .buttonStyle(CoastalPrimaryButtonStyle())
          }
        }
      }

      if isCompact {
        PlannedFlowLayout(horizontalSpacing: 10, verticalSpacing: 10) {
          Button {
            openNewRuleSheet()
          } label: {
            Label("Plan expense", systemImage: "calendar.badge.plus")
          }
          .buttonStyle(CoastalPrimaryButtonStyle())

          Button {
            store.activeSheet = .budget
          } label: {
            Label("Edit budget…", systemImage: "slider.horizontal.3")
          }
          .buttonStyle(CoastalSecondaryButtonStyle())
        }
      }

      LazyVGrid(
        columns: [GridItem(.adaptive(minimum: isCompact ? 155 : 240), spacing: 12)],
        spacing: 12
      ) {
        CoastalMetricTile(
          title: "Reserved through \(store.plan.end.brief)",
          cents: store.plan.planned,
          caption: "\(bookingsCount) upcoming booking\(bookingsCount == 1 ? "" : "s")",
          style: .standard,
          accent: CoastalPalette.ink,
          inCard: true
        )

        CoastalMetricTile(
          title: "Remaining budget",
          cents: store.plan.remaining,
          caption: store.plan.remaining < 0
            ? "Over \(store.plan.cap.usd) spending cap"
            : "Available after \(store.plan.spent.usd) spent",
          style: .standard,
          colored: true,
          inCard: true
        )

        CoastalMetricTile(
          title: "Active rules",
          value: "\(activeRulesCount) of \(totalRulesCount)",
          caption: pausedCount > 0
            ? "\(pausedCount) paused · funds released"
            : "Toggle any rule to test pausing",
          style: .standard,
          accent: CoastalPalette.fjordTeal,
          inCard: true
        )
      }

      budgetAllocationBarCard
    }
  }

  private var budgetAllocationBarCard: some View {
    let spent = max(0, store.plan.spent)
    let reserved = max(0, store.plan.planned)
    let available = max(0, store.plan.remaining)
    let capTotal = Double(max(store.plan.cap, spent + reserved))

    return VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        Text("Spending plan allocation")
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(CoastalPalette.ink)
        Spacer(minLength: 8)
        Text("Cap \(store.plan.cap.usd) · \(store.weekdayAllowance.usd)/weekday")
          .font(.caption.weight(.medium))
          .monospacedDigit()
          .foregroundStyle(CoastalPalette.inkSecondary)
      }

      CoastalSegmentedBar(
        segments: [
          CoastalSegmentedBar.Segment(
            label: "Spent (\(spent.usd))",
            value: Double(spent),
            color: CoastalPalette.atlanticBlue
          ),
          CoastalSegmentedBar.Segment(
            label: "Reserved (\(reserved.usd))",
            value: Double(reserved),
            color: CoastalPalette.duskIndigo
          ),
          CoastalSegmentedBar.Segment(
            label: "Available (\(available.usd))",
            value: Double(available),
            color: CoastalPalette.fjordTeal
          ),
        ],
        total: capTotal,
        height: 10,
        showLegend: true
      )
    }
    .ledgerCard()
  }

  // MARK: - 2. Smart Recurring Suggestions Shelf

  private var suggestionsShelfSection: some View {
    VStack(alignment: .leading, spacing: 12) {
      CoastalSectionHeader(
        "Smart recurring suggestions",
        subtitle: "Detected from simulated statement history — review before adding or updating a rule."
      ) {
        CoastalBadge("\(pendingSuggestions.count) detected", icon: "sparkles", tone: .indigo)
      }

      LazyVGrid(
        columns: [GridItem(.adaptive(minimum: isCompact ? 260 : 300), spacing: 12)],
        spacing: 12
      ) {
        ForEach(pendingSuggestions) { suggestion in
          suggestionCard(suggestion)
        }
      }
    }
  }

  private func suggestionCard(_ suggestion: RecurringSuggestion) -> some View {
    let existingRule: Rule? = suggestion.existingRuleName.flatMap { name in
      store.plan.rules.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    return VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .top, spacing: 10) {
        VStack(alignment: .leading, spacing: 6) {
          PlannedFlowLayout(horizontalSpacing: 6, verticalSpacing: 6) {
            if suggestion.isUpdate {
              CoastalBadge("Updates existing rule", icon: "arrow.triangle.2.circlepath", tone: .teal)
            } else {
              CoastalBadge("New rule", icon: "plus.circle", tone: .indigo)
            }
            CoastalBadge(suggestion.frequency.rawValue, icon: "repeat", tone: .neutral)
          }

          Text(suggestion.name)
            .font(.headline.weight(.semibold))
            .foregroundStyle(CoastalPalette.ink)
        }

        Spacer(minLength: 6)

        CoastalMoneyText(suggestion.amount, size: 19, weight: .bold)
      }

      if let existingRule {
        HStack(spacing: 6) {
          Image(systemName: "arrow.right.circle.fill")
            .font(.caption)
            .foregroundStyle(CoastalPalette.fjordTeal)
            .accessibilityHidden(true)
          Text("\(existingRule.name): \(existingRule.amount.usd) → \(suggestion.amount.usd)")
            .font(.caption.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(CoastalPalette.fjordTeal)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
          CoastalPalette.surfaceTint,
          in: RoundedRectangle(cornerRadius: 8, style: .continuous)
        )
      }

      Text(suggestion.reason)
        .font(.caption)
        .foregroundStyle(CoastalPalette.inkSecondary)
        .fixedSize(horizontal: false, vertical: true)

      Text("Next expected \(suggestion.start.brief)")
        .font(.caption2.weight(.medium))
        .monospacedDigit()
        .foregroundStyle(CoastalPalette.inkTertiary)

      Spacer(minLength: 2)

      Divider()

      HStack(spacing: 8) {
        Button {
          store.acceptSuggestion(suggestionID: suggestion.id)
        } label: {
          Label(
            suggestion.isUpdate ? "Update rule" : "Add rule",
            systemImage: suggestion.isUpdate ? "checkmark.circle.fill" : "plus.circle.fill"
          )
        }
        .buttonStyle(
          CoastalPrimaryButtonStyle(
            tint: suggestion.isUpdate ? CoastalPalette.fjordTeal : CoastalPalette.puffinCoral,
            compact: useCompactButtons
          )
        )

        Button {
          store.dismissSuggestion(suggestionID: suggestion.id)
        } label: {
          Text("Dismiss")
        }
        .buttonStyle(CoastalSecondaryButtonStyle(compact: useCompactButtons))
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .ledgerCard(
      borderColor: suggestion.isUpdate
        ? CoastalPalette.fjordTeal.opacity(0.35)
        : CoastalPalette.duskIndigo.opacity(0.30)
    )
  }

  // MARK: - 3. Planned Rules Ledger

  private var plannedLedgerSection: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(alignment: .center, spacing: 12) {
        VStack(alignment: .leading, spacing: 2) {
          Text(ledgerMode == .byRule ? "Planned rules" : "Upcoming reserve timeline")
            .font(.title3.weight(.bold))
            .foregroundStyle(CoastalPalette.ink)
            .accessibilityAddTraits(.isHeader)
          Text(
            ledgerMode == .byRule
              ? "Pause any rule to release its remaining reserve back into your daily allowance immediately."
              : "Chronological reserves through \(store.plan.end.brief). Log an actual charge to match and release a reserve."
          )
          .font(.subheadline)
          .foregroundStyle(CoastalPalette.inkSecondary)
          .fixedSize(horizontal: false, vertical: true)
        }

        if !isCompact {
          Spacer(minLength: 10)
          modePicker
            .frame(width: 270)
        }
      }

      if isCompact {
        modePicker
      }

      switch ledgerMode {
      case .byRule:
        byRuleLedgerCard
      case .timeline:
        upcomingTimelineCard
      }
    }
  }

  private var modePicker: some View {
    Picker("Planned view mode", selection: $ledgerMode) {
      ForEach(LedgerMode.allCases) { mode in
        Text(mode.rawValue).tag(mode)
      }
    }
    .pickerStyle(.segmented)
    .labelsHidden()
  }

  private var byRuleLedgerCard: some View {
    let allBookings = store.plan.bookings

    return Group {
      if store.plan.rules.isEmpty {
        CoastalEmptyState(
          icon: "calendar.badge.plus",
          title: "No planned expenses yet",
          message: "Add recurring bills, trips, or annual expenses so your daily allowance accounts for them ahead of time.",
          actionTitle: "Plan expense"
        ) {
          openNewRuleSheet()
        }
        .ledgerCard()
      } else {
        VStack(spacing: 0) {
          if !isCompact {
            HStack(spacing: 12) {
              Text("Active")
                .frame(width: 48, alignment: .leading)
              Text("Expense")
                .frame(maxWidth: .infinity, alignment: .leading)
              Text("Schedule")
                .frame(width: 132, alignment: .leading)
              Text("Next")
                .frame(width: 68, alignment: .trailing)
              Text("Remaining")
                .frame(width: 128, alignment: .trailing)
              Text("Reserved")
                .frame(width: 100, alignment: .trailing)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(CoastalPalette.inkTertiary)
            .padding(.horizontal, CoastalMetrics.cardPadding)
            .padding(.vertical, 11)

            Divider()
          }

          ForEach($store.plan.rules) { $rule in
            let booked = allBookings.filter { $0.id == rule.id }
            let total = booked.count * rule.amount
            let isFirst = rule.id == store.plan.rules.first?.id

            if !isFirst {
              Divider()
                .padding(.horizontal, CoastalMetrics.cardPadding)
            }

            if isCompact {
              compactRuleRow(rule: $rule, booked: booked, total: total)
            } else {
              regularRuleRow(rule: $rule, booked: booked, total: total)
            }
          }
        }
        .ledgerCard(padding: 0)
      }
    }
  }

  private func regularRuleRow(
    rule: Binding<Rule>,
    booked: [Booking],
    total: Int
  ) -> some View {
    let r = rule.wrappedValue

    return HStack(spacing: 12) {
      ruleToggle(for: rule)
        .frame(width: 48, alignment: .leading)

      Button {
        store.activeSheet = .rule(r)
      } label: {
        HStack(spacing: 6) {
          Text(r.name)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(r.active ? CoastalPalette.ink : CoastalPalette.inkTertiary)
            .strikethrough(!r.active, color: CoastalPalette.inkTertiary)
            .lineLimit(1)

          if !r.active {
            CoastalBadge("Paused", tone: .amber)
          } else if r.amount < 0 {
            CoastalBadge("Credit", tone: .teal)
          }

          Image(systemName: "chevron.right")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(CoastalPalette.inkTertiary)
        }
        .frame(maxWidth: .infinity, minHeight: touchMinHeight, alignment: .leading)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)

      CoastalBadge(r.frequency.rawValue, tone: .neutral)
        .frame(width: 132, alignment: .leading)

      Text(booked.first?.date.brief ?? "—")
        .font(.subheadline)
        .monospacedDigit()
        .foregroundStyle(r.active ? CoastalPalette.inkSecondary : CoastalPalette.inkTertiary)
        .frame(width: 68, alignment: .trailing)

      Text("\(booked.count) × \(r.amount.usd)")
        .font(.subheadline)
        .monospacedDigit()
        .foregroundStyle(r.active ? CoastalPalette.inkSecondary : CoastalPalette.inkTertiary)
        .frame(width: 128, alignment: .trailing)

      CoastalMoneyText(
        total,
        size: 15,
        weight: .bold,
        color: !r.active
          ? CoastalPalette.inkTertiary
          : (total < 0 ? CoastalPalette.fjordTeal : CoastalPalette.ink)
      )
      .frame(width: 100, alignment: .trailing)
    }
    .padding(.horizontal, CoastalMetrics.cardPadding)
    .padding(.vertical, 8)
    .opacity(r.active ? 1.0 : 0.72)
  }

  private func compactRuleRow(
    rule: Binding<Rule>,
    booked: [Booking],
    total: Int
  ) -> some View {
    let r = rule.wrappedValue

    return VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .center, spacing: 10) {
        ruleToggle(for: rule)

        Button {
          store.activeSheet = .rule(r)
        } label: {
          HStack(spacing: 6) {
            Text(r.name)
              .font(.subheadline.weight(.semibold))
              .foregroundStyle(r.active ? CoastalPalette.ink : CoastalPalette.inkTertiary)
              .strikethrough(!r.active, color: CoastalPalette.inkTertiary)
              .lineLimit(1)
            Image(systemName: "chevron.right")
              .font(.caption2.weight(.semibold))
              .foregroundStyle(CoastalPalette.inkTertiary)
          }
          .frame(maxWidth: .infinity, minHeight: touchMinHeight, alignment: .leading)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)

        CoastalMoneyText(
          total,
          size: 16,
          weight: .bold,
          color: !r.active
            ? CoastalPalette.inkTertiary
            : (total < 0 ? CoastalPalette.fjordTeal : CoastalPalette.ink)
        )
      }

      HStack(spacing: 8) {
        CoastalBadge(r.frequency.rawValue, tone: .neutral)

        if !r.active {
          CoastalBadge("Paused · released", tone: .amber)
        } else if r.amount < 0 {
          CoastalBadge("Credit", tone: .teal)
        }

        Spacer(minLength: 6)

        Text("Next \(booked.first?.date.brief ?? "—") · \(booked.count) × \(r.amount.usd)")
          .font(.caption)
          .monospacedDigit()
          .foregroundStyle(CoastalPalette.inkSecondary)
      }
    }
    .padding(.horizontal, CoastalMetrics.cardPadding)
    .padding(.vertical, 10)
    .opacity(r.active ? 1.0 : 0.72)
  }

  private func ruleToggle(for rule: Binding<Rule>) -> some View {
    let toggle = Toggle(rule.wrappedValue.name, isOn: rule.active)
      .labelsHidden()
      .toggleStyle(.switch)
      .tint(CoastalPalette.fjordTeal)
      .accessibilityLabel("Include \(rule.wrappedValue.name) in budget")

    #if os(macOS)
    return toggle.controlSize(.small)
    #else
    return toggle
    #endif
  }

  private var upcomingTimelineCard: some View {
    let bookings = store.plan.bookings

    return Group {
      if bookings.isEmpty {
        CoastalEmptyState(
          icon: "calendar",
          title: "No upcoming reserves left",
          message: "All planned items have been matched or paused. Add a new planned expense or re-enable a paused rule.",
          actionTitle: "Plan expense"
        ) {
          openNewRuleSheet()
        }
        .ledgerCard()
      } else {
        VStack(spacing: 0) {
          ForEach(Array(bookings.enumerated()), id: \.element.key) { index, booking in
            if index > 0 {
              Divider()
                .padding(.horizontal, CoastalMetrics.cardPadding)
            }
            timelineBookingRow(booking)
          }
        }
        .ledgerCard(padding: 0)
      }
    }
  }

  private func timelineBookingRow(_ booking: Booking) -> some View {
    let weekdayLabel = booking.date.formatted(.dateTime.weekday(.abbreviated))

    return Group {
      if isCompact {
        VStack(alignment: .leading, spacing: 8) {
          HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
              Text(booking.name)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(CoastalPalette.ink)
              Text("\(weekdayLabel), \(booking.date.brief)")
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(CoastalPalette.inkSecondary)
            }

            Spacer(minLength: 8)

            CoastalMoneyText(
              booking.amount,
              size: 16,
              weight: .bold,
              color: booking.amount < 0 ? CoastalPalette.fjordTeal : CoastalPalette.ink
            )
          }

          if booking.amount > 0 {
            Button {
              openMatchingChargeSheet(for: booking)
            } label: {
              Label("Log actual charge matching this reserve", systemImage: "link.badge.plus")
            }
            .buttonStyle(CoastalSecondaryButtonStyle(compact: useCompactButtons))
          } else {
            CoastalBadge("Installment credit adjustment", icon: "minus.circle", tone: .teal)
          }
        }
      } else {
        HStack(spacing: 12) {
          VStack(alignment: .leading, spacing: 1) {
            Text(booking.date.brief)
              .font(.subheadline.weight(.semibold))
              .monospacedDigit()
              .foregroundStyle(CoastalPalette.ink)
            Text(weekdayLabel)
              .font(.caption)
              .foregroundStyle(CoastalPalette.inkTertiary)
          }
          .frame(width: 72, alignment: .leading)

          Text(booking.name)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(CoastalPalette.ink)
            .frame(maxWidth: .infinity, alignment: .leading)

          CoastalMoneyText(
            booking.amount,
            size: 15,
            weight: .semibold,
            color: booking.amount < 0 ? CoastalPalette.fjordTeal : CoastalPalette.ink
          )
          .frame(width: 96, alignment: .trailing)

          if booking.amount > 0 {
            Button {
              openMatchingChargeSheet(for: booking)
            } label: {
              Label("Log actual", systemImage: "link.badge.plus")
            }
            .buttonStyle(CoastalSecondaryButtonStyle(compact: useCompactButtons))
          } else {
            CoastalBadge("Credit", tone: .teal)
              .frame(minWidth: 94, alignment: .trailing)
          }
        }
      }
    }
    .padding(.horizontal, CoastalMetrics.cardPadding)
    .padding(.vertical, 11)
  }

  // MARK: - 4. Matched Reserves Guidance Note

  private var matchedReserveNoteCard: some View {
    HStack(alignment: .top, spacing: 12) {
      Image(systemName: "info.circle.fill")
        .font(.title3)
        .foregroundStyle(CoastalPalette.fjordTeal)
        .accessibilityHidden(true)

      VStack(alignment: .leading, spacing: 4) {
        Text("How matched reserves protect your daily allowance")
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(CoastalPalette.ink)

        Text(
          "When an actual card charge matches a planned reserve, the reserve is released automatically so you never double count. For example, matching a $186.50 grocery trip to the $200.00 Dec 20 Groceries reserve frees $13.50 back into your remaining budget immediately."
        )
        .font(.caption)
        .monospacedDigit()
        .foregroundStyle(CoastalPalette.inkSecondary)
        .fixedSize(horizontal: false, vertical: true)

        Text(
          "Trips are grouped by event, and opening adjustments keep the Dec 18 workbook reserve total intact (including its installment credit). All bank feeds and suggestions are local simulations."
        )
        .font(.caption)
        .foregroundStyle(CoastalPalette.inkTertiary)
        .fixedSize(horizontal: false, vertical: true)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .ledgerCard(tint: CoastalPalette.surfaceTint, borderColor: CoastalPalette.fjordTeal.opacity(0.24))
  }

  // MARK: - Helpers

  private func openNewRuleSheet() {
    store.activeSheet = .rule(
      Rule(name: "", amount: 0, start: snapshot.plus(1), frequency: .monthly)
    )
  }

  private func openMatchingChargeSheet(for booking: Booking) {
    let charge = store.plan.newCharge(
      on: .chase,
      name: booking.name,
      amount: booking.amount,
      pending: false,
      match: booking.key
    )
    store.activeSheet = .charge(charge)
  }
}

// MARK: - Responsive Wrapping Flow Layout

private struct PlannedFlowLayout: Layout {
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
