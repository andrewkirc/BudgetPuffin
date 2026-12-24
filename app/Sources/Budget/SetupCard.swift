// SPDX-License-Identifier: MPL-2.0
import SwiftUI

// Three steps to a first estimate, shown until the balance and pay are in.
struct SetupCard: View {
  let p: Plan
  let saveBalance: (Int) -> Void
  let savePay: (CashSchedule, Bool) -> Void
  let editPay: (CashSchedule) -> Void
  let addBill: () -> Void
  private enum Step: Int, Identifiable {
    case balance, pay
    var id: Int { rawValue }
  }
  @State private var step: Step?

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 14) {
        Coast(portrait: true).frame(width: 68, height: 60)
          .background(Color.tide).clipShape(Circle())
        VStack(alignment: .leading, spacing: 4) {
          Text(p.isBlank ? "Let’s set up your budget" : "Finish setting up")
            .font(.editorial(25)).accessibilityAddTraits(.isHeader)
          Text("Then Today shows what you can spend.").foregroundStyle(Color.subtle)
        }.fixedSize(horizontal: false, vertical: true)
      }.padding(.bottom, 6)
      row(1, "Your checking balance", "What’s in the account today", p.hasBalance) {
        step = .balance
      }.disabled(p.feed.checkingLinked)  // The bank keeps this one up to date.
      Divider()
      row(2, "Your pay", "Take-home amount and next payday", p.hasPay) {
        if let pay = p.schedules.first(where: { $0.rule.amount > 0 }) {
          editPay(pay)
        } else {
          step = .pay
        }
      }
      Divider()
      row(3, "Your bills", "Rent, utilities and other bills", p.hasBills, addBill)
    }.folio()
      .sheet(item: $step) { step in
        Group {
          switch step {
          case .balance:
            BalanceForm(balance: p.hasBalance ? p.checkingBeforeToday : nil, save: saveBalance)
          case .pay: PayForm(p: p, save: savePay)
          }
        }.foldSheet()
      }
  }

  private func row(
    _ number: Int, _ title: String, _ detail: String, _ done: Bool, _ action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      HStack(spacing: 12) {
        Image(systemName: done ? "checkmark.circle.fill" : "\(number).circle")
          .font(.title2).foregroundStyle(Color.inkAccent).accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 2) {
          Text(title).fontWeight(.semibold)
          Text(done ? "Done" : detail).font(.callout).foregroundStyle(Color.subtle)
        }.fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 0)
        Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Color.subtle)
          .accessibilityHidden(true)
      }.multilineTextAlignment(.leading).frame(minHeight: 52).contentShape(Rectangle())
    }.buttonStyle(.plain)
  }
}

private struct BalanceForm: View {
  let balance: Int?
  let save: (Int) -> Void
  @State private var text = ""

  var body: some View {
    DraftSheet(title: "Checking balance", valid: parse(text) != nil) {
      if let cents = parse(text) { save(cents) }
    } content: {
      Section {
        MoneyField("In checking today", text: $text, allowsNegative: true)
      } footer: {
        Text(
          "Use the balance before anything that comes in or goes out today. Leave out savings you don’t plan to spend."
        )
      }
    }.onAppear {
      if let balance, text.isEmpty { text = balance == 0 ? "0" : raw(balance) }
    }
  }
}

private struct PayForm: View {
  let p: Plan
  let save: (CashSchedule, Bool) -> Void
  @State private var name = "Paycheck"
  @State private var amount = ""
  @State private var date: Date
  @State private var frequency = Frequency.biweekly
  @State private var countsEarlier = true

  init(p: Plan, save: @escaping (CashSchedule, Bool) -> Void) {
    self.p = p
    self.save = save
    _date = State(initialValue: p.today)
  }

  private var title: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
  private var rule: Rule {
    Rule(
      name: title, amount: parse(amount) ?? 0, start: cal.startOfDay(for: date),
      frequency: frequency, until: p.limit)
  }

  var body: some View {
    DraftSheet(title: "Your pay", valid: rule.amount > 0 && !title.isEmpty) {
      guard rule.amount > 0 else { return }
      save(CashSchedule(rule: rule), countsEarlier)
    } content: {
      Section {
        MoneyField("Take-home pay", text: $amount, allowsZero: false)
        DatePicker("Next payday", selection: $date, in: p.today...p.limit, displayedComponents: .date)
        Picker("Repeat", selection: $frequency) {
          ForEach(Frequency.allCases, id: \.self) { Text($0.rawValue) }
        }.wholeChoice()
        EarlierPayments(p: p, rule: rule, income: true, counts: $countsEarlier)
        LabeledContent("Name") {
          TextField("Name", text: $name).labelsHidden().multilineTextAlignment(.trailing)
        }
      } footer: {
        Text("Today counts only if the money isn’t in your checking balance yet.")
      }
    }
  }
}

// Shown while setting up without a bank, so this period's earlier pay and bills count too.
struct EarlierPayments: View {
  let p: Plan
  let rule: Rule
  let income: Bool
  @Binding var counts: Bool

  var body: some View {
    let dates = p.earlierDates(rule)
    let moves = dates.contains { $0 >= p.checkingDate }
    if !dates.isEmpty {
      Toggle(isOn: $counts) {
        VStack(alignment: .leading, spacing: 2) {
          Text(
            "Already \(income ? "received" : "paid") \(dates.map(\.brief).formatted(.list(type: .and)))")
          Text(
            moves
              ? "Counts in this period’s totals and in your balance since \(p.checkingDate.brief)."
              : "Counts in this period’s totals. Your balance already includes it."
          )
            .font(.callout).foregroundStyle(Color.subtle)
        }.fixedSize(horizontal: false, vertical: true)
      }.toggleStyle(.row)
    }
  }
}
