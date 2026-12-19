import SwiftUI

struct RootView: View {
  @Environment(AppModel.self) private var model
  #if os(iOS)
    @Environment(\.horizontalSizeClass) private var width
  #endif
  private var deck: Deck {
    #if os(macOS)
      .desk
    #else
      width == .regular ? .pad : .phone
    #endif
  }
  var body: some View {
    @Bindable var model = model
    Group {
      switch deck {
      case .desk: DeskShell()
      case .pad: PadShell()
      case .phone: PhoneShell()
      }
    }
    .environment(\.deck, deck)
    .tint(Palette.action)
    .preferredColorScheme(model.appearance.scheme)
    .sheet(item: $model.sheet) { sheet in
      SheetHost(sheet: sheet).environment(model).environment(\.deck, deck)
        .tint(Palette.action).preferredColorScheme(model.appearance.scheme)
    }
    .overlay(alignment: deck == .phone ? .top : .bottom) { toast }
    .onChange(of: model.plan.members.map(\.id)) { _, _ in model.reconcileHousehold() }
    .sensoryFeedback(.success, trigger: model.toast?.id)
  }
  @ViewBuilder private var toast: some View {
    if let toast = model.toast {
      ToastView(toast: toast, onUndo: { model.undo() }, onClose: { model.toast = nil })
        .padding(.horizontal, 16).padding(deck == .phone ? .top : .bottom, deck == .desk ? 22 : 8)
        .transition(.move(edge: deck == .phone ? .top : .bottom).combined(with: .opacity))
        .id(toast.id)
        .task(id: toast.id) {
          try? await Task.sleep(for: .seconds(toast.undo ? 7 : 4.5))
          if !Task.isCancelled && model.toast?.id == toast.id {
            withAnimation(.smooth) { model.toast = nil }
          }
        }
    }
  }
}

// Maps a destination to its screen. Every shell uses this.
struct PlaceView: View {
  let place: Place
  var body: some View {
    switch place {
    case .today: TodayScreen()
    case .activity: ActivityScreen()
    case .plan: PlanScreen()
    case .shared: SharedScreen()
    case .cash: CashFlowScreen()
    case .worth: NetWorthScreen()
    case .goals: GoalsScreen()
    case .debt: DebtScreen()
    case .safety: SafetyNetScreen()
    case .home: HomeScreen()
    case .retire: RetirementScreen()
    case .events: EventsScreen()
    case .guide: GuideScreen()
    }
  }
}

// Maps a sheet to its editor.
struct SheetHost: View {
  let sheet: Sheet
  var body: some View {
    switch sheet {
    case .charge(let c): ChargeEditor(charge: c)
    case .receipt(let id): ReceiptStudio(target: id, preset: Launch.receiptPreset)
    case .rule(let r): RuleEditor(rule: r)
    case .budget: BudgetEditor()
    case .schedule(let s): ScheduleEditor(schedule: s)
    case .cardRule(let card): CardRuleEditor(card: card)
    case .household: HouseholdEditor()
    case .settle(let member): SettleSheet(member: member)
    case .memberView(let member): MemberPreview(member: member)
    case .connect: ConnectFlow()
    case .appleImport: AppleImportSheet()
    case .account(let a): AccountEditor(account: a)
    case .debt(let d): DebtEditor(debt: d)
    case .ledger(let l): LedgerEditor(ledger: l)
    case .entry(let id, let e): EntryEditor(ledgerID: id, entry: e)
    case .welcome: WelcomeFlow()
    case .reset: ResetSheet()
    }
  }
}

struct ResetSheet: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    SheetScaffold(
      "Reset to December 18?",
      subtitle: "This clears every plan, ledger, edit and simulated bank event, and returns to the sample household.",
      icon: "arrow.counterclockwise", tone: .coral, width: 440,
      primary: SheetAction("Reset demo") { model.reset() }
    ) {
      Callout(
        "Nothing leaves this device", message: "The prototype keeps changes in memory only. Quitting also resets it.",
        tone: .neutral, icon: "lock.fill")
    }
    .presentationDetents([.medium])
    .accessibilityIdentifier("sheet.reset")
  }
}

