// SPDX-License-Identifier: MPL-2.0
import Combine
import SwiftUI

@main struct BudgetPuffinApp: App {
  #if BUDGETPUFFIN_CLOUD && os(macOS)
    @NSApplicationDelegateAdaptor(HouseholdAppDelegate.self) private var householdDelegate
  #elseif BUDGETPUFFIN_CLOUD && os(iOS)
    @UIApplicationDelegateAdaptor(HouseholdAppDelegate.self) private var householdDelegate
  #endif
  @StateObject private var session = BudgetSession()
  #if BUDGETPUFFIN_REVIEW && os(macOS)
    init() {
      if ProcessInfo.processInfo.arguments.contains("storage-check") {
        exit(Workspace.checkStorage() ? 0 : 1)
      }
    }
  #endif
  var body: some Scene {
    #if os(macOS)
      Window("BudgetPuffin", id: "budgetpuffin") {
        Root(session: session).frame(minWidth: 940, minHeight: 640)
      }.defaultSize(width: 1310, height: 875)
        .defaultLaunchBehavior(.presented)
        .restorationBehavior(.disabled)
        .commands { BudgetCommands(session: session) }
      Settings {
        BudgetSettings(session: session, connection: session.connection) { session.editor = $0 }
      }
    #else
      WindowGroup { Root(session: session) }
    #endif
  }
}

#if os(macOS)
  // The top bar's actions, so their shortcuts are listed and work on every page.
  struct BudgetCommands: Commands {
    @ObservedObject var session: BudgetSession
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
      let plan = session.book.plan
      CommandGroup(replacing: .newItem) {
        Group {
          Button("Add purchase") { run { session.editor = .newPurchase(plan) } }.keyboardShortcut("n")
          Button("Add bill or income") { run { session.editor = .newSchedule(plan) } }
            .keyboardShortcut("b")
          Button("Plan purchase") { run { session.editor = .newRule(plan) } }.keyboardShortcut("p")
          Button("Itemize receipt") { run { session.editor = .receipt(nil) } }.keyboardShortcut("r")
          Divider()
          Button(plan.isDemo ? "Simulate update" : "Refresh bank") { run { session.wantsRefresh = true } }
            .keyboardShortcut("u")
        }.disabled(session.screen != .book)
      }
      // There is no help book, so the usual item would only say so.
      CommandGroup(replacing: .help) {}
    }

    private func run(_ action: () -> Void) {
      // Finish the open sheet first. Items switched off for it can stay off after it closes.
      guard session.editor == nil, NSApp.keyWindow?.sheetParent == nil else { return }
      openWindow(id: "budgetpuffin")
      action()
    }
  }
#endif

struct Root: View {
  @ObservedObject var session: BudgetSession
  @AppStorage("appearance") private var appearance = Appearance.system
  @Environment(\.dynamicTypeSize) var type
  @Environment(\.barsAtSide) private var barsAtSide
  var body: some View {
    GeometryReader { geo in
      let layout = PageLayout(
        width: geo.size.width, largeText: type.isAccessibilitySize, barsAtSide: barsAtSide,
        fold: geo.fold)
      if session.screen == .book {
        Workspace(
          p: $session.book.plan, finances: $session.book.finances, ledgers: $session.book.ledgers,
          session: session, connection: session.connection, edit: $session.editor,
          rail: layout.rail, gutter: layout.gutter, width: layout.width
        )
        .environment(\.compactCanvas, layout.compact).environment(\.foldSplit, layout.split)
        .environment(\.narrowCanvas, layout.width < 300)
        .environment(\.windowFold, geo.windowFold).environment(\.windowButtons, geo.windowButtons)
        .id(session.book.plan.isDemo)
      } else {
        StartBudget(session: session).environment(\.windowFold, geo.windowFold)
          .environment(\.windowButtons, geo.windowButtons)
      }
    }
    .background(Color.paper.ignoresSafeArea())
    .tint(Color.inkAccent)
    .preferredColorScheme(appearance.scheme)
  }
}

