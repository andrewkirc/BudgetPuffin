// SPDX-License-Identifier: MPL-2.0
import Charts
import SwiftUI

extension Workspace {
  var forecast: some View {
    let rows = p.daily
    let first = rows.first { $0.balance < 0 }
    let floor = rows.min { $0.balance < $1.balance }!
    let full = page == .cash
    let selected = activeDay.flatMap { date in rows.last { $0.date <= date } }
    return VStack(alignment: .leading, spacing: 14) {
      if full {
        heading("Checking forecast", "Edit budget") { edit = .budget }
      } else {
        jump("Checking forecast", .cash)
      }
      if let first {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
          Image(systemName: "exclamationmark.triangle.fill")
          Text("Short \((-first.balance).usd) on \(first.date.brief)").font(.headline)
          Spacer(minLength: 0)
        }.foregroundStyle(Color.coral)
      } else if !p.isDemo && floor.balance < p.minimumChecking {
        Label("Below your cushion on \(floor.date.brief)", systemImage: "exclamationmark.circle")
          .font(.headline).foregroundStyle(Color.coral)
      } else {
        Label("Checking covers the plan", systemImage: "checkmark.circle.fill").font(.headline)
          .foregroundStyle(Color.inkAccent)
      }
      if full, let first {
        let charges = p.flows.filter { $0.date == first.date && $0.amount < 0 }.map { $0.name }
          .joined(separator: ", ")
        Text(charges.isEmpty ? "Checking opens below zero." : "First shortfall after \(charges).")
          .foregroundStyle(Color.subtle).font(.callout)
      }
      BalanceChart(rows: rows, low: floor, start: p.today, end: p.forecastEnd, selected: $activeDay)
        .frame(height: full ? (compact ? 174 : 222) : (compact ? 123 : 146))
      HStack(alignment: .firstTextBaseline) {
        if let selected {
          Text("\(selected.date.brief) · \(selected.name)").font(.callout).lineLimit(2)
          Spacer()
          Text(selected.balance.usd).monospacedDigit().fontWeight(.semibold)
          Button("Clear", systemImage: "xmark.circle.fill") { activeDay = nil }.labelStyle(
            .iconOnly
          ).buttonStyle(.plain)
        } else {
          Text("Low \(floor.balance.usd)").foregroundStyle(
            floor.balance < 0 ? Color.coral : Color.primary)
          Spacer()
          Text("End \((rows.last?.balance ?? 0).usd)")
        }
      }.font(.callout).monospacedDigit()
      Divider()
      ViewThatFits(in: .horizontal) {
        HStack {
          Text(p.buffer > 0 ? "Simulated" : "What if?").font(.headline)
          Spacer()
          scenarioButtons(floor).fixedSize()
        }
        VStack(alignment: .leading) { scenarioButtons(floor) }
      }
    }.folio()
  }

  @ViewBuilder func scenarioButtons(_ floor: Flow) -> some View {
    if floor.balance < 0 {
      Button("Try \((-floor.balance).usd) transfer", systemImage: "arrow.left.arrow.right") {
        withAnimation(animation) {
          p.buffer += -floor.balance
          activeDay = nil
        }
      }.buttonStyle(.bordered).help("Model a transfer from savings today")
    }
    if p.buffer > 0 {
      Button("Undo \(p.buffer.usd)") {
        withAnimation(animation) {
          p.buffer = 0
          activeDay = nil
        }
      }
    }
    if p.buffer == 0 && floor.balance >= 0 {
      Button("Adjust cash flow") {
        page = .cash
        cashMode = 1
      }
    }
  }

  @ViewBuilder var cash: some View {
    if twoColumns {
      HStack(alignment: .top, spacing: 20) {
        forecast
        assumptions.frame(width: sideWidth)
      }
    } else {
      forecast
      assumptions
    }
    if !p.overdueCash.isEmpty {
      VStack(alignment: .leading, spacing: 12) {
        Text("Overdue payments").font(.editorial(22))
        Text(
          "Bills stay reserved until cleared or skipped. Late income is excluded until received."
        ).font(.callout)
        ForEach(p.overdueCash, id: \.key) { row in
          if let schedule = p.schedules.first(where: { $0.id == row.id }) {
            HStack {
              line(row.date.brief + " · " + row.name, row.amount.usd)
              Menu("Resolve") {
                Button("Mark cleared") {
                  change("\(row.name) cleared.") { p.clearCash(schedule, date: row.date) }
                }
                Button("Skip") {
                  change("\(row.name) skipped.") { p.skipped.insert(schedule.key(row.date)) }
                }
              }
            }
          }
        }
      }.folio()
    }
    Picker("View", selection: $cashMode) {
      Text("Balances").tag(0)
      Text("Schedules").tag(1)
      Text("Monthly").tag(2)
    }.labelsHidden().pickerStyle(.segmented)
    switch cashMode {
    case 1: schedules
    case 2: monthly
    default: running
    }
  }

  var assumptions: some View {
    VStack(alignment: .leading, spacing: 16) {
      heading("What if?", "Add bill") { newSchedule() }
      if p.isDemo {
        Toggle("Include \(BudgetSeed.savingsTransfer.usd) from savings", isOn: $p.transfer)
      } else {
        Button("Card payments", systemImage: "creditcard") { edit = .cardPayments }
        line("Checking cushion", p.minimumChecking.usd)
        if let amount = p.feed.checkingAvailable {
          Toggle("Use available balance · \(amount.usd)", isOn: $p.useAvailable)
        }
        line("Checking", p.currentChecking.usd)
        line("Forecast through", p.forecastEnd.brief)
      }
      if p.includeOpening {
        Toggle("Collect future shares in February", isOn: $p.early)
      }
      Divider()
      line("Extra transfer", p.buffer.usd, true)
      Stepper("Adjust by $100", value: $p.buffer, in: 0...max(10_000_000, p.buffer), step: 10000)
      Text(
        p.isDemo
          ? "Transfers are simulations. The full budget or committed spending, whichever is higher, is divided across the 21sts from January. Shared card spending is due in January."
          : "A simulated transfer only changes this forecast. Edit your income, bills or checking cushion to change your spending estimate. Card balances and holds are due on the selected payment day."
      ).font(.callout).foregroundStyle(Color.subtle)
    }.toggleStyle(.row).folio()
  }

  var running: some View {
    let floor = low.date
    let entries = p.flows.filter {
      !focusLow || abs(cal.dateComponents([.day], from: floor, to: $0.date).day!) <= 10
    }
    return VStack(alignment: .leading, spacing: 10) {
      heading("Running balance", focusLow ? "Show all" : "Around low") { focusLow.toggle() }
      Text(
        p.isDemo
          ? "Select a scheduled entry to edit, clear or skip it. Cleared entries still count once."
          : "Clearing applies an entry to manual checking today. Linked checking uses the bank balance. Undo in Schedules."
      )
      .foregroundStyle(Color.subtle).font(.callout)
      LazyVStack(spacing: 0) {
        ForEach(entries) { row in
          Divider()
          HStack(spacing: 10) {
            if !compact {
              Text(row.date.brief).frame(width: 65, alignment: .leading).foregroundStyle(
                Color.subtle)
            }
            VStack(alignment: .leading, spacing: 4) {
              Text(row.name).fontWeight(.medium)
              if compact { Text(row.date.brief).font(.caption).foregroundStyle(Color.subtle) }
            }
            Spacer(minLength: 0)
            if row.cleared {
              Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.inkAccent)
                .accessibilityLabel("Cleared")
            }
            if compact {
              VStack(alignment: .trailing, spacing: 4) {
                balance(row)
                Text(row.amount.usd).font(.caption).foregroundStyle(Color.subtle)
              }
            } else {
              Text(row.amount.usd).frame(minWidth: 110, alignment: .trailing).foregroundStyle(
                Color.subtle)
              balance(row).frame(minWidth: 122, alignment: .trailing)
            }
            if let schedule = p.schedules.first(where: { $0.id == row.schedule }) {
              let key = schedule.key(row.date)
              Menu {
                Button("Edit schedule") { edit = .schedule(schedule) }
                Button(row.cleared ? "Mark expected" : "Mark cleared") {
                  change("\(row.name) \(row.cleared ? "is expected again" : "cleared").") {
                    if row.cleared { p.undoCash(key) } else { p.clearCash(schedule, date: row.date) }
                  }
                }
                Button("Skip this payment") {
                  change("\(row.name) skipped on \(row.date.brief).") {
                    p.skipped.insert(key)
                    p.cleared.remove(key)
                  }
                }
              } label: {
                Image(systemName: "ellipsis.circle").frame(minWidth: 28, minHeight: 36)
              }.menuIndicator(.hidden).fixedSize().accessibilityLabel("Options for \(row.name)")
            } else {
              Color.clear.frame(width: 28, height: 1)
            }
          }.padding(.vertical, 8).monospacedDigit()
            .background(row.balance < 0 ? Color.coral.opacity(0.08) : Color.clear)
        }
      }
    }.folio()
  }
  func balance(_ r: Flow) -> some View {
    Text(r.balance.usd).fontWeight(.semibold).foregroundStyle(
      r.balance < 0 ? Color.coral : Color.primary
    )
    .accessibilityLabel("Balance \(r.balance.usd)")
  }
  var schedules: some View {
    VStack(alignment: .leading, spacing: 12) {
      heading("Income & bills", "Add schedule") { newSchedule() }
      if !p.skipped.isEmpty { Button("Restore all skipped payments") { p.skipped.removeAll() } }
      if !p.cashHistory.isEmpty {
        DisclosureGroup("Cleared payments") {
          ForEach(p.cashHistory.reversed()) { entry in
            HStack {
              line(entry.date.brief + " · " + entry.name, entry.amount.usd)
              Button("Undo") { p.undoCash(entry.id) }
            }
          }
        }
      }
      ForEach($p.schedules) { $schedule in
        Divider()
        HStack {
          Toggle(schedule.rule.name, isOn: $schedule.rule.active).labelsHidden().toggleStyle(
            .switch)
          Button {
            edit = .schedule(schedule)
          } label: {
            VStack(alignment: .leading, spacing: 4) {
              line(schedule.rule.name, schedule.rule.amount.usd, true)
              Text(
                "\(schedule.rule.frequency.rawValue) · From \(schedule.rule.start.brief)\(schedule.exceptions.isEmpty ? "" : " · Skips April")"
              )
              .font(.callout).foregroundStyle(Color.subtle)
            }.contentShape(Rectangle())
          }.buttonStyle(.plain)
          Image(systemName: "chevron.right").foregroundStyle(Color.subtle)
        }
      }
    }.folio()
  }
  var monthly: some View {
    let rows = p.flows.filter { $0.name != "Opening checking" }
    let months = Dictionary(grouping: rows) { cal.dateInterval(of: .month, for: $0.date)!.start }
    return VStack(alignment: .leading, spacing: 16) {
      Text("Monthly cash flow").font(.editorial(25))
      Text(
        "Compare saving 30% of scheduled income with using 70% for expenses. Checking totals include transfers and household settlements."
      ).foregroundStyle(Color.subtle)
      ForEach(months.keys.sorted(), id: \.self) { date in
        let group = months[date]!
        let income = group.filter { $0.schedule != nil && $0.amount > 0 }.reduce(0) {
          $0 + $1.amount
        }
        let costs = group.filter { $0.amount < 0 }.reduce(0) { $0 - $1.amount }
        let net = group.reduce(0) { $0 + $1.amount }
        Divider()
        line(date.formatted(.dateTime.month(.wide).year()), net.usd, true)
        line("Scheduled inflow", income.usd)
        line("All outflows", costs.usd)
        line("30% to save", share(income, 30).usd)
        line("70% to spend", (income - share(income, 30)).usd)
      }
    }.folio()
  }
}

