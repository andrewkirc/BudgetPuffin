// SPDX-License-Identifier: MPL-2.0
import SwiftUI

extension Workspace {
  var register: Register { registers.register(for: p) }

  var ledger: some View {
    LedgerPage(
      register: register, plan: $p, mode: $cashMode, showLow: $focusLow, page: $page,
      edit: $edit, animation: animation, gutter: gutter, phone: phone, change: change,
      openCharge: openCharge, openPayment: openPayment, openPerson: openPerson,
      pull: PullToRefresh(connection: connection, on: canPull, refresh: sync),
      scroller: scrollerWidth
    ) {
      topBar(.cash)
    } schedules: {
      schedules
    }
  }

  // The short version on Today, from the same forecast.
  var forecast: some View {
    ForecastCard(register: register, buffer: $p.buffer, animation: animation) {
      jump("Checking forecast", .cash)
    }
  }
}

// The main account: what happened, where it stands and what comes next.
struct LedgerPage<Bar: View, Schedules: View>: View {
  let register: Register
  @Binding var plan: Plan
  @Binding var mode: Int
  @Binding var showLow: Bool
  @Binding var page: Page?
  @Binding var edit: Editor?
  let animation: Animation?
  let gutter: CGFloat
  let phone: Bool
  let change: (String, () -> Void) -> Void
  let openCharge: (UUID) -> Void
  let openPayment: (UUID) -> Void
  let openPerson: (Int) -> Void
  let pull: PullToRefresh
  let scroller: CGFloat
  @ViewBuilder let bar: () -> Bar
  @ViewBuilder let schedules: () -> Schedules

  private enum Sheet: Identifiable {
    case spending, whatIf, date
    var id: Self { self }
    // Leaves the forecast behind it in view.
    var heights: Set<PresentationDetent> { self == .whatIf ? [.medium, .large] : [.large] }
  }
  // A row to scroll to, once the list holds it.
  private struct Goal: Equatable {
    let row: String
    let id = UUID()
  }
  @State private var sheet: Sheet?
  @State private var pick = DayPick()
  @State private var filter = Register.Filter.all
  @State private var search = ""
  @FocusState private var searching: Bool
  @State private var earlier = false
  @State private var expanded = Set<String>()
  @State private var marked: String?
  @State private var goal: Goal?
  @Environment(\.compactCanvas) private var compact
  @Environment(\.narrowCanvas) private var narrow
  @Environment(\.dynamicTypeSize) private var type

  // A phone has no room to keep the figures in view. Very large text needs the whole screen.
  private var pins: Bool { !type.isAccessibilitySize && !phone }

  // Room to keep the search at the top while a short list of results sits above the keyboard.
  private var room: CGFloat {
    #if os(iOS)
      if searching { return 450 }
    #endif
    return 0
  }

  private var isEmpty: Bool {
    !plan.isDemo && plan.schedules.isEmpty && plan.rules.isEmpty && register.past.isEmpty
      && register.ahead.isEmpty && register.current == 0
  }

  // The empty page explains itself. Three zeros above it wouldn't help.
  private var showsFigures: Bool { mode != 0 || !isEmpty }

