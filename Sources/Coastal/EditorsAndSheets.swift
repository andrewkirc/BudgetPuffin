import SwiftUI

// MARK: - Cross-Platform Sheet Container & Form Primitives

/// Unified cross-platform modal sheet container for BudgetPuffin · Coastal.
/// Renders a native `NavigationStack` with toolbar actions on iOS/iPadOS and a crisp
/// titled desktop modal with header, scroll region, and keyboard-shortcut footer on macOS.
struct CoastalSheetContainer<Content: View>: View {
  let title: String
  var subtitle: String? = nil
  var badge: (text: String, tone: CoastalBadge.Tone)? = nil
  var primaryTitle: String? = "Save"
  var primaryTone: Color = CoastalPalette.puffinCoral
  var primaryDisabled: Bool = false
  var onPrimary: (() -> Void)? = nil
  var cancelTitle: String = "Cancel"
  var onCancel: (() -> Void)? = nil
  var destructiveTitle: String? = nil
  var confirmDestructive: Bool = false
  var destructiveMessage: String = "Delete this record and its contents?"
  var onDestructive: (() -> Void)? = nil
  var macWidth: CGFloat = 520
  var macMaxHeight: CGFloat = 680
  private let content: Content

  @Environment(\.dismiss) private var dismiss
  @State private var showDestructiveConfirm = false

  init(
    title: String,
    subtitle: String? = nil,
    badge: (text: String, tone: CoastalBadge.Tone)? = nil,
    primaryTitle: String? = "Save",
    primaryTone: Color = CoastalPalette.puffinCoral,
    primaryDisabled: Bool = false,
    onPrimary: (() -> Void)? = nil,
    cancelTitle: String = "Cancel",
    onCancel: (() -> Void)? = nil,
    destructiveTitle: String? = nil,
    confirmDestructive: Bool = false,
    destructiveMessage: String = "Delete this record and its contents?",
    onDestructive: (() -> Void)? = nil,
    macWidth: CGFloat = 520,
    macMaxHeight: CGFloat = 680,
    @ViewBuilder content: () -> Content
  ) {
    self.title = title
    self.subtitle = subtitle
    self.badge = badge
    self.primaryTitle = primaryTitle
    self.primaryTone = primaryTone
    self.primaryDisabled = primaryDisabled
    self.onPrimary = onPrimary
    self.cancelTitle = cancelTitle
    self.onCancel = onCancel
    self.destructiveTitle = destructiveTitle
    self.confirmDestructive = confirmDestructive
    self.destructiveMessage = destructiveMessage
    self.onDestructive = onDestructive
    self.macWidth = macWidth
    self.macMaxHeight = macMaxHeight
    self.content = content()
  }

  private func triggerCancel() {
    if let onCancel {
      onCancel()
    } else {
      dismiss()
    }
  }

  private func triggerDestructive() {
    guard let onDestructive else { return }
    if confirmDestructive {
      showDestructiveConfirm = true
    } else {
      onDestructive()
    }
  }

  var body: some View {
    #if os(iOS)
    NavigationStack {
      ZStack {
        CoastalPalette.canvas.ignoresSafeArea()
        ScrollView {
          VStack(alignment: .leading, spacing: 16) {
            if badge != nil || (subtitle != nil && !(subtitle?.isEmpty ?? true)) {
              VStack(alignment: .leading, spacing: 6) {
                if let badge {
                  CoastalBadge(badge.text, tone: badge.tone)
                }
                if let subtitle, !subtitle.isEmpty {
                  Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(CoastalPalette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
              }
            }

            content

            if let destructiveTitle, onDestructive != nil {
              Button(role: .destructive) {
                triggerDestructive()
              } label: {
                HStack {
                  Image(systemName: "trash")
                  Text(destructiveTitle)
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(CoastalPalette.cliffCrimson)
                .frame(maxWidth: .infinity, minHeight: CoastalMetrics.minTouchTarget)
                .background(
                  RoundedRectangle(cornerRadius: CoastalMetrics.controlRadius, style: .continuous)
                    .fill(CoastalPalette.crimsonTint)
                )
                .overlay(
                  RoundedRectangle(cornerRadius: CoastalMetrics.controlRadius, style: .continuous)
                    .strokeBorder(CoastalPalette.cliffCrimson.opacity(0.28), lineWidth: 1)
                )
              }
              .buttonStyle(.plain)
              .padding(.top, 4)
            }
          }
          .padding(16)
        }
      }
      .navigationTitle(title)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button(cancelTitle) {
            triggerCancel()
          }
        }
        if let primaryTitle, let onPrimary {
          ToolbarItem(placement: .confirmationAction) {
            Button(primaryTitle) {
              onPrimary()
            }
            .fontWeight(.semibold)
            .tint(primaryTone)
            .disabled(primaryDisabled)
          }
        }
      }
    }
    .tint(CoastalPalette.fjordTeal)
    .confirmationDialog(destructiveMessage, isPresented: $showDestructiveConfirm, titleVisibility: .visible) {
      Button(destructiveTitle ?? "Delete", role: .destructive) {
        onDestructive?()
      }
      Button("Cancel", role: .cancel) {}
    }
    #else
    VStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 6) {
        HStack(alignment: .center, spacing: 10) {
          Text(title)
            .font(.title2.weight(.bold))
            .foregroundStyle(CoastalPalette.ink)
          if let badge {
            CoastalBadge(badge.text, tone: badge.tone)
          }
          Spacer(minLength: 0)
        }
        if let subtitle, !subtitle.isEmpty {
          Text(subtitle)
            .font(.subheadline)
            .foregroundStyle(CoastalPalette.inkSecondary)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      .padding(.horizontal, 22)
      .padding(.top, 20)
      .padding(.bottom, 14)

      Divider()
        .overlay(CoastalPalette.hairline)

      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          content
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 18)
      }

      Divider()
        .overlay(CoastalPalette.hairline)

      HStack(spacing: 10) {
        if let destructiveTitle, onDestructive != nil {
          Button(role: .destructive) {
            triggerDestructive()
          } label: {
            Text(destructiveTitle)
              .font(.subheadline.weight(.semibold))
              .foregroundStyle(CoastalPalette.cliffCrimson)
              .padding(.horizontal, 12)
              .padding(.vertical, 6)
              .background(
                Capsule(style: .continuous).fill(CoastalPalette.crimsonTint)
              )
              .overlay(
                Capsule(style: .continuous)
                  .strokeBorder(CoastalPalette.cliffCrimson.opacity(0.28), lineWidth: 1)
              )
          }
          .buttonStyle(.plain)
        }

        Spacer(minLength: 8)

        Button(cancelTitle) {
          triggerCancel()
        }
        .buttonStyle(CoastalSecondaryButtonStyle())
        .keyboardShortcut(.cancelAction)

        if let primaryTitle, let onPrimary {
          Button(primaryTitle) {
            onPrimary()
          }
          .buttonStyle(CoastalPrimaryButtonStyle(tint: primaryTone))
          .keyboardShortcut(.defaultAction)
          .disabled(primaryDisabled)
          .opacity(primaryDisabled ? 0.5 : 1)
        }
      }
      .padding(.horizontal, 22)
      .padding(.vertical, 14)
      .background(CoastalPalette.surface)
    }
    .background(CoastalPalette.canvas)
    .tint(CoastalPalette.fjordTeal)
    .frame(minWidth: min(macWidth, 420), idealWidth: macWidth, maxWidth: macWidth)
    .frame(maxHeight: macMaxHeight)
    .confirmationDialog(destructiveMessage, isPresented: $showDestructiveConfirm, titleVisibility: .visible) {
      Button(destructiveTitle ?? "Delete", role: .destructive) {
        onDestructive?()
      }
      Button("Cancel", role: .cancel) {}
    }
    #endif
  }
}

/// Crisp cross-platform text field matching `CoastalDecimalField` surface and focus styling.
private struct CoastalFormTextField: View {
  let label: String
  var prompt: String = ""
  @Binding var text: String
  var disabled: Bool = false
  var autocapitalize: Bool = true
  var monospaced: Bool = false

  @FocusState private var focused: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      if !label.isEmpty {
        Text(label)
          .font(.caption.weight(.semibold))
          .foregroundStyle(CoastalPalette.inkSecondary)
      }
      fieldView
        .padding(.horizontal, 10)
        .padding(.vertical, verticalPadding)
        .frame(minHeight: minHeight)
        .background(
          RoundedRectangle(cornerRadius: CoastalMetrics.controlRadius, style: .continuous)
            .fill(disabled ? CoastalPalette.surfaceSecondary : CoastalPalette.surface)
        )
        .overlay(
          RoundedRectangle(cornerRadius: CoastalMetrics.controlRadius, style: .continuous)
            .strokeBorder(
              focused ? CoastalPalette.fjordTeal : CoastalPalette.hairline,
              lineWidth: focused ? 1.5 : 1
            )
        )
        .disabled(disabled)
        .opacity(disabled ? 0.65 : 1)
    }
  }

  private var minHeight: CGFloat {
    #if os(iOS)
    CoastalMetrics.minTouchTarget
    #else
    32
    #endif
  }

  private var verticalPadding: CGFloat {
    #if os(iOS)
    8
    #else
    6
    #endif
  }

  @ViewBuilder
  private var fieldView: some View {
    let raw = TextField(
      label.isEmpty ? prompt : label,
      text: $text,
      prompt: prompt.isEmpty ? nil : Text(prompt)
    )
    .textFieldStyle(.plain)
    .focused($focused)
    .font(monospaced ? .system(.subheadline, design: .monospaced) : .subheadline)
    .foregroundStyle(CoastalPalette.ink)

    #if os(iOS)
    raw
      .textInputAutocapitalization(autocapitalize ? .sentences : .never)
      .autocorrectionDisabled(!autocapitalize)
    #else
    raw
    #endif
  }
}

/// Compact titled form card used inside sheets.
private struct CoastalFormCard<Content: View>: View {
  var title: String? = nil
  var tint: Color? = nil
  var borderColor: Color? = nil
  private let content: Content

  init(
    title: String? = nil,
    tint: Color? = nil,
    borderColor: Color? = nil,
    @ViewBuilder content: () -> Content
  ) {
    self.title = title
    self.tint = tint
    self.borderColor = borderColor
    self.content = content()
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      if let title, !title.isEmpty {
        Text(title)
          .font(.subheadline.weight(.bold))
          .foregroundStyle(CoastalPalette.ink)
      }
      content
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .ledgerCard(padding: 14, tint: tint, borderColor: borderColor)
  }
}

/// Tactile selectable chip button for presets and multi-select member toggles.
private struct CoastalChipButton: View {
  let title: String
  var icon: String? = nil
  var selected: Bool
  var disabled: Bool = false
  var tint: Color = CoastalPalette.fjordTeal
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack(spacing: 5) {
        if let icon, !icon.isEmpty {
          Image(systemName: icon)
            .font(.caption.weight(.semibold))
        }
        Text(title)
          .font(.caption.weight(.semibold))
          .lineLimit(1)
      }
      .foregroundStyle(selected ? Color.white : CoastalPalette.ink)
      .padding(.horizontal, 11)
      .padding(.vertical, 6)
      .frame(minHeight: chipHeight)
      .background(
        Capsule(style: .continuous)
          .fill(selected ? tint : CoastalPalette.surfaceSecondary)
      )
      .overlay(
        Capsule(style: .continuous)
          .strokeBorder(selected ? tint : CoastalPalette.hairline, lineWidth: 1)
      )
    }
    .buttonStyle(.plain)
    .disabled(disabled)
    .opacity(disabled ? 0.5 : 1)
  }

  private var chipHeight: CGFloat {
    #if os(iOS)
    34
    #else
    28
    #endif
  }
}

// MARK: - Sheet Router

/// Routes every `SheetDestination` case to its dedicated cross-platform Coastal modal sheet.
struct CoastalSheetRouter<ReceiptContent: View>: View {
  @ObservedObject var store: AppStore
  let destination: SheetDestination
  private let receiptView: (UUID?) -> ReceiptContent

  init(
    store: AppStore,
    destination: SheetDestination,
    @ViewBuilder receiptView: @escaping (UUID?) -> ReceiptContent
  ) {
    self.store = store
    self.destination = destination
    self.receiptView = receiptView
  }

