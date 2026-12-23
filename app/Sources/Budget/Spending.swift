// SPDX-License-Identifier: MPL-2.0
import SwiftUI

extension Workspace {
  @ViewBuilder var plans: some View {
    let estimate = p.automaticBudget
    if twoColumns {
      HStack(alignment: .top, spacing: 22) {
        allowance(estimate, brief: true)
        planSummary(estimate).frame(width: sideWidth)
      }
    } else {
      allowance(estimate, brief: true)
      planSummary(estimate)
    }
    VStack(alignment: .leading, spacing: 10) {
      heading("Allowance", "Edit budget") { edit = .budget }
      Text(
        "\(p.weekdays) weekdays share \(100 - p.weekendPercent)%. The other \(p.weekendPercent)% covers \(p.weekends) weekend days. Weekend rates cover two days. The daily average spreads the same money evenly over \(p.days.count) days."
      )
      .font(.callout).foregroundStyle(Color.subtle)
      line(
        "Your purchases today",
        p.charges.filter { $0.purchaseDate == p.today }.reduce(0) { $0 + $1.mine }.usd)
    }
    let suggestions = p.suggestions
    if !suggestions.isEmpty {
      VStack(alignment: .leading, spacing: 12) {
        Text("Repeat a recent purchase?").font(.editorial(23))
        Text(
          p.isSolo
            ? "Based on your recent purchases. A single purchase repeats monthly."
            : "Based on your most recent share and purchase dates. A single purchase repeats monthly."
        ).foregroundStyle(Color.subtle)
        ForEach(suggestions) { r in
          HStack {
            VStack(alignment: .leading, spacing: 4) {
              line(r.name, r.amount.usd)
              Text("\(r.frequency.rawValue) · From \(r.start.brief)").font(.callout)
                .foregroundStyle(Color.subtle)
            }
            Button("Review") { edit = .rule(r) }
          }
        }
      }.folio()
    }
    VStack(alignment: .leading, spacing: 16) {
      heading("Planned purchases", "Add") { newRule() }
      Picker("Display", selection: $planMode) {
        Text("Repeats").tag(0)
        Text("By date").tag(1)
      }.pickerStyle(.segmented).labelsHidden()
      let bookings = p.bookings
      if planMode == 0 {
        ForEach($p.rules) { $rule in
          let rows = bookings.filter { $0.id == rule.id }
          Divider()
          HStack(spacing: 12) {
            Toggle(
              rule.name,
              isOn: Binding(get: { rule.active }) { on in
                change("\(rule.name) \(on ? "is back in your plan." : "is out of your plan.")") {
                  rule.active = on
                }
              }
            ).toggleStyle(.switch).labelsHidden()
            Button {
              edit = .rule(rule)
            } label: {
              VStack(alignment: .leading, spacing: 6) {
                line(rule.name, (rows.count * rule.amount).usd, true)
                Text(
                  "\(rule.frequency.rawValue) · \(rows.count) × \(rule.amount.usd)\(rows.first.map { " · Next " + $0.date.brief } ?? "")"
                )
                .font(.callout).foregroundStyle(Color.subtle)
              }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
          }
        }
      } else {
        ForEach(bookings, id: \.key) { booking in
          Divider()
          HStack {
            VStack(alignment: .leading, spacing: 4) {
              line(booking.name, booking.amount.usd, true)
              Text(booking.date.brief).font(.callout).foregroundStyle(Color.subtle)
            }
            if booking.amount > 0 {
              Button("Record") {
                edit = .charge(
                  p.newCharge(
                    on: p.usualSource, name: booking.name, amount: booking.amount,
                    match: booking.key))
              }
            }
          }
        }
        if bookings.isEmpty { Text("Nothing planned for this period.") }
      }
      Divider()
      line("Planned", p.planned.usd, true)
    }.folio()
  }

  @ViewBuilder var shared: some View {
    heading("Outstanding · \(p.tab.usd)", "Set up") { edit = .household }
    if p.isSolo {
      ContentUnavailableView(
        "Solo budget", systemImage: "person",
        description: Text("Add a member in Set up to start splitting expenses."))
    } else {
      if twoColumns {
        HStack(alignment: .top, spacing: 20) {
          outstanding
          cardRules.frame(width: sideWidth)
        }
      } else {
        outstanding
        cardRules
      }
      VStack(alignment: .leading, spacing: 16) {
        heading("Shared purchases", "Add charge") {
          if let card = p.cards.first(where: { p.cardSplits[$0] != nil }) {
            edit = .charge(p.newCharge(on: card))
          } else {
            var c = p.newCharge()
            c.overrideShare = p.everyone
            edit = .charge(c)
          }
        }
        Button("Itemize receipt", systemImage: "doc.viewfinder") { edit = .receipt(nil) }
        ForEach(p.charges.filter { $0.owed != 0 }) { c in
          Divider()
          Button {
            edit = .charge(c)
          } label: {
            VStack(alignment: .leading, spacing: 6) {
              line(c.name, c.owed.usd, true)
              Text(
                "\(p.cardName(c.card)) · \(c.pending ? "Pending" : "Posted") · Due \(c.dueDate.brief)"
              ).foregroundStyle(Color.subtle)
              Text(
                p.members.dropFirst().compactMap { m in
                  c.allocations[m.id].map { "\(m.name) \($0.usd)" }
                }.joined(separator: " · ")
              ).font(.callout)
            }.contentShape(Rectangle())
          }.buttonStyle(.plain)
          if p.canItemize(c) {
            Button(c.items.isEmpty ? "Itemize" : "Edit items") { edit = .receipt(c.id) }
          }
        }
      }.folio()
    }
  }
  var outstanding: some View {
    let bills = p.receivables
    return VStack(alignment: .leading, spacing: 16) {
      ForEach(p.members.dropFirst()) { m in
        let balance = p.balance(for: m.id)
        HStack {
          line(m.name, balance.usd, true)
          Button(balance < 0 ? "Pay back" : "Settle") { edit = .settlement(m) }.disabled(
            balance == 0)
        }
        let byDate = Dictionary(grouping: bills.filter { $0.member == m.id }, by: \.date)
        ForEach(byDate.keys.sorted(), id: \.self) { date in
          let overdue = !p.isDemo && date < p.today
          line(
            (overdue ? "Overdue · " : "") + date.brief,
            byDate[date]!.reduce(0) { $0 + $1.amount }.usd
          )
          .foregroundStyle(overdue ? Color.coral : Color.subtle)
          if overdue {
            Button("Carry to next month") {
              var plan = p
              for i in plan.charges.indices
              where plan.charges[i].dueDate == date
                && plan.charges[i].allocations[m.id, default: 0] > 0
              {
                plan.charges[i].dueDate = cal.date(byAdding: .month, value: 1, to: plan.today)!
              }
              change("Shares moved to next month.") { p = plan }
            }.help("Moves the entire shared charge, including other members’ shares.")
          }
        }
        Divider()
      }
      if p.includeOpening {
        Toggle("Carry December into January", isOn: $p.carryDecember).disabled(p.received)
        if !p.settlements.contains(where: { $0.member == 1 }) {
          Toggle("Received \(BudgetSeed.december.usd) for December", isOn: $p.received)
        }
        Toggle("Collect future shares in February", isOn: $p.early)
      }
      ForEach(p.settlements) { payment in
        HStack {
          Text(
            "\(payment.amount >= 0 ? "Received" : "Paid back") \(abs(payment.amount).usd) · \(p.members.first { $0.id == payment.member }?.name ?? "Member")"
          )
          Spacer()
          Button("Undo") { p.settlements.removeAll { $0.id == payment.id } }
        }
      }
      Button("See checking forecast", systemImage: "chart.xyaxis.line") { page = .cash }
    }.toggleStyle(.row).folio()
  }
  var cardRules: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text("Card defaults").font(.editorial(23))
      Text("Each new purchase keeps the split in effect when it arrived.").foregroundStyle(
        Color.subtle
      ).font(.callout)
      if !p.isDemo { CardNameButton(plan: $p) }
      ForEach(p.cards) { c in
        Divider()
        Button {
          edit = .split(c)
        } label: {
          HStack {
            VStack(alignment: .leading, spacing: 5) {
              Text(p.cardName(c)).fontWeight(.medium)
              Text(p.cardSplits[c]?.title(p.members) ?? "Personal").foregroundStyle(Color.inkAccent)
            }
            Spacer()
            Image(systemName: "chevron.right").foregroundStyle(Color.subtle)
          }.contentShape(Rectangle())
        }.buttonStyle(.plain)
      }
    }.folio()
  }
}

