import SwiftUI

extension Workspace {
  @ViewBuilder var plans: some View {
    if twoColumns {
      HStack(alignment: .top, spacing: 22) {
        allowance
        planSummary.frame(width: sideWidth)
      }
    } else {
      allowance
      planSummary
    }
    VStack(alignment: .leading, spacing: 10) {
      heading("Allowance", "Edit budget") { edit = .budget }
      Text(
        "\(p.weekdays) weekdays share \(100 - p.weekendPercent)%. The other \(p.weekendPercent)% covers \(p.weekends) weekend days. Weekend rates cover two days. The daily average spreads the same money evenly over \(p.days.count) days."
      )
      .font(.callout).foregroundStyle(Color.subtle)
      line(
        "Your purchases today",
        p.charges.filter { $0.purchaseDate == snapshot }.reduce(0) { $0 + $1.mine }.usd)
    }
    let suggestions = p.suggestions
    if !suggestions.isEmpty {
      VStack(alignment: .leading, spacing: 12) {
        Text("Repeat a recent purchase?").font(.editorial(23))
        Text(
          "Based on your most recent share and purchase dates. A single purchase defaults to monthly."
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
      heading("Planned expenses", "Add expense") { newRule() }
      Picker("Display", selection: $planMode) {
        Text("Rules").tag(0)
        Text("By date").tag(1)
      }.pickerStyle(.segmented).labelsHidden()
      let bookings = p.bookings
      if planMode == 0 {
        ForEach($p.rules) { $rule in
          let rows = bookings.filter { $0.id == rule.id }
          Divider()
          HStack(spacing: 12) {
            Toggle(rule.name, isOn: $rule.active).toggleStyle(.switch).labelsHidden()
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
                  p.newCharge(name: booking.name, amount: booking.amount, match: booking.key))
              }
            }
          }
        }
        if bookings.isEmpty { Text("No expenses reserved for this period.") }
      }
      Divider()
      line("Reserved", p.planned.usd, true)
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
          if let card = Card.allCases.first(where: { p.cardSplits[$0] != nil }) {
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
                "\(c.card.rawValue) · \(c.pending ? "Pending" : "Posted") · Due \(c.dueDate.brief)"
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
          Button("Settle") { edit = .settlement(m) }.disabled(balance <= 0)
        }
        let byDate = Dictionary(grouping: bills.filter { $0.member == m.id }, by: \.date)
        ForEach(byDate.keys.sorted(), id: \.self) { date in
          line(date.brief, byDate[date]!.reduce(0) { $0 + $1.amount }.usd).foregroundStyle(
            Color.subtle)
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
            "Received \(payment.amount.usd) · \(p.members.first { $0.id == payment.member }?.name ?? "Member")"
          )
          Spacer()
          Button("Undo") { p.settlements.removeAll { $0.id == payment.id } }
        }
      }
      Button("See checking forecast", systemImage: "chart.xyaxis.line") { page = .cash }
    }.toggleStyle(.switch).folio()
  }
  var cardRules: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text("Card defaults").font(.editorial(23))
      Text("Each new purchase keeps the split in effect when it arrived.").foregroundStyle(
        Color.subtle
      ).font(.callout)
      ForEach(Card.allCases) { c in
        Divider()
        Button {
          edit = .split(c)
        } label: {
          HStack {
            VStack(alignment: .leading, spacing: 5) {
              Text(c.rawValue).fontWeight(.medium)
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
      Form { content() }.formStyle(.grouped).scrollDismissesKeyboard(.interactively)
      HStack {
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Spacer()
        Button("Save") {
          save()
          dismiss()
        }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent).disabled(!valid)
      }.controlSize(.large).padding(18)
    }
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
    DraftSheet(title: "Payment from " + member.name, valid: cents > 0 && cents <= owed) {
      p.settlements.append(Settlement(member: member.id, amount: cents))
    } content: {
      Section {
        LabeledContent("Outstanding", value: owed.usd)
        TextField("Received ($)", text: $amount)
        LabeledContent("Remaining", value: (owed - cents).usd)
      } footer: {
        Text(
          "Record a full or partial payment today. Oldest shares are paid first. No money moves.")
      }
    }.onAppear { amount = raw(owed) }
  }
}