struct BalanceChart: View {
  let rows: [Flow]
  let low: Flow
  let start: Date
  let end: Date
  private var points: [Flow] {
    guard var last = rows.last, last.date < end else { return rows }
    last.id = -1
    last.date = end
    return rows + [last]
  }
  @Binding var selected: Date?
  @Environment(\.compactCanvas) private var compact
  var body: some View {
    let active = selected.flatMap { date in rows.last { $0.date <= date } } ?? low
    let color = active.balance < 0 ? Color.coral : Color.inkAccent
    let top = max(100, rows.map(\.balance).max() ?? 0)
    let lower = Double(min(0, low.balance)) / 100 - Double(top) / 1100
    let upper = Double(top) / 90
    let gradient = LinearGradient(
      colors: [Color.inkAccent.opacity(0.32), Color.inkAccent.opacity(0.05)], startPoint: .top,
      endPoint: .bottom)
    Chart {
      ForEach(points) { r in
        AreaMark(
          x: .value("Day", r.date), yStart: .value("Zero", 0),
          yEnd: .value("Balance", Double(r.balance) / 100)
        )
        .interpolationMethod(.stepEnd).foregroundStyle(gradient)
        LineMark(x: .value("Day", r.date), y: .value("Balance", Double(r.balance) / 100))
          .interpolationMethod(.stepEnd).lineStyle(StrokeStyle(lineWidth: 2.2, lineJoin: .round))
          .foregroundStyle(Color.inkAccent)
      }
      RuleMark(y: .value("Zero", 0)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
        .foregroundStyle(Color.coral.opacity(0.85))
      RuleMark(x: .value("Point", active.date)).lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
        .foregroundStyle(color)
      PointMark(x: .value("Point", active.date), y: .value("Balance", Double(active.balance) / 100))
        .symbolSize(100).foregroundStyle(Color.panel)
      PointMark(x: .value("Point", active.date), y: .value("Balance", Double(active.balance) / 100))
        .symbolSize(54).foregroundStyle(color)
    }
    .chartXScale(domain: start...max(start.plus(1), end))
    .chartYScale(domain: lower...upper)
    .chartXAxis {
      if end < start.plus(60) {
        AxisMarks(values: .automatic(desiredCount: 4)) {
          AxisValueLabel(format: .dateTime.month(.abbreviated).day()).foregroundStyle(Color.subtle)
        }
      } else {
        AxisMarks(
          values: .stride(
            by: .month,
            count: max(
              1, (cal.dateComponents([.month], from: start, to: end).month ?? 0) / (compact ? 3 : 6)
            ))
        ) {
          AxisValueLabel(format: .dateTime.month(.abbreviated)).foregroundStyle(Color.subtle)
        }
      }
    }
    .chartYAxis {
      AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
        AxisValueLabel {
          if let v = value.as(Double.self) {
            Text(
              v.formatted(
                .currency(code: "USD").notation(.compactName).precision(.fractionLength(0...1)))
            ).foregroundStyle(Color.subtle)
          }
        }
      }
    }.chartXSelection(value: $selected)
    #if os(macOS)
      .chartOverlay { proxy in
        GeometryReader { geo in
          Color.clear.contentShape(Rectangle()).onContinuousHover { phase in
            guard case .active(let point) = phase, let frame = proxy.plotFrame,
              geo[frame].contains(point)
            else {
              selected = nil
              return
            }
            selected = proxy.value(atX: point.x - geo[frame].minX, as: Date.self)
          }
        }
      }
    #endif
  }
}