struct DraftSheet<Content: View>: View {
  @Environment(\.dismiss) var dismiss
  let title: String
  let valid: Bool
  let save: () -> Void
  @ViewBuilder let content: () -> Content
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(title).font(.editorial(27)).padding(20)
      PaperForm { content() }.scrollDismissesKeyboard(.interactively)
      HStack {
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Spacer()
        Button("Save") {
          save()
          dismiss()
        }.keyboardShortcut(.defaultAction).buttonStyle(.primary).disabled(!valid)
      }.controlSize(.large).padding(18)
    }.interactiveDismissDisabled()  // A stray swipe never discards an edit.
    #if os(macOS)
      .frame(width: 510, height: 580)
    #endif
  }
}

struct SettleForm: View {
  @Binding var p: Plan
  var member: Member
  @State private var amount = ""
  var body: some View {
    let owed = p.balance(for: member.id)
    let cents = parse(amount) ?? 0
    let signed = owed < 0 ? -cents : cents
    DraftSheet(
      title: (owed < 0 ? "Payment to " : "Payment from ") + member.name,
      valid: cents > 0 && cents <= abs(owed)
    ) {
      p.settlements.append(
        Settlement(
          date: p.today, toChecking: !p.feed.checkingLinked, member: member.id, amount: signed))
    } content: {
      Section {
        LabeledContent("Outstanding", value: owed.usd)
        MoneyField(owed < 0 ? "Paid back" : "Received", text: $amount, allowsZero: false)
        LabeledContent("Remaining", value: (owed - signed).usd)
      } footer: {
        Text(
          owed < 0
            ? "Record a repayment you already made. No money moves."
            : p.feed.checkingLinked
              ? "Mark a payment received. Your linked balance supplies the deposit."
              : "Record a full or partial payment into checking today. Oldest shares are paid first. No money moves."
        )
      }
    }.onAppear { amount = raw(abs(owed)) }
  }
}

