import SwiftUI

#if os(macOS)
import AppKit

final class CoastalMacAppDelegate: NSObject, NSApplicationDelegate {
  func applicationDidFinishLaunching(_ notification: Notification) {
    NSApp.setActivationPolicy(.regular)
    DispatchQueue.main.async {
      NSApp.activate(ignoringOtherApps: true)
      if let window = NSApp.windows.first {
        window.title = "BudgetPuffin · Coastal"
        window.makeKeyAndOrderFront(nil)
      }
    }
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    true
  }
}
#endif

@main
struct BudgetPuffinCoastalApp: App {
  #if os(macOS)
  @NSApplicationDelegateAdaptor(CoastalMacAppDelegate.self) private var appDelegate
  #endif

  @StateObject private var store = AppStore()

  var body: some Scene {
    WindowGroup("BudgetPuffin · Coastal") {
      CoastalRootRouter()
        .environmentObject(store)
        .tint(CoastalPalette.fjordTeal)
        .preferredColorScheme(resolvedColorScheme)
        .onAppear {
          applyLaunchOptionsIfPresent()
        }
        #if os(macOS)
        .frame(minWidth: 960, minHeight: 660)
        #endif
    }
    #if os(macOS)
    .defaultSize(width: 1280, height: 840)
    .commands {
      CommandGroup(replacing: .newItem) {
        Button("Add Card Charge…") {
          store.activeSheet = .charge(store.plan.newCharge())
        }
        .keyboardShortcut("n", modifiers: .command)

        Button("Itemize Receipt…") {
          store.activeSheet = .receipt(nil)
        }
        .keyboardShortcut("r", modifiers: .command)

        Button("Plan Expense…") {
          store.activeSheet = .rule(
            Rule(name: "", amount: 0, start: snapshot.plus(1), frequency: .monthly))
        }
        .keyboardShortcut("p", modifiers: [.command, .shift])

        Divider()

        Button("Simulate Bank Update") {
          store.runNextSyncStep()
        }
        .keyboardShortcut("s", modifiers: [.command, .shift])

        Button("Reset Demo…") {
          store.activeSheet = .reset
        }
      }

      CommandMenu("Navigate") {
        Button("Today") { store.navigate(to: .today) }
          .keyboardShortcut("1", modifiers: .command)
        Button("Card Activity") { store.navigate(to: .activity) }
          .keyboardShortcut("2", modifiers: .command)
        Button("Cash Flow") { store.navigate(to: .cashFlow) }
          .keyboardShortcut("3", modifiers: .command)
        Button("Shared Tab") { store.navigate(to: .shared) }
          .keyboardShortcut("4", modifiers: .command)
        Button("Planned Expenses") { store.navigate(to: .planned) }
          .keyboardShortcut("5", modifiers: .command)
        Divider()
        Button("Net Worth") { store.navigate(to: .worth) }
          .keyboardShortcut("6", modifiers: .command)
        Button("Savings Goals") { store.navigate(to: .goals) }
          .keyboardShortcut("7", modifiers: .command)
        Button("Debt Payoff") { store.navigate(to: .debt) }
          .keyboardShortcut("8", modifiers: .command)
        Button("Group Ledgers") { store.navigate(to: .groups) }
          .keyboardShortcut("9", modifiers: .command)
      }
    }
    #endif
  }

  private var resolvedColorScheme: ColorScheme? {
    switch store.appearance {
    case .system: nil
    case .light: .light
    case .dark: .dark
    }
  }

  private func applyLaunchOptionsIfPresent() {
    let args = ProcessInfo.processInfo.arguments
    if let idx = args.firstIndex(of: "--appearance"), idx + 1 < args.count {
      switch args[idx + 1].lowercased() {
      case "light": store.appearance = .light
      case "dark": store.appearance = .dark
      default: store.appearance = .system
      }
    }
    if let idx = args.firstIndex(of: "--section"), idx + 1 < args.count {
      let key = args[idx + 1].lowercased()
      let map: [String: AppSection] = [
        "today": .today, "activity": .activity, "cashflow": .cashFlow, "cash": .cashFlow,
        "shared": .shared, "planned": .planned, "worth": .worth, "goals": .goals,
        "debt": .debt, "reserves": .reserves, "emergency": .reserves, "mortgage": .mortgage,
        "retire": .retire, "retirement": .retire, "groups": .groups, "ledgers": .groups,
      ]
      if let section = map[key] {
        store.navigate(to: section)
      }
    }
    if let idx = args.firstIndex(of: "--scenario"), idx + 1 < args.count,
      let num = Int(args[idx + 1])
    {
      store.startScenario(num)
      if args.contains("--advance-1") {
        store.advanceScenario()
      }
      if args.contains("--advance-2") {
        store.advanceScenario()
        store.advanceScenario()
      }
    }
    if args.contains("--open-receipt") {
      store.activeSheet = .receipt(nil)
    }
    if args.contains("--open-simplefin") {
      store.activeSheet = .simpleFINOnboarding
    }
  }
}