enum Page: String, CaseIterable, Identifiable {
  case today = "Today"
  case cash = "Ledger"
  case bank = "Activity"
  case plan = "Spending plan"
  case shared = "Tabs"
  case worth = "Savings"
  case goals = "Goals"
  case reserves = "Emergency fund"
  case debt = "Debt payoff"
  case mortgage = "Mortgage"
  case retire = "Retirement"
  var everyday: Bool { [.today, .bank, .plan, .shared, .cash].contains(self) }
  var id: String { rawValue }
  var icon: String {
    switch self {
    case .worth: "chart.line.uptrend.xyaxis"
    case .goals: "target"
    case .debt: "percent"
    case .reserves: "umbrella"
    case .mortgage: "house"
    case .retire: "sun.horizon"
    case .today: "sun.max"
    case .bank: "creditcard"
    case .plan: "calendar"
    case .shared: "person.2"
    case .cash: "list.bullet.rectangle"
    }
  }
}
enum Editor: Identifiable {
  case charge(Charge)
  case split(Card)
  case rule(Rule)
  case budget, reset, household, examples, backup, bridge, bankSetup, erase
  case cardPayments(Card? = nil)
  // One entry from the bank, and money from someone that it shows.
  case bankEntry(String)
  case repaid(TabPerson, String)
  case settlement(TabPerson, TabScope?, Settlement?)
  case expense(ExpenseDraft)
  case person, message(TabPerson), statements
  case schedule(CashSchedule, income: Bool = false)
  // One payment, by its schedule and original date.
  case occurrence(UUID, Date)
  // A card payment that checking doesn't show yet.
  case paying(UUID)
  // The entries behind one figure in This period.
  case period(PeriodItem.Part)
  case receipt(UUID?)
  case account(Account)
  case goal(Account)
  case loan(Debt)
  case ledger(Ledger)
  case entry(UUID, Entry)
  var id: Int {
    switch self {
    case .charge: 0
    case .rule: 1
    case .budget: 2
    case .reset: 3
    case .split: 4
    case .household: 5
    case .receipt: 6
    case .account: 7
    case .loan: 8
    case .ledger: 9
    case .entry: 10
    case .settlement: 11
    case .schedule: 12
    case .examples: 14
    case .cardPayments: 15
    case .backup: 16
    case .bridge: 17
    case .bankSetup: 18
    case .erase: 19
    case .occurrence: 20
    case .goal: 21
    case .paying: 22
    case .period: 23
    case .expense: 40
    case .person: 41
    case .message: 42
    case .statements: 43
    case .bankEntry: 44
    case .repaid: 45
    }
  }
  // A form needs the whole height. A question or a single field doesn't.
  var heights: Set<PresentationDetent> {
    switch self {
    case .reset: [.medium]
    case .person, .paying: [.medium, .large]
    default: [.large]
    }
  }
  // Bank access, backups and erasing have their own confirmations.
  var canUndo: Bool {
    switch self {
    // Renaming or removing someone also pauses sharing, which Undo can't restart.
    case .bridge, .bankSetup, .backup, .erase, .reset, .examples, .household, .statements,
      .message:
      false
    default: true
    }
  }
}

extension Editor {
  static func newPurchase(_ p: Plan) -> Editor { .charge(p.newCharge(on: p.usualSource)) }
  static func newRule(_ p: Plan) -> Editor {
    .rule(Rule(name: "", amount: 0, start: p.today.plus(1), frequency: .monthly, until: p.limit))
  }
  static func newSchedule(_ p: Plan, income: Bool = false) -> Editor {
    .schedule(
      CashSchedule(
        rule: Rule(
          name: "", amount: 0, start: p.today.plus(1), frequency: .monthly, until: Rule.never,
          ends: false)),
      income: income)
  }
}
struct Workspace: View {
  @Binding var p: Plan
  @Binding var finances: Finances
  @State var owner: Int?
  @State var secondHome = false
  @Binding var ledgers: [Ledger]
  @ObservedObject var session: BudgetSession
  @Environment(\.scenePhase) var scenePhase
  @ObservedObject var connection: BankConnection
  @State var tabFocus: TabFocus?
  // Which of someone’s history is showing.
  @State var historyScope: TabScope?
  @State var page: Page? = .today
  @Binding var edit: Editor?
  @State private var showSettings = false
  #if os(iOS)
    @State private var pendingEditor: Editor?
    // Someone is in a text field, on a page or in a sheet.
    @State private var typing = false
  #else
    // Known a moment after launch, and connecting a mouse can change it.
    @State private var scrollerStyle = NSScroller.preferredScrollerStyle
  #endif
  @State var note = ""
  // The message that came with Undo. Later messages about something else don't show it.
  @State private var undoNote: String?
  @State private var beforeEdit: (book: BudgetBook, revision: Int, note: String)?
  @State var focusLow = false
  // What Activity is searching for, so another page can send you to an entry.
  @State var activitySearch = ""
  @State var registers = RegisterCache()
  @State var bank = BankDemo()
  @State var cashMode = 0
  @State var planMode = 0
  @State var showMore = false
  @Environment(\.compactCanvas) var compact
  @Environment(\.foldSplit) var split
  @Environment(\.barsAtSide) private var barsAtSide
  @Environment(\.windowButtons) var windowButtons
  @Environment(\.dynamicTypeSize) var type
  @Environment(\.accessibilityReduceMotion) var reduceMotion
  let rail: CGFloat
  let gutter: CGFloat
  let width: CGFloat
  var current: Page { page ?? .today }
  var phone: Bool { rail == 0 }
  let tabs: [Page] = [.today, .cash, .shared, .worth]
  // The buttons already add height for a fingertip.
  private var toastInset: CGFloat {
    #if os(iOS)
      5
    #else
      13
    #endif
  }
  // Smaller on iPad, so every page still fits when it's held sideways.
  private var logoGap: CGFloat {
    #if os(iOS)
      16
    #else
      26
    #endif
  }
  var animation: Animation? { reduceMotion ? nil : .easeOut(duration: 0.22) }

