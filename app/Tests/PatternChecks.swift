// SPDX-License-Identifier: MPL-2.0
import Foundation

// The shapes real banks send, with made-up people, places and amounts.
@main struct PatternChecks {
  static var failures = [String]()

  static func main() {
    changingCodes()
    twoPaymentsOnePayee()
    looseMonths()
    loans()
    shopping()
    amounts()
    pay()
    moneyFromPeople()
    appsWithoutNames()
    payBesideRepayments()
    subscriptions()
    savingsTransfers()
    renamedPay()
    olderPlans()
    laterScans()
    secondPayments()
    typedByHand()
    typedThenConnected()
    cardPayoffs()
    setAmounts()
    shortMonths()
    paidCycles()
    settling()
    changingBills()
    plannedPurchases()
    replacedHolds()
    cancelledThenFinal()
    twoPaychecksPlanned()
    appsNamingNobody()
    acceptingTogether()
    precondition(failures.isEmpty, failures.joined(separator: "\n"))
    print("Payment patterns, renamed payments, loans and card due dates passed")
  }

  // MARK: Helpers

  static func day(_ month: Int, _ day: Int) -> Date {
    cal.date(from: DateComponents(year: 2026, month: month, day: day))!
  }

  static let today = day(6, 15)

  static func row(
    _ account: String, _ name: String, _ amount: Int, _ date: Date, payee: String? = nil,
    payment: Bool = false, id: String? = nil
  ) -> BankTransaction {
    BankTransaction(
      id: id ?? "\(account)|\(name)|\(amount)|\(date.timeIntervalSince1970)", account: account,
      date: date, name: name, amount: amount, pending: false, payment: payment, payee: payee)
  }

  static func rows(
    _ account: String, _ name: String, _ amount: Int, _ dates: [Date], payee: String? = nil
  ) -> [BankTransaction] {
    dates.map { row(account, name, amount, $0, payee: payee) }
  }

  // Checking, two savings accounts, a loan and a card, all updated today.
  static func home(owed: Int = 0, history: [BankTransaction] = []) -> (plan: Plan, card: Card) {
    var plan = Plan.personal(on: today)
    let card = plan.saveCard(.primary, name: "Harbor card")!
    func account(_ id: String, _ name: String, _ balance: Int) -> BankAccount {
      BankAccount(
        id: id, name: name, currency: "USD", balance: balance, available: nil, updated: today)
    }
    plan.feed.linked = true
    plan.feed.accounts = [
      account("chk", "Everyday checking", 400_000), account("sav", "Rainy day", 900_000),
      account("roth", "Retirement", 900_000), account("loan", "Car loan", -900_000),
      account("card", "Harbor card", -owed),
    ]
    precondition(plan.mapBank(["chk": .checking, "card": .card(card)]))
    plan.feed.setLoans(["loan"])
    receive(history, into: &plan)
    return (plan, card)
  }

  static func receive(_ history: [BankTransaction], into plan: inout Plan) {
    plan.feed.accounts = plan.feed.accounts.map {
      BankAccount(
        id: $0.id, name: $0.name, currency: $0.currency, balance: $0.balance, available: nil,
        updated: plan.today)
    }
    plan.receiveBank(
      BankBatch(
        accounts: plan.feed.accounts,
        transactions: history.filter { ["chk", "card"].contains($0.account) }),
      window: DateInterval(start: plan.periodStart, end: plan.today), now: plan.today)
  }

  static func find(_ history: [BankTransaction], in plan: Plan? = nil) -> [PaymentSuggestion] {
    (plan ?? home().plan).analyzePayments(from: history, savings: ["sav", "roth"]).suggestions
  }

  static func show(_ list: [PaymentSuggestion]) -> String {
    list.map {
      "\($0.kind) \($0.name) \($0.amount) \($0.date) \($0.frequency) \($0.included) \($0.note ?? "")"
    }.joined(separator: "\n")
  }

  static func check(
    _ passed: Bool, _ list: [PaymentSuggestion] = [], _ line: Int = #line
  ) {
    guard !passed else { return }
    failures.append("line \(line)\n\(show(list))")
  }

  // MARK: Finding payments

  static func changingCodes() {
    // The code changes every time. The payee doesn't.
    let named = [
      row("chk", "OAKFIN INVEST FUNDS K10042917 WEB ID: 2000000001", -12_400, day(4, 8), payee: "Oakfin"),
      row("chk", "OAKFIN INVEST FUNDS K77310258 WEB ID: 2000000001", -12_400, day(5, 8), payee: "Oakfin"),
      row("chk", "OAKFIN INVEST FUNDS K50911774 WEB ID: 2000000001", -12_400, day(6, 8), payee: "Oakfin"),
    ]
    var found = find(named)
    check(found.count == 1 && found[0].name == "Oakfin" && found[0].amount == 12_400, found)
    check(found[0].frequency == .monthly && found[0].date == day(7, 8), found)
    // Older entries and some banks have no payee.
    let bare = [
      row("chk", "BRIGHT POWER CO PPD ID: 1000000001 REF 88120044", -8_450, day(4, 20)),
      row("chk", "BRIGHT POWER CO PPD ID: 1000000001 REF 90417733", -9_100, day(5, 20)),
      row("chk", "BRIGHT POWER CO PPD ID: 1000000001 REF 13350926", -8_800, day(3, 20)),
    ]
    found = find(bare)
    check(found.count == 1 && found[0].date == day(6, 20) && found[0].included, found)
    check(!found[0].name.contains("90417733") && !found[0].name.contains("1000000001"), found)
    // One dash, asterisk or month name shouldn't split a payee.
    let months = [
      row("chk", "HILL HOA * APR DUES", -21_000, day(4, 3)),
      row("chk", "HILL HOA * MAY DUES", -21_000, day(5, 3)),
      row("chk", "HILL HOA * JUN DUES", -21_000, day(6, 3)),
    ]
    found = find(months)
    check(found.count == 1 && found[0].date == day(7, 3), found)
  }

  static func twoPaymentsOnePayee() {
    // Two phone lines at one company, two days apart, at different prices.
    var history = rows("chk", "NORTHWAVE MOBILE BILL", -4_650, [day(4, 2), day(5, 2), day(6, 2)])
      + rows("chk", "NORTHWAVE MOBILE BILL", -7_150, [day(4, 4), day(5, 4), day(6, 4)])
    var found = find(history)
    check(found.map(\.amount) == [4_650, 7_150], found)
    check(found.map(\.date) == [day(7, 2), day(7, 4)] && found.allSatisfy(\.included), found)
    // Applying both adds both, and a new scan finds neither again.
    var plan = home(history: history).plan
    plan.applyReviewedPayments(found)
    check(plan.schedules.map(\.rule.amount) == [-4_650, -7_150], found)
    check(plan.schedules.map(\.rule.start) == [day(7, 2), day(7, 4)], found)
    check(find(history, in: plan).isEmpty, find(history, in: plan))

    // The same price on both, and one bill hasn't come yet this month.
    history = rows("chk", "NORTHWAVE MOBILE BILL", -4_650, [day(3, 28), day(4, 28), day(5, 28)])
      + rows("chk", "NORTHWAVE MOBILE BILL", -4_650, [day(4, 6), day(5, 6), day(6, 6)])
    found = find(history)
    check(found.count == 2 && found.map(\.date) == [day(6, 28), day(7, 6)], found)
    plan = home(history: history).plan
    plan.applyReviewedPayments(found)
    check(plan.schedules.count == 2 && find(history, in: plan).isEmpty, find(history, in: plan))

    // Equal payments that leave on the same day go to different places.
    for count in 2...3 {
      history = [day(4, 9), day(5, 9), day(6, 9)].flatMap { date in
        (0..<count).map { row("chk", "CITY BANK TRANSFER", -15_300, date, id: "\($0) \(date)") }
      }
      found = find(history)
      check(found.count == count, found)
      check(found.allSatisfy { $0.amount == 15_300 && $0.date == day(7, 9) }, found)
    }

    // A loan and a card at one bank share a name. The card isn't connected.
    history = rows("chk", "CITY BANK WEB PYMT", -31_250, [day(4, 11), day(5, 11), day(6, 11)])
      + rows("loan", "Payment received", 31_250, [day(4, 11), day(5, 11), day(6, 11)])
      + [(4, 22, 18_410), (5, 21, 9_935), (5, 29, 4_120)].map { month, date, amount in
        row("chk", "CITY BANK WEB PYMT", -amount, day(month, date))
      }
    found = find(history)
    check(found.contains { $0.kind == .bill && $0.amount == 31_250 && $0.included }, found)
    check(!found.contains { $0.included && $0.amount != 31_250 }, found)
  }