  var body: some View {
    switch destination {
    case .budget:
      CoastalBudgetEditorSheet(store: store)
    case .charge(let charge):
      CoastalChargeEditorSheet(store: store, charge: charge)
    case .split(let card):
      CoastalCardSplitEditorSheet(store: store, card: card)
    case .rule(let rule):
      CoastalRuleEditorSheet(store: store, rule: rule)
    case .receipt(let targetID):
      receiptView(targetID)
    case .household:
      CoastalHouseholdEditorSheet(store: store)
    case .simpleFINOnboarding:
      CoastalSimpleFINOnboardingSheet(store: store)
    case .appleCardImport:
      CoastalAppleCardImportSheet(store: store)
    case .householdSync:
      CoastalHouseholdSyncSheet(store: store)
    case .partialSettlement(let memberId, let cycle):
      CoastalPartialSettlementSheet(store: store, initialMemberId: memberId, initialCycle: cycle)
    case .cashItem(let item):
      CoastalCashItemEditorSheet(store: store, existingItem: item)
    case .manualHold(let card):
      CoastalManualHoldSheet(store: store, initialCard: card)
    case .adjustHold(let charge):
      CoastalAdjustHoldSheet(store: store, charge: charge)
    case .simulateRefund(let card):
      CoastalSimulateRefundSheet(store: store, initialCard: card)
    case .account(let account):
      CoastalAccountEditorSheet(store: store, account: account)
    case .loan(let debt):
      CoastalDebtEditorSheet(store: store, debt: debt)
    case .ledger(let ledger):
      CoastalLedgerEditorSheet(store: store, ledger: ledger)
    case .entry(let ledgerID, let entry):
      CoastalEntryEditorSheet(store: store, ledgerID: ledgerID, entry: entry)
    case .reset:
      CoastalResetDemoSheet(store: store)
    }
  }
}

// MARK: - Shared Interactive Split Control

/// Interactive split editor supporting member multi-select, presets, and custom percentages.
struct CoastalSplitChoice: View {
  let members: [Member]
  @Binding var split: Split
  var showCardDefaultButton: Bool = false
  var onUseCardDefault: (() -> Void)? = nil

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(alignment: .center, spacing: 8) {
        Text("Split")
          .font(.caption.weight(.semibold))
          .foregroundStyle(CoastalPalette.inkSecondary)
        CoastalBadge(split.title(members), tone: split == .personal ? .neutral : .teal)
        Spacer(minLength: 4)
        if showCardDefaultButton, let onUseCardDefault {
          Button("Use card default", action: onUseCardDefault)
            .font(.caption.weight(.semibold))
            .foregroundStyle(CoastalPalette.fjordTeal)
            .buttonStyle(.plain)
        }
      }

      // Member multi-select pills
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 8) {
          ForEach(members) { person in
            let isSelected = split.people.contains(person.id)
            let isOnlySelected = split.people == [person.id]
            Button {
              if isSelected {
                split.people.remove(person.id)
              } else {
                split.people.insert(person.id)
              }
              split.otherPercent = nil
            } label: {
              HStack(spacing: 6) {
                CoastalMemberAvatar(name: person.name, colorIndex: person.id, size: 22)
                Text(person.name)
                  .font(.caption.weight(.semibold))
                  .foregroundStyle(isSelected ? CoastalPalette.ink : CoastalPalette.inkSecondary)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                  .font(.caption)
                  .foregroundStyle(isSelected ? CoastalPalette.fjordTeal : CoastalPalette.inkTertiary)
              }
              .padding(.horizontal, 10)
              .padding(.vertical, 6)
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
            .disabled(isOnlySelected)
            .opacity(isOnlySelected ? 0.8 : 1)
          }
        }
      }

      // Quick split presets
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 8) {
          CoastalChipButton(
            title: "Mine",
            selected: split == .personal
          ) {
            split = .personal
          }
          CoastalChipButton(
            title: "Everyone equally",
            selected: split == Split(people: Set(members.map(\.id)))
          ) {
            split = Split(people: Set(members.map(\.id)))
          }
          if members.count == 2 {
            let second = members[1]
            CoastalChipButton(
              title: "\(second.name) only",
              selected: split == Split(people: [second.id])
            ) {
              split = Split(people: [second.id])
            }
          }
        }
      }

      if split.people.contains(Member.owner) && split.people.count > 1 {
        Toggle(
          "Custom percentage",
          isOn: Binding(
            get: { split.otherPercent != nil },
            set: { split.otherPercent = $0 ? 50 : nil }
          )
        )
        .font(.subheadline)
        .foregroundStyle(CoastalPalette.ink)

        if let pct = split.otherPercent {
          VStack(alignment: .leading, spacing: 8) {
            HStack {
              Text("You \(100 - pct)%")
                .font(.caption.weight(.semibold))
                .foregroundStyle(CoastalPalette.fjordTeal)
              Spacer()
              Text("Others \(pct)%")
                .font(.caption.weight(.semibold))
                .foregroundStyle(CoastalPalette.puffinCoral)
            }
            .monospacedDigit()

            HStack(spacing: 12) {
              Slider(
                value: Binding(
                  get: { Double(split.otherPercent ?? pct) },
                  set: { split.otherPercent = Int($0.rounded()) }
                ),
                in: 1...100,
                step: 1
              )
              .accessibilityLabel("Others' percentage")

              Stepper(
                "\(pct)%",
                value: Binding(
                  get: { split.otherPercent ?? pct },
                  set: { split.otherPercent = $0 }
                ),
                in: 1...100
              )
              .labelsHidden()
              .fixedSize()
            }

            if split.people.count > 2 {
              Text("The selected members divide the others’ percentage equally.")
                .font(.caption)
                .foregroundStyle(CoastalPalette.inkSecondary)
            }
          }
          .padding(10)
          .background(
            RoundedRectangle(cornerRadius: CoastalMetrics.controlRadius, style: .continuous)
              .fill(CoastalPalette.surfaceSecondary)
          )
        }
      }
    }
  }
}

// MARK: - 1. CoastalBudgetEditorSheet

struct CoastalBudgetEditorSheet: View {
  @ObservedObject var store: AppStore
  @Environment(\.dismiss) private var dismiss

  @State private var cap: Int
  @State private var checking: Int
  @State private var end: Date
  @State private var weekendPercent: Int
  @State private var excludeToday: Bool

  init(store: AppStore) {
    self.store = store
    _cap = State(initialValue: store.plan.cap)
    _checking = State(initialValue: store.plan.checking)
    _end = State(initialValue: store.plan.end)
    _weekendPercent = State(initialValue: store.plan.weekendPercent)
    _excludeToday = State(initialValue: store.excludeToday)
  }

  private var previewMetrics: (weekday: Int, weekend: Int, average: Int, remaining: Int, days: Int) {
    var draft = store.plan
    draft.cap = cap
    draft.checking = checking
    draft.end = end
    draft.weekendPercent = weekendPercent

    let days = excludeToday ? draft.days : [snapshot] + draft.days
    let weekdays = excludeToday ? draft.weekdays : days.filter { !$0.weekend }.count
    let weekends = days.count - weekdays
    let remaining = draft.remaining
    let available = max(0, remaining)

    let weekdayRate: Int
    let weekendRate: Int
    let averageRate: Int
    if excludeToday {
      weekdayRate = draft.weekday
      weekendRate = draft.weekend
      averageRate = draft.average
    } else {
      let wPool =
        weekdays == 0 ? available : (weekends == 0 ? 0 : share(available, weekendPercent))
      weekdayRate =
        weekdays == 0 ? 0 : Int((Double(available - wPool) / Double(weekdays)).rounded())
      weekendRate =
        weekends == 0 ? 0 : Int((Double(wPool) * 2 / Double(weekends)).rounded())
      averageRate = Int((Double(available) / Double(max(1, days.count))).rounded())
    }
    return (weekdayRate, weekendRate, averageRate, remaining, days.count)
  }

  var body: some View {
    let preview = previewMetrics
    CoastalSheetContainer(
      title: "Edit Spending Plan",
      subtitle: "Starts Dec 18, 2026. Adjusting the window keeps your total cap across the remaining 21sts.",
      primaryTitle: "Apply",
      primaryDisabled: cap <= 0,
      onPrimary: {
        store.plan.cap = cap
        store.plan.checking = checking
        store.plan.end = end
        store.plan.weekendPercent = weekendPercent
        store.excludeToday = excludeToday
        store.setNoticePublic(
          "Updated spending plan through \(end.brief) (\(weekendPercent)% weekend share).",
          kind: .success
        )
        dismiss()
      },
      macWidth: 500
    ) {
      CoastalFormCard(title: "Targets & Window") {
        CoastalAmountField("Total budget", cents: $cap, range: 0...999_999_999)
        CoastalAmountField("Opening checking", cents: $checking, range: -99_999_999...999_999_999)
        DatePicker(
          "Budget through",
          selection: $end,
          in: day(1, 21)...horizon,
          displayedComponents: .date
        )
        .font(.subheadline)
        .foregroundStyle(CoastalPalette.ink)
      }

      CoastalFormCard(title: "Weekday / Weekend Weighting") {
        HStack {
          Text("Weekend share")
            .font(.subheadline.weight(.medium))
            .foregroundStyle(CoastalPalette.ink)
          Spacer()
          CoastalBadge("\(100 - weekendPercent)% weekday · \(weekendPercent)% weekend", tone: .teal)
        }

        HStack(spacing: 12) {
          Slider(
            value: Binding(
              get: { Double(weekendPercent) },
              set: { weekendPercent = Int($0.rounded()) }
            ),
            in: 0...100,
            step: 1
          )
          .accessibilityLabel("Weekend share percentage")
          Stepper(
            "\(weekendPercent)%",
            value: $weekendPercent,
            in: 0...100,
            step: 5
          )
          .labelsHidden()
          .fixedSize()
        }

        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: 8) {
            CoastalChipButton(title: "Even 29%", selected: weekendPercent == 29) {
              weekendPercent = 29
            }
            CoastalChipButton(title: "Balanced 50%", selected: weekendPercent == 50) {
              weekendPercent = 50
            }
            CoastalChipButton(title: "Weekend-heavy 75%", selected: weekendPercent == 75) {
              weekendPercent = 75
            }
          }
        }

        Divider().overlay(CoastalPalette.hairline)

        Toggle(isOn: $excludeToday) {
          VStack(alignment: .leading, spacing: 2) {
            Text("Exclude today from remaining days")
              .font(.subheadline.weight(.medium))
              .foregroundStyle(CoastalPalette.ink)
            Text(
              excludeToday
                ? "Counts tomorrow through \(end.brief) (matches Numbers workbook)."
                : "Includes Dec 18 in the remaining \(preview.days)-day window."
            )
            .font(.caption)
            .foregroundStyle(CoastalPalette.inkSecondary)
          }
        }
      }

      CoastalFormCard(
        title: "Live Allowance Preview",
        tint: CoastalPalette.surfaceTint,
        borderColor: CoastalPalette.fjordTeal.opacity(0.28)
      ) {
        HStack(spacing: 12) {
          CoastalMetricTile(
            title: "Per weekday",
            cents: preview.weekday,
            style: .compact,
            accent: CoastalPalette.fjordTeal
          )
          Divider().frame(height: 36)
          CoastalMetricTile(
            title: "Per weekend",
            cents: preview.weekend,
            style: .compact
          )
          Divider().frame(height: 36)
          CoastalMetricTile(
            title: "Daily avg",
            cents: preview.average,
            style: .compact
          )
        }
        CoastalKeyValueRow(
          preview.remaining < 0 ? "Over budget" : "Remaining room",
          cents: preview.remaining,
          detail: "\(preview.days) days in window",
          strong: true,
          colored: true
        )
      }
    }
  }
}

// MARK: - 2. CoastalChargeEditorSheet

struct CoastalChargeEditorSheet: View {
  @ObservedObject var store: AppStore
  @Environment(\.dismiss) private var dismiss

  @State private var charge: Charge
  private let allowNegative: Bool

  init(store: AppStore, charge: Charge) {
    self.store = store
    _charge = State(initialValue: charge)
    self.allowNegative = charge.amount < 0
  }