// MARK: - Adaptive Root Router

private struct CoastalRootRouter: View {
  @EnvironmentObject var store: AppStore
  #if os(iOS)
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass
  #endif

  var body: some View {
    Group {
      #if os(macOS)
      SplitWorkspaceShell()
      #else
      if horizontalSizeClass == .compact {
        CompactPhoneShell()
      } else {
        SplitWorkspaceShell()
      }
      #endif
    }
    .onChange(of: store.plan.members.map(\.id)) { _, _ in
      store.reconcileHouseholdChanges()
    }
    .sheet(item: $store.activeSheet) { destination in
      CoastalSheetRouter(store: store, destination: destination) { targetID in
        ReceiptStudioView(target: targetID)
          .environmentObject(store)
      }
      .environmentObject(store)
      .tint(CoastalPalette.fjordTeal)
      .preferredColorScheme(sheetColorScheme)
    }
  }

  private var sheetColorScheme: ColorScheme? {
    switch store.appearance {
    case .system: nil
    case .light: .light
    case .dark: .dark
    }
  }
}

// MARK: - Section Content Renderer (Shared Across Mac, iPad, and iPhone)

private struct CoastalScrollCanvas<Content: View>: View {
  #if os(iOS)
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass
  #endif
  let content: Content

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
      content
        .frame(maxWidth: 1080, alignment: .leading)
        .padding(.horizontal, isCompact ? 16 : 28)
        .padding(.vertical, isCompact ? 16 : 24)
        .frame(maxWidth: .infinity, alignment: .center)
    }
    .background(CoastalPalette.canvas.ignoresSafeArea())
  }
}

private struct CoastalSectionBody: View {
  let section: AppSection
  @EnvironmentObject var store: AppStore

  var body: some View {
    switch section {
    case .today:
      CoastalScrollCanvas { TodayView() }
    case .activity:
      BankActivityView()
    case .cashFlow:
      CoastalScrollCanvas { CashFlowView() }
    case .shared:
      CoastalScrollCanvas { SharedTabView() }
    case .planned:
      PlannedExpensesView()
    case .worth:
      NetWorthView()
    case .goals:
      SavingsGoalsView()
    case .debt:
      DebtPayoffView()
    case .reserves:
      EmergencyFundView()
    case .mortgage:
      MortgageView()
    case .retire:
      RetirementView()
    case .groups:
      GroupLedgersView()
    }
  }
}

// MARK: - macOS & iPadOS Regular Split Workspace Shell

private struct SplitWorkspaceShell: View {
  @EnvironmentObject var store: AppStore
  @State private var columnVisibility: NavigationSplitViewVisibility = .all

  private var activeSection: AppSection {
    store.selectedSection ?? .today
  }

  var body: some View {
    NavigationSplitView(columnVisibility: $columnVisibility) {
      sidebarContent
        #if os(macOS)
        .navigationSplitViewColumnWidth(min: 224, ideal: 244, max: 278)
        #else
        .navigationSplitViewColumnWidth(min: 248, ideal: 268, max: 300)
        #endif
    } detail: {
      VStack(spacing: 0) {
        if !store.notice.isEmpty {
          CoastalNoticeBanner(
            store.notice,
            icon: store.noticeKind.iconName,
            tone: store.noticeKind.badgeTone
          ) {
            withAnimation(.easeOut(duration: 0.2)) {
              store.notice = ""
            }
          }
          .padding(.horizontal, 20)
          .padding(.top, 10)
          .padding(.bottom, 6)
          .background(CoastalPalette.canvas)
          .transition(.move(edge: .top).combined(with: .opacity))
        }

        CoastalSectionBody(section: activeSection)
          .id(activeSection)
      }
      .background(CoastalPalette.canvas.ignoresSafeArea())
      .navigationTitle(detailTitle)
      #if os(iOS)
      .navigationBarTitleDisplayMode(.inline)
      #endif
      .toolbar {
        detailToolbar
      }
    }
    .navigationSplitViewStyle(.balanced)
  }