  static func looseMonths() {
    // Equal amounts whose day moves around are still monthly.
    var found = find(rows("chk", "ELM STREET RENT", -140_000, [day(3, 30), day(5, 4), day(6, 2)]))
    check(found.count == 1 && found[0].frequency == .monthly && found[0].included, found)
    check((day(6, 28)...day(7, 5)).contains(found[0].date), found)
    // Three payments that come every 20 days aren't.
    found = find(rows("chk", "ELM STREET SUPPLY", -14_600, [day(4, 20), day(5, 10), day(5, 30)]))
    check(!found.contains { $0.frequency == .monthly }, found)
    // Nor is something earlier each time. That's another rhythm.
    found = find(
      rows("card", "Drift Shop", -2_050, [day(3, 20), day(4, 16), day(5, 13), day(6, 9)]))
    check(found.isEmpty, found)
  }

  static func loans() {
    // Two payments are enough when the loan account shows both, even on moving dates.
    var history = rows("chk", "ONLINE PAYMENT", -38_900, [day(4, 21), day(6, 1)])
      + rows("loan", "Payment", 38_900, [day(4, 22), day(6, 2)])
    var found = find(history)
    check(found.count == 1 && found[0].kind == .bill && found[0].included, found)
    check(found[0].frequency == .monthly && found[0].amount == 38_900, found)
    check(found[0].note?.contains("Car loan") == true, found)
    check(found[0].note?.contains("check the next date") == true, found)
    check((day(6, 21)...day(7, 3)).contains(found[0].date), found)
    // One late payment doesn't move the date for good.
    history = rows("chk", "ONLINE PAYMENT", -38_900, [day(3, 21), day(4, 21), day(6, 4)])
      + rows("loan", "Payment", 38_900, [day(3, 21), day(4, 21), day(6, 4)])
    found = find(history)
    check(found.count == 1 && (day(6, 18)...day(6, 25)).contains(found[0].date), found)
    // Without the loan account, two uneven payments prove nothing.
    found = find(rows("chk", "ONLINE PAYMENT", -38_900, [day(4, 21), day(6, 1)]))
    check(!found.contains(where: \.included), found)
  }

  static func shopping() {
    for (name, amounts, dates) in [
      ("Two prices", [2_050, 3_100], [day(5, 10), day(6, 10)]),
      ("A week apart", [1_450, 1_450], [day(6, 3), day(6, 10)]),
      ("Two weeks apart", [1_450, 1_450], [day(5, 27), day(6, 10)]),
      ("Weekly lunch", [1_210, 1_547, 980], [day(5, 27), day(6, 3), day(6, 10)]),
    ] {
      let history = zip(amounts, dates).map { row("card", "\(name) Deli", -$0, $1) }
      check(find(history).isEmpty, find(history))
      let debit = zip(amounts, dates).map { row("chk", "\(name) Deli", -$0, $1) }
      check(find(debit).isEmpty, find(debit))
    }
    // Four equal purchases among many others at one shop are chance.
    let busy = [(3, 20), (4, 2), (4, 20), (5, 20)].map { row("card", "Corner Shop", -1_200, day($0, $1)) }
      + [(3, 25, 940), (4, 5, 2_315), (4, 13, 1_777), (4, 29, 655), (5, 8, 3_020), (6, 1, 1_105)]
      .map { row("card", "Corner Shop", -$2, day($0, $1)) }
    check(find(busy).isEmpty, find(busy))
  }

  static func amounts() {
    let dates = [day(3, 12), day(4, 12), day(5, 12), day(6, 12)]
    func amount(_ name: String, _ values: [Int]) -> (Int, Bool) {
      let used = dates.suffix(values.count)
      let found = find(zip(values, used).map { row("card", name, -$0, $1) })
      check(found.count == 1 && found[0].date == day(7, 12), found)
      return (found[0].amount, found[0].variable)
    }
    // A price change means the new price, not something in between.
    check(amount("Stream Box", [1_299, 1_299, 1_299, 1_599]) == (1_599, false))
    check(amount("Stream Box", [2_650, 5_100, 3_700]) == (3_700, false))
    // A meter's bill is different every month.
    check(amount("Tidewater Electric", [8_013, 9_127, 8_646]) == (8_595, true))
  }

  static func pay() {
    let fridays = [day(4, 17), day(5, 1), day(5, 15), day(5, 29), day(6, 12)]
    var found = find(rows("chk", "LUMEN WORKS PAYROLL PPD ID: 1000000001", 210_000, fridays))
    check(found.count == 1 && found[0].frequency == .biweekly && found[0].included, found)
    check(found[0].amount == 210_000 && found[0].date == day(6, 26), found)
    // A bonus doesn't become the usual pay. A raise does once it repeats.
    func paid(_ values: [Int]) -> Int {
      let list = find(zip(values, fridays).map { row("chk", "LUMEN WORKS PAYROLL", $0, $1) })
      check(list.count == 1, list)
      return list[0].amount
    }
    check(paid([210_000, 210_000, 210_000, 210_000, 460_000]) == 210_000)
    check(paid([210_000, 210_000, 210_000, 225_000, 225_000]) == 225_000)
    // The 15th and the last day of the month are two monthly paydays, not every two weeks.
    found = find(
      rows(
        "chk", "LUMEN WORKS PAYROLL", 210_000,
        [day(3, 31), day(4, 15), day(4, 30), day(5, 15), day(5, 29), day(6, 15)]))
    check(found.count == 2 && found.allSatisfy { $0.frequency == .monthly && $0.included }, found)
    check(found.allSatisfy { $0.amount == 210_000 }, found)
    // Even when a short run of them is about two weeks apart each time.
    found = find(
      rows("chk", "LUMEN WORKS PAYROLL", 210_000, [day(4, 15), day(4, 30), day(5, 15), day(5, 29)]))
    check(found.count == 2 && found.allSatisfy { $0.frequency == .monthly }, found)
    // Pay seen once asks for the next date.
    found = find([row("chk", "LUMEN WORKS PAYROLL", 210_000, day(6, 12))])
    check(found.count == 1 && found[0].uncertain && !found[0].included, found)
    // Saying yes to one paycheck would leave later months without income.
    check(found[0].needsDates && found[0].note?.contains("only one paycheck") == true, found)
    check(found[0].frequency != .once, found)
    check(find(rows("chk", "LUMEN WORKS PAYROLL", 210_000, fridays)).allSatisfy { !$0.needsDates })
    // Cents of interest aren't income to plan around.
    check(find(rows("chk", "INTEREST PAYMENT", 12, [day(3, 31), day(4, 30), day(5, 31)])).isEmpty)
  }

  static func moneyFromPeople() {
    let dates = [day(4, 5), day(5, 5), day(6, 5)]
    var found = find(rows("chk", "ZELLE PAYMENT FROM WREN DOYLE 100", 65_000, dates))
    check(found.count == 1 && found[0].kind == .income && found[0].amount == 65_000, found)
    check(found[0].uncertain && !found[0].included && found[0].date == day(7, 5), found)
    check(found[0].note?.contains("Zelle") == true, found)
    found = find(rows("chk", "BRAMBLE CO REIMBURSEMENT", 6_180, dates))
    check(found.count == 1 && found[0].uncertain && !found[0].included, found)
    check(found[0].note?.contains("paid back") == true, found)
    // Different amounts, or only two, don't repeat well enough to ask about.
    found = find(zip([2_150, 6_400, 1_875], dates).map { row("chk", "ZELLE PAYMENT FROM WREN DOYLE", $0, $1) })
    check(found.isEmpty, found)
    check(find(rows("chk", "ZELLE PAYMENT FROM WREN DOYLE", 65_000, [day(5, 5), day(6, 5)])).isEmpty)
    // Paying a person every month is offered, but left for a yes.
    found = find(rows("chk", "ZELLE PAYMENT TO WREN DOYLE", -65_000, dates))
    check(found.count == 1 && found[0].kind == .bill && !found[0].included, found)
  }