  private var existingIndex: Int? {
    store.plan.charges.firstIndex { $0.id == charge.id }
  }

  private var canRemove: Bool {
    guard existingIndex != nil else { return false }
    return charge.id != store.plan.meal || store.plan.phase > 1
  }

  private var isValid: Bool {
    let hasName = !charge.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    let validAmount = allowNegative ? charge.amount != 0 : charge.amount > 0
    return hasName && validAmount
  }

  var body: some View {
    let existing = existingIndex.map { store.plan.charges[$0] }
    let cardRule = store.plan.cardSplits[charge.card]
    let amounts: Amounts =
      charge.items.isEmpty
      ? apportion(charge.amount, weights: charge.defaultSplit.weights)
      : charge.allocations

    CoastalSheetContainer(
      title: existingIndex == nil ? "Add Card Charge" : "Review Charge",
      badge: charge.autoSplit ? ("Auto-split", .teal) : nil,
      primaryTitle: "Save",
      primaryDisabled: !isValid,
      onPrimary: {
        var updated = charge
        updated.name = updated.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if updated.card == .capitalOne { updated.pending = false }
        if let idx = existingIndex {
          store.plan.charges[idx] = updated
        } else {
          store.plan.charges.insert(updated, at: 0)
        }
        store.setNoticePublic(
          "\(updated.name) · Your share \(updated.mine.usd), other shares \(updated.owed.usd).",
          kind: .success
        )
        dismiss()
      },
      destructiveTitle: canRemove ? "Remove Charge" : nil,
      onDestructive: canRemove
        ? {
          if let idx = existingIndex {
            store.plan.charges.remove(at: idx)
            store.setNoticePublic("Charge removed.", kind: .info)
          }
          dismiss()
        }
        : nil,
      macWidth: 540
    ) {
      CoastalFormCard(title: "Charge Details") {
        CoastalFormTextField(label: "Merchant", prompt: "e.g. Harbor Market", text: $charge.name)

        CoastalAmountField(
          "Amount",
          cents: $charge.amount,
          range: allowNegative ? -999_999_999...999_999_999 : 0...999_999_999
        )
        .disabled(!charge.items.isEmpty)
        .opacity(charge.items.isEmpty ? 1 : 0.65)

        HStack {
          Text("Card")
            .font(.subheadline)
            .foregroundStyle(CoastalPalette.ink)
          Spacer()
          Picker("Card", selection: $charge.card) {
            ForEach(Card.allCases) { card in
              Text(card.rawValue).tag(card)
            }
          }
          .labelsHidden()
          .disabled(!charge.items.isEmpty)
        }
        .onChange(of: charge.card) { _, newCard in
          charge.cardShare = store.plan.cardSplits[newCard]
          charge.overrideShare = nil
          if newCard == .capitalOne {
            charge.pending = false
          }
        }

        if charge.card != .capitalOne {
          Toggle("Pending hold", isOn: $charge.pending)
            .font(.subheadline)
            .foregroundStyle(CoastalPalette.ink)
        } else {
          HStack(spacing: 8) {
            Image(systemName: "info.circle")
              .foregroundStyle(CoastalPalette.beaconAmber)
            Text("Pending holds are unavailable on Capital One feeds.")
              .font(.caption)
              .foregroundStyle(CoastalPalette.inkSecondary)
          }
        }
      }

      if !charge.items.isEmpty {
        CoastalFormCard(
          title: "Receipt Itemization",
          tint: CoastalPalette.blueTint,
          borderColor: CoastalPalette.atlanticBlue.opacity(0.28)
        ) {
          Text(
            "This charge has \(charge.items.count) itemized entries. Open Receipt Studio from Card Activity to edit line-item splits."
          )
          .font(.subheadline)
          .foregroundStyle(CoastalPalette.ink)
          Button("Remove itemization and use one split") {
            charge.items = []
          }
          .buttonStyle(CoastalSecondaryButtonStyle(compact: true))
        }
      } else if !store.plan.isSolo {
        CoastalFormCard(title: "Household Split") {
          CoastalSplitChoice(
            members: store.plan.members,
            split: Binding(
              get: { charge.defaultSplit },
              set: { charge.overrideShare = $0 }
            ),
            showCardDefaultButton: charge.overrideShare != nil || charge.cardShare != cardRule,
            onUseCardDefault: {
              charge.cardShare = cardRule
              charge.overrideShare = nil
            }
          )
        }
      }

      CoastalFormCard(title: "Reserve Match") {
        HStack {
          Text("Match planned reserve")
            .font(.subheadline)
            .foregroundStyle(CoastalPalette.ink)
          Spacer()
          Picker("Reserve", selection: $charge.match) {
            Text("Unplanned").tag(String?.none)
            if let existingKey = existing?.match {
              Text("Keep original match").tag(Optional(existingKey))
            }
            ForEach(store.plan.bookings.filter { $0.amount > 0 }, id: \.key) { booking in
              Text("\(booking.name) · \(booking.date.brief) · \(booking.amount.usd)")
                .tag(Optional(booking.key))
            }
          }
          .labelsHidden()
        }
        Text("Matching releases the planned reserve so your budget is never counted twice.")
          .font(.caption)
          .foregroundStyle(CoastalPalette.inkSecondary)
      }

      CoastalFormCard(
        title: "Live Breakdown",
        tint: CoastalPalette.surfaceTint,
        borderColor: CoastalPalette.fjordTeal.opacity(0.26)
      ) {
        ForEach(store.plan.members) { member in
          let cents = amounts[member.id] ?? 0
          HStack(spacing: 10) {
            CoastalMemberAvatar(name: member.name, colorIndex: member.id, size: 26)
            Text(member.name)
              .font(.subheadline.weight(.medium))
              .foregroundStyle(CoastalPalette.ink)
            Spacer()
            CoastalMoneyText(cents, size: 15, weight: .semibold)
          }
        }
      }
    }
  }
}

// MARK: - 3. CoastalCardSplitEditorSheet

struct CoastalCardSplitEditorSheet: View {
  @ObservedObject var store: AppStore
  let card: Card
  @Environment(\.dismiss) private var dismiss

  @State private var split: Split

  init(store: AppStore, card: Card) {
    self.store = store
    self.card = card
    _split = State(initialValue: store.plan.cardSplits[card] ?? store.plan.everyone)
  }

  var body: some View {
    let hasRule = store.plan.cardSplits[card] != nil
    let example = apportion(10_000, weights: split.weights)

    CoastalSheetContainer(
      title: "Auto-Split Rule",
      subtitle: card.rawValue,
      badge: hasRule ? ("Active", .teal) : ("New Rule", .neutral),
      primaryTitle: "Save Rule",
      primaryDisabled: split.people == [Member.owner],
      onPrimary: {
        store.plan.cardSplits[card] = split
        store.reconcileHouseholdChanges()
        store.setNoticePublic(
          "Saved \(split.title(store.plan.members)) auto-split rule for \(card.rawValue).",
          kind: .success
        )
        dismiss()
      },
      destructiveTitle: hasRule ? "Turn off auto-split" : nil,
      onDestructive: hasRule
        ? {
          store.plan.cardSplits[card] = nil
          store.reconcileHouseholdChanges()
          store.setNoticePublic("Turned off auto-split for \(card.rawValue).", kind: .info)
          dismiss()
        }
        : nil,
      macWidth: 490
    ) {
      CoastalFormCard(title: "Default Split for New Charges") {
        CoastalSplitChoice(members: store.plan.members, split: $split)
      }

      CoastalFormCard(
        title: "Example on a $100.00 Charge",
        tint: CoastalPalette.surfaceTint,
        borderColor: CoastalPalette.fjordTeal.opacity(0.25)
      ) {
        ForEach(store.plan.members) { member in
          HStack(spacing: 10) {
            CoastalMemberAvatar(name: member.name, colorIndex: member.id, size: 24)
            Text(member.name)
              .font(.subheadline)
              .foregroundStyle(CoastalPalette.ink)
            Spacer()
            CoastalMoneyText(example[member.id] ?? 0, size: 15, weight: .semibold)
          }
        }
      }

      CoastalNoticeBanner(
        "Existing charges keep their captured split, including pending holds that post later with a tip.",
        icon: "info.circle.fill",
        tone: .blue
      )
    }
  }
}

// MARK: - 4. CoastalRuleEditorSheet

struct CoastalRuleEditorSheet: View {
  @ObservedObject var store: AppStore
  @Environment(\.dismiss) private var dismiss

  @State private var rule: Rule

  init(store: AppStore, rule: Rule) {
    self.store = store
    _rule = State(initialValue: rule)
  }

  private var existingIndex: Int? {
    store.plan.rules.firstIndex { $0.id == rule.id }
  }

  private var remainingCount: Int {
    let taken = Set(store.plan.charges.compactMap { $0.match })
    return rule.dates(through: store.plan.end).filter {
      !taken.contains(Booking(id: rule.id, date: $0, name: rule.name, amount: rule.amount).key)
    }.count
  }

  private var isValid: Bool {
    rule.amount != 0
      && !rule.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && (rule.frequency == .once || rule.start <= rule.until)
  }

  var body: some View {
    let count = remainingCount
    let total = count * rule.amount

    CoastalSheetContainer(
      title: existingIndex == nil ? "Plan Expense" : "Edit Planned Expense",
      primaryTitle: "Save",
      primaryDisabled: !isValid,
      onPrimary: {
        var updated = rule
        updated.name = updated.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if updated.frequency == .once { updated.until = horizon }
        if let idx = existingIndex {
          store.plan.rules[idx] = updated
        } else {
          store.plan.rules.append(updated)
        }
        store.setNoticePublic(
          "\(updated.name) · \(count) entries totaling \(total.usd).",
          kind: .success
        )
        dismiss()
      },
      destructiveTitle: existingIndex != nil ? "Remove Plan" : nil,
      onDestructive: existingIndex != nil
        ? {
          if let idx = existingIndex {
            store.plan.rules.remove(at: idx)
            store.setNoticePublic("Planned expense removed.", kind: .info)
          }
          dismiss()
        }
        : nil,
      macWidth: 470
    ) {
      CoastalFormCard(title: "Expense Schedule") {
        CoastalFormTextField(label: "Name", prompt: "e.g. Groceries or Credit", text: $rule.name)

        VStack(alignment: .leading, spacing: 4) {
          CoastalAmountField(
            "Amount",
            cents: $rule.amount,
            range: -999_999_999...999_999_999
          )
          Text("Use a negative amount for a scheduled credit or installment rebate.")
            .font(.caption)
            .foregroundStyle(CoastalPalette.inkTertiary)
        }

        HStack {
          Text("Repeat")
            .font(.subheadline)
            .foregroundStyle(CoastalPalette.ink)
          Spacer()
          Picker("Repeat", selection: $rule.frequency) {
            ForEach(Frequency.allCases, id: \.self) { freq in
              Text(freq.rawValue).tag(freq)
            }
          }
          .labelsHidden()
        }

        DatePicker(
          "First date",
          selection: $rule.start,
          in: snapshot...horizon,
          displayedComponents: .date
        )
        .font(.subheadline)
        .foregroundStyle(CoastalPalette.ink)
        .onChange(of: rule.start) { _, newStart in
          if rule.until < newStart { rule.until = newStart }
        }

        if rule.frequency != .once {
          DatePicker(
            "Last date",
            selection: $rule.until,
            in: snapshot...horizon,
            displayedComponents: .date
          )
          .font(.subheadline)
          .foregroundStyle(CoastalPalette.ink)
        }

        Toggle("Include in budget", isOn: $rule.active)
          .font(.subheadline)
          .foregroundStyle(CoastalPalette.ink)
      }

      CoastalFormCard(
        title: "Budget Impact Through \(store.plan.end.brief)",
        tint: CoastalPalette.surfaceTint,
        borderColor: CoastalPalette.fjordTeal.opacity(0.25)
      ) {
        CoastalKeyValueRow(
          "\(count) remaining × \(rule.amount.usd)",
          cents: total,
          strong: true,
          colored: total < 0
        )
      }
    }
  }
}

// MARK: - 5. CoastalHouseholdEditorSheet