// The floating actions on touch devices. One thumb reaches all of them.
struct QuickActions: View {
  @Environment(AppModel.self) private var model
  @Environment(\.deck) private var deck
  var body: some View {
    HStack(spacing: 10) {
      if deck == .pad {
        pill("Sync", "arrow.triangle.2.circlepath", id: "quick.sync") { model.syncBank() }
        pill("Receipt", "doc.viewfinder", id: "quick.receipt") { model.present(.receipt(nil)) }
      }
      Menu {
        Button("Add a charge", systemImage: "creditcard") {
          model.present(.charge(model.plan.newCharge()))
        }
        Button("Itemize a receipt", systemImage: "doc.viewfinder") { model.present(.receipt(nil)) }
        Button("Plan an expense", systemImage: "calendar.badge.plus") {
          model.present(
            .rule(Rule(name: "", amount: 0, start: snapshot.plus(1), frequency: .monthly)))
        }
        Button("Add income or a bill", systemImage: "arrow.left.arrow.right") {
          model.present(.schedule(Schedule(name: "", amount: 0, start: snapshot.plus(1))))
        }
        Divider()
        Button("Simulate a bank update", systemImage: "arrow.triangle.2.circlepath") {
          model.syncBank()
        }
      } label: {
        Image(systemName: "plus").font(.title2.weight(.bold)).foregroundStyle(Palette.onAction)
          .frame(width: 58, height: 58).background(Circle().fill(Palette.action))
          .shadow(color: Palette.shadow.opacity(0.3), radius: 12, y: 6)
      }
      .menuOrder(.fixed).accessibilityLabel("Add").accessibilityIdentifier("quick.add")
    }
    .padding(.trailing, 18).padding(.bottom, deck == .phone ? 66 : 24)
  }
  private func pill(_ title: String, _ icon: String, id: String, action: @escaping () -> Void)
    -> some View
  {
    Button(action: action) {
      Label(title, systemImage: icon).font(.system(.body, design: .rounded).weight(.semibold))
        .foregroundStyle(Palette.ink).padding(.horizontal, 18).frame(height: 58)
        .background(Capsule().fill(Palette.raised))
        .overlay(Capsule().strokeBorder(Palette.line))
        .shadow(color: Palette.shadow.opacity(0.18), radius: 12, y: 6)
    }.buttonStyle(.plain).accessibilityIdentifier(id)
  }
}

// MARK: iPhone

struct PhoneShell: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    @Bindable var model = model
    TabView(selection: $model.phoneTab) {
      Tab("Today", systemImage: Place.today.icon, value: PhoneTab.today) { TodayScreen() }
      Tab("Activity", systemImage: Place.activity.icon, value: PhoneTab.activity) {
        ActivityScreen()
      }
      .badge(model.plan.feed.review.count)
      Tab("Plan", systemImage: Place.plan.icon, value: PhoneTab.plan) { PhonePlan() }
      Tab("Shared", systemImage: Place.shared.icon, value: PhoneTab.shared) { SharedScreen() }
      Tab("Long view", systemImage: Place.retire.icon, value: PhoneTab.more) {
        NavigationStack(path: $model.morePath) {
          LongViewHub()
            #if os(iOS)
              .toolbar(.hidden, for: .navigationBar)
            #endif
            .navigationDestination(for: Place.self) { section in
              PlaceView(place: section).navigationTitle(section.title)
                #if os(iOS)
                  .navigationBarTitleDisplayMode(.inline)
                #endif
            }
        }
      }
    }
    .overlay(alignment: .bottomTrailing) { QuickActions() }
    .onChange(of: model.phoneTab) { _, tab in
      switch tab {
      case .today: model.place = .today
      case .activity: model.place = .activity
      case .shared: model.place = .shared
      case .plan: model.place = model.planPane == .cash ? .cash : .plan
      case .more: model.place = model.morePath.last ?? .worth
      }
    }
  }
}

