import SwiftUI

// MARK: - Shared Tab View

struct SharedTabView: View {
  @EnvironmentObject var store: AppStore
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass

  private var isCompact: Bool {
    #if os(iOS)
    horizontalSizeClass == .compact
    #else
    false
    #endif
  }

  private var decemberPartialCents: Int {
    guard !store.plan.received else { return 0 }
    return store.settlements
      .filter { $0.cycle == .december }
      .reduce(0) { $0 + $1.amount }
  }

  private var januaryPartialCents: Int {
    store.settlements
      .filter { $0.cycle == .january }
      .reduce(0) { $0 + $1.amount }
  }

  private var futurePartialCents: Int {
    store.settlements
      .filter { $0.cycle == .future }
      .reduce(0) { $0 + $1.amount }
  }

  private var unpaidDecemberBeforeCarryover: Int {
    max(0, store.plan.due - decemberPartialCents)
  }

  private var carriedDecemberCents: Int {
    store.carryoverDecember ? unpaidDecemberBeforeCarryover : 0
  }

  private var sharedCharges: [Charge] {
    store.plan.charges.filter { $0.owed > 0 }
  }

  private var activeRuleCards: [Card] {
    Card.allCases.filter { store.plan.cardSplits[$0] != nil }
  }

  private var unassignedRuleCards: [Card] {
    Card.allCases.filter { store.plan.cardSplits[$0] == nil }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: CoastalMetrics.sectionSpacing) {
      householdAndPrivacyCard
      memberBalancesCard
      if !store.plan.isSolo {
        autoSplitRulesCard
        if store.plan.includeOpening {
          decemberCycleCard
        }
        januaryCycleCard
        if store.plan.includeOpening {
          futureCycleCard
        }
        if !store.settlements.isEmpty {
          recordedSettlementsCard
        }
      }
      cashFlowFooter
    }
    .onChange(of: store.plan.received) { _, isReceived in
      if isReceived && store.carryoverDecember {
        store.carryoverDecember = false
      }
    }
  }

  // MARK: - 1. Household & Privacy Strip

  private var householdAndPrivacyCard: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack(alignment: .top, spacing: 12) {
        VStack(alignment: .leading, spacing: 4) {
          Text("Shared Tab")
            .font(.title2.weight(.bold))
            .foregroundStyle(CoastalPalette.ink)
            .accessibilityAddTraits(.isHeader)

          if isCompact {
            VStack(alignment: .leading, spacing: 6) {
              CoastalBadge(
                store.currentHouseholdPreset.rawValue,
                icon: presetIcon(for: store.currentHouseholdPreset),
                tone: store.plan.isSolo ? .neutral : .teal
              )
              Label(
                store.householdSyncEnabled
                  ? "Personal limits private · Shared cards synced"
                  : "Personal limits private · Sync paused",
                systemImage: store.householdSyncEnabled ? "lock.shield.fill" : "pause.circle.fill"
              )
              .font(.caption.weight(.medium))
              .foregroundStyle(CoastalPalette.inkSecondary)
              .fixedSize(horizontal: false, vertical: true)
            }
          } else {
            HStack(spacing: 8) {
              CoastalBadge(
                store.currentHouseholdPreset.rawValue,
                icon: presetIcon(for: store.currentHouseholdPreset),
                tone: store.plan.isSolo ? .neutral : .teal
              )
              Label(
                store.householdSyncEnabled
                  ? "Personal limits private · Shared cards synced"
                  : "Personal limits private · Sync paused",
                systemImage: store.householdSyncEnabled ? "lock.shield.fill" : "pause.circle.fill"
              )
              .font(.caption.weight(.medium))
              .foregroundStyle(CoastalPalette.inkSecondary)
              .lineLimit(2)
            }
          }
        }

        Spacer(minLength: 8)

        VStack(alignment: .trailing, spacing: 2) {
          Text("Outstanding")
            .font(.caption.weight(.medium))
            .foregroundStyle(CoastalPalette.inkSecondary)
          CoastalMoneyText(
            store.effectiveTotalTab,
            size: isCompact ? 22 : 26,
            weight: .bold,
            color: store.effectiveTotalTab == 0 ? CoastalPalette.fjordTeal : CoastalPalette.ink,
            dimCents: true
          )
        }
      }

      // Household Mode Switcher
      VStack(alignment: .leading, spacing: 6) {
        Text("Household mode")
          .font(.caption.weight(.semibold))
          .foregroundStyle(CoastalPalette.inkSecondary)

        HStack(spacing: 8) {
          ForEach(HouseholdPreset.allCases) { preset in
            let isSelected = store.currentHouseholdPreset == preset
            Button {
              store.applyHouseholdPreset(preset)
            } label: {
              HStack(spacing: 6) {
                Image(systemName: presetIcon(for: preset))
                  .font(.system(size: 12, weight: .semibold))
                Text(preset.rawValue)
                  .font(.subheadline.weight(.semibold))
              }
              .foregroundStyle(isSelected ? CoastalPalette.fjordTeal : CoastalPalette.inkSecondary)
              .frame(maxWidth: .infinity, minHeight: controlMinHeight)
              .padding(.horizontal, 10)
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
            .accessibilityAddTraits(isSelected ? .isSelected : [])
          }
        }
      }

      Divider().overlay(CoastalPalette.hairline)

      // Member roster with simulated separate Apple Accounts
      VStack(alignment: .leading, spacing: 8) {
        ForEach(Array(store.plan.members.enumerated()), id: \.element.id) { index, member in
          let meta = store.memberMeta[member.id] ?? MemberProfileMeta.defaultMeta(for: member.id)
          HStack(spacing: 10) {
            CoastalMemberAvatar(
              name: member.name,
              colorIndex: meta.accentIndex,
              size: 32
            )

            VStack(alignment: .leading, spacing: 1) {
              HStack(spacing: 6) {
                Text(member.name)
                  .font(.subheadline.weight(.semibold))
                  .foregroundStyle(CoastalPalette.ink)
                if member.id == Member.owner {
                  CoastalBadge("Cardholder", tone: .neutral)
                }
              }
              Text(meta.appleAccount)
                .font(.caption)
                .foregroundStyle(CoastalPalette.inkSecondary)
                .lineLimit(1)
            }

            Spacer(minLength: 8)

            CoastalBadge(
              meta.sharePersonalLimits ? "Limits visible" : "Private limits",
              icon: meta.sharePersonalLimits ? "eye" : "lock.fill",
              tone: meta.sharePersonalLimits ? .amber : .teal
            )
          }

          if index < store.plan.members.count - 1 {
            Divider().overlay(CoastalPalette.hairline.opacity(0.6))
          }
        }
      }

      Divider().overlay(CoastalPalette.hairline)

      // Quick actions
      actionStrip
    }
    .ledgerCard()
  }

  @ViewBuilder
  private var actionStrip: some View {
    if isCompact {
      LazyVGrid(
        columns: [
          GridItem(.flexible(), spacing: 8),
          GridItem(.flexible(), spacing: 8),
        ],
        spacing: 8
      ) {
        itemizeReceiptButton
        addSharedChargeButton
        manageHouseholdButton
        syncPrivacyButton
      }
    } else {
      HStack(spacing: 10) {
        itemizeReceiptButton
        addSharedChargeButton
        Spacer(minLength: 4)
        manageHouseholdButton
        syncPrivacyButton
      }
    }
  }

  private var itemizeReceiptButton: some View {
    Button {
      store.activeSheet = .receipt(nil)
    } label: {
      Label(isCompact ? "Itemize" : "Itemize receipt…", systemImage: "doc.viewfinder")
        .lineLimit(1)
        .minimumScaleFactor(0.85)
        .frame(maxWidth: isCompact ? .infinity : nil)
    }
    .buttonStyle(CoastalPrimaryButtonStyle(tint: CoastalPalette.puffinCoral))
  }

  private var addSharedChargeButton: some View {
    Button {
      openAddSharedCharge()
    } label: {
      Label(isCompact ? "Add charge" : "Add shared charge", systemImage: "plus")
        .lineLimit(1)
        .minimumScaleFactor(0.85)
        .frame(maxWidth: isCompact ? .infinity : nil)
    }
    .buttonStyle(CoastalSecondaryButtonStyle())
    .disabled(store.plan.isSolo)
    .opacity(store.plan.isSolo ? 0.45 : 1.0)
  }

  private var manageHouseholdButton: some View {
    Button {
      store.activeSheet = .household
    } label: {
      Label(isCompact ? "Household" : "Manage household…", systemImage: "person.2")
        .lineLimit(1)
        .minimumScaleFactor(0.85)
        .frame(maxWidth: isCompact ? .infinity : nil)
    }
    .buttonStyle(CoastalSecondaryButtonStyle())
  }

  private var syncPrivacyButton: some View {
    Button {
      store.activeSheet = .householdSync
    } label: {
      Label(isCompact ? "Sync & privacy" : "Sync & privacy…", systemImage: "lock.shield")
        .lineLimit(1)
        .minimumScaleFactor(0.85)
        .frame(maxWidth: isCompact ? .infinity : nil)
    }
    .buttonStyle(CoastalSecondaryButtonStyle())
  }

  private func openAddSharedCharge() {
    guard !store.plan.isSolo else { return }
    if let ruleCard = Card.allCases.first(where: { store.plan.cardSplits[$0] != nil }) {
      store.activeSheet = .charge(store.plan.newCharge(on: ruleCard))
    } else {
      var charge = store.plan.newCharge(on: .marriott)
      charge.overrideShare = store.plan.everyone
      store.activeSheet = .charge(charge)
    }
  }

  // MARK: - 2. Per-Member Balance Summary

  private var memberBalancesCard: some View {
    VStack(alignment: .leading, spacing: 14) {
      if store.plan.isSolo {
        CoastalEmptyState(
          icon: "person.2",
          title: "Personal-only mode",
          message:
            "You’re currently budgeting solo. Add a household member to split shared cards, itemize receipts, and track settlement cycles.",
          actionTitle: "Add household member"
        ) {
          store.activeSheet = .household
        }
      } else {
        CoastalSectionHeader(
          "Per-member balances",
          subtitle: "Live balances after recorded reimbursements"
        )

        let others = Array(store.plan.members.dropFirst())
        VStack(spacing: 0) {
          ForEach(Array(others.enumerated()), id: \.element.id) { index, person in
            let meta = store.memberMeta[person.id] ?? MemberProfileMeta.defaultMeta(for: person.id)
            let balance = store.effectiveMemberBalance(for: person.id)

            if isCompact {
              VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                  CoastalMemberAvatar(
                    name: person.name,
                    colorIndex: meta.accentIndex,
                    size: 38
                  )

                  VStack(alignment: .leading, spacing: 2) {
                    Text(person.name)
                      .font(.headline.weight(.semibold))
                      .foregroundStyle(CoastalPalette.ink)
                    Text(meta.appleAccount)
                      .font(.caption)
                      .foregroundStyle(CoastalPalette.inkSecondary)
                      .lineLimit(1)
                  }

                  Spacer(minLength: 8)

                  VStack(alignment: .trailing, spacing: 2) {
                    CoastalMoneyText(
                      balance,
                      size: 18,
                      weight: .bold,
                      color: balance == 0 ? CoastalPalette.fjordTeal : CoastalPalette.ink
                    )
                    Text(balance == 0 ? "All settled" : "Owed to you")
                      .font(.caption2.weight(.medium))
                      .foregroundStyle(
                        balance == 0 ? CoastalPalette.fjordTeal : CoastalPalette.inkTertiary
                      )
                  }
                }

                Button {
                  store.activeSheet = .partialSettlement(person.id, .december)
                } label: {
                  Label("Record payment", systemImage: "banknote")
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(CoastalSecondaryButtonStyle())
              }
              .padding(.vertical, 10)
            } else {
              HStack(spacing: 12) {
                CoastalMemberAvatar(
                  name: person.name,
                  colorIndex: meta.accentIndex,
                  size: 38
                )

                VStack(alignment: .leading, spacing: 2) {
                  Text(person.name)
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(CoastalPalette.ink)
                  Text(meta.appleAccount)
                    .font(.caption)
                    .foregroundStyle(CoastalPalette.inkSecondary)
                    .lineLimit(1)
                }

                Spacer(minLength: 8)

                VStack(alignment: .trailing, spacing: 2) {
                  CoastalMoneyText(
                    balance,
                    size: 18,
                    weight: .bold,
                    color: balance == 0 ? CoastalPalette.fjordTeal : CoastalPalette.ink
                  )
                  Text(balance == 0 ? "All settled" : "Owed to you")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(
                      balance == 0 ? CoastalPalette.fjordTeal : CoastalPalette.inkTertiary
                    )
                }

                Button {
                  store.activeSheet = .partialSettlement(person.id, .december)
                } label: {
                  Label("Record payment", systemImage: "banknote")
                    .lineLimit(1)
                }
                .buttonStyle(CoastalSecondaryButtonStyle(compact: true))
              }
              .padding(.vertical, 10)
            }

            if index < others.count - 1 {
              Divider().overlay(CoastalPalette.hairline)
            }
          }
        }
      }
    }
    .ledgerCard()
  }

  // MARK: - 3. Auto-Split Rules by Card

  private var autoSplitRulesCard: some View {
    VStack(alignment: .leading, spacing: 14) {
      CoastalSectionHeader(
        "Auto-split rules by card",
        subtitle: "New charges only · Edit any charge to override"
      ) {
        Menu {
          ForEach(unassignedRuleCards) { card in
            Button(card.rawValue) {
              store.activeSheet = .split(card)
            }
          }
        } label: {
          Label("Add card", systemImage: "plus")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(
              unassignedRuleCards.isEmpty ? CoastalPalette.inkTertiary : CoastalPalette.fjordTeal
            )
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .frame(minHeight: controlMinHeight)
            .background(CoastalPalette.surfaceSecondary, in: Capsule(style: .continuous))
            .overlay(
              Capsule(style: .continuous)
                .strokeBorder(CoastalPalette.hairline, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(unassignedRuleCards.isEmpty)
      }

      if activeRuleCards.isEmpty {
        HStack(spacing: 10) {
          Image(systemName: "creditcard")
            .foregroundStyle(CoastalPalette.inkTertiary)
          Text("No card auto-split rules active. Use Add card to split new charges automatically.")
            .font(.subheadline)
            .foregroundStyle(CoastalPalette.inkSecondary)
        }
        .padding(.vertical, 6)
      } else {
        VStack(spacing: 0) {
          ForEach(Array(activeRuleCards.enumerated()), id: \.element.id) { index, card in
            if let split = store.plan.cardSplits[card] {
              HStack(spacing: 12) {
                Image(systemName: "creditcard.fill")
                  .font(.system(size: 16, weight: .semibold))
                  .foregroundStyle(CoastalPalette.fjordTeal)
                  .frame(width: 32, height: 32)
                  .background(CoastalPalette.surfaceTint, in: Circle())

                VStack(alignment: .leading, spacing: 2) {
                  Text(card.rawValue)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(CoastalPalette.ink)
                  HStack(spacing: 6) {
                    Text(split.title(store.plan.members))
                      .font(.caption.weight(.medium))
                      .monospacedDigit()
                      .foregroundStyle(CoastalPalette.inkSecondary)
                    Text("· New charges only")
                      .font(.caption)
                      .foregroundStyle(CoastalPalette.inkTertiary)
                  }
                }

                Spacer(minLength: 8)

                Button("Edit…") {
                  store.activeSheet = .split(card)
                }
                .buttonStyle(CoastalSecondaryButtonStyle(compact: !isCompact))
                .accessibilityLabel("Edit split for \(card.rawValue)")
              }
              .padding(.vertical, 10)

              if index < activeRuleCards.count - 1 {
                Divider().overlay(CoastalPalette.hairline)
              }
            }
          }
        }
      }
    }
    .ledgerCard()
  }

  // MARK: - 4a. December 21 Cycle

  private var decemberCycleCard: some View {
    VStack(alignment: .leading, spacing: 14) {
      CoastalSectionHeader(
        "December 21 cycle",
        subtitle: "Opening balance and year-end carryover"
      ) {
        HStack(spacing: 8) {
          if store.plan.received {
            CoastalBadge("Received", icon: "checkmark.circle.fill", tone: .teal)
          } else if store.carryoverDecember && unpaidDecemberBeforeCarryover > 0 {
            CoastalBadge("Carried to Jan 21", icon: "arrow.right.circle.fill", tone: .amber)
          }
          CoastalMoneyText(
            store.effectiveDecemberDue,
            size: 20,
            weight: .bold,
            color: store.effectiveDecemberDue == 0 ? CoastalPalette.fjordTeal : CoastalPalette.ink
          )
        }
      }

      VStack(spacing: 8) {
        CoastalKeyValueRow("Opening Dec 21 balance", cents: BudgetSeed.december)

        if store.plan.received {
          CoastalKeyValueRow(
            "Full December payment received today",
            cents: -BudgetSeed.december,
            colored: true
          )
        } else if decemberPartialCents > 0 {
          CoastalKeyValueRow(
            "Partial payments recorded",
            cents: -decemberPartialCents,
            colored: true
          )
        }

        if store.carryoverDecember && unpaidDecemberBeforeCarryover > 0 {
          CoastalKeyValueRow(
            "Carried forward into Jan 21",
            cents: -unpaidDecemberBeforeCarryover,
            detail: "Added to your January 21 cycle below"
          )
        }

        Divider().overlay(CoastalPalette.hairline)

        CoastalKeyValueRow(
          "Remaining due Dec 21",
          cents: store.effectiveDecemberDue,
          strong: true
        )
      }

      Divider().overlay(CoastalPalette.hairline)

      VStack(alignment: .leading, spacing: 10) {
        Toggle("Mark full December payment received today", isOn: $store.plan.received)
          .tint(CoastalPalette.fjordTeal)
          .font(.subheadline)
          .foregroundStyle(CoastalPalette.ink)

        Toggle(
          "Carry unpaid Dec 21 balance forward into Jan 21",
          isOn: $store.carryoverDecember
        )
        .tint(CoastalPalette.beaconAmber)
        .font(.subheadline)
        .foregroundStyle(CoastalPalette.ink)
        .disabled(store.plan.received || unpaidDecemberBeforeCarryover == 0)

        HStack {
          Button {
            store.activeSheet = .partialSettlement(1, .december)
          } label: {
            Label("Record partial payment…", systemImage: "banknote")
          }
          .buttonStyle(CoastalSecondaryButtonStyle())
          .disabled(store.plan.received)

          Spacer()
        }
      }
    }
    .ledgerCard()
  }

  // MARK: - 4b. January 21 Cycle

  private var januaryCycleCard: some View {
    VStack(alignment: .leading, spacing: 14) {
      CoastalSectionHeader(
        "January 21 cycle",
        subtitle: "Opening balance, carryover, and newly shared charges"
      ) {
        CoastalMoneyText(
          store.effectiveJanuaryDue,
          size: 20,
          weight: .bold,
          color: store.effectiveJanuaryDue == 0 ? CoastalPalette.fjordTeal : CoastalPalette.ink
        )
      }

      VStack(spacing: 8) {
        if store.plan.includeOpening {
          CoastalKeyValueRow("Opening Jan 21 balance", cents: store.plan.january)
        }
        if carriedDecemberCents > 0 {
          CoastalKeyValueRow(
            "Carried over from Dec 21",
            cents: carriedDecemberCents,
            badge: "Carryover",
            badgeTone: .amber
          )
        }
        CoastalKeyValueRow("New shared charges", cents: store.plan.split)
        if januaryPartialCents > 0 {
          CoastalKeyValueRow(
            "Partial reimbursements recorded",
            cents: -januaryPartialCents,
            colored: true
          )
        }
        Divider().overlay(CoastalPalette.hairline)
        CoastalKeyValueRow(
          "Remaining due Jan 21",
          cents: store.effectiveJanuaryDue,
          strong: true
        )
      }

      Divider().overlay(CoastalPalette.hairline)

      // Shared charges list with independent settlement due date
      VStack(alignment: .leading, spacing: 10) {
        HStack {
          Text("Shared charges")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(CoastalPalette.ink)
          Spacer()
          Text("Settlement dates stay independent of card due dates")
            .font(.caption)
            .foregroundStyle(CoastalPalette.inkTertiary)
            .multilineTextAlignment(.trailing)
        }

        if sharedCharges.isEmpty {
          Text(
            "No newly split charges yet. Simulate a dinner hold, add a shared charge, or itemize a receipt."
          )
          .font(.subheadline)
          .foregroundStyle(CoastalPalette.inkSecondary)
          .padding(.vertical, 6)
        } else {
          VStack(spacing: 0) {
            ForEach(Array(sharedCharges.enumerated()), id: \.element.id) { index, charge in
              sharedChargeRow(charge)
              if index < sharedCharges.count - 1 {
                Divider().overlay(CoastalPalette.hairline)
              }
            }
          }
        }
      }

      HStack {
        Button {
          store.activeSheet = .partialSettlement(nil, .january)
        } label: {
          Label("Record partial reimbursement…", systemImage: "banknote")
        }
        .buttonStyle(CoastalSecondaryButtonStyle())

        Spacer()
      }
    }
    .ledgerCard()
  }

  @ViewBuilder
  private func sharedChargeRow(_ charge: Charge) -> some View {
    let splitSource = !charge.items.isEmpty
      ? "Itemized (\(charge.items.count))"
      : charge.autoSplit ? "Auto-split" : "Manual"
    let memberShares = store.plan.members.dropFirst().compactMap { member -> String? in
      let shareCents = charge.allocations[member.id] ?? 0
      guard shareCents != 0 else { return nil }
      return "\(member.name) \(shareCents.usd)"
    }.joined(separator: " · ")

    VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .firstTextBaseline, spacing: 8) {
        Button {
          store.activeSheet = .charge(charge)
        } label: {
          HStack(spacing: 5) {
            Text(charge.name)
              .font(.subheadline.weight(.semibold))
              .foregroundStyle(CoastalPalette.fjordTeal)
            Image(systemName: "chevron.right")
              .font(.system(size: 10, weight: .semibold))
              .foregroundStyle(CoastalPalette.fjordTeal.opacity(0.75))
          }
        }
        .buttonStyle(.plain)

        if charge.pending {
          CoastalBadge("Pending", tone: .amber)
        }

        Spacer(minLength: 8)

        CoastalMoneyText(charge.owed, size: 15, weight: .bold)
      }

      HStack(alignment: .center, spacing: 8) {
        VStack(alignment: .leading, spacing: 2) {
          Text("\(charge.card.rawValue) · \(splitSource)")
            .font(.caption)
            .foregroundStyle(CoastalPalette.inkSecondary)
          if !memberShares.isEmpty {
            Text(memberShares)
              .font(.caption)
              .monospacedDigit()
              .foregroundStyle(CoastalPalette.inkTertiary)
          }
        }

        Spacer(minLength: 8)

        if !isCompact {
          SettlementDatePill(
            date: store.settlementDueDate(for: charge.id),
            onChange: { newDate in
              store.setSettlementDueDate(newDate, for: charge.id)
            }
          )

          Button {
            store.activeSheet = .receipt(charge.id)
          } label: {
            Label("Items", systemImage: "list.bullet.rectangle")
          }
          .buttonStyle(CoastalSecondaryButtonStyle(compact: true))
        }
      }

      if isCompact {
        HStack(spacing: 8) {
          SettlementDatePill(
            date: store.settlementDueDate(for: charge.id),
            onChange: { newDate in
              store.setSettlementDueDate(newDate, for: charge.id)
            }
          )

          Spacer()

          Button {
            store.activeSheet = .receipt(charge.id)
          } label: {
            Label("Items", systemImage: "list.bullet.rectangle")
          }
          .buttonStyle(CoastalSecondaryButtonStyle(compact: false))
        }
      }
    }
    .padding(.vertical, 10)
  }

  // MARK: - 4c. Future Cycle (Mar–May / Feb 21)

  private var futureCycleCard: some View {
    let monthlyInstallment = store.plan.future / 3

    return VStack(alignment: .leading, spacing: 14) {
      CoastalSectionHeader(
        "Future cycle",
        subtitle: store.plan.early
          ? "Expected early as one deposit on Feb 21"
          : "Three monthly installments across Mar–May"
      ) {
        CoastalMoneyText(
          store.effectiveFutureDue,
          size: 20,
          weight: .bold,
          color: store.effectiveFutureDue == 0 ? CoastalPalette.fjordTeal : CoastalPalette.ink
        )
      }

      VStack(spacing: 8) {
        CoastalKeyValueRow("Combined Mar–May balance", cents: store.plan.future)
        if futurePartialCents > 0 {
          CoastalKeyValueRow(
            "Partial reimbursements recorded",
            cents: -futurePartialCents,
            colored: true
          )
        }
        Divider().overlay(CoastalPalette.hairline)
        CoastalKeyValueRow(
          "Remaining future balance",
          cents: store.effectiveFutureDue,
          strong: true
        )
      }

      Divider().overlay(CoastalPalette.hairline)

      Toggle(
        "Expect full future balance early on Feb 21",
        isOn: $store.plan.early
      )
      .tint(CoastalPalette.fjordTeal)
      .font(.subheadline)
      .foregroundStyle(CoastalPalette.ink)

      Text(
        store.plan.early
          ? "Follows your checking plan’s early deposit assumption on Feb 21."
          : "Schedules three monthly deposits of \(monthlyInstallment.usd) on Mar 21, Apr 21, and May 21."
      )
      .font(.caption)
      .monospacedDigit()
      .foregroundStyle(CoastalPalette.inkSecondary)

      HStack {
        Button {
          store.activeSheet = .partialSettlement(1, .future)
        } label: {
          Label("Record partial reimbursement…", systemImage: "banknote")
        }
        .buttonStyle(CoastalSecondaryButtonStyle())

        Spacer()
      }
    }
    .ledgerCard()
  }

  // MARK: - 5. Recorded Partial Settlements & Reimbursements

  private var recordedSettlementsCard: some View {
    VStack(alignment: .leading, spacing: 12) {
      CoastalSectionHeader(
        "Recorded settlements",
        subtitle: "\(store.settlements.count) partial payment\(store.settlements.count == 1 ? "" : "s") logged"
      )

      VStack(spacing: 0) {
        ForEach(Array(store.settlements.enumerated()), id: \.element.id) { index, record in
          let memberName =
            store.plan.members.first(where: { $0.id == record.fromMemberId })?.name ?? "Member"
          let meta =
            store.memberMeta[record.fromMemberId]
            ?? MemberProfileMeta.defaultMeta(for: record.fromMemberId)

          HStack(spacing: 12) {
            CoastalMemberAvatar(name: memberName, colorIndex: meta.accentIndex, size: 32)

            VStack(alignment: .leading, spacing: 3) {
              HStack(spacing: 6) {
                Text(memberName)
                  .font(.subheadline.weight(.semibold))
                  .foregroundStyle(CoastalPalette.ink)
                CoastalBadge(record.cycle.rawValue, tone: .blue)
              }
              Text("\(record.date.brief) · \(record.note)")
                .font(.caption)
                .foregroundStyle(CoastalPalette.inkSecondary)
                .lineLimit(2)
            }

            Spacer(minLength: 8)

            CoastalMoneyText(
              record.amount,
              size: 15,
              weight: .semibold,
              colored: true,
              showPlus: true
            )

            Button(role: .destructive) {
              store.removeSettlement(id: record.id)
            } label: {
              Image(systemName: "trash")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(CoastalPalette.cliffCrimson)
                .frame(width: deleteHitSize, height: deleteHitSize)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Delete \(record.amount.usd) settlement from \(memberName)")
          }
          .padding(.vertical, 8)

          if index < store.settlements.count - 1 {
            Divider().overlay(CoastalPalette.hairline)
          }
        }
      }
    }
    .ledgerCard()
  }

  // MARK: - 6. Cash Flow Footer Shortcut

  private var cashFlowFooter: some View {
    Group {
      if isCompact {
        VStack(alignment: .leading, spacing: 12) {
          HStack(spacing: 12) {
            Image(systemName: "chart.xyaxis.line")
              .font(.system(size: 18, weight: .semibold))
              .foregroundStyle(CoastalPalette.fjordTeal)
              .frame(width: 36, height: 36)
              .background(CoastalPalette.surfaceTint, in: Circle())

            VStack(alignment: .leading, spacing: 2) {
              Text("See how settlements affect checking")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(CoastalPalette.ink)
              Text("Inspect deposit timing, Feb 21 vs Mar–May dates, and daily low points.")
                .font(.caption)
                .foregroundStyle(CoastalPalette.inkSecondary)
            }
          }

          Button {
            store.navigate(to: .cashFlow)
          } label: {
            HStack(spacing: 5) {
              Text("View impact in Cash Flow")
              Image(systemName: "arrow.right")
                .font(.system(size: 12, weight: .semibold))
            }
            .frame(maxWidth: .infinity)
          }
          .buttonStyle(CoastalPrimaryButtonStyle(tint: CoastalPalette.fjordTeal))
        }
      } else {
        HStack(spacing: 12) {
          Image(systemName: "chart.xyaxis.line")
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(CoastalPalette.fjordTeal)
            .frame(width: 36, height: 36)
            .background(CoastalPalette.surfaceTint, in: Circle())

          VStack(alignment: .leading, spacing: 2) {
            Text("See how settlements affect checking")
              .font(.subheadline.weight(.semibold))
              .foregroundStyle(CoastalPalette.ink)
            Text("Inspect deposit timing, Feb 21 vs Mar–May dates, and daily low points.")
              .font(.caption)
              .foregroundStyle(CoastalPalette.inkSecondary)
          }

          Spacer(minLength: 8)

          Button {
            store.navigate(to: .cashFlow)
          } label: {
            HStack(spacing: 5) {
              Text("View impact in Cash Flow")
              Image(systemName: "arrow.right")
                .font(.system(size: 12, weight: .semibold))
            }
          }
          .buttonStyle(CoastalPrimaryButtonStyle(tint: CoastalPalette.fjordTeal))
        }
      }
    }
    .ledgerCard(tint: CoastalPalette.surfaceTint, borderColor: CoastalPalette.fjordTeal.opacity(0.24))
  }

  // MARK: - Helpers

  private var controlMinHeight: CGFloat {
    #if os(iOS)
    CoastalMetrics.minTouchTarget
    #else
    32
    #endif
  }

  private var deleteHitSize: CGFloat {
    #if os(iOS)
    CoastalMetrics.minTouchTarget
    #else
    30
    #endif
  }

  private func presetIcon(for preset: HouseholdPreset) -> String {
    switch preset {
    case .solo: "person"
    case .couple: "person.2"
    case .family: "person.3"
    }
  }
}

// MARK: - Independent Settlement Due Date Pill

private struct SettlementDatePill: View {
  let date: Date
  let onChange: (Date) -> Void

  @State private var showingPicker = false
  @State private var draftDate: Date = day(1, 21)

  private var minHeight: CGFloat {
    #if os(iOS)
    CoastalMetrics.minTouchTarget
    #else
    28
    #endif
  }

  var body: some View {
    Button {
      draftDate = date
      showingPicker = true
    } label: {
      HStack(spacing: 5) {
        Image(systemName: "calendar")
          .font(.system(size: 11, weight: .semibold))
        Text("Due \(date.brief)")
          .font(.caption.weight(.semibold))
          .monospacedDigit()
      }
      .foregroundStyle(CoastalPalette.atlanticBlue)
      .padding(.horizontal, 10)
      .frame(minHeight: minHeight)
      .background(CoastalPalette.blueTint, in: Capsule(style: .continuous))
      .overlay(
        Capsule(style: .continuous)
          .strokeBorder(CoastalPalette.atlanticBlue.opacity(0.28), lineWidth: 1)
      )
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Settlement due date \(date.brief)")
    .accessibilityHint("Choose a settlement due date independent of the credit card due date")
    .popover(isPresented: $showingPicker, arrowEdge: .bottom) {
      VStack(alignment: .leading, spacing: 12) {
        Text("Settlement due date")
          .font(.headline.weight(.semibold))
          .foregroundStyle(CoastalPalette.ink)
        Text("Independent of the credit card’s statement due date.")
          .font(.caption)
          .foregroundStyle(CoastalPalette.inkSecondary)

        DatePicker(
          "Due date",
          selection: $draftDate,
          in: snapshot...horizon,
          displayedComponents: .date
        )
        .datePickerStyle(.graphical)
        .labelsHidden()
        .tint(CoastalPalette.fjordTeal)

        HStack(spacing: 6) {
          ForEach(
            [
              ("Dec 21", day(12, 21)),
              ("Jan 21", day(1, 21)),
              ("Feb 21", day(2, 21)),
            ],
            id: \.0
          ) { label, presetDate in
            Button(label) {
              draftDate = presetDate
            }
            .buttonStyle(CoastalSecondaryButtonStyle(compact: true))
          }
          Spacer()
          Button("Apply") {
            onChange(draftDate)
            showingPicker = false
          }
          .buttonStyle(CoastalPrimaryButtonStyle(tint: CoastalPalette.fjordTeal, compact: true))
        }
      }
      .padding(16)
      .frame(width: 310)
      #if os(iOS)
      .presentationCompactAdaptation(.popover)
      #endif
    }
  }
}