struct CoastalHouseholdEditorSheet: View {
  @ObservedObject var store: AppStore
  @Environment(\.dismiss) private var dismiss

  @State private var people: [Member]
  @State private var opening: Bool
  @State private var emails: [Int: String]
  @State private var presetWarning: String? = nil

  init(store: AppStore) {
    self.store = store
    _people = State(initialValue: store.plan.members)
    _opening = State(initialValue: store.plan.includeOpening)
    var map = [Int: String]()
    for member in store.plan.members {
      map[member.id] =
        store.memberMeta[member.id]?.appleAccount
        ?? MemberProfileMeta.defaultMeta(for: member.id).appleAccount
    }
    _emails = State(initialValue: map)
  }

  private var isValid: Bool {
    let names = people.map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
    return !names.contains("") && Set(names).count == names.count
  }

  private var isRemovingExistingMember: Bool {
    store.plan.members.contains { prior in !people.contains { $0.id == prior.id } }
  }

  private var matchingPreset: HouseholdPreset? {
    switch people.count {
    case 1: .solo
    case 2: .couple
    case 3: .family
    default: nil
    }
  }

  private func selectPreset(_ preset: HouseholdPreset) {
    let targetIDs = Set(preset.members.map(\.id))
    let blocked = store.plan.members.first { prior in
      !targetIDs.contains(prior.id) && store.plan.charges.contains { $0.involves(prior.id) }
    }
    if let blocked {
      presetWarning =
        "Reassign \(blocked.name)’s active charges before switching to \(preset.rawValue)."
      return
    }
    presetWarning = nil
    let wasSolo = people.count == 1
    people = preset.members.map { template in
      if let existing = people.first(where: { $0.id == template.id }) {
        return existing
      }
      return template
    }
    for member in people where emails[member.id] == nil {
      emails[member.id] = MemberProfileMeta.defaultMeta(for: member.id).appleAccount
    }
    if wasSolo && preset != .solo {
      opening = true
    } else if preset == .solo {
      opening = false
    }
  }

  var body: some View {
    CoastalSheetContainer(
      title: "Household",
      subtitle: "You hold the primary card. Add people to share purchases, or keep only yourself for a personal budget.",
      primaryTitle: "Save Household",
      primaryDisabled: !isValid,
      onPrimary: {
        store.plan.includeOpening = opening
        let cleaned = people.map {
          Member(id: $0.id, name: $0.name.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        store.plan.setHousehold(cleaned)
        store.reconcileHouseholdChanges()
        for member in store.plan.members {
          var meta = store.memberMeta[member.id] ?? MemberProfileMeta.defaultMeta(for: member.id)
          let rawEmail = (emails[member.id] ?? meta.appleAccount)
            .trimmingCharacters(in: .whitespacesAndNewlines)
          if !rawEmail.isEmpty {
            meta.appleAccount = rawEmail
          }
          store.memberMeta[member.id] = meta
        }
        store.setNoticePublic(
          "Saved household (\(store.plan.members.count) \(store.plan.members.count == 1 ? "person" : "people")).",
          kind: .success
        )
        dismiss()
      },
      macWidth: 520
    ) {
      CoastalFormCard(title: "Quick Mode Presets") {
        HStack(spacing: 8) {
          ForEach(HouseholdPreset.allCases) { preset in
            CoastalChipButton(
              title: preset.rawValue,
              selected: matchingPreset == preset
            ) {
              selectPreset(preset)
            }
          }
          Spacer()
        }
        if let presetWarning {
          CoastalNoticeBanner(presetWarning, icon: "exclamationmark.triangle.fill", tone: .amber)
        }
      }

      CoastalFormCard(title: "Members & Apple Accounts (Simulated)") {
        VStack(spacing: 12) {
          ForEach($people) { $person in
            let inUse = store.plan.charges.contains { $0.involves(person.id) }
            VStack(alignment: .leading, spacing: 8) {
              HStack(spacing: 10) {
                CoastalMemberAvatar(name: person.name, colorIndex: person.id, size: 32)
                CoastalFormTextField(label: "", prompt: "Display name", text: $person.name)

                if person.id == Member.owner {
                  CoastalBadge("Cardholder", tone: .teal)
                } else if inUse {
                  CoastalBadge("In use", icon: "lock.fill", tone: .amber)
                } else {
                  Button("Remove", role: .destructive) {
                    let id = person.id
                    people.removeAll { $0.id == id }
                  }
                  .font(.caption.weight(.semibold))
                  .foregroundStyle(CoastalPalette.cliffCrimson)
                  .buttonStyle(.plain)
                }
              }

              CoastalFormTextField(
                label: "Apple Account (simulated)",
                prompt: "name@icloud.example",
                text: Binding(
                  get: {
                    emails[person.id]
                      ?? MemberProfileMeta.defaultMeta(for: person.id).appleAccount
                  },
                  set: { emails[person.id] = $0 }
                ),
                autocapitalize: false
              )

              if person.id != Member.owner && inUse {
                Text("Reassign this person’s charges before removing them.")
                  .font(.caption)
                  .foregroundStyle(CoastalPalette.inkTertiary)
              }
            }
            .padding(10)
            .background(
              RoundedRectangle(cornerRadius: CoastalMetrics.controlRadius, style: .continuous)
                .fill(CoastalPalette.surfaceSecondary)
            )
          }
        }

        Button {
          let nextID = max(1, (people + store.plan.members).map(\.id).max() ?? 0) + 1
          people.append(Member(id: nextID, name: "Member \(nextID + 1)"))
          emails[nextID] = MemberProfileMeta.defaultMeta(for: nextID).appleAccount
        } label: {
          Label("Add person", systemImage: "person.badge.plus")
        }
        .buttonStyle(CoastalSecondaryButtonStyle(compact: true))
      }

      if let second = people.first(where: { $0.id == 1 }) {
        CoastalFormCard {
          Toggle("Include sample opening balances for \(second.name)", isOn: $opening)
            .font(.subheadline)
            .foregroundStyle(CoastalPalette.ink)
        }
      }

      if isRemovingExistingMember {
        CoastalNoticeBanner(
          "Removing a member also removes their planning accounts, loans and assumptions. Event ledgers stay separate.",
          icon: "exclamationmark.triangle.fill",
          tone: .amber
        )
      }

      if !isValid {
        CoastalNoticeBanner(
          "Use a unique, non-empty display name for each household member.",
          icon: "exclamationmark.circle.fill",
          tone: .crimson
        )
      }
    }
  }
}

// MARK: - 6. CoastalSimpleFINOnboardingSheet

struct CoastalSimpleFINOnboardingSheet: View {
  @ObservedObject var store: AppStore
  @Environment(\.dismiss) private var dismiss

  @State private var step = 0
  @State private var selectedInstitutions: Set<String> = [
    "American Express", "Chase", "Betterment", "Capital One",
  ]
  @State private var token: String
  @State private var mapMarriottRule = true

  private struct InstitutionOption: Identifiable {
    let id: String
    let name: String
    let accounts: String
    let coverage: PendingCoverage
  }

  private let institutions: [InstitutionOption] = [
    InstitutionOption(
      id: "American Express",
      name: "American Express",
      accounts: "Marriott AMEX Business, Other Amex",
      coverage: .supported
    ),
    InstitutionOption(
      id: "Chase",
      name: "Chase",
      accounts: "Chase Sapphire / Freedom",
      coverage: .supported
    ),
    InstitutionOption(
      id: "Betterment",
      name: "Betterment",
      accounts: "Betterment Checking",
      coverage: .supported
    ),
    InstitutionOption(
      id: "Capital One",
      name: "Capital One",
      accounts: "Capital One (posted only — no pending holds)",
      coverage: .unavailable
    ),
    InstitutionOption(
      id: "Discover",
      name: "Discover",
      accounts: "Discover Savings / Card",
      coverage: .supported
    ),
  ]

  init(store: AppStore) {
    self.store = store
    _token = State(initialValue: store.simpleFINSetupToken)
  }

  private var primaryTitle: String {
    switch step {
    case 0: "Continue"
    case 1: "Review Accounts"
    default: "Complete simulated link"
    }
  }

  private var primaryDisabled: Bool {
    switch step {
    case 0: selectedInstitutions.isEmpty
    case 1: token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    default: false
    }
  }

  var body: some View {
    CoastalSheetContainer(
      title: "SimpleFIN Bridge Setup",
      subtitle: "User-owned read-only bank sync directly from your device — no developer server.",
      badge: ("Local Simulation · No real credentials", .blue),
      primaryTitle: primaryTitle,
      primaryTone: step == 2 ? CoastalPalette.fjordTeal : CoastalPalette.puffinCoral,
      primaryDisabled: primaryDisabled,
      onPrimary: {
        if step < 2 {
          step += 1
        } else {
          if mapMarriottRule && !store.plan.isSolo && store.plan.cardSplits[.marriott] == nil {
            store.plan.cardSplits[.marriott] = Split(people: [0, 1])
          }
          store.completeSimpleFINOnboarding(
            token: token,
            selectedInstitutions: Array(selectedInstitutions)
          )
          dismiss()
        }
      },
      macWidth: 560
    ) {
      CoastalNoticeBanner(
        "Local Simulation · No real bank credentials or network calls are made in this prototype.",
        icon: "shield.lefthalf.filled",
        tone: .blue
      )

      // Step Indicator
      HStack(spacing: 8) {
        stepPill(index: 0, title: "1. Institutions")
        stepPill(index: 1, title: "2. Setup Token")
        stepPill(index: 2, title: "3. Review & Map")
      }

      if step == 0 {
        CoastalFormCard(title: "Choose Simulated Institutions") {
          VStack(spacing: 10) {
            ForEach(institutions) { inst in
              let isOn = selectedInstitutions.contains(inst.id)
              Button {
                if isOn {
                  selectedInstitutions.remove(inst.id)
                } else {
                  selectedInstitutions.insert(inst.id)
                }
              } label: {
                HStack(spacing: 12) {
                  Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isOn ? CoastalPalette.fjordTeal : CoastalPalette.inkTertiary)
                  VStack(alignment: .leading, spacing: 2) {
                    Text(inst.name)
                      .font(.subheadline.weight(.semibold))
                      .foregroundStyle(CoastalPalette.ink)
                    Text(inst.accounts)
                      .font(.caption)
                      .foregroundStyle(CoastalPalette.inkSecondary)
                  }
                  Spacer(minLength: 8)
                  CoastalBadge(
                    inst.coverage.rawValue,
                    tone: inst.coverage == .supported ? .teal : .amber
                  )
                }
                .padding(10)
                .background(
                  RoundedRectangle(cornerRadius: CoastalMetrics.controlRadius, style: .continuous)
                    .fill(isOn ? CoastalPalette.surfaceTint : CoastalPalette.surfaceSecondary)
                )
              }
              .buttonStyle(.plain)
            }
          }
          Text(
            "SimpleFIN Bridge ($1.50/mo or $15/yr) requests accounts with pending=1 and a 5-day overlap window. Capital One provides posted transactions only."
          )
          .font(.caption)
          .foregroundStyle(CoastalPalette.inkSecondary)
        }
      } else if step == 1 {
        CoastalFormCard(title: "Single-Use Bridge Setup Token") {
          Text(
            "In production, you sign into SimpleFIN Bridge in your browser, generate a single-use token, and paste it here once. BudgetPuffin never asks for bank passwords."
          )
          .font(.subheadline)
          .foregroundStyle(CoastalPalette.inkSecondary)

          CoastalFormTextField(
            label: "Simulated setup token",
            prompt: "Paste or generate a demo token",
            text: $token,
            autocapitalize: false,
            monospaced: true
          )

          HStack(spacing: 10) {
            Button {
              token = "aHR0cHM6Ly9zaW11bGF0ZWQtYnJpZGdlLmV4YW1wbGUvY2xhaW0vZGVtby0yMDI2MTIxOA=="
            } label: {
              Label("Generate sample setup token", systemImage: "wand.and.stars")
            }
            .buttonStyle(CoastalSecondaryButtonStyle(compact: true))

            Button("Back") { step = 0 }
              .buttonStyle(CoastalSecondaryButtonStyle(compact: true))
          }

          HStack(spacing: 8) {
            CoastalBadge("Stored locally in Keychain (simulated)", icon: "lock.shield.fill", tone: .teal)
            CoastalBadge("Read-only", icon: "eye.fill", tone: .blue)
          }
        }
      } else {
        CoastalFormCard(title: "Opening Balances as of Dec 18, 2026") {
          CoastalKeyValueRow("Betterment Checking", cents: store.plan.checking, badge: "Checking", badgeTone: .teal)
          Divider().overlay(CoastalPalette.hairline)
          ForEach(Card.allCases.filter { $0 != .apple }) { card in
            CoastalKeyValueRow(
              card.rawValue,
              cents: store.plan.posted(card),
              badge: card == .capitalOne ? "Posted only" : "Pending ok",
              badgeTone: card == .capitalOne ? .amber : .neutral
            )
          }
        }

        if !store.plan.isSolo {
          CoastalFormCard(title: "Shared Card Rule Mapping") {
            Toggle(isOn: $mapMarriottRule) {
              VStack(alignment: .leading, spacing: 2) {
                Text("Map Marriott AMEX Business to 50/50 rule once")
                  .font(.subheadline.weight(.medium))
                  .foregroundStyle(CoastalPalette.ink)
                Text("New charges automatically split equally. Existing charges keep their snapshot.")
                  .font(.caption)
                  .foregroundStyle(CoastalPalette.inkSecondary)
              }
            }
          }
        }

        HStack {
          Button("Back to Token") { step = 1 }
            .buttonStyle(CoastalSecondaryButtonStyle(compact: true))
          Spacer()
        }
      }

      if store.simpleFINConnected {
        CoastalFormCard(
          title: "Disconnect Bridge",
          tint: CoastalPalette.crimsonTint.opacity(0.6),
          borderColor: CoastalPalette.cliffCrimson.opacity(0.22)
        ) {
          Text(
            "Disconnecting removes the local token from this prototype. For real accounts, also revoke the app connection inside your SimpleFIN Bridge dashboard."
          )
          .font(.caption)
          .foregroundStyle(CoastalPalette.inkSecondary)
          Button(role: .destructive) {
            store.simpleFINConnected = false
            store.simpleFINSetupToken = ""
            for idx in store.connections.indices where store.connections[idx].source == .simpleFIN {
              store.connections[idx].health = .disconnected
            }
            store.setNoticePublic(
              "Disconnected simulated SimpleFIN Bridge. Manual accounts remain available.",
              kind: .info
            )
            dismiss()
          } label: {
            Label("Disconnect Bridge (simulated)", systemImage: "link.badge.plus")
              .font(.caption.weight(.semibold))
              .foregroundStyle(CoastalPalette.cliffCrimson)
          }
          .buttonStyle(.plain)
        }
      }
    }
  }

  private func stepPill(index: Int, title: String) -> some View {
    let active = step == index
    let completed = step > index
    return Button {
      if index <= step || (index == 1 && !selectedInstitutions.isEmpty) {
        step = index
      }
    } label: {
      HStack(spacing: 4) {
        if completed {
          Image(systemName: "checkmark.circle.fill")
            .font(.caption2)
        }
        Text(title)
          .font(.caption.weight(.semibold))
          .lineLimit(1)
      }
      .foregroundStyle(
        active ? Color.white : (completed ? CoastalPalette.fjordTeal : CoastalPalette.inkSecondary)
      )
      .frame(maxWidth: .infinity)
      .padding(.vertical, 6)
      .background(
        Capsule(style: .continuous)
          .fill(
            active
              ? CoastalPalette.fjordTeal
              : (completed ? CoastalPalette.surfaceTint : CoastalPalette.surfaceSecondary)
          )
      )
    }
    .buttonStyle(.plain)
  }
}

// MARK: - 7. CoastalAppleCardImportSheet

struct CoastalAppleCardImportSheet: View {
  @ObservedObject var store: AppStore
  @Environment(\.dismiss) private var dismiss