  private var detailTitle: String {
    #if os(macOS)
    return "BudgetPuffin · Coastal — \(activeSection.rawValue)"
    #else
    return activeSection.rawValue
    #endif
  }

  private var sidebarContent: some View {
    List(selection: $store.selectedSection) {
      Section {
        sidebarBrandHeader
          .listRowInsets(EdgeInsets(top: 6, leading: 6, bottom: 8, trailing: 6))
          .listRowBackground(Color.clear)
          .listRowSeparator(.hidden)
      }

      Section("Daily Ritual") {
        ForEach(AppSection.everyday) { section in
          sidebarRow(section)
            .tag(section)
        }
      }

      Section("Long-Term Planning") {
        ForEach(AppSection.planning) { section in
          sidebarRow(section)
            .tag(section)
        }
      }

      Section("Shared Events") {
        ForEach(AppSection.events) { section in
          sidebarRow(section)
            .tag(section)
        }
      }
    }
    .listStyle(.sidebar)
    #if os(iOS)
    .navigationBarTitleDisplayMode(.inline)
    #endif
    .safeAreaInset(edge: .bottom, spacing: 0) {
      sidebarFooter
    }
  }

  private var sidebarBrandHeader: some View {
    HStack(spacing: 10) {
      PuffinMascotView(
        state: PuffinState(mood: store.puffinMood),
        size: 40,
        interactive: true,
        onTap: { store.triggerCelebration() }
      )
      VStack(alignment: .leading, spacing: 2) {
        Text("BudgetPuffin · Coastal")
          .font(.system(.subheadline, design: .rounded).weight(.bold))
          .foregroundStyle(CoastalPalette.ink)
          .lineLimit(1)
        Text("Dec 18 · Simulated")
          .font(.caption2.weight(.medium))
          .foregroundStyle(CoastalPalette.inkSecondary)
      }
      Spacer(minLength: 0)
    }
    .padding(8)
    .background(
      RoundedRectangle(cornerRadius: 12, style: .continuous)
        .fill(CoastalPalette.surface)
    )
    .overlay(
      RoundedRectangle(cornerRadius: 12, style: .continuous)
        .strokeBorder(CoastalPalette.hairline, lineWidth: 1)
    )
  }

  private func sidebarRow(_ section: AppSection) -> some View {
    HStack(spacing: 8) {
      Label(section.rawValue, systemImage: section.icon)
      Spacer(minLength: 4)
      sidebarBadge(for: section)
    }
  }

  @ViewBuilder
  private func sidebarBadge(for section: AppSection) -> some View {
    switch section {
    case .activity:
      let count = store.attentionCount + store.pendingChargesCount
      if count > 0 {
        Text("\(count)")
          .font(.caption2.weight(.bold))
          .monospacedDigit()
          .foregroundStyle(.white)
          .padding(.horizontal, 6)
          .padding(.vertical, 2)
          .background(
            Capsule().fill(
              store.attentionCount > 0 ? CoastalPalette.beaconAmber : CoastalPalette.fjordTeal)
          )
      }
    case .cashFlow:
      if store.shortfallDiagnostic.hasShortfall {
        Text(coastalCompactUSD(store.shortfallDiagnostic.lowestPoint.balance))
          .font(.caption2.weight(.bold))
          .monospacedDigit()
          .foregroundStyle(CoastalPalette.cliffCrimson)
          .padding(.horizontal, 6)
          .padding(.vertical, 2)
          .background(Capsule().fill(CoastalPalette.crimsonTint))
      }
    case .planned:
      if store.pendingSuggestionsCount > 0 {
        Text("\(store.pendingSuggestionsCount)")
          .font(.caption2.weight(.bold))
          .monospacedDigit()
          .foregroundStyle(CoastalPalette.fjordTeal)
          .padding(.horizontal, 6)
          .padding(.vertical, 2)
          .background(Capsule().fill(CoastalPalette.surfaceTint))
      }
    default:
      EmptyView()
    }
  }