  private var undoKey: KeyboardShortcut? {
    #if os(iOS)
      // While someone types, ⌘Z only takes back the typing. iOS does that by itself.
      typing ? nil : KeyboardShortcut("z")
    #else
      KeyboardShortcut("z")
    #endif
  }

  #if os(iOS)
    private static let typingChanges = Publishers.MergeMany(
      [
        (UITextField.textDidBeginEditingNotification, true),
        (UITextView.textDidBeginEditingNotification, true),
        (UITextField.textDidEndEditingNotification, false),
        (UITextView.textDidEndEditingNotification, false),
      ].map { name, on in
        NotificationCenter.default.publisher(for: name).map { _ in on }
      })
  #endif

  var body: some View {
    Group {
      #if os(iOS)
        pages
      #else
        HStack(spacing: 0) {
          sidebar
          Divider()
          detail(current)
        }
      #endif
    }
    #if BUDGETPUFFIN_REVIEW
      .task { await runReview() }
    #endif
    #if os(iOS)
      .sheet(isPresented: $showSettings, onDismiss: {
        if let pendingEditor {
          edit = pendingEditor
          self.pendingEditor = nil
        }
      }) {
        BudgetSettings(session: session, connection: connection) { pendingEditor = $0 }.foldSheet()
      }
    #endif
    .task(id: scenePhase) {
      guard !p.isDemo, scenePhase == .active else { return }
      if session.failure != nil { session.save() }
      while !Task.isCancelled && session.screen == .book {
        if !session.erasing && edit == nil && p.today != cal.startOfDay(for: Date()) { p.advance(to: .now) }
        if session.failure == nil && p.feed.linked && !connection.busy && edit == nil
          && !showSettings && !session.erasing
        {
          refreshBank(automatic: true)
        }
        do { try await Task.sleep(for: .seconds(60)) } catch { return }
      }
    }
    .safeAreaInset(edge: .top) {
      if let issue = session.failure {
        HStack {
          Label(issue, systemImage: "exclamationmark.triangle.fill")
          Button("Retry") { session.save() }
        }.padding().background(Color.coral.opacity(0.14))
      }
    }
    .onChange(of: p.members.map(\.id)) { _, ids in
      // Leave the book alone when nothing changes, or Undo would think it's stale.
      if Set(finances.profiles.keys) != Set(ids) { finances.reconcile(ids) }
      if let owner, !ids.contains(owner) { self.owner = nil }
    }
    // The menu bar can ask before this window is open.
    .onChange(of: session.wantsRefresh, initial: true) { _, wanted in
      guard wanted else { return }
      session.wantsRefresh = false
      sync()
    }
    .onChange(of: tabFocus) { historyScope = nil }
    .onChange(of: page) { _, new in
      showMore = false
      // Leaving Tabs closes the person or event that was open there.
      if new != .shared { tabFocus = nil }
      if new != .bank { activitySearch = "" }
    }
    .onChange(of: edit?.id) { _, id in
      if id != nil {
        if beforeEdit == nil, edit?.canUndo == true {
          beforeEdit = (session.book, session.revision, note)
        }
      } else if let start = beforeEdit {
        beforeEdit = nil
        // Not every editor writes its own message. Never leave an older one up.
        if session.offerUndo(to: start.book, from: start.revision) {
          if note.isEmpty || note == start.note {
            note = session.book.holdsLess(than: start.book) ? "Removed." : "Saved."
          }
          undoNote = note
        }
      }
    }
    .sheet(item: $edit) { e in
      editor(e).tint(Color.inkAccent).environment(\.savingsAccounts, finances.accounts)
        .foldSheet(e.heights)
    }
    #if os(macOS)
      .onReceive(
        NotificationCenter.default.publisher(
          for: NSScroller.preferredScrollerStyleDidChangeNotification)
      ) { _ in scrollerStyle = NSScroller.preferredScrollerStyle }
    #else
      .onReceive(Self.typingChanges) { typing = $0 }
      // A sidebar shows the page itself. It should still be there once the tabs are back.
      .onChange(of: phone) { if !phone { showMore = false } }
    #endif
    .householdInvitations(plan: session.failure == nil ? p : nil)
    .overlay(alignment: .bottom) {
      if !note.isEmpty {
        let undo = session.canUndo && note == undoNote
        HStack(spacing: 12) {
          Image(systemName: "checkmark.circle.fill").accessibilityHidden(true)
          Text(note.tied).font(.callout.weight(.medium)).fixedSize(horizontal: false, vertical: true)
          Spacer(minLength: 0)
          if undo {
            Button {
              #if os(macOS)
                // While someone types, ⌘Z only takes back the typing.
                if NSApp.currentEvent?.type == .keyDown,
                  let field = NSApp.keyWindow?.firstResponder as? NSTextView, field.isEditable
                {
                  if let typed = field.undoManager, typed.canUndo { typed.undo() }
                  return
                }
              #endif
              session.undo()
              note = ""
            } label: {
              Text("Undo").font(.callout.weight(.bold)).underline().tappable()
            }.buttonStyle(.plain)
              .keyboardShortcut(undoKey).accessibilityHint("Puts your budget back as it was")
          }
          Button {
            session.clearUndo()
            note = ""
          } label: {
            Label("Dismiss", systemImage: "xmark").labelStyle(.iconOnly).padding(6).tappable()
          }.buttonStyle(.plain).help("Dismiss")
        }.padding(.horizontal, 13).padding(.vertical, toastInset).background(Color.deep, in: RoundedRectangle(cornerRadius: 16))
          .foregroundStyle(Color.paper).frame(maxWidth: split?.side ?? 560).padding(.horizontal)
          // Clear a tab bar at the bottom, and stay on one side of a fold.
          .padding(.bottom, phone && !barsAtSide ? 62 : 18)
          .frame(maxWidth: .infinity, alignment: split == nil ? .center : .trailing)
          .shadow(color: .black.opacity(0.14), radius: 10, y: 7)
          .transition(.move(edge: .bottom).combined(with: .opacity))
          // A sheet can cover the message. Start the clock when it closes.
          .task(id: "\(session.revision) \(undo) \(note) \(edit == nil)") {
            guard edit == nil else { return }
            // Leave time to read the message and change your mind.
            do {
              try await Task.sleep(for: .seconds(undo ? 9 : 5))
              note = ""
              session.clearUndo()
            } catch {}
          }
      }
    }
    .animation(animation, value: note)
    .sensoryFeedback(.selection, trigger: p.phase)
    .environment(\.change, ChangeAction { change($0, $1) })
  }