  // Some banks name only the service as the payee. The person is in the bank's text.
  static func appsWithoutNames() {
    let dates = [day(4, 5), day(5, 5), day(6, 5)]
    let rent = rows("chk", "ZELLE PAYMENT TO IVY MARSH", -98_000, dates, payee: "Zelle")
    let lessons = rows(
      "chk", "ZELLE PAYMENT TO WREN DOYLE", -6_400, [day(4, 11), day(5, 11), day(6, 11)],
      payee: "Zelle")
    let once = [
      row("chk", "ZELLE PAYMENT TO TESS LORNE", -2_350, day(5, 19), payee: "Zelle"),
      row("chk", "ZELLE PAYMENT FROM TESS LORNE", 41_000, day(6, 8), payee: "Zelle"),
    ]
    let found = find(rent + lessons + once)
    check(Set(found.map(\.merchant)).count == 2 && found.count == 2, found)
    check(found.map(\.amount).sorted() == [6_400, 98_000], found)
    // Money from one person doesn't undo a payment to another.
    let mixed = rent + [row("chk", "ZELLE PAYMENT FROM WREN DOYLE", 98_000, day(6, 9), payee: "Zelle")]
    check(find(mixed).contains { $0.kind == .bill && $0.history.count == 3 }, find(mixed))
    let transfers = rows("chk", "ZELLE TRANSFER TO IVY MARSH", -98_000, dates, payee: "Zelle")
      + [row("chk", "ZELLE TRANSFER FROM WREN DOYLE", 98_000, day(6, 9), payee: "Zelle")]
    check(find(transfers).contains { $0.kind == .bill && $0.history.count == 3 }, find(transfers))
    // Moving money to savings and straight back is nothing to plan.
    let back = [
      row("chk", "ONLINE TRANSFER TO SAV", -13_370, day(6, 4)),
      row("sav", "Deposit", 13_370, day(6, 4)),
      row("chk", "ONLINE TRANSFER FROM SAV", 13_370, day(6, 9)),
    ]
    check(find(back).isEmpty, find(back))
    // Nor does it pay someone else's rent.
    var plan = home(history: rent).plan
    plan.applyReviewedPayments(
      find(rent, in: plan).map {
        var item = $0
        item.included = true
        item.uncertain = false
        return item
      })
    check(plan.schedules.count == 1)
    plan.advance(to: day(7, 6))
    func due() -> Bool { !AutomaticBudget.overdueCash(for: plan).isEmpty }
    receive([row("chk", "ZELLE PAYMENT TO WREN DOYLE", -60_000, day(7, 5), payee: "Zelle")], into: &plan)
    check(due())
    receive(
      [
        row("chk", "ZELLE PAYMENT TO WREN DOYLE", -60_000, day(7, 5), payee: "Zelle"),
        row("chk", "ZELLE PAYMENT TO IVY MARSH", -98_000, day(7, 5), payee: "Zelle"),
      ], into: &plan)
    check(!due())
  }

  // An employer also pays back expenses. Neither says anything about the other.
  static func payBesideRepayments() {
    let fridays = [day(4, 17), day(5, 1), day(5, 15), day(5, 29), day(6, 12)]
    let pay = rows("chk", "LUMEN WORKS PAYROLL", 210_000, fridays, payee: "Lumen Works")
    func income(_ extra: [BankTransaction]) -> [PaymentSuggestion] {
      find(pay + extra).filter { $0.kind == .income }
    }
    func isPay(_ item: PaymentSuggestion) -> Bool {
      item.amount == 210_000 && item.included && !item.uncertain && item.frequency == .biweekly
        && item.date == day(6, 26)
    }
    // The newest row is a refund, a one-off repayment, or a third regular one.
    var found = income([row("chk", "LUMEN WORKS REFUND", 3_350, day(6, 14), payee: "Lumen Works")])
    check(found.count == 1 && found.allSatisfy(isPay), found)
    found = income([
      row("chk", "LUMEN WORKS EXPENSE REIMB", 8_365, day(6, 14), payee: "Lumen Works")
    ])
    check(found.count == 1 && found.allSatisfy(isPay), found)
    let repaid = rows(
      "chk", "LUMEN WORKS EXPENSE REIMB", 7_650, [day(4, 13), day(5, 13), day(6, 13)],
      payee: "Lumen Works")
    found = income(repaid)
    check(found.filter(isPay).count == 1 && found.count == 2, found)
    // A newer paycheck doesn't vouch for the repayments.
    let earlier = rows(
      "chk", "LUMEN WORKS EXPENSE REIMB", 7_650, [day(4, 8), day(5, 8), day(6, 8)],
      payee: "Lumen Works")
    for list in [repaid, earlier] {
      let extra = income(list).filter { !isPay($0) }
      check(extra.count == 1 && extra[0].amount == 7_650 && !extra[0].included, extra)
      check(extra.first?.note?.contains("paid back") == true, extra)
    }
  }

  static func subscriptions() {
    // One more purchase at the same price doesn't hide a subscription.
    var found = find(rows("card", "Pixel Vault", -999, [day(4, 7), day(5, 7), day(5, 19), day(6, 7)]))
    check(found.count == 1 && found[0].frequency == .monthly && found[0].date == day(7, 7), found)
    // Two plans from one store.
    found = find(
      rows("card", "Pixel Vault", -999, [day(4, 7), day(5, 7), day(6, 7)])
        + rows("card", "Pixel Vault", -299, [day(4, 23), day(5, 23), day(3, 23)]))
    check(found.map(\.amount).sorted() == [299, 999], found)
    check(found.map(\.date) == [day(6, 23), day(7, 7)], found)
    // Money back, then no charge when one was due: it was cancelled.
    let ended = rows("card", "Pixel Vault", -4_150, [day(3, 13), day(4, 13), day(5, 13)])
    check(find(ended).count == 1, find(ended))
    check(find(ended + [row("card", "Pixel Vault", 1_350, day(5, 20))]).isEmpty)
    // A few cents a month isn't worth planning.
    check(find(rows("card", "Pixel Cloud", -7, [day(4, 2), day(5, 2), day(6, 2)])).isEmpty)
    // Nothing for two months: it ended.
    check(find(rows("card", "Pixel Vault", -999, [day(2, 7), day(3, 7), day(4, 7)])).isEmpty)
    // A card the bank updates once a month can't show the latest charge yet.
    var (plan, _) = home()
    plan.feed.accounts = plan.feed.accounts.map {
      $0.id != "card" ? $0
        : BankAccount(
          id: $0.id, name: $0.name, currency: "USD", balance: 0, available: nil, updated: day(5, 18))
    }
    found = find(rows("card", "Pixel Vault", -999, [day(3, 9), day(4, 9), day(5, 9)]), in: plan)
    check(found.count == 1 && found[0].date == day(7, 9), found)
  }

  static func savingsTransfers() {
    // One name moves money to two accounts on the same day, plus a one-off.
    let dates = [day(4, 10), day(5, 11), day(6, 10)]
    var history = rows("chk", "ONLINE TRANSFER", -20_000, dates)
      + rows("chk", "ONLINE TRANSFER", -35_000, dates)
      + rows("sav", "Deposit", 20_000, dates) + rows("roth", "Contribution", 35_000, dates)
      + [row("chk", "ONLINE TRANSFER", -7_700, day(5, 26))]
    let found = find(history).filter { $0.kind == .savings }
    check(found.count == 2 && found.allSatisfy { $0.included && $0.frequency == .monthly }, found)
    check(Set(found.map { "\($0.account ?? "") \($0.amount)" }) == ["sav 20000", "roth 35000"], found)

    // Two transfers of different amounts aren't a habit.
    let two = [(5, 27, 6_180), (6, 10, 21_400)].flatMap { month, date, amount in
      [
        row("chk", "OAKFIN INVEST TRANSFER WEB ID: 2000000001", -amount, day(month, date), payee: "Oakfin"),
        row("sav", "Deposit", amount, day(month, date)),
      ]
    }
    check(!find(two).contains(where: \.included), find(two))

    // Savings shared only its newest deposit. Checking remembers the rest, on uneven dates.
    history = rows("chk", "KESTREL INVEST", -35_000, [day(3, 24), day(4, 6), day(5, 29), day(6, 9)])
      + [row("roth", "Contribution", 35_000, day(6, 9))]
    let notes = find(history).compactMap(\.note).joined()
    check(!notes.contains("only one transfer"), find(history))
    check(notes.contains("Checking shows 4 payments like this"), find(history))
    let single = find([
      row("chk", "KESTREL INVEST", -35_000, day(6, 9)), row("roth", "Contribution", 35_000, day(6, 9)),
    ])
    check(single.compactMap(\.note).joined().contains("only one transfer"), single)
  }

  // MARK: Payments already in the plan

  static let payRows = rows(
    "chk", "PAYROLL CO PPD ID: 123456", 210_000,
    [day(4, 17), day(5, 1), day(5, 15), day(5, 29), day(6, 12)])

  static func income(_ plan: Plan) -> Int {
    plan.schedules.filter { $0.rule.amount > 0 }.reduce(0) { $0 + $1.rule.amount }
  }