  private let sampleRows: [(txID: String, merchant: String, date: String, amount: Int)] = [
    ("apple-sim-2026-12-18-coffee", "Blue Bottle Coffee", "Dec 18", 675),
    ("apple-sim-2026-12-18-transit", "Metro Transit Pass", "Dec 18", 3300),
  ]

  private var alreadyImportedCount: Int {
    sampleRows.filter { store.seenTransactionIDs.contains($0.txID) }.count
  }

  var body: some View {
    CoastalSheetContainer(
      title: "Apple Card Statement Import",
      subtitle: "On-demand CSV / OFX file import for Apple Card activity.",
      badge: ("Local Simulation · Import only", .amber),
      primaryTitle: alreadyImportedCount == sampleRows.count
        ? "Re-run Import (Check Duplicates)"
        : "Import sample Apple Card statement",
      primaryTone: CoastalPalette.fjordTeal,
      onPrimary: {
        store.importAppleCardSample()
        dismiss()
      },
      macWidth: 500
    ) {
      CoastalNoticeBanner(
        "Apple Card does not expose continuous Mac pending feeds in this local prototype. On-demand statement import adds posted charges safely with transaction-ID deduplication.",
        icon: "doc.text.magnifyingglass",
        tone: .blue
      )

      CoastalFormCard(title: "Sample December Statement Preview") {
        VStack(spacing: 10) {
          ForEach(sampleRows, id: \.txID) { row in
            let seen = store.seenTransactionIDs.contains(row.txID)
            HStack(spacing: 10) {
              VStack(alignment: .leading, spacing: 2) {
                Text(row.merchant)
                  .font(.subheadline.weight(.semibold))
                  .foregroundStyle(CoastalPalette.ink)
                Text("Apple Card · \(row.date) · Posted")
                  .font(.caption)
                  .foregroundStyle(CoastalPalette.inkSecondary)
              }
              Spacer()
              if seen {
                CoastalBadge("Imported", icon: "checkmark", tone: .teal)
              }
              CoastalMoneyText(row.amount, size: 15, weight: .semibold)
            }
            if row.txID != sampleRows.last?.txID {
              Divider().overlay(CoastalPalette.hairline)
            }
          }
        }
      }

      if alreadyImportedCount > 0 {
        CoastalNoticeBanner(
          "Running the import again skips all \(alreadyImportedCount) already-seen transaction IDs so your balances and daily allowance stay unchanged.",
          icon: "checkmark.shield.fill",
          tone: .teal
        )
      }
    }
  }
}

// MARK: - 8. CoastalHouseholdSyncSheet

struct CoastalHouseholdSyncSheet: View {
  @ObservedObject var store: AppStore
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    CoastalSheetContainer(
      title: "iCloud Household Sync",
      subtitle: "Separate Apple Accounts with per-account sharing and private personal allowances.",
      badge: ("Local Simulation · CloudKit", .blue),
      primaryTitle: "Done",
      primaryTone: CoastalPalette.fjordTeal,
      onPrimary: {
        store.setNoticePublic(
          store.householdSyncEnabled
            ? "Updated simulated iCloud Household Sync preferences."
            : "Paused simulated iCloud Household Sync.",
          kind: .info
        )
        dismiss()
      },
      cancelTitle: "Close",
      macWidth: 520
    ) {
      CoastalFormCard {
        Toggle(isOn: $store.householdSyncEnabled) {
          VStack(alignment: .leading, spacing: 2) {
            Text("Enable iCloud Household Sync")
              .font(.subheadline.weight(.semibold))
              .foregroundStyle(CoastalPalette.ink)
            Text("Syncs shared card tabs, settlements, and joint rules across separate Apple Accounts.")
              .font(.caption)
              .foregroundStyle(CoastalPalette.inkSecondary)
          }
        }
      }

      CoastalFormCard(title: "Member Privacy & Apple Accounts") {
        VStack(spacing: 12) {
          ForEach(store.plan.members) { member in
            let meta = store.memberMeta[member.id] ?? MemberProfileMeta.defaultMeta(for: member.id)
            let isPrivate = !meta.sharePersonalLimits
            VStack(alignment: .leading, spacing: 8) {
              HStack(spacing: 10) {
                CoastalMemberAvatar(name: member.name, colorIndex: member.id, size: 30)
                VStack(alignment: .leading, spacing: 2) {
                  Text(member.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(CoastalPalette.ink)
                  Text(meta.appleAccount)
                    .font(.caption)
                    .foregroundStyle(CoastalPalette.inkSecondary)
                }
                Spacer()
                CoastalBadge(
                  isPrivate ? "Private" : "Shared",
                  icon: isPrivate ? "lock.fill" : "person.2.fill",
                  tone: isPrivate ? .teal : .amber
                )
              }

              Toggle(
                "Keep personal daily allowance private",
                isOn: Binding(
                  get: { !(store.memberMeta[member.id]?.sharePersonalLimits ?? false) },
                  set: { keepPrivate in
                    var updated =
                      store.memberMeta[member.id] ?? MemberProfileMeta.defaultMeta(for: member.id)
                    updated.sharePersonalLimits = !keepPrivate
                    store.memberMeta[member.id] = updated
                  }
                )
              )
              .font(.subheadline)
              .foregroundStyle(CoastalPalette.ink)
              .disabled(!store.householdSyncEnabled)
            }
            .padding(10)
            .background(
              RoundedRectangle(cornerRadius: CoastalMetrics.controlRadius, style: .continuous)
                .fill(CoastalPalette.surfaceSecondary)
            )
          }
        }
      }

      CoastalFormCard(title: "Shared Bank Accounts") {
        VStack(spacing: 10) {
          ForEach(store.connections.indices, id: \.self) { idx in
            let conn = store.connections[idx]
            Toggle(isOn: $store.connections[idx].isSharedWithHousehold) {
              VStack(alignment: .leading, spacing: 2) {
                Text(conn.accountName)
                  .font(.subheadline.weight(.medium))
                  .foregroundStyle(CoastalPalette.ink)
                Text("\(conn.institution) · \(conn.source.shortTitle)")
                  .font(.caption)
                  .foregroundStyle(CoastalPalette.inkSecondary)
              }
            }
            .disabled(!store.householdSyncEnabled)
            if idx + 1 < store.connections.count {
              Divider().overlay(CoastalPalette.hairline)
            }
          }
        }
      }
    }
  }
}

// MARK: - 9. CoastalPartialSettlementSheet

struct CoastalPartialSettlementSheet: View {
  @ObservedObject var store: AppStore
  @Environment(\.dismiss) private var dismiss

  @State private var memberId: Int
  @State private var cycle: SettlementCycle
  @State private var amount: Int
  @State private var note: String

  init(store: AppStore, initialMemberId: Int?, initialCycle: SettlementCycle) {
    self.store = store
    let defaultMember = initialMemberId ?? store.plan.members.dropFirst().first?.id ?? 1
    _memberId = State(initialValue: defaultMember)
    _cycle = State(initialValue: initialCycle)
    let cycleDue: Int
    switch initialCycle {
    case .december: cycleDue = store.effectiveDecemberDue
    case .january: cycleDue = store.effectiveJanuaryDue
    case .future: cycleDue = store.effectiveFutureDue
    }
    let memberDue = store.effectiveMemberBalance(for: defaultMember)
    _amount = State(initialValue: cycleDue > 0 ? cycleDue : memberDue)
    _note = State(initialValue: "Venmo / Zelle / Transfer (local record)")
  }

  private var otherMembers: [Member] {
    Array(store.plan.members.dropFirst())
  }

  private var cycleRemaining: Int {
    switch cycle {
    case .december: store.effectiveDecemberDue
    case .january: store.effectiveJanuaryDue
    case .future: store.effectiveFutureDue
    }
  }

  private var quickBase: Int {
    cycleRemaining > 0 ? cycleRemaining : store.effectiveMemberBalance(for: memberId)
  }

