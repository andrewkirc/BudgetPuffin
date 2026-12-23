// SPDX-License-Identifier: MPL-2.0
import SwiftUI

extension Workspace {
  @ViewBuilder var plans: some View {
    let estimate = register.budget
    // A second column leaves room under the allowance for how it's worked out.
    let beside = twoColumns || split != nil
    PageColumns(aside: twoColumns ? sideWidth : nil) {
      allowance(estimate, brief: true)
      if beside { allowanceNote(estimate) }
    } side: {
      planSummary(estimate)
    }
    if !beside { allowanceNote(estimate).part(.rest) }
    // A column with nothing in it would still leave a gap.
    if p.suggestions.isEmpty {
      plannedPurchases.part(.rest)
    } else {
      PageColumns(first: .rest) {
        repeats
      } side: {
        plannedPurchases
      }
    }
  }

  @ViewBuilder private var repeats: some View {
    let suggestions = p.suggestions
    if !suggestions.isEmpty {
      VStack(alignment: .leading, spacing: 12) {
        Text("Repeat a recent purchase?").font(.editorial(23)).accessibilityAddTraits(.isHeader)
        Text(
          p.isSolo
            ? "Bought from the same place for about the same amount, a month or a year apart."
            : "Bought from the same place for about the same amount, a month or a year apart. Your share is shown."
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
  }

  private var plannedPurchases: some View {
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
                // With none left this period, say when the next one is instead of "0 ×".
                Text(
                  rows.first.map {
                    "\(rule.frequency.rawValue) · \(rows.count) × \(rule.amount.usd) · Next \($0.date.brief)"
                  }
                    ?? "\(rule.frequency.rawValue) · \(rule.amount.usd) · "
                    + (rule.dates(through: p.limit).first { $0 >= p.today }
                      .map { "Next \($0.brief), after this period" } ?? "No dates left")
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

  private func allowanceNote(_ estimate: AutomaticBudget?) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      heading("Allowance", "Edit budget") { edit = .budget }
      Text(
        "\(p.weekdays) weekdays share \(100 - p.weekendPercent)%. The other \(p.weekendPercent)% covers \(p.weekends) weekend days. Weekend rates cover two days. The daily average spreads the same money evenly over \(p.days.count) days."
      )
      .font(.callout).foregroundStyle(Color.subtle)
      line(
        "Your spending today",
        (estimate?.spentToday
          ?? (p.charges.filter { cal.isDate($0.purchaseDate, inSameDayAs: p.today) }
            .reduce(0) { $0 + $1.mine }
            + p.expenses.filter { cal.isDate($0.date, inSameDayAs: p.today) }
            .reduce(0) { $0 + $1.mine })).usd)
    }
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
      Text(title).font(.editorial(27)).padding(20).accessibilityAddTraits(.isHeader)
      PaperForm { content() }.scrollDismissesKeyboard(.interactively)
      HStack {
        Button { dismiss() } label: { Text("Cancel").tappable() }.keyboardShortcut(.cancelAction)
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
              "Count purchases from", selection: $period, in: Limits.earliest...model.today,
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
  @Environment(\.dismiss) var dismiss
  @State private var amount = ""
  var body: some View {
    let existing = model.rules.contains { $0.id == rule.id }
    let cents = parse(amount) ?? 0
    let taken = Set(model.charges.compactMap(\.match))
    let count = rule.dates(through: model.end).filter { date in
      date >= model.periodStart
        && !taken.contains(Booking(id: rule.id, date: date, name: rule.name, amount: cents).key)
    }.count
    let duplicate = model.rules.contains {
      $0.id != rule.id && $0.name.caseInsensitiveCompare(rule.name) == .orderedSame
        && $0.start == rule.start && $0.frequency == rule.frequency
    }
    let valid =
      !duplicate && cents != 0
      && !rule.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && rule.until >= rule.start
    DraftSheet(title: "Planned expense", valid: valid) {
      rule.amount = cents
      if rule.frequency == .once { rule.until = model.limit }
      if let i = model.rules.firstIndex(where: { $0.id == rule.id }) {
        model.rules[i] = rule
      } else {
        model.rules.append(rule)
      }
      notice = "\(rule.name) · \(plural(count, "payment")) totaling \((count*cents).usd)."
    } content: {
      Section {
        TextField("Name", text: $rule.name)
        MoneyField("Amount", text: $amount, allowsNegative: true, allowsZero: false)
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
        Toggle("Include", isOn: $rule.active)
      } footer: {
        Text(
          CashSchedule(rule: rule).sentence
            + "\nUse a negative amount for a credit. Matching a purchase releases its reserve.")
      }
      Section {
        if duplicate { Text("This repeat already exists.").foregroundStyle(Color.coral) }
        LabeledContent("\(count) remaining", value: (count * cents).usd)
        if existing {
          Button("Remove", role: .destructive) {
            model.rules.removeAll { $0.id == rule.id }
            for i in model.charges.indices
            where model.charges[i].match?.hasPrefix(rule.id.uuidString) == true {
              model.charges[i].match = nil
            }
            dismiss()
          }
        }
      }
    }.onAppear { amount = raw(rule.amount) }
      .onChange(of: rule.start) { _, date in
        rule.until = max(date, rule.until)
        rule.monthDays = nil  // A new date picks its own day of the month.
      }
  }
}