  #if os(iOS)
    // The tabs hold the page at every width, and a sidebar only takes the place of their bar.
    // So turning a phone, resizing a window or choosing larger text keeps the page as it was:
    // its search, its place and anything open in it.
    var pages: some View {
      HStack(spacing: 0) {
        if !phone {
          sidebar
          Divider()
        }
        TabView(
          selection: Binding(
            get: { listsPages ? 4 : (tabs.firstIndex(of: current) ?? 4) },
            set: { i in
              if i == 4 {
                showMore = true
              } else {
                showMore = false
                page = tabs[i]
              }
            })
        ) {
          ForEach(tabs.indices, id: \.self) { i in
            Tab(tabs[i].rawValue, systemImage: tabs[i].icon, value: i) {
              Group { if tabs[i] == current { detail(tabs[i]) } }.background { TabBarSwitch(hidden: !phone) }
            }
          }
          Tab("More", systemImage: "ellipsis", value: 4) {
            Group { if listsPages || tabs.contains(current) { more } else { detail(current) } }
              .background { TabBarSwitch(hidden: !phone) }
          }
        }
      }
    }

    // The sidebar lists every page already.
    private var listsPages: Bool { phone && showMore }

    private var more: some View {
      FoldStack(gutter: 20) { directory }
        .safeAreaInset(edge: .top, spacing: 0) {
          HStack {
            Text("More").font(.editorial(34)).accessibilityAddTraits(.isHeader)
            Spacer()
            Button { showSettings = true } label: {
              Label("Settings", systemImage: "gearshape").oneLine().tappable()
            }.buttonStyle(.plain)
          }.clearsWindowButtons().padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 10)
            .background(Color.paper.ignoresSafeArea(edges: .top))
        }.background(Color.paper.ignoresSafeArea())
    }
  #endif

  var sidebar: some View {
    let full = rail > 100
    return VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 8) {
        Coast(portrait: true).frame(width: 39, height: 36).background(Color.tide)
          .clipShape(Circle())
          // A resized iPad window puts its own buttons here.
          .opacity(windowButtons == .zero ? 1 : 0)
        if full {
          Text("BudgetPuffin").font(.editorial(22)).tracking(-0.7).lineLimit(1).minimumScaleFactor(
            0.75)
        }
      }.padding(.horizontal, 6).padding(.top, 22).padding(.bottom, logoGap)
      #if os(iOS)
        // Close the gaps before hiding any page. A shorter window than that scrolls, and
        // the bar shows it.
        ViewThatFits(in: .vertical) {
          pageList(full: full)
          pageList(full: full, tight: true)
          ScrollViewReader { proxy in
            ScrollView { pageList(full: full, tight: true) }.scrollIndicatorsFlash(onAppear: true)
              // The page you're on may be one of those below, such as after a link to it.
              .onChange(of: current, initial: true) {
                proxy.scrollTo(current.id, anchor: .center)
              }
          }
        }.frame(maxHeight: .infinity, alignment: .top)
      #else
        ScrollView { pageList(full: full) }.scrollIndicators(.hidden)
      #endif
      Divider().padding(.vertical, logoGap / 2 + 1)
      if full {
        Group {
          if p.isDemo {
            Button { session.leaveDemo() } label: {
              Label(leaveSampleLabel, systemImage: "person.crop.circle").tappable()
            }
          } else {
            Button { manageBank() } label: {
              Label(
                p.feed.linked ? "Manage accounts" : "Connect accounts",
                systemImage: "building.columns"
              ).tappable()
            }
          }
        }.closeTargetGap(12).buttonStyle(.plain).font(.headline).foregroundStyle(Color.inkAccent)
          .iconYields().oneLine()
          .padding(.horizontal, 8).padding(.bottom, 12)
        Text(
          p.isDemo
            ? "Local sample · Simulated bank"
            : session.failure == nil ? "Personal · Saved on device" : "Unsaved changes"
        ).font(
          .caption
        ).foregroundStyle(Color.subtle)
          .padding(.horizontal, 8).padding(.bottom, 12)
      }
      Group {
        #if os(macOS)
          SettingsLink { sidebarSettingsLabel }
        #else
          Button { showSettings = true } label: { sidebarSettingsLabel }
        #endif
      }
      .buttonStyle(.plain).help("Settings").accessibilityLabel("Settings")
      .padding(.bottom, 14)
    }
    .padding(.horizontal, 14).frame(width: rail).background(Color.rail.ignoresSafeArea())
    // The keyboard may cover the last pages. Squeezing the list would move them all.
    .ignoresSafeArea(.keyboard)
  }

  private func pageList(full: Bool, tight: Bool = false) -> some View {
    VStack(alignment: .leading, spacing: tight ? 0 : 4) {
      ForEach(Page.allCases) { item in
        if item == .worth || item == .shared {
          if full {
            Text(item == .worth ? "Planning" : "Together")
              .font(.subheadline.weight(.medium)).foregroundStyle(Color.subtle)
              .padding(.leading, 14).padding(.top, tight ? 8 : 17).padding(.bottom, tight ? 2 : 6)
          } else {
            Divider().padding(.vertical, 6)
          }
        }
        Button {
          showMore = false
          page = item
        } label: {
          HStack(spacing: 12) {
            Image(systemName: item.icon).frame(width: 22)
              .font(.system(size: full ? 16 : 20, weight: .medium))
            if full {
              Text(item.rawValue).lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
          }
          .font(.body.weight(current == item ? .semibold : .regular))
          .foregroundStyle(current == item ? Color.paper : Color.primary)
          .padding(.horizontal, full ? 12 : 0)
          #if os(iOS)
            .frame(maxWidth: .infinity, minHeight: tight ? 44 : 45)
          #else
            // Every page fits beside the shortest window.
            .frame(maxWidth: .infinity, minHeight: full ? 37 : 32)
          #endif
          .background(
            current == item ? Color.inkAccent : .clear, in: RoundedRectangle(cornerRadius: 11)
          )
          .contentShape(Rectangle())
        }.buttonStyle(.plain).help(item.rawValue).accessibilityLabel(item.rawValue)
          .accessibilityAddTraits(current == item ? .isSelected : [])
          .keyboardShortcut(
            KeyEquivalent(Character(String((Page.allCases.firstIndex(of: item)! + 1) % 10))),
            modifiers: item == .retire ? [.shift, .command] : .command)
      }
    }
  }

  var leaveSampleLabel: String {
    session.hasPersonalBook ? "Back to my budget" : "Start my budget"
  }

  private var sidebarSettingsLabel: some View {
    HStack(spacing: 12) {
      Image(systemName: "gearshape").frame(width: 22)
      if rail > 100 {
        Text("Settings")
        Spacer()
      }
    }.font(.headline)
      .padding(.horizontal, rail > 100 ? 12 : 0)
      .frame(maxWidth: .infinity, minHeight: 44)
      .contentShape(Rectangle())
  }

  private var settingsButton: some View {
    Button("Settings", systemImage: "gearshape") { showSettings = true }
  }

  var directory: some View {
    let more = Page.allCases.filter { !tabs.contains($0) }
    let everyday = more.prefix(4)
    let planning = more.dropFirst(4)
    return VStack(alignment: .leading, spacing: 18) {
      VStack(alignment: .leading, spacing: 18) {
        if split != nil {
          ForEach(everyday, content: directoryRow)
        } else {
          PageColumns(aside: compact ? nil : (width - 30) / 2) {
            ForEach(everyday, content: directoryRow)
          } side: {
            ForEach(planning, content: directoryRow)
          }.environment(\.pagePart, nil)
        }
      }.part(.first)
      VStack(alignment: .leading, spacing: 18) {
        if split != nil { ForEach(planning, content: directoryRow) }
        Divider()
        if p.isDemo {
          Button(leaveSampleLabel, systemImage: "person.crop.circle") { session.leaveDemo() }
            .rowWords().roomToTap()
        }
        Text(
          p.isDemo
            ? "BudgetPuffin\nLocal sample. Demo edits reset on quit."
            : "BudgetPuffin\nPersonal budget · Saved on this device".tied
        ).font(.callout)
          .foregroundStyle(Color.subtle)
      }.part(.rest)
    }.buttonStyle(.plain)
  }

  private func directoryRow(_ item: Page) -> some View {
    Button {
      page = item
      showMore = false
    } label: {
      HStack {
        Label(item.rawValue, systemImage: item.icon).rowWords()
        Spacer()
        Image(systemName: "chevron.right").foregroundStyle(Color.subtle)
      }.frame(minHeight: 44).contentShape(Rectangle())
    }
  }

  // The ledger pins its own figures and scrolls to any date.
  @ViewBuilder func detail(_ item: Page) -> some View {
    if item == .cash { ledger.id(item) } else { scrolling(item) }
  }

  func scrolling(_ item: Page) -> some View {
    ScrollViewReader { proxy in pageScroll(item).environment(\.scroller, proxy) }
  }

  private func pageScroll(_ item: Page) -> some View {
    FoldStack(gutter: gutter, long: item == .bank || tabFocus != nil) {
      VStack(alignment: .leading, spacing: compact ? 16 : 22) {
        if type.isAccessibilitySize { topBar(item).part(.first) }
        switch item {
        case .today: today
        case .plan: plans
        case .shared: tabsPage
        case .bank: activity
        case .cash: EmptyView()
        case .worth: worthPage
        case .goals: goalsPage
        case .debt: debtPage
        case .reserves: reservePage
        case .mortgage: mortgagePage
        case .retire: retirementPage
        }
      }
    }.modifier(PullToRefresh(connection: connection, on: canPull, refresh: sync))
      // Keep the title and Add within reach on a long page. Very large text
      // needs the whole screen, so the bar scrolls away there.
      .safeAreaInset(edge: .top, spacing: 0) {
        if !type.isAccessibilitySize {
          topBar(item).padding(.horizontal, gutter).padding(.top, phone ? 4 : 18)
            .padding(.bottom, 10).padding(.trailing, scrollerWidth)
            .background(Color.paper.ignoresSafeArea(edges: .top))
        }
      }
      // Open a person or an event at the top, not where the last page was scrolled.
      .background(Color.paper.ignoresSafeArea())
      .id(item == .shared ? "\(item.id)\(tabFocus.map { "\($0)" } ?? "")" : item.id)
  }

  var canPull: Bool {
    !p.isDemo && p.feed.linked && !p.feed.needsToken && !p.feed.mapping.isEmpty
  }

  // Scroll bars that are always on narrow the page but not the pinned header.
  var scrollerWidth: CGFloat {
    #if os(macOS)
      scrollerStyle == .legacy
        ? NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy) : 0
    #else
      0
    #endif
  }

  func topBar(_ item: Page) -> some View {
    let short = width < 860  // The buttons beside the date need the room.
    return HStack(spacing: 12) {
      if phone && !tabs.contains(item) {
        Button { showMore = true } label: {
          Label("Back", systemImage: "chevron.left")
            #if os(iOS)
              // With the button's own padding, this is 44 points across.
              .frame(minWidth: 20, minHeight: 30)
            #endif
        }.labelStyle(.iconOnly)
      }
      VStack(alignment: .leading, spacing: 2) {
        Text(item.rawValue).font(.editorial(phone ? 34 : 38)).tracking(-0.9)
          // The back button leaves less room. A slightly smaller title beats a second line.
          .lineLimit(phone && type <= .large ? 1 : 2).minimumScaleFactor(phone ? 0.5 : 0.68)
          .accessibilityAddTraits(.isHeader)
        if item == .today {
          Text(
            p.isDemo
              ? (short ? "Fri, Dec 18 · Demo" : "Friday, December 18, 2026 · Demo")
              : p.today.formatted(date: short ? .abbreviated : .complete, time: .omitted)
          )
          .font(.callout).foregroundStyle(Color.subtle)
        }
      }.frame(maxWidth: phone ? .infinity : nil, alignment: .leading)
        .layoutPriority(phone ? 0 : 5)  // The buttons beside it can drop to icons.
      if !phone { Spacer(minLength: 0) }
      if phone {
        Button { edit = .receipt(nil) } label: {
          Label("Receipt", systemImage: "doc.viewfinder")
            .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }.labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(Color.inkAccent).font(.title2)
        Menu {
          addActions
          Divider()
          Button(updateTitle, systemImage: "arrow.clockwise") { sync() }
          Divider()
          settingsButton
        } label: {
          Label("Add", systemImage: "plus.circle.fill")
            .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }.labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(Color.inkAccent)
          .font(.largeTitle)
      } else if item.everyday {
        // Every label fits, or only the main one, or none.
        ViewThatFits(in: .horizontal) {
          pageActions(others: true, main: true)
          pageActions(others: false, main: true)
          pageActions(others: false, main: false)
        }.layoutPriority(4)
      }
    }
    .buttonStyle(.secondary).controlSize(phone ? .regular : .large)
    .clearsWindowButtons()
  }

  private func pageActions(others: Bool, main: Bool) -> some View {
    HStack(spacing: 12) {  // Drops labels instead of moving buttons.
      Button(updateTitle, systemImage: "arrow.triangle.2.circlepath") { sync() }
        .labelStyle(.iconOnly).accessibilityLabel(updateTitle)
        .keyboardShortcut("u").help(updateTitle)
      Group {
        Button("Receipt", systemImage: "doc.viewfinder") { edit = .receipt(nil) }
          .accessibilityLabel("Itemize receipt").keyboardShortcut("r").help("Itemize receipt")
        Button("Plan purchase", systemImage: "calendar.badge.plus") { newRule() }
          .keyboardShortcut("p").help("Plan purchase")
        Button("Bill or income", systemImage: "banknote") { newSchedule() }
          .keyboardShortcut("b").help("Bill or income")
      }.labelStyle(AdaptiveLabels(iconOnly: !others))
      Button("Add purchase", systemImage: "plus") { newPurchase() }
        .labelStyle(AdaptiveLabels(iconOnly: !main))
        .buttonStyle(.primary).keyboardShortcut("n").help("Add purchase")
    }
  }

  @ViewBuilder var addActions: some View {
    Button("Purchase", systemImage: "cart") { newPurchase() }
    Button("Split an expense", systemImage: "person.2") { splitExpense() }
    Button("Bill or income", systemImage: "banknote") { newSchedule() }
    Button("Plan a purchase", systemImage: "calendar.badge.plus") { newRule() }
  }

  // Make a quick change from a list and offer to take it back.
  func change(_ message: String, _ work: () -> Void) {
    let before = session.book
    let start = session.revision
    work()
    session.offerUndo(to: before, from: start, inOneStep: true)
    note = message
    undoNote = message
  }

  @ViewBuilder func editor(_ e: Editor) -> some View {
    switch e {
    case .account(let a): AccountEditor(f: $finances, plan: p, a: a)
    case .goal(let a): GoalEditor(f: $finances, plan: p, a: a)
    case .loan(let d): DebtEditor(f: $finances, notice: $note, plan: p, d: d)
    case .ledger(let l): LedgerEditor(plan: $p, events: $ledgers, focus: $tabFocus, l: l)
    case .entry(let id, let e):
      if let index = ledgers.firstIndex(where: { $0.id == id }) {
        EntryEditor(l: $ledgers[index], names: tabBook.view(ledgers[index]), e: e)
      }
    case .bankSetup, .bridge:
      BudgetSetup(
        plan: p, path: .banks, updating: true, pending: session.pendingSetup,
        connection: .init(automatic: $p.feed.automatic) {
          connection.disconnect(plan: $p, notice: $note)
        }
      ) { feed in
        if p.feed.id == feed.id && p.feed.attempts != feed.attempts {
          p.feed.attempts = feed.attempts
        }
        edit = nil
      } onSave: { plan in
        // A payment already planned can follow the bank without adding one.
        let payments = plan.schedules != p.schedules || plan.rules != p.rules
        // Types can be saved without reaching the bank.
        let checked =
          plan.feed.accounts.compactMap(\.through).max() != p.feed.accounts.compactMap(\.through).max()
        let automatic = p.feed.automatic
        p = plan
        p.feed.automatic = automatic
        edit = nil
        page = .today
        note =
          payments
          ? "Accounts and payments saved."
          : checked ? "Accounts saved. No new payments found." : "Accounts saved."
        if !finances.bankOffers(p.feed).isEmpty || !finances.loanOffers(p.feed).isEmpty {
          note = "Open Savings to match your bank accounts."
        }
      }
      .onChange(of: p.feed.linked) { _, linked in if !linked { edit = nil } }
      #if os(macOS)
        .frame(width: 840, height: 610)
      #elseif os(iOS)
        .presentationSizing(.page)
      #endif
    case .erase: EraseBudget(session: session)
    case .backup: BackupExportView(book: session.book)
    case .paying(let id):
      CardOnItsWay(plan: $p, id: id).environment(\.change, ChangeAction { change($0, $1) })
    case .period(let part): PeriodItems(plan: p, part: part)
    case .cardPayments(let card): CardPaymentsEditor(model: $p, card: card)
    case .bankEntry(let id):
      BankEntrySheet(plan: $p, id: id, open: { edit = $0 }) { search in
        activitySearch = search
        page = .bank
        edit = nil
      }.environment(\.change, ChangeAction { change($0, $1) })
    case .repaid(let person, let row):
      SettleForm(
        plan: $p, notice: $note, ledgers: ledgers, person: person,
        bankRow: p.feed.records[row]?.transaction)
    case .household:
      HouseholdEditor(
        model: $p, people: p.members, book: tabBook, opening: p.includeOpening,
        protectedMembers: p.isDemo
          ? []
          : Set(finances.accounts.map(\.owner) + finances.debts.map(\.owner)).union(
            p.feed.protectedMembers))
    case .receipt(let id): ReceiptEditor(model: $p, notice: $note, target: id)
    case .charge(let c):
      ChargeForm(model: $p, charge: c, notice: $note) { edit = .expense($0) }
    case .split(let card):
      SplitForm(model: $p, card: card, split: p.cardSplits[card] ?? p.everyone)
    case .rule(let r): RuleForm(model: $p, rule: r, notice: $note)
    case .budget: BudgetForm(model: $p)
    case .settlement(let person, let scope, let payment):
      SettleForm(
        plan: $p, notice: $note, ledgers: ledgers, person: person, scope: scope, existing: payment)
    case .expense(let draft):
      ExpenseForm(plan: $p, ledgers: $ledgers, notice: $note, draft: draft)
    case .person:
      AddPersonForm(plan: $p, book: tabBook) { member in
        note = "\(member.name) added."
        tabFocus = .person(member.sharingID)
      }
    case .message(let person): MessageForm(person: person, message: tabBook.summary(person))
    case .statements: StatementCenter(plan: p, ledgers: ledgers)
    case .schedule(let s, let income):
      ScheduleEditor(model: $p, notice: $note, schedule: s, income: income)
    case .occurrence(let id, let date):
      OccurrenceEditor(model: $p, notice: $note, id: id, original: date)
    case .examples: examples
    case .reset:
      VStack(spacing: 18) {
        Text("Reset the sample?").font(.editorial(27)).accessibilityAddTraits(.isHeader)
        Text("This clears all edits, events and simulated bank activity.").foregroundStyle(
          Color.subtle)
        ButtonRow {
          Button("Cancel") { edit = nil }.roomToTap().keyboardShortcut(.cancelAction)
          Button("Reset demo", role: .destructive) {
            finances = .sample
            ledgers = Ledger.samples()
            tabFocus = nil
            owner = nil
            secondHome = false
            p = .demo
            bank = BankDemo()
            note = ""
            page = .today
            focusLow = false
            showMore = false
            planMode = 0
            cashMode = 0
            edit = nil
          }.roomToTap().keyboardShortcut(.defaultAction)
        }
      }.padding(28)
    }
  }

  var updateTitle: String {
    if p.isDemo { return "Simulate update" }
    if connection.busy { return "Refreshing…" }
    if p.feed.needsToken { return "Manage access" }
    if p.feed.linked && p.feed.mapping.isEmpty { return "Choose accounts" }
    return p.feed.linked ? "Refresh bank" : "Connect accounts"
  }

  func manageBank() {
    page = .bank
    guard !connection.busy else { return }
    edit = p.feed.linked ? .bridge : .bankSetup
  }

  func sync() {
    if p.isDemo {
      note = bank.sync(&p)
    } else if !p.feed.linked || p.feed.needsToken || p.feed.mapping.isEmpty {
      manageBank()
    } else if !connection.busy {
      refreshBank(automatic: false)
    }
  }
  func newPurchase() { edit = .newPurchase(p) }
  func newRule() { edit = .newRule(p) }
  func newSchedule(income: Bool = false) { edit = .newSchedule(p, income: income) }
  func heading(_ name: String, _ action: String, _ work: @escaping () -> Void) -> some View {
    // Very large text puts the button under its heading.
    let large = type.isAccessibilitySize
    let layout =
      large
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout())
    return layout {
      Text(name).font(.editorial(compact ? 22 : 25)).accessibilityAddTraits(.isHeader)
      if !large { Spacer() }
      Button(action: work) {
        Text(action).font(.callout.weight(.semibold)).foregroundStyle(Color.inkAccent)
          .oneLine().fixedSize(horizontal: !large, vertical: true)
          .tappable(large ? .leading : .trailing)
      }.buttonStyle(.plain)
    }
  }
  func line(_ name: String, _ value: String, _ strong: Bool = false) -> some View {
    // Very large text puts the amount under its label.
    let layout =
      type.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
      : AnyLayout(HStackLayout())
    return layout {
      Text(name.tied)
      if !type.isAccessibilitySize { Spacer() }
      Text(value).monospacedDigit().fixedSize()
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .fontWeight(strong ? .semibold : .regular)
  }
}

// Pull a page down on iPhone or iPad to check the bank.
struct PullToRefresh: ViewModifier {
  let connection: BankConnection
  let on: Bool
  let refresh: () -> Void

  func body(content: Content) -> some View {
    #if os(iOS)
      if on {
        content.refreshable { @MainActor in
          guard !connection.busy else { return }
          refresh()
          while connection.busy { try? await Task.sleep(for: .milliseconds(200)) }
        }
      } else {
        content
      }
    #else
      content
    #endif
  }
}

struct AdaptiveLabels: LabelStyle {
  let iconOnly: Bool
  func makeBody(configuration: Configuration) -> some View {
    if iconOnly {
      // Keeps the title for VoiceOver.
      Label(configuration).labelStyle(.iconOnly)
    } else {
      HStack(spacing: 6) {
        configuration.icon
        configuration.title
      }
    }
  }
}
