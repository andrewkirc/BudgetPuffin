// SPDX-License-Identifier: MPL-2.0
import Foundation

@main struct RecurringChecks {
  static func main() throws {
    verifyNewTransferRivalsOnRescan()
    verifyLiveTransferNotes()
    verifySplitReviewIdentity()
    verifyExplicitMatchBeforeTransfers()
    verifyFlaggedBillAndSeparateTransfer()
    verifyConfirmedDestinationWins()
    verifyPayrollCollisions()
    verifyCheckingBeforeOtherTransfers()
    verifyExcludedDrawOnRescan()
    verifyEqualSplitSchedules()
    verifyLoanWithWeakSavings()
    verifyBankFirstFixture()
    verifyCadencesStalePendingRefundsAndTransfers()
    verifyMidMonthLinkedAndNoDoubleCounting()
    try verifyManualUnlinkedEarlierThisMonth()
    verifyCardPayoffEditableAndExclusion()
    verifyAddAnotherBankAndNoOverwrite()
    verifyFarFutureSharedCardsAndOverflowProtection()
    verifyNormalizedNameReconciliationAndControls()
    verifyReviewSurvivesBackAndRescan()
    verifyReviewCarryoverWithNewBankAndChangedDetection()
    verifyAmbiguousReviewCarryover()
    verifyReclassifiedPaymentIsNotCountedTwice()
    verifyInvestmentTransfers()
    try verifyLoanRepaymentsAndDraws()
    verifyMultipleChecking()
    verifyLoanFromSecondChecking()
    verifySavingsTransferRecovery()
    print("Recurring payment detection, savings transfers, review application, midmonth and overflow checks passed")
  }

  static func makeDate(_ year: Int, _ month: Int, _ day: Int) -> Date {
    cal.date(from: DateComponents(year: year, month: month, day: day))!
  }

  // The fixture uses June 1, 2026 as day 1 and May 31 as day 0.
  static func juneDay(_ offset: Int) -> Date {
    makeDate(2026, 6, 1).plus(offset - 1)
  }

  static func tx(
    _ id: String,
    account: String,
    date: Date,
    name: String,
    amount: Int,
    pending: Bool = false,
    payment: Bool = false
  ) -> BankTransaction {
    BankTransaction(
      id: id, account: account, date: date, name: name,
      amount: amount, pending: pending, payment: payment)
  }

  static func bankFirstHistory(
    includeSave: Bool = true,
    includeCoast: Bool = true,
    includeTravel: Bool = false,
    short: Bool = false
  ) -> [BankTransaction] {
    var rows = [BankTransaction]()
    var seq = 0
    func add(
      _ account: String, _ name: String, _ days: [Int], _ amounts: [Int], payment: Bool = false
    ) {
      let minDay = short ? -19 : -89
      for (i, d) in days.enumerated() where d >= minDay {
        seq += 1
        rows.append(
          tx(
            "\(account)-\(seq)", account: account, date: juneDay(d), name: name,
            amount: amounts[i % amounts.count], payment: payment))
      }
    }
    add("bank", "Harbor Studio payroll", [-79, -65, -51, -37, -23, -9], [250_000])
    add("bank", "Cedar Hill rent", [-59, -29], [-160_000])
    add("bank", "Auto loan", [-75, -44, -14], [-35_500])
    add("bank", "City Electric", [-82, -51, -21], [-10_100, -12_200, -11_000])
    add("bank", "Fiber internet", [-69, -38, -8], [-6_500])
    add("bank", "Savings transfer", [-85, -54, -24], [-30_000])
    if includeSave {
      add("save", "From checking", [-85, -54, -24], [30_000])
    }
    add("bank", "Card payment", [-80, -49, -19], [-56_200, -79_500, -58_400])
    if includeCoast {
      add("card", "Payment received", [-80, -49, -19], [56_200, 79_500, 58_400], payment: true)
      add("card", "Harbor Gym", [-66, -35, -5], [-4_400])
      add("card", "Corner bookstore", [-46], [-3_200])
    }
    if includeTravel {
      add("travel", "Soundwave Music", [-77, -46, -16], [-1_299])
      add("travel", "Payment received", [-72, -41, -11], [1_299], payment: true)
    }
    add("bank", "Public market", [-50, -31, -5], [-1_893, -6_240, -2_300])
    add("bank", "Dinner reimbursement", [-12], [3_800])
    return rows
  }

  static func makeBankFirstPlan(
    includeCoast: Bool = true,
    includeTravel: Bool = false
  ) -> (plan: Plan, coast: Card, travel: Card?) {
    let today = juneDay(1)
    var p = Plan.personal(on: today)
    let coast = p.saveCard(.primary, name: "Coast rewards")!
    let travel = includeTravel ? p.saveCard(name: "Travel card")! : nil
    let bankAcc = BankAccount(
      id: "bank", name: "North Bay · Everyday checking", currency: "USD",
      balance: 308_000, available: nil, updated: today)
    let saveAcc = BankAccount(
      id: "save", name: "North Bay · Rainy day savings", currency: "USD",
      balance: 814_560, available: nil, updated: today)
    let coastAcc = BankAccount(
      id: "card", name: "Coastline · Coast rewards", currency: "USD",
      balance: -64_000, available: nil, updated: today)
    let travelAcc = BankAccount(
      id: "travel", name: "Juniper · Travel card", currency: "USD",
      balance: 0, available: nil, updated: today)
    p.feed.linked = true
    p.feed.accounts =
      [bankAcc, saveAcc] + (includeCoast ? [coastAcc] : [])
      + (includeTravel ? [travelAcc] : [])
    var mapping: [String: BankDestination] = ["bank": .checking]
    if includeCoast { mapping["card"] = .card(coast) }
    if let travel { mapping["travel"] = .card(travel) }
    precondition(p.mapBank(mapping))
    if includeCoast {
      let hold = tx(
        "hold-1", account: "card", date: today, name: "Coffee shop", amount: -4_000, pending: true)
      p.receiveBank(
        BankBatch(accounts: p.feed.accounts, transactions: [hold]),
        window: DateInterval(start: p.periodStart, end: today), now: today)
      precondition(p.posted(coast) == 64_000 && p.pending(coast) == 4_000)
    }
    return (p, coast, travel)
  }

  static func splitPlan() -> Plan {
    var (plan, _, _) = makeBankFirstPlan(includeCoast: false)
    for id in ["joint", "loan", "second"] {
      plan.feed.accounts.append(
        BankAccount(id: id, name: id, currency: "USD", balance: 0, available: nil, updated: plan.today))
    }
    precondition(plan.mapBank(["bank": .checking, "joint": .checking]))
    plan.feed.setLoans(["loan"])
    return plan
  }

  static func series(
    _ account: String, _ name: String, _ amount: Int, _ days: [Int] = [-74, -44, -14]
  ) -> [BankTransaction] {
    days.map {
      tx("\(account)-\(name)-\($0)", account: account, date: juneDay($0), name: name, amount: amount)
    }
  }

  // Synthetic loan: a generic "Online transfer" both funds savings and repays the
  // loan, and a monthly draw from a credit line lands in checking.
  static func verifyLoanRepaymentsAndDraws() throws {
    var (plan, _, _) = makeBankFirstPlan(includeCoast: false)
    let today = juneDay(1)
    plan.feed.accounts.append(
      BankAccount(
        id: "loan", name: "Juniper Lending · Auto loan", currency: "USD",
        balance: -1_250_000, available: nil, updated: today))
    var rows = [BankTransaction]()
    func add(_ account: String, _ name: String, _ days: [Int], _ amount: Int) {
      for d in days {
        rows.append(
          tx("\(account)-\(rows.count)", account: account, date: juneDay(d), name: name,
            amount: amount))
      }
    }
    add("bank", "Harbor Studio payroll", [-79, -65, -51, -37, -23, -9], 250_000)
    add("bank", "Online transfer", [-85, -54, -24], -30_000)
    add("save", "From checking", [-85, -54, -24], 30_000)
    add("bank", "Online transfer", [-75, -44, -14], -35_500)
    add("loan", "Payment received", [-74, -43, -13], 35_500)
    add("loan", "Interest accrued", [-60, -30], -6_050)
    add("bank", "Juniper Lending advance", [-70, -40, -10], 50_000)
    add("loan", "Advance", [-70, -40, -10], -50_000)

    // Without the loan, the repayments look like uncertain transfers and the draws
    // look like income.
    let before = plan.paymentSuggestions(from: rows, savings: ["save"])
    precondition(
      before.contains { $0.kind == .income && $0.name == "Juniper Lending advance" })
    precondition(
      !before.contains { $0.kind == .bill && $0.amount == 35_500 && $0.included })

    plan.feed.setLoans(["loan", "bank"])
    precondition(plan.feed.loans == ["loan"])
    let found = plan.paymentSuggestions(from: rows, savings: ["save"])
    let transfers = found.filter { $0.name == "Online transfer" }
    precondition(transfers.count == 2)
    let repayment = transfers.first { $0.kind == .bill }!
    precondition(repayment.note?.contains("Auto loan") == true)
    precondition(
      repayment.amount == 35_500 && repayment.included && !repayment.uncertain
        && repayment.frequency == .monthly && repayment.history.count == 3
        && repayment.history.allSatisfy { $0.account == "bank" })
    let savings = transfers.first { $0.kind == .savings }!
    precondition(savings.amount == 30_000 && savings.history.count == 3)
    precondition(!found.contains { $0.name.contains("Juniper") })
    precondition(!found.contains { $0.history.contains { $0.account == "loan" } })
    precondition(found.contains { $0.kind == .income && $0.name == "Harbor Studio payroll" })

    // Applying adds one bill. The loan balance never reaches checking or the budget.
    let checkingBefore = plan.currentChecking
    plan.applyReviewedPayments(found)
    let loanBills = plan.schedules.filter { $0.rule.amount == -35_500 }
    precondition(loanBills.count == 1 && loanBills[0].rule.frequency == .monthly)
    precondition(!plan.schedules.contains { $0.rule.amount == 50_000 })
    precondition(plan.currentChecking == checkingBefore && plan.checking == 308_000)
    precondition(plan.feed.mapping["loan"] == nil && plan.cardBalances.isEmpty)

    var unaffected = plan
    unaffected.feed.setLoans([])
    precondition(plan.automaticBudget != nil && unaffected.automaticBudget == plan.automaticBudget)

    // Mapping the account elsewhere drops the loan choice. Old saves decode empty.
    var remapped = plan
    precondition(remapped.mapBank(["bank": .checking, "loan": .card(.primary)]))
    precondition(remapped.feed.loans.isEmpty)
    var object =
      try JSONSerialization.jsonObject(with: JSONEncoder().encode(plan)) as! [String: Any]
    var feed = object["feed"] as! [String: Any]
    precondition(feed["loanAccounts"] != nil)
    feed.removeValue(forKey: "loanAccounts")
    object["feed"] = feed
    let old = try JSONDecoder().decode(
      Plan.self, from: JSONSerialization.data(withJSONObject: object))
    precondition(old.feed.loans.isEmpty && old.feed.mapping == plan.feed.mapping)
    var reloaded = try JSONDecoder().decode(Plan.self, from: JSONEncoder().encode(plan))
    precondition(reloaded.feed.loans == ["loan"])
    reloaded.feed.disconnect()
    precondition(reloaded.feed.loans.isEmpty)
  }

  // A second checking account joins the first. Synthetic history only.
  static func verifyMultipleChecking() {
    var (plan, _, _) = makeBankFirstPlan()
    let joint = BankAccount(
      id: "joint", name: "Harbor CU · Joint checking", currency: "USD", balance: 90_000,
      available: nil, updated: juneDay(1))
    plan.feed.accounts.append(joint)
    var mapping = plan.feed.mapping
    mapping["joint"] = .checking
    precondition(plan.mapBank(mapping) && plan.checking == 398_000)

    var rows = bankFirstHistory()
    var seq = 0
    func add(
      _ account: String, _ name: String, _ days: [Int], _ amount: Int, payment: Bool = false
    ) {
      for day in days {
        seq += 1
        rows.append(
          tx("m\(seq)", account: account, date: juneDay(day), name: name, amount: amount,
            payment: payment))
      }
    }
    // The paycheck is split between the two accounts on the same days.
    add("joint", "Harbor Studio payroll", [-79, -65, -51, -37, -23, -9], 50_000)
    // A monthly move between them must not look like a bill or income.
    add("bank", "Online transfer to checking", [-70, -40, -10], -20_000)
    add("joint", "Transfer from checking", [-70, -40, -10], 20_000)
    // The joint account pays a bill and a card payment.
    add("joint", "Water utility", [-80, -50, -20], -4_000)
    add("joint", "Card payment", [-3], -12_000)
    add("card", "Payment received", [-3], 12_000, payment: true)

    let found = plan.paymentSuggestions(from: rows, savings: ["save"])
    let payroll = found.filter { $0.name == "Harbor Studio payroll" }
    precondition(payroll.count == 2 && payroll.allSatisfy { $0.kind == .income })
    precondition(Set(payroll.map(\.amount)) == [250_000, 50_000])
    precondition(payroll.allSatisfy { $0.frequency == .biweekly && $0.history.count == 6 })
    let water = found.first { $0.name == "Water utility" }
    precondition(water?.kind == .bill && water?.amount == 4_000 && water?.frequency == .monthly)
    let moved = Set(rows.filter { $0.name.contains("transfer") || $0.name.contains("Transfer") }
      .filter { $0.account == "joint" || $0.name == "Online transfer to checking" }.map(\.id))
    precondition(moved.count == 6)
    precondition(!found.contains { item in item.history.contains { moved.contains($0.id) } })
    let jointPayment = rows.first { $0.account == "joint" && $0.name == "Card payment" }!
    precondition(
      !found.contains { $0.kind != .payoff && $0.history.contains { $0.id == jointPayment.id } })
    // The first account's own suggestions are unchanged.
    let rent = found.first { $0.name == "Cedar Hill rent" }
    precondition(rent?.amount == 160_000 && rent?.frequency == .monthly)

    // Applying the split paycheck makes two schedules. When this period's two
    // deposits post, each counts once against its own schedule.
    plan.applyReviewedPayments(payroll)
    let pay = plan.schedules.filter { $0.rule.name == "Harbor Studio payroll" }
    precondition(pay.count == 2 && Set(pay.map(\.rule.amount)) == [250_000, 50_000])
    precondition(plan.automaticBudget!.income == 600_000)
    plan.today = juneDay(6)
    plan.receiveTransactions(
      [
        tx("d1", account: "bank", date: juneDay(5), name: "Harbor Studio payroll", amount: 250_000),
        tx("d2", account: "joint", date: juneDay(5), name: "Harbor Studio payroll", amount: 50_000),
      ], for: .checking)
    let paid = plan.automaticBudget!
    precondition(paid.income == 600_000 && plan.overdueCash.isEmpty)
  }