  var body: some View {
    ScrollViewReader { proxy in
      // The chart keeps its side of the fold while the days scroll on the other.
      FoldStack(gutter: gutter, view: mode, long: mode == 0, holds: lists) {
        VStack(alignment: .leading, spacing: compact ? 16 : 20) {
          if type.isAccessibilitySize { bar().part(.first) }
          if !pins && showsFigures { pinned.part(.first) }
          // Under a chart, the choice of view goes with the list it changes.
          views.part(.first, below: true)
          if mode != 0 && !isEmpty { outlook.part(.first).whenApart(true) }
          switch mode {
          case 1:
            VStack(alignment: .leading, spacing: compact ? 16 : 20) { schedules() }.part(.rest)
          case 2:
            lookAhead.whenApart(false)
            RegisterMonths(register: register).part(.rest)
          default:
            if isEmpty {
              start.part(.first)
            } else {
              outlook.part(.first)
              list.padding(.bottom, room).part(.rest)
            }
          }
        }
      }.environment(\.scroller, proxy).environment(\.pageJump, goal?.id).modifier(pull)
        .safeAreaInset(edge: .top, spacing: 0) {
          if !type.isAccessibilitySize {
            VStack(alignment: .leading, spacing: phone ? 8 : 12) {
              bar()
              if pins && showsFigures { pinned }
            }.padding(.horizontal, gutter).padding(.top, phone ? 4 : 18).padding(.bottom, 10)
              .padding(.trailing, scroller).background(Color.paper.ignoresSafeArea(edges: .top))
          }
        }
        .background(Color.paper.ignoresSafeArea())
        .sheet(item: $sheet) { item in
          Group {
            switch item {
            case .spending: SpendingSheet(plan: plan, register: register, change: change) {
              plan.laterSpending = $0
            }
            case .whatIf: WhatIfSheet(plan: $plan, register: register)
            case .date:
              DateSheet(register: register, start: pick.kept ?? register.today, show: show)
            }
          }.tint(Color.inkAccent).foldSheet(item.heights)
        }
        .onChange(of: goal) { _, goal in
          // Jump, then point the row out. Rows on the way there may not exist yet, so an
          // animation could stop short.
          if let goal { proxy.scrollTo(goal.row, anchor: .center) }
        }
    }.onChange(of: showLow, initial: true) { _, show in
      if show { pick.kept = register.low.date }
      showLow = false
    }
  }

  @ViewBuilder private var views: some View {
    if type.isAccessibilitySize {
      // A segmented control doesn't grow with the text.
      ChoiceRow(
        choices: [(0, "Day by day", "Day by day"), (2, "Monthly", "Monthly"), (1, "Schedules", "Schedules")],
        selection: $mode)
    } else {
      Picker("View", selection: $mode) {
        Text("Day by day").tag(0)
        Text("Monthly").tag(2)
        Text("Schedules").tag(1)
      }.labelsHidden().pickerStyle(.segmented).controlSize(.large)
        .frame(maxWidth: compact ? .infinity : 420, alignment: .leading)
    }
  }

  // MARK: The figures that stay in view

  private var pinned: some View {
    VStack(alignment: .leading, spacing: 8) {
      let layout =
        type.isAccessibilitySize
        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
        : AnyLayout(HStackLayout(alignment: .top, spacing: compact ? 10 : 28))
      layout {
        figure(
          "In checking now", register.current, plan.checkingStale.map { "As of \($0.brief)" })
        figure(
          "Lowest ahead", register.low.balance,
          register.name(register.low.date) + (register.low.cause.map { ", after \($0)" } ?? ""))
        figure("On \(register.name(register.end))", register.ending, nil)
      }
      if plan.buffer > 0 {
        HStack(spacing: 10) {
          Image(systemName: "wand.and.stars").accessibilityHidden(true)
          Text("What-if: \(plan.buffer.usd) added from savings today")
            .fixedSize(horizontal: false, vertical: true)
          Spacer(minLength: 0)
          Button("Undo") { withAnimation(animation) { plan.buffer = 0 } }
            .buttonStyle(.plain).fontWeight(.bold).underline()
            .frame(minWidth: 44, minHeight: phone ? 44 : 28).contentShape(Rectangle())
            .accessibilityLabel("Undo what-if")
        }.font(.callout).foregroundStyle(Color.paper).padding(.horizontal, 12)
          .padding(.vertical, phone ? 0 : 5)
          .background(Color.sea, in: RoundedRectangle(cornerRadius: 11))
      }
    }
  }

  private func figure(_ name: String, _ cents: Int, _ note: String?) -> some View {
    VStack(alignment: .leading, spacing: 1) {
      Text(name).font(.caption).foregroundStyle(Color.subtle)
      Text(cents.usd).font(compact ? .headline : .title3.weight(.semibold)).monospacedDigit()
        .foregroundStyle(cents < 0 ? Color.coral : Color.primary)
      if let note {
        Text(note).font(.caption).foregroundStyle(Color.subtle)
          .lineLimit(type.isAccessibilitySize ? 3 : compact ? 2 : 1)
      }
    }.lineLimit(1).minimumScaleFactor(0.7)
      .frame(maxWidth: compact ? .infinity : 250, alignment: .leading)
      .accessibilityElement(children: .combine)
  }

