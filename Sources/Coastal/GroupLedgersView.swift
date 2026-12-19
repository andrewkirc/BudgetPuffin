import SwiftUI

struct GroupLedgersView: View {
  @EnvironmentObject var store: AppStore
  #if os(iOS)
  @Environment(\.horizontalSizeClass) var horizontalSizeClass
  #endif

  private enum EntryFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case charge = "Expenses"
    case estimate = "Planned"
    case refund = "Refunds"
    case transfer = "Repayments"

    var id: Self { self }

    func matches(_ kind: EntryKind) -> Bool {
      switch self {
      case .all: true
      case .charge: kind == .charge
      case .estimate: kind == .estimate
      case .refund: kind == .refund
      case .transfer: kind == .transfer
      }
    }
  }

  @State private var filter: EntryFilter = .all

  private var isCompact: Bool {
    #if os(iOS)
    horizontalSizeClass == .compact
    #else
    false
    #endif
  }

  private var currentLedger: Ledger? {
    store.ledgers.first { $0.id == store.selectedLedgerID } ?? store.ledgers.first
  }

  var body: some View {
    GeometryReader { geo in
      Group {
        if isCompact || geo.size.width < 760 {
          compactLayout
        } else {
          masterDetailLayout
        }
      }
      .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
    }
    .background(CoastalPalette.canvas.ignoresSafeArea())
  }

  // MARK: - Master-Detail Layout (macOS & iPad Regular)

  private var masterDetailLayout: some View {
    HStack(alignment: .top, spacing: 0) {
      ledgerSidebar
        .frame(width: 262)
        .background(CoastalPalette.surfaceSecondary)
        .overlay(alignment: .trailing) {
          Rectangle()
            .fill(CoastalPalette.hairline)
            .frame(width: 1)
        }

      ScrollView {
        VStack(alignment: .leading, spacing: CoastalMetrics.sectionSpacing) {
          if let current = currentLedger {
            ledgerDetail(current, showInlineHeaderActions: true)
          } else {
            emptyLedgersView
          }
        }
        .frame(maxWidth: 960, alignment: .leading)
        .padding(.horizontal, 28)
        .padding(.vertical, 24)
        .frame(maxWidth: .infinity, alignment: .center)
      }
    }
  }

  private var ledgerSidebar: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(alignment: .center, spacing: 8) {
        Text("Group Ledgers")
          .font(.headline.weight(.bold))
          .foregroundStyle(CoastalPalette.ink)
          .accessibilityAddTraits(.isHeader)
        Spacer(minLength: 4)
        Button {
          createNewLedger()
        } label: {
          Label("New", systemImage: "plus")
        }
        .buttonStyle(CoastalPrimaryButtonStyle(compact: true))
      }
      .padding(.horizontal, 16)
      .padding(.vertical, 14)

      Divider().overlay(CoastalPalette.hairline)

      if store.ledgers.isEmpty {
        VStack(spacing: 10) {
          Image(systemName: "person.3")
            .font(.title3)
            .foregroundStyle(CoastalPalette.inkTertiary)
          Text("No ledgers yet")
            .font(.subheadline)
            .foregroundStyle(CoastalPalette.inkSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
      } else {
        ScrollView {
          VStack(spacing: 8) {
            ForEach(store.ledgers) { ledger in
              sidebarLedgerRow(ledger, isSelected: currentLedger?.id == ledger.id)
            }
          }
          .padding(12)
        }
      }
    }
    .frame(maxHeight: .infinity)
  }

  private func sidebarLedgerRow(_ ledger: Ledger, isSelected: Bool) -> some View {
    let tone = kindTone(ledger.kind)
    let remaining = ledger.budget - ledger.spent - ledger.planned
    let isOver = ledger.budget > 0 && remaining < 0

    return Button {
      store.selectedLedgerID = ledger.id
      filter = .all
    } label: {
      VStack(alignment: .leading, spacing: 8) {
        HStack(spacing: 8) {
          Image(systemName: ledger.kind.icon)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(tone.foreground)
            .frame(width: 26, height: 26)
            .background(tone.background, in: Circle())
            .accessibilityHidden(true)

          VStack(alignment: .leading, spacing: 1) {
            Text(ledger.name)
              .font(.subheadline.weight(.semibold))
              .foregroundStyle(CoastalPalette.ink)
              .lineLimit(1)
            Text("\(ledger.kind.rawValue) · \(ledger.people.count) people")
              .font(.caption)
              .foregroundStyle(CoastalPalette.inkSecondary)
              .lineLimit(1)
          }

          Spacer(minLength: 4)
        }

        HStack(alignment: .firstTextBaseline) {
          Text(ledger.spent.usd)
            .font(.subheadline.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(CoastalPalette.ink)
          Spacer(minLength: 4)
          if ledger.budget > 0 {
            Text("of \(coastalCompactUSD(ledger.budget))")
              .font(.caption)
              .monospacedDigit()
              .foregroundStyle(isOver ? CoastalPalette.cliffCrimson : CoastalPalette.inkTertiary)
          } else {
            Text("\(ledger.entries.count) entries")
              .font(.caption)
              .foregroundStyle(CoastalPalette.inkTertiary)
          }
        }

        if ledger.budget > 0 {
          CoastalSegmentedBar(
            segments: [
              CoastalSegmentedBar.Segment(
                id: "spent",
                label: "Spent",
                value: Double(max(0, ledger.spent)),
                color: isOver ? CoastalPalette.cliffCrimson : CoastalPalette.fjordTeal
              ),
              CoastalSegmentedBar.Segment(
                id: "planned",
                label: "Planned",
                value: Double(max(0, ledger.planned)),
                color: CoastalPalette.beaconAmber
              ),
            ],
            total: Double(max(ledger.budget, max(0, ledger.spent) + max(0, ledger.planned))),
            height: 6,
            showLegend: false
          )
        }
      }
      .padding(12)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(
        RoundedRectangle(cornerRadius: 12, style: .continuous)
          .fill(isSelected ? CoastalPalette.surface : Color.clear)
      )
      .overlay(
        RoundedRectangle(cornerRadius: 12, style: .continuous)
          .strokeBorder(
            isSelected ? CoastalPalette.fjordTeal : Color.clear,
            lineWidth: isSelected ? 1.5 : 0
          )
      )
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(isSelected ? [.isSelected] : [])
  }

  // MARK: - Compact Layout (iPhone)

  private var compactLayout: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: CoastalMetrics.sectionSpacing) {
        compactTopSwitcher

        if let current = currentLedger {
          ledgerDetail(current, showInlineHeaderActions: false)
        } else {
          emptyLedgersView
        }
      }
      .padding(.horizontal, 16)
      .padding(.vertical, 16)
    }
  }

  private var compactTopSwitcher: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(alignment: .center, spacing: 8) {
        Text("Group Ledgers")
          .font(.title2.weight(.bold))
          .foregroundStyle(CoastalPalette.ink)
          .accessibilityAddTraits(.isHeader)
        Spacer(minLength: 8)
        Button {
          createNewLedger()
        } label: {
          Label("New", systemImage: "plus")
        }
        .buttonStyle(CoastalPrimaryButtonStyle(compact: true))
      }

      if !store.ledgers.isEmpty {
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: 8) {
            ForEach(store.ledgers) { ledger in
              let isSelected = currentLedger?.id == ledger.id
              Button {
                store.selectedLedgerID = ledger.id
                filter = .all
              } label: {
                HStack(spacing: 6) {
                  Image(systemName: ledger.kind.icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(isSelected ? Color.white : kindTone(ledger.kind).foreground)
                  Text(ledger.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(isSelected ? Color.white : CoastalPalette.ink)
                    .lineLimit(1)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .frame(minHeight: CoastalMetrics.minTouchTarget)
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
          }
          .padding(.vertical, 2)
        }
      }

      if let current = currentLedger {
        HStack(spacing: 8) {
          Button {
            store.activeSheet = .ledger(current)
          } label: {
            Label("Details", systemImage: "slider.horizontal.3")
          }
          .buttonStyle(CoastalSecondaryButtonStyle(compact: true))

          Button {
            store.activeSheet = .ledger(current.reuse())
          } label: {
            Label("Reuse", systemImage: "doc.on.doc")
          }
          .buttonStyle(CoastalSecondaryButtonStyle(compact: true))

          Spacer(minLength: 4)

          Button {
            store.activeSheet = .entry(current.id, current.newEntry())
          } label: {
            Label("Add entry", systemImage: "plus")
          }
          .buttonStyle(CoastalPrimaryButtonStyle(compact: true))
        }
      }
    }
  }

  // MARK: - Active Ledger Detail

  @ViewBuilder
  private func ledgerDetail(_ ledger: Ledger, showInlineHeaderActions: Bool) -> some View {
    let remaining = ledger.budget - ledger.spent - ledger.planned
    let isOverBudget = ledger.budget > 0 && remaining < 0
    let filteredEntries = ledger.entries.filter { filter.matches($0.kind) }

    // 1. Header Card
    VStack(alignment: .leading, spacing: 14) {
      HStack(alignment: .top, spacing: 12) {
        let tone = kindTone(ledger.kind)
        Image(systemName: ledger.kind.icon)
          .font(.system(size: 18, weight: .semibold))
          .foregroundStyle(tone.foreground)
          .frame(width: 42, height: 42)
          .background(tone.background, in: Circle())
          .overlay(
            Circle().strokeBorder(tone.border, lineWidth: 1)
          )
          .accessibilityHidden(true)

        VStack(alignment: .leading, spacing: 5) {
          HStack(spacing: 8) {
            Text(ledger.name)
              .font(.title2.weight(.bold))
              .foregroundStyle(CoastalPalette.ink)
            CoastalBadge(ledger.kind.rawValue, icon: ledger.kind.icon, tone: tone)
          }

          HStack(spacing: 6) {
            HStack(spacing: -6) {
              ForEach(ledger.people) { person in
                CoastalMemberAvatar(name: person.name, colorIndex: person.id, size: 22)
              }
            }
            Text(ledger.people.map(\.name).joined(separator: " · "))
              .font(.caption)
              .foregroundStyle(CoastalPalette.inkSecondary)
              .lineLimit(1)
          }
        }

        Spacer(minLength: 8)

        if showInlineHeaderActions {
          HStack(spacing: 8) {
            Button("Details…") {
              store.activeSheet = .ledger(ledger)
            }
            .buttonStyle(CoastalSecondaryButtonStyle(compact: true))

            Button("Reuse…") {
              store.activeSheet = .ledger(ledger.reuse())
            }
            .buttonStyle(CoastalSecondaryButtonStyle(compact: true))
            .help("Copy people, type, budget, and guests with a clean entry history")

            Button {
              store.activeSheet = .entry(ledger.id, ledger.newEntry())
            } label: {
              Label("Add entry", systemImage: "plus")
            }
            .buttonStyle(CoastalPrimaryButtonStyle(compact: true))
          }
        }
      }

      Text(
        "Event entries stay separate from daily spending, household tabs and bank balances. Repayments are local records only. Reuse copies people, event type, budget, and guests with clean history."
      )
      .font(.caption)
      .foregroundStyle(CoastalPalette.inkSecondary)
      .fixedSize(horizontal: false, vertical: true)
    }
    .ledgerCard()

    // 2. Hero Metrics + Budget Bar + Wedding Per-Guest Banner
    VStack(alignment: .leading, spacing: 16) {
      if isCompact {
        VStack(alignment: .leading, spacing: 14) {
          CoastalMetricTile(
            title: "Spent",
            cents: ledger.spent,
            caption: "After refunds",
            style: .hero
          )
          Divider().overlay(CoastalPalette.hairline)
          HStack(alignment: .top, spacing: 14) {
            CoastalMetricTile(
              title: "Planned",
              cents: ledger.planned,
              caption: "Unpaid estimates",
              style: .standard,
              accent: CoastalPalette.beaconAmber
            )
            Divider().overlay(CoastalPalette.hairline)
            remainingTile(ledger: ledger, remaining: remaining, isOverBudget: isOverBudget)
          }
          .fixedSize(horizontal: false, vertical: true)
        }
      } else {
        HStack(alignment: .top, spacing: 20) {
          CoastalMetricTile(
            title: "Spent",
            cents: ledger.spent,
            caption: "After refunds",
            style: .hero
          )
          Divider().overlay(CoastalPalette.hairline)
          CoastalMetricTile(
            title: "Planned",
            cents: ledger.planned,
            caption: "Unpaid estimates",
            style: .standard,
            accent: CoastalPalette.beaconAmber
          )
          Divider().overlay(CoastalPalette.hairline)
          remainingTile(ledger: ledger, remaining: remaining, isOverBudget: isOverBudget)
        }
        .fixedSize(horizontal: false, vertical: true)
      }

      if ledger.budget > 0 {
        let totalCommitted = max(0, ledger.spent) + max(0, ledger.planned)
        let pctUsed = Int((Double(totalCommitted) / Double(ledger.budget) * 100).rounded())
        VStack(alignment: .leading, spacing: 8) {
          HStack {
            Text("Budget utilization")
              .font(.caption.weight(.semibold))
              .foregroundStyle(CoastalPalette.inkSecondary)
            Spacer()
            Text("\(pctUsed)% committed of \(ledger.budget.usd)")
              .font(.caption.weight(.semibold))
              .monospacedDigit()
              .foregroundStyle(isOverBudget ? CoastalPalette.cliffCrimson : CoastalPalette.inkSecondary)
          }

          CoastalSegmentedBar(
            segments: [
              CoastalSegmentedBar.Segment(
                id: "spent",
                label: "Spent (\(ledger.spent.usd))",
                value: Double(max(0, ledger.spent)),
                color: isOverBudget ? CoastalPalette.cliffCrimson : CoastalPalette.fjordTeal
              ),
              CoastalSegmentedBar.Segment(
                id: "planned",
                label: "Planned (\(ledger.planned.usd))",
                value: Double(max(0, ledger.planned)),
                color: CoastalPalette.beaconAmber
              ),
              CoastalSegmentedBar.Segment(
                id: "remaining",
                label: "Remaining (\(max(0, remaining).usd))",
                value: Double(max(0, remaining)),
                color: CoastalPalette.surfaceSecondary
              ),
            ],
            total: Double(max(ledger.budget, totalCommitted)),
            height: 11,
            showLegend: !isCompact
          )
        }
      }

      // Wedding Expected Cost Per Guest Banner
      if ledger.kind == .wedding && ledger.guests > 0 {
        let perGuest = Int((Double(ledger.spent + ledger.planned) / Double(ledger.guests)).rounded())
        HStack(spacing: 12) {
          Image(systemName: "heart.circle.fill")
            .font(.system(size: 20, weight: .semibold))
            .foregroundStyle(CoastalPalette.puffinCoral)
            .accessibilityHidden(true)

          VStack(alignment: .leading, spacing: 2) {
            Text("Expected cost per guest")
              .font(.subheadline.weight(.semibold))
              .foregroundStyle(CoastalPalette.ink)
            Text("\(ledger.guests) guests · \((ledger.spent + ledger.planned).usd) spent + planned")
              .font(.caption)
              .foregroundStyle(CoastalPalette.inkSecondary)
          }

          Spacer(minLength: 8)

          Text("\(perGuest.usd) / guest")
            .font(.system(size: 17, weight: .bold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(CoastalPalette.puffinCoral)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
          RoundedRectangle(cornerRadius: CoastalMetrics.controlRadius, style: .continuous)
            .fill(CoastalPalette.warmTint)
        )
        .overlay(
          RoundedRectangle(cornerRadius: CoastalMetrics.controlRadius, style: .continuous)
            .strokeBorder(CoastalPalette.puffinCoral.opacity(0.25), lineWidth: 1)
        )
      }
    }
    .ledgerCard()

    // 3. Entries List with Filter Pills
    VStack(alignment: .leading, spacing: 14) {
      CoastalSectionHeader(
        "Entries",
        subtitle: "\(ledger.entries.count) recorded · \(ledger.entries.filter(\.included).count) included"
      ) {
        Button {
          store.activeSheet = .entry(ledger.id, ledger.newEntry())
        } label: {
          Label("Add entry", systemImage: "plus")
        }
        .buttonStyle(CoastalPrimaryButtonStyle(compact: true))
      }

      // Filter pills
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 8) {
          ForEach(EntryFilter.allCases) { option in
            let count = ledger.entries.filter { option.matches($0.kind) }.count
            let active = filter == option
            Button {
              filter = option
            } label: {
              HStack(spacing: 5) {
                Text(option.rawValue)
                  .font(.caption.weight(.semibold))
                Text("\(count)")
                  .font(.caption2.weight(.bold))
                  .monospacedDigit()
                  .padding(.horizontal, 5)
                  .padding(.vertical, 1)
                  .background(
                    (active ? Color.white.opacity(0.22) : CoastalPalette.surfaceSecondary),
                    in: Capsule()
                  )
              }
              .foregroundStyle(active ? Color.white : CoastalPalette.ink)
              .padding(.horizontal, 12)
              .padding(.vertical, 7)
              .frame(minHeight: filterMinHeight)
              .background(
                Capsule(style: .continuous)
                  .fill(active ? CoastalPalette.fjordTeal : CoastalPalette.surface)
              )
              .overlay(
                Capsule(style: .continuous)
                  .strokeBorder(
                    active ? CoastalPalette.fjordTeal : CoastalPalette.hairline,
                    lineWidth: 1
                  )
              )
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(active ? [.isSelected] : [])
          }
        }
        .padding(.vertical, 2)
      }

      if ledger.entries.isEmpty {
        CoastalEmptyState(
          icon: "tray",
          title: "No entries yet",
          message: "Add a purchase, estimate, refund, or repayment to start tracking this event.",
          actionTitle: "Add entry"
        ) {
          store.activeSheet = .entry(ledger.id, ledger.newEntry())
        }
      } else if filteredEntries.isEmpty {
        Text("No \(filter.rawValue.lowercased()) in this ledger.")
          .font(.subheadline)
          .foregroundStyle(CoastalPalette.inkSecondary)
          .padding(.vertical, 10)
      } else {
        ForEach(Array(filteredEntries.enumerated()), id: \.element.id) { index, entry in
          if index > 0 {
            Divider().overlay(CoastalPalette.hairline)
          }
          entryRow(entry, in: ledger)
        }
      }
    }
    .ledgerCard()

    // 4. Settle Up Section
    VStack(alignment: .leading, spacing: 14) {
      CoastalSectionHeader(
        "Settle up",
        subtitle: "Net balances across included expenses, refunds, and repayments"
      )

      let balances = ledger.balances
      VStack(spacing: 10) {
        ForEach(ledger.people) { person in
          let balance = balances[person.id, default: 0]
          HStack(spacing: 10) {
            CoastalMemberAvatar(name: person.name, colorIndex: person.id, size: 30)
            Text(person.name)
              .font(.subheadline.weight(.semibold))
              .foregroundStyle(CoastalPalette.ink)
            Spacer(minLength: 8)
            if balance == 0 {
              CoastalBadge("Settled", icon: "checkmark", tone: .neutral)
            } else if balance > 0 {
              CoastalBadge("Gets back \(balance.usd)", icon: "arrow.down.left", tone: .teal)
            } else {
              CoastalBadge("Owes \((-balance).usd)", icon: "arrow.up.right", tone: .coral)
            }
          }
          .padding(.vertical, 2)
        }
      }

      Divider().overlay(CoastalPalette.hairline)

      let suggestions = ledger.suggestions
      if suggestions.isEmpty {
        HStack(spacing: 14) {
          PuffinMascotView(state: .settled, size: 56, interactive: true)
          VStack(alignment: .leading, spacing: 5) {
            CoastalBadge("All balances settled", icon: "checkmark.circle.fill", tone: .teal)
            Text("Everyone in \(ledger.name) is squared up. No repayments needed.")
              .font(.subheadline)
              .foregroundStyle(CoastalPalette.inkSecondary)
              .fixedSize(horizontal: false, vertical: true)
          }
          Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
          RoundedRectangle(cornerRadius: CoastalMetrics.controlRadius, style: .continuous)
            .fill(CoastalPalette.surfaceTint)
        )
        .overlay(
          RoundedRectangle(cornerRadius: CoastalMetrics.controlRadius, style: .continuous)
            .strokeBorder(CoastalPalette.fjordTeal.opacity(0.22), lineWidth: 1)
        )
      } else {
        VStack(alignment: .leading, spacing: 12) {
          Text("Suggested repayments")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(CoastalPalette.inkSecondary)

          ForEach(Array(suggestions.enumerated()), id: \.element.id) { index, suggestion in
            if index > 0 {
              Divider().overlay(CoastalPalette.hairline)
            }
            suggestionRow(suggestion, in: ledger)
          }
        }
      }
    }
    .ledgerCard()
  }

  // MARK: - Subviews

  private var emptyLedgersView: some View {
    CoastalEmptyState(
      icon: "person.3",
      title: "Start a shared event",
      message: "Track travel, weddings, or family gatherings independently from your everyday budget.",
      actionTitle: "New ledger"
    ) {
      createNewLedger()
    }
    .ledgerCard()
  }

  private func remainingTile(ledger: Ledger, remaining: Int, isOverBudget: Bool) -> some View {
    Group {
      if ledger.budget == 0 {
        CoastalMetricTile(
          title: "Remaining",
          value: "—",
          caption: "Set in Details",
          style: .standard,
          accent: CoastalPalette.inkSecondary
        )
      } else {
        CoastalMetricTile(
          title: isOverBudget ? "Over budget" : "Remaining",
          cents: abs(remaining),
          caption: "Of \(ledger.budget.usd)",
          style: .standard,
          accent: isOverBudget ? CoastalPalette.cliffCrimson : CoastalPalette.fjordTeal
        )
      }
    }
  }

  private func entryRow(_ entry: Entry, in ledger: Ledger) -> some View {
    let dateText = entry.date.formatted(date: .abbreviated, time: .omitted)
    let payerLine =
      "\(dateText) · \(ledger.person(entry.payer))"
      + (entry.kind == .transfer ? " → \(ledger.person(entry.recipient))" : "")
    let hasFX = entry.currency.uppercased() != "USD"
    let hasTreat = entry.treat > 0 && entry.kind != .refund && entry.kind != .transfer

    return VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .center, spacing: 10) {
        Toggle(
          "Include",
          isOn: Binding(
            get: { entry.included },
            set: { flag in
              toggleEntryIncluded(ledgerID: ledger.id, entryID: entry.id, flag: flag)
            }
          )
        )
        .labelsHidden()
        .tint(CoastalPalette.fjordTeal)
        .help("Include in ledger")

        VStack(alignment: .leading, spacing: 3) {
          HStack(spacing: 6) {
            Text(entry.name)
              .font(.headline.weight(.semibold))
              .foregroundStyle(CoastalPalette.ink)
              .strikethrough(!entry.included)
            CoastalBadge(entry.kind.rawValue, tone: entryKindTone(entry.kind))
          }
          Text(payerLine)
            .font(.caption)
            .foregroundStyle(CoastalPalette.inkSecondary)
        }
        .opacity(entry.included ? 1.0 : 0.48)

        Spacer(minLength: 8)

        if !isCompact {
          entryAmountAndActions(entry, in: ledger)
        } else {
          CoastalMoneyText(entry.total, size: 15, weight: .semibold)
            .strikethrough(!entry.included)
            .opacity(entry.included ? 1.0 : 0.48)
        }
      }

      if hasFX || hasTreat {
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: 6) {
            if hasFX {
              CoastalBadge(
                "\(coastalDecimalText(entry.amount)) \(entry.currency.uppercased()) × \(coastalDecimalText(entry.exchange, 4))",
                icon: "globe",
                tone: .indigo
              )
            }
            if hasTreat {
              CoastalBadge(
                "Treat \(entry.usd(entry.treat).usd)",
                icon: "gift.fill",
                tone: .coral
              )
            }
          }
          .padding(.leading, 44)
        }
      }

      if isCompact {
        HStack(spacing: 8) {
          Spacer(minLength: 0)
          if entry.kind == .estimate {
            Button {
              markEntryPaid(ledgerID: ledger.id, entryID: entry.id)
            } label: {
              Label("Mark Paid", systemImage: "checkmark.circle")
            }
            .buttonStyle(CoastalPrimaryButtonStyle(tint: CoastalPalette.fjordTeal, compact: true))
          }
          Button("Edit") {
            store.activeSheet = .entry(ledger.id, entry)
          }
          .buttonStyle(CoastalSecondaryButtonStyle(compact: true))
        }
      }
    }
    .padding(.vertical, 4)
  }

  @ViewBuilder
  private func entryAmountAndActions(_ entry: Entry, in ledger: Ledger) -> some View {
    HStack(spacing: 8) {
      CoastalMoneyText(entry.total, size: 15, weight: .semibold)
        .strikethrough(!entry.included)
        .opacity(entry.included ? 1.0 : 0.48)

      if entry.kind == .estimate {
        Button {
          markEntryPaid(ledgerID: ledger.id, entryID: entry.id)
        } label: {
          Label("Mark Paid", systemImage: "checkmark.circle")
        }
        .buttonStyle(CoastalPrimaryButtonStyle(tint: CoastalPalette.fjordTeal, compact: true))
      }

      Button("Edit") {
        store.activeSheet = .entry(ledger.id, entry)
      }
      .buttonStyle(CoastalSecondaryButtonStyle(compact: true))
    }
  }

  private func suggestionRow(_ suggestion: Entry, in ledger: Ledger) -> some View {
    let payerName = ledger.person(suggestion.payer)
    let recipientName = ledger.person(suggestion.recipient)

    return Group {
      if isCompact {
        VStack(alignment: .leading, spacing: 10) {
          HStack(spacing: 8) {
            CoastalMemberAvatar(name: payerName, colorIndex: suggestion.payer, size: 26)
            Text(payerName)
              .font(.subheadline.weight(.semibold))
              .foregroundStyle(CoastalPalette.ink)
            Image(systemName: "arrow.right")
              .font(.caption.weight(.semibold))
              .foregroundStyle(CoastalPalette.inkTertiary)
            CoastalMemberAvatar(name: recipientName, colorIndex: suggestion.recipient, size: 26)
            Text(recipientName)
              .font(.subheadline.weight(.semibold))
              .foregroundStyle(CoastalPalette.ink)
            Spacer(minLength: 4)
            CoastalMoneyText(suggestion.amount, size: 16, weight: .bold)
          }

          HStack(spacing: 8) {
            Button {
              recordFullRepayment(ledgerID: ledger.id, suggestion: suggestion)
            } label: {
              Label("Record full", systemImage: "checkmark.circle.fill")
            }
            .buttonStyle(CoastalPrimaryButtonStyle(tint: CoastalPalette.fjordTeal, compact: true))

            Button("Partial / Edit…") {
              store.activeSheet = .entry(ledger.id, suggestion)
            }
            .buttonStyle(CoastalSecondaryButtonStyle(compact: true))
          }
        }
      } else {
        HStack(spacing: 10) {
          CoastalMemberAvatar(name: payerName, colorIndex: suggestion.payer, size: 28)
          Text(payerName)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(CoastalPalette.ink)
          Image(systemName: "arrow.right")
            .font(.caption.weight(.semibold))
            .foregroundStyle(CoastalPalette.inkTertiary)
          CoastalMemberAvatar(name: recipientName, colorIndex: suggestion.recipient, size: 28)
          Text(recipientName)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(CoastalPalette.ink)

          Spacer(minLength: 10)

          CoastalMoneyText(suggestion.amount, size: 16, weight: .bold)

          Button {
            recordFullRepayment(ledgerID: ledger.id, suggestion: suggestion)
          } label: {
            Label("Record full", systemImage: "checkmark.circle.fill")
          }
          .buttonStyle(CoastalPrimaryButtonStyle(tint: CoastalPalette.fjordTeal, compact: true))

          Button("Partial / Edit…") {
            store.activeSheet = .entry(ledger.id, suggestion)
          }
          .buttonStyle(CoastalSecondaryButtonStyle(compact: true))
        }
      }
    }
    .padding(.vertical, 4)
  }

  // MARK: - Actions & Styling Helpers

  private var filterMinHeight: CGFloat {
    #if os(iOS)
    CoastalMetrics.minTouchTarget
    #else
    30
    #endif
  }

  private func createNewLedger() {
    var people = store.plan.members
    if people.count == 1 {
      people.append(Member(id: 1, name: "Guest"))
    }
    store.activeSheet = .ledger(Ledger(name: "", kind: .travel, people: people))
  }

  private func toggleEntryIncluded(ledgerID: UUID, entryID: UUID, flag: Bool) {
    guard let li = store.ledgers.firstIndex(where: { $0.id == ledgerID }),
      let ei = store.ledgers[li].entries.firstIndex(where: { $0.id == entryID })
    else { return }
    store.ledgers[li].entries[ei].included = flag
  }

  private func markEntryPaid(ledgerID: UUID, entryID: UUID) {
    guard let li = store.ledgers.firstIndex(where: { $0.id == ledgerID }),
      let ei = store.ledgers[li].entries.firstIndex(where: { $0.id == entryID })
    else { return }
    let entryName = store.ledgers[li].entries[ei].name
    store.ledgers[li].entries[ei].kind = .charge
    store.ledgers[li].entries[ei].included = true
    store.triggerCelebration()
    store.setNoticePublic("Marked \(entryName) as paid.", kind: .success)
  }

  private func recordFullRepayment(ledgerID: UUID, suggestion: Entry) {
    guard let li = store.ledgers.firstIndex(where: { $0.id == ledgerID }) else { return }
    let payer = store.ledgers[li].person(suggestion.payer)
    let recipient = store.ledgers[li].person(suggestion.recipient)
    store.ledgers[li].save(suggestion)
    store.triggerCelebration()
    store.setNoticePublic(
      "Recorded \(suggestion.amount.usd) repayment from \(payer) to \(recipient).",
      kind: .success
    )
  }

  private func kindTone(_ kind: EventKind) -> CoastalBadge.Tone {
    switch kind {
    case .travel: .blue
    case .wedding: .coral
    case .family: .teal
    }
  }

  private func entryKindTone(_ kind: EntryKind) -> CoastalBadge.Tone {
    switch kind {
    case .charge: .neutral
    case .estimate: .amber
    case .refund: .teal
    case .transfer: .blue
    }
  }
}