struct BudgetForm: View {
  @Binding var model: Plan
  @State private var cap = ""
  @State private var cushion = ""
  @State private var checking = ""
  @State private var opening = Date()
  @State private var period = Date()
  @State private var monthly = false
  @State private var first = Date()
  @State private var end = Date()
  @State private var percent = 75.0
  @State private var exclude = false
  @State private var ready = false

  private var preview: Plan? {
    let balance = model.feed.checkingLinked ? model.checking : parse(checking)
    guard ready, let balance, let floor = parse(cushion), floor >= 0,
      period <= end, end >= model.today, first <= end || (exclude && end == model.today)
    else { return nil }
    var copy = model
    if model.isDemo {
      guard let budget = parse(cap), budget > 0 else { return nil }
      copy.cap = budget
    }
    copy.minimumChecking = floor
    if !model.feed.checkingLinked {
      copy.setChecking(balance, on: opening)
      if !model.isDemo { copy.balanceEntered = true }
    }
    copy.periodStart = period
    copy.allowanceStart = max(first, period)
    copy.end = end
    copy.monthly = monthly
    copy.excludeToday = exclude
    copy.weekendPercent = Int(percent)
    return copy
  }

  var body: some View {
    let draft = preview
    DraftSheet(title: "Spending plan", valid: draft != nil) {
      if let draft { model = draft }
    } content: {
      if !model.isDemo {
        Section {
          MoneyField("Always keep in checking", text: $cushion)
        } footer: {
          Text("Keep at least this much in checking after upcoming bills and card payments.")
        }
      }
      Section {
        LabeledContent("Weekdays", value: "\(100-Int(percent))%")
        Slider(value: $percent, in: 0...100, step: 1) { Text("Weekend share") }
        LabeledContent("Weekends", value: "\(Int(percent))%")
        if let estimate = draft?.automaticBudget {
          LabeledContent("Per weekday", value: estimate.weekday.usd)
          LabeledContent("Two-day weekend", value: estimate.weekend.usd)
          LabeledContent("Daily average", value: estimate.average.usd)
        }
      } header: {
        Text("Spending split")
      }
      Section {
        if model.isDemo { MoneyField("Budget", text: $cap, allowsZero: false) }
        if model.feed.checkingLinked {
          LabeledContent("SimpleFIN checking", value: model.checking.usd)
        } else {
          MoneyField("Balance in checking", text: $checking, allowsNegative: true)
          if !model.isDemo {
            DatePicker(
              "Balance as of", selection: $opening, in: ...model.today, displayedComponents: .date)
            Text(
              "Use the balance before that day’s activity. Bills, payments and purchases you record from that date count once."
            ).font(.callout)
          }
        }
      } header: {
        Text("Checking")
      }
      if ready {
        Section {
          if !model.isDemo {
            Toggle("Renew on the first of each month", isOn: $monthly)
              .onChange(of: monthly) { _, auto in
                if auto {
                  let month = cal.dateInterval(of: .month, for: model.today)!
                  period = month.start
                  end = month.end.plus(-1)
                  first = model.today.plus(exclude ? 1 : 0)
                }
              }
            DatePicker(
              "Count purchases from", selection: $period, in: ...model.today,
              displayedComponents: .date
            )
            .disabled(monthly)
          }
          DatePicker(
            "Through", selection: $end, in: model.today...model.limit, displayedComponents: .date
          )
          .disabled(monthly)
          DatePicker(
            "Spread spending from", selection: $first, in: model.today...max(model.today, end),
            displayedComponents: .date)
          Toggle(
            "Include today",
            isOn: Binding(
              get: { first == model.today },
              set: { first = $0 ? model.today : model.today.plus(1) }))
        } footer: {
          Text(
            model.isDemo
              ? "Purchases and checking begin Dec 18. The first budget payment is due Jan 21."
              : "Purchase dates determine what counts against the budget. Only remaining days share the allowance. Past activity and outstanding debts are kept."
          )
        }
        .onChange(of: first) { _, date in exclude = date == model.today.plus(1) }
        .onChange(of: end) { _, date in first = min(first, date) }
      }
    }.onAppear {
      guard !ready else { return }
      cap = raw(model.cap)
      cushion = model.minimumChecking == 0 ? "0" : raw(model.minimumChecking)
      checking = model.checking == 0 ? "0" : raw(model.checking)
      opening = model.checkingDate
      period = model.periodStart
      monthly = model.monthly
      exclude = model.excludeToday
      end = max(model.end, model.today)
      first = max(model.today, model.allowanceStart)
      percent = Double(model.weekendPercent)
      ready = true
    }
  }
}