  // Integration of a loan with several checking accounts. A repayment from the
  // second account is one bill, and a move between checking accounts is neither
  // a loan payment, a bill nor income. Synthetic history only.
  static func verifyLoanFromSecondChecking() {
    var (plan, _, _) = makeBankFirstPlan(includeCoast: false)
    let today = juneDay(1)
    plan.feed.accounts += [
      BankAccount(
        id: "joint", name: "Harbor CU · Joint checking", currency: "USD", balance: 90_000,
        available: nil, updated: today),
      BankAccount(
        id: "loan", name: "Juniper Lending · Auto loan", currency: "USD",
        balance: -1_250_000, available: nil, updated: today),
    ]
    var mapping = plan.feed.mapping
    mapping["joint"] = .checking
    precondition(plan.mapBank(mapping))
    plan.feed.setLoans(["loan"])
    precondition(plan.feed.loans == ["loan"] && plan.feed.checkingIDs.contains("joint"))

    var rows = [BankTransaction]()
    var seq = 0
    func add(_ account: String, _ name: String, _ days: [Int], _ amount: Int) {
      for day in days {
        seq += 1
        rows.append(
          tx("x\(seq)", account: account, date: juneDay(day), name: name, amount: amount))
      }
    }
    add("bank", "Harbor Studio payroll", [-79, -65, -51, -37, -23, -9], 250_000)
    add("joint", "Online transfer", [-75, -44, -14], -35_500)
    add("loan", "Payment received", [-74, -43, -13], 35_500)
    add("bank", "Online transfer to checking", [-70, -40, -10], -20_000)
    add("joint", "Transfer from checking", [-70, -40, -10], 20_000)

    let found = plan.paymentSuggestions(from: rows)
    let repayment = found.filter { $0.kind == .bill && $0.amount == 35_500 }
    precondition(
      repayment.count == 1 && repayment[0].included && !repayment[0].uncertain
        && repayment[0].history.count == 3
        && repayment[0].history.allSatisfy { $0.account == "joint" })
    precondition(!found.contains { $0.history.contains { $0.account == "loan" } })
    precondition(!found.contains { $0.amount == 20_000 })
    precondition(found.contains { $0.kind == .income && $0.name == "Harbor Studio payroll" })
  }

  static func verifyBankFirstFixture() {
    // Regular scenario: checking + savings + Coast rewards card
    let (plan, coast, _) = makeBankFirstPlan()
    let history = bankFirstHistory()
    let found = plan.paymentSuggestions(from: history, savings: ["save"])

    func item(_ name: String) -> PaymentSuggestion? {
      found.first { $0.name == name }
    }

    let payroll = item("Harbor Studio payroll")!
    precondition(
      payroll.kind == .income && payroll.amount == 250_000 && payroll.frequency == .biweekly
        && payroll.date == juneDay(5) && payroll.included && !payroll.uncertain
        && payroll.history.count == 6 && !payroll.variable)

    let rent = item("Cedar Hill rent")!
    precondition(
      rent.kind == .bill && rent.amount == 160_000 && rent.frequency == .monthly
        && rent.date == juneDay(2) && rent.included && !rent.uncertain)

    let autoLoan = item("Auto loan")!
    precondition(
      autoLoan.kind == .bill && autoLoan.amount == 35_500 && autoLoan.frequency == .monthly
        && autoLoan.date == juneDay(17) && autoLoan.included)

    let electric = item("City Electric")!
    precondition(
      electric.kind == .bill && electric.amount == 11_100 && electric.frequency == .monthly
        && electric.date == juneDay(10) && electric.included && electric.variable)

    let internet = item("Fiber internet")!
    precondition(
      internet.kind == .bill && internet.amount == 6_500 && internet.frequency == .monthly
        && internet.date == juneDay(23) && internet.included)

    let savings = item("Savings transfer")!
    precondition(
      savings.kind == .savings && savings.amount == 30_000 && savings.frequency == .monthly
        && savings.date == juneDay(7) && savings.included && !savings.uncertain)

    let gym = item("Harbor Gym")!
    precondition(
      gym.kind == .reserve && gym.amount == 4_400 && gym.frequency == .monthly
        && gym.date == juneDay(26) && gym.card == coast && gym.included)

    let payoff = item("Coast rewards payment")!
    precondition(
      payoff.kind == .payoff && payoff.amount == 68_000 && payoff.frequency == .once
        && payoff.date == juneDay(12) && payoff.card == coast && payoff.included
        && !payoff.uncertain && payoff.history.count == 3)

    // Exclusions: linked card payment, savings credit, one-offs, irregular shopping
    precondition(item("Card payment") == nil)
    precondition(item("From checking") == nil)
    precondition(item("Payment received") == nil)
    precondition(item("Corner bookstore") == nil)
    precondition(item("Public market") == nil)
    precondition(item("Dinner reimbursement") == nil)
    precondition(found.count == 8)

    // Apply all reviewed items
    var applied = plan
    applied.applyReviewedPayments(found)
    precondition(applied.schedules.count == 6)  // 1 income + 4 bills + 1 savings; no duplicate payoff
    precondition(applied.rules.count == 1 && applied.rules[0].name == "Harbor Gym")
    precondition(applied.paymentDay[coast] == 12 && !applied.manualSchedules.contains(coast))
    precondition(
      applied.schedules.first { $0.rule.name == "Harbor Studio payroll" }!.rule.amount == 250_000)
    precondition(
      applied.schedules.first { $0.rule.name == "Savings transfer" }!.rule.amount == -30_000)
    precondition(
      applied.schedules.first { $0.rule.name == "Cedar Hill rent" }!.rule.amount == -160_000)
    precondition(
      applied.liveFlows.contains {
        $0.name == "Coast rewards · estimated payment" && $0.date == juneDay(12)
          && $0.amount == -68_000
      })
    // Card payoffs affect checking only.
    let juneEstimate = applied.automaticBudget!
    precondition(
      juneEstimate.income == 500_000 && juneEstimate.bills == 243_100
        && juneEstimate.planned == 4_400 && juneEstimate.spending == 4_000
        && juneEstimate.remaining == 248_500)

    // Unselected credit card: checking card payment becomes uncertain & excluded bill, no payoff
    let (noCardPlan, _, _) = makeBankFirstPlan(includeCoast: false)
    let noCardFound = noCardPlan.paymentSuggestions(
      from: bankFirstHistory(includeCoast: false), savings: ["save"])
    let unlinkedPay = noCardFound.first { $0.name == "Card payment" }!
    precondition(
      unlinkedPay.kind == .bill && unlinkedPay.amount == 64_700 && unlinkedPay.frequency == .monthly
        && unlinkedPay.date == juneDay(12) && !unlinkedPay.included && unlinkedPay.uncertain
        && unlinkedPay.variable)
    precondition(noCardFound.allSatisfy { $0.kind != .payoff })

    // Short 20-day history: lone payroll is excluded & uncertain until manually confirmed
    let shortFound = plan.paymentSuggestions(from: bankFirstHistory(short: true), savings: ["save"])
    let lonePay = shortFound.first { $0.kind == .income }!
    precondition(
      lonePay.name == "Harbor Studio payroll" && lonePay.amount == 250_000
        && lonePay.frequency == .biweekly && lonePay.needsDates && !lonePay.included && lonePay.uncertain
        && lonePay.history.count == 1 && lonePay.date >= plan.today)
    var unconfirmed = plan
    unconfirmed.applyReviewedPayments(shortFound)
    precondition(unconfirmed.schedules.isEmpty)
    // Even if someone flips included without clearing uncertain on income, do not apply it.
    var stillUncertain = lonePay
    stillUncertain.included = true
    unconfirmed.applyReviewedPayments([stillUncertain])
    precondition(unconfirmed.schedules.isEmpty)
    // Confirming with explicit date and cadence applies cleanly.
    var confirmed = lonePay
    confirmed.included = true
    confirmed.uncertain = false
    confirmed.date = juneDay(5)
    confirmed.frequency = .biweekly
    unconfirmed.applyReviewedPayments([confirmed])
    precondition(
      unconfirmed.schedules.count == 1 && unconfirmed.schedules[0].rule.start == juneDay(5)
        && unconfirmed.schedules[0].rule.frequency == .biweekly)
  }

  static func verifyCadencesStalePendingRefundsAndTransfers() {
    let today = makeDate(2027, 3, 15)  // Non-leap 2027 to test Feb 28 month-end
    var p = Plan.personal(on: today)
    let card = p.saveCard(.primary, name: "Everyday")!
    let checkingAcc = BankAccount(
      id: "chk", name: "Checking", currency: "USD", balance: 400_000, available: nil, updated: today
    )
    let cardAcc = BankAccount(
      id: "crd", name: "Everyday", currency: "USD", balance: -25_000, available: nil, updated: today
    )
    p.feed.linked = true
    p.feed.accounts = [checkingAcc, cardAcc]
    precondition(p.mapBank(["chk": .checking, "crd": .card(card)]))

    var rows = [BankTransaction]()
    // Weekly with 1-day holiday shift (Mar 11 Thu instead of Mar 12 Fri -> next Fri Mar 19)
    rows += [
      tx("w1", account: "chk", date: makeDate(2027, 2, 19), name: "Childcare", amount: -15_000),
      tx("w2", account: "chk", date: makeDate(2027, 2, 26), name: "Childcare", amount: -15_000),
      tx("w3", account: "chk", date: makeDate(2027, 3, 5), name: "Childcare", amount: -15_000),
      tx("w4", account: "chk", date: makeDate(2027, 3, 11), name: "Childcare", amount: -15_000),
    ]
    // Monthly across non-leap February month-end (Jan 31 -> Feb 28 -> next Mar 31)
    rows += [
      tx(
        "m1", account: "chk", date: makeDate(2027, 1, 31), name: "Month End Rent", amount: -180_000),
      tx(
        "m2", account: "chk", date: makeDate(2027, 2, 28), name: "Month End Rent", amount: -180_000),
    ]
    // Noisy processor suffixes group together; "Auto loan 1" and "Auto loan 2" stay distinct
    rows += [
      tx(
        "n1", account: "chk", date: makeDate(2027, 1, 20), name: "CITY ELECTRIC #1042",
        amount: -9_000),
      tx(
        "n2", account: "chk", date: makeDate(2027, 2, 20), name: "CITY ELECTRIC #8891",
        amount: -11_000),
      tx("a1", account: "chk", date: makeDate(2027, 1, 22), name: "Auto loan 1", amount: -25_000),
      tx("a2", account: "chk", date: makeDate(2027, 2, 22), name: "Auto loan 1", amount: -25_000),
      tx("b1", account: "chk", date: makeDate(2027, 1, 24), name: "Auto loan 2", amount: -32_000),
      tx("b2", account: "chk", date: makeDate(2027, 2, 24), name: "Auto loan 2", amount: -32_000),
    ]
    // Utility with "autopay" in name remains regular included bill (not card payment)
    rows += [
      tx(
        "u1", account: "chk", date: makeDate(2027, 1, 18), name: "Water Utility Autopay",
        amount: -5_000),
      tx(
        "u2", account: "chk", date: makeDate(2027, 2, 18), name: "Water Utility Autopay",
        amount: -5_000),
    ]
    // Stale series: stopped weekly, stopped monthly, stale lone payroll (60 days old)
    rows += [
      tx("sw1", account: "chk", date: makeDate(2027, 1, 8), name: "Old Meal Kit", amount: -7_000),
      tx("sw2", account: "chk", date: makeDate(2027, 1, 15), name: "Old Meal Kit", amount: -7_000),
      tx("sw3", account: "chk", date: makeDate(2027, 1, 22), name: "Old Meal Kit", amount: -7_000),
      tx(
        "sm1", account: "chk", date: makeDate(2027, 1, 2), name: "Cancelled Stream", amount: -1_500),
      tx(
        "sm2", account: "chk", date: makeDate(2027, 2, 2), name: "Cancelled Stream", amount: -1_500),
      tx(
        "sp1", account: "chk", date: makeDate(2027, 1, 10), name: "Old Corp Payroll",
        amount: 220_000),
    ]
    // Drifting non-monthly (every 27 days) & drifting 6-day series rejected
    rows += [
      tx("d1", account: "chk", date: makeDate(2026, 12, 20), name: "Drift Shop", amount: -4_000),
      tx("d2", account: "chk", date: makeDate(2027, 1, 16), name: "Drift Shop", amount: -4_000),
      tx("d3", account: "chk", date: makeDate(2027, 2, 12), name: "Drift Shop", amount: -4_000),
      tx("d4", account: "chk", date: makeDate(2027, 3, 11), name: "Drift Shop", amount: -4_000),
      tx("dw1", account: "chk", date: makeDate(2027, 2, 22), name: "Cafe Six", amount: -800),
      tx("dw2", account: "chk", date: makeDate(2027, 2, 28), name: "Cafe Six", amount: -800),
      tx("dw3", account: "chk", date: makeDate(2027, 3, 6), name: "Cafe Six", amount: -800),
      tx("dw4", account: "chk", date: makeDate(2027, 3, 12), name: "Cafe Six", amount: -800),
    ]
    // Pending excluded from recurring (1 posted + 1 pending != recurring; pending payroll excluded)
    rows += [
      tx(
        "p1", account: "chk", date: makeDate(2027, 2, 15), name: "Pending Only Bill", amount: -4_500
      ),
      tx(
        "p2", account: "chk", date: makeDate(2027, 3, 15), name: "Pending Only Bill",
        amount: -4_500, pending: true),
      tx(
        "pp1", account: "chk", date: makeDate(2027, 3, 14), name: "Pending Payroll",
        amount: 180_000, pending: true),
    ]
    // Refunds:
    // - Card purchase refunded once -> only 1 net purchase -> not recurring
    // - Card double-billed + refunded once -> net monthly recurring STILL detected
    // - Explicit monthly checking "Refund" -> not income
    rows += [
      tx("r1", account: "crd", date: makeDate(2027, 1, 25), name: "Widget Store", amount: -5_000),
      tx(
        "r2", account: "crd", date: makeDate(2027, 1, 27), name: "Refund Widget Store",
        amount: 5_000),
      tx("r3", account: "crd", date: makeDate(2027, 2, 25), name: "Widget Store", amount: -5_000),
      tx("g1", account: "crd", date: makeDate(2027, 1, 26), name: "Cloud Storage", amount: -999),
      tx("g2", account: "crd", date: makeDate(2027, 2, 26), name: "Cloud Storage", amount: -999),
      tx("g3", account: "crd", date: makeDate(2027, 2, 26), name: "Cloud Storage", amount: -999),
      tx("g4", account: "crd", date: makeDate(2027, 2, 28), name: "Cloud Storage", amount: 999),
      tx("cr1", account: "chk", date: makeDate(2027, 1, 28), name: "Store Refund", amount: 2_500),
      tx("cr2", account: "chk", date: makeDate(2027, 2, 28), name: "Store Refund", amount: 2_500),
    ]
    // Transfers:
    // - Mixed "Online Transfer": 19th matched to savings (with 2-day ACH lag) + 27th unmatched external
    // - Transfer FROM savings TO checking -> excluded from income
    // - Outgoing ambiguous "Zelle" -> uncertain & excluded; "Zelle Rent" -> included bill
    // - Incoming ambiguous "Online Transfer" & "Zelle" -> excluded from income
    rows += [
      tx(
        "ts1", account: "chk", date: makeDate(2027, 1, 19), name: "Online Transfer", amount: -40_000
      ),
      tx("ts1s", account: "sav", date: makeDate(2027, 1, 21), name: "ACH Credit", amount: 40_000),
      tx(
        "ts2", account: "chk", date: makeDate(2027, 2, 19), name: "Online Transfer", amount: -40_000
      ),
      tx("ts2s", account: "sav", date: makeDate(2027, 2, 21), name: "ACH Credit", amount: 40_000),
      tx(
        "tu1", account: "chk", date: makeDate(2027, 1, 27), name: "Online Transfer", amount: -12_000
      ),
      tx(
        "tu2", account: "chk", date: makeDate(2027, 2, 27), name: "Online Transfer", amount: -12_000
      ),
      tx(
        "sf1", account: "sav", date: makeDate(2027, 1, 18), name: "Transfer to Checking",
        amount: -50_000),
      tx(
        "sf1c", account: "chk", date: makeDate(2027, 1, 18), name: "Deposit From Savings",
        amount: 50_000),
      tx(
        "sf2", account: "sav", date: makeDate(2027, 2, 18), name: "Transfer to Checking",
        amount: -50_000),
      tx(
        "sf2c", account: "chk", date: makeDate(2027, 2, 18), name: "Deposit From Savings",
        amount: 50_000),
      tx("zo1", account: "chk", date: makeDate(2027, 1, 21), name: "Zelle Alex", amount: -15_000),
      tx("zo2", account: "chk", date: makeDate(2027, 2, 21), name: "Zelle Alex", amount: -15_000),
      tx("zr1", account: "chk", date: makeDate(2027, 1, 23), name: "Zelle Rent", amount: -95_000),
      tx("zr2", account: "chk", date: makeDate(2027, 2, 23), name: "Zelle Rent", amount: -95_000),
      tx("zi1", account: "chk", date: makeDate(2027, 1, 20), name: "Zelle Mom", amount: 30_000),
      tx("zi2", account: "chk", date: makeDate(2027, 2, 20), name: "Zelle Mom", amount: 30_000),
    ]
    // Pending card charge on today (Mar 15) advances monthly reserve to Apr 15;
    // Pending checking bill on today (Mar 15) stays scheduled on Mar 15.
    rows += [
      tx("cp1", account: "crd", date: makeDate(2027, 1, 15), name: "Gym Pro", amount: -6_000),
      tx("cp2", account: "crd", date: makeDate(2027, 2, 15), name: "Gym Pro", amount: -6_000),
      tx(
        "cp3", account: "crd", date: makeDate(2027, 3, 15), name: "Gym Pro", amount: -6_000,
        pending: true),
      tx("cb1", account: "chk", date: makeDate(2027, 1, 15), name: "Gas Bill", amount: -7_500),
      tx("cb2", account: "chk", date: makeDate(2027, 2, 15), name: "Gas Bill", amount: -7_500),
      tx(
        "cb3", account: "chk", date: makeDate(2027, 3, 15), name: "Gas Bill", amount: -7_500,
        pending: true),
    ]

    let found = p.paymentSuggestions(from: rows, savings: ["sav"])
    func item(_ name: String, kind: PaymentKind? = nil) -> PaymentSuggestion? {
      found.first { $0.name == name && (kind == nil || $0.kind == kind) }
    }

    let childcare = item("Childcare")!
    precondition(
      childcare.kind == .bill && childcare.frequency == .weekly
        && childcare.date == makeDate(2027, 3, 19) && childcare.included)

    let monthEndRent = item("Month End Rent")!
    precondition(
      monthEndRent.kind == .bill && monthEndRent.frequency == .monthly
        && monthEndRent.date == makeDate(2027, 3, 31))

    let cityElectric = item("City Electric")!
    precondition(cityElectric.amount == 10_000 && cityElectric.variable && cityElectric.included)
    precondition(item("Auto loan 1")?.amount == 25_000 && item("Auto loan 2")?.amount == 32_000)
    precondition(item("Water Utility Autopay")?.included == true)

    // Stale, drifting, pending-only, refunded-out, and incoming transfers all omitted
    for omitted in [
      "Old Meal Kit", "Cancelled Stream", "Old Corp Payroll", "Drift Shop", "Cafe Six",
      "Pending Only Bill", "Pending Payroll", "Widget Store", "Store Refund",
      "Deposit From Savings", "Zelle Mom", "ACH Credit",
    ] {
      precondition(!found.contains { $0.name == omitted }, "Should omit \(omitted)")
    }

    // Cloud Storage survived double-bill + refund
    let cloud = item("Cloud Storage")!
    precondition(cloud.kind == .reserve && cloud.amount == 999 && cloud.history.count == 2)

    // Mixed Online Transfer split cleanly into confirmed savings (19th) + ambiguous bill (27th)
    let savedTransfer = item("Online Transfer", kind: .savings)!
    precondition(
      savedTransfer.amount == 40_000 && savedTransfer.date == makeDate(2027, 3, 19)
        && savedTransfer.included && !savedTransfer.uncertain)
    let ambTransfer = item("Online Transfer", kind: .bill)!
    precondition(
      ambTransfer.amount == 12_000 && ambTransfer.date == makeDate(2027, 3, 27)
        && !ambTransfer.included && ambTransfer.uncertain)

    let zelleAlex = item("Zelle Alex")!
    precondition(zelleAlex.kind == .bill && !zelleAlex.included && zelleAlex.uncertain)
    let zelleRent = item("Zelle Rent")!
    precondition(zelleRent.kind == .bill && zelleRent.included && !zelleRent.uncertain)

    // Pending card charge advances reserve past today (no double count); pending checking bill stays today
    let gymPro = item("Gym Pro")!
    precondition(
      gymPro.kind == .reserve && gymPro.date == makeDate(2027, 4, 15) && gymPro.history.count == 2)
    let gasBill = item("Gas Bill")!
    precondition(
      gasBill.kind == .bill && gasBill.date == makeDate(2027, 3, 15) && gasBill.history.count == 2)

    // Partial card history safeguard: linked card only has May 12 payment while checking has Mar/Apr/May 12
    let may13 = makeDate(2027, 5, 13)
    var partial = Plan.personal(on: may13)
    let partialCard = partial.saveCard(.primary, name: "Main Card")!
    partial.feed.linked = true
    partial.feed.accounts = [
      BankAccount(
        id: "c", name: "Checking", currency: "USD", balance: 100_000, available: nil, updated: may13
      ),
      BankAccount(
        id: "k", name: "Main Card", currency: "USD", balance: -10_000, available: nil,
        updated: may13),
    ]
    precondition(partial.mapBank(["c": .checking, "k": .card(partialCard)]))
    let partialHistory = [
      tx("p1", account: "c", date: makeDate(2027, 3, 12), name: "Card payment", amount: -30_000),
      tx("p2", account: "c", date: makeDate(2027, 4, 12), name: "Card payment", amount: -35_000),
      tx("p3", account: "c", date: makeDate(2027, 5, 12), name: "Card payment", amount: -40_000),
      tx(
        "k3", account: "k", date: makeDate(2027, 5, 12), name: "Payment received", amount: 40_000,
        payment: true),
    ]
    let partialFound = partial.paymentSuggestions(from: partialHistory)
    precondition(!partialFound.contains { $0.kind == .bill && $0.name == "Card payment" })
    precondition(partialFound.contains { $0.kind == .payoff && $0.card == partialCard })
  }