  var body: some View {
    CoastalSheetContainer(
      title: "Record Settlement",
      subtitle: "Record a full or partial reimbursement toward a shared billing cycle.",
      badge: ("Local record only", .neutral),
      primaryTitle: "Record Payment",
      primaryTone: CoastalPalette.fjordTeal,
      primaryDisabled: otherMembers.isEmpty || amount <= 0,
      onPrimary: {
        store.recordPartialSettlement(
          fromMemberId: memberId,
          amount: amount,
          cycle: cycle,
          note: note
        )
        dismiss()
      },
      macWidth: 480
    ) {
      if otherMembers.isEmpty {
        CoastalEmptyState(
          icon: "person.2",
          title: "No household members yet",
          message: "Add a second person in Household settings before recording shared reimbursements."
        )
      } else {
        CoastalNoticeBanner(
          "Local record only — updates your household tab without moving money or initiating transfers.",
          icon: "checkmark.shield",
          tone: .blue
        )

        CoastalFormCard(title: "Reimbursement Details") {
          HStack {
            Text("Received from")
              .font(.subheadline)
              .foregroundStyle(CoastalPalette.ink)
            Spacer()
            Picker("Member", selection: $memberId) {
              ForEach(otherMembers) { member in
                Text(member.name).tag(member.id)
              }
            }
            .labelsHidden()
          }

          VStack(alignment: .leading, spacing: 6) {
            Text("Apply to cycle")
              .font(.caption.weight(.semibold))
              .foregroundStyle(CoastalPalette.inkSecondary)
            Picker("Cycle", selection: $cycle) {
              ForEach(SettlementCycle.allCases) { item in
                Text(item.rawValue).tag(item)
              }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
          }

          CoastalAmountField("Payment amount", cents: $amount, range: 0...999_999_999)

          HStack(spacing: 8) {
            CoastalChipButton(
              title: "Half (\((quickBase / 2).usd))",
              selected: quickBase > 0 && amount == quickBase / 2,
              disabled: quickBase <= 0
            ) {
              amount = quickBase / 2
            }
            CoastalChipButton(
              title: "Full remaining (\(quickBase.usd))",
              selected: quickBase > 0 && amount == quickBase,
              disabled: quickBase <= 0
            ) {
              amount = quickBase
            }
          }

          CoastalFormTextField(
            label: "Note",
            prompt: "Venmo / Zelle / Transfer (local record)",
            text: $note
          )
        }

        CoastalFormCard(
          title: "Balance Preview",
          tint: CoastalPalette.surfaceTint,
          borderColor: CoastalPalette.fjordTeal.opacity(0.25)
        ) {
          CoastalKeyValueRow("\(cycle.rawValue) currently open", cents: cycleRemaining)
          CoastalKeyValueRow(
            "\(cycle.rawValue) after payment",
            cents: max(0, cycleRemaining - amount),
            strong: true,
            colored: true
          )
        }
      }
    }
  }
}

// MARK: - 10. CoastalCashItemEditorSheet

struct CoastalCashItemEditorSheet: View {
  @ObservedObject var store: AppStore
  @Environment(\.dismiss) private var dismiss

  private let existingItem: CashScheduleItem?

  @State private var name: String
  @State private var isInflow: Bool
  @State private var absAmount: Int
  @State private var date: Date
  @State private var frequency: Frequency
  @State private var category: CashCategory
  @State private var vital: Bool
  @State private var entryState: CashEntryState

  init(store: AppStore, existingItem: CashScheduleItem?) {
    self.store = store
    self.existingItem = existingItem
    if let item = existingItem {
      _name = State(initialValue: item.name)
      _isInflow = State(initialValue: item.amount >= 0)
      _absAmount = State(initialValue: abs(item.amount))
      _date = State(initialValue: min(max(item.date, snapshot), store.plan.end))
      _frequency = State(initialValue: item.frequency)
      _category = State(initialValue: item.category)
      _vital = State(initialValue: item.vital)
      _entryState = State(initialValue: item.state)
    } else {
      _name = State(initialValue: "")
      _isInflow = State(initialValue: false)
      _absAmount = State(initialValue: 0)
      _date = State(initialValue: min(snapshot.plus(3), store.plan.end))
      _frequency = State(initialValue: .once)
      _category = State(initialValue: .bill)
      _vital = State(initialValue: false)
      _entryState = State(initialValue: .included)
    }
  }

  private var signedAmount: Int {
    isInflow ? absAmount : -absAmount
  }

  private var previewOccurrences: Int {
    let draft = CashScheduleItem(
      name: name,
      amount: signedAmount,
      date: date,
      frequency: frequency,
      category: category,
      vital: vital,
      state: entryState
    )
    return draft.occurrences(through: store.plan.end).count
  }

  private var isValid: Bool {
    !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && absAmount > 0
  }

  var body: some View {
    let occurrences = previewOccurrences
    CoastalSheetContainer(
      title: existingItem == nil ? "Add Checking Entry" : "Edit Checking Entry",
      subtitle: "Model custom income, bills, savings transfers, or reimbursements in the checking forecast.",
      primaryTitle: existingItem == nil ? "Add Entry" : "Save Entry",
      primaryDisabled: !isValid,
      onPrimary: {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if var updated = existingItem {
          updated.name = trimmed
          updated.amount = signedAmount
          updated.date = date
          updated.frequency = frequency
          updated.category = category
          updated.vital = vital
          updated.state = entryState
          store.updateCustomCashItem(updated)
        } else {
          store.addCustomCashItem(
            name: trimmed,
            amount: signedAmount,
            date: date,
            frequency: frequency,
            category: category,
            vital: vital,
            state: entryState
          )
        }
        dismiss()
      },
      destructiveTitle: existingItem != nil ? "Delete Entry" : nil,
      confirmDestructive: true,
      onDestructive: existingItem.map { item in
        {
          store.removeCustomCashItem(id: item.id)
          dismiss()
        }
      },
      macWidth: 490
    ) {
      CoastalFormCard(title: "Entry Details") {
        CoastalFormTextField(
          label: "Description",
          prompt: "e.g. Tax refund, Rent, Transfer",
          text: $name
        )

        Picker("Direction", selection: $isInflow) {
          Text("Outflow (-)").tag(false)
          Text("Inflow (+)").tag(true)
        }
        .pickerStyle(.segmented)
        .labelsHidden()

        CoastalAmountField("Amount", cents: $absAmount, range: 0...999_999_999)

        DatePicker(
          "Date",
          selection: $date,
          in: snapshot...store.plan.end,
          displayedComponents: .date
        )
        .font(.subheadline)
        .foregroundStyle(CoastalPalette.ink)

        HStack {
          Text("Frequency")
            .font(.subheadline)
            .foregroundStyle(CoastalPalette.ink)
          Spacer()
          Picker("Frequency", selection: $frequency) {
            ForEach(Frequency.allCases, id: \.self) { freq in
              Text(freq.rawValue).tag(freq)
            }
          }
          .labelsHidden()
        }

        HStack {
          Text("Category")
            .font(.subheadline)
            .foregroundStyle(CoastalPalette.ink)
          Spacer()
          Picker("Category", selection: $category) {
            ForEach(CashCategory.allCases) { cat in
              Label(cat.rawValue, systemImage: cat.icon).tag(cat)
            }
          }
          .labelsHidden()
        }

        VStack(alignment: .leading, spacing: 6) {
          Text("Initial state")
            .font(.caption.weight(.semibold))
            .foregroundStyle(CoastalPalette.inkSecondary)
          Picker("Initial state", selection: $entryState) {
            ForEach(CashEntryState.allCases) { state in
              Text(state.rawValue).tag(state)
            }
          }
          .pickerStyle(.segmented)
          .labelsHidden()
        }

        Toggle("Mark as vital bill / priority entry", isOn: $vital)
          .font(.subheadline)
          .foregroundStyle(CoastalPalette.ink)
      }

      CoastalFormCard(
        title: "Forecast Impact",
        tint: CoastalPalette.surfaceTint,
        borderColor: CoastalPalette.fjordTeal.opacity(0.25)
      ) {
        CoastalKeyValueRow(
          "\(occurrences) occurrence\(occurrences == 1 ? "" : "s") through \(store.plan.end.brief)",
          cents: occurrences * signedAmount,
          strong: true,
          colored: true,
          showPlus: true
        )
      }
    }
  }
}

// MARK: - 11. CoastalManualHoldSheet

struct CoastalManualHoldSheet: View {
  @ObservedObject var store: AppStore
  @Environment(\.dismiss) private var dismiss

  @State private var card: Card
  @State private var merchant = ""
  @State private var amount = 0

  init(store: AppStore, initialCard: Card) {
    self.store = store
    _card = State(initialValue: initialCard)
  }

  private var previewSplit: Amounts {
    let split = store.plan.cardSplits[card] ?? .personal
    return apportion(amount, weights: split.weights)
  }

  private var isValid: Bool {
    !merchant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && amount > 0
  }

  var body: some View {
    CoastalSheetContainer(
      title: "Add Manual Pending Hold",
      subtitle: "Reserve your daily allowance immediately before a charge posts.",
      badge: ("Pending Hold", .amber),
      primaryTitle: "Add Hold",
      primaryDisabled: !isValid,
      onPrimary: {
        store.addManualHold(on: card, merchant: merchant, amount: amount)
        dismiss()
      },
      macWidth: 470
    ) {
      if card == .capitalOne {
        CoastalNoticeBanner(
          "Capital One feeds report posted charges only. Manual holds keep your daily allowance accurate until the transaction clears.",
          icon: "clock.badge.exclamationmark",
          tone: .amber
        )
      }

      CoastalFormCard(title: "Hold Details") {
        HStack {
          Text("Card")
            .font(.subheadline)
            .foregroundStyle(CoastalPalette.ink)
          Spacer()
          Picker("Card", selection: $card) {
            ForEach(Card.allCases) { item in
              Text(item.rawValue).tag(item)
            }
          }
          .labelsHidden()
        }

        CoastalFormTextField(label: "Merchant", prompt: "e.g. Coastal Bistro", text: $merchant)
        CoastalAmountField("Hold amount", cents: $amount, range: 0...999_999_999)
      }

      if !store.plan.isSolo {
        let split = store.plan.cardSplits[card] ?? .personal
        CoastalFormCard(
          title: "Projected Split (\(split.title(store.plan.members)))",
          tint: CoastalPalette.surfaceTint,
          borderColor: CoastalPalette.fjordTeal.opacity(0.25)
        ) {
          ForEach(store.plan.members) { member in
            HStack(spacing: 10) {
              CoastalMemberAvatar(name: member.name, colorIndex: member.id, size: 24)
              Text(member.name)
                .font(.subheadline)
                .foregroundStyle(CoastalPalette.ink)
              Spacer()
              CoastalMoneyText(previewSplit[member.id] ?? 0, size: 15, weight: .semibold)
            }
          }
        }
      }
    }
  }
}

// MARK: - 12. CoastalAdjustHoldSheet

struct CoastalAdjustHoldSheet: View {
  @ObservedObject var store: AppStore
  let charge: Charge
  @Environment(\.dismiss) private var dismiss

  @State private var newAmount: Int

  init(store: AppStore, charge: Charge) {
    self.store = store
    self.charge = charge
    _newAmount = State(initialValue: charge.amount)
  }

  private var delta: Int {
    newAmount - charge.amount
  }

  var body: some View {
    let previewAmounts = apportion(newAmount, weights: charge.defaultSplit.weights)

    CoastalSheetContainer(
      title: "Adjust Pending Hold",
      subtitle: "\(charge.name) · \(charge.card.rawValue)",
      badge: ("Pending", .amber),
      primaryTitle: "Update Hold",
      primaryDisabled: newAmount <= 0,
      onPrimary: {
        store.adjustPendingHold(chargeID: charge.id, newAmount: newAmount)
        dismiss()
      },
      destructiveTitle: "Drop Hold",
      onDestructive: {
        store.dropPendingHold(chargeID: charge.id)
        dismiss()
      },
      macWidth: 460
    ) {
      CoastalFormCard(title: "Updated Authorization Amount") {
        CoastalKeyValueRow("Current hold", cents: charge.amount)
        CoastalAmountField("New amount", cents: $newAmount, range: 0...999_999_999)

        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: 8) {
            ForEach([500, 1000, 1500, 2000], id: \.self) { tip in
              CoastalChipButton(title: "+\(tip.usd)", selected: delta == tip) {
                newAmount = max(100, charge.amount + tip)
              }
            }
          }
        }
      }