  private var sidebarFooter: some View {
    VStack(alignment: .leading, spacing: 10) {
      Divider()

      Picker("Appearance", selection: $store.appearance) {
        ForEach(AppearanceChoice.allCases) { mode in
          Label(mode.rawValue, systemImage: mode.icon)
            .labelStyle(.titleOnly)
            .tag(mode)
        }
      }
      .pickerStyle(.segmented)
      .labelsHidden()
      .accessibilityLabel("Color appearance")

      HStack(spacing: 6) {
        Button {
          store.activeSheet = .household
        } label: {
          Label("Household", systemImage: "person.2")
            .font(.caption.weight(.medium))
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(CoastalSecondaryButtonStyle(compact: true))

        Button {
          store.activeSheet = .simpleFINOnboarding
        } label: {
          Label("Sync", systemImage: "building.columns")
            .font(.caption.weight(.medium))
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(CoastalSecondaryButtonStyle(compact: true))
      }

      HStack {
        Text("Local sample data only")
          .font(.caption2)
          .foregroundStyle(CoastalPalette.inkTertiary)
        Spacer()
        Button("Reset…") {
          store.activeSheet = .reset
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(CoastalPalette.puffinCoral)
        .buttonStyle(.plain)
      }
    }
    .padding(.horizontal, 14)
    .padding(.bottom, 12)
    .padding(.top, 4)
    .background(.bar)
  }

  @ToolbarContentBuilder
  private var detailToolbar: some ToolbarContent {
    ToolbarItemGroup(placement: .primaryAction) {
      Button {
        store.activeSheet = .receipt(nil)
      } label: {
        Label("Receipt", systemImage: "doc.viewfinder")
      }
      #if os(macOS)
      .help("Itemize a receipt photo or email screenshot (⌘R)")
      #endif

      Button {
        store.runNextSyncStep()
      } label: {
        Label("Simulate Update", systemImage: "arrow.triangle.2.circlepath")
      }
      #if os(macOS)
      .help("Run the next simulated bank event (⇧⌘S)")
      #endif

      Button {
        store.activeSheet = .rule(
          Rule(name: "", amount: 0, start: snapshot.plus(1), frequency: .monthly))
      } label: {
        Label("Plan", systemImage: "calendar.badge.plus")
      }
      #if os(macOS)
      .help("Plan a recurring or one-time expense")
      #endif

      Button {
        store.activeSheet = .charge(store.plan.newCharge())
      } label: {
        Label("Add Charge", systemImage: "plus")
      }
      #if os(macOS)
      .help("Add a card charge (⌘N)")
      #endif
    }
  }
}

// MARK: - iPhone Compact One-Handed 5-Tab Shell

#if os(iOS)
private struct CompactPhoneShell: View {
  @EnvironmentObject var store: AppStore
  @State private var planPath: [AppSection] = []

  var body: some View {
    TabView(selection: $store.activeTab) {
      phoneTabStack(title: "BudgetPuffin · Coastal", section: .today) {
        CoastalScrollCanvas { TodayView() }
      }
      .tabItem {
        Label("Today", systemImage: AppSection.today.icon)
      }
      .tag(0)

      phoneTabStack(title: "Card Activity", section: .activity) {
        BankActivityView()
      }
      .tabItem {
        Label("Activity", systemImage: AppSection.activity.icon)
      }
      .badge(store.attentionCount + store.pendingChargesCount)
      .tag(1)

      phoneTabStack(title: "Cash Flow", section: .cashFlow) {
        CoastalScrollCanvas { CashFlowView() }
      }
      .tabItem {
        Label("Cash Flow", systemImage: AppSection.cashFlow.icon)
      }
      .badge(store.shortfallDiagnostic.hasShortfall ? "!" : nil)
      .tag(2)

      phoneTabStack(title: "Shared Tab", section: .shared) {
        SharedTabViewWrapper()
      }
      .tabItem {
        Label("Shared", systemImage: AppSection.shared.icon)
      }
      .tag(3)

      NavigationStack(path: $planPath) {
        PlanHubView(planPath: $planPath)
          .navigationTitle("Plan & Ledgers")
          .navigationBarTitleDisplayMode(.large)
          .toolbar {
            phoneUtilityToolbar
          }
          .navigationDestination(for: AppSection.self) { section in
            VStack(spacing: 0) {
              phoneNoticeStrip
              CoastalSectionBody(section: section)
            }
            .background(CoastalPalette.canvas.ignoresSafeArea())
            .navigationTitle(section.rawValue)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
              phoneQuickActionToolbar(for: section)
            }
          }
      }
      .tabItem {
        Label("Plan", systemImage: "chart.pie")
      }
      .badge(store.pendingSuggestionsCount)
      .tag(4)
    }
    .onChange(of: store.planSubSection) { _, target in
      guard let target else { return }
      if planPath.last != target {
        planPath = [target]
      }
      store.planSubSection = nil
    }
  }

  private func phoneTabStack<Content: View>(
    title: String,
    section: AppSection,
    @ViewBuilder content: () -> Content
  ) -> some View {
    NavigationStack {
      VStack(spacing: 0) {
        phoneNoticeStrip
        content()
      }
      .background(CoastalPalette.canvas.ignoresSafeArea())
      .navigationTitle(title)
      .navigationBarTitleDisplayMode(.large)
      .toolbar {
        phoneQuickActionToolbar(for: section)
      }
    }
  }

  @ViewBuilder
  private var phoneNoticeStrip: some View {
    if !store.notice.isEmpty {
      CoastalNoticeBanner(
        store.notice,
        icon: store.noticeKind.iconName,
        tone: store.noticeKind.badgeTone
      ) {
        withAnimation(.easeOut(duration: 0.2)) {
          store.notice = ""
        }
      }
      .padding(.horizontal, 16)
      .padding(.vertical, 6)
      .background(CoastalPalette.canvas)
    }
  }

  @ToolbarContentBuilder
  private func phoneQuickActionToolbar(for section: AppSection) -> some ToolbarContent {
    ToolbarItemGroup(placement: .topBarTrailing) {
      Button {
        store.activeSheet = .receipt(nil)
      } label: {
        Image(systemName: "doc.viewfinder")
      }
      .accessibilityLabel("Itemize receipt")

      Button {
        store.runNextSyncStep()
      } label: {
        Image(systemName: "arrow.triangle.2.circlepath")
      }
      .accessibilityLabel("Simulate bank update")

      Menu {
        Button("Add Card Charge", systemImage: "plus.circle") {
          store.activeSheet = .charge(store.plan.newCharge())
        }
        Button("Plan Expense", systemImage: "calendar.badge.plus") {
          store.activeSheet = .rule(
            Rule(name: "", amount: 0, start: snapshot.plus(1), frequency: .monthly))
        }
        Button("Edit Spending Plan", systemImage: "slider.horizontal.3") {
          store.activeSheet = .budget
        }
        Divider()
        Button("Connect Bank (SimpleFIN)", systemImage: "building.columns") {
          store.activeSheet = .simpleFINOnboarding
        }
        Button("Apple Card Import", systemImage: "square.and.arrow.down") {
          store.activeSheet = .appleCardImport
        }
        Button("Household & Sync", systemImage: "person.2") {
          store.activeSheet = .household
        }
        Divider()
        Menu("Appearance") {
          ForEach(AppearanceChoice.allCases) { mode in
            Button {
              store.appearance = mode
            } label: {
              Label(
                mode.rawValue,
                systemImage: store.appearance == mode ? "checkmark" : mode.icon)
            }
          }
        }
        Divider()
        Button("Reset Demo…", systemImage: "arrow.counterclockwise", role: .destructive) {
          store.activeSheet = .reset
        }
      } label: {
        Image(systemName: "ellipsis.circle")
      }
      .accessibilityLabel("More actions")
    }
  }

  @ToolbarContentBuilder
  private var phoneUtilityToolbar: some ToolbarContent {
    ToolbarItemGroup(placement: .topBarTrailing) {
      Button {
        store.activeSheet = .receipt(nil)
      } label: {
        Image(systemName: "doc.viewfinder")
      }
      .accessibilityLabel("Itemize receipt")

      Button {
        store.activeSheet = .reset
      } label: {
        Image(systemName: "arrow.counterclockwise")
      }
      .accessibilityLabel("Reset demo")
    }
  }
}

private struct SharedTabViewWrapper: View {
  var body: some View {
    CoastalScrollCanvas { SharedTabView() }
  }
}

// MARK: - iPhone Plan & Ledgers Hub

private struct PlanHubView: View {
  @EnvironmentObject var store: AppStore
  @Binding var planPath: [AppSection]

  var body: some View {
    let summary = store.finances.summary(store.plan, owner: store.selectedOwner)
    let safety = store.finances.safety(summary, owner: store.selectedOwner)
    let runway = safety.runway(benefits: false)
    let retirement = store.finances.projection(
      owner: store.selectedOwner, rate: store.finances.rate
    ).last

    List {
      Section("Budget & Recurring") {
        hubRow(
          section: .planned,
          subtitle: "\(store.plan.planned.usd) reserved · \(store.plan.bookings.count) upcoming",
          badge: store.pendingSuggestionsCount > 0 ? "\(store.pendingSuggestionsCount) new" : nil,
          badgeTone: .teal
        )
      }

      Section("Long-Term Planning") {
        hubRow(
          section: .worth,
          subtitle: "Net worth \(summary.worth.usd)"
        )
        hubRow(
          section: .goals,
          subtitle:
            "\(summary.pace(store.finances.goalMonths, pooled: store.finances.pooled).usd)/mo for \(store.finances.goalMonths) mo"
        )
        hubRow(
          section: .debt,
          subtitle:
            "\(store.finances.payoffDebts(store.plan, owner: store.selectedOwner).reduce(0) { $0 + $1.amount }.usd) tracked"
        )
        hubRow(
          section: .reserves,
          subtitle: runway.map { String(format: "%.1f mo runway without benefits", $0) }
            ?? "Add monthly essentials"
        )
        hubRow(
          section: .mortgage,
          subtitle: "\(store.finances.home.equity.usd) current home equity"
        )
        hubRow(
          section: .retire,
          subtitle: retirement.map { "\($0.portfolio.usd) projected in \(2026 + $0.id)" }
            ?? "Compare return rates"
        )
      }

      Section("Group Ledgers") {
        hubRow(
          section: .groups,
          subtitle: "\(store.ledgers.count) reusable ledgers (Travel, Wedding, Family)"
        )
      }

      Section("Prototype & Sync Settings") {
        Button {
          store.activeSheet = .household
        } label: {
          Label("Household Setup (\(store.currentHouseholdPreset.rawValue))", systemImage: "person.2")
        }
        Button {
          store.activeSheet = .simpleFINOnboarding
        } label: {
          Label("Bank Onboarding (SimpleFIN · Simulated)", systemImage: "building.columns")
        }
        Button {
          store.activeSheet = .appleCardImport
        } label: {
          Label("Apple Card Import (Simulated)", systemImage: "square.and.arrow.down")
        }
        Button {
          store.activeSheet = .householdSync
        } label: {
          Label("Household Sync & Privacy", systemImage: "icloud")
        }

        Picker("Appearance", selection: $store.appearance) {
          ForEach(AppearanceChoice.allCases) { mode in
            Text(mode.rawValue).tag(mode)
          }
        }
        .pickerStyle(.segmented)

        Button(role: .destructive) {
          store.activeSheet = .reset
        } label: {
          Label("Reset Demo to Dec 18, 2026", systemImage: "arrow.counterclockwise")
        }
      }
    }
    .listStyle(.insetGrouped)
    .scrollContentBackground(.hidden)
    .background(CoastalPalette.canvas.ignoresSafeArea())
  }

  private func hubRow(
    section: AppSection,
    subtitle: String,
    badge: String? = nil,
    badgeTone: CoastalBadge.Tone = .neutral
  ) -> some View {
    NavigationLink(value: section) {
      HStack(spacing: 12) {
        Image(systemName: section.icon)
          .font(.system(size: 16, weight: .semibold))
          .foregroundStyle(CoastalPalette.fjordTeal)
          .frame(width: 28, height: 28)
          .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
              .fill(CoastalPalette.surfaceTint)
          )

        VStack(alignment: .leading, spacing: 2) {
          Text(section.rawValue)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(CoastalPalette.ink)
          Text(subtitle)
            .font(.caption)
            .foregroundStyle(CoastalPalette.inkSecondary)
            .monospacedDigit()
            .lineLimit(1)
        }

        Spacer(minLength: 4)

        if let badge {
          CoastalBadge(badge, tone: badgeTone)
        }
      }
      .padding(.vertical, 3)
    }
  }
}
#endif