  // MARK: Forecast

  @ViewBuilder private var lookAhead: some View {
    if !plan.isDemo {
      ChoiceRow(
        choices: Plan.lookAheads.map {
          (
            $0, $0 < 12 ? "\($0)M" : "\($0 / 12)Y",
            "Look ahead " + ($0 < 12 ? plural($0, "month") : plural($0 / 12, "year"))
          )
        }, selection: $plan.lookAhead, fills: compact
      ).frame(maxWidth: compact ? .infinity : nil)
    }
  }

  private var outlook: some View {
    VStack(alignment: .leading, spacing: 14) {
      if compact {
        lookAhead
        // The lowest day and its cause are already in view above.
        ForecastStatus(register: register, short: true)
      } else {
        HStack(alignment: .top, spacing: 20) {
          ForecastStatus(register: register)
          Spacer(minLength: 0)
          lookAhead.fixedSize()
        }
      }
      RegisterChart(register: register, height: compact ? 190 : 230, pick: pick)
      DayReadout(register: register, pick: pick, phone: phone, show: show)
      CoverButtons(register: register) { amount in
        withAnimation(animation) { plan.buffer += amount }
      }
      assumptions
    }.folio()
  }

  // What the forecast rests on, each a tap away from a change.
  private var assumptions: some View {
    VStack(alignment: .leading, spacing: 8) {
      if !plan.isDemo, register.laterFrom != nil, register.monthly == 0 {
        Text("This leaves out everyday spending such as groceries and gas after \(plan.end.brief).")
          .font(.callout).foregroundStyle(Color.subtle)
          .fixedSize(horizontal: false, vertical: true)
      }
      adjustments
      if let available = plan.feed.checkingAvailable, !plan.isDemo {
        Toggle(
          "Start from your bank’s available balance, \(available.usd)", isOn: $plan.useAvailable
        ).toggleStyle(.row).font(.callout)
      }
    }
  }

  private var adjustments: some View {
    ToolRow {
      if !plan.isDemo {
        Button(
          register.monthly == 0
            ? "Add spending" : "Everyday \(register.monthly.wholeUSD)",
          systemImage: "cart"
        ) { sheet = .spending }
          .accessibilityLabel(
            register.monthly == 0
              ? "Add everyday spending" : "Everyday spending, \(register.monthly.wholeUSD) a month")
        Button("Keep \(register.keep.wholeUSD)", systemImage: "umbrella") { edit = .budget }
          .accessibilityLabel("Always keep \(register.keep.wholeUSD) in checking")
      }
      Button("What if?", systemImage: "wand.and.stars") { sheet = .whatIf }
      Button("Go to date", systemImage: "calendar") { sheet = .date }
      if plan.isDemo {
        Button("Edit budget", systemImage: "slider.horizontal.3") { edit = .budget }
      } else {
        Button("Card payments", systemImage: "creditcard") { edit = .cardPayments() }
      }
    }.buttonStyle(.secondary).buttonBorderShape(.capsule).tint(Color.inkAccent)
  }

  private var start: some View {
    PuffinEmptyState(
      title: "See your balance before it happens",
      message:
        "Add what’s in checking, then your next paycheck and bills. Your ledger fills in day by day."
    ) {
      ButtonRow {
        Button("Add checking balance") { edit = .budget }.buttonStyle(.primary)
        Button("Add income or a bill") {
          edit = .schedule(
            CashSchedule(
              rule: Rule(
                name: "", amount: 0, start: plan.today.plus(1), frequency: .monthly,
                until: plan.limit)))
        }.buttonStyle(.secondary)
      }
    }
  }

  // MARK: The register

  private var months: [Register.Month] {
    register.months(filter, search: search, earlier: earlier)
  }

  private func lists(_ row: String) -> Bool {
    months.contains { $0.rows.contains { $0.id == row } }
  }