  // Someone calls their pay "Paycheck". The next scan must not offer it, or add it, again.
  static func renamedPay() {
    var plan = home(history: payRows).plan
    var review = find(payRows, in: plan)
    check(review.count == 1 && review[0].kind == .income && review[0].included, review)
    review[0].name = "Paycheck"
    plan.applyReviewedPayments(review)
    check(plan.schedules.count == 1 && plan.schedules[0].rule.name == "Paycheck", review)
    check(plan.schedules[0].rule.merchant == payRows[0].merchant, review)

    let again = find(payRows, in: plan)
    check(again.isEmpty, again)
    plan.applyReviewedPayments(again)
    check(income(plan) == 210_000)
    // Even the same review applied twice adds nothing.
    plan.applyReviewedPayments(review)
    check(income(plan) == 210_000)
    // Nor after the next payday, or a raise.
    plan.today = day(6, 27)
    let later = payRows + [row("chk", "PAYROLL CO PPD ID: 123456", 218_000, day(6, 26))]
    receive(later, into: &plan)
    check(find(later, in: plan).isEmpty, find(later, in: plan))
    check(income(plan) == 210_000)

    // Going back and scanning again keeps the new name on one payment.
    let fresh = home(history: payRows).plan
    let shown = MergedPaymentReview(fresh: find(payRows, in: fresh))
    var edited = shown.suggestions
    edited[0].name = "Paycheck"
    let merged = fresh.mergeReview(
      find(payRows, in: fresh), keeping: fresh.reviewCarryover(shown, reviewed: edited))
    check(merged.suggestions.map(\.name) == ["Paycheck"], merged.suggestions)
  }

  // Earlier versions saved the bank's own words as the name, and no payee.
  static func olderPlans() {
    var plan = home(history: payRows).plan
    plan.schedules = [
      CashSchedule(
        rule: Rule(
          name: "PAYROLL CO PPD ID: 123456", amount: 210_000, start: day(6, 26),
          frequency: .biweekly, until: Rule.never, ends: false))
    ]
    check(find(payRows, in: plan).isEmpty, find(payRows, in: plan))
    let bills = [
      row("chk", "OAKFIN INVEST FUNDS K10042917 WEB ID: 2000000001", -12_400, day(4, 8), payee: "Oakfin"),
      row("chk", "OAKFIN INVEST FUNDS K77310258 WEB ID: 2000000001", -12_400, day(5, 8), payee: "Oakfin"),
      row("chk", "OAKFIN INVEST FUNDS K50911774 WEB ID: 2000000001", -12_400, day(6, 8), payee: "Oakfin"),
    ]
    plan.schedules = [
      CashSchedule(
        rule: Rule(
          name: bills[1].name, amount: -12_400, start: day(7, 8), frequency: .monthly,
          until: Rule.never, ends: false))
    ]
    check(find(bills, in: plan).isEmpty, find(bills, in: plan))
    // The same goes for card subscriptions.
    let charges = [day(4, 7), day(5, 7), day(6, 7)].map {
      row("card", "PIXELVAULT* 88AB12 HTTPSPIXEL", -999, $0, payee: "Pixel Vault")
    }
    check(find(charges, in: plan).count == 1, find(charges, in: plan))
    plan.rules = [
      Rule(
        name: "PIXELVAULT* 88AB12 HTTPSPIXEL", amount: 999, start: day(7, 7), frequency: .monthly,
        until: day(12, 31))
    ]
    check(find(charges, in: plan).isEmpty, find(charges, in: plan))
    plan.rules = []
    var renamed = find(charges, in: plan)
    renamed[0].name = "Photo storage"
    plan.applyReviewedPayments(renamed)
    check(plan.rules.count == 1 && find(charges, in: plan).isEmpty, find(charges, in: plan))
  }

  // Weeks later, a scan with newer bank rows finds what's planned, not something new.
  static func laterScans() {
    // A loan's day moved by a week.
    let dates = [day(4, 2), day(5, 12), day(6, 2)]
    let loan = rows("chk", "ONLINE PAYMENT", -38_900, dates) + rows("loan", "Payment", 38_900, dates)
    var plan = home(history: loan).plan
    var found = find(loan, in: plan)
    check(found.count == 1, found)
    found[0].name = "Car"
    plan.applyReviewedPayments(found)
    // The bill remembers which loan it pays, so the long view counts it once.
    check(plan.schedules.map(\.paysLoan) == ["loan"])
    let more = [day(7, 11), day(8, 1)]
    let later = loan + rows("chk", "ONLINE PAYMENT", -38_900, more)
      + rows("loan", "Payment", 38_900, more)
    plan.today = day(8, 3)
    receive(later, into: &plan)
    check(find(later, in: plan).isEmpty, find(later, in: plan))

    // Someone who is paid every two weeks can plan it by the month. Ask before adding both.
    plan = home(history: payRows).plan
    found = find(payRows, in: plan)
    found[0].frequency = .monthly
    found[0].date = day(7, 1)
    plan.applyReviewedPayments(found)
    found = find(payRows, in: plan)
    check(found.count == 1 && found[0].uncertain && !found[0].included, found)
    check(found[0].note?.contains("already have a paycheck like this") == true, found)
    plan.applyReviewedPayments(found)
    check(income(plan) == 210_000)

    // Planned transfers aren't leftovers to check.
    let moves = [day(4, 10), day(5, 10), day(6, 10)]
    let transfers = rows("chk", "ONLINE TRANSFER", -20_000, moves)
      + rows("chk", "ONLINE TRANSFER", -35_000, moves)
      + rows("sav", "Deposit", 20_000, moves) + rows("roth", "Contribution", 35_000, moves)
    plan = home(history: transfers).plan
    plan.applyReviewedPayments(find(transfers, in: plan))
    let scan = plan.analyzePayments(from: transfers, savings: ["sav", "roth"])
    check(plan.schedules.count == 2 && scan.suggestions.isEmpty, scan.suggestions)
    check(scan.savings.allSatisfy { $0.outcome == .alreadyPlanned }, scan.suggestions)
  }

  static func secondPayments() {
    // The plan has one phone line. The other is real and still shows.
    let lines = rows("chk", "NORTHWAVE MOBILE BILL", -4_650, [day(4, 2), day(5, 2), day(6, 2)])
      + rows("chk", "NORTHWAVE MOBILE BILL", -4_650, [day(4, 6), day(5, 6), day(6, 6)])
    var plan = home(history: lines).plan
    let both = find(lines, in: plan)
    check(both.count == 2, both)
    plan.applyReviewedPayments([both[0]])
    let other = find(lines, in: plan)
    check(other.count == 1 && other[0].alongside == 1, other)
    plan.applyReviewedPayments(other)
    check(plan.schedules.count == 2 && find(lines, in: plan).isEmpty, find(lines, in: plan))
  }

  static func typedByHand() {
    // "Rent" typed before the bank was connected is the same payment, so it follows the bank.
    let rent = rows("chk", "ELM STREET HOMES", -140_000, [day(4, 2), day(5, 2), day(6, 2)])
    var plan = home(history: rent).plan
    plan.schedules = [
      CashSchedule(
        rule: Rule(
          name: "Rent", amount: -140_000, start: day(7, 1), frequency: .monthly, until: Rule.never,
          ends: false))
    ]
    var found = find(rent, in: plan)
    check(found.count == 1 && found[0].included && found[0].follows, found)
    check(found[0].name == "Rent" && found[0].twin?.id == plan.schedules[0].id, found)
    check(found[0].note?.contains("Follows Elm Street Homes") == true, found)
    // A different amount is a different bill.
    plan.schedules[0].rule.amount = -90_000
    found = find(rent, in: plan)
    check(found.count == 1 && found[0].included && found[0].note == nil, found)
    // Two of them could be this one, so neither replaces it without asking.
    plan.schedules = [typed("Rent", -140_000, day(7, 1), .monthly)]
    let garage = rows("chk", "OAK GARAGES", -140_000, [day(4, 3), day(5, 3), day(6, 3)])
    found = find(rent + garage, in: plan)
    check(found.count == 2 && found.filter(\.included).count == 1, found)
    check(!found.contains { $0.follows } && found.filter { $0.twin != nil }.count == 1, found)
  }

  static func typed(_ name: String, _ amount: Int, _ start: Date, _ frequency: Frequency)
    -> CashSchedule
  {
    CashSchedule(
      rule: Rule(
        name: name, amount: amount, start: start, frequency: frequency, until: Rule.never,
        ends: false))
  }