      CoastalFormCard(
        title: "Impact Preview",
        tint: CoastalPalette.amberTint,
        borderColor: CoastalPalette.beaconAmber.opacity(0.28)
      ) {
        CoastalKeyValueRow(
          "Change",
          cents: delta,
          strong: true,
          colored: delta != 0,
          showPlus: true
        )
        if !store.plan.isSolo {
          Divider().overlay(CoastalPalette.hairline)
          ForEach(store.plan.members) { member in
            CoastalKeyValueRow(member.name, cents: previewAmounts[member.id] ?? 0)
          }
        }
      }
    }
  }
}

// MARK: - 13. CoastalSimulateRefundSheet

struct CoastalSimulateRefundSheet: View {
  @ObservedObject var store: AppStore
  @Environment(\.dismiss) private var dismiss

  @State private var card: Card
  @State private var merchant = "Return credit"
  @State private var amount = 3500

  init(store: AppStore, initialCard: Card) {
    self.store = store
    _card = State(initialValue: initialCard)
  }

  private var isValid: Bool {
    !merchant.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && amount > 0
  }

  var body: some View {
    let split = store.plan.cardSplits[card] ?? .personal
    let creditAmounts = apportion(-amount, weights: split.weights)

    CoastalSheetContainer(
      title: "Simulate Merchant Refund",
      subtitle: "Posts a negative credit charge to verify balance & daily allowance recovery.",
      badge: ("Simulated Event", .teal),
      primaryTitle: "Post Refund",
      primaryTone: CoastalPalette.fjordTeal,
      primaryDisabled: !isValid,
      onPrimary: {
        store.simulateRefund(on: card, merchant: merchant, amount: amount)
        dismiss()
      },
      macWidth: 460
    ) {
      CoastalFormCard(title: "Refund Details") {
        HStack {
          Text("Card")
            .font(.subheadline)
            .foregroundStyle(CoastalPalette.ink)
          Spacer()
          Picker("Card", selection: $card) {
            ForEach(Card.allCases) { item in
              Text(item.rawValue).tag(item)
            }
          }
          .labelsHidden()
        }

        CoastalFormTextField(label: "Merchant", prompt: "Return credit", text: $merchant)
        CoastalAmountField("Refund amount", cents: $amount, range: 0...999_999_999)
      }

      CoastalFormCard(
        title: "Credit Preview",
        tint: CoastalPalette.surfaceTint,
        borderColor: CoastalPalette.fjordTeal.opacity(0.25)
      ) {
        CoastalKeyValueRow("Card balance change", cents: -amount, strong: true, colored: false)
        if !store.plan.isSolo {
          Divider().overlay(CoastalPalette.hairline)
          ForEach(store.plan.members) { member in
            CoastalKeyValueRow(
              "\(member.name) credit",
              cents: abs(creditAmounts[member.id] ?? 0),
              showPlus: true
            )
          }
        }
      }
    }
  }
}

// MARK: - 14. CoastalAccountEditorSheet

struct CoastalAccountEditorSheet: View {
  @ObservedObject var store: AppStore
  @Environment(\.dismiss) private var dismiss

  @State private var account: Account

  init(store: AppStore, account: Account) {
    self.store = store
    _account = State(initialValue: account)
  }

  private var exists: Bool {
    store.finances.accounts.contains { $0.id == account.id }
  }

  private var isValid: Bool {
    !account.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && (account.kind != .cash || account.locked <= account.balance)
      && (account.holdings.isEmpty || account.kind.invested)
      && account.holdings.allSatisfy {
        !$0.symbol.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.units > 0
      }
  }