  private var list: some View {
    let months = months
    let filtered = filter != .all || !search.trimmingCharacters(in: .whitespaces).isEmpty
    return VStack(alignment: .leading, spacing: 10) {
      let layout =
        compact
        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
        : AnyLayout(HStackLayout(spacing: 16))
      layout {
        searchField
        ChoiceRow(
          choices: Register.Filter.allCases.map { ($0, $0.rawValue, "Show \($0.rawValue.lowercased())") },
          selection: $filter, fills: compact
        ).layoutPriority(1)
      }
      if filtered {
        let found = months.flatMap(\.entries)
        Text(
          found.isEmpty
            ? "Nothing matches between \(register.name(register.start)) and \(register.name(register.end))."
            : "\(plural(found.count, "entry", "entries")) · \(found.filter(\.counts).reduce(0) { $0 + $1.amount }.signedUSD) in total".tied
        ).font(.callout.weight(.medium)).monospacedDigit().foregroundStyle(Color.subtle)
      } else if type.stacksRows(compact, narrow: narrow) {
        // Stacked rows have no columns to name.
        Text("Each entry shows its amount, then your balance after it.")
          .font(.caption).foregroundStyle(Color.subtle)
      } else {
        HStack(spacing: 0) {
          if register.ahead.contains(where: \.isEveryday) {
            Text("Balances also count everyday spending, shown at the end of its week or month.")
              .fixedSize(horizontal: false, vertical: true)
          }
          Spacer(minLength: 12)
          if compact {
            Text("Amount\nBalance").multilineTextAlignment(.trailing)
          } else {
            Text("Amount").frame(
              width: RegisterRow.amountWidth(false), alignment: .trailing)
            Text("Balance").frame(
              width: RegisterRow.amountWidth(false) + 12, alignment: .trailing)
          }
          Color.clear.frame(width: RegisterRow.menuWidth, height: 1)
        }.font(.caption).foregroundStyle(Color.subtle).accessibilityHidden(true)
      }
      RegisterList(
        register: register, months: months, filtered: filtered, earlier: earlier, marked: marked,
        linked: plan.feed.checkingLinked, stale: plan.checkingStale, expanded: $expanded,
        showEarlier: {
          // Stay where you are. The older rows appear above.
          earlier = true
          goal = months.first?.rows.first.map { Goal(row: $0.id) }
        }, act: act)
    }.folio()
  }

  private var searchField: some View {
    HStack(spacing: 8) {
      Image(systemName: "magnifyingglass").foregroundStyle(Color.subtle).accessibilityHidden(true)
      TextField("Name, amount or date", text: $search)
        .accessibilityLabel("Search by name, amount or date").textFieldStyle(.plain)
        .autocorrectionDisabled().keepsTyping($searching)
      if !search.isEmpty {
        Button("Clear search", systemImage: "xmark.circle.fill") { search = "" }
          .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(Color.subtle)
          .frame(minWidth: phone ? 44 : 24, minHeight: phone ? 44 : 24).contentShape(Rectangle())
          .help("Clear search")
      }
    }.padding(.horizontal, 12).frame(minHeight: phone ? 44 : 34)
      .background(Color.rail, in: RoundedRectangle(cornerRadius: 11))
      .staysInView(whileTyping: searching, anchor: .top)
  }

  private func show(_ date: Date) {
    filter = .all
    search = ""
    pick.kept = min(register.end, max(register.start, date))
    // Days before the recent few are behind "Show earlier".
    if date < register.today { earlier = true }
    let months = register.months(earlier: earlier || date < register.today)
    guard let row = register.row(for: date, in: months) else { return }
    marked = row
    goal = Goal(row: row)
    Task { @MainActor in
      try? await Task.sleep(for: .seconds(2.5))
      withAnimation(animation) { if marked == row { marked = nil } }
    }
  }

  // MARK: Actions