  static func verifyMidMonthLinkedAndNoDoubleCounting() {
    // Exact OnboardingChecks Dec 18 mid-month scenario
    var plan = Plan.personal(on: snapshot)  // Dec 18, 2026; periodStart = Dec 1, end = Dec 31
    let card = plan.saveCard(.primary, name: "Rewards")!
    let checking = BankAccount(
      id: "checking", name: "Everyday", currency: "USD", balance: 550_000, available: nil,
      updated: snapshot)
    let cardAccount = BankAccount(
      id: "card", name: "Rewards", currency: "USD", balance: -4_400, available: nil,
      updated: snapshot)
    plan.feed.linked = true
    plan.feed.accounts = [checking, cardAccount]
    precondition(plan.mapBank(["checking": .checking, "card": .card(card)]))

    let history = [
      tx(
        "pay-10", account: "checking", date: makeDate(2026, 10, 1), name: "Payroll", amount: 200_000
      ),
      tx(
        "pay-11", account: "checking", date: makeDate(2026, 11, 1), name: "Payroll", amount: 200_000
      ),
      tx(
        "pay-12", account: "checking", date: makeDate(2026, 12, 1), name: "Payroll", amount: 200_000
      ),
      tx(
        "rent-10", account: "checking", date: makeDate(2026, 10, 20), name: "Rent", amount: -85_000),
      tx(
        "rent-11", account: "checking", date: makeDate(2026, 11, 20), name: "Rent", amount: -85_000),
      tx(
        "cof-12", account: "checking", date: makeDate(2026, 12, 15), name: "Coffee", amount: -1_200),
      tx(
        "gym-10", account: "card", date: makeDate(2026, 10, 5), name: "Harbor Gym", amount: -4_400),
      tx(
        "gym-11", account: "card", date: makeDate(2026, 11, 5), name: "Harbor Gym", amount: -4_400),
      tx(
        "gym-12", account: "card", date: makeDate(2026, 12, 5), name: "Harbor Gym", amount: -4_400),
      tx("mus-10", account: "card", date: makeDate(2026, 10, 22), name: "Music", amount: -1_299),
      tx("mus-11", account: "card", date: makeDate(2026, 11, 22), name: "Music", amount: -1_299),
    ]
    let batch = BankBatch(
      accounts: [checking, cardAccount],
      transactions: history.filter { $0.date >= plan.periodStart })
    plan.receiveBank(
      batch, window: DateInterval(start: plan.periodStart, end: snapshot), now: snapshot)

    let detected = plan.paymentSuggestions(from: history)
    let salary = detected.first { $0.kind == .income }!
    var rent = detected.first { $0.kind == .bill }!
    let gym = detected.first { $0.name == "Harbor Gym" }!
    let music = detected.first { $0.name == "Music" }!

    // Already posted Dec 1 payroll & Dec 5 gym advance to January; Dec 20 rent & Dec 22 music stay in December
    precondition(salary.date == makeDate(2027, 1, 1) && salary.frequency == .monthly)
    precondition(rent.date == makeDate(2026, 12, 20) && rent.frequency == .monthly)
    precondition(gym.kind == .reserve && gym.date == makeDate(2027, 1, 5))
    precondition(music.kind == .reserve && music.date == makeDate(2026, 12, 22))

    rent.amount = 86_000
    let trip = PaymentSuggestion(
      kind: .reserve, name: "Trip", amount: 13_500, date: day(12, 24), frequency: .once)
    let ignored = PaymentSuggestion(
      kind: .bill, name: "Cancelled", amount: 12_000, date: day(12, 21), frequency: .once,
      included: false)
    // Also test a user manually entering a past date (Dec 1) on a linked checking account
    let pastOnce = PaymentSuggestion(
      kind: .income, name: "Old Bonus", amount: 50_000, date: makeDate(2026, 12, 10),
      frequency: .once)
    var pastMonthly = salary
    pastMonthly.date = makeDate(2026, 12, 1)  // user picked Dec 1 on linked account!

    plan.applyReviewedPayments([pastMonthly, rent, gym, music, trip, ignored, pastOnce])
    precondition(plan.cashHistory.isEmpty)  // Linked checking never duplicates actuals in cashHistory
    precondition(plan.schedules.count == 2)  // Payroll + Rent (pastOnce & ignored excluded)
    let payrollSchedule = plan.schedules.first { $0.rule.name == "Payroll" }!
    precondition(payrollSchedule.rule.start == makeDate(2027, 1, 1))
    precondition(payrollSchedule.dates(through: plan.end).isEmpty)  // No duplicate Dec income!
    precondition(plan.rules.count == 3)  // Harbor Gym + Music + Trip
    // Harbor Gym already charged Dec 5 (in plan.spent), so December bookings only contain Music + Trip.
    precondition(plan.spent == 4_400)
    precondition(plan.bookings.map(\.name) == ["Music", "Trip"])
    precondition(plan.planned == 1_299 + 13_500)
    // Verify AutomaticBudget counts Dec 1 posted payroll once and does not double count Harbor Gym
    let decEstimate = plan.automaticBudget!
    precondition(
      decEstimate.income == 200_000 && decEstimate.bills == 86_000
        && decEstimate.planned == 14_799 && decEstimate.spending == 5_600
        && decEstimate.remaining == 93_601)

    // Roll into January: Harbor Gym and Payroll fire automatically
    plan.advance(to: makeDate(2027, 1, 1))
    precondition(plan.bookings.map(\.name) == ["Harbor Gym", "Music"])
    precondition(payrollSchedule.dates(through: plan.end) == [makeDate(2027, 1, 1)])

    // Posted-today transaction on linked checking advances repeating schedule past today
    var todayPosted = Plan.personal(on: snapshot)
    todayPosted.feed.linked = true
    todayPosted.feed.accounts = [checking]
    precondition(todayPosted.mapBank(["checking": .checking]))
    let payToday = tx(
      "pt", account: "checking", date: snapshot, name: "Biweekly Pay", amount: 150_000)
    todayPosted.receiveBank(
      BankBatch(accounts: [checking], transactions: [payToday]),
      window: DateInterval(start: todayPosted.periodStart, end: snapshot), now: snapshot)
    todayPosted.applyReviewedPayments([
      PaymentSuggestion(
        kind: .income, name: "Biweekly Pay", amount: 150_000, date: snapshot, frequency: .biweekly),
      PaymentSuggestion(
        kind: .income, name: "Biweekly Pay", amount: 150_000, date: snapshot, frequency: .once),
    ])
    precondition(todayPosted.schedules.count == 1)
    precondition(todayPosted.schedules[0].rule.start == snapshot.plus(14))
  }

  static func verifyManualUnlinkedEarlierThisMonth() throws {
    var book = BudgetBook.personal(on: snapshot)  // Dec 18, 2026; checkingDate = Dec 18; periodStart = Dec 1
    var manual = book.plan
    manual.checking = 300_000

    let items = [
      // Earlier this month monthly income (Dec 1)
      PaymentSuggestion(
        kind: .income, name: "Salary", amount: 200_000, date: makeDate(2026, 12, 1),
        frequency: .monthly),
      // Earlier this month biweekly income (Dec 1 -> Dec 1 & Dec 15 cleared, Dec 29 upcoming)
      PaymentSuggestion(
        kind: .income, name: "Side gig", amount: 50_000, date: makeDate(2026, 12, 1),
        frequency: .biweekly),
      // Earlier this month bill (Dec 5)
      PaymentSuggestion(
        kind: .bill, name: "Rent", amount: 85_000, date: makeDate(2026, 12, 5),
        frequency: .monthly),
      // Earlier this month one-off bonus (Dec 10)
      PaymentSuggestion(
        kind: .income, name: "Bonus", amount: 25_000, date: makeDate(2026, 12, 10),
        frequency: .once),
      // Today one-off payment (Dec 18 -> not pre-cleared; today's opening balance precedes today)
      PaymentSuggestion(
        kind: .bill, name: "Utilities", amount: 10_000, date: snapshot, frequency: .once),
      // Upcoming bill (Dec 20)
      PaymentSuggestion(
        kind: .bill, name: "Internet", amount: 6_500, date: makeDate(2026, 12, 20),
        frequency: .monthly),
      // Prior-month one-off (Nov 20) -> skipped
      PaymentSuggestion(
        kind: .income, name: "Last month", amount: 10_000, date: makeDate(2026, 11, 20),
        frequency: .once),
    ]
    manual.applyReviewedPayments(items)

    // Today's checking balance already includes earlier-this-month items; must not be altered.
    precondition(manual.currentChecking == 300_000)
    precondition(manual.overdueCash.isEmpty)
    precondition(manual.schedules.count == 6)

    // Cleared entries for Dec 1 Salary, Dec 1 & Dec 15 Side gig, Dec 5 Rent, Dec 10 Bonus = 5 entries
    precondition(manual.cashHistory.count == 5)
    precondition(Set(manual.cashHistory.map(\.id)).count == 5)
    for entry in manual.cashHistory {
      precondition(entry.date >= manual.periodStart && entry.date < manual.today)
      precondition(manual.cleared.contains(entry.id))
    }
    let clearedIncome = manual.cashHistory.filter { $0.amount > 0 }.reduce(0) { $0 + $1.amount }
    let clearedBills = manual.cashHistory.filter { $0.amount < 0 }.reduce(0) { $0 - $1.amount }
    precondition(clearedIncome == 200_000 + 50_000 + 50_000 + 25_000)
    precondition(clearedBills == 85_000)

    // liveFlows from Dec 18 must not include pre-cleared Dec 1/5/10/15 entries,
    // and must include Dec 18 Utilities, Dec 20 Internet, Dec 29 Side gig, Jan 1 Salary, Jan 5 Rent
    let flowNames = manual.liveFlows.map(\.name)
    precondition(!flowNames.contains("Bonus"))
    precondition(manual.liveFlows.contains { $0.name == "Utilities" && $0.date == snapshot })
    precondition(
      manual.liveFlows.contains { $0.name == "Internet" && $0.date == makeDate(2026, 12, 20) })
    precondition(
      manual.liveFlows.contains { $0.name == "Side gig" && $0.date == makeDate(2026, 12, 29) })
    precondition(
      manual.liveFlows.contains { $0.name == "Salary" && $0.date == makeDate(2027, 1, 1) })
    precondition(manual.liveFlows.contains { $0.name == "Rent" && $0.date == makeDate(2027, 1, 5) })
    // Verify AutomaticBudget counts earlier-this-month cleared entries once without inflating checking
    let manualEstimate = manual.automaticBudget!
    precondition(
      manualEstimate.income == 375_000 && manualEstimate.bills == 101_500
        && manualEstimate.remaining == 273_500 && manual.currentChecking == 300_000)

    // Verify encrypted backup round-trip preserves pre-cleared cashHistory and budget estimate
    book.plan = manual
    let backup = try BudgetBackup(book: book)
    let restored = try BudgetBackup.open(backup.file, code: backup.code)
    precondition(restored.plan.currentChecking == 300_000)
    precondition(restored.plan.cashHistory.count == 5 && restored.plan.cleared.count == 5)
    precondition(restored.plan.automaticBudget == manualEstimate)

    // Re-applying identical manual items is idempotent (no duplicate schedules or cashHistory)
    manual.applyReviewedPayments(items)
    precondition(manual.schedules.count == 6 && manual.cashHistory.count == 5)
    precondition(manual.currentChecking == 300_000)

    // Advancing to January keeps future recurrences active and leaves December history out of January
    manual.advance(to: makeDate(2027, 1, 1))
    precondition(manual.cashHistory.allSatisfy { $0.date < manual.periodStart })
    let salarySchedule = manual.schedules.first { $0.rule.name == "Salary" }!
    precondition(
      salarySchedule.dates(through: manual.end).contains(makeDate(2027, 1, 1))
        && !manual.cleared.contains(salarySchedule.key(makeDate(2027, 1, 1))))
  }