  // Someone types their pay and bills, then connects a bank. Accepting the review as it
  // comes must leave one of each.
  static func typedThenConnected() {
    let pay = rows(
      "chk", "ACME CORP PAYROLL", 241_266, [day(5, 1), day(5, 15), day(5, 29), day(6, 12)])
    let rent = rows("chk", "ELM STREET HOMES", -140_000, [day(4, 2), day(5, 2), day(6, 2)])
    let moves = [day(4, 10), day(5, 10), day(6, 10)]
    let saved = rows("chk", "ONLINE TRANSFER", -20_000, moves) + rows("sav", "Deposit", 20_000, moves)
    let cases: [(String, [BankTransaction], CashSchedule, sure: Bool)] = [
      ("pay", pay, typed("Paycheck", 240_000, day(6, 27), .biweekly), true),
      ("one paycheck", [pay[3]], typed("Paycheck", 240_000, day(6, 27), .biweekly), true),
      ("pay, another week", pay, typed("Paycheck", 240_000, day(6, 19), .biweekly), false),
      ("pay by the month", pay, typed("Salary", 500_000, day(7, 1), .monthly), false),
      ("pay before taxes", pay, typed("Acme job", 330_000, day(6, 26), .biweekly), false),
      ("rent", rent, typed("Rent", -140_000, day(7, 1), .monthly), true),
      ("rent, rounded", rent, typed("Rent", -145_000, day(7, 1), .monthly), false),
      ("rent, another day", rent, typed("Rent", -140_000, day(6, 20), .monthly), false),
      ("savings", saved, typed("Savings", -20_000, day(7, 9), .monthly), true),
      ("savings, vague name", saved, typed("Set aside", -20_000, day(7, 9), .monthly), false),
    ]
    func series(_ plan: Plan) -> [Rule] {
      plan.schedules.map(\.rule).filter { $0.frequency != .once && $0.until >= plan.today }
    }
    for (label, history, planned, sure) in cases {
      let before = {
        var plan = home(history: history).plan
        plan.schedules = [planned]
        return plan
      }()
      func expect(_ passed: Bool, _ what: String, _ plan: Plan) {
        guard !passed else { return }
        failures.append(
          "\(label), \(what): \(series(plan).map { "\($0.name) \($0.amount) \($0.frequency) \($0.start)" })")
      }
      let found = find(history, in: before)
      check(found.count == 1 && found[0].twin?.id == planned.id, found)
      check(found[0].included == sure && found[0].follows == sure && !found[0].needsDates, found)

      // As the review comes: the one they typed, and never two.
      var plan = before
      plan.applyReviewedPayments(found)
      expect(series(plan).map(\.name) == [planned.rule.name], "as it comes", plan)

      // One tap for the bank's version. It keeps its name and gets the bank's amount and dates.
      var bank = found[0].following(true)
      bank.included = true
      bank.uncertain = false
      plan = before
      plan.applyReviewedPayments([bank])
      var now = series(plan)
      let sign = planned.rule.amount.signum()
      expect(
        now.count == 1 && now[0].name == planned.rule.name && now[0].amount == bank.amount * sign
          && now[0].merchant == history[0].merchant && now[0].start == bank.date, "bank", plan)
      check(bank.note?.hasPrefix("Already planned") == true, [bank])
      check(find(history, in: plan).isEmpty, find(history, in: plan))

      // One tap to keep what they typed. The bank's payments still count as that one.
      var mine = found[0].following(false)
      mine.included = false
      mine.uncertain = false
      plan = before
      plan.applyReviewedPayments([mine])
      now = series(plan)
      expect(
        now.count == 1 && now[0].amount == planned.rule.amount && now[0].start == planned.rule.start
          && now[0].merchant == history[0].merchant, "mine", plan)

      // It really is another one.
      var other = found[0].following(false)
      other.included = true
      other.uncertain = false
      plan = before
      plan.applyReviewedPayments([other])
      expect(series(plan).count == 2, "both", plan)
    }

    // The next payday settles the paycheck they named, with the bank's amount.
    var plan = home(history: pay).plan
    plan.schedules = [typed("Paycheck", 240_000, day(6, 27), .biweekly)]
    plan.applyReviewedPayments(find(pay, in: plan))
    plan.today = day(6, 27)
    receive(pay + [row("chk", "ACME CORP PAYROLL", 241_266, day(6, 26))], into: &plan)
    let paydays = AutomaticBudget.flows(for: plan).filter { $0.name == "Paycheck" }
    if paydays.first?.date != day(7, 10) || paydays.first?.amount != 241_266 {
      failures.append("payday: \(paydays.prefix(2).map { "\($0.amount) \($0.date)" })")
    }

    // Paid on the 1st and the 15th. The bank shows two monthly deposits.
    let halves = rows(
      "chk", "ACME CORP PAYROLL", 241_266,
      [day(4, 1), day(4, 15), day(5, 1), day(5, 15), day(6, 1), day(6, 15)])
    plan = home(history: halves).plan
    plan.schedules = [typed("Paycheck", 240_000, day(7, 1), .twice)]
    let joined = find(halves, in: plan)
    check(joined.count == 1 && joined[0].follows && joined[0].frequency == .twice, joined)
    plan.applyReviewedPayments(joined)
    let twice = series(plan)
    check(twice.count == 1 && twice[0].amount == 241_266 && twice[0].landingDays == [1, 15], joined)
    check(find(halves, in: plan).isEmpty, find(halves, in: plan))

    // A subscription typed as a checking bill that a card pays, and the other way around.
    let video = [day(4, 7), day(5, 7), day(6, 7)].map { row("card", "PIXELVAULT", -1_599, $0) }
    plan = home(history: video).plan
    plan.schedules = [typed("Pixelvault", -1_599, day(7, 7), .monthly)]
    var card = find(video, in: plan)
    check(card.count == 1 && !card[0].included && card[0].twin != nil, card)
    card[0] = card[0].following(true)
    card[0].included = true
    card[0].uncertain = false
    plan.applyReviewedPayments(card)
    check(series(plan).isEmpty && plan.rules.map(\.name) == ["Pixelvault"], card)
    plan = home(history: rent).plan
    plan.rules = [
      Rule(name: "Rent", amount: 140_000, start: day(7, 1), frequency: .monthly, until: Rule.never)
    ]
    card = find(rent, in: plan)
    check(card.count == 1 && !card[0].included && card[0].twin != nil, card)
    card[0] = card[0].following(true)
    card[0].included = true
    card[0].uncertain = false
    plan.applyReviewedPayments(card)
    check(series(plan).map(\.name) == ["Rent"] && plan.rules.isEmpty, card)
  }

  // MARK: Cards

  static func paid(_ account: String, _ amount: Int, _ date: Date) -> BankTransaction {
    account == "card"
      ? row("card", "Payment thank you", amount, date, payment: true)
      : row("chk", "HARBOR CARD AUTOPAY", -amount, date)
  }

  static func cardPayoffs() {
    func payoff(_ owed: Int, _ history: [BankTransaction]) -> PaymentSuggestion {
      let plan = home(owed: owed).plan
      let found = find(history, in: plan).filter { $0.kind == .payoff }
      check(found.count == 1, found)
      return found[0]
    }
    // Checking stopped naming the card in April. The card itself knows better.
    var item = payoff(
      80_000,
      [paid("chk", 61_000, day(3, 9)), paid("card", 61_000, day(3, 9)), paid("card", 74_000, day(5, 24))])
    check(item.date == day(6, 24) && !item.uncertain && item.amount == 80_000, [item])
    // And the other way around.
    item = payoff(80_000, [paid("card", 61_000, day(3, 9)), paid("chk", 61_000, day(3, 9))]
      + [paid("card", 74_000, day(4, 20)), paid("chk", 74_000, day(4, 19)), paid("card", 70_000, day(5, 24))])
    check(item.date == day(6, 24), [item])
    // Paid three days before the date, so the next one is a month later.
    item = payoff(80_000, [paid("card", 74_000, day(5, 15)), paid("card", 30_000, day(6, 15))])
    check(item.date == day(7, 15), [item])

    // The same small amount each month is paying the card down.
    let steady = [paid("card", 15_300, day(4, 20)), paid("card", 15_300, day(5, 20))]
    item = find(steady, in: owing(400_000, steady)).first { $0.kind == .payoff }!
    check(item.amount == 15_300 && item.balance == 400_000 && item.frequency == .monthly, [item])
    check(item.included && item.note?.contains(400_000.usd) == true, [item])
    var (plan, card) = home(owed: 400_000)
    plan.applyReviewedPayments([item])
    // It stays with the card instead of becoming a bill beside the card's own purchases.
    check(plan.cardPayoffs == [card: .fixed(15_300)] && plan.schedules.isEmpty)
    check(plan.paymentDay[card] == 20 && !plan.manualSchedules.contains(card))
    let due = AutomaticBudget.flows(for: plan).filter { $0.amount < 0 && !$0.isAllowance }
    check(due.map(\.amount) == [-15_300] && due.map(\.date) == [day(6, 20)])
    plan.applyReviewedPayments([item])
    check(plan.cardPayoffs == [card: .fixed(15_300)])
    // Equal payments close to the balance clear it.
    item = payoff(16_000, steady)
    check(item.amount == 16_000 && item.balance == nil && item.frequency == .once, [item])

    // No payment seen: hold the money, but say the date is a guess and don't save it.
    item = payoff(80_000, [])
    check(item.uncertain && item.included && item.note?.contains("don’t know") == true, [item])
    (plan, card) = home(owed: 80_000)
    plan.applyReviewedPayments([item])
    check(plan.paymentDay[card] == nil && !plan.manualSchedules.contains(card))
    item.uncertain = false
    item.date = day(7, 3)
    plan.applyReviewedPayments([item])
    check(plan.paymentDay[card] == 3)
    // A day the person already chose isn't a guess.
    item = find([], in: plan).first { $0.kind == .payoff }!
    check(!item.uncertain && item.date == day(7, 3), [item])
  }