  private func act(_ action: RegisterRow.Action, _ entry: LedgerEntry) {
    switch (action, entry.source) {
    case (.open, let source): open(source, card: entry.card)
    case (.expand, _):
      withAnimation(animation) {
        if expanded.remove(entry.id) == nil { expanded.insert(entry.id) }
      }
    case (.clear, .schedule(let id, let date)):
      guard let schedule = schedule(id) else { return }
      let done =
        plan.feed.checkingLinked
        ? "is already in your bank balance" : entry.amount > 0 ? "received" : "cleared"
      change("\(entry.name) \(done).") {
        plan.clearCash(schedule, date: date)
      }
    case (.skip, .schedule(let id, let date)):
      guard let schedule = schedule(id) else { return }
      change("\(entry.name) skipped on \(entry.date.brief).") {
        plan.skipCash(schedule, date: date)
      }
    case (.restore, .schedule(let id, let date)):
      change("\(entry.name) restored on \(entry.date.brief).") {
        plan.skipped.remove(CashSchedule.key(scheduleID: id, date: date))
      }
    case (.undoClear, .schedule(let id, let date)):
      change("\(entry.name) is expected again.") {
        plan.undoCash(CashSchedule.key(scheduleID: id, date: date))
      }
    case (.undoClear, .cleared(let key)):
      change("\(entry.name) is expected again.") { plan.undoCash(key) }
    case (.elsewhere, .paying(let id)):
      change("This payment no longer counts against checking.") { plan.paidElsewhere(id) }
    case (.undoClear, .transfer): withAnimation(animation) { plan.buffer = 0 }
    case (.record, .planned(_, let key)):
      edit = .charge(plan.newCharge(on: plan.usualSource, name: entry.name, amount: -entry.amount, match: key))
    default: break
    }
  }

  private func schedule(_ id: UUID) -> CashSchedule? { plan.schedules.first { $0.id == id } }

  // The one place that decides what a scheduled payment opens.
  private func openScheduled(_ id: UUID, on date: Date) {
    if schedule(id) != nil { edit = .occurrence(id, date) }
  }

  private func open(_ source: LedgerEntry.Source, card: Card?) {
    switch source {
    case .schedule(let id, let date): openScheduled(id, on: date)
    case .cleared(let key):
      if let payment = CashSchedule.payment(for: key) {
        openScheduled(payment.schedule, on: payment.original)
      }
    case .charge(let id): openCharge(id)
    case .planned(let id, _):
      if let rule = plan.rules.first(where: { $0.id == id }) { edit = .rule(rule) }
    case .cards: edit = plan.isDemo ? .budget : .cardPayments(card)
    case .paying(let id): edit = .paying(id)
    case .rate: sheet = .spending
    case .allowance: edit = .budget
    case .person(let member): openPerson(member)
    case .payback(let id): openPayment(id)
    case .bank(let id): edit = .bankEntry(id)
    case .transfer: sheet = .whatIf
    case .none: break
    }
  }
}

// The day you chose takes the legend's place. One height keeps the page still.
private struct DayReadout: View {
  let register: Register
  let pick: DayPick
  let phone: Bool
  let show: (Date) -> Void
  @Environment(\.compactCanvas) private var compact

  var body: some View {
    HStack(spacing: 10) {
      if let day = pick.kept, let balance = register.balance(on: day) {
        caption(day, balance)
        Spacer(minLength: 0)
        Button("Show in list", systemImage: "arrow.down.to.line") { show(day) }
          .labelStyle(AdaptiveLabels(iconOnly: compact)).buttonStyle(.secondary).help("Show in list")
        Button("Clear", systemImage: "xmark.circle.fill") { pick.kept = nil }
          .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(Color.subtle)
          .frame(minWidth: phone ? 44 : 28, minHeight: phone ? 44 : 28).contentShape(Rectangle())
          .help("Clear")
      } else if let day = pick.preview, let balance = register.balance(on: day) {
        caption(day, balance)
        Spacer(minLength: 0)
        Text("Click to keep this day").font(.callout).foregroundStyle(Color.subtle)
      } else {
        RegisterLegend(register: register)
        Spacer(minLength: 0)
      }
    }.frame(minHeight: 44)
  }

  private func caption(_ day: Date, _ balance: Int) -> some View {
    let names = register.entries(on: day).map(\.name)
    return VStack(alignment: .leading, spacing: 2) {
      Text("\(register.name(day)) · \(balance.usd)".tied).fontWeight(.semibold).monospacedDigit()
        .foregroundStyle(balance < 0 ? Color.coral : Color.primary)
      Text(names.isEmpty ? "No bills or income that day" : names.joined(separator: ", "))
        .font(.callout).foregroundStyle(Color.subtle).lineLimit(1)
    }
  }
}