  // MARK: - Review carryover (Back, then "Find income and bills" again)

  /// The user's review as PaymentReview and its editor would leave it.
  static func edit(
    _ list: inout [PaymentSuggestion], _ name: String, _ change: (inout PaymentSuggestion) -> Void
  ) {
    let index = list.firstIndex { $0.name == name }!
    change(&list[index])
  }

  static func added(
    _ kind: PaymentKind, _ name: String, _ amount: Int, _ date: Date,
    _ frequency: Frequency = .monthly
  ) -> PaymentSuggestion {
    PaymentSuggestion(kind: kind, name: name, amount: amount, date: date, frequency: frequency)
  }

  static func decisions(_ list: [PaymentSuggestion]) -> [String] {
    list.map {
      "\($0.kind)|\($0.name)|\($0.amount)|\($0.date)|\($0.frequency)|\($0.included)|\($0.uncertain)"
    }.sorted()
  }

  static func verifyReviewSurvivesBackAndRescan() {
    let history = bankFirstHistory()
    let (first, _, _) = makeBankFirstPlan()
    let scan = first.paymentSuggestions(from: history, savings: ["save"])
    let shown = first.mergeReview(scan, keeping: nil)
    precondition(shown.suggestions.map(\.id) == scan.map(\.id))

    var reviewed = shown.suggestions
    edit(&reviewed, "Cedar Hill rent") { $0.amount = 165_000 }
    edit(&reviewed, "City Electric") { $0.included = false }
    edit(&reviewed, "Coast rewards payment") { $0.date = juneDay(25) }
    reviewed.append(added(.bill, "Piano lessons", 12_000, juneDay(14)))
    reviewed.append(added(.reserve, "Birthday gift", 10_000, juneDay(18), .once))
    let carry = first.reviewCarryover(shown, reviewed: reviewed)

    // Back resets the draft. The rescan builds a new plan from the same accounts.
    var (second, coast, _) = makeBankFirstPlan()
    let rescan = second.paymentSuggestions(from: history, savings: ["save"])
    precondition(Set(rescan.map(\.id)).isDisjoint(with: scan.map(\.id)))
    let merged = second.mergeReview(rescan, keeping: carry)
    let list = merged.suggestions

    precondition(list.count == rescan.count + 2 && !list.contains(where: \.uncertain))
    precondition(list.filter { $0.name == "Piano lessons" }.map(\.amount) == [12_000])
    precondition(list.filter { $0.name == "Birthday gift" }.map(\.frequency) == [.once])
    let rent = list.filter { $0.name == "Cedar Hill rent" }
    precondition(rent.count == 1 && rent[0].amount == 165_000 && !rent[0].history.isEmpty)
    let electric = list.filter { $0.name == "City Electric" }
    precondition(electric.count == 1 && !electric[0].included)
    let payoff = list.filter { $0.kind == .payoff }
    precondition(payoff.count == 1 && payoff[0].card == coast && payoff[0].date == juneDay(25))
    let untouched = rescan.first { $0.name == "Fiber internet" }!
    let fiber = list.first { $0.name == "Fiber internet" }!
    precondition(fiber.id == untouched.id && fiber.sameReview(as: untouched))

    // Going back again without changes gives the same review.
    let again = second.mergeReview(
      second.paymentSuggestions(from: history, savings: ["save"]),
      keeping: second.reviewCarryover(merged, reviewed: list))
    precondition(decisions(again.suggestions) == decisions(list))

    second.applyReviewedPayments(list)
    let schedules = second.schedules.map(\.rule)
    precondition(schedules.filter { $0.name == "Cedar Hill rent" }.map(\.amount) == [-165_000])
    precondition(schedules.filter { $0.name == "Piano lessons" }.map(\.amount) == [-12_000])
    precondition(!schedules.contains { $0.name == "City Electric" })
    precondition(second.rules.contains { $0.name == "Birthday gift" && $0.amount == 10_000 })
    precondition(second.paymentDay[coast] == 25)
  }

  static func verifyReviewCarryoverWithNewBankAndChangedDetection() {
    let (first, _, _) = makeBankFirstPlan()
    let history = bankFirstHistory()
    let shown = first.mergeReview(
      first.paymentSuggestions(from: history, savings: ["save"]), keeping: nil)
    var reviewed = shown.suggestions
    edit(&reviewed, "Harbor Gym") { $0.amount = 5_000 }
    edit(&reviewed, "Auto loan") { $0.amount = 36_000 }
    edit(&reviewed, "Coast rewards payment") { $0.date = juneDay(25) }
    reviewed.append(added(.reserve, "Soundwave Music", 1_500, juneDay(20)))
    let carry = first.reviewCarryover(shown, reviewed: reviewed)

    // The user adds the forgotten bank. This scan gives the first card ID to the
    // new Travel account and makes a new ID for Coast rewards.
    let today = juneDay(1)
    var second = Plan.personal(on: today)
    let travel = second.saveCard(.primary, name: "Travel card")!
    let coast = second.saveCard(name: "Coast rewards")!
    precondition(coast != .primary)
    second.feed.linked = true
    second.feed.accounts = [
      BankAccount(
        id: "travel", name: "Juniper · Travel card", currency: "USD", balance: 0,
        available: nil, updated: today),
      BankAccount(
        id: "bank", name: "North Bay · Everyday checking", currency: "USD", balance: 308_000,
        available: nil, updated: today),
      BankAccount(
        id: "save", name: "North Bay · Rainy day savings", currency: "USD", balance: 814_560,
        available: nil, updated: today),
      BankAccount(
        id: "card", name: "Coastline · Coast rewards", currency: "USD", balance: -64_000,
        available: nil, updated: today),
    ]
    precondition(
      second.mapBank(["bank": .checking, "card": .card(coast), "travel": .card(travel)]))
    second.receiveBank(
      BankBatch(
        accounts: second.feed.accounts,
        transactions: [
          tx("hold-1", account: "card", date: today, name: "Coffee shop", amount: -4_000, pending: true)
        ]),
      window: DateInterval(start: second.periodStart, end: today), now: today)

    // Fiber internet now costs more. Auto loan is paid off and no longer found.
    var rows = [BankTransaction]()
    for row in bankFirstHistory(includeTravel: true) where row.name != "Auto loan" {
      rows.append(
        row.name == "Fiber internet"
          ? tx(row.id, account: row.account, date: row.date, name: row.name, amount: -7_000)
          : row)
    }
    let rescan = second.paymentSuggestions(from: rows, savings: ["save"])
    precondition(rescan.contains { $0.name == "Soundwave Music" && $0.card == travel })
    let list = second.mergeReview(rescan, keeping: carry).suggestions

    precondition(!list.contains(where: \.uncertain))
    let gym = list.filter { $0.name == "Harbor Gym" }
    precondition(gym.count == 1 && gym[0].amount == 5_000 && gym[0].card == coast)
    let payoff = list.filter { $0.kind == .payoff }
    precondition(payoff.count == 1 && payoff[0].card == coast && payoff[0].date == juneDay(25))
    precondition(list.filter { $0.name == "Fiber internet" }.map(\.amount) == [7_000])
    precondition(list.filter { $0.name == "Auto loan" }.map(\.amount) == [36_000])
    // The user's own entry wins over the new detection of the same purchase.
    let music = list.filter { $0.name == "Soundwave Music" }
    precondition(music.count == 1 && music[0].amount == 1_500 && music[0].card == travel)
    precondition(!music[0].history.isEmpty)
  }

  static func verifyReclassifiedPaymentIsNotCountedTwice() {
    // Without the card linked, its payments from checking look like a bill.
    let (first, _, _) = makeBankFirstPlan(includeCoast: false)
    let shown = first.mergeReview(
      first.paymentSuggestions(from: bankFirstHistory(includeCoast: false), savings: ["save"]),
      keeping: nil)
    var reviewed = shown.suggestions
    edit(&reviewed, "Card payment") {
      $0.included = true
      $0.uncertain = false
    }

    // The user adds the card. The same payments now set the card payoff.
    var (second, coast, _) = makeBankFirstPlan()
    let plan = second
    func rescan() -> [PaymentSuggestion] {
      plan.paymentSuggestions(from: bankFirstHistory(), savings: ["save"])
    }
    precondition(!rescan().contains { $0.name == "Card payment" })
    let merged = second.mergeReview(
      rescan(), keeping: first.reviewCarryover(shown, reviewed: reviewed))
    let bill = merged.suggestions.filter { $0.name == "Card payment" }
    precondition(bill.count == 1 && bill[0].uncertain && !bill[0].included)
    precondition(bill[0].note != nil)
    precondition(merged.suggestions.contains { $0.kind == .payoff && $0.card == coast && $0.included })

    // Back again without changes: still left out and marked.
    let again = second.mergeReview(
      rescan(), keeping: second.reviewCarryover(merged, reviewed: merged.suggestions))
    precondition(decisions(again.suggestions) == decisions(merged.suggestions))

    // The user includes it anyway. That choice holds on later rescans.
    var kept = again.suggestions
    edit(&kept, "Card payment") {
      $0.included = true
      $0.uncertain = false
    }
    let confirmed = second.mergeReview(
      rescan(), keeping: second.reviewCarryover(again, reviewed: kept))
    precondition(decisions(confirmed.suggestions) == decisions(kept))
    let later = second.mergeReview(
      rescan(), keeping: second.reviewCarryover(confirmed, reviewed: confirmed.suggestions))
    precondition(decisions(later.suggestions) == decisions(kept))

    second.applyReviewedPayments(merged.suggestions)
    precondition(!second.schedules.contains { $0.rule.name == "Card payment" })
  }

  static func verifyAmbiguousReviewCarryover() {
    let (plan, coast, _) = makeBankFirstPlan()
    var other = plan
    let travel = other.saveCard(name: "Travel card")!
    let day = juneDay(10)

    // Two identical detections. Which one the user edited cannot be told apart.
    let twins = [
      added(.bill, "Transfer", 10_000, day), added(.bill, "Transfer", 10_000, day),
    ]
    var reviewed = twins
    reviewed[0].amount = 12_000
    func rescan() -> [PaymentSuggestion] {
      [added(.bill, "Transfer", 10_000, day), added(.bill, "Transfer", 10_000, day)]
    }
    let merged = plan.mergeReview(
      rescan(), keeping: plan.reviewCarryover(MergedPaymentReview(fresh: twins), reviewed: reviewed))
    let transfers = merged.suggestions.filter { $0.name == "Transfer" }
    precondition(transfers.count == 3)
    precondition(transfers.filter(\.included).map(\.amount) == [12_000])
    precondition(transfers.filter(\.uncertain).count == 2)
    precondition(!transfers.contains { $0.uncertain && $0.included })

    // Back and rescan again: the marks stay and nothing is added twice.
    let again = plan.mergeReview(
      rescan(), keeping: plan.reviewCarryover(merged, reviewed: merged.suggestions))
    precondition(decisions(again.suggestions) == decisions(merged.suggestions))

    // The user includes one marked transfer. Both of their choices hold.
    var confirmed = again.suggestions
    let marked = confirmed.firstIndex(where: \.uncertain)!
    confirmed[marked].included = true
    confirmed[marked].uncertain = false
    let after = plan.mergeReview(
      rescan(), keeping: plan.reviewCarryover(again, reviewed: confirmed))
    let included = after.suggestions.filter { $0.name == "Transfer" && $0.included }
    precondition(included.map(\.amount).sorted() == [10_000, 12_000])
    precondition(after.suggestions.filter { $0.name == "Transfer" && $0.uncertain }.count == 2)
    let settled = plan.mergeReview(
      rescan(), keeping: plan.reviewCarryover(after, reviewed: after.suggestions))
    precondition(decisions(settled.suggestions) == decisions(after.suggestions))

    // Different amounts tell them apart. The change lands on the right one only.
    let pair = [
      added(.bill, "Transfer", 10_000, day), added(.bill, "Transfer", 20_000, day),
    ]
    var moved = pair
    moved[1].date = juneDay(12)
    let refound = [
      added(.bill, "Transfer", 10_000, day), added(.bill, "Transfer", 20_000, day),
    ]
    let sorted = plan.mergeReview(
      refound, keeping: plan.reviewCarryover(MergedPaymentReview(fresh: pair), reviewed: moved)
    ).suggestions
    precondition(sorted.count == 2 && !sorted.contains(where: \.uncertain))
    precondition(sorted.first { $0.amount == 20_000 }!.date == juneDay(12))
    precondition(sorted.first { $0.amount == 10_000 }!.date == day)

    // A user-added purchase now found on two cards. Keep the user's, ask about both.
    let gym = added(.reserve, "Climbing gym", 6_000, day)
    var onCoast = added(.reserve, "Climbing gym", 6_000, day)
    onCoast.card = coast
    var onTravel = added(.reserve, "Climbing gym", 6_000, day)
    onTravel.card = travel
    let first = other.mergeReview(
      [onCoast, onTravel],
      keeping: other.reviewCarryover(MergedPaymentReview(fresh: []), reviewed: [gym]))
    let found = first.suggestions
    precondition(found.count == 3 && found.filter(\.included).map(\.id) == [gym.id])
    precondition(found.filter(\.uncertain).map(\.id) == [onCoast.id, onTravel.id])
    var coastAgain = onCoast
    coastAgain.id = UUID()
    var travelAgain = onTravel
    travelAgain.id = UUID()
    let back = other.mergeReview(
      [coastAgain, travelAgain], keeping: other.reviewCarryover(first, reviewed: found))
    precondition(decisions(back.suggestions) == decisions(found))
  }

