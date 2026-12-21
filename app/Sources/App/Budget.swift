// SPDX-License-Identifier: MPL-2.0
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
    #else
      WindowGroup { Root(session: session) }
    #endif
  }
}

struct Root: View {
  @ObservedObject var session: BudgetSession
  @Environment(\.dynamicTypeSize) var type
  var body: some View {
    GeometryReader { geo in
      let width = geo.size.width
      let phone = width < 730 || type.isAccessibilitySize
      let rail: CGFloat = phone ? 0 : (width < 1050 ? 82 : 224)
      let gutter: CGFloat = phone ? 16 : (width < 1100 ? 22 : 34)
      let content = width - rail - gutter * 2
      if session.screen == .book {
        Workspace(
          p: $session.book.plan, finances: $session.book.finances, ledgers: $session.book.ledgers,
          session: session, rail: rail, gutter: gutter, width: content
        )
        .environment(\.compactCanvas, content < 660 || type.isAccessibilitySize)
        .id(session.book.plan.isDemo)
      } else {
        StartBudget(session: session)
      }
    }
    .background(Color.paper.ignoresSafeArea())
    .tint(Color.inkAccent)
  }
}

enum Page: String, CaseIterable, Identifiable {
  case today = "Today"
  case bank = "Activity"
  case cash = "Cash flow"
  case plan = "Spending plan"
  case shared = "Household"
  case groups = "Group ledgers"
  case worth = "Net worth"
  case goals = "Savings goals"
  case debt = "Debt payoff"
  case reserves = "Emergency fund"
  case mortgage = "Mortgage"
  case retire = "Retirement"
  var everyday: Bool { [.today, .bank, .plan, .shared, .cash].contains(self) }
  var id: String { rawValue }
  var icon: String {
    switch self {
    case .worth: "chart.pie"
    case .goals: "target"
    case .debt: "percent"
    case .reserves: "umbrella"
    case .mortgage: "house"
    case .retire: "sun.horizon"
    case .groups: "person.3"
    case .today: "sun.max"
    case .bank: "creditcard"
    case .plan: "calendar"
    case .shared: "person.2"
    case .cash: "chart.xyaxis.line"
    }
  }
}
enum Editor: Identifiable {
  case charge(Charge)
  case split(Card)
  case rule(Rule)
  case budget, reset, household, examples, cardPayments, backup, bridge, bankSetup
  case settlement(Member)
  case schedule(CashSchedule)
  case receipt(UUID?)
  case account(Account)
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
    }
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
  @StateObject var connection = BankConnection()
  @State var eventID: UUID?
  @State var page: Page? = .today
  @State var edit: Editor?
  @State var note = ""
  @State var focusLow = false
  @State var bank = BankDemo()
  @State var cashMode = 0
  @State var planMode = 0
  @State var activeDay: Date?
  @State var showMore = false
  @AppStorage("appearance") private var appearance = "system"
  var scheme: ColorScheme? {
    get { appearance == "dark" ? .dark : appearance == "light" ? .light : nil }
    nonmutating set {
      appearance = newValue == .dark ? "dark" : newValue == .light ? "light" : "system"
    }
  }
  @Environment(\.compactCanvas) var compact
  @Environment(\.accessibilityReduceMotion) var reduceMotion
  let rail: CGFloat
  let gutter: CGFloat
  let width: CGFloat
  var current: Page { page ?? .today }
  var phone: Bool { rail == 0 }
  let tabs: [Page] = [.today, .bank, .cash, .shared]
  var animation: Animation? { reduceMotion ? nil : .easeOut(duration: 0.22) }

  var body: some View {
    Group {
      #if os(iOS)
        if phone { mobile } else { desktop }
      #else
        desktop
      #endif
    }
    #if BUDGETPUFFIN_REVIEW
      .task { await runReview() }
    #endif
    .preferredColorScheme(scheme)
    .task(id: scenePhase) {
      guard !p.isDemo, scenePhase == .active else { return }
      if session.failure != nil { session.save() }
      while !Task.isCancelled {
        if p.today != cal.startOfDay(for: Date()) { p.advance(to: .now) }
        if session.failure == nil && p.feed.linked && !connection.busy && edit == nil {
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
      finances.reconcile(ids)
      if let owner, !ids.contains(owner) { self.owner = nil }
    }
    .onChange(of: page) { _, _ in
      showMore = false
      activeDay = nil
    }
    .sheet(item: $edit) { e in
      editor(e).tint(Color.inkAccent)
    }
    .householdInvitations(plan: session.failure == nil ? p : nil)
    .overlay(alignment: .top) {
      if !note.isEmpty {
        HStack(spacing: 12) {
          Image(systemName: "bell.badge.fill")
          Text(note).font(.callout.weight(.medium)).fixedSize(horizontal: false, vertical: true)
          Button("Dismiss", systemImage: "xmark") { note = "" }
            .labelStyle(.iconOnly).buttonStyle(.plain).padding(6)
        }.padding(13).background(Color.deep, in: RoundedRectangle(cornerRadius: 16))
          .foregroundStyle(Color.paper).frame(maxWidth: 560).padding()
          .shadow(color: .black.opacity(0.14), radius: 10, y: 7)
          .transition(.move(edge: .top).combined(with: .opacity))
          .task(id: note) {
            do {
              try await Task.sleep(for: .seconds(5))
              note = ""
            } catch {}
          }
      }
    }
    .animation(animation, value: note)
    .sensoryFeedback(.selection, trigger: p.phase)
  }

  var desktop: some View {
    HStack(spacing: 0) {
      sidebar
      Divider()
      detail(current)
    }
  }

  #if os(iOS)
    var mobile: some View {
      TabView(
        selection: Binding(
          get: { showMore || !tabs.contains(current) ? 4 : (tabs.firstIndex(of: current) ?? 0) },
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
          Tab(tabs[i] == .shared ? "Shared" : tabs[i].rawValue, systemImage: tabs[i].icon, value: i)
          {
            if tabs[i] == current { detail(tabs[i]) }
          }
        }
        Tab("More", systemImage: "ellipsis", value: 4) {
          if showMore || tabs.contains(current) {
            ScrollView { directory.padding(20) }.background(Color.paper)
          } else {
            detail(current)
          }
        }
      }
    }
  #endif

  var sidebar: some View {
    let full = rail > 100
    return VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 8) {
        Coast(portrait: true).frame(width: 39, height: 36).clipShape(Circle())
        if full {
          Text("BudgetPuffin").font(.editorial(22)).tracking(-0.7).lineLimit(1).minimumScaleFactor(
            0.75)
        }
      }.padding(.horizontal, 6).padding(.top, 22).padding(.bottom, 26)
      ScrollView {
        VStack(alignment: .leading, spacing: 4) {
          ForEach(Page.allCases) { item in
            if item == .worth || item == .shared {
              if full {
                Text(item == .worth ? "Planning" : "Together")
                  .font(.subheadline.weight(.medium)).foregroundStyle(Color.subtle)
                  .padding(.leading, 14).padding(.top, 17).padding(.bottom, 6)
              } else {
                Divider().padding(.vertical, 6)
              }
            }
            Button {
              page = item
            } label: {
              HStack(spacing: 12) {
                Image(systemName: item.icon).frame(width: 22)
                  .font(.system(size: full ? 16 : 20, weight: .medium))
                if full {
                  Text(item.rawValue).lineLimit(1).minimumScaleFactor(0.8)
                  Spacer(minLength: 0)
                }
              }
              .font(.body.weight(current == item ? .semibold : .regular))
              .foregroundStyle(current == item ? Color.paper : Color.primary)
              .padding(.horizontal, full ? 12 : 0)
              #if os(iOS)
                .frame(maxWidth: .infinity, minHeight: 45)
              #else
                .frame(maxWidth: .infinity, minHeight: 37)
              #endif
              .background(
                current == item ? Color.inkAccent : .clear, in: RoundedRectangle(cornerRadius: 11)
              )
              .contentShape(Rectangle())
            }.buttonStyle(.plain).help(item.rawValue).accessibilityLabel(item.rawValue)
              .accessibilityAddTraits(current == item ? .isSelected : [])
              .keyboardShortcut(
                KeyEquivalent(Character(String((Page.allCases.firstIndex(of: item)! + 1) % 10))),
                modifiers: item == .mortgage || item == .retire ? [.shift, .command] : .command)
          }
        }
      }.scrollIndicators(.hidden)
      Divider().padding(.vertical, 14)
      if full {
        Group {
          if p.isDemo {
            Button(leaveSampleLabel, systemImage: "person.crop.circle") { session.leaveDemo() }
          } else {
            Button(
              p.feed.linked ? "Manage accounts" : "Connect accounts",
              systemImage: "building.columns"
            ) { manageBank() }
          }
        }.buttonStyle(.plain).font(.headline).foregroundStyle(Color.inkAccent)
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
      Menu {
        options
      } label: {
        HStack {
          Image(systemName: "person.crop.circle.fill").font(.title2)
          if full {
            Text(p.members[0].name).lineLimit(1)
            Spacer()
            Image(systemName: "ellipsis")
          }
        }.frame(maxWidth: .infinity, minHeight: 40)
      }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .accessibilityLabel("Settings and demo").padding(.horizontal, 8).padding(.bottom, 14)
    }
    .padding(.horizontal, 14).frame(width: rail).background(Color.rail.ignoresSafeArea())
  }

  var leaveSampleLabel: String {
    session.hasPersonalBook ? "Return to my budget" : "Start my budget"
  }

  @ViewBuilder var dataOptions: some View {
    if p.isDemo {
      Button(leaveSampleLabel, systemImage: "person.crop.circle") { session.leaveDemo() }
      Button("Try a scenario", systemImage: "play.circle") { edit = .examples }
      Button("Reset demo", systemImage: "arrow.counterclockwise") { edit = .reset }
    } else {
      Button("Card payments", systemImage: "creditcard") { edit = .cardPayments }
      Button("Export encrypted backup", systemImage: "square.and.arrow.up") { edit = .backup }
      Button("Explore sample household", systemImage: "play.circle") { session.demo() }
        .disabled(session.failure != nil || connection.busy)
    }
  }

  @ViewBuilder var options: some View {
    Button("Manage household", systemImage: "person.2") { edit = .household }
    Button("Edit budget", systemImage: "slider.horizontal.3") { edit = .budget }
    Picker("Appearance", selection: Binding(get: { scheme }, set: { scheme = $0 })) {
      Text("System").tag(ColorScheme?.none)
      Text("Light").tag(Optional(ColorScheme.light))
      Text("Dark").tag(Optional(ColorScheme.dark))
    }
    Divider()
    dataOptions
    if let source = Bundle.main.object(forInfoDictionaryKey: "BudgetPuffinSource") as? String,
      let url = URL(string: source)
    {
      Divider()
      Link(destination: url) { Label("Source code · MPL 2.0", systemImage: "chevron.left.forwardslash.chevron.right") }
    }
  }

  var directory: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack {
        Text("More").font(.editorial(35))
        Spacer()
        Menu("Settings", systemImage: "gearshape") { options }.labelStyle(.iconOnly).font(.title2)
      }
      ForEach(Page.allCases.filter { !tabs.contains($0) }) { item in
        Button {
          page = item
          showMore = false
        } label: {
          HStack {
            Label(item.rawValue, systemImage: item.icon)
            Spacer()
            Image(systemName: "chevron.right").foregroundStyle(Color.subtle)
          }.frame(minHeight: 44).contentShape(Rectangle())
        }
      }
      Divider()
      Button("Manage household", systemImage: "person.2") { edit = .household }
      dataOptions
      Text(
        p.isDemo
          ? "BudgetPuffin\nLocal sample. Demo edits reset on quit."
          : "BudgetPuffin\nPersonal budget · Saved on this device"
      ).font(.callout)
        .foregroundStyle(Color.subtle)
    }.buttonStyle(.plain)
  }

  func detail(_ item: Page) -> some View {
    ScrollView {
      VStack(alignment: .leading, spacing: compact ? 16 : 22) {
        topBar(item)
        switch item {
        case .today: today
        case .plan: plans
        case .shared: shared
        case .bank: activity
        case .cash: cash
        case .worth: worthPage
        case .goals: goalsPage
        case .debt: debtPage
        case .reserves: reservePage
        case .mortgage: mortgagePage
        case .retire: retirementPage
        case .groups: groupsPage
        }
      }.padding(.horizontal, gutter).padding(.top, phone ? 8 : 22).padding(.bottom, 32)
        .frame(maxWidth: .infinity, alignment: .leading)
    }.scrollDismissesKeyboard(.interactively)
      .background(Color.paper.ignoresSafeArea()).id(item)
  }

  func topBar(_ item: Page) -> some View {
    HStack(spacing: 12) {
      if phone && !tabs.contains(item) {
        Button("Back", systemImage: "chevron.left") { showMore = true }.labelStyle(.iconOnly)
      }
      VStack(alignment: .leading, spacing: 2) {
        Text(item.rawValue).font(.editorial(phone ? 34 : 38)).tracking(-0.9)
          .lineLimit(2).minimumScaleFactor(0.68).accessibilityAddTraits(.isHeader)
        if item == .today {
          Text(
            p.isDemo
              ? (phone ? "Fri, Dec 18 · Demo" : "Friday, December 18, 2026 · Demo")
              : p.today.formatted(date: phone ? .abbreviated : .complete, time: .omitted)
          )
          .font(.callout).foregroundStyle(Color.subtle)
        }
      }
      Spacer(minLength: 0)
      if phone {
        Button("Receipt", systemImage: "doc.viewfinder") { edit = .receipt(nil) }
          .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(Color.inkAccent).frame(
            minWidth: 44, minHeight: 44
          ).font(.title2)
        Menu("Add", systemImage: "plus.circle.fill") {
          Button("Add charge", systemImage: "creditcard") { edit = .charge(p.newCharge()) }
          Button("Plan expense", systemImage: "calendar.badge.plus") { newRule() }
          Button("Income or bill", systemImage: "banknote") { newSchedule() }
          Button(updateTitle, systemImage: "arrow.clockwise") { sync() }
          Divider()
          options
        }.labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(Color.inkAccent).font(
          .largeTitle
        ).frame(minWidth: 44, minHeight: 44)
      } else {
        if item.everyday {
          Button(updateTitle, systemImage: "arrow.triangle.2.circlepath") { sync() }
            .accessibilityLabel(updateTitle)
            .keyboardShortcut("u").help(updateTitle)
          Button("Receipt", systemImage: "doc.viewfinder") { edit = .receipt(nil) }
            .accessibilityLabel("Itemize receipt").keyboardShortcut("r")
          Button("Plan expense", systemImage: "calendar.badge.plus") { newRule() }
            .accessibilityLabel("Plan expense").keyboardShortcut("p")
          Button("Add charge", systemImage: "plus") { edit = .charge(p.newCharge()) }
            .buttonStyle(.borderedProminent).accessibilityLabel("Add charge").keyboardShortcut("n")
        }
      }
    }
    .labelStyle(AdaptiveLabels(iconOnly: width < 830 && !phone))
    .buttonStyle(.bordered).controlSize(phone ? .regular : .large)
  }

  @ViewBuilder func editor(_ e: Editor) -> some View {
    switch e {
    case .account(let a): AccountEditor(f: $finances, people: p.members, a: a)
    case .loan(let d): DebtEditor(f: $finances, people: p.members, d: d)
    case .ledger(let l): LedgerEditor(events: $ledgers, selected: $eventID, l: l)
    case .entry(let id, let e):
      if let index = ledgers.firstIndex(where: { $0.id == id }) {
        EntryEditor(l: $ledgers[index], e: e)
      }
    case .bankSetup:
      BudgetSetup(plan: p, path: .banks, updating: true) { feed in
        if p.feed.id == feed.id && p.feed.attempts != feed.attempts {
          p.feed.attempts = feed.attempts
        }
        edit = nil
      } onSave: { plan in
        p = plan
        edit = nil
        page = .today
      }
      #if os(macOS)
        .frame(width: 840, height: 610)
      #elseif os(iOS)
        .presentationSizing(.page)
      #endif
    case .bridge: BridgeSettings(plan: $p, notice: $note, connection: connection)
    case .backup: BackupExportView(book: session.book)
    case .cardPayments: CardPaymentsEditor(model: $p)
    case .household:
      HouseholdEditor(
        model: $p, people: p.members, opening: p.includeOpening,
        protectedMembers: p.isDemo
          ? []
          : Set(finances.accounts.map(\.owner) + finances.debts.map(\.owner)).union(
            p.feed.protectedMembers))
    case .receipt(let id): ReceiptEditor(model: $p, notice: $note, target: id)
    case .charge(let c): ChargeForm(model: $p, charge: c, notice: $note)
    case .split(let card):
      SplitForm(model: $p, card: card, split: p.cardSplits[card] ?? p.everyone)
    case .rule(let r): RuleForm(model: $p, rule: r, notice: $note)
    case .budget: BudgetForm(model: $p)
    case .settlement(let member): SettleForm(p: $p, member: member)
    case .schedule(let s): RuleForm(model: $p, rule: s.rule, notice: $note, schedule: s)
    case .examples: examples
    case .reset:
      VStack(spacing: 18) {
        Text("Reset the sample?").font(.editorial(27))
        Text("This clears all edits, events and simulated bank activity.").foregroundStyle(
          Color.subtle)
        HStack {
          Button("Cancel") { edit = nil }.keyboardShortcut(.cancelAction)
          Button("Reset demo", role: .destructive) {
            finances = Finances()
            ledgers = Ledger.samples()
            eventID = nil
            owner = nil
            secondHome = false
            p = .demo
            bank = BankDemo()
            note = ""
            page = .today
            focusLow = false
            showMore = false
            activeDay = nil
            planMode = 0
            cashMode = 0
            edit = nil
          }.keyboardShortcut(.defaultAction)
        }
      }.padding(28).presentationDetents([.medium])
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
  func newRule() {
    edit = .rule(
      Rule(name: "", amount: 0, start: p.today.plus(1), frequency: .monthly, until: p.limit))
  }
  func newSchedule() {
    edit = .schedule(
      CashSchedule(
        rule: Rule(name: "", amount: 0, start: p.today.plus(1), frequency: .monthly, until: p.limit)
      ))
  }
  func heading(_ name: String, _ action: String, _ work: @escaping () -> Void) -> some View {
    HStack {
      Text(name).font(.editorial(compact ? 22 : 25)).accessibilityAddTraits(.isHeader)
      Spacer()
      Button(action, action: work).buttonStyle(.plain).foregroundStyle(Color.inkAccent).font(
        .callout.weight(.semibold))
    }
  }
  func line(_ name: String, _ value: String, _ strong: Bool = false) -> some View {
    HStack {
      Text(name)
      Spacer()
      Text(value).monospacedDigit().fixedSize()
    }
    .fontWeight(strong ? .semibold : .regular)
  }
}

struct AdaptiveLabels: LabelStyle {
  let iconOnly: Bool
  func makeBody(configuration: Configuration) -> some View {
    HStack(spacing: 6) {
      configuration.icon
      if !iconOnly { configuration.title }
    }
  }
}
func parse(_ s: String) -> Int? {
  let str = s.trimmingCharacters(in: .whitespacesAndNewlines)
  guard str.range(of: "^-?[0-9]{1,7}([.][0-9]{1,2})?$", options: .regularExpression) != nil,
    let n = Double(str)
  else { return nil }
  return Int((n * 100).rounded())
}
func raw(_ n: Int) -> String { n == 0 ? "" : String(format: "%.2f", Double(n) / 100) }