  var body: some View {
    CoastalSheetContainer(
      title: exists ? "Edit Account" : "Add Account",
      primaryTitle: "Save",
      primaryDisabled: !isValid,
      onPrimary: {
        var updated = account
        updated.name = updated.name.trimmingCharacters(in: .whitespacesAndNewlines)
        for idx in updated.holdings.indices {
          updated.holdings[idx].symbol =
            updated.holdings[idx].symbol.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let idx = store.finances.accounts.firstIndex(where: { $0.id == updated.id }) {
          store.finances.accounts[idx] = updated
        } else {
          store.finances.accounts.append(updated)
        }
        store.setNoticePublic("Saved \(updated.name) (\(updated.value.usd)).", kind: .success)
        dismiss()
      },
      destructiveTitle: exists ? "Delete Account" : nil,
      confirmDestructive: true,
      onDestructive: exists
        ? {
          store.finances.accounts.removeAll { $0.id == account.id }
          store.setNoticePublic("Removed \(account.name).", kind: .info)
          dismiss()
        }
        : nil,
      macWidth: 560
    ) {
      CoastalFormCard(title: "Account Overview") {
        CoastalFormTextField(
          label: "Account or goal name",
          prompt: "e.g. Cash Reserve, IRA",
          text: $account.name
        )

        HStack {
          Text("Owner")
            .font(.subheadline)
            .foregroundStyle(CoastalPalette.ink)
          Spacer()
          Picker("Owner", selection: $account.owner) {
            ForEach(store.plan.members) { member in
              Text(member.name).tag(member.id)
            }
          }
          .labelsHidden()
        }

        HStack {
          Text("Type")
            .font(.subheadline)
            .foregroundStyle(CoastalPalette.ink)
          Spacer()
          Picker("Type", selection: $account.kind) {
            ForEach(AssetKind.allCases, id: \.self) { kind in
              Text(kind.rawValue).tag(kind)
            }
          }
          .labelsHidden()
        }

        CoastalAmountField(
          account.holdings.isEmpty ? "Balance" : "Additional balance",
          cents: $account.balance
        )

        if account.kind == .cash {
          CoastalAmountField("Set aside from emergency use", cents: $account.locked)
          if account.locked > account.balance {
            CoastalNoticeBanner(
              "Set-asides exceed the cash balance.",
              icon: "exclamationmark.triangle.fill",
              tone: .amber
            )
          }
        }

        CoastalAmountField("Savings target (0 turns off goal)", cents: $account.target)
      }

      if account.kind.invested || !account.holdings.isEmpty {
        CoastalFormCard(title: "Holdings") {
          HStack {
            Text(
              account.kind.invested
                ? "Enter prices manually. Holdings are added to the balance."
                : "Remove holdings before changing the account type."
            )
            .font(.caption)
            .foregroundStyle(
              account.kind.invested ? CoastalPalette.inkSecondary : CoastalPalette.beaconAmber
            )
            Spacer()
            Button {
              account.holdings.append(Holding(symbol: "", units: 0, price: 0))
            } label: {
              Label("Add holding", systemImage: "plus")
            }
            .buttonStyle(CoastalSecondaryButtonStyle(compact: true))
            .disabled(!account.kind.invested)
          }

          if !account.holdings.isEmpty {
            VStack(spacing: 10) {
              ForEach($account.holdings) { $holding in
                VStack(alignment: .leading, spacing: 8) {
                  HStack(spacing: 8) {
                    CoastalFormTextField(
                      label: "Symbol",
                      prompt: "VT",
                      text: $holding.symbol,
                      autocapitalize: false
                    )
                    Spacer(minLength: 4)
                    VStack(alignment: .trailing, spacing: 2) {
                      Text("Value")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(CoastalPalette.inkSecondary)
                      CoastalMoneyText(holding.value, size: 15, weight: .semibold)
                    }
                    Button(role: .destructive) {
                      let id = holding.id
                      account.holdings.removeAll { $0.id == id }
                    } label: {
                      Image(systemName: "minus.circle.fill")
                        .font(.title3)
                        .foregroundStyle(CoastalPalette.cliffCrimson)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove holding")
                  }

                  CoastalDecimalField(
                    "Units",
                    value: $holding.units,
                    places: 6,
                    range: 0...999_999_999_999
                  )
                  CoastalAmountField(
                    "Unit price",
                    cents: $holding.price,
                    range: 0...99_999_999
                  )
                }
                .padding(10)
                .background(
                  RoundedRectangle(cornerRadius: CoastalMetrics.controlRadius, style: .continuous)
                    .fill(CoastalPalette.surfaceSecondary)
                )
              }
            }
          }
        }
      }

      CoastalFormCard(
        tint: CoastalPalette.surfaceTint,
        borderColor: CoastalPalette.fjordTeal.opacity(0.26)
      ) {
        CoastalKeyValueRow("Account total", cents: account.value, strong: true)
      }
    }
  }
}

// MARK: - 15. CoastalDebtEditorSheet

struct CoastalDebtEditorSheet: View {
  @ObservedObject var store: AppStore
  @Environment(\.dismiss) private var dismiss

  @State private var debt: Debt

  init(store: AppStore, debt: Debt) {
    self.store = store
    _debt = State(initialValue: debt)
  }

  private var exists: Bool {
    debt.card == nil && store.finances.debts.contains { $0.id == debt.id }
  }

  private var isValid: Bool {
    !debt.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  var body: some View {
    let monthlyTotal = debt.payment + debt.extra
    let payoffResult = debt.payoff(monthlyTotal)
    let baselineResult = debt.extra > 0 ? debt.payoff(debt.payment) : nil

    CoastalSheetContainer(
      title: debt.card != nil ? debt.name : (exists ? "Edit Debt" : "Add Debt"),
      subtitle: debt.card != nil
        ? "Posted balance of \(debt.amount.usd) from Card Activity."
        : "Track loans or revolving balances separate from cards and mortgage.",
      badge: debt.card != nil ? ("Card Terms", .blue) : nil,
      primaryTitle: "Save",
      primaryDisabled: !isValid,
      onPrimary: {
        var updated = debt
        updated.name = updated.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let card = updated.card {
          store.finances.cardPlans[card] = updated
        } else if let idx = store.finances.debts.firstIndex(where: { $0.id == updated.id }) {
          store.finances.debts[idx] = updated
        } else {
          store.finances.debts.append(updated)
        }
        store.setNoticePublic("Saved payoff terms for \(updated.name).", kind: .success)
        dismiss()
      },
      destructiveTitle: exists ? "Delete Debt" : nil,
      confirmDestructive: true,
      onDestructive: exists
        ? {
          store.finances.debts.removeAll { $0.id == debt.id }
          store.setNoticePublic("Removed \(debt.name).", kind: .info)
          dismiss()
        }
        : nil,
      macWidth: 470
    ) {
      if debt.card == nil {
        CoastalFormCard(title: "Account Details") {
          CoastalFormTextField(label: "Account name", prompt: "e.g. Auto loan", text: $debt.name)

          HStack {
            Text("Owner")
              .font(.subheadline)
              .foregroundStyle(CoastalPalette.ink)
            Spacer()
            Picker("Owner", selection: $debt.owner) {
              ForEach(store.plan.members) { member in
                Text(member.name).tag(member.id)
              }
            }
            .labelsHidden()
          }

          CoastalAmountField("Outstanding balance", cents: $debt.amount)
        }
      }

      CoastalFormCard(title: "Payoff Terms") {
        CoastalDecimalField("APR", value: $debt.apr, places: 2, range: 0...10_000, suffix: "%")
        CoastalAmountField("Regular monthly payment", cents: $debt.payment)
        CoastalAmountField("Extra each month", cents: $debt.extra)
        CoastalAmountField("Credit limit (optional)", cents: $debt.limit)
      }

      if let result = payoffResult {
        CoastalFormCard(
          title: "Payoff Projection",
          tint: CoastalPalette.surfaceTint,
          borderColor: CoastalPalette.fjordTeal.opacity(0.28)
        ) {
          CoastalKeyValueRow("Time to payoff", value: "\(result.months) months", strong: true)
          CoastalKeyValueRow("Total interest", cents: result.interest, strong: true)
          if let base = baselineResult, base.interest > result.interest {
            Divider().overlay(CoastalPalette.hairline)
            CoastalKeyValueRow(
              "Saved with extra payments",
              value: "\(base.months - result.months) mo · \((base.interest - result.interest).usd)",
              badge: "Faster",
              badgeTone: .teal
            )
          }
        }
      } else {
        CoastalNoticeBanner(
          "Doesn’t pay off within 100 years. Increase the monthly payment to cover monthly interest.",
          icon: "exclamationmark.triangle.fill",
          tone: .amber
        )
      }
    }
  }
}

// MARK: - 16. CoastalLedgerEditorSheet

struct CoastalLedgerEditorSheet: View {
  @ObservedObject var store: AppStore
  @Environment(\.dismiss) private var dismiss

  @State private var ledger: Ledger

  init(store: AppStore, ledger: Ledger) {
    self.store = store
    _ledger = State(initialValue: ledger)
  }

  private var exists: Bool {
    store.ledgers.contains { $0.id == ledger.id }
  }

  var body: some View {
    CoastalSheetContainer(
      title: exists ? "Event Details" : "New Group Ledger",
      subtitle: "Event ledgers stay completely separate from daily spending and household tabs.",
      primaryTitle: "Save Ledger",
      primaryDisabled: !ledger.valid,
      onPrimary: {
        var updated = ledger
        updated.name = updated.name.trimmingCharacters(in: .whitespacesAndNewlines)
        for idx in updated.people.indices {
          updated.people[idx].name =
            updated.people[idx].name.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let idx = store.ledgers.firstIndex(where: { $0.id == updated.id }) {
          store.ledgers[idx] = updated
        } else {
          store.ledgers.append(updated)
        }
        store.selectedLedgerID = updated.id
        store.setNoticePublic("Saved group ledger \(updated.name).", kind: .success)
        dismiss()
      },
      destructiveTitle: exists ? "Delete Ledger" : nil,
      confirmDestructive: true,
      onDestructive: exists
        ? {
          store.ledgers.removeAll { $0.id == ledger.id }
          store.selectedLedgerID = store.ledgers.first?.id
          store.setNoticePublic("Deleted \(ledger.name) ledger.", kind: .info)
          dismiss()
        }
        : nil,
      macWidth: 490
    ) {
      CoastalFormCard(title: "Event Details") {
        CoastalFormTextField(label: "Event name", prompt: "e.g. Weekend away", text: $ledger.name)

        VStack(alignment: .leading, spacing: 6) {
          Text("Event type")
            .font(.caption.weight(.semibold))
            .foregroundStyle(CoastalPalette.inkSecondary)
          Picker("Type", selection: $ledger.kind) {
            ForEach(EventKind.allCases, id: \.self) { kind in
              Label(kind.rawValue, systemImage: kind.icon).tag(kind)
            }
          }
          .pickerStyle(.segmented)
          .labelsHidden()
        }

        CoastalAmountField("Budget (optional)", cents: $ledger.budget)
        if ledger.kind == .wedding {
          CoastalDecimalField("Guest count", value: $ledger.guests, places: 0, range: 0...9999)
        }
      }

      CoastalFormCard(title: "People Splitting Costs") {
        HStack {
          Text("Use distinct names. Event members are independent of Household.")
            .font(.caption)
            .foregroundStyle(CoastalPalette.inkSecondary)
          Spacer()
          Button {
            let nextID = (ledger.people.map(\.id).max() ?? 0) + 1
            ledger.people.append(Member(id: nextID, name: "Guest \(nextID + 1)"))
          } label: {
            Label("Add person", systemImage: "person.badge.plus")
          }
          .buttonStyle(CoastalSecondaryButtonStyle(compact: true))
        }

        VStack(spacing: 8) {
          ForEach($ledger.people) { $member in
            let inUse = ledger.entries.contains {
              $0.payer == member.id
                || ($0.kind == .transfer && $0.recipient == member.id)
                || ($0.kind != .transfer && $0.weights[member.id, default: 0] > 0)
            }
            let disableRemove = ledger.people.count <= 2 || inUse

            HStack(spacing: 10) {
              CoastalMemberAvatar(name: member.name, colorIndex: member.id, size: 28)
              CoastalFormTextField(label: "", prompt: "Name", text: $member.name)
              if inUse {
                CoastalBadge("In use", tone: .neutral)
              } else {
                Button(role: .destructive) {
                  let id = member.id
                  for idx in ledger.entries.indices {
                    ledger.entries[idx].weights[id] = nil
                  }
                  ledger.people.removeAll { $0.id == id }
                } label: {
                  Image(systemName: "minus.circle.fill")
                    .font(.title3)
                    .foregroundStyle(
                      disableRemove ? CoastalPalette.inkTertiary : CoastalPalette.cliffCrimson
                    )
                }
                .buttonStyle(.plain)
                .disabled(disableRemove)
                .accessibilityLabel("Remove \(member.name)")
              }
            }
          }
        }
      }
    }
  }
}

// MARK: - 17. CoastalEntryEditorSheet

struct CoastalEntryEditorSheet: View {
  @ObservedObject var store: AppStore
  let ledgerID: UUID
  @Environment(\.dismiss) private var dismiss

  @State private var entry: Entry

  init(store: AppStore, ledgerID: UUID, entry: Entry) {
    self.store = store
    self.ledgerID = ledgerID
    _entry = State(initialValue: entry)
  }

  private var ledgerIndex: Int? {
    store.ledgers.firstIndex { $0.id == ledgerID }
  }

  private var ledger: Ledger? {
    ledgerIndex.map { store.ledgers[$0] }
  }

  var body: some View {
    if let ledgerIndex, let ledger = ledger {
      let valid = entry.valid(ledger.ids)
      let exists = ledger.entries.contains { $0.id == entry.id }
      let split = entry.allocation
      let currencyCode = entry.currency.uppercased()
      let isUSD = currencyCode == "USD"

      CoastalSheetContainer(
        title: exists ? "Edit Entry" : "New Entry",
        subtitle: ledger.name,
        primaryTitle: "Save Entry",
        primaryDisabled: !valid,
        onPrimary: {
          var updated = entry
          updated.name = updated.name.trimmingCharacters(in: .whitespacesAndNewlines)
          updated.currency = updated.currency.trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
          store.ledgers[ledgerIndex].save(updated)
          store.setNoticePublic("Saved \(updated.name) to \(ledger.name).", kind: .success)
          dismiss()
        },
        destructiveTitle: exists ? "Delete Entry" : nil,
        confirmDestructive: true,
        onDestructive: exists
          ? {
            store.ledgers[ledgerIndex].entries.removeAll { $0.id == entry.id }
            store.setNoticePublic("Removed entry from \(ledger.name).", kind: .info)
            dismiss()
          }
          : nil,
        macWidth: 540
      ) {
        CoastalFormCard(title: "Entry Details") {
          Picker("Type", selection: $entry.kind) {
            ForEach(EntryKind.allCases, id: \.self) { kind in
              Text(kind.rawValue).tag(kind)
            }
          }
          .pickerStyle(.segmented)
          .labelsHidden()
          .onChange(of: entry.kind) { _, newKind in
            if newKind != .transfer && entry.weights.isEmpty {
              entry.weights = ledger.newEntry().weights
            }
            if newKind == .transfer && !ledger.ids.contains(entry.recipient) {
              entry.recipient = ledger.people.first { $0.id != entry.payer }?.id ?? entry.payer
            }
          }

          CoastalFormTextField(label: "Description", prompt: "e.g. Train tickets, Dinner", text: $entry.name)

          DatePicker("Date", selection: $entry.date, displayedComponents: .date)
            .font(.subheadline)
            .foregroundStyle(CoastalPalette.ink)

          HStack(alignment: .bottom, spacing: 10) {
            CoastalDecimalField(
              "Amount",
              value: $entry.amount,
              places: 2,
              range: 0...999_999_999,
              prefix: isUSD ? "$" : nil
            )
            CoastalFormTextField(
              label: "Currency",
              prompt: "USD",
              text: $entry.currency,
              autocapitalize: false,
              monospaced: true
            )
            .frame(width: 82)
          }
          .onChange(of: entry.currency) { _, newCode in
            if newCode.uppercased() == "USD" {
              entry.exchange = 10000
            }
          }

          if !isUSD {
            CoastalDecimalField(
              "USD per 1 \(currencyCode)",
              value: $entry.exchange,
              places: 4,
              range: 0...9_999_999
            )
          }

          HStack {
            Text(entry.kind == .refund ? "Refund received by" : "Paid by")
              .font(.subheadline)
              .foregroundStyle(CoastalPalette.ink)
            Spacer()
            Picker("Payer", selection: $entry.payer) {
              ForEach(ledger.people) { member in
                Text(member.name).tag(member.id)
              }
            }
            .labelsHidden()
          }

          if entry.kind == .transfer {
            HStack {
              Text("To")
                .font(.subheadline)
                .foregroundStyle(CoastalPalette.ink)
              Spacer()
              Picker("Recipient", selection: $entry.recipient) {
                ForEach(ledger.people) { member in
                  Text(member.name).tag(member.id)
                }
              }
              .labelsHidden()
            }
            Text("Repayments adjust group balances only. No money moves.")
              .font(.caption)
              .foregroundStyle(CoastalPalette.inkSecondary)
          }
        }

        if entry.kind != .transfer {
          CoastalFormCard(title: "Share Weights & Allocation") {
            if entry.kind != .refund {
              CoastalDecimalField(
                "Payer treats the group (\(currencyCode))",
                value: $entry.treat,
                places: 2,
                range: 0...999_999_999,
                prefix: isUSD ? "$" : nil
              )
              Divider().overlay(CoastalPalette.hairline)
            }

            HStack {
              Text("Use 1.00 for a full share, 0.50 for half, or 0.00 to exclude.")
                .font(.caption)
                .foregroundStyle(CoastalPalette.inkSecondary)
              Spacer()
              Button("Split equally") {
                entry.weights = ledger.newEntry().weights
              }
              .buttonStyle(CoastalSecondaryButtonStyle(compact: true))
            }

            VStack(spacing: 10) {
              ForEach(ledger.people) { member in
                HStack(spacing: 10) {
                  CoastalMemberAvatar(name: member.name, colorIndex: member.id, size: 26)
                  CoastalDecimalField(
                    member.name,
                    value: Binding(
                      get: { entry.weights[member.id, default: 0] },
                      set: { entry.weights[member.id] = $0 }
                    ),
                    places: 2,
                    range: 0...100_000
                  )
                  Text(valid ? split[member.id, default: 0].usd : "—")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(CoastalPalette.ink)
                    .frame(width: 92, alignment: .trailing)
                }
              }
            }
          }
        }

        CoastalFormCard(
          tint: CoastalPalette.surfaceTint,
          borderColor: CoastalPalette.fjordTeal.opacity(0.26)
        ) {
          HStack {
            Toggle("Include in ledger", isOn: $entry.included)
              .font(.subheadline.weight(.medium))
              .foregroundStyle(CoastalPalette.ink)
            Spacer()
            CoastalMoneyText(entry.total, size: 18, weight: .bold)
          }
        }

        if !valid {
          CoastalNoticeBanner(
            "Enter a description, positive amount, and 3-letter currency code. Check exchange rate, distinct transfer people, weights, and treat.",
            icon: "exclamationmark.triangle.fill",
            tone: .amber
          )
        } else if entry.kind == .estimate {
          CoastalNoticeBanner(
            "Planned costs count toward the event budget only. Switch to Expense once paid.",
            icon: "info.circle.fill",
            tone: .blue
          )
        }
      }
    } else {
      CoastalSheetContainer(
        title: "Entry Unavailable",
        primaryTitle: nil,
        cancelTitle: "Close",
        macWidth: 420
      ) {
        CoastalEmptyState(
          icon: "doc.questionmark",
          title: "Ledger not found",
          message: "This group ledger was removed before the entry could be edited."
        )
      }
    }
  }
}

// MARK: - 18. CoastalResetDemoSheet

struct CoastalResetDemoSheet: View {
  @ObservedObject var store: AppStore
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    CoastalSheetContainer(
      title: "Reset Demo",
      primaryTitle: "Reset Demo",
      primaryTone: CoastalPalette.cliffCrimson,
      onPrimary: {
        store.resetAll()
        dismiss()
      },
      macWidth: 440
    ) {
      VStack(spacing: 14) {
        PuffinMascotView(state: .calmWaters, size: 60)

        Text("Reset to December 18, 2026?")
          .font(.title3.weight(.bold))
          .foregroundStyle(CoastalPalette.ink)
          .multilineTextAlignment(.center)

        Text(
          "This returns the spending plan, simulated bank updates, checking overrides, settlements, long-term accounts, and group ledgers back to the clean December 18 sample snapshot."
        )
        .font(.subheadline)
        .foregroundStyle(CoastalPalette.inkSecondary)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
      }
      .frame(maxWidth: .infinity)
      .padding(.vertical, 8)
    }
  }
}