  static func verifyCardPayoffEditableAndExclusion() {
    let feb15 = makeDate(2027, 2, 15)
    var p = Plan.personal(on: feb15)
    let cardA = p.saveCard(.primary, name: "Card A")!
    let cardB = p.saveCard(name: "Card B")!
    let cardC = p.saveCard(name: "Card C")!
    let cardD = p.saveCard(name: "Card D")!
    p.feed.linked = true
    p.feed.accounts = [
      BankAccount(
        id: "a", name: "Card A", currency: "USD", balance: -50_000, available: nil, updated: feb15),
      BankAccount(
        id: "b", name: "Card B", currency: "USD", balance: 0, available: nil, updated: feb15),
      BankAccount(
        id: "c", name: "Card C", currency: "USD", balance: 5_000, available: nil, updated: feb15),  // credit balance
      BankAccount(
        id: "d", name: "Card D", currency: "USD", balance: 0, available: nil, updated: feb15),
    ]
    precondition(
      p.mapBank(["a": .card(cardA), "b": .card(cardB), "c": .card(cardC), "d": .card(cardD)]))
    // Pending-only hold on Card D
    p.charges.append(p.newCharge(on: cardD, name: "Hotel Hold", amount: 4_500, pending: true))

    // Card A paid on Jan 31 -> payoff date preserves day 31 even in February.
    let history = [
      tx(
        "pa1", account: "a", date: makeDate(2027, 1, 31), name: "Payment Thank You", amount: 42_000,
        payment: true)
    ]
    let found = p.paymentSuggestions(from: history)
    let payoffs = found.filter { $0.kind == .payoff }
    precondition(payoffs.count == 2)  // Card A (50_000) and Card D (4_500); B (0) and C (-5_000) excluded!

    var payA = payoffs.first { $0.card == cardA }!
    precondition(
      payA.amount == 50_000 && cal.component(.day, from: payA.date) == 31 && payA.included)
    var payD = payoffs.first { $0.card == cardD }!
    precondition(
      payD.amount == 4_500 && cal.component(.day, from: payD.date) == 21 && payD.included)

    // Apply with day 31 preserved on Card A, and Card D excluded
    payD.included = false
    let bogusPayoff = PaymentSuggestion(
      kind: .payoff, name: "Ghost", amount: 1_000, date: feb15, frequency: .once, card: Card())
    p.applyReviewedPayments([payA, payD, bogusPayoff])

    precondition(p.hasValidCards)
    precondition(p.schedules.isEmpty)  // Never creates duplicate CashSchedule for payoffs!
    precondition(p.paymentDay[cardA] == 31 && !p.manualSchedules.contains(cardA))
    precondition(p.nextPayment(for: cardA) == makeDate(2027, 2, 28))  // Clamped in Feb
    precondition(p.manualSchedules.contains(cardD))
    precondition(
      p.liveFlows.contains { $0.name == "Card A · estimated payment" && $0.amount == -50_000 })
    precondition(!p.liveFlows.contains { $0.name == "Card D · estimated payment" })

    // Re-running suggestions preserves Card A's day 31 and Card D's excluded state
    let again = p.paymentSuggestions(from: history)
    precondition(cal.component(.day, from: again.first { $0.card == cardA }!.date) == 31)
    precondition(again.first { $0.card == cardD }!.included == false)

    // User edits Card A due date to the 25th
    payA.date = makeDate(2027, 2, 25)
    p.applyReviewedPayments([payA])
    precondition(p.paymentDay[cardA] == 25 && p.nextPayment(for: cardA) == makeDate(2027, 2, 25))
    precondition(p.schedules.isEmpty)
  }

  static func verifyAddAnotherBankAndNoOverwrite() {
    var (plan, coast, _) = makeBankFirstPlan(includeCoast: true, includeTravel: false)
    let bank1History =
      bankFirstHistory(includeSave: true, includeCoast: true, includeTravel: false)
      + [
        tx("ap1", account: "card", date: juneDay(-56), name: "Apple", amount: -999),
        tx("ap2", account: "card", date: juneDay(-26), name: "Apple", amount: -999),
      ]
    let pass1 = plan.paymentSuggestions(from: bank1History, savings: ["save"])
    plan.applyReviewedPayments(pass1)
    let initialScheduleCount = plan.schedules.count
    let initialRuleCount = plan.rules.count

    // User edits Rent to $1,650 and adds unrelated manual schedule & rule
    if let idx = plan.schedules.firstIndex(where: { $0.rule.name == "Cedar Hill rent" }) {
      plan.schedules[idx].rule.amount = -165_000
    }
    plan.schedules.append(
      CashSchedule(
        rule: Rule(
          name: "Piano lessons", amount: -12_000, start: juneDay(14), frequency: .monthly,
          until: plan.limit)))
    plan.rules.append(
      Rule(
        name: "Birthday gift", amount: 10_000, start: juneDay(18), frequency: .once,
        until: plan.limit))

    // Pass 2: Add Travel card (has Soundwave Music + its own separate "Apple" $2.99 on the 20th)
    let travel = plan.saveCard(name: "Travel card")!
    let travelAcc = BankAccount(
      id: "travel", name: "Juniper · Travel card", currency: "USD", balance: 0, available: nil,
      updated: juneDay(1))
    plan.feed.accounts.append(travelAcc)
    var updatedMapping = plan.feed.mapping
    updatedMapping["travel"] = .card(travel)
    precondition(plan.mapBank(updatedMapping))

    let bank2History =
      bankFirstHistory(includeSave: true, includeCoast: true, includeTravel: true)
      + [
        tx("ap1", account: "card", date: juneDay(-56), name: "Apple", amount: -999),
        tx("ap2", account: "card", date: juneDay(-26), name: "Apple", amount: -999),
        tx("ap3", account: "travel", date: juneDay(-41), name: "Apple", amount: -299),
        tx("ap4", account: "travel", date: juneDay(-11), name: "Apple", amount: -299),
      ]
    let pass2 = plan.paymentSuggestions(from: bank2History, savings: ["save"])

    // Existing Bank 1 schedules & reserves are not re-suggested; Travel card's new reserves ARE.
    precondition(!pass2.contains { $0.name == "Harbor Studio payroll" })
    precondition(!pass2.contains { $0.name == "Cedar Hill rent" })
    precondition(!pass2.contains { $0.name == "Harbor Gym" })
    precondition(
      pass2.contains { $0.name == "Soundwave Music" && $0.card == travel && $0.amount == 1_299 })
    precondition(pass2.contains { $0.name == "Apple" && $0.card == travel && $0.amount == 299 })
    precondition(!pass2.contains { $0.name == "Apple" && $0.card == coast })
    // Travel card has $0 balance so no Travel payoff; Coast payoff still preserves day 12
    precondition(!pass2.contains { $0.kind == .payoff && $0.card == travel })

    plan.applyReviewedPayments(pass2)

    // Verify zero duplicates, user edit preserved, unrelated schedules/rules intact,
    // and both distinct "Apple" subscriptions coexist without overwriting.
    precondition(plan.schedules.count == initialScheduleCount + 1)  // + Piano lessons
    precondition(
      plan.schedules.first { $0.rule.name == "Cedar Hill rent" }!.rule.amount == -165_000)
    precondition(plan.schedules.contains { $0.rule.name == "Piano lessons" })
    precondition(plan.rules.count == initialRuleCount + 3)  // + Birthday gift + Soundwave Music + Travel Apple
    precondition(plan.rules.filter { $0.name == "Harbor Gym" }.count == 1)
    precondition(plan.rules.contains { $0.name == "Birthday gift" })
    precondition(plan.rules.contains { $0.name == "Soundwave Music" && $0.amount == 1_299 })
    let appleRules = plan.rules.filter { $0.name == "Apple" }
    precondition(appleRules.count == 2 && Set(appleRules.map(\.amount)) == [999, 299])

    // Directly applying an unrelated schedule with the same name as an existing schedule must not overwrite it
    plan.applyReviewedPayments([
      PaymentSuggestion(
        kind: .bill, name: "Piano lessons", amount: 20_000, date: juneDay(28), frequency: .monthly)
    ])
    let pianos = plan.schedules.filter { $0.rule.name == "Piano lessons" }
    precondition(pianos.count == 2 && Set(pianos.map(\.rule.amount)) == [-12_000, -20_000])

    // Replaying pass2 again is completely idempotent
    let countBeforeReplay = (plan.schedules.count, plan.rules.count)
    plan.applyReviewedPayments(pass2)
    precondition((plan.schedules.count, plan.rules.count) == countBeforeReplay)
  }

  static func verifyFarFutureSharedCardsAndOverflowProtection() {
    // 1. Far future date (year 2029, well past demo horizon of June 30, 2027)
    let futureToday = makeDate(2029, 5, 15)
    var future = Plan.personal(on: futureToday)
    future.members = Member.sample
    let shared = future.saveCard(.primary, name: "Shared")!
    let otherOnly = future.saveCard(name: "Partner Only")!
    future.cardSplits[shared] = Split(people: [0, 1])  // 50/50
    future.cardSplits[otherOnly] = Split(people: [0, 1], otherPercent: 100)  // 0% owner

    future.feed.linked = true
    future.feed.accounts = [
      BankAccount(
        id: "chk", name: "Checking", currency: "USD", balance: 200_000, available: nil,
        updated: futureToday),
      BankAccount(
        id: "sh", name: "Shared", currency: "USD", balance: -40_000, available: nil,
        updated: futureToday),
      BankAccount(
        id: "po", name: "Partner Only", currency: "USD", balance: -10_000, available: nil,
        updated: futureToday),
    ]
    precondition(future.mapBank(["chk": .checking, "sh": .card(shared), "po": .card(otherOnly)]))

    let futureHistory = [
      tx("f1", account: "chk", date: makeDate(2029, 3, 20), name: "Future Rent", amount: -150_000),
      tx("f2", account: "chk", date: makeDate(2029, 4, 20), name: "Future Rent", amount: -150_000),
      tx("f3", account: "sh", date: makeDate(2029, 3, 25), name: "Shared Gym", amount: -4_400),
      tx("f4", account: "sh", date: makeDate(2029, 4, 25), name: "Shared Gym", amount: -4_400),
      tx("f5", account: "po", date: makeDate(2029, 3, 25), name: "Partner Sub", amount: -2_000),
      tx("f6", account: "po", date: makeDate(2029, 4, 25), name: "Partner Sub", amount: -2_000),
    ]
    let futureFound = future.paymentSuggestions(from: futureHistory)
    // Shared Gym reserve uses owner's 50% share ($22), while payoff uses full issuer balance ($400)
    let sharedGym = futureFound.first { $0.name == "Shared Gym" }!
    precondition(sharedGym.kind == .reserve && sharedGym.amount == 2_200)
    precondition(!futureFound.contains { $0.name == "Partner Sub" })  // 0% owner share omitted
    precondition(futureFound.first { $0.kind == .payoff && $0.card == shared }?.amount == 40_000)

    future.applyReviewedPayments(futureFound)
    let rentSchedule = future.schedules.first { $0.rule.name == "Future Rent" }!
    precondition(rentSchedule.rule.until >= future.limit)
    precondition(rentSchedule.dates(through: future.end) == [makeDate(2029, 5, 20)])
    precondition(future.bookings.map(\.name) == ["Shared Gym"])
    // Still recurs years later in 2033
    precondition(!rentSchedule.dates(through: makeDate(2033, 5, 1)).isEmpty)

    // 2. Overflow protection & invalid inputs
    var extreme = Plan.personal(on: snapshot)
    let bigCard = extreme.saveCard(.primary, name: "Big")!
    extreme.feed.linked = true
    extreme.feed.accounts = [
      BankAccount(
        id: "c", name: "Checking", currency: "USD", balance: 100, available: nil, updated: snapshot),
      BankAccount(
        id: "k", name: "Big", currency: "USD", balance: 0, available: nil, updated: snapshot),
    ]
    precondition(extreme.mapBank(["c": .checking, "k": .card(bigCard)]))
    extreme.cardBalances[bigCard] = Int.max - 100
    extreme.charges.append(extreme.newCharge(on: bigCard, name: "Hold", amount: 500, pending: true))

    let extremeHistory = [
      tx("min", account: "c", date: makeDate(2026, 10, 20), name: "Bad Min", amount: Int.min),
      tx("min2", account: "c", date: makeDate(2026, 11, 20), name: "Bad Min", amount: Int.min),
      tx(
        "max1", account: "c", date: makeDate(2026, 10, 20), name: "Huge Bill",
        amount: -(Int.max - 1)),
      tx("max2", account: "c", date: makeDate(2026, 11, 20), name: "Huge Bill", amount: -Int.max),
      tx("z1", account: "c", date: makeDate(2026, 10, 20), name: "Zero", amount: 0),
      tx("z2", account: "c", date: makeDate(2026, 11, 20), name: "Zero", amount: 0),
    ]
    let extremeFound = extreme.paymentSuggestions(from: extremeHistory)
    precondition(!extremeFound.contains { $0.name == "Bad Min" || $0.name == "Zero" })
    precondition(extremeFound.first { $0.name == "Huge Bill" }?.amount == Int.max)
    precondition(extremeFound.first { $0.kind == .payoff && $0.card == bigCard }?.amount == Int.max)

    // Invalid suggestions safely skipped; Int.max negation does not overflow
    extreme.applyReviewedPayments([
      PaymentSuggestion(kind: .bill, name: "   ", amount: 1_000, date: snapshot, frequency: .once),
      PaymentSuggestion(kind: .bill, name: "Zero", amount: 0, date: snapshot, frequency: .once),
      PaymentSuggestion(kind: .income, name: "Neg", amount: -500, date: snapshot, frequency: .once),
      PaymentSuggestion(
        kind: .bill, name: "Huge", amount: Int.max, date: snapshot, frequency: .once),
    ])
    precondition(extreme.schedules.count == 1 && extreme.schedules[0].rule.amount == -Int.max)

    // Demo plan is a clean no-op
    var demo = Plan.demo
    let demoCount = (demo.schedules.count, demo.rules.count)
    precondition(demo.paymentSuggestions(from: extremeHistory).isEmpty)
    demo.applyReviewedPayments([
      PaymentSuggestion(kind: .bill, name: "Test", amount: 1_000, date: snapshot, frequency: .once)
    ])
    precondition((demo.schedules.count, demo.rules.count) == demoCount)
  }