  // Setup reads every card row before it suggests payments.
  static func owing(_ owed: Int, _ history: [BankTransaction]) -> Plan {
    var plan = home(owed: owed).plan
    plan.feed.keepEarlier(
      history, from: plan.feed.accounts, since: today.plus(-89), period: plan.periodStart,
      today: today)
    receive(history, into: &plan)
    return plan
  }

  static func setAmounts() {
    func payoff(_ owed: Int, _ history: [BankTransaction]) -> PaymentSuggestion {
      let found = find(history, in: owing(owed, history)).filter { $0.kind == .payoff }
      check(found.count == 1, found)
      return found[0]
    }
    func bought(_ amount: Int, _ date: Date) -> BankTransaction {
      row("card", "Corner Shop", -amount, date)
    }
    let paidTwice = [paid("card", 15_300, day(4, 24)), paid("card", 15_300, day(5, 24))]
    // Two small bills paid in full, then a sofa. The next bill is the whole sofa.
    let sofa = [
      bought(15_300, day(4, 2)), bought(15_300, day(5, 2)), bought(240_000, day(6, 9)),
    ]
    var item = payoff(240_000, paidTwice + sofa)
    check(item.amount == 240_000 && item.balance == nil && item.frequency == .once, [item])
    check(item.included && !item.uncertain, [item])
    // Without the purchases nobody can tell, so nothing smaller is assumed.
    item = find(paidTwice, in: home(owed: 240_000).plan).first { $0.kind == .payoff }!
    check(item.amount == 240_000 && item.balance == nil, [item])
    // The same two payments on a balance that was there all along are an installment.
    item = payoff(400_000, paidTwice)
    check(item.amount == 15_300 && item.balance == 400_000 && item.frequency == .monthly, [item])

    // Anyone can switch, in both directions.
    item = item.paying(.full)
    check(item.amount == 400_000 && item.balance == nil && item.frequency == .once, [item])
    var plan = owing(400_000, paidTwice)
    let card = plan.cards[0]
    plan.applyReviewedPayments([item])
    check(plan.cardPayoffs == [card: .full], [item])
    item = item.paying(.fixed(25_500))
    check(item.amount == 25_500 && item.balance == 400_000 && item.frequency == .monthly, [item])
    plan.applyReviewedPayments([item])
    check(plan.cardPayoffs == [card: .fixed(25_500)], [item])
    // What someone chose is still there after another scan.
    item = find(paidTwice, in: plan).first { $0.kind == .payoff }!
    check(item.amount == 25_500 && item.balance == 400_000, [item])
  }