// Answer the question first: does checking cover what's coming?
struct ForecastStatus: View {
  let register: Register
  var short = false
  @Environment(\.paneHeight) private var pane

  // Half a screen needs the room for its chart, and the figures above already say the rest.
  private var brief: Bool { short || pane != nil }

  private var lowest: String {
    let low = register.low
    return "Lowest is \(low.balance.usd) on \(register.name(low.date))"
      + (brief ? "." : low.cause.map { ", after \($0)." } ?? ".")
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      if let first = register.short ?? register.dip {
        let below = register.short == nil
        Label {
          Text(
            below
              ? "Below the \(register.keep.usd) you keep on \(register.name(first.date))"
              : "Short \((-first.balance).usd) on \(register.name(first.date))")
        } icon: {
          Image(systemName: below ? "exclamationmark.circle" : "exclamationmark.triangle.fill")
        }.font(.headline).foregroundStyle(Color.coral)
        // The first bad day and the worst one are often different.
        if register.low.date != first.date {
          if !brief, let cause = first.cause { Text("It starts after \(cause).") }
          Text(lowest)
        } else if !brief {
          Text(
            (first.cause.map { "After \($0). " } ?? "")
              + "That’s the lowest point through \(register.name(register.end)).")
        }
      } else {
        Label(
          "Checking is covered through \(register.name(register.end))",
          systemImage: "checkmark.circle.fill"
        ).font(.headline).foregroundStyle(Color.inkAccent)
        if !brief { Text(lowest) }
      }
    }.font(.callout).foregroundStyle(Color.subtle).monospacedDigit()
      .fixedSize(horizontal: false, vertical: true)
  }
}

// Try the smallest step first, or the whole gap at once. Nothing moves.
struct CoverButtons: View {
  let register: Register
  let cover: (Int) -> Void

  var body: some View {
    if register.coverAll > 0 {
      VStack(alignment: .leading, spacing: 8) {
        // Say what they're for, since the headline shows a different amount.
        Text("See it with money from savings. Nothing really moves.")
          .font(.callout).foregroundStyle(Color.subtle)
          .fixedSize(horizontal: false, vertical: true)
        ToolRow { buttons }.buttonStyle(.secondary).tint(Color.inkAccent).monospacedDigit()
      }
    }
  }

  @ViewBuilder private var buttons: some View {
    if let first = register.coverFirst {
      Button(
        "Try \(first.amount.usd) through \(first.month.formatted(.dateTime.month(.abbreviated)))",
        systemImage: "wand.and.stars"
      ) { cover(first.amount) }
    }
    Button("Try \(register.coverAll.usd), all of it", systemImage: "wand.and.stars") {
      cover(register.coverAll)
    }
  }
}

struct ForecastCard<Title: View>: View {
  let register: Register
  @Binding var buffer: Int
  let animation: Animation?
  @ViewBuilder let title: () -> Title
  @State private var pick = DayPick()
  @Environment(\.compactCanvas) private var compact

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      title()
      ForecastStatus(register: register, short: true)
      RegisterChart(register: register, height: compact ? 140 : 156, pick: pick)
      RegisterLegend(register: register)
      HStack {
        Text("Low \(register.low.balance.usd)")
          .foregroundStyle(register.low.balance < 0 ? Color.coral : Color.primary)
        Spacer()
        Text("\(register.name(register.end)) \(register.ending.usd)")
      }.font(.callout).monospacedDigit()
      if buffer > 0 || register.coverAll > 0 { Divider() }
      if buffer > 0 {
        HStack {
          Label("What-if: \(buffer.usd) from savings", systemImage: "wand.and.stars")
            .foregroundStyle(Color.sea)
          Spacer()
          Button("Undo") { withAnimation(animation) { buffer = 0 } }.buttonStyle(.secondary)
            .accessibilityLabel("Undo what-if")
        }.font(.callout.weight(.medium))
      }
      CoverButtons(register: register) { amount in
        withAnimation(animation) { buffer += amount }
      }
    }.folio()
  }
}