  static func verifyNormalizedNameReconciliationAndControls() {
    func syncChecking(
      _ plan: inout Plan, on date: Date, balance: Int, from start: Date? = nil,
      _ rows: [BankTransaction]
    ) {
      let acc = BankAccount(
        id: "chk", name: "Checking", currency: "USD", balance: balance, available: nil, updated: date
      )
      if !plan.feed.checkingLinked {
        plan.feed.linked = true
        plan.feed.accounts = [acc]
        precondition(plan.mapBank(["chk": .checking]))
      }
      plan.receiveBank(
        BankBatch(accounts: [acc], transactions: rows),
        window: DateInterval(start: start ?? plan.periodStart, end: date), now: date)
    }

    func checkingPlan(on date: Date, balance: Int = 300_000, _ rows: [BankTransaction] = []) -> Plan
    {
      var p = Plan.personal(on: date)
      syncChecking(&p, on: date, balance: balance, rows)
      return p
    }

    // Real import -> detection -> review -> automatic budget (variable ref, date, and 3-char name).
    let jul10 = makeDate(2026, 7, 10)
    let history = [
      tx(
        "pay-jun", account: "chk", date: makeDate(2026, 6, 1), name: "ACME REF ABC123 PAYROLL",
        amount: 200_000),
      tx(
        "pay-jul", account: "chk", date: makeDate(2026, 7, 1), name: "ACME REF DEF456 PAYROLL",
        amount: 220_000),
      tx(
        "util-jun", account: "chk", date: makeDate(2026, 6, 5), name: "CITY UTIL 06/05 BILL",
        amount: -10_000),
      tx(
        "util-jul", account: "chk", date: makeDate(2026, 7, 5), name: "CITY UTIL 07/05 BILL",
        amount: -12_500),
      tx(
        "att-jun", account: "chk", date: makeDate(2026, 6, 8), name: "ATT REF AAA111",
        amount: -7_000),
      tx(
        "att-jul", account: "chk", date: makeDate(2026, 7, 8), name: "ATT REF BBB222",
        amount: -8_000),
    ]
    var plan = checkingPlan(on: jul10, history.filter { $0.date >= makeDate(2026, 7, 1) })
    plan.minimumChecking = 50_000

    let found = plan.paymentSuggestions(from: history)
    let payroll = found.first { $0.name == "Acme Payroll" }!
    let util = found.first { $0.name == "City Util Bill" }!
    let att = found.first { $0.name == "ATT" }!
    precondition(
      payroll.kind == .income && payroll.amount == 210_000 && payroll.frequency == .monthly
        && payroll.date == makeDate(2026, 8, 1) && payroll.variable)
    precondition(
      util.kind == .bill && util.amount == 11_250 && util.date == makeDate(2026, 8, 5)
        && util.variable)
    precondition(
      att.kind == .bill && att.amount == 7_500 && att.date == makeDate(2026, 8, 8) && att.variable)

    plan.applyReviewedPayments(found)
    let julBudget = plan.automaticBudget!
    precondition(
      julBudget.income == 220_000 && julBudget.bills == 20_500 && julBudget.spending == 0
        && julBudget.remaining == 199_500)

    // Early payroll on Jul 30 reconciles Aug 1 so it is not forecast again or inflating cushion.
    var earlyPlan = plan
    earlyPlan.schedules.append(
      CashSchedule(
        rule: Rule(
          name: "Rent", amount: -250_000, start: makeDate(2026, 8, 2), frequency: .once)))
    let jul30 = makeDate(2026, 7, 30)
    earlyPlan.advance(to: jul30)
    syncChecking(
      &earlyPlan, on: jul30, balance: 280_000, from: jul10,
      [
        tx(
          "pay-aug-early", account: "chk", date: jul30, name: "ACME REF GHI789 PAYROLL",
          amount: 220_000)
      ])
    let earlyBudget = earlyPlan.automaticBudget!
    precondition(
      earlyBudget.income == 220_000 && earlyBudget.bills == 20_500
        && earlyBudget.available == 0 && earlyBudget.lowestBalance <= 30_000)
    precondition(
      !earlyPlan.flows.contains { $0.name == "Acme Payroll" && $0.date == makeDate(2026, 8, 1) })

    // Rolling into Aug 1 and Aug 2 still recognizes the Jul 30 early deposit without re-forecasting.
    for day in [makeDate(2026, 8, 1), makeDate(2026, 8, 2)] {
      earlyPlan.advance(to: day)
      let b = earlyPlan.automaticBudget!
      precondition(b.income == 220_000 && earlyPlan.overdueCash.isEmpty)
      precondition(
        !earlyPlan.flows.contains { $0.name == "Acme Payroll" && $0.date == makeDate(2026, 8, 1) })
    }

    // Next-month repeats: on-time payroll, early posted variable bill, and pending short-name bill.
    var augEarly = plan
    let aug4 = makeDate(2026, 8, 4)
    augEarly.advance(to: aug4)
    syncChecking(
      &augEarly, on: aug4, balance: 400_000,
      [
        tx(
          "pay-aug", account: "chk", date: makeDate(2026, 8, 1), name: "ACME REF GHI789 PAYROLL",
          amount: 215_000),
        tx("util-aug", account: "chk", date: aug4, name: "CITY UTIL 08/04 BILL", amount: -13_000),
        tx(
          "att-aug-pend", account: "chk", date: aug4, name: "ATT REF CCC333", amount: -8_200,
          pending: true),
      ])
    let augEarlyBudget = augEarly.automaticBudget!
    precondition(
      augEarlyBudget.income == 215_000 && augEarlyBudget.bills == 21_200
        && augEarlyBudget.spending == 0 && augEarly.overdueCash.isEmpty)
    precondition(
      !augEarly.flows.contains { $0.name == "City Util Bill" && $0.date == makeDate(2026, 8, 5) })
    precondition(
      !augEarly.flows.contains { $0.name == "ATT" && $0.date == makeDate(2026, 8, 8) }
        && augEarly.flows.contains { $0.name == "Pending · ATT" && $0.amount == -8_200 })

    // Late posted repeats (Pass 4a) and manually cleared variable bill (Pass 2).
    var augLate = plan
    let aug8 = makeDate(2026, 8, 8)
    augLate.advance(to: aug8)
    syncChecking(
      &augLate, on: aug8, balance: 400_000,
      [
        tx(
          "pay-aug-late", account: "chk", date: makeDate(2026, 8, 3),
          name: "ACME REF JKL012 PAYROLL", amount: 215_000),
        tx(
          "util-aug-late", account: "chk", date: makeDate(2026, 8, 7),
          name: "CITY UTIL 08/07 BILL", amount: -13_000),
        tx("att-aug-on", account: "chk", date: aug8, name: "ATT REF CCC333", amount: -8_200),
      ])
    let augLateBudget = augLate.automaticBudget!
    precondition(
      augLateBudget.income == 215_000 && augLateBudget.bills == 21_200
        && augLateBudget.spending == 0 && augLate.overdueCash.isEmpty)

    var clearedPlan = plan
    let aug6 = makeDate(2026, 8, 6)
    clearedPlan.advance(to: aug6)
    let utilSchedule = clearedPlan.schedules.first { $0.rule.name == "City Util Bill" }!
    clearedPlan.clearCash(utilSchedule, date: makeDate(2026, 8, 5))
    syncChecking(
      &clearedPlan, on: aug6, balance: 400_000,
      [
        tx(
          "util-aug-clr", account: "chk", date: makeDate(2026, 8, 5), name: "CITY UTIL 08/05 BILL",
          amount: -13_000)
      ])
    precondition(clearedPlan.automaticBudget!.bills == 20_500 && clearedPlan.automaticBudget!.spending == 0)

    // Pass 6e keeps raw matching: different ref-code transfers do not cancel; raw pairs still do.
    let refundCtrl = checkingPlan(
      on: jul10,
      [
        tx(
          "tx-out-ref", account: "chk", date: makeDate(2026, 7, 3),
          name: "Online Transfer REF 111111", amount: -50_000),
        tx(
          "tx-in-ref", account: "chk", date: makeDate(2026, 7, 5),
          name: "Online Transfer REF 222222", amount: 50_000),
        tx(
          "z-out", account: "chk", date: makeDate(2026, 7, 4), name: "Zelle REF 333333",
          amount: -10_000),
        tx(
          "z-in", account: "chk", date: makeDate(2026, 7, 6), name: "Zelle REF 444444",
          amount: 10_000),
        tx(
          "tx-out-raw", account: "chk", date: makeDate(2026, 7, 4), name: "Online Transfer",
          amount: -20_000),
        tx(
          "tx-in-raw", account: "chk", date: makeDate(2026, 7, 6), name: "Online Transfer",
          amount: 20_000),
        tx("tgt-buy", account: "chk", date: makeDate(2026, 7, 4), name: "Target", amount: -4_500),
        tx("tgt-ref", account: "chk", date: makeDate(2026, 7, 6), name: "Target", amount: 4_500),
      ])
    let control = refundCtrl.automaticBudget!
    precondition(control.transfers == 50_000 && control.spending == 10_000)

    // Anti-match controls: 1-char, numeric-only, ref-only, empty, short substring, numbered, transfer.
    var guardCtrl = checkingPlan(
      on: jul10,
      [
        tx("n-a", account: "chk", date: jul10, name: "A REF AAA111", amount: -6_000),
        tx("n-num", account: "chk", date: jul10, name: "123 REF BBB222", amount: -6_000),
        tx("n-ref", account: "chk", date: jul10, name: "REF DDD444", amount: -6_000),
        tx("n-empty", account: "chk", date: jul10, name: "   ", amount: -6_000),
        tx("n-gas", account: "chk", date: jul10, name: "Gas Station", amount: -6_000),
        tx("n-auto2", account: "chk", date: jul10, name: "Auto loan 2", amount: -32_000),
        tx("n-xfer", account: "chk", date: jul10, name: "Transfer from Savings", amount: 210_000),
      ])
    let jul12 = makeDate(2026, 7, 12)
    guardCtrl.schedules = [
      ("A", -5_000, jul12), ("123", -5_000, jul12), ("REF CCC333", -5_000, jul12),
      ("   ", -5_000, jul12), ("Gas", -5_000, jul12), ("Auto loan 1", -25_000, jul12),
      ("ACME PAYROLL", 210_000, jul10),
    ].map {
      CashSchedule(rule: Rule(name: $0.0, amount: $0.1, start: $0.2, frequency: .monthly))
    }
    let guardBudget = guardCtrl.automaticBudget!
    precondition(
      guardBudget.bills == 50_000 && guardBudget.spending == 30_000 && guardBudget.transfers == 32_000
        && guardBudget.income == 210_000)
    precondition(guardCtrl.flows.contains { $0.name == "ACME PAYROLL" && $0.date == jul10 })
  }

  // Investment and retirement accounts are transfers-only, like savings. Setup
  // passes their IDs in the same set. Descriptions stay neutral here so that
  // only the account choice, not a brokerage word, changes the result.
  static func verifyInvestmentTransfers() {
    let today = makeDate(2027, 3, 15)
    var p = Plan.personal(on: today)
    p.feed.linked = true
    p.feed.accounts = [
      BankAccount(
        id: "chk", name: "Checking", currency: "USD", balance: 300_000, available: nil,
        updated: today)
    ]
    precondition(p.mapBank(["chk": .checking]))
    let before = p.currentChecking

    var rows = [BankTransaction]()
    for (month, day) in [(1, 5), (2, 5), (3, 5)] {
      // Two accounts receive the same amount on the same day. Each checking
      // debit may pair with only one deposit.
      rows += [
        tx("n\(month)", account: "chk", date: makeDate(2027, month, day),
          name: "Northwind Debit", amount: -20_000),
        tx("s\(month)", account: "chk", date: makeDate(2027, month, day),
          name: "Southwind Debit", amount: -20_000),
        // Same day and amount, but no third deposit. Sorts last, so it would take
        // a deposit only if one could pair twice.
        tx("t\(month)", account: "chk", date: makeDate(2027, month, day),
          name: "Tailwind Debit", amount: -20_000),
        tx("ira\(month)", account: "ira", date: makeDate(2027, month, day + 2),
          name: "Deposit", amount: 20_000),
        tx("brk\(month)", account: "brk", date: makeDate(2027, month, day + 3),
          name: "Deposit", amount: 20_000),
      ]
      // Savings stays transfers-only alongside investments.
      rows += [
        tx("e\(month)", account: "chk", date: makeDate(2027, month, 10),
          name: "Eastwind Debit", amount: -10_000),
        tx("sv\(month)", account: "sav", date: makeDate(2027, month, 11),
          name: "Credit", amount: 10_000),
      ]
      // Everything below falls after the 11th. March rows would be in the future.
      if month == 3 { continue }
      // A withdrawal leaves the brokerage before it reaches checking.
      rows += [
        tx("wd\(month)", account: "brk", date: makeDate(2027, month, 17),
          name: "Withdrawal", amount: -30_000),
        tx("wc\(month)", account: "chk", date: makeDate(2027, month, 20),
          name: "Westwind Credit", amount: 30_000),
      ]
      // Activity inside investment accounts never becomes a suggestion.
      rows += [
        tx("div\(month)", account: "brk", date: makeDate(2027, month, 12),
          name: "Dividend Received", amount: 1_234),
        tx("buy\(month)", account: "brk", date: makeDate(2027, month, 13),
          name: "Market Buy", amount: -20_000),
        tx("emp\(month)", account: "k401", date: makeDate(2027, month, 15),
          name: "Employer Match", amount: 15_000),
        tx("fee\(month)", account: "k401", date: makeDate(2027, month, 25),
          name: "Advisory Fee", amount: -500),
      ]
      // Same amount as a contribution, but nothing arrives in an investment.
      rows += [
        tx("g\(month)", account: "chk", date: makeDate(2027, month, 26),
          name: "Gym Debit", amount: -20_000)
      ]
    }

    func item(_ list: [PaymentSuggestion], _ name: String) -> PaymentSuggestion? {
      list.first { $0.name == name }
    }

    // Unselected, the same history looks like bills and income.
    let skipped = p.paymentSuggestions(from: rows)
    precondition(item(skipped, "Northwind Debit")?.kind == .bill)
    precondition(item(skipped, "Southwind Debit")?.kind == .bill)
    precondition(item(skipped, "Westwind Credit")?.kind == .income)

    let investments: Set<String> = ["ira", "brk", "k401"]
    // A third equal debit on the same day is an equal rival for each deposit. Under
    // the savings rules nothing is then relabeled, and no deposit is used twice.
    let contested = p.paymentSuggestions(from: rows, savings: investments.union(["sav"]))
    for name in ["Northwind Debit", "Southwind Debit", "Tailwind Debit"] {
      precondition(item(contested, name)?.kind == .bill, name)
    }
    precondition(!contested.contains { $0.kind == .savings && $0.amount == 20_000 })

    // Without the decoy, each contribution pairs with its own deposit.
    rows.removeAll { $0.name == "Tailwind Debit" }
    let found = p.paymentSuggestions(from: rows, savings: investments.union(["sav"]))
    for name in ["Northwind Debit", "Southwind Debit"] {
      let contribution = item(found, name)!
      precondition(
        contribution.kind == .savings && contribution.amount == 20_000
          && contribution.frequency == .monthly && contribution.included
          && contribution.date == makeDate(2027, 4, 5))
      precondition(contribution.history.allSatisfy { $0.account == "chk" })
    }
    precondition(item(found, "Eastwind Debit")?.kind == .savings)
    precondition(item(found, "Gym Debit")?.kind == .bill)
    // A withdrawal into checking is not income or a bill.
    precondition(item(found, "Westwind Credit") == nil)
    precondition(!found.contains { $0.kind == .income })
    for name in ["Deposit", "Withdrawal", "Credit", "Dividend Received", "Market Buy",
      "Employer Match", "Advisory Fee"]
    {
      precondition(item(found, name) == nil, "Should omit \(name)")
    }
    precondition(found.allSatisfy { $0.kind != .reserve && $0.kind != .payoff && $0.card == nil })
    precondition(found.flatMap(\.history).allSatisfy { $0.account == "chk" })

    // Only investment accounts selected: savings transfers revert to a bill.
    let onlyInvestments = p.paymentSuggestions(from: rows, savings: investments)
    precondition(item(onlyInvestments, "Northwind Debit")?.kind == .savings)
    precondition(item(onlyInvestments, "Eastwind Debit")?.kind == .bill)

    // A mapped account can't also be a transfers-only account.
    let mapped = p.paymentSuggestions(from: rows, savings: ["chk"])
    precondition(
      mapped.map { "\($0.kind)\($0.name)\($0.amount)" }
        == p.paymentSuggestions(from: rows).map { "\($0.kind)\($0.name)\($0.amount)" })

    // Applying the review adds set-asides only. Nothing becomes card debt or
    // spendable cash, and today's checking balance doesn't move.
    var applied = p
    let schedules = applied.schedules.count
    applied.applyReviewedPayments(found)
    precondition(applied.charges.isEmpty && applied.rules.count == p.rules.count)
    precondition(applied.cards == p.cards && applied.feed.mapping == ["chk": .checking])
    precondition(applied.currentChecking == before)
    let added = applied.schedules.dropFirst(schedules).map(\.rule)
    precondition(added.count == 4 && added.allSatisfy { $0.amount < 0 })
    precondition(!added.contains { $0.name == "Westwind Credit" })
  }