// Reserved expenses and cash flow share one tab on the phone.
struct PhonePlan: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    @Bindable var model = model
    Group {
      if model.planPane == .cash { CashFlowScreen() } else { PlanScreen() }
    }
    .safeAreaInset(edge: .top, spacing: 0) {
      Picker("Show", selection: $model.planPane) {
        ForEach(PlanPane.allCases) { Text($0.rawValue).tag($0) }
      }
      .pickerStyle(.segmented).labelsHidden().padding(.horizontal, 16).padding(.vertical, 8)
      .background(Palette.paper.opacity(0.92))
      .accessibilityIdentifier("plan.pane")
    }
  }
}

// MARK: iPad

struct PadShell: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    @Bindable var model = model
    TabView(selection: $model.place) {
      ForEach(Place.members(of: .everyday)) { section in
        Tab(section.title, systemImage: section.icon, value: section) {
          PlaceView(place: section)
        }
        .badge(section == .activity ? model.plan.feed.review.count : 0)
      }
      TabSection(Place.Group.longView.rawValue) {
        ForEach(Place.members(of: .longView)) { section in
          Tab(section.title, systemImage: section.icon, value: section) {
            PlaceView(place: section)
          }
        }
      }
      TabSection(Place.Group.events.rawValue) {
        Tab(Place.events.title, systemImage: Place.events.icon, value: Place.events) {
          PlaceView(place: .events)
        }
      }
      TabSection(Place.Group.help.rawValue) {
        Tab(Place.guide.title, systemImage: Place.guide.icon, value: Place.guide) {
          PlaceView(place: .guide)
        }
      }
    }
    .tabViewStyle(.sidebarAdaptable)
    .tabViewSidebarHeader { SidebarBrand().padding(.bottom, 6) }
    .tabViewSidebarFooter { SidebarFooter() }
    .overlay(alignment: .bottomTrailing) { QuickActions() }
  }
}

// MARK: Shared sidebar pieces

struct SidebarBrand: View {
  var body: some View {
    HStack(spacing: 10) {
      PuffinMark(size: 34)
      VStack(alignment: .leading, spacing: 0) {
        Text("BudgetPuffin").font(Typo.serif(.title3, .bold)).foregroundStyle(Palette.ink)
        Text("Harbor design").font(.system(.caption, design: .rounded).weight(.semibold))
          .foregroundStyle(Tone.beak.ink)
      }
      Spacer(minLength: 0)
    }
    .accessibilityElement(children: .combine).accessibilityLabel("BudgetPuffin, Harbor design")
  }
}

struct SidebarFooter: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Button {
        model.present(.household)
      } label: {
        HStack(spacing: 8) {
          AvatarStack(members: model.plan.members, size: 26)
          VStack(alignment: .leading, spacing: 0) {
            Text("Household").font(.system(.subheadline, design: .rounded).weight(.semibold))
              .foregroundStyle(Palette.ink)
            Text(model.plan.kind.rawValue).font(.caption).foregroundStyle(Palette.ink2)
          }
          Spacer(minLength: 0)
          Image(systemName: "chevron.right").font(.caption2.weight(.bold))
            .foregroundStyle(Palette.ink3)
        }.contentShape(Rectangle())
      }
      .buttonStyle(.plain).accessibilityIdentifier("sidebar.household")
      .accessibilityLabel("Household, \(model.plan.kind.rawValue)")
      VStack(alignment: .leading, spacing: 4) {
        SimBadge(text: "Sample data")
        Text("Demo clock: Dec 18, 2026. Bank activity is simulated. Changes reset on quit.")
          .font(.caption).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
      }
      HStack(spacing: 8) {
        Button("Reset demo…", systemImage: "arrow.counterclockwise") { model.present(.reset) }
          .buttonStyle(.puffin(.secondary, compact: true)).accessibilityIdentifier("sidebar.reset")
        #if os(iOS)
          AppearanceMenu()
        #endif
      }
    }
  }
}