struct RuleForm: View {
  @Binding var model: Plan
  @State var rule: Rule
  @Binding var notice: String
  var schedule: CashSchedule? = nil
  @Environment(\.dismiss) var dismiss
  @State private var amount = ""
  @State private var income = false
  @State private var countsEarlier = true
  var body: some View {
    let cash = schedule != nil
    let existing =
      cash
      ? model.schedules.contains { $0.id == rule.id } : model.rules.contains { $0.id == rule.id }
    let price = parse(amount) ?? 0
    let cents = cash && !income ? -price : price
    let taken = Set(model.charges.compactMap(\.match))
    let count = rule.dates(through: cash ? model.forecastEnd : model.end).filter { date in
      guard date >= (cash ? model.today : model.periodStart) else { return false }
      if let s = schedule {
        return !s.exceptions.contains(date) && !model.skipped.contains(s.key(date))
          && !model.cleared.contains(s.key(date))
      }
      return !taken.contains(Booking(id: rule.id, date: date, name: rule.name, amount: cents).key)
    }.count
    let duplicate = (cash ? model.schedules.map(\.rule) : model.rules).contains {
      $0.id != rule.id && $0.name.caseInsensitiveCompare(rule.name) == .orderedSame
        && $0.start == rule.start && $0.frequency == rule.frequency
    }
    let valid =
      !duplicate && (cash ? price > 0 : price != 0)
      && !rule.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && rule.until >= rule.start
    DraftSheet(title: cash ? "Income or bill" : "Planned expense", valid: valid) {
      rule.amount = cents
      if rule.frequency == .once { rule.until = model.limit }
      if var schedule {
        schedule.rule = rule
        if let i = model.schedules.firstIndex(where: { $0.id == rule.id }) {
          model.schedules[i] = schedule
        } else {
          model.addSchedule(schedule, countingEarlier: countsEarlier)
        }
      } else {
        if let i = model.rules.firstIndex(where: { $0.id == rule.id }) {
          model.rules[i] = rule
        } else {
          model.rules.append(rule)
        }
      }
      notice = "\(rule.name) · \(plural(count, "payment")) totaling \((count*cents).usd)."
    } content: {
      Section {
        if cash {
          Picker("Type", selection: $income) {
            Text("Bill").tag(false)
            Text("Income").tag(true)
          }.pickerStyle(.segmented)
        }
        TextField("Name", text: $rule.name)
        MoneyField("Amount", text: $amount, allowsNegative: !cash, allowsZero: false)
        Picker("Repeat", selection: $rule.frequency) {
          ForEach(Frequency.allCases, id: \.self) { Text($0.rawValue) }
        }
        DatePicker(
          "First date", selection: $rule.start,
          in: min(model.periodStart, rule.start)...model.limit, displayedComponents: .date)
        if rule.frequency != .once {
          DatePicker(
            "Last date", selection: $rule.until,
            in: min(model.periodStart, rule.start)...model.limit, displayedComponents: .date)
        }
        if cash && !existing {
          EarlierPayments(p: model, rule: rule, income: income, counts: $countsEarlier)
        }
        Toggle("Include", isOn: $rule.active)
      } footer: {
        Text(
          cash
            ? "Checking only. Payments do not count as new card purchases."
            : "Use a negative amount for a credit. Matching a purchase releases its reserve.")
      }
      Section {
        if duplicate { Text("This repeat already exists.").foregroundStyle(Color.coral) }
        LabeledContent("\(count) remaining", value: (count * cents).usd)
        if existing {
          Button("Remove", role: .destructive) {
            if cash {
              model.schedules.removeAll { $0.id == rule.id }
            } else {
              model.rules.removeAll { $0.id == rule.id }
              for i in model.charges.indices
              where model.charges[i].match?.hasPrefix(rule.id.uuidString) == true {
                model.charges[i].match = nil
              }
            }
            dismiss()
          }
        }
      }
    }.onAppear {
      amount = raw(cash ? abs(rule.amount) : rule.amount)
      income = cash && rule.amount > 0
    }.onChange(of: rule.start) { _, date in rule.until = max(date, rule.until) }
  }
}