  // Transfers to accounts chosen as "Savings". Synthetic rows only.
  static func verifySavingsTransferRecovery() {
    let today = makeDate(2027, 4, 10)
    func d(_ month: Int, _ day: Int) -> Date { makeDate(2027, month, day) }
    func account(_ id: String, _ name: String, institution: String? = nil) -> BankAccount {
      var account = BankAccount(
        id: id, name: name, currency: "USD", balance: 100_000, available: nil, updated: today)
      account.institution = institution
      return account
    }
    func savingsPlan(_ schedules: [CashSchedule] = []) -> Plan {
      var plan = Plan.personal(on: today)
      plan.feed.linked = true
      plan.feed.accounts = [
        account("chk", "Checking"), account("s1", "Harbor · Rainy day", institution: "Harbor"),
        account("s2", "Vacation fund"), account("s3", "Old savings"),
      ]
      precondition(plan.mapBank(["chk": .checking]))
      plan.schedules = schedules
      return plan
    }
    func analyze(_ rows: [BankTransaction], plan: Plan? = nil) -> PaymentAnalysis {
      (plan ?? savingsPlan()).analyzePayments(from: rows, savings: ["s1", "s2", "s3"])
    }
    func transfers(
      _ prefix: String, months: [Int], day: Int, lag: Int = 1, amount: Int,
      deposit: Int? = nil, to savings: String = "s1", name: (Int) -> String
    ) -> [BankTransaction] {
      months.flatMap { month in
        [
          tx("\(prefix)c\(month)", account: "chk", date: d(month, day), name: name(month),
            amount: -amount),
          tx("\(prefix)s\(month)", account: savings, date: d(month, day).plus(lag),
            name: "Deposit", amount: deposit ?? amount),
        ]
      }
    }
    func outcome(_ analysis: PaymentAnalysis, _ id: String) -> SavingsTransferOutcome {
      analysis.savings.first { $0.account == id }!.outcome
    }
    func savingsItems(_ analysis: PaymentAnalysis) -> [PaymentSuggestion] {
      analysis.suggestions.filter { $0.kind == .savings }
    }
    func ids(_ item: PaymentSuggestion) -> Set<String> { Set(item.history.map(\.id)) }

    // Two savings accounts that checking describes the same way stay separate series.
    // Before, all six rows formed one irregular series and nothing was suggested.
    let shared =
      transfers("a", months: [1, 2, 3, 4], day: 1, amount: 40_000) { _ in "Online Transfer" }
      + transfers("b", months: [1, 2, 3], day: 20, amount: 20_000, to: "s2") { _ in
        "Online Transfer"
      }
    let twoAccounts = analyze(shared)
    let rainy = savingsItems(twoAccounts).filter { $0.account == "s1" }
    let vacation = savingsItems(twoAccounts).filter { $0.account == "s2" }
    precondition(
      rainy.count == 1 && rainy[0].amount == 40_000 && rainy[0].frequency == .monthly
        && rainy[0].date == d(5, 1) && rainy[0].included && !rainy[0].uncertain)
    precondition(
      vacation.count == 1 && vacation[0].amount == 20_000 && vacation[0].date == d(4, 20)
        && vacation[0].included && ids(rainy[0]).isDisjoint(with: ids(vacation[0])))
    precondition(
      twoAccounts.suggestions.count == 2 && outcome(twoAccounts, "s1") == .scheduled
        && outcome(twoAccounts, "s2") == .scheduled && outcome(twoAccounts, "s3") == .noActivity)
    precondition(twoAccounts.savings.first { $0.account == "s1" }!.name == "Rainy day")
    precondition(twoAccounts.savings.first { $0.account == "s1" }!.message == nil)

    // Descriptions that change every month but share a recognizable run of words.
    let codedRows = transfers("m", months: [1, 2, 3], day: 15, amount: 40_000) {
      "WEB XFER TO SAV 4821 0\($0)15"
    }
    let coded = analyze(codedRows)
    let codedItem = savingsItems(coded).first!
    precondition(
      coded.suggestions.count == 1 && codedItem.included && !codedItem.uncertain
        && codedItem.name == "Web Xfer to Sav 4821" && codedItem.account == "s1"
        && codedItem.date == d(4, 15) && codedItem.history.count == 6 && codedItem.note == nil)

    // Without a shared description the live budget could not match next month's row by name,
    // so the transfer is offered for review instead of being included.
    let wordings = ["Online Transfer to Ally", "Recurring Transfer to Ally", "Ally Bank Transfer"]
    let worded = analyze(
      transfers("w", months: [1, 2, 3], day: 15, amount: 40_000) { wordings[$0 - 1] })
    let wordedItem = savingsItems(worded).first!
    precondition(
      worded.suggestions.count == 1 && !wordedItem.included && wordedItem.uncertain
        && wordedItem.frequency == .monthly && wordedItem.name == "Transfer to Rainy day"
        && wordedItem.note!.contains("differently") && outcome(worded, "s1") == .needsReview)

    // Twice a month becomes two monthly transfers that share no rows.
    let twiceRows = [1, 2, 3, 4].flatMap { month in
      [1, 15].flatMap { day in
        [
          tx("t\(month)-\(day)", account: "chk", date: d(month, day), name: "Online Transfer",
            amount: -20_000),
          tx("ts\(month)-\(day)", account: "s1", date: d(month, day).plus(1), name: "Deposit",
            amount: 20_000),
        ]
      }
    }.filter { $0.date <= today }
    let twice = analyze(twiceRows)
    let halves = savingsItems(twice).sorted { $0.date < $1.date }
    precondition(
      twice.suggestions.count == 2 && halves.count == 2
        && halves.allSatisfy { $0.included && $0.frequency == .monthly && $0.amount == 20_000 })
    precondition(
      halves[0].date == d(4, 15) && halves[1].date == d(5, 1)
        && ids(halves[0]).isDisjoint(with: ids(halves[1])))
    var twicePlan = savingsPlan()
    twicePlan.applyReviewedPayments(twice.suggestions)
    precondition(twicePlan.schedules.count == 2)

    // One transfer is not a schedule. It is offered, left out, and never applied unconfirmed.
    let single = analyze([
      tx("one", account: "chk", date: d(3, 28), name: "Online Transfer", amount: -40_000),
      tx("one-s", account: "s1", date: d(3, 29), name: "Deposit", amount: 40_000),
    ])
    let lone = savingsItems(single).first!
    precondition(
      single.suggestions.count == 1 && !lone.included && lone.uncertain && lone.frequency == .once
        && lone.date == d(4, 28) && lone.note == "We found only one transfer."
        && lone.history.count == 2 && outcome(single, "s1") == .needsReview)
    var unconfirmed = savingsPlan()
    unconfirmed.applyReviewedPayments(single.suggestions)
    precondition(unconfirmed.schedules.isEmpty)

    // The newest transfer is still pending, so only one posted transfer is evidence.
    let pendingLatest = analyze([
      tx("p1", account: "chk", date: d(3, 15), name: "Online Transfer", amount: -40_000),
      tx("p1s", account: "s1", date: d(3, 16), name: "Deposit", amount: 40_000),
      tx("p2", account: "chk", date: d(4, 9), name: "Online Transfer", amount: -40_000,
        pending: true),
    ])
    precondition(
      savingsItems(pendingLatest).count == 1 && !savingsItems(pendingLatest)[0].included
        && savingsItems(pendingLatest)[0].uncertain)

    // Weak matches never relabel or exclude a bill. The money still leaves checking, so the
    // bill keeps its amount and inclusion and gains a note.
    let split = [1, 2, 3].flatMap { month in
      [
        tx("sp\(month)", account: "chk", date: d(month, 10), name: "ALLY BANK P2P",
          amount: -40_000),
        tx("sp\(month)a", account: "s1", date: d(month, 11), name: "Deposit", amount: 25_000),
        tx("sp\(month)b", account: "s2", date: d(month, 11), name: "Deposit", amount: 15_000),
      ]
    }
    let weakCases: [(String, [BankTransaction])] = [
      ("delayed", transfers("dl", months: [1, 2, 3], day: 10, lag: 8, amount: 40_000) { _ in
        "ALLY BANK P2P"
      }),
      ("amount", transfers("am", months: [1, 2, 3], day: 10, amount: 40_000, deposit: 39_700) { _ in
        "ALLY BANK P2P"
      }),
      ("split", split),
    ]
    for (label, rows) in weakCases {
      let weak = analyze(rows)
      let bill = weak.suggestions.first!
      precondition(
        weak.suggestions.count == 1 && bill.kind == .bill && bill.included && !bill.uncertain
          && bill.amount == 40_000 && bill.account == "s1" && bill.note!.contains("Rainy day")
          && outcome(weak, "s1") == .flagged, label)
    }
    precondition(outcome(analyze(split), "s2") == .flagged)
    // A near amount that matches only once is not worth a note.
    precondition(
      analyze(
        transfers("n", months: [3], day: 10, amount: 40_000, deposit: 39_700) { _ in "Gym" }
          + [1, 2].map {
            tx("g\($0)", account: "chk", date: d($0, 10), name: "Gym", amount: -40_000)
          }
      ).suggestions.allSatisfy { $0.note == nil })

    // Delayed transfers with changing descriptions are offered for review, not included.
    let delayed = analyze(
      transfers("dc", months: [1, 2, 3], day: 15, lag: 8, amount: 40_000) {
        "Transfer to Ally 0\($0)15"
      })
    let delayedItem = savingsItems(delayed).first!
    precondition(
      delayed.suggestions.count == 1 && !delayedItem.included && delayedItem.uncertain
        && delayedItem.frequency == .monthly && delayedItem.date == d(4, 15)
        && delayedItem.note!.contains("more than 5 days") && delayedItem.history.count == 6)

    // Equal rivals for one deposit are not decided by row ID, in either ID order.
    for swap in [false, true] {
      let tie = analyze(
        [1, 2, 3].flatMap { month in
          [
            tx(swap ? "b\(month)" : "a\(month)", account: "chk", date: d(month, 15),
              name: "Ally Bank P2P", amount: -40_000),
            tx(swap ? "a\(month)" : "b\(month)", account: "chk", date: d(month, 15),
              name: "Landlord Co", amount: -40_000),
            tx("s\(month)", account: "s1", date: d(month, 16), name: "Deposit", amount: 40_000),
          ]
        })
      precondition(
        tie.suggestions.count == 2
          && tie.suggestions.allSatisfy { $0.kind == .bill && $0.included && $0.note != nil })
      // A transfer-like description breaks the tie.
      let preferred = analyze(
        [1, 2, 3].flatMap { month in
          [
            tx(swap ? "b\(month)" : "a\(month)", account: "chk", date: d(month, 15),
              name: "Online Transfer", amount: -40_000),
            tx(swap ? "a\(month)" : "b\(month)", account: "chk", date: d(month, 15),
              name: "Landlord Co", amount: -40_000),
            tx("s\(month)", account: "s1", date: d(month, 16), name: "Deposit", amount: 40_000),
          ]
        })
      let transfer = preferred.suggestions.first { $0.name == "Online Transfer" }!
      let landlord = preferred.suggestions.first { $0.name == "Landlord Co" }!
      precondition(transfer.kind == .savings && transfer.included && transfer.account == "s1")
      precondition(landlord.kind == .bill && landlord.included && landlord.note == nil)
    }

    // One coincidental deposit does not turn a rent series into savings.
    let rent = analyze(
      [1, 2, 3].map {
        tx("r\($0)", account: "chk", date: d($0, 15), name: "Landlord Co", amount: -160_000)
      } + [tx("bonus", account: "s1", date: d(2, 17), name: "Deposit", amount: 160_000)])
    precondition(
      rent.suggestions.count == 1 && rent.suggestions[0].kind == .bill
        && rent.suggestions[0].included && rent.suggestions[0].note != nil)

    // Paychecks stay income even when a savings withdrawal has the same amount and date.
    let payroll = analyze(
      [1, 2, 3, 4].map {
        tx("pay\($0)", account: "chk", date: d($0, 1), name: "Acme Payroll", amount: 250_000)
      } + [
        tx("w1", account: "s1", date: d(2, 1), name: "Withdrawal", amount: -250_000),
        tx("w2", account: "s1", date: d(3, 2), name: "Withdrawal", amount: -250_000),
      ])
    let pay = payroll.suggestions.first { $0.kind == .income }!
    precondition(
      pay.name == "Acme Payroll" && pay.history.count == 4 && pay.included && pay.note == nil
        && pay.date == d(5, 1))
    precondition(outcome(payroll, "s1") == .withdrawalsOnly)
    // Other income near a savings withdrawal keeps its place and gains a note.
    let gig = analyze(
      [1, 2, 3].flatMap { month in
        [
          tx("gig\(month)", account: "chk", date: d(month, 12), name: "Side Gig LLC",
            amount: 30_000),
          tx("gw\(month)", account: "s1", date: d(month, 12), name: "Withdrawal", amount: -29_800),
        ]
      }).suggestions.first { $0.kind == .income }!
    precondition(gig.included && gig.amount == 30_000 && gig.note!.contains("moved from"))

    // What the review says when nothing could be suggested for an account.
    let withdrawals = analyze([
      tx("x1", account: "s1", date: d(3, 3), name: "Withdrawal", amount: -5_000)
    ])
    precondition(outcome(withdrawals, "s1") == .withdrawalsOnly)
    let interest = analyze([
      tx("i1", account: "s1", date: d(3, 31), name: "Interest", amount: 300)
    ])
    precondition(outcome(interest, "s1") == .noMatch && interest.suggestions.isEmpty)
    let stopped = analyze(
      transfers("old", months: [1, 2], day: 5, amount: 40_000) { _ in "Online Transfer" })
    precondition(stopped.suggestions.isEmpty && outcome(stopped, "s1") == .stopped)
    precondition(
      stopped.savings.first { $0.account == "s1" }!.message!.contains("Rainy day")
        && stopped.savings.first { $0.account == "s3" }!.message!.hasPrefix("Old savings"))

    // A savings suggestion found by its description alone is not contradicted by an
    // invitation to add savings again.
    let described = analyze(
      [1, 2, 3].map {
        tx("ds\($0)", account: "chk", date: d($0, 15), name: "Savings transfer", amount: -30_000)
      })
    let describedReport = described.savings.first { $0.account == "s1" }!
    precondition(
      described.suggestions.count == 1 && described.suggestions[0].kind == .savings
        && described.suggestions[0].account == nil && describedReport.outcome == .noActivity
        && describedReport.message!.hasPrefix("We couldn’t link the transfer above"))

    // A schedule with another name and the same amount and dates may already cover the
    // transfer, or may be a different payment. Either way it never counts twice: savings
    // someone planned follows the bank, and anything less sure is shown, left out.
    for (label, existing) in [("savings", "Rainy day fund"), ("rent", "Rent")] {
      let manual = CashSchedule(
        rule: Rule(name: existing, amount: -40_000, start: d(4, 15), frequency: .monthly))
      for rows in [
        transfers("cv", months: [1, 2, 3], day: 15, amount: 40_000) { _ in "Online Transfer" },
        codedRows,
      ] {
        let covered = analyze(rows, plan: savingsPlan([manual]))
        let item = savingsItems(covered).first
        precondition(covered.suggestions.count == 1 && item?.twin?.id == manual.id, label)
        var applied = savingsPlan([manual])
        applied.applyReviewedPayments(covered.suggestions)
        precondition(
          applied.schedules.filter { $0.rule.frequency != .once }.map(\.rule.name) == [existing], label)
        if label == "savings" {
          precondition(
            item!.included && item!.follows && item!.name == existing
              && outcome(covered, "s1") == .scheduled, label)
          continue
        }
        precondition(
          !item!.included && item!.uncertain && item!.note!.hasPrefix("You already have a payment like this")
            && outcome(covered, "s1") == .needsReview,
          label)
      }
    }

    // A transfer-like series stays savings when the savings feed covers less history.
    let shortFeed = analyze(
      [1, 2, 3].map {
        tx("sf\($0)", account: "chk", date: d($0, 15), name: "Online Transfer", amount: -40_000)
      } + [tx("sf3s", account: "s1", date: d(3, 16), name: "Deposit", amount: 40_000)])
    precondition(
      shortFeed.suggestions.count == 1 && shortFeed.suggestions[0].kind == .savings
        && shortFeed.suggestions[0].included && shortFeed.suggestions[0].account == "s1")

    // Two banks that both call an account "Savings" get distinct messages and names.
    var sameNames = savingsPlan()
    sameNames.feed.accounts = [
      account("chk", "Checking"), account("ally", "Ally · Savings", institution: "Ally"),
      account("chase", "Chase · Savings", institution: "Chase"),
    ]
    let sameNamed = sameNames.analyzePayments(from: [], savings: ["ally", "chase"]).savings
    precondition(
      sameNamed.map(\.name) == ["Ally · Savings", "Chase · Savings"]
        && Set(sameNamed.compactMap(\.message)).count == 2)
    // The bank's capitals and brackets are tidied, as in the account list.
    var raw = savingsPlan()
    raw.feed.accounts = [account("chk", "Checking"), account("ally", "SHARE SAVINGS (0001)")]
    precondition(
      raw.analyzePayments(from: [], savings: ["ally"]).savings.map(\.name) == ["Share Savings ·0001"])

    // Applying, then analyzing the same history again, adds nothing twice.
    var applied = savingsPlan()
    applied.applyReviewedPayments(analyze(codedRows, plan: applied).suggestions)
    precondition(applied.schedules.count == 1 && applied.schedules[0].rule.amount == -40_000)
    let again = analyze(codedRows, plan: applied)
    precondition(again.suggestions.isEmpty && outcome(again, "s1") == .alreadyPlanned)

    // Same-named transfers to two accounts and twice-monthly transfers reconcile once each
    // in the live budget, and analyzing the same history again adds nothing.
    for (rows, posted, bills) in [
      (shared, [("lb1", d(4, 20), -20_000)], 20_000),
      (twiceRows, [("lt1", d(4, 15), -20_000)], 20_000),
    ] {
      var plan = savingsPlan()
      plan.applyReviewedPayments(analyze(rows, plan: plan).suggestions)
      precondition(plan.schedules.count == 2)
      let repeated = analyze(rows, plan: plan)
      precondition(repeated.suggestions.isEmpty && outcome(repeated, "s1") == .alreadyPlanned)
      let now = d(4, 21)
      plan.advance(to: now)
      plan.receiveBank(
        BankBatch(
          accounts: plan.feed.accounts,
          transactions: posted.map {
            tx($0.0, account: "chk", date: $0.1, name: "Online Transfer", amount: $0.2)
          }),
        window: DateInterval(start: plan.periodStart, end: now), now: now)
      let budget = plan.automaticBudget!
      precondition(budget.bills == bills && budget.spending == 0, "\(posted)")
    }

    // The live budget matches next month's differently numbered row to the schedule once.
    for (posted, now) in [(d(4, 15), d(4, 16)), (d(4, 14), d(4, 14))] {
      var live = applied
      live.advance(to: now)
      live.receiveBank(
        BankBatch(
          accounts: live.feed.accounts,
          transactions: [
            tx("cApr", account: "chk", date: posted, name: "WEB XFER TO SAV 4821 0415",
              amount: -40_000)
          ]),
        window: DateInterval(start: live.periodStart, end: now), now: now)
      let budget = live.automaticBudget!
      precondition(budget.bills == 40_000 && budget.spending == 0, "\(posted)")
    }
  }