// Light, dark or follow the system. Kept in memory with the rest of the demo.
struct AppearanceMenu: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    @Bindable var model = model
    Menu {
      Picker("Appearance", selection: $model.appearance) {
        ForEach(Appearance.allCases) { Text($0.rawValue).tag($0) }
      }.pickerStyle(.inline)
    } label: {
      Label("Appearance", systemImage: "circle.lefthalf.filled").labelStyle(.iconOnly)
        .font(.body.weight(.semibold)).foregroundStyle(Palette.ink).frame(width: 38, height: 38)
        .background(Circle().fill(Palette.raised)).overlay(Circle().strokeBorder(Palette.line))
    }
    .buttonStyle(.plain).accessibilityLabel("Appearance")
    .accessibilityIdentifier("appearance.menu")
  }
}

// MARK: Mac

// The Mac shell draws its own sidebar so the brand, the page tones and the
// household footer look the same in every appearance, and so the window can
// be rendered to a picture exactly as it appears.
struct DeskShell: View {
  @Environment(AppModel.self) private var model
  @State private var sidebar = true
  var body: some View {
    @Bindable var model = model
    HStack(spacing: 0) {
      if sidebar {
        DeskSidebar().frame(width: 238).transition(.move(edge: .leading))
      }
      PlaceView(place: model.place).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .navigationTitle("BudgetPuffin · Harbor")
    #if os(macOS)
      .navigationSubtitle(model.place.title)
    #endif
    .toolbar {
      ToolbarItem(placement: .navigation) {
        Button("Sidebar", systemImage: "sidebar.leading") {
          withAnimation(.snappy(duration: 0.25)) { sidebar.toggle() }
        }
        .help(sidebar ? "Hide the sidebar" : "Show the sidebar")
        .accessibilityIdentifier("toolbar.sidebar")
      }
      ToolbarItemGroup {
        Button("Sync", systemImage: "arrow.triangle.2.circlepath") { model.syncBank() }
          .help("Run the next simulated bank update").accessibilityIdentifier("toolbar.sync")
        Button("Receipt", systemImage: "doc.viewfinder") { model.present(.receipt(nil)) }
          .help("Itemize a receipt photo or screenshot")
        Button("Add charge", systemImage: "plus") {
          model.present(.charge(model.plan.newCharge()))
        }
        .help("Add a card charge").accessibilityIdentifier("toolbar.add")
        Menu {
          Picker("Appearance", selection: $model.appearance) {
            ForEach(Appearance.allCases) { Text($0.rawValue).tag($0) }
          }.pickerStyle(.inline)
        } label: {
          Label("Appearance", systemImage: "circle.lefthalf.filled")
        }.help("Light or dark appearance")
      }
    }
  }
}

struct DeskSidebar: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      SidebarBrand().padding(.horizontal, 16).padding(.top, 6).padding(.bottom, 12)
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          ForEach(Place.Group.allCases, id: \.self) { group in
            VStack(alignment: .leading, spacing: 2) {
              Overline(group.rawValue).padding(.horizontal, 10).padding(.bottom, 4)
              ForEach(Place.members(of: group)) { item in
                DeskSidebarRow(item: item, selected: model.place == item, badge: badge(item)) {
                  model.go(item)
                }
              }
            }
          }
        }
        .padding(.horizontal, 10).padding(.bottom, 12)
      }
      .scrollIndicators(.never)
      Hairline()
      SidebarFooter().padding(14)
    }
    .background(alignment: .trailing) {
      ZStack(alignment: .trailing) {
        LinearGradient(
          colors: [Palette.paperDeep, Palette.paper], startPoint: .top, endPoint: .bottom)
        Rectangle().fill(Palette.line).frame(width: 1)
      }
      .ignoresSafeArea()
    }
    .accessibilityElement(children: .contain).accessibilityLabel("Sidebar")
  }
  private func badge(_ item: Place) -> Int {
    switch item {
    case .activity: model.plan.feed.review.count + model.plan.needsReconnect.count
    case .plan: model.plan.suggestions.count
    default: 0
    }
  }
}