struct BudgetForm: View {
  @Binding var model: Plan
  @State private var cap = ""
  @State private var checking = ""
  @State private var first = snapshot
  @State private var end = horizon
  @State private var percent = 75.0
  var body: some View {
    let budget = parse(cap) ?? 0
    let valid = budget > 0 && parse(checking) != nil && first <= end
    DraftSheet(title: "Spending plan", valid: valid) {
      model.cap = budget
      model.checking = parse(checking) ?? 0
      model.allowanceStart = first
      model.end = end
      model.weekendPercent = Int(percent)
    } content: {
      Section {
        TextField("Budget ($)", text: $cap)
        TextField("Opening checking ($)", text: $checking)
      } header: {
        Text("Opening balances")
      }
      Section {
        DatePicker(
          "Count days from", selection: $first, in: snapshot...end, displayedComponents: .date)
        DatePicker(
          "Through", selection: $end, in: max(first, snapshot.plus(1))...horizon,
          displayedComponents: .date)
        Toggle(
          "Include today",
          isOn: Binding(
            get: { first == snapshot }, set: { first = $0 ? snapshot : snapshot.plus(1) }))
      } footer: {
        Text(
          "The start controls which days share the allowance. Purchases, reserves and checking still start on Dec 18. The first budget payment is due Jan 21."
        )
      }
      Section {
        LabeledContent("Weekdays", value: "\(100-Int(percent))%")
        Slider(value: $percent, in: 0...100, step: 1) { Text("Weekend share") }
        LabeledContent("Weekends", value: "\(Int(percent))%")
      } header: {
        Text("Spending split")
      }
    }.onAppear {
      cap = raw(model.cap)
      checking = model.checking == 0 ? "0" : raw(model.checking)
      end = model.end
      first = model.allowanceStart
      percent = Double(model.weekendPercent)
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
  var body: some View {
    let cash = schedule != nil
    let existing =
      cash
      ? model.schedules.contains { $0.id == rule.id } : model.rules.contains { $0.id == rule.id }
    let price = parse(amount) ?? 0
    let cents = cash && !income ? -price : price
    let taken = Set(model.charges.compactMap(\.match))
    let count = rule.dates(through: model.end).filter { date in
      if let s = schedule {
        return !s.exceptions.contains(date) && !model.skipped.contains(s.key(date))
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
      if rule.frequency == .once { rule.until = horizon }
      if var schedule {
        schedule.rule = rule
        if let i = model.schedules.firstIndex(where: { $0.id == rule.id }) {
          model.schedules[i] = schedule
        } else {
          model.schedules.append(schedule)
        }
      } else {
        if let i = model.rules.firstIndex(where: { $0.id == rule.id }) {
          model.rules[i] = rule
        } else {
          model.rules.append(rule)
        }
      }
      notice = "\(rule.name) · \(count) payments totaling \((count*cents).usd)."
    } content: {
      Section {
        if cash {
          Picker("Type", selection: $income) {
            Text("Bill").tag(false)
            Text("Income").tag(true)
          }.pickerStyle(.segmented)
        }
        TextField("Name", text: $rule.name)
        TextField("Amount ($)", text: $amount)
        Picker("Repeat", selection: $rule.frequency) {
          ForEach(Frequency.allCases, id: \.self) { Text($0.rawValue) }
        }
        DatePicker(
          "First date", selection: $rule.start, in: snapshot...horizon, displayedComponents: .date)
        if rule.frequency != .once {
          DatePicker(
            "Last date", selection: $rule.until, in: snapshot...horizon, displayedComponents: .date)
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
