// SPDX-License-Identifier: MPL-2.0
import SwiftUI

// How much goes to everything that isn't a bill, once the current budget ends.
struct SpendingSheet: View {
  let plan: Plan
  let register: Register
  let change: (String, () -> Void) -> Void
  let set: (Int?) -> Void
  @State private var amount = ""
  @State private var ready = false

  var body: some View {
    let cents = parse(amount)
    DraftSheet(title: "Everyday spending", valid: cents.map { $0 >= 0 } ?? false) {
      guard let cents else { return }
      // Keep following the plan unless you chose your own amount. Choosing $0 counts, even
      // while the plan suggests nothing yet.
      let follows = register.suggested > 0 || plan.laterSpending == nil
      let own = follows && cents == register.suggested ? nil : cents
      guard own != plan.laterSpending else { return }
      change("Everyday spending is \(cents.usd) a month after \(plan.end.brief).") { set(own) }
    } content: {
      Section {
        MoneyField("Each month", text: $amount)
        if register.suggested > 0 && cents != register.suggested {
          Button {
            amount = raw(register.suggested)
          } label: {
            LabeledContent(
              "Use \(register.suggested.usd)", value: register.fromPlan ? "From your plan" : "From this period")
          }
        }
      } footer: {
        Text(
          "Groceries, gas, eating out and anything else that isn’t a bill or a planned purchase. Your ledger takes this out of checking a little each day after \(plan.end.brief), whether you pay by card or from checking."
        )
      }
      Section {
        Text(
          register.suggested == 0
            ? "Your plan doesn’t leave anything after bills yet, so add your own estimate."
            : register.fromPlan
              ? "Your plan leaves about \(register.suggested.wholeUSD) a month after bills and planned purchases."
              : "Your plan doesn’t leave anything after bills. Based on what you’ve spent this period, expect about \(register.suggested.wholeUSD) a month."
        ).font(.callout)
        Text("Changing this never changes what you can spend today.").font(.callout)
      }
    }.onAppear {
      guard !ready else { return }
      amount = register.monthly == 0 ? "0" : raw(register.monthly)
      ready = true
    }
  }
}

// Try a change and watch the forecast. Nothing is saved and no money moves.
struct WhatIfSheet: View {
  @Binding var plan: Plan
  let register: Register
  @State private var amount = ""
  @State private var ready = false
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack {
        Text("What if?").font(.editorial(27)).accessibilityAddTraits(.isHeader)
        Spacer()
        Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
          .buttonStyle(.primary)
      }.controlSize(.large).padding(20)
      PaperForm {
        Section {
          MoneyField("From savings today", text: $amount)
            .onChange(of: amount) { _, text in
              guard ready else { return }
              if text.trimmingCharacters(in: .whitespaces).isEmpty {
                plan.buffer = 0
              } else if let cents = parse(text), cents >= 0 {
                plan.buffer = cents
              }
            }
          if register.coverAll > 0 {
            Button {
              amount = raw(plan.buffer + register.coverAll)
            } label: {
              LabeledContent(
                "Cover everything", value: register.coverAll.usd + (plan.buffer > 0 ? " more" : ""))
            }
          }
          if plan.isDemo {
            Toggle("Include \(BudgetSeed.savingsTransfer.usd) from savings", isOn: $plan.transfer)
            if plan.includeOpening {
              Toggle("Collect future shares in February", isOn: $plan.early)
            }
          }
        } footer: {
          Text(
            "This only changes the forecast. No money moves, and it’s gone when you close the app.")
        }
        Section("Your forecast") {
          LabeledContent(
            "Lowest, \(register.name(register.low.date))", value: register.low.balance.usd
          ).foregroundStyle(register.low.balance < 0 ? Color.coral : Color.primary)
          LabeledContent("On \(register.name(register.end))", value: register.ending.usd)
        }.monospacedDigit()
      }.toggleStyle(.row).scrollDismissesKeyboard(.interactively)
    }.onAppear {
      amount = raw(plan.buffer)
      ready = true
    }
    #if os(macOS)
      .frame(width: 480, height: 430)
    #else
      .presentationDetents([.medium, .large])
    #endif
  }
}

// The balance on any day, past or ahead.
struct DateSheet: View {
  let register: Register
  let start: Date
  let show: (Date) -> Void
  @State private var date = Date()
  @State private var ready = false
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    let day = cal.startOfDay(for: date)
    let names = register.entries(on: day).map(\.name)
    ScrollView {
      VStack(alignment: .leading, spacing: 14) {
        HStack {
          Text("Go to date").font(.editorial(27)).accessibilityAddTraits(.isHeader)
          Spacer()
          Button { dismiss() } label: { Text("Cancel").tappable() }.keyboardShortcut(.cancelAction)
        }
        if ready {
          DatePicker(
            "Date", selection: $date, in: register.start...register.end, displayedComponents: .date
          ).datePickerStyle(.graphical).labelsHidden().frame(maxWidth: .infinity)
        }
        VStack(alignment: .leading, spacing: 3) {
          Text("End of day, \(day.formatted(date: .complete, time: .omitted))")
            .foregroundStyle(Color.subtle)
          let balance = register.balance(on: day) ?? register.opening
          Text(balance.usd).font(.editorial(34)).monospacedDigit()
            .foregroundStyle(balance < 0 ? Color.coral : Color.inkAccent)
          Text(names.isEmpty ? "No bills or income that day" : names.joined(separator: ", "))
            .foregroundStyle(Color.subtle)
        }.accessibilityElement(children: .combine)
        Button {
          dismiss()
          show(day)
        } label: {
          Text("Show in list")
        }.buttonStyle(.primary).fullWidth().keyboardShortcut(.defaultAction)
      }.controlSize(.large).padding(20)
    }.onAppear {
      date = min(register.end, max(register.start, start))
      ready = true
    }
    #if os(macOS)
      .frame(width: 380, height: 430)
    #else
      .foldSheet()
    #endif
  }
}