private struct DeskSidebarRow: View {
  let item: Place
  let selected: Bool
  let badge: Int
  let action: () -> Void
  @State private var hover = false
  var body: some View {
    Button(action: action) {
      HStack(spacing: 9) {
        Image(systemName: item.icon).font(.system(size: 13, weight: .semibold))
          .foregroundStyle(selected ? item.tone.onFill : item.tone.ink)
          .frame(width: 24, height: 24)
          .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
              .fill(selected ? item.tone.fill : item.tone.wash))
        Text(item.title)
          .font(.system(.body, design: .rounded).weight(selected ? .semibold : .medium))
          .foregroundStyle(Palette.ink)
        Spacer(minLength: 4)
        if badge > 0 {
          Text("\(badge)").font(.system(.caption, design: .rounded).weight(.bold)).monospacedDigit()
            .foregroundStyle(Tone.beak.onFill).padding(.horizontal, 7).padding(.vertical, 2)
            .background(Capsule().fill(Tone.beak.fill))
        }
      }
      .padding(.horizontal, 8).padding(.vertical, 5)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(
        RoundedRectangle(cornerRadius: 10, style: .continuous)
          .fill(selected ? Palette.card : hover ? Palette.card.opacity(0.55) : .clear)
          .shadow(color: Palette.shadow.opacity(selected ? 0.10 : 0), radius: 3, y: 1)
      )
      .overlay(
        RoundedRectangle(cornerRadius: 10, style: .continuous)
          .strokeBorder(selected ? Palette.line : .clear))
      .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
    .buttonStyle(.plain)
    .onHover { hover = $0 }
    .accessibilityLabel(badge > 0 ? "\(item.title), \(badge) to review" : item.title)
    .accessibilityAddTraits(selected ? .isSelected : [])
    .accessibilityIdentifier("nav.\(item.rawValue)")
    .help(item.blurb)
  }
}

#if os(macOS)
  struct HarborCommands: Commands {
    let model: AppModel
    var body: some Commands {
      CommandGroup(replacing: .newItem) {
        Button("New Charge") { model.present(.charge(model.plan.newCharge())) }
          .keyboardShortcut("n")
        Button("Itemize Receipt…") { model.present(.receipt(nil)) }.keyboardShortcut("r")
        Button("Plan an Expense…") {
          model.present(
            .rule(Rule(name: "", amount: 0, start: snapshot.plus(1), frequency: .monthly)))
        }.keyboardShortcut("n", modifiers: [.command, .shift])
        Button("Add Income or Bill…") {
          model.present(.schedule(Schedule(name: "", amount: 0, start: snapshot.plus(1))))
        }
      }
      CommandGroup(replacing: .undoRedo) {
        Button("Undo Last Change") { model.undo() }.keyboardShortcut("z").disabled(!model.canUndo)
      }
      CommandMenu("Go") {
        ForEach(Array(Place.allCases.enumerated()), id: \.element) { index, item in
          if index < 9 {
            Button(item.title) { model.go(item) }
              .keyboardShortcut(KeyEquivalent(Character(String(index + 1))))
          } else {
            Button(item.title) { model.go(item) }
          }
        }
      }
      CommandMenu("Demo") {
        Button("Simulate Bank Update") { model.syncBank() }.keyboardShortcut("u")
        Button("Import Apple Card Sample") { model.importAppleCard() }
        Button("Simulate Household Sync") {
          model.checkpoint()
          let event = model.plan.syncHousehold()
          model.say("Household sync (simulated)", event.text, tone: .sea, icon: "arrow.triangle.2.circlepath.icloud.fill", undo: true)
        }
        Divider()
        Button("Budget and Dates…") { model.present(.budget) }.keyboardShortcut("b")
        Button("Household…") { model.present(.household) }
        Button("Connect Accounts…") { model.present(.connect) }
        Divider()
        Button("Reset Demo…") { model.present(.reset) }
      }
    }
  }
#endif