  // A payment on the 30th still leaves checking in February.
  static func shortMonths() {
    func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
      cal.date(from: DateComponents(year: year, month: month, day: day))!
    }
    for (chosen, dates) in [(30, [date(2025, 12, 30), date(2026, 1, 30)]), (31, [date(2025, 12, 31), date(2026, 1, 31)])] {
      for choice in [.full, .fixed(15_300)] as [CardPayoff] {
        var (plan, card) = home(owed: 400_000)
        plan.advance(to: date(2026, 2, 10))
        plan.feed.accounts = plan.feed.accounts.map {
          BankAccount(
            id: $0.id, name: $0.name, currency: "USD", balance: $0.balance, available: nil,
            updated: plan.today)
        }
        let history = dates.map { paid("card", 15_300, $0) }
        let item = find(history, in: plan).first { $0.kind == .payoff }!.paying(choice)
        plan.applyReviewedPayments([item])
        check(plan.paymentDay[card] == chosen, [item])
        let due = AutomaticBudget.flows(for: plan).filter { $0.amount < 0 && !$0.isAllowance }
        check(due.first?.date == date(2026, 2, 28), [item])
        check(due.first?.amount == (choice == .full ? -400_000 : -15_300), [item])
        let later = CardForecast.all(plan)[card]!.dues(through: date(2026, 4, 1)).map(\.date)
        check(choice == .full || later == [date(2026, 2, 28), date(2026, 3, chosen)], [item])
      }
    }
  }

  // The plan itself skips a card payment that was just made.
  static func paidCycles() {
    var (plan, card) = home(owed: 51_000)
    plan.paymentDay[card] = 17
    check(plan.nextPayment(for: card) == day(6, 17))
    let made = [paid("card", 62_000, day(6, 14)), paid("chk", 62_000, day(6, 14))]
    receive(made, into: &plan)
    check(plan.nextPayment(for: card) == day(7, 17))
    // A payment for last month doesn't count for this one.
    (plan, card) = home(owed: 51_000)
    plan.paymentDay[card] = 28
    receive([paid("card", 20_000, day(6, 2))], into: &plan)
    check(plan.nextPayment(for: card) == day(6, 28))
    // Paid early, after this month's date has passed: the next date is paid too.
    (plan, card) = home(owed: 0)
    plan.paymentDay[card] = 5
    plan.today = day(6, 28)
    check(plan.nextPayment(for: card) == day(7, 5))
    receive([paid("card", 62_000, day(6, 27)), paid("chk", 62_000, day(6, 27))], into: &plan)
    check(plan.nextPayment(for: card) == day(8, 5))
    // What was bought since is due then, not now.
    plan.record(plan.newCharge(on: card, name: "Shoes", amount: 6_000, pending: true))
    let due = AutomaticBudget.lookAhead(for: plan, through: day(8, 20)).flows.filter {
      if case .card = $0.origin { return true } else { return false }
    }
    check(due.map(\.date) == [day(8, 5)] && due.map(\.amount) == [-6_000])
    // A credit that turned out not to be a payment doesn't pay for the month.
    (plan, card) = home(owed: 51_000)
    plan.paymentDay[card] = 17
    let credit = paid("card", 62_000, day(6, 14))
    func next(_ status: BankRecord.Status) -> Date {
      var plan = plan
      plan.feed.records[credit.id] = BankRecord(
        transaction: credit, destination: .card(card), status: status)
      return plan.nextPayment(for: card)
    }
    check(next(.review) == day(7, 17))
    for status in [BankRecord.Status.ignored, .superseded, .expired, .charge(UUID())] {
      check(next(status) == day(6, 17))
    }
  }

  // Bank rows settle the planned payment they belong to, whatever it's called now.
  static func settling() {
    let lines = rows("chk", "NORTHWAVE MOBILE BILL", -4_650, [day(4, 18), day(5, 18)])
      + rows("chk", "NORTHWAVE MOBILE BILL", -7_150, [day(4, 20), day(5, 20)])
      + rows("chk", "NORTHWAVE MOBILE BILL", -4_650, [day(3, 18)])
      + rows("chk", "NORTHWAVE MOBILE BILL", -7_150, [day(3, 20)])
    var plan = home(history: lines).plan
    var found = find(lines, in: plan)
    check(found.count == 2, found)
    for i in found.indices { found[i].name = found[i].amount == 4_650 ? "My phone" : "Mum’s phone" }
    plan.applyReviewedPayments(found)
    func due(_ plan: Plan) -> [String] {
      AutomaticBudget.flows(for: plan).filter { $0.amount < 0 && $0.date <= day(6, 30) }
        .map(\.name).sorted()
    }
    check(due(plan) == ["Mum’s phone", "My phone"], found)
    plan.today = day(6, 21)
    receive([row("chk", "NORTHWAVE MOBILE BILL", -7_150, day(6, 20))], into: &plan)
    check(!due(plan).contains("Mum’s phone"), found)
    check(AutomaticBudget.overdueCash(for: plan).map(\.name) == ["My phone"], found)
    receive(
      [
        row("chk", "NORTHWAVE MOBILE BILL", -7_150, day(6, 20)),
        row("chk", "NORTHWAVE MOBILE BILL", -4_650, day(6, 19)),
      ], into: &plan)
    check(due(plan).isEmpty, found)

    // Too early to be Mum's, and Mum's amount, so it isn't mine either.
    plan = home(history: lines).plan
    plan.applyReviewedPayments(found)
    plan.today = day(6, 30)
    receive([row("chk", "NORTHWAVE MOBILE BILL", -7_150, day(6, 5))], into: &plan)
    check(
      AutomaticBudget.overdueCash(for: plan).map(\.name).sorted() == ["Mum’s phone", "My phone"],
      found)
  }

  static func unpaid(_ rule: Rule, _ history: [BankTransaction]) -> Bool {
    var (plan, _) = home()
    plan.schedules = [CashSchedule(rule: rule)]
    plan.today = day(6, 20)
    receive(history, into: &plan)
    return AutomaticBudget.flows(for: plan).contains { $0.amount < 0 && $0.date <= day(6, 30) }
  }

  static func changingBills() {
    func bill(_ name: String, _ amount: Int, _ merchant: String?) -> Rule {
      Rule(
        name: name, amount: -amount, start: day(6, 18), frequency: .monthly, until: Rule.never,
        ends: false, merchant: merchant)
    }
    let power = row("chk", "TIDEWATER ELEC 0418842 PMT", -9_940, day(6, 19), payee: "Tidewater Electric")
    check(unpaid(bill("Power", 8_600, "tidewater electric"), []))
    // A renamed bill is paid even when it cost something else this month.
    check(!unpaid(bill("Power", 8_600, "tidewater electric"), [power]))
    // So is one saved with the bank's own words by an earlier version.
    check(!unpaid(bill("TIDEWATER ELEC 0391175 PMT", 8_600, nil), [power]))
    // A payee whose name only starts the same doesn't pay it.
    let wallet = row("chk", "PIXEL CASH SENT", -8_100, day(6, 19), payee: "Pixel Cash")
    check(unpaid(bill("Pixel", 8_600, "pixel"), [wallet]))
    // Nor does something far smaller from the same payee.
    let small = row("chk", "TIDEWATER ELEC 0418843 PMT", -500, day(6, 19), payee: "Tidewater Electric")
    check(unpaid(bill("Power", 8_600, "tidewater electric"), [small]))
    // Some banks only say who it was in the note. Each entry is read with its own.
    let bills = [bill("Harbor Gym", 4_000, nil), bill("Coastal Water", 4_000, nil)]
    for ids in [["a", "b"], ["b", "a"]] {
      var (plan, _) = home()
      plan.schedules = bills.map { CashSchedule(rule: $0) }
      plan.today = day(6, 20)
      let notes = [("HARBOR GYM", -4_100), ("COASTAL WATER", -3_900)]
      receive(
        zip(ids, notes).map { id, note in
          var entry = row("chk", "ACH DEBIT", note.1, day(6, 18), id: id)
          entry.memo = note.0
          return entry
        }, into: &plan)
      let paid = plan.paymentStatus.matches
      check(paid.count == 2 && paid.first { $0.row == ids[0] }?.schedule == bills[0].id)
    }
  }

  // A subscription that arrives near its price takes the plan's place by itself. Other shopping
  // there is added as usual, and the plan can be brought back.
  static func plannedPurchases() {
    var (plan, card) = home()
    plan.rules = [
      Rule(
        name: "Photo storage", amount: 999, start: day(6, 18), frequency: .monthly,
        until: day(12, 31), merchant: "pixel vault")
    ]
    plan.today = day(6, 20)
    receive(
      [
        row("card", "PIXELVAULT* 88AB12", -1_099, day(6, 18), payee: "Pixel Vault"),
        row("card", "PIXELVAULT* 90XY77", -7_400, day(6, 19), payee: "Pixel Vault"),
      ], into: &plan)
    check(plan.charges.filter { $0.card == card }.map(\.amount).sorted() == [1_099, 7_400])
    check(plan.feed.reviewCount == 0 && plan.bookings.isEmpty)
    let id = plan.decidedEntries.first { $0.transaction.amount == -1_099 }!.id
    check(plan.reopenBank(id) && plan.bookings.count == 1 && plan.feed.reviewCount == 1)

    // Two plans at one shop for the same price each take the charge nearest their own date.
    (plan, _) = home()
    plan.rules = [(12, "Mum’s storage"), (18, "Photo storage")].map {
      Rule(
        name: $0.1, amount: 999, start: day(6, $0.0), frequency: .monthly, until: day(12, 31),
        merchant: "pixel vault")
    }
    plan.today = day(6, 20)
    let late = row("card", "PIXELVAULT* 88AB12", -999, day(6, 17), payee: "Pixel Vault")
    receive([late], into: &plan)
    check(plan.bookings.map(\.name) == ["Mum’s storage"] && plan.feed.reviewCount == 0)
    receive([late, row("card", "PIXELVAULT* 71CD34", -999, day(6, 13), payee: "Pixel Vault")], into: &plan)
    check(plan.bookings.isEmpty && plan.feed.reviewCount == 0 && plan.charges.count == 2)
  }

  static func hold(_ id: String, _ name: String, _ amount: Int, _ date: Date) -> BankTransaction {
    BankTransaction(id: id, account: "card", date: date, name: name, amount: amount, pending: true)
  }

  // "Change" gives a purchase back to the hold it came from, and to no other.
  static func replacedHolds() {
    func bought(_ id: String, _ date: Date) -> BankTransaction {
      row("card", "LANTERN VIDEO", -1_599, date, id: id)
    }
    var plan = home().plan
    // The hold leaves the bank's list and the final charge takes its place.
    receive([hold("h1", "LANTERN VIDEO", -1_599, day(6, 12))], into: &plan)
    receive([bought("p1", day(6, 13))], into: &plan)
    receive([bought("p1", day(6, 13))], into: &plan)
    check(plan.charges.count == 1 && plan.feed.records["h1"]?.status == .superseded)
    let june = plan.charges[0].id
    // Next month's charge takes the place of a planned purchase. No hold came first.
    plan.rules = [
      Rule(
        name: "Lantern Video", amount: 1_599, start: day(7, 12), frequency: .monthly,
        until: day(12, 31))
    ]
    plan.advance(to: day(7, 14))
    receive([bought("p2", day(7, 13))], into: &plan)
    check(plan.charges.count == 2 && plan.bookings.isEmpty && plan.feed.reviewCount == 0)
    var changed = plan
    check(changed.reopenBank("p2") && changed.feed.reviews.map(\.id) == ["p2"])
    check(changed.charges.map(\.id) == [june] && changed.bookings.count == 1)
    check(changed.feed.records["h1"]?.status == .superseded)
    // A save without the link can't say which hold it was, so none comes back.
    changed = plan
    changed.feed.records["p1"]?.replaces = nil
    check(changed.reopenBank("p1") && changed.feed.records["h1"]?.status == .superseded)
    check(changed.feed.reviews.map(\.id) == ["p1"] && !changed.charges.contains { $0.id == june })

    // With a hold in both months, each charge goes back to its own.
    plan = home().plan
    receive([hold("h1", "LANTERN VIDEO", -1_599, day(6, 12))], into: &plan)
    receive([bought("p1", day(6, 13))], into: &plan)
    receive([bought("p1", day(6, 13))], into: &plan)
    plan.advance(to: day(7, 14))
    receive([hold("h2", "LANTERN VIDEO", -1_599, day(7, 12))], into: &plan)
    receive([bought("p2", day(7, 13))], into: &plan)
    receive([bought("p2", day(7, 13))], into: &plan)
    check(plan.charges.count == 2 && plan.feed.reviewCount == 0)
    for (final, first, other) in [("p1", "h1", "h2"), ("p2", "h2", "h1")] {
      changed = plan
      let charge = changed.feed.records[final]?.chargeID
      check(changed.reopenBank(final) && changed.feed.records[first]?.chargeID == charge)
      check(changed.feed.records[other]?.status == .superseded && changed.charges.count == 2)
      check(changed.charges.filter(\.pending).map(\.id) == [charge])
      // Saying it's the same purchase after all puts everything back.
      check(changed.resolveBank(final, as: .link(charge!)) && changed.charges == plan.charges)
      check(changed.reopenBank(final) && changed.feed.records[first]?.chargeID == charge)
    }
  }

  // An order and its credit cancelled out. When either is final after all, they're two entries.
  static func cancelledThenFinal() {
    let order = hold("h", "TIDEWATER BOOKS", -6_400, day(6, 11))
    let credit = hold("k", "TIDEWATER BOOKS", 6_400, day(6, 12))
    func final(_ entry: BankTransaction) -> BankTransaction {
      row("card", entry.name, entry.amount, entry.date, id: entry.id)
    }
    func sorted(_ plan: Plan) -> [String] { plan.decidedEntries.map(\.id) }

    // You typed the same purchase, so the final one has to ask.
    var (plan, card) = home()
    var typed = plan.newCharge(on: card, name: "Tidewater Books", amount: 6_400)
    typed.purchaseDate = day(6, 11)
    plan.charges = [typed]
    receive([order, credit], into: &plan)
    check(sorted(plan) == ["h"] && plan.feed.reviewCount == 0)
    receive([final(order), credit], into: &plan)
    check(plan.feed.reviews.map(\.id) == ["h"] && sorted(plan).isEmpty)
    check(plan.feed.records["k"]?.cancels == nil && plan.feed.records["k"]?.status == .awaitingCredit)
    // The credit is final too, so it's the refund.
    check(plan.resolveBank("h", as: .link(typed.id)) && plan.spent == 6_400)
    receive([final(order), final(credit)], into: &plan)
    check(plan.spent == 0 && plan.feed.reviewCount == 0 && sorted(plan) == ["k"])

    // Only the credit is final. The order still on the list counts until the bank drops it.
    plan = home().plan
    receive([order, credit], into: &plan)
    receive([order, final(credit)], into: &plan)
    check(plan.feed.records["h"]?.cancels == nil)
    check(plan.charges.map(\.amount) == [6_400] && plan.charges.allSatisfy(\.pending))
    check(plan.feed.reviews.map(\.id) == ["k"] && sorted(plan) == ["h"])
    let before = plan.feed.records["k"]
    check(plan.reopenBank("h") && plan.feed.records["k"] == before)
    // One the bank already dropped doesn't come back.
    plan = home().plan
    receive([order, credit], into: &plan)
    receive([final(credit)], into: &plan)
    check(plan.charges.isEmpty && sorted(plan).isEmpty && plan.feed.reviews.map(\.id) == ["k"])
    // Both at once.
    plan = home().plan
    receive([order, credit], into: &plan)
    receive([final(order), final(credit)], into: &plan)
    check(plan.spent == 0 && plan.charges.count == 2 && plan.feed.reviewCount == 0)

    // A refund the bank corrects later is asked about, not listed as sorted.
    plan = home().plan
    let kept = row("card", "TIDEWATER BOOKS", -6_400, day(6, 2), id: "b")
    receive([kept, final(credit)], into: &plan)
    check(sorted(plan) == ["k"])
    receive([kept, row("card", "TIDEWATER BOOKS", 5_100, day(6, 12), id: "k")], into: &plan)
    check(plan.feed.reviews.map(\.id) == ["k"] && sorted(plan).isEmpty)
  }

  // Two people typed similar pay. A deposit near one of them can be the other's.
  static func twoPaychecksPlanned() {
    let fridays = [day(5, 1), day(5, 15), day(5, 29), day(6, 12)]
    let theirs = rows("chk", "QUILL HARBOR PAYROLL", 240_000, fridays)
    let mine = rows("chk", "LUMEN WORKS PAYROLL", 249_000, fridays)
    func planned(_ other: CashSchedule, _ history: [BankTransaction]) -> Plan {
      var plan = home(history: history).plan
      plan.schedules = [typed("My Pay", 250_000, day(6, 26), .biweekly), other]
      return plan
    }
    let partner = typed("Partner Pay", 225_000, day(6, 26), .biweekly)
    let plan = planned(partner, theirs)
    var found = find(theirs, in: plan)
    check(found.count == 1 && found[0].uncertain && !found[0].included && !found[0].follows, found)
    check(found[0].twin?.name == "My Pay" && found[0].note?.contains("Partner Pay") == true, found)
    // Keeping both as planned doesn't make it either person's pay.
    func keeping(_ item: PaymentSuggestion, in plan: Plan, another: Bool = false) -> Plan {
      var plan = plan
      plan.applyReviewedPayments([item.leftOut(another: another)])
      return plan
    }
    let kept = keeping(found[0], in: plan)
    check(kept.schedules == plan.schedules, found)
    // So the real one still finds its plan.
    found = find(mine, in: kept)
    check(found.count == 1 && found[0].twin?.name == "My Pay", found)
    // With one plan, turning off "Same as my …" says it's someone else's.
    let raise = rows("chk", "QUILL HARBOR PAYROLL", 230_000, fridays)
    var alone = home(history: raise).plan
    alone.schedules = [plan.schedules[0]]
    let other = find(raise, in: alone)[0]
    check(other.uncertain && other.twin?.rival == nil, [other])
    check(keeping(other, in: alone).schedules[0].rule.merchant == raise[0].merchant, [other])
    check(keeping(other, in: alone, another: true).schedules == alone.schedules, [other])

    // Two paychecks on the same days, and one plan either could be. Ask about both, and count
    // neither until someone says.
    for (first, second) in [(238_000, 237_000), (237_000, 238_000), (249_000, 239_000)] {
      let pay = rows("chk", "QUILL HARBOR PAYROLL", first, fridays)
        + rows("chk", "LUMEN WORKS PAYROLL", second, fridays)
      var one = home(history: pay).plan
      one.schedules = [plan.schedules[0]]
      let both = find(pay, in: one)
      check(both.count == 2 && both.allSatisfy { $0.uncertain && !$0.included && !$0.follows }, both)
      check(both.allSatisfy { $0.twin?.name == "My Pay" }, both)
      check(both[0].note?.contains("So could \(both[1].name).") == true, both)
      check(both[1].note?.contains("So could \(both[0].name).") == true, both)
      // Keeping the plan for either one doesn't give it that bank name.
      check(keeping(both[0], in: one).schedules == one.schedules, both)
      // One follows the plan and the other is added, so there are two paychecks in all.
      var answers = both.map { $0.following(true) }
      for i in 0...1 {
        answers[i].included = true
        answers[i].uncertain = false
      }
      answers[1] = answers[1].following(false)
      var done = one
      done.applyReviewedPayments(answers)
      let next = done.schedules.filter { $0.rule.start >= day(6, 26) }.map(\.rule.amount)
      check(next.sorted() == [first, second].sorted(), both)
    }
    // Two unclear deposits that each fit their own plan best still belong to it.
    found = find(mine + theirs, in: plan)
    check(found.count == 2 && found.allSatisfy { $0.uncertain && $0.twin?.rival == nil }, found)

    // Both paychecks at the bank, another week, another rhythm or the exact amount leave no doubt.
    found = find(mine + rows("chk", "QUILL HARBOR PAYROLL", 226_000, fridays), in: plan)
    check(found.count == 2 && found.allSatisfy(\.follows), found)
    for other in [
      typed("Partner Pay", 225_000, day(6, 19), .biweekly),
      typed("Partner Pay", 487_500, day(7, 1), .monthly),
      typed("Partner Pay", 160_000, day(6, 26), .biweekly),
    ] {
      found = find(theirs, in: planned(other, theirs))
      check(found.count == 1 && found[0].follows && found[0].name == "My Pay", found)
    }
    let exact = rows("chk", "LUMEN WORKS PAYROLL", 250_000, fridays)
    let near = typed("Partner Pay", 241_000, day(6, 19), .biweekly)
    found = find(exact, in: planned(near, exact))
    check(found.count == 1 && found[0].follows && found[0].name == "My Pay", found)
  }

  // "Zelle payment" says how it was paid, not who it's from. It can't be anyone's refund.
  static func appsNamingNobody() {
    let dates = [day(4, 5), day(5, 5), day(6, 5)]
    for (out, back) in [
      ("ZELLE PAYMENT", "ZELLE PAYMENT FROM SAM"), ("VENMO", "VENMO FROM SAM LORNE"),
      ("TRANSFER TO IVY MARSH", "ZELLE TRANSFER FROM SAM LORNE"),
      ("PAYPAL *PIXELVAULT", "PAYPAL *LANTERN TOYS"),
    ] {
      let paid = rows("chk", out, -98_000, dates)
      let found = find(paid + [row("chk", back, 98_000, day(6, 9))])
      check(found.count == 1 && found[0].history.count == 3, found)
    }
    // One that says it came back did, and so did one from the same shop.
    for (out, back) in [
      ("ZELLE PAYMENT", "ZELLE PAYMENT RETURNED"),
      ("PAYPAL *PIXELVAULT 402-555-0142 CA", "PAYPAL *PIXELVAULT"),
    ] {
      let paid = rows("chk", out, -98_000, dates)
      let found = find(paid + [row("chk", back, 98_000, day(6, 9))])
      check(!found.contains { $0.history.count == 3 }, found)
    }
  }

  // Two entries can both look like the purchase you typed. Only one of them is.
  static func acceptingTogether() {
    var (plan, card) = home()
    var typed = plan.newCharge(on: card, name: "Juniper Cafe", amount: 1_250)
    typed.purchaseDate = day(6, 10)
    plan.charges = [typed]
    receive(
      ["a", "b"].map { row("card", "JUNIPER CAFE", -1_250, day(6, 10), id: $0) }, into: &plan)
    check(plan.safeReviews.count == 2)
    check(plan.acceptSafeReviews() == 1 && plan.feed.reviewCount == 1 && plan.charges.count == 1)
  }
}
