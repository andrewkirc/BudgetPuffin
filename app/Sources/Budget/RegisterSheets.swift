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
          Button(
            "Use \(register.suggested.usd)"
              + (register.fromPlan ? " from your plan" : ", from this period’s spending")
          ) {
            amount = raw(register.suggested)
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
        Text("What if?").font(.editorial(27))
        Spacer()
        Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
          .buttonStyle(.borderedProminent)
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
            Button("Cover everything, \(register.coverAll.usd)\(plan.buffer > 0 ? " more" : "")") {
              amount = raw(plan.buffer + register.coverAll)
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
          Text("Go to date").font(.editorial(27))
          Spacer()
          Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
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
          Text("Show in list").frame(maxWidth: .infinity)
        }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
      }.controlSize(.large).padding(20)
    }.onAppear {
      date = min(register.end, max(register.start, start))
      ready = true
    }
    #if os(macOS)
      .frame(width: 380, height: 520)
    #else
      .presentationDetents([.large])
    #endif
  }
}