  static func verifyLoanWithWeakSavings() {
    let plan = splitPlan()
    let rows = series("bank", "Online transfer", -35_000, [-44, -14])
      + series("loan", "Payment", 35_000, [-14])
      + series("save", "Deposit", 34_900, [-44])
    for savings: Set<String> in [[], ["save"]] {
      let bills = plan.paymentSuggestions(from: rows, savings: savings).filter {
        $0.kind == .bill && $0.included
      }
      precondition(bills.count == 1 && bills[0].history.count == 2 && bills[0].frequency == .monthly)
    }
  }

  static func verifyEqualSplitSchedules() {
    let days = [-51, -37, -23, -9]
    let first = series("bank", "Acme Payroll", 50_000, days)
    let second = series("joint", "Acme Payroll", 50_000, days)
    let deposits = series("bank", "Acme Payroll", 50_000, [5])
      + series("joint", "Acme Payroll", 50_000, [5])
    var plan = splitPlan()
    let found = plan.paymentSuggestions(from: first + second)
    precondition(found.count == 2 && found.allSatisfy { $0.included })
    plan.applyReviewedPayments(found)
    precondition(plan.schedules.count == 2 && plan.automaticBudget!.income == 200_000)
    for count in [2, 1] {
      var live = plan
      live.today = juneDay(5)
      live.receiveTransactions(Array(deposits.prefix(count)), for: .checking)
      precondition(live.automaticBudget!.income == 200_000)
      live.today = juneDay(6)
      precondition(live.automaticBudget!.income == 100_000 + count * 50_000)

      // Also scan and apply on payday with an import newer than the scan history.
      var joining = splitPlan()
      joining.today = juneDay(5)
      joining.receiveTransactions(Array(deposits.prefix(count)), for: .checking)
      let scanned = joining.paymentSuggestions(from: first + second)
      precondition(scanned.filter { $0.date == juneDay(5) }.count == 2 - count)
      joining.applyReviewedPayments(found)
      precondition(joining.automaticBudget!.income == 200_000)
    }

    var later = splitPlan()
    precondition(later.mapBank(["bank": .checking]))
    later.applyReviewedPayments(later.paymentSuggestions(from: first))
    precondition(later.mapBank(["bank": .checking, "joint": .checking]))
    let added = later.paymentSuggestions(from: first + second)
    precondition(added.count == 1 && added[0].history.first?.account == "joint")
    later.applyReviewedPayments(added)
    precondition(later.automaticBudget!.income == 200_000)

    var saving = splitPlan()
    let debits = series("bank", "Online transfer", -25_000)
      + series("joint", "Online transfer", -25_000)
    let credits = series("save", "Deposit", 25_000) + series("second", "Deposit", 25_000)
    let transfers = saving.paymentSuggestions(from: debits + credits, savings: ["save", "second"])
    precondition(Set(transfers.compactMap(\.account)) == ["save", "second"])
    saving.applyReviewedPayments(transfers)
    precondition(saving.schedules.count == 2 && saving.automaticBudget!.bills == 50_000)
  }

  static func verifyExcludedDrawOnRescan() {
    var plan = splitPlan()
    plan.feed.setLoans([])
    let rows = series("bank", "Juniper Lending advance", 50_000, [-70, -40, -10])
      + series("loan", "Advance", -50_000, [-70, -40, -10])
    let shown = MergedPaymentReview(fresh: plan.paymentSuggestions(from: rows))
    var edited = shown.suggestions
    precondition(edited.count == 1 && edited[0].included && edited[0].kind == .income)
    edited[0].date = juneDay(24)
    let carried = plan.reviewCarryover(shown, reviewed: edited)
    plan.feed.setLoans(["loan"])
    let scan = plan.analyzePayments(from: rows)
    precondition(scan.suggestions.isEmpty)
    let merged = plan.mergeReview(
      scan.suggestions, keeping: carried, excludedIDs: scan.excludedIDs).suggestions
    precondition(merged.count == 1 && !merged[0].included && merged[0].uncertain)
    precondition(merged[0].note != nil && merged[0].date == juneDay(24))
    plan.applyReviewedPayments(merged)
    precondition(plan.schedules.isEmpty)
  }

  static func verifyCheckingBeforeOtherTransfers() {
    let plan = splitPlan()
    let move = series("bank", "Transfer to checking", -50_000)
      + series("joint", "Deposit from 1234", 50_000)
    let earlier = series("bank", "Ally Bank P2P", -50_000, [-75, -45, -15])
    let later = series("save", "Deposit", 50_000, [-73, -43, -13])
    let exact = plan.paymentSuggestions(from: earlier + move + later, savings: ["save"])
    precondition(exact.count == 1 && exact[0].name == "Ally Bank P2P"
      && exact[0].kind == .savings && exact[0].included)

    let online = series("bank", "Online transfer", -50_000)
    let deposit = series("save", "Deposit", 50_000)
    let sameDay = plan.paymentSuggestions(from: move + online + deposit, savings: ["save"])
    precondition(sameDay.count == 1 && sameDay[0].name == "Online transfer"
      && sameDay[0].kind == .savings && sameDay[0].included)

    let loan = series("loan", "Payment", 50_000, [-73, -43, -13])
    let bills = plan.paymentSuggestions(from: earlier + move + loan)
    precondition(bills.count == 1 && bills[0].name == "Ally Bank P2P" && bills[0].included)

    let weakMove = series("bank", "Transfer to checking", -10_000, [-10])
      + series("joint", "Deposit", 10_000, [-10])
    let near = series("bank", "Online transfer", -9_975, [-9])
      + series("save", "Deposit", 9_950, [-10])
    let weak = plan.paymentSuggestions(from: weakMove + near, savings: ["save"])
    precondition(weak.count == 1 && weak[0].amount == 9_975 && !weak[0].included)

    let rivals = online + series("bank", "Other transfer", -50_000)
      + series("joint", "Deposit", 50_000) + deposit
    let tied = plan.paymentSuggestions(from: rivals, savings: ["save"])
    precondition(tied.count == 3 && tied.allSatisfy { $0.uncertain && !$0.included })
  }

  static func verifyPayrollCollisions() {
    let pay = series("bank", "Acme Payroll", 50_000)
    let rent = series("joint", "Rent transfer", -50_000)
    var plan = splitPlan()
    let found = plan.paymentSuggestions(from: pay + rent)
    precondition(found.contains { $0.kind == .income && $0.included })
    precondition(found.contains { $0.kind == .bill && $0.included })
    let loan = series("loan", "Adjustment", -50_000)
    let retained = plan.paymentSuggestions(from: pay + loan)
    precondition(retained.count == 1 && retained[0].kind == .income && retained[0].included)
    plan.receiveTransactions(
      series("bank", "Acme Payroll", 50_000, [1])
        + series("joint", "Rent transfer", -50_000, [1]), for: .checking)
    precondition(plan.automaticBudget!.spending == 50_000)
  }

  static func verifyFlaggedBillAndSeparateTransfer() {
    let plan = splitPlan()
    let bills = series("bank", "Landlord Co", -40_000)
      + series("save", "Unrelated", 39_900)
    let transfers = [-84, -54, -24].flatMap { day in
      series("bank", "WEB XFER TO SAV 4821 \(-day)15", -40_000, [day])
        + series("save", "Deposit", 40_000, [day])
    }
    let found = plan.paymentSuggestions(from: bills + transfers, savings: ["save"])
    precondition(found.contains { $0.kind == .bill && $0.account == "save" })
    precondition(found.contains { $0.kind == .savings && $0.account == "save" })
  }

  static func verifyConfirmedDestinationWins() {
    let rows = series("bank", "Online transfer", -40_000)
      + series("save", "Deposit", 40_000, [-44, -14])
      + series("second", "Unrelated", 39_900, [-74])
    let scan = splitPlan().analyzePayments(from: rows, savings: ["save", "second"])
    precondition(scan.suggestions.count == 1 && scan.suggestions[0].account == "save")
    precondition(scan.savings.first { $0.account == "save" }?.outcome == .scheduled)
  }

  static func verifyExplicitMatchBeforeTransfers() {
    var plan = splitPlan()
    plan.applyReviewedPayments([
      PaymentSuggestion(kind: .savings, name: "Savings", amount: 50_000,
        date: plan.today, frequency: .once)
    ])
    let debit = tx("a", account: "bank", date: plan.today, name: "Online transfer", amount: -50_000)
    let move = tx("b", account: "bank", date: plan.today, name: "Online transfer", amount: -50_000)
    let credit = tx("c", account: "joint", date: plan.today, name: "Deposit", amount: 50_000)
    plan.receiveTransactions([debit, move, credit], for: .checking)
    let occurrence = plan.bankOccurrences(for: debit).first!
    precondition(plan.matchChecking("a", occurrence: occurrence))
    let budget = plan.automaticBudget!
    precondition(budget.bills == 50_000 && budget.spending == 0)
  }

  static func verifySplitReviewIdentity() {
    let plan = splitPlan()
    let first = series("bank", "Acme Payroll", 50_000)
    let second = series("joint", "Acme Payroll", 50_000)
    let shown = MergedPaymentReview(fresh: plan.paymentSuggestions(from: first + second))
    var edited = shown.suggestions
    edited[edited.firstIndex { $0.incomeAccount == "bank" }!].name = "Main Payroll"
    let carried = plan.reviewCarryover(shown, reviewed: edited)
    let fresh = plan.paymentSuggestions(from: second + first)
    let merged = plan.mergeReview(fresh, keeping: carried).suggestions
    precondition(merged.count == 2 && merged.allSatisfy { $0.included && !$0.uncertain })
    precondition(merged.first { $0.incomeAccount == "bank" }?.name == "Main Payroll")
    precondition(merged.first { $0.incomeAccount == "joint" }?.name == "Acme Payroll")

    // The original account is skipped and another receives a smaller check.
    let old = MergedPaymentReview(
      fresh: plan.paymentSuggestions(from: series("bank", "Acme Payroll", 200_000)))
    var revised = old.suggestions
    revised[0].date = juneDay(25)
    let replacement = plan.mergeReview(
      plan.paymentSuggestions(from: second), keeping: plan.reviewCarryover(old, reviewed: revised)
    ).suggestions
    precondition(replacement.count == 2)
    precondition(replacement.contains { $0.amount == 200_000 && !$0.included && $0.uncertain })
    precondition(replacement.contains { $0.amount == 50_000 && $0.included && $0.incomeAccount == "joint" })
  }

  static func verifyLiveTransferNotes() {
    let plan = splitPlan()
    let rows = series("bank", "Online transfer", -10_000, [-9])
      + series("save", "Deposit", 10_000, [-9])
    let scan = plan.analyzePayments(from: rows, savings: ["save"])
    let report = scan.savings[0]
    precondition(report.message(for: scan.suggestions) != nil)
    var reviewed = scan.suggestions
    reviewed[0].included = true
    reviewed[0].uncertain = false
    precondition(report.message(for: reviewed) == nil)
    let carry = plan.reviewCarryover(MergedPaymentReview(fresh: scan.suggestions), reviewed: reviewed)
    let merged = plan.mergeReview(plan.paymentSuggestions(from: rows, savings: ["save"]), keeping: carry)
    precondition(report.message(for: merged.suggestions) == nil)

    let empty = plan.analyzePayments(from: [], savings: ["save"])
    let added = added(.savings, "Rainy day", 10_000, juneDay(15))
    let manual = plan.reviewCarryover(MergedPaymentReview(fresh: []), reviewed: [added])
    let restored = plan.mergeReview([], keeping: manual)
    let note = empty.savings[0].message(for: restored.suggestions)
    precondition(note?.contains("couldn’t link") == true && note?.contains("Add a transfer") == false)
  }

  static func verifyNewTransferRivalsOnRescan() {
    var plan = splitPlan()
    let deposit = series("joint", "Deposit", 50_000)
    let rivals = series("bank", "Online transfer", -50_000)
      + series("bank", "Other transfer", -50_000)
    precondition(plan.mapBank(["joint": .checking]))
    let shown = MergedPaymentReview(fresh: plan.paymentSuggestions(from: deposit))
    var edited = shown.suggestions
    precondition(edited.count == 1 && edited[0].included)
    edited[0].date = juneDay(25)
    let carry = plan.reviewCarryover(shown, reviewed: edited)
    precondition(plan.mapBank(["joint": .checking, "bank": .checking]))
    let fresh = plan.paymentSuggestions(from: deposit + rivals)
    let merged = plan.mergeReview(fresh, keeping: carry)
    let income = merged.suggestions.first { $0.kind == .income }!
    precondition(income.uncertain && !income.included && income.date == juneDay(25))
    var confirmed = merged.suggestions
    edit(&confirmed, "Deposit") {
      $0.uncertain = false
      $0.included = true
    }
    let again = plan.mergeReview(
      plan.paymentSuggestions(from: deposit + rivals),
      keeping: plan.reviewCarryover(merged, reviewed: confirmed))
    precondition(again.suggestions.contains { $0.kind == .income && $0.included && !$0.uncertain })
  }
}

extension PaymentSuggestion {
  func sameReview(as other: PaymentSuggestion) -> Bool {
    kind == other.kind && name == other.name && amount == other.amount && date == other.date
      && frequency == other.frequency && included == other.included
      && uncertain == other.uncertain && card == other.card
  }
}