// One entry from the bank: what it was, and what you can do about it.
struct BankEntrySheet: View {
  @Binding var plan: Plan
  let id: String
  let open: (Editor) -> Void
  let find: (String) -> Void
  @Environment(\.dismiss) private var dismiss
  @Environment(\.change) private var change

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          if let row = plan.feed.records[id]?.transaction {
            summary(row)
            actions(row)
            original(row)
          } else {
            Text("Your bank no longer lists this entry.").foregroundStyle(Color.subtle)
          }
        }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
      }
      Divider()
      HStack {
        Spacer()
        Button("Done") { dismiss() }.keyboardShortcut(.defaultAction).buttonStyle(.primary)
      }.controlSize(.large).padding(18)
    }.background(Color.paper)
      #if os(macOS)
        .frame(width: 470, height: 560)
      #endif
  }

  private func summary(_ row: BankTransaction) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(row.title).font(.editorial(27)).accessibilityAddTraits(.isHeader)
        .fixedSize(horizontal: false, vertical: true)
      Text(row.amount.signedUSD).font(.editorial(38)).monospacedDigit()
        .foregroundStyle(row.amount > 0 ? Color.inkAccent : Color.primary)
        .lineLimit(1).minimumScaleFactor(0.6)
      let account = plan.feed.accounts.first { $0.id == row.account }
      Text(
        [
          row.date.formatted(date: .abbreviated, time: .omitted), account?.label,
          account?.bankLabel, row.pending ? "Not final yet" : nil,
        ].compactMap { $0 }.joined(separator: " · ")
      ).font(.callout).foregroundStyle(Color.subtle)
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  private func original(_ row: BankTransaction) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text("Your bank’s own words").font(.headline)
      Text(row.name).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
      if let memo = row.memo, !memo.isEmpty, memo != row.name {
        Text(memo).textSelection(.enabled).font(.callout).foregroundStyle(Color.subtle)
          .fixedSize(horizontal: false, vertical: true)
      }
    }.folio()
  }

  @ViewBuilder private func actions(_ row: BankTransaction) -> some View {
    let income = row.amount > 0
    VStack(alignment: .leading, spacing: 4) {
      switch plan.use(of: row) {
      case .payment(let match, let chosen):
        if let name = plan.schedules.first(where: { $0.id == match.scheduleID })?.rule.name {
          Text("Counted as \(name).").font(.callout)
        }
        if chosen {
          button("Undo this match", "arrow.uturn.backward") {
            change("Match removed.") { plan.matchChecking(row.id, occurrence: nil) }
          }
        } else if !row.pending {
          // The app would only match it again, so say what it was instead.
          matches(row, income ? "Match to other income" : "Match to another bill", besides: match.key)
          if !income {
            button("Count as a purchase", "cart") {
              open(.charge(plan.purchase(for: row)))
            }.accessibilityLabel("Count as a purchase instead")
          }
        }
      case .card(let card):
        Text("Counted as a payment to \(plan.shortCardName(card)).").font(.callout)
          .fixedSize(horizontal: false, vertical: true)
        button("See card payments", "creditcard") { open(.cardPayments(card)) }
      case .free where !row.pending:
        button(income ? "Make this income" : "Make this a bill", "repeat") {
          open(.schedule(repeating(row), income: income))
        }
        matches(row, income ? "Match to income" : "Match to a bill")
        if !income {
          button("Add to a tab", "person.2") {
            open(.expense(ExpenseDraft(plan, splitting: row)))
          }
        } else if !plan.isSolo {
          Menu {
            ForEach(plan.members.dropFirst()) { member in
              Button(member.name) {
                open(
                  .repaid(
                    TabPerson(id: member.sharingID, name: member.name, member: member.id), row.id))
              }
            }
          } label: {
            label("They paid you back", "person.2")
          }
        }
      case .free, .other: EmptyView()
      }
      button("Find it in Activity", "magnifyingglass") { find(row.title) }
    }.folio()
  }

  @ViewBuilder private func matches(
    _ row: BankTransaction, _ title: String, besides key: String? = nil
  ) -> some View {
    let options = plan.bankOccurrences(for: row).filter { $0.key != key }
    if !options.isEmpty {
      Menu {
        ForEach(options, id: \.key) { item in
          // Every choice goes the same way as the entry, so a minus sign says nothing here.
          Button("\(item.name) · \(item.date.unbroken) · \(abs(item.amount).usd)") {
            change("Matched to \(item.name).") {
              plan.matchChecking(row.id, occurrence: item)
            }
          }
        }
      } label: {
        label(title, "link")
      }
    }
  }

  // A monthly series that starts after this entry, so it isn't counted a second time.
  private func repeating(_ row: BankTransaction) -> CashSchedule {
    var months = 1
    var next = row.date
    repeat {
      next = cal.date(byAdding: .month, value: months, to: cal.startOfDay(for: row.date)) ?? row.date
      months += 1
    } while next <= plan.today && months < 600
    var rule = Rule(
      name: row.title, amount: row.amount, start: next, frequency: .monthly, until: Rule.never,
      ends: false)
    rule.merchant = row.merchant
    return CashSchedule(rule: rule)
  }

  private func button(_ title: String, _ icon: String, _ action: @escaping () -> Void)
    -> some View
  {
    Button(action: action) { label(title, icon) }.buttonStyle(.plain)
  }

  private func label(_ title: String, _ icon: String) -> some View {
    Label(title, systemImage: icon).foregroundStyle(Color.inkAccent).fontWeight(.medium)
      .multilineTextAlignment(.leading)
      .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
  }
}
