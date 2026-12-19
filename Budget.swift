import AppKit
import Charts
import SwiftUI

@main @MainActor final class BudgetPuffinApp: NSObject, NSApplicationDelegate {
  var window: NSWindow!
  static func main() {
    let app = NSApplication.shared
    let delegate = BudgetPuffinApp()
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    withExtendedLifetime(delegate) { app.run() }
  }
  func applicationDidFinishLaunching(_ notification: Notification) {
    let bar = NSMenu()
    let main = bar.addItem(withTitle: "BudgetPuffin", action: nil, keyEquivalent: "")
    let menu = NSMenu()
    menu.addItem(
      withTitle: "Quit BudgetPuffin", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    main.submenu = menu
    let edit = bar.addItem(withTitle: "Edit", action: nil, keyEquivalent: "")
    let sub = NSMenu(title: "Edit")
    for (title, key, selector) in [
      ("Cut", "x", "cut:"), ("Copy", "c", "copy:"), ("Paste", "v", "paste:"),
      ("Select All", "a", "selectAll:"),
    ] { sub.addItem(withTitle: title, action: NSSelectorFromString(selector), keyEquivalent: key) }
    edit.submenu = sub
    NSApp.mainMenu = bar
    let w = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 1110, height: 790),
      styleMask: [.titled, .resizable, .closable, .miniaturizable], backing: .buffered, defer: false
    )
    window = w
    w.title = "BudgetPuffin"
    w.isReleasedWhenClosed = false
    w.contentViewController = NSHostingController(
      rootView: Workspace().frame(minWidth: 940, minHeight: 660))
    w.setContentSize(NSSize(width: 1110, height: 790))
    w.center()
    w.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
enum Page: String, CaseIterable, Identifiable {
  case today = "Daily spending"
  case bank = "Card activity"
  case plan = "Planned expenses"
  case shared = "Shared tab"
  case cash = "Cash flow"
  case worth = "Net worth"
  case goals = "Savings goals"
  case debt = "Debt payoff"
  case reserves = "Emergency fund"
  case mortgage = "Mortgage"
  case retire = "Retirement"
  case groups = "Group ledgers"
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
    case .today: "calendar"
    case .bank: "creditcard"
    case .plan: "repeat"
    case .shared: "person.2"
    case .cash: "chart.xyaxis.line"
    }
  }
}
enum Editor: Identifiable {
  case charge(Charge)
  case split(Card)
  case rule(Rule)
  case budget, reset, household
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
    }
  }
}
struct Workspace: View {
  @State var p = Plan()
  @State var finances = Finances()
  @State var owner: Int?
  @State var secondHome = false
  @State var ledgers = Ledger.samples()
  @State var eventID: UUID?
  @State var page: Page? = .today
  @State var edit: Editor?
  @State var note = ""
  @State var focusLow = false
  @State var tour = 0
  @State var stage = 0
  var body: some View {
    NavigationSplitView {
      List(selection: $page) {
        Section(p.members[0].name) {
          ForEach(Page.allCases.filter { $0.everyday }) { item in
            Label(item.rawValue, systemImage: item.icon).tag(item)
          }
        }
        Section("Planning") {
          ForEach(Page.allCases.filter { !$0.everyday && $0 != .groups }) { item in
            Label(item.rawValue, systemImage: item.icon).tag(item)
          }
        }
        Section("Events") {
          Label(Page.groups.rawValue, systemImage: Page.groups.icon).tag(Page.groups)
        }
      }.navigationSplitViewColumnWidth(min: 185, ideal: 204, max: 250)
        .safeAreaInset(edge: .bottom) {
          VStack(alignment: .leading, spacing: 9) {
            Label("Local prototype", systemImage: "macbook").font(.headline)
            Text("Dec 18, 2026 snapshot\nSimulated bank activity\nChanges reset on quit").font(
              .callout
            ).foregroundStyle(.secondary)
            Button("Household…", systemImage: "person.2") { edit = .household }
            Button("Reset demo…") { edit = .reset }
          }.frame(maxWidth: .infinity, alignment: .leading).padding(16)
        }
    } detail: {
      VStack(spacing: 0) {
        if !note.isEmpty {
          HStack {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.teal)
            Text(note).fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button("Dismiss", systemImage: "xmark") { note = "" }.labelStyle(.iconOnly).buttonStyle(
              .plain)
          }.padding(12).background(.teal.opacity(0.09))
        }
        ScrollViewReader { proxy in
          ScrollView {
            VStack(alignment: .leading, spacing: 20) {
              Color.clear.frame(height: 0).id("top")
              switch page ?? .today {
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
            }.padding(.horizontal, 30).padding(.bottom, 32).frame(
              maxWidth: 1120, alignment: .leading)
          }.onChange(of: page) { _, _ in proxy.scrollTo("top", anchor: .top) }
        }
      }.navigationTitle((page ?? .today).rawValue)
        .toolbar {
          ToolbarItemGroup {
            if (page ?? .today).everyday {
              Button("Receipt", systemImage: "doc.viewfinder") { edit = .receipt(nil) }.labelStyle(
                .titleAndIcon
              ).keyboardShortcut("r").help("Itemize a receipt photo or screenshot")
              Button("Simulate bank update", systemImage: "arrow.triangle.2.circlepath") { sync() }
                .labelStyle(.titleAndIcon).help("Run the next sample bank event")
              Button("Plan expense", systemImage: "calendar.badge.plus") { newRule() }.labelStyle(
                .titleAndIcon)
              Button("Add charge", systemImage: "plus") {
                edit = .charge(p.newCharge())
              }.labelStyle(.titleAndIcon).keyboardShortcut("n")
            }
          }
        }
    }.tint(.teal).onChange(of: p.members.map(\.id)) { _, ids in
      finances.reconcile(ids)
      if let owner, !ids.contains(owner) { self.owner = nil }
    }.sheet(item: $edit) { e in
      switch e {
      case .account(let a): AccountEditor(f: $finances, people: p.members, a: a)
      case .loan(let d): DebtEditor(f: $finances, people: p.members, d: d)
      case .ledger(let l): LedgerEditor(events: $ledgers, selected: $eventID, l: l)
      case .entry(let id, let e):
        if let index = ledgers.firstIndex(where: { $0.id == id }) {
          EntryEditor(l: $ledgers[index], e: e)
        }
      case .household: HouseholdEditor(model: $p, people: p.members, opening: p.includeOpening)
      case .receipt(let id): ReceiptEditor(model: $p, notice: $note, target: id)
      case .charge(let c): ChargeForm(model: $p, charge: c, notice: $note)
      case .split(let card):
        SplitForm(model: $p, card: card, split: p.cardSplits[card] ?? p.everyone)
      case .rule(let r): RuleForm(model: $p, rule: r, notice: $note)
      case .budget: BudgetForm(model: $p)
      case .reset:
        VStack(spacing: 18) {
          Text("Reset to December 18?").font(.title2.bold())
          Text("This clears all plans, ledgers, edits and simulated bank events.")
          HStack {
            Button("Cancel") { edit = nil }.keyboardShortcut(.cancelAction)
            Button("Reset demo") {
              finances = Finances()
              ledgers = Ledger.samples()
              eventID = nil
              owner = nil
              secondHome = false
              p = Plan()
              note = ""
              page = .today
              stage = 0
              focusLow = false
              edit = nil
            }.keyboardShortcut(.defaultAction)
          }
        }.padding(28)
      }
    }
  }
  func sync() { note = p.sync() }
  func newRule() {
    edit = .rule(Rule(name: "", amount: 0, start: snapshot.plus(1), frequency: .monthly))
  }
  func line(_ name: String, _ value: String, _ strong: Bool = false) -> some View {
    HStack {
      Text(name)
      Spacer()
      Text(value).monospacedDigit()
    }.fontWeight(strong ? .semibold : .regular)
  }
  func heading(_ name: String, _ action: String, _ work: @escaping () -> Void) -> some View {
    HStack {
      Text(name).font(.title2.bold())
      Spacer()
      Button(action, action: work).buttonStyle(.link)
    }
  }
  var low: Flow { p.daily.min { $0.balance < $1.balance }! }
  @ViewBuilder var today: some View {
    VStack(alignment: .leading, spacing: 12) {
      heading("Friday, December 18", "Edit budget…") { edit = .budget }
      Text("What can I spend after pending charges, shared purchases and upcoming bills?")
        .foregroundStyle(.secondary)
      HStack(spacing: 18) {
        metric(p.weekday.usd, "Per weekday", "\(p.weekdays) weekdays", true)
        Divider()
        metric(
          p.weekend.usd, "Per weekend",
          p.weekends % 2 == 0
            ? "\(p.weekends/2) two-day weekends" : "\(p.weekends) days · rate for two")
        Divider()
        metric(p.average.usd, "Daily average", "\(p.days.count) days left")
      }.padding(.vertical, 6).fixedSize(horizontal: false, vertical: true)
      Text(
        "The daily average is an alternative to the \(100-p.weekendPercent)/\(p.weekendPercent) split. Like Numbers, the plan counts tomorrow through \(p.end.brief)."
      ).font(.callout).foregroundStyle(.secondary)
    }
    Divider()
    HStack(alignment: .top, spacing: 30) {
      VStack(alignment: .leading, spacing: 10) {
        heading("Spending plan", "Details") { page = .plan }
        line("Budget", p.cap.usd)
        line("Your charges", (-p.spent).usd)
        line("Reserved", (-p.planned).usd)
        Divider()
        line(p.remaining < 0 ? "Over budget" : "Available", p.remaining.usd, true).foregroundStyle(
          p.remaining < 0 ? Color.red : Color.primary)
        GeometryReader { geo in
          HStack(spacing: 0) {
            let total = CGFloat(max(p.cap, p.spent + max(0, p.planned)))
            Color.secondary.opacity(0.55).frame(width: geo.size.width * CGFloat(p.spent) / total)
            Color.secondary.opacity(0.20).frame(
              width: geo.size.width * CGFloat(max(0, p.planned)) / total)
            Color.teal
          }.clipShape(Capsule())
        }.frame(height: 8).accessibilityHidden(true)
      }.frame(maxWidth: .infinity)
      VStack(alignment: .leading, spacing: 10) {
        heading("Shared tab", "Review") { page = .shared }
        line("Dec 21", p.due.usd)
        line("Jan 21", (p.january + p.split).usd)
        line("Future", p.future.usd)
        Divider()
        line("Outstanding", p.tab.usd, true)
        Text("New shared charges add \(p.split.usd) to January.").font(.callout).foregroundStyle(
          .secondary)
      }.frame(maxWidth: .infinity)
    }
    Divider()
    VStack(alignment: .leading, spacing: 10) {
      heading("Checking forecast", "View cash flow") {
        focusLow = true
        page = .cash
      }
      warning
      plot.frame(height: 125)
    }
    Divider()
    demo
  }
  func metric(_ amount: String, _ title: String, _ caption: String, _ accent: Bool = false)
    -> some View
  {
    VStack(alignment: .leading, spacing: 4) {
      Text(title).font(.headline)
      Text(amount).font(.system(size: 33, weight: .semibold, design: .rounded)).monospacedDigit()
        .foregroundStyle(accent ? Color.teal : Color.primary).lineLimit(1).minimumScaleFactor(0.55)
      Text(caption).foregroundStyle(.secondary)
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
  var warning: some View {
    HStack(spacing: 7) {
      Image(systemName: low.balance < 0 ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
        .foregroundStyle(low.balance < 0 ? Color.orange : Color.teal)
      Text(
        low.balance < 0
          ? "Checking falls to \(low.balance.usd) on \(low.date.brief). The period ends at \((p.daily.last?.balance ?? 0).usd)."
          : "Lowest closing balance is \(low.balance.usd) on \(low.date.brief)."
      ).fontWeight(.semibold)
    }
  }
  var plot: some View {
    let rows = p.daily
    let floor = low
    return Chart {
      RuleMark(y: .value("Zero", 0)).foregroundStyle(.secondary).lineStyle(
        StrokeStyle(lineWidth: 1, dash: [4, 3]))
      ForEach(rows) { r in
        LineMark(x: .value("Date", r.date), y: .value("Checking", Double(r.balance) / 100))
          .interpolationMethod(.stepEnd).foregroundStyle(Color.teal).lineStyle(
            StrokeStyle(lineWidth: 2))
      }
      PointMark(
        x: .value("Low date", floor.date), y: .value("Low balance", Double(floor.balance) / 100)
      ).foregroundStyle(floor.balance < 0 ? Color.orange : Color.teal).symbolSize(50)
    }.chartXScale(domain: snapshot...p.end).chartYAxis {
      AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { v in
        AxisGridLine()
        AxisValueLabel {
          if let n = v.as(Double.self) {
            Text(n.formatted(.currency(code: "USD").precision(.fractionLength(0))))
          }
        }
      }
    }
  }
  var demo: some View {
    VStack(alignment: .leading, spacing: 10) {
      heading("Try a scenario", "Card activity") { page = .bank }
      Picker("Scenario", selection: $tour) {
        Text("Shared dinner").tag(0)
        Text("Planned groceries").tag(1)
        Text("Cash shortfall").tag(2)
      }.labelsHidden().pickerStyle(.segmented).onChange(of: tour) { _, _ in stage = 0 }
      Text(
        [
          "Apply the Marriott AMEX Business rule to an $80 dinner, then post the tip.",
          "Replace a $200 grocery reserve with a $186.50 charge. Replay the event to check for duplicates.",
          "Move future household payments to their actual due months, then try a savings transfer.",
        ][tour])
      HStack {
        Button(stage == 0 ? "Start scenario" : "Restart scenario") {
          p = Plan(members: p.members, includeOpening: p.includeOpening, cardSplits: p.cardSplits)
          stage = 1
          note = "Scenario reset to the saved totals."
          if tour == 1 { p.phase = 2 }
        }
        if stage > 0 && stage <= 2 {
          Button(
            [
              ["Add hold", "Post with tip"], ["Post groceries", "Replay update"],
              ["Use due dates", "Cover shortfall"],
            ][tour][stage - 1]
          ) {
            if tour == 2 {
              if stage == 1 {
                p.early = false
                note = "Future deposits now arrive in March, April and May."
              } else {
                p.buffer += max(0, -low.balance)
                note = "Added a simulated savings transfer."
              }
            } else {
              sync()
            }
            stage += 1
          }.buttonStyle(.borderedProminent)
        }
        Text(
          stage == 0
            ? "Starting resets spending and cash flow. Card rules, long-term plans and events stay."
            : stage == 3 ? "Scenario complete." : "Step \(stage) of 2"
        ).foregroundStyle(.secondary)
      }
    }
  }
  @ViewBuilder var plans: some View {
    heading("Reserved through \(p.end.brief) · \(p.planned.usd)", "Edit budget…") { edit = .budget }
    Text(
      "Each rule creates the dates still in your plan. Pause a rule to release its remaining amount. Select a name to change the schedule."
    ).foregroundStyle(.secondary)
    let all = p.bookings
    VStack(spacing: 0) {
      ForEach($p.rules) { $r in
        let booked = all.filter { $0.id == r.id }
        HStack {
          Toggle(r.name, isOn: $r.active).labelsHidden().toggleStyle(.checkbox)
          Button(r.name) { edit = .rule(r) }.buttonStyle(.link)
          Spacer()
          Text(r.frequency.rawValue).foregroundStyle(.secondary)
          Text(booked.first?.date.brief ?? "—").frame(width: 65, alignment: .trailing)
          Text("\(booked.count) × \(r.amount.usd)").frame(width: 123, alignment: .trailing)
          Text((booked.count * r.amount).usd).fontWeight(.semibold).frame(
            width: 98, alignment: .trailing)
        }.monospacedDigit().padding(.vertical, 9)
        Divider()
      }
    }
    heading("Remaining budget · \(p.remaining.usd)", "Add expense…") { newRule() }
    Text(
      "Trips are grouped by event. The opening adjustments keep the workbook’s reserve total, including its installment credit."
    ).foregroundStyle(.secondary)
  }
  @ViewBuilder var shared: some View {
    heading("Shared balance · \(p.tab.usd)", "Manage household…") { edit = .household }
    VStack(alignment: .leading, spacing: 9) {
      if p.isSolo { Text("Personal budget. Add a household member to share expenses.") }
      ForEach(p.members.dropFirst()) { person in
        line(person.name, p.balance(for: person.id).usd, true)
      }
      HStack {
        Button("Itemize receipt…", systemImage: "doc.viewfinder") { edit = .receipt(nil) }
        Button("Add shared charge…") {
          if let card = Card.allCases.first(where: { p.cardSplits[$0] != nil }) {
            edit = .charge(p.newCharge(on: card))
          } else {
            var c = p.newCharge()
            c.overrideShare = p.everyone
            edit = .charge(c)
          }
        }.disabled(p.isSolo)
      }
    }
    if !p.isSolo {
      VStack(alignment: .leading, spacing: 12) {
        HStack {
          Text("Auto-split by card").font(.headline)
          Spacer()
          Menu("Add card") {
            ForEach(Card.allCases.filter { p.cardSplits[$0] == nil }) { card in
              Button(card.rawValue) { edit = .split(card) }
            }
          }.fixedSize().disabled(p.cardSplits.count == Card.allCases.count)
        }
        ForEach(Card.allCases) { card in
          if let split = p.cardSplits[card] {
            HStack(spacing: 14) {
              Label(card.rawValue, systemImage: "creditcard")
              Spacer()
              Text(split.title(p.members)).monospacedDigit()
              Button("Edit…") { edit = .split(card) }.accessibilityLabel(
                "Edit split for \(card.rawValue)")
            }
          }
        }
        Text("Rules apply to new charges only. Edit a charge to make an exception.")
          .foregroundStyle(
            .secondary)
      }
      Divider()
      if p.includeOpening {
        line("December 21 · sample opening amount", BudgetSeed.december.usd)
        Toggle("Record December’s payment as received today", isOn: $p.received)
        Divider()
        line("January 21 · sample opening amount", p.january.usd)
      }
      ForEach(p.charges.filter { $0.owed > 0 }) { c in
        HStack {
          VStack(alignment: .leading) {
            Button(c.name) { edit = .charge(c) }.buttonStyle(.link)
            Text(
              "\(c.card.rawValue) · \(!c.items.isEmpty ? "Itemized" : c.autoSplit ? "Auto-split" : "Manual")"
            ).foregroundStyle(
              .secondary)
          }
          Spacer()
          Text(
            p.members.dropFirst().compactMap { m in
              let a = c.allocations[m.id] ?? 0
              return a == 0 ? nil : "\(m.name) \(a.usd)"
            }.joined(separator: " · ")
          ).foregroundStyle(.secondary)
          if c.pending { Text("Pending").foregroundStyle(.secondary) }
          Button("Items") { edit = .receipt(c.id) }
          Text(c.owed.usd).monospacedDigit().frame(minWidth: 80, alignment: .trailing)
        }
      }
      line("January total", (p.january + p.split).usd, true)
      Divider()
      if p.includeOpening {
        line("March, April and May · combined", p.future.usd, true)
        Toggle("Expect the full future balance on February 21", isOn: $p.early)
        Text(
          p.early
            ? "This follows your checking sheet’s early deposit assumption."
            : "The forecast includes three monthly deposits of $1,641.30."
        ).foregroundStyle(.secondary)
      }
    }
    Button("See checking forecast") { page = .cash }
  }
  @ViewBuilder var activity: some View {
    heading("Card balances", "Simulate bank update") { sync() }
    Text(
      "The $5,047.33 opening total comes from Numbers. The amounts by card and incoming transactions are examples. No bank connection."
    ).foregroundStyle(.secondary)
    Grid(alignment: .trailing, horizontalSpacing: 22, verticalSpacing: 14) {
      GridRow {
        Text("Card").gridColumnAlignment(.leading)
        Spacer()
        Text("Posted")
        Text("Pending")
        Text("Including holds")
      }.foregroundStyle(.secondary)
      ForEach(Card.allCases) { card in
        GridRow {
          Text(card.rawValue)
          Spacer()
          Text(p.posted(card).usd)
          Text(card == .capitalOne ? "Unavailable" : p.pending(card).usd)
          Text((p.posted(card) + p.pending(card)).usd).bold()
        }
      }
    }.monospacedDigit()
    Divider()
    line("Your share including pending", p.spent.usd, true)
    line("Other members’ share of new charges", p.split.usd)
    Text(
      [
        "Next update adds an $80 pending dinner on Marriott AMEX Business.",
        "Next update replaces the hold with a $96 final bill.",
        "Next update matches $186.50 to the Dec 20 grocery reserve.",
        "Sample feed complete. Another update checks for duplicates.",
      ][p.phase]
    ).foregroundStyle(.secondary)
    heading("New activity", "Add charge…") { edit = .charge(p.newCharge()) }
    if p.charges.isEmpty { Text("Use Simulate bank update to import a sample charge.") }
    ForEach(p.charges) { c in
      HStack {
        VStack(alignment: .leading) {
          Text(c.name).bold()
          Text(
            "\(c.card.rawValue) · \(c.pending ? "Pending":"Posted")\(c.autoSplit ? " · Auto-split" : "")\(c.match==nil ? "":" · Matched to plan")"
          ).foregroundStyle(.secondary)
        }
        Spacer()
        Text("You \(c.mine.usd)   Others \(c.owed.usd)").foregroundStyle(.secondary)
        Text(c.amount.usd).bold().frame(width: 90, alignment: .trailing)
        Button(c.items.isEmpty ? "Itemize…" : "Items (\(c.items.count))") { edit = .receipt(c.id) }
        Button("Edit") { edit = .charge(c) }
      }
      Divider()
    }
    Button("Check remaining budget · \(p.remaining.usd)") { page = .today }
  }
  @ViewBuilder var cash: some View {
    warning
    plot.frame(height: 160)
    HStack {
      Toggle("Include $1,500 from savings", isOn: $p.transfer)
      Spacer()
      if p.includeOpening { Toggle("Receive future tab in February", isOn: $p.early) }
    }
    HStack {
      Text("Extra savings transfer · \(p.buffer.usd)")
      Spacer()
      if p.buffer > 0 { Button("Undo transfer") { p.buffer = 0 } }
      if low.balance < 0 {
        Button("Model \((-low.balance).usd) transfer") { p.buffer += max(0, -low.balance) }
      }
    }
    Text(
      "Closing balances use the checked workbook entries, with grouped Amex payments assigned to Dec 21. The full budget is divided among January–June payment dates in range. New shared charges add a matching receipt and payment. Transfers are simulations."
    ).font(.callout).foregroundStyle(.secondary)
    let all = p.flows
    let floor = low
    Picker("Show", selection: $focusLow) {
      Text("All entries").tag(false)
      Text("Around the low point").tag(true)
    }.pickerStyle(.segmented).labelsHidden()
    VStack(spacing: 0) {
      HStack {
        Text("Date").frame(width: 70, alignment: .leading)
        Text("Activity")
        Spacer()
        Text("Change").frame(width: 110, alignment: .trailing)
        Text("Balance").frame(width: 120, alignment: .trailing)
      }.foregroundStyle(.secondary).padding(.bottom, 8)
      ForEach(
        all.filter {
          !focusLow || ($0.date >= floor.date.plus(-10) && $0.date <= floor.date.plus(10))
        }
      ) { r in
        Divider()
        HStack {
          Text(r.date.brief).frame(width: 70, alignment: .leading)
          Text(r.name)
          Spacer()
          Text(r.amount.usd).frame(width: 110, alignment: .trailing)
          Text(r.balance.usd).bold().foregroundStyle(r.balance < 0 ? Color.red : Color.primary)
            .frame(width: 120, alignment: .trailing)
        }.monospacedDigit().padding(.vertical, 7)
      }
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
struct ChargeForm: View {
  @Environment(\.dismiss) var dismiss
  @Binding var model: Plan
  @State var charge: Charge
  @Binding var notice: String
  @State var amount = ""
  var body: some View {
    let current = model.charges.firstIndex { $0.id == charge.id }
    let cents = parse(amount) ?? 0
    VStack(alignment: .leading, spacing: 16) {
      Text(current == nil ? "Add a card charge" : "Review charge").font(.title2.bold())
      Form {
        TextField("Merchant", text: $charge.name)
        TextField("Amount ($)", text: $amount, prompt: Text("0.00")).disabled(!charge.items.isEmpty)
        Picker("Card", selection: $charge.card) {
          ForEach(Card.allCases) { card in Text(card.rawValue).tag(card) }
        }.disabled(!charge.items.isEmpty).onChange(of: charge.card) { _, card in
          charge.cardShare = model.cardSplits[card]
          charge.overrideShare = nil
        }
        if charge.card != .capitalOne { Toggle("Pending", isOn: $charge.pending) }
        let rule = model.cardSplits[charge.card]
        if !charge.items.isEmpty {
          Text(
            "This charge has \(charge.items.count) items. Use Items in Card activity to edit the split."
          ).fixedSize(horizontal: false, vertical: true)
          Button("Remove itemization and use one split") { charge.items = [] }
        } else if !model.isSolo {
          if charge.autoSplit { Label("Auto-split", systemImage: "creditcard") }
          if charge.overrideShare != nil || charge.cardShare != rule {
            Button("Use current card default") {
              charge.cardShare = rule
              charge.overrideShare = nil
            }
          }
          SplitChoice(
            members: model.members,
            split: Binding(get: { charge.defaultSplit }, set: { charge.overrideShare = $0 }))
        }
        Picker("Reserve", selection: $charge.match) {
          Text("Unplanned").tag(String?.none)
          if let key = model.charges.first(where: { $0.id == charge.id })?.match {
            Text("Keep original match").tag(Optional(key))
          }
          ForEach(model.bookings.filter { $0.amount > 0 }, id: \.key) { b in
            Text("\(b.name) · \(b.date.brief) · \(b.amount.usd)").tag(Optional(b.key))
          }
        }
      }
      let amounts =
        charge.items.isEmpty
        ? apportion(cents, weights: charge.defaultSplit.weights) : charge.allocations
      Text(
        model.members.compactMap { m in amounts[m.id].map { "\(m.name) \($0.usd)" } }.joined(
          separator: " · ")
      ).font(.headline).lineLimit(3)
      HStack {
        if let i = current, charge.id != model.meal || model.phase > 1 {
          Button("Remove", role: .destructive) {
            model.charges.remove(at: i)
            notice = "Charge removed."
            dismiss()
          }
        }
        Spacer()
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Button("Save") {
          var c = charge
          c.amount = cents
          if c.card == .capitalOne { c.pending = false }
          if let i = current { model.charges[i] = c } else { model.charges.insert(c, at: 0) }
          notice = "\(c.name) · Your share \(c.mine.usd), other shares \(c.owed.usd)."
          dismiss()
        }.keyboardShortcut(.defaultAction).disabled(
          cents <= 0 || charge.name.trimmingCharacters(in: .whitespaces).isEmpty)
      }
    }.padding(26).frame(width: 520).onAppear { amount = raw(charge.amount) }
  }
}
struct RuleForm: View {
  @Environment(\.dismiss) var dismiss
  @Binding var model: Plan
  @State var rule: Rule
  @Binding var notice: String
  @State var amount = ""
  var body: some View {
    let i = model.rules.firstIndex { $0.id == rule.id }
    let cents = parse(amount) ?? 0
    let taken = Set(model.charges.compactMap { $0.match })
    let count = rule.dates(through: model.end).filter {
      !taken.contains(Booking(id: rule.id, date: $0, name: rule.name, amount: cents).key)
    }.count
    VStack(alignment: .leading, spacing: 16) {
      Text(i == nil ? "Plan an expense" : "Edit planned expense").font(.title2.bold())
      Form {
        TextField("Name", text: $rule.name)
        TextField("Amount ($)", text: $amount, prompt: Text("Use a minus for a credit"))
        Picker("Repeat", selection: $rule.frequency) {
          ForEach(Frequency.allCases, id: \.self) { Text($0.rawValue) }
        }
        DatePicker(
          "First date", selection: $rule.start, in: snapshot...horizon, displayedComponents: .date)
        if rule.frequency != .once {
          DatePicker(
            "Last date", selection: $rule.until, in: snapshot...horizon, displayedComponents: .date)
        }
        Toggle("Include in budget", isOn: $rule.active)
      }
      Text("\(count) remaining × \(cents.usd) = \((count*cents).usd)").font(.headline)
      HStack {
        if let i {
          Button("Remove", role: .destructive) {
            model.rules.remove(at: i)
            notice = "Plan removed."
            dismiss()
          }
        }
        Spacer()
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Button("Save") {
          var r = rule
          r.amount = cents
          if r.frequency == .once { r.until = horizon }
          if let i { model.rules[i] = r } else { model.rules.append(r) }
          notice = "\(r.name) · \(count) entries in this budget, totaling \((count*cents).usd)."
          dismiss()
        }.keyboardShortcut(.defaultAction).disabled(
          cents == 0 || rule.name.trimmingCharacters(in: .whitespaces).isEmpty
            || (rule.frequency != .once && rule.start > rule.until))
      }
    }.padding(26).frame(width: 445).onAppear { amount = raw(rule.amount) }.onChange(of: rule.start)
    { _, d in if rule.until < d { rule.until = d } }
  }
}
struct BudgetForm: View {
  @Environment(\.dismiss) var dismiss
  @Binding var model: Plan
  @State var cap = ""
  @State var checking = ""
  @State var end = horizon
  @State var percent = 75
  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      Text("Edit spending plan").font(.title2.bold())
      Form {
        TextField("Total budget ($)", text: $cap)
        TextField("Opening checking ($)", text: $checking)
        DatePicker("Through", selection: $end, in: day(1, 21)...horizon, displayedComponents: .date)
        Stepper("Weekend share · \(percent)%", value: $percent, in: 0...100, step: 5)
      }
      Text(
        "This demo starts December 18, 2026. A shorter window keeps your total budget and spreads payments across fewer 21sts."
      ).foregroundStyle(.secondary)
      HStack {
        Spacer()
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Button("Apply") {
          if let n = parse(cap), let v = parse(checking) {
            model.cap = n
            model.checking = v
            model.end = end
            model.weekendPercent = percent
            dismiss()
          }
        }.keyboardShortcut(.defaultAction).disabled(
          (parse(cap) ?? 0) <= 0 || parse(checking) == nil)
      }
    }.padding(26).frame(width: 440).onAppear {
      cap = raw(model.cap)
      checking = raw(model.checking)
      if model.checking == 0 { checking = "0" }
      end = model.end
      percent = model.weekendPercent
    }
  }
}
