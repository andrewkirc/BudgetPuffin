// SPDX-License-Identifier: MPL-2.0
import Foundation

@main struct AutomaticChecks {
  static func main() throws {
    checkFixedSample()
    checkBankFirstScenarios()
    checkCommitmentsBeforeNextIncome()
    checkDeficits()
    checkSpentTodayAndMonotonicity()
    checkExcludeTodayAndDateEdges()
    checkRoundingAndWeekendEdgeCases()
    checkDSTAndLeapYear()
    checkMidmonthAndRollover()
    checkSplitsAndRefunds()
    checkCheckingPostedPendingAndOverdue()
    checkTransfersAndCardPayments()
    try checkEditsCapBufferAndCodable()
    print("Automatic budget invariants, timing, rounding, reconciliation and edge cases passed")
  }

  private static func date(_ y: Int, _ m: Int, _ d: Int) -> Date {
    cal.date(from: DateComponents(year: y, month: m, day: d))!
  }

  private static func assertFlowInvariants(_ plan: Plan, label: String) {
    guard let b = plan.automaticBudget else {
      fatalError("[\(label)] Expected automaticBudget on personal plan")
    }
    precondition(plan.remaining == b.remaining, "[\(label)] plan.remaining mismatch")
    precondition(plan.weekday == b.weekday, "[\(label)] plan.weekday mismatch")
    precondition(plan.weekend == b.weekend, "[\(label)] plan.weekend mismatch")
    precondition(plan.average == b.average, "[\(label)] plan.average mismatch")
    precondition(
      b.available >= 0 && b.today >= 0 && b.weekday >= 0 && b.weekend >= 0 && b.average >= 0,
      "[\(label)] rates must be nonnegative")
    precondition(
      b.available <= max(0, b.remaining), "[\(label)] available cannot exceed max(0, remaining)")
    precondition(
      b.remaining == b.income - b.bills - b.planned - b.spending,
      "[\(label)] remaining identity violated")
    let flows = plan.flows
    let daily = plan.daily
    precondition(!daily.isEmpty, "[\(label)] daily flows must never be empty")
    let allowanceFlows = flows.filter(\.isAllowance)
    let allowanceSum = allowanceFlows.reduce(0) { $0 - $1.amount }
    precondition(
      allowanceSum == b.available,
      "[\(label)] allowance flows sum \(allowanceSum) != available \(b.available)")
    let nonAllowanceDaily = flows.filter { !$0.isAllowance && $0.name == "Daily spending" }
    precondition(nonAllowanceDaily.isEmpty, "[\(label)] daily spending rows must set isAllowance")
    let minBalance = daily.map(\.balance).min()!
    if plan.buffer == 0 {
      precondition(
        minBalance == b.lowestBalance,
        "[\(label)] daily min \(minBalance) != lowestBalance \(b.lowestBalance)")
    } else {
      precondition(
        minBalance == b.lowestBalance + plan.buffer,
        "[\(label)] buffer shift mismatch")
    }
    if b.available > 0 {
      precondition(
        b.lowestBalance >= max(0, plan.minimumChecking),
        "[\(label)] lowestBalance \(b.lowestBalance) breached floor \(plan.minimumChecking)")
    }
    if b.limitingDate != nil {
      precondition(
        b.available < max(0, b.remaining),
        "[\(label)] limitingDate must only appear when timing reduces available")
    }
  }

  private static func bankFirstPlan(checking: Int, cushion: Int = 50_000) -> Plan {
    // Bank-first June 2026 scenario (Mon Jun 1 – Tue Jun 30).
    let jun1 = date(2026, 6, 1)
    var p = Plan.personal(on: jun1)
    p.checking = checking
    p.minimumChecking = cushion
    p.weekendPercent = 50
    let coast = p.saveCard(.primary, name: "Coast rewards")!
    p.manualOpening[coast] = 64_000
    var priorHold = p.newCharge(on: coast, name: "Prior hold", amount: 4_000, pending: true)
    priorHold.purchaseDate = date(2026, 5, 31)
    p.charges = [priorHold]
    p.paymentDay[coast] = 12
    p.schedules = [
      CashSchedule(
        rule: Rule(
          name: "Harbor Studio payroll", amount: 250_000, start: date(2026, 6, 5),
          frequency: .biweekly, until: p.limit)),
      CashSchedule(
        rule: Rule(
          name: "Cedar Hill rent", amount: -160_000, start: date(2026, 6, 2), frequency: .monthly,
          until: p.limit)),
      CashSchedule(
        rule: Rule(
          name: "Auto loan", amount: -35_500, start: date(2026, 6, 17), frequency: .monthly,
          until: p.limit)),
      CashSchedule(
        rule: Rule(
          name: "City Electric", amount: -11_100, start: date(2026, 6, 10), frequency: .monthly,
          until: p.limit)),
      CashSchedule(
        rule: Rule(
          name: "Fiber internet", amount: -6_500, start: date(2026, 6, 23), frequency: .monthly,
          until: p.limit)),
      CashSchedule(
        rule: Rule(
          name: "Savings transfer", amount: -30_000, start: date(2026, 6, 7), frequency: .monthly,
          until: p.limit)),
    ]
    p.rules = [
      Rule(
        name: "Harbor Gym", amount: 4_400, start: date(2026, 6, 26), frequency: .monthly,
        until: p.limit)
    ]
    return p
  }

  static func checkFixedSample() {
    var demo = Plan.demo
    precondition(demo.automaticBudget == nil)
    precondition(
      demo.remaining == 739_200 && demo.weekday == 1_329 && demo.weekend == 19_800
        && demo.average == 3_791)
    precondition(demo.daily.last?.balance == 141_500 && demo.daily.map(\.balance).min() == -51_000)
    precondition(demo.flows.allSatisfy { !$0.isAllowance })
    demo.minimumChecking = 50_000
    precondition(demo.automaticBudget == nil && demo.remaining == 739_200)
  }

  static func checkBankFirstScenarios() {
    let regular = bankFirstPlan(checking: 308_000)
    let b = regular.automaticBudget!
    precondition(b.income == 500_000 && b.bills == 243_100 && b.planned == 4_400 && b.spending == 0)
    precondition(b.remaining == 252_500 && b.available == 252_500 && b.limitingDate == nil)
    precondition(
      b.today == 5_739 && b.weekday == 5_739 && b.weekend == 31_563 && b.average == 8_417)
    // Closing Jun 30 = 240_000, then Jul 2 Rent (-160_000) before Jul 3 paycheck -> low 80_000.
    precondition(b.lowestBalance == 80_000)
    assertFlowInvariants(regular, label: "bankFirst-regular")

    // Tight first week: Rent on Jun 2 before Jun 5 payday limits June allowance on Jun 4.
    let tight = bankFirstPlan(checking: 220_000)
    let t = tight.automaticBudget!
    precondition(t.remaining == 252_500 && t.available == 110_000)
    precondition(t.limitingDate == date(2026, 6, 4))
    precondition(
      t.today == 2_500 && t.weekday == 2_500 && t.weekend == 13_750 && t.average == 3_667)
    precondition(t.lowestBalance == 50_000)
    assertFlowInvariants(tight, label: "bankFirst-tight")
  }

  static func checkCommitmentsBeforeNextIncome() {
    // June has plenty of cash through June 30, but July 1 Rent hits before July 3 Paycheck.
    let jun15 = date(2026, 6, 15)
    var p = Plan.personal(on: jun15)
    p.checking = 150_000
    p.minimumChecking = 50_000
    p.schedules = [
      CashSchedule(
        rule: Rule(
          name: "Paycheck", amount: 250_000, start: date(2026, 6, 19), frequency: .biweekly,
          until: p.limit)),
      CashSchedule(
        rule: Rule(
          name: "Rent", amount: -160_000, start: date(2026, 7, 1), frequency: .monthly,
          until: p.limit)),
    ]
    let b = p.automaticBudget!
    // Jun 15: 150k -> Jun 19: 400k -> Jul 1: 240k -> room = 190k (< remaining 250k).
    precondition(b.income == 250_000 && b.bills == 0 && b.remaining == 250_000)
    precondition(b.available == 190_000 && b.limitingDate == date(2026, 7, 1))
    precondition(b.lowestBalance == 50_000)
    assertFlowInvariants(p, label: "next-month-rent-before-income")

    // Card payoff on nextPayment in July also constrains June allowance before next income.
    p.manualOpening[.primary] = 70_000
    p.paymentDay[.primary] = 2  // Jul 2, before Jul 3 paycheck!
    let withCard = p.automaticBudget!
    precondition(withCard.available == 120_000 && withCard.limitingDate == date(2026, 7, 2))
    precondition(withCard.lowestBalance == 50_000)
    assertFlowInvariants(p, label: "next-month-card-payoff")
  }

  static func checkDeficits() {
    // Checking below cushion even with zero spending.
    let jun1 = date(2026, 6, 1)
    var lowCash = Plan.personal(on: jun1)
    lowCash.checking = 30_000
    lowCash.minimumChecking = 50_000
    lowCash.schedules = [
      CashSchedule(
        rule: Rule(
          name: "Paycheck", amount: 200_000, start: date(2026, 6, 5), frequency: .biweekly,
          until: lowCash.limit))
    ]
    let lc = lowCash.automaticBudget!
    precondition(lc.remaining == 400_000 && lc.available == 0 && lc.today == 0)
    precondition(lc.weekday == 0 && lc.weekend == 0 && lc.average == 0)
    precondition(lc.limitingDate == jun1 && lc.lowestBalance == 30_000)
    assertFlowInvariants(lowCash, label: "below-cushion")

    // Income shortfall (bills exceed income) with healthy checking.
    var shortfall = Plan.personal(on: jun1)
    shortfall.checking = 500_000
    shortfall.minimumChecking = 50_000
    shortfall.schedules = [
      CashSchedule(
        rule: Rule(name: "Paycheck", amount: 100_000, start: date(2026, 6, 5), frequency: .once)),
      CashSchedule(
        rule: Rule(name: "Rent", amount: -160_000, start: date(2026, 6, 2), frequency: .once)),
    ]
    let sf = shortfall.automaticBudget!
    precondition(sf.remaining == -60_000 && sf.available == 0 && sf.limitingDate == nil)
    precondition(sf.today == 0 && sf.weekday == 0 && sf.weekend == 0 && sf.average == 0)
    precondition(sf.lowestBalance == 340_000)
    assertFlowInvariants(shortfall, label: "income-shortfall")

    // Negative checking balance.
    var overdrawn = Plan.personal(on: jun1)
    overdrawn.checking = -25_000
    overdrawn.minimumChecking = 0
    let od = overdrawn.automaticBudget!
    precondition(od.available == 0 && od.lowestBalance == -25_000)
    assertFlowInvariants(overdrawn, label: "negative-checking")
  }

  static func checkSpentTodayAndMonotonicity() {
    var p = bankFirstPlan(checking: 308_000)
    let before = p.automaticBudget!
    precondition(
      before.today == 5_739 && before.weekday == 5_739 && before.weekend == 31_563
        && before.average == 8_417)

    // 1. Card purchase today within today's allowance preserves weekday/weekend/average.
    p.charges.append(p.newCharge(on: .primary, name: "Lunch", amount: 2_000))
    let withinCard = p.automaticBudget!
    precondition(withinCard.spending == 2_000 && withinCard.remaining == before.remaining - 2_000)
    precondition(withinCard.available == before.available - 2_000)
    precondition(withinCard.today == before.today - 2_000)
    precondition(
      withinCard.weekday == before.weekday && withinCard.weekend == before.weekend
        && withinCard.average == before.average)
    assertFlowInvariants(p, label: "spent-today-card-within")

    // 2. Monotonicity across 1-cent boundary (before.today - 1, before.today, before.today + 1, +5000).
    var prev = before
    for spend in [before.today - 1, before.today, before.today + 1, before.today + 5_000] {
      var q = bankFirstPlan(checking: 308_000)
      q.charges.append(q.newCharge(on: .primary, name: "Purchase", amount: spend))
      let cur = q.automaticBudget!
      precondition(cur.today <= prev.today, "today increased at spend \(spend)")
      precondition(cur.available <= prev.available, "available increased at spend \(spend)")
      precondition(
        cur.weekday <= prev.weekday,
        "weekday jumped up at spend \(spend): \(prev.weekday) -> \(cur.weekday)")
      precondition(
        cur.weekend <= prev.weekend,
        "weekend jumped up at spend \(spend): \(prev.weekend) -> \(cur.weekend)")
      if spend > before.today {
        precondition(cur.today == 0)
        // Average over remaining 29 days.
        precondition(cur.average == Int((Double(cur.available) / 29.0).rounded()))
      }
      assertFlowInvariants(q, label: "monotonic-\(spend)")
      prev = cur
    }

    // 3. Posted & pending checking debit today within today's allowance.
    for isPending in [false, true] {
      var chk = bankFirstPlan(checking: isPending ? 308_000 : 306_000)
      chk.feed.linked = true
      chk.feed.accounts = [
        BankAccount(
          id: "c", name: "Checking", currency: "USD", balance: chk.checking, available: 306_000,
          updated: chk.today)
      ]
      precondition(chk.mapBank(["c": .checking]))
      chk.receiveTransactions(
        [
          BankTransaction(
            id: "lunch", account: "c", date: chk.today, name: "Cafe", amount: -2_000,
            pending: isPending)
        ],
        for: .checking)
      let res = chk.automaticBudget!
      precondition(res.today == before.today - 2_000 && res.available == before.available - 2_000)
      precondition(
        res.weekday == before.weekday && res.weekend == before.weekend
          && res.average == before.average)
      assertFlowInvariants(chk, label: "spent-today-checking-pending-\(isPending)")
      if isPending {
        chk.useAvailable = true
        let availRes = chk.automaticBudget!
        precondition(
          availRes == res, "useAvailable should match posted+pending when available reflects hold")
        assertFlowInvariants(chk, label: "spent-today-checking-useAvailable")
      }
    }

    // 4. Matched planned purchase today releases reserve without wiping out today's discretionary allowance.
    var matched = bankFirstPlan(checking: 308_000)
    matched.rules.append(
      Rule(name: "Groceries", amount: 20_000, start: matched.today, frequency: .once))
    let beforeGroceries = matched.automaticBudget!
    let reserveKey = matched.bookings.first { $0.name == "Groceries" }!.key
    matched.charges.append(
      matched.newCharge(on: .primary, name: "Groceries", amount: 18_650, match: reserveKey))
    let afterGroceries = matched.automaticBudget!
    precondition(afterGroceries.remaining == beforeGroceries.remaining + 1_350)
    precondition(
      afterGroceries.today >= beforeGroceries.today,
      "Matched planned purchase must not eat today's allowance")
    assertFlowInvariants(matched, label: "matched-reserve-today")

    // 5. Last day of month: within allowance vs overspent (no division by zero).
    let jun30 = date(2026, 6, 30)
    var lastDay = Plan.personal(on: jun30)
    lastDay.checking = 100_000
    lastDay.minimumChecking = 20_000
    lastDay.schedules = [
      CashSchedule(rule: Rule(name: "Pay", amount: 50_000, start: jun30, frequency: .once))
    ]
    precondition(lastDay.automaticBudget!.today == 50_000)
    lastDay.charges = [lastDay.newCharge(on: .primary, name: "Snack", amount: 15_000)]
    precondition(
      lastDay.automaticBudget!.today == 35_000 && lastDay.automaticBudget!.available == 35_000)
    assertFlowInvariants(lastDay, label: "last-day-within")
    lastDay.charges.append(lastDay.newCharge(on: .primary, name: "Splurge", amount: 40_000))
    let overLast = lastDay.automaticBudget!
    precondition(
      overLast.today == 0 && overLast.available == 0 && overLast.weekday == 0
        && overLast.average == 0)
    assertFlowInvariants(lastDay, label: "last-day-over")
  }

  static func checkExcludeTodayAndDateEdges() {
    var p = bankFirstPlan(checking: 308_000)
    p.excludeToday = true
    let b = p.automaticBudget!
    precondition(b.today == 0 && b.available == 252_500 && p.days.count == 29)
    precondition(!p.flows.contains { $0.isAllowance && $0.date == p.today })
    precondition(b.average == Int((252_500.0 / 29.0).rounded()))
    assertFlowInvariants(p, label: "exclude-today")

    // excludeToday on the last day of the month leaves 0 active days.
    var last = Plan.personal(on: date(2026, 6, 30))
    last.checking = 100_000
    last.schedules = [
      CashSchedule(
        rule: Rule(name: "Pay", amount: 50_000, start: date(2026, 6, 30), frequency: .once))
    ]
    last.excludeToday = true
    let lb = last.automaticBudget!
    precondition(
      last.days.isEmpty && lb.available == 0 && lb.today == 0 && lb.weekday == 0 && lb.average == 0)
    assertFlowInvariants(last, label: "exclude-last-day")

    // Future custom allowanceStart > today.
    var futureStart = bankFirstPlan(checking: 308_000)
    futureStart.allowanceStart = date(2026, 6, 10)
    let fb = futureStart.automaticBudget!
    precondition(
      fb.today == 0 && fb.available == 252_500 && futureStart.days.first == date(2026, 6, 10))
    assertFlowInvariants(futureStart, label: "future-allowance-start")

    // Ended custom period (today > end).
    var ended = Plan.personal(on: date(2026, 6, 1))
    ended.monthly = false
    ended.checking = 80_000
    ended.advance(to: date(2026, 7, 3))
    let eb = ended.automaticBudget!
    precondition(
      ended.days.isEmpty && eb.available == 0 && eb.today == 0 && eb.average == 0
        && eb.lowestBalance == 80_000)
    assertFlowInvariants(ended, label: "ended-period")
  }

  static func checkRoundingAndWeekendEdgeCases() {
    // Test weekendPercent sweep and prime/odd remainders for exact sum and floor preservation.
    for pct in [0, 1, 33, 50, 75, 99, 100] {
      for amount in [1, 2, 3, 7, 13, 99, 100, 101, 999, 10_003] {
        var p = Plan.personal(on: date(2026, 6, 1))
        p.checking = amount + 50_000
        p.minimumChecking = 50_000
        p.weekendPercent = pct
        p.schedules = [
          CashSchedule(
            rule: Rule(name: "Pay", amount: amount, start: date(2026, 6, 1), frequency: .once))
        ]
        assertFlowInvariants(p, label: "pct-\(pct)-amt-\(amount)")
      }
    }

    // Only weekdays remaining (Mon Jun 29 – Tue Jun 30, 2026).
    var onlyWeekdays = Plan.personal(on: date(2026, 6, 29))
    onlyWeekdays.checking = 50_000
    onlyWeekdays.weekendPercent = 100  // Even at 100% weekend, falls back cleanly to weekdays!
    onlyWeekdays.schedules = [
      CashSchedule(
        rule: Rule(name: "Pay", amount: 10_000, start: date(2026, 6, 29), frequency: .once))
    ]
    let ow = onlyWeekdays.automaticBudget!
    precondition(
      ow.available == 10_000 && ow.weekday == 5_000 && ow.today == 5_000 && ow.weekend == 0
        && ow.average == 5_000)
    assertFlowInvariants(onlyWeekdays, label: "only-weekdays")

    // Only weekend days remaining: Sat Jan 30 – Sun Jan 31, 2027 (2 days) & Sun Jan 31, 2027 (1 day).
    var twoWeekendDays = Plan.personal(on: date(2027, 1, 30))
    twoWeekendDays.checking = 50_000
    twoWeekendDays.weekendPercent = 0  // Even at 0% weekend, falls back cleanly to weekend days!
    twoWeekendDays.schedules = [
      CashSchedule(
        rule: Rule(name: "Pay", amount: 10_000, start: date(2027, 1, 30), frequency: .once))
    ]
    let tw = twoWeekendDays.automaticBudget!
    precondition(
      tw.available == 10_000 && tw.weekday == 0 && tw.weekend == 10_000 && tw.today == 5_000
        && tw.average == 5_000)
    assertFlowInvariants(twoWeekendDays, label: "two-weekend-days")

    var singleSunday = Plan.personal(on: date(2027, 1, 31))
    singleSunday.checking = 50_000
    singleSunday.weekendPercent = 50
    singleSunday.schedules = [
      CashSchedule(
        rule: Rule(name: "Pay", amount: 10_000, start: date(2027, 1, 31), frequency: .once))
    ]
    let ss = singleSunday.automaticBudget!
    precondition(
      ss.available == 10_000 && ss.weekday == 0 && ss.today == 10_000 && ss.weekend == 20_000
        && ss.average == 10_000)
    assertFlowInvariants(singleSunday, label: "single-sunday")

    // Overspending Friday (only weekday left) at weekendPercent=0 falls back to Sat–Sun without div-by-zero.
    var friEnd = Plan.personal(on: date(2027, 1, 29))  // Fri Jan 29, Sat Jan 30, Sun Jan 31
    friEnd.checking = 100_000
    friEnd.weekendPercent = 0
    friEnd.schedules = [
      CashSchedule(
        rule: Rule(name: "Pay", amount: 30_000, start: date(2027, 1, 29), frequency: .once))
    ]
    friEnd.charges = [friEnd.newCharge(on: .primary, name: "Big", amount: 35_000)]
    precondition(friEnd.automaticBudget!.available == 0)
    friEnd.charges = [friEnd.newCharge(on: .primary, name: "Part", amount: 20_000)]
    // Now test weekendPercent=50 overspending Friday: before.today = 15_000, spend 20_000 -> Sat & Sun share 10_000.
    friEnd.weekendPercent = 50
    let fb = friEnd.automaticBudget!
    precondition(
      fb.today == 0 && fb.available == 10_000 && fb.weekday == 0 && fb.weekend == 10_000
        && fb.average == 5_000)
    assertFlowInvariants(friEnd, label: "overspend-only-weekday")

    // Overflow safety: large 10-figure balance over 5-year horizon.
    var huge = Plan.personal(on: date(2026, 6, 1))
    huge.monthly = false
    huge.end = huge.limit
    huge.checking = 100_000_000_000
    huge.minimumChecking = 500_000_000
    huge.schedules = [
      CashSchedule(
        rule: Rule(name: "Grant", amount: 50_000_000_000, start: date(2026, 6, 1), frequency: .once)
      )
    ]
    let hb = huge.automaticBudget!
    precondition(hb.available == 50_000_000_000 && hb.lowestBalance >= huge.minimumChecking)
    assertFlowInvariants(huge, label: "overflow-safety")
  }

  static func checkDSTAndLeapYear() {
    // March 2026 (Spring Forward), November 2026 (Fall Back), February 2028 (Leap Year, 29 days).
    for (y, m, expectedDays) in [(2026, 3, 31), (2026, 11, 30), (2028, 2, 29), (2027, 2, 28)] {
      var p = Plan.personal(on: date(y, m, 1))
      p.checking = 200_000
      p.minimumChecking = 50_000
      p.schedules = [
        CashSchedule(
          rule: Rule(name: "Pay", amount: 300_000, start: date(y, m, 1), frequency: .once))
      ]
      precondition(p.days.count == expectedDays, "Expected \(expectedDays) days in \(y)-\(m)")
      assertFlowInvariants(p, label: "calendar-\(y)-\(m)")
    }
  }

  static func checkMidmonthAndRollover() {
    // 1. Bank-linked midmonth setup: Dec 1 Payroll posted, next schedule starts Jan 1 (including renamed schedule).
    let dec18 = date(2026, 12, 18)
    var mid = Plan.personal(on: dec18)
    mid.feed.linked = true
    mid.feed.accounts = [
      BankAccount(
        id: "chk", name: "Checking", currency: "USD", balance: 400_000, available: nil,
        updated: dec18)
    ]
    precondition(mid.mapBank(["chk": .checking]))
    mid.receiveTransactions(
      [
        BankTransaction(
          id: "p1", account: "chk", date: date(2026, 12, 1), name: "ADP WAGE PAY", amount: 200_000,
          pending: false),
        BankTransaction(
          id: "r1", account: "chk", date: date(2026, 12, 1), name: "Cedar Hill Rent",
          amount: -100_000, pending: false),
        BankTransaction(
          id: "c1", account: "chk", date: date(2026, 12, 10), name: "Coffee", amount: -1_500,
          pending: false),
      ], for: .checking)
    mid.schedules = [
      // Renamed from "ADP WAGE PAY" to "Salary" with start advanced to Jan 1.
      CashSchedule(
        rule: Rule(
          name: "Salary", amount: 200_000, start: date(2027, 1, 1), frequency: .monthly,
          until: mid.limit)),
      CashSchedule(
        rule: Rule(
          name: "Rent", amount: -100_000, start: date(2027, 1, 1), frequency: .monthly,
          until: mid.limit)),
    ]
    mid.minimumChecking = 50_000
    let mb = mid.automaticBudget!
    precondition(
      mb.income == 200_000 && mb.bills == 100_000 && mb.spending == 1_500 && mb.remaining == 98_500)
    assertFlowInvariants(mid, label: "midmonth-prestart-renamed")

    // 2. Monthly rollover: June unpaid card charge becomes prior debt in July, not July spending;
    //    pending June 30 checking debit still reduces July 1 checking without counting in July spending.
    var roll = Plan.personal(on: date(2026, 6, 30))
    roll.feed.linked = true
    roll.feed.accounts = [
      BankAccount(
        id: "chk", name: "Checking", currency: "USD", balance: 200_000, available: nil,
        updated: date(2026, 6, 30))
    ]
    precondition(roll.mapBank(["chk": .checking]))
    roll.paymentDay[.primary] = 12
    roll.schedules = [
      CashSchedule(
        rule: Rule(
          name: "Paycheck", amount: 300_000, start: date(2026, 6, 1), frequency: .monthly,
          until: roll.limit))
    ]
    roll.charges = [roll.newCharge(on: .primary, name: "June Trip", amount: 40_000)]
    roll.receiveTransactions(
      [
        BankTransaction(
          id: "hold-jun30", account: "chk", date: date(2026, 6, 30), name: "Late Cafe",
          amount: -5_000, pending: true)
      ], for: .checking)
    roll.advance(to: date(2026, 7, 1))
    let rb = roll.automaticBudget!
    // July has Jul 1 Paycheck (+300k), 0 July spending, 0 July bills, prior card payoff (-40k on Jul 12),
    // and still-pending Jun 30 checking debit (-5k on Jul 1).
    precondition(rb.income == 300_000 && rb.spending == 0 && rb.remaining == 300_000)
    precondition(
      roll.flows.contains {
        $0.name == "Pending · Late Cafe" && $0.amount == -5_000 && $0.date == date(2026, 7, 1)
      })
    precondition(
      roll.flows.contains {
        $0.name == "Card 1 · estimated payment" && $0.amount == -40_000
          && $0.date == date(2026, 7, 12)
      })
    assertFlowInvariants(roll, label: "monthly-rollover")
  }

  static func checkSplitsAndRefunds() {
    let jun1 = date(2026, 6, 1)
    var p = Plan.personal(on: jun1)
    p.checking = 200_000
    p.minimumChecking = 50_000
    p.setHousehold(p.members + [Member(id: 1, name: "Alex")])
    p.cardSplits[.primary] = p.everyone
    p.paymentDay[.primary] = 10
    p.schedules = [
      CashSchedule(rule: Rule(name: "Pay", amount: 200_000, start: jun1, frequency: .once))
    ]
    let base = p.automaticBudget!

    // Split dinner $80 (mine $40 <= base.today $45.45, Alex $40 due Jun 21, card paid Jun 10).
    var dinner = p.newCharge(on: .primary, name: "Dinner", amount: 8_000)
    dinner.dueDate = date(2026, 6, 21)
    p.charges = [dinner]
    let withDinner = p.automaticBudget!
    precondition(withDinner.spending == 4_000 && withDinner.remaining == base.remaining - 4_000)
    precondition(withDinner.today == base.today - 4_000 && withDinner.weekday == base.weekday)
    // Checking fronts full $80 on Jun 10, recovers $40 on Jun 21.
    precondition(
      p.flows.contains {
        $0.name == "Card 1 · estimated payment" && $0.amount == -8_000
          && $0.date == date(2026, 6, 10)
      })
    precondition(
      p.flows.contains {
        $0.name == "Share · Dinner" && $0.amount == 4_000 && $0.date == date(2026, 6, 21)
      })
    assertFlowInvariants(p, label: "split-charge")

    // Same-day refund restores today's full allowance.
    precondition(p.refund(dinner.id))
    let refundedSameDay = p.automaticBudget!
    precondition(
      refundedSameDay.spending == 0 && refundedSameDay.today == base.today
        && refundedSameDay.remaining == base.remaining)
    assertFlowInvariants(p, label: "same-day-refund")

    // Prior-day refund increases remaining without negating a separate lunch bought today.
    var p2 = Plan.personal(on: date(2026, 6, 10))
    p2.checking = 300_000
    p2.schedules = [
      CashSchedule(
        rule: Rule(name: "Pay", amount: 200_000, start: date(2026, 6, 10), frequency: .once))
    ]
    var oldShoes = p2.newCharge(on: .primary, name: "Shoes", amount: 10_000)
    oldShoes.purchaseDate = date(2026, 6, 2)
    p2.charges = [oldShoes]
    precondition(p2.refund(oldShoes.id))  // Refund dated Jun 10 reversing Jun 2 shoes.
    let beforeLunch = p2.automaticBudget!
    precondition(beforeLunch.spending == 0)
    p2.charges.append(p2.newCharge(on: .primary, name: "Lunch", amount: 2_000))
    let afterLunch = p2.automaticBudget!
    precondition(
      afterLunch.today == beforeLunch.today - 2_000 && afterLunch.weekday == beforeLunch.weekday)
    assertFlowInvariants(p2, label: "prior-day-refund-plus-lunch")
  }

  static func checkCheckingPostedPendingAndOverdue() {
    let jun10 = date(2026, 6, 10)
    // 1. Linked plan: missing overdue income must not inflate allowance; unpaid past bill must stay reserved.
    var linked = Plan.personal(on: jun10)
    linked.feed.linked = true
    linked.feed.accounts = [
      BankAccount(
        id: "chk", name: "Checking", currency: "USD", balance: 200_000, available: nil,
        updated: jun10)
    ]
    precondition(linked.mapBank(["chk": .checking]))
    let latePay = CashSchedule(
      rule: Rule(name: "Payroll", amount: 250_000, start: date(2026, 6, 5), frequency: .once))
    let unpaidRent = CashSchedule(
      rule: Rule(name: "Rent", amount: -160_000, start: date(2026, 6, 1), frequency: .once))
    let upcomingPay = CashSchedule(
      rule: Rule(name: "Bonus", amount: 200_000, start: date(2026, 6, 15), frequency: .once))
    linked.schedules = [latePay, unpaidRent, upcomingPay]
    linked.minimumChecking = 50_000

    let lb = linked.automaticBudget!
    // Missing Jun 5 Payroll excluded from income! Only Jun 15 Bonus (200k) counts.
    // Unpaid Jun 1 Rent (160k) counted in bills and reserved on today (Jun 10) -> checking drops 200k - 160k = 40k < 50k floor.
    precondition(lb.income == 200_000 && lb.bills == 160_000 && lb.remaining == 40_000)
    precondition(lb.available == 0 && lb.limitingDate == jun10 && lb.lowestBalance == 40_000)
    precondition(linked.overdueCash.count == 2)
    assertFlowInvariants(linked, label: "linked-overdue-unmatched")

    // Once Jun 1 Rent posts (at actual $1650) and Jun 5 Payroll posts (at actual $2550):
    linked.checking = 290_000  // Updated bank balance reflecting posted transactions
    linked.receiveTransactions(
      [
        BankTransaction(
          id: "rent-actual", account: "chk", date: date(2026, 6, 2), name: "Rent", amount: -165_000,
          pending: false),
        BankTransaction(
          id: "pay-actual", account: "chk", date: date(2026, 6, 6), name: "Payroll",
          amount: 255_000, pending: false),
      ], for: .checking)
    let matched = linked.automaticBudget!
    precondition(matched.income == 455_000 && matched.bills == 165_000 && matched.spending == 0)
    precondition(matched.remaining == 290_000 && matched.available == 290_000)
    precondition(linked.overdueCash.isEmpty)
    assertFlowInvariants(linked, label: "linked-overdue-matched-actuals")

    // Skipping an upcoming occurrence removes it from both budget and checking.
    linked.skipped.insert(upcomingPay.key(date(2026, 6, 15)))
    let skippedRes = linked.automaticBudget!
    precondition(skippedRes.income == 255_000 && skippedRes.remaining == 90_000)
    assertFlowInvariants(linked, label: "skipped-occurrence")

    // Linked plan: manually clearing an unpaid past bill releases the overdue reservation without changing linked checking.
    var linkedClear = Plan.personal(on: jun10)
    linkedClear.feed.linked = true
    linkedClear.feed.accounts = [
      BankAccount(
        id: "chk", name: "Checking", currency: "USD", balance: 200_000, available: nil,
        updated: jun10)
    ]
    precondition(linkedClear.mapBank(["chk": .checking]))
    let oldBill = CashSchedule(
      rule: Rule(name: "Water", amount: -10_000, start: date(2026, 6, 2), frequency: .once))
    linkedClear.schedules = [
      CashSchedule(rule: Rule(name: "Pay", amount: 100_000, start: jun10, frequency: .once)),
      oldBill,
    ]
    precondition(
      linkedClear.overdueCash.count == 1
        && linkedClear.flows.contains { $0.name == "Overdue · Water" })
    linkedClear.clearCash(oldBill, date: date(2026, 6, 2))
    precondition(
      linkedClear.overdueCash.isEmpty
        && !linkedClear.flows.contains { $0.name == "Overdue · Water" })
    precondition(
      linkedClear.automaticBudget!.bills == 10_000 && linkedClear.currentChecking == 200_000)
    assertFlowInvariants(linkedClear, label: "linked-overdue-manual-clear")

    // Prior-period weekly occurrence (May 25) must never steal a June 1 checking transaction from June 1's occurrence.
    var crossMonth = Plan.personal(on: jun10)
    crossMonth.feed.linked = true
    crossMonth.feed.accounts = [
      BankAccount(
        id: "chk", name: "Checking", currency: "USD", balance: 300_000, available: nil,
        updated: jun10)
    ]
    precondition(crossMonth.mapBank(["chk": .checking]))
    crossMonth.schedules = [
      CashSchedule(rule: Rule(name: "Pay", amount: 200_000, start: jun10, frequency: .once)),
      CashSchedule(
        rule: Rule(
          name: "Childcare", amount: -20_000, start: date(2026, 5, 25), frequency: .weekly,
          until: crossMonth.limit)),
    ]
    crossMonth.receiveTransactions(
      [
        BankTransaction(
          id: "cc-jun1", account: "chk", date: date(2026, 6, 1), name: "Childcare", amount: -20_000,
          pending: false),
        BankTransaction(
          id: "cc-jun8", account: "chk", date: date(2026, 6, 8), name: "Childcare", amount: -20_000,
          pending: false),
      ], for: .checking)
    let cm = crossMonth.automaticBudget!
    // June has 5 Mondays: Jun 1, 8 (matched), 15, 22, 29 (upcoming) = 100_000; 0 overdue.
    precondition(cm.bills == 100_000 && cm.spending == 0 && crossMonth.overdueCash.isEmpty)
    assertFlowInvariants(crossMonth, label: "cross-month-weekly-match")

    // 2. Pending checking debit matching an uncleared bill schedule: counted once, both posted and useAvailable.
    var pendingBill = Plan.personal(on: jun10)
    pendingBill.feed.linked = true
    pendingBill.feed.accounts = [
      BankAccount(
        id: "chk", name: "Checking", currency: "USD", balance: 300_000, available: 140_000,
        updated: jun10)
    ]
    precondition(pendingBill.mapBank(["chk": .checking]))
    pendingBill.schedules = [
      CashSchedule(rule: Rule(name: "Paycheck", amount: 300_000, start: jun10, frequency: .once)),
      CashSchedule(
        rule: Rule(name: "Rent", amount: -160_000, start: date(2026, 6, 11), frequency: .once)),
    ]
    pendingBill.receiveTransactions(
      [
        BankTransaction(
          id: "rent-pend", account: "chk", date: jun10, name: "Rent", amount: -160_000,
          pending: true)
      ], for: .checking)
    let pbPosted = pendingBill.automaticBudget!
    precondition(
      pbPosted.bills == 160_000 && pbPosted.spending == 0 && pbPosted.remaining == 140_000)
    // Ending checking: 300k + 300k - 160k (pending once) - 140k (daily) = 300k.
    precondition(pendingBill.daily.last?.balance == 300_000)
    assertFlowInvariants(pendingBill, label: "pending-bill-posted")

    pendingBill.useAvailable = true
    let pbAvail = pendingBill.automaticBudget!
    precondition(pbAvail.bills == 160_000 && pbAvail.spending == 0 && pbAvail.remaining == 140_000)
    // Available (140k) already deducted Rent, and duplicate upcoming Rent schedule was suppressed.
    precondition(pendingBill.daily.last?.balance == 300_000)
    assertFlowInvariants(pendingBill, label: "pending-bill-available")

    // 3. Explicit matchChecking with variable amount updates bills to actual.
    var varBill = Plan.personal(on: jun10)
    varBill.feed.linked = true
    varBill.feed.accounts = [
      BankAccount(
        id: "chk", name: "Checking", currency: "USD", balance: 250_000, available: nil,
        updated: jun10)
    ]
    precondition(varBill.mapBank(["chk": .checking]))
    let elec = CashSchedule(
      rule: Rule(name: "Electric", amount: -11_000, start: date(2026, 6, 8), frequency: .once))
    varBill.schedules = [
      CashSchedule(rule: Rule(name: "Pay", amount: 200_000, start: jun10, frequency: .once)),
      elec,
    ]
    varBill.receiveTransactions(
      [
        BankTransaction(
          id: "e1", account: "chk", date: date(2026, 6, 8), name: "City Power Co", amount: -12_250,
          pending: false)
      ], for: .checking)
    let occ = varBill.bankOccurrences(for: varBill.feed.checkingTransactions[0])[0]
    precondition(varBill.matchChecking("e1", occurrence: occ))
    let vb = varBill.automaticBudget!
    precondition(vb.bills == 12_250 && vb.spending == 0 && vb.remaining == 187_750)
    assertFlowInvariants(varBill, label: "explicit-match-variable-bill")
  }

  static func checkTransfersAndCardPayments() {
    let jun10 = date(2026, 6, 10)
    var p = Plan.personal(on: jun10)
    p.feed.linked = true
    p.feed.accounts = [
      BankAccount(
        id: "chk", name: "Checking", currency: "USD", balance: 400_000, available: nil,
        updated: jun10),
      BankAccount(
        id: "crd", name: "Coast Card", currency: "USD", balance: -30_000, available: nil,
        updated: jun10),
    ]
    precondition(p.mapBank(["chk": .checking, "crd": .card(.primary)]))
    p.paymentDay[.primary] = 20
    p.schedules = [
      CashSchedule(
        rule: Rule(name: "Paycheck", amount: 300_000, start: date(2026, 6, 15), frequency: .once)),
      CashSchedule(
        rule: Rule(
          name: "Savings transfer", amount: -25_000, start: date(2026, 6, 5), frequency: .monthly,
          until: p.limit)),
    ]
    p.payments = [
      CardPayment(card: .primary, amount: 50_000, date: date(2026, 6, 8), source: "SimpleFIN")
    ]
    p.receiveTransactions(
      [
        // Transfer from savings: must not inflate income or create negative spending.
        BankTransaction(
          id: "sav-in", account: "chk", date: date(2026, 6, 3), name: "Transfer from Savings",
          amount: 100_000, pending: false),
        // Recurring savings transfer: counted once in bills, not in spending.
        BankTransaction(
          id: "sav-out", account: "chk", date: date(2026, 6, 5), name: "Savings transfer",
          amount: -25_000, pending: false),
        // Credit card payment matching plan.payments: must not count in spending.
        BankTransaction(
          id: "cc-pay", account: "chk", date: date(2026, 6, 8), name: "Coast Card Autopay",
          amount: -50_000, pending: false),
        // Pending explicit payment matching posted card balance ($300): must not count as spending or double-count card payoff.
        BankTransaction(
          id: "cc-pend", account: "chk", date: jun10, name: "Coast Card Payment", amount: -30_000,
          pending: true, payment: true),
        // Debit purchase & full same-merchant refund: cancel to $0 spending.
        BankTransaction(
          id: "t-buy", account: "chk", date: date(2026, 6, 4), name: "Target", amount: -4_500,
          pending: false),
        BankTransaction(
          id: "t-ref", account: "chk", date: date(2026, 6, 7), name: "Target", amount: 4_500,
          pending: false),
        // Genuine checking spending:
        BankTransaction(
          id: "mkt", account: "chk", date: date(2026, 6, 9), name: "Public Market", amount: -3_200,
          pending: false),
      ], for: .checking)

    let b = p.automaticBudget!
    precondition(b.income == 300_000, "Savings transfer must not inflate income, got \(b.income)")
    precondition(
      b.bills == 25_000, "Savings transfer schedule counts once in bills, got \(b.bills)")
    precondition(
      b.spending == 3_200, "Only Public Market should count as spending, got \(b.spending)")
    precondition(b.remaining == 271_800)
    // Pending $300 card payment on today zeroed the duplicate $300 estimated card payment on Jun 20.
    precondition(!p.flows.contains { $0.name.contains("estimated payment") })
    precondition(
      p.flows.contains { $0.name == "Pending · Coast Card Payment" && $0.amount == -30_000 })
    assertFlowInvariants(p, label: "transfers-and-card-payments")
  }

  static func checkEditsCapBufferAndCodable() throws {
    var p = bankFirstPlan(checking: 220_000, cushion: 50_000)
    let baseline = p.automaticBudget!

    // The sample cap has no effect on a personal estimate or forecast.
    let flowsBefore = p.flows.map { ($0.date, $0.name, $0.amount, $0.balance) }
    p.cap = 9_999_999
    precondition(p.automaticBudget == baseline)
    precondition(
      p.flows.map { ($0.date, $0.name, $0.amount, $0.balance) }.elementsEqual(flowsBefore, by: ==))

    // Hypothetical savings buffer NEVER recomputes automaticBudget, only shifts forecast flows.
    p.buffer = 75_000
    precondition(p.automaticBudget == baseline)
    assertFlowInvariants(p, label: "buffer-does-not-inflate")
    p.buffer = 0

    // Editing minimumChecking relaxes timing limit.
    p.minimumChecking = 0
    let lowerFloor = p.automaticBudget!
    precondition(lowerFloor.available > baseline.available)
    assertFlowInvariants(p, label: "edited-cushion")

    // Editing schedule and weekendPercent updates cleanly.
    p.weekendPercent = 75
    let moreWeekend = p.automaticBudget!
    precondition(
      moreWeekend.weekend > lowerFloor.weekend && moreWeekend.weekday < lowerFloor.weekday)
    assertFlowInvariants(p, label: "edited-weekend-percent")

    // Codable round-trip (JSON & PropertyList).
    let json = try JSONEncoder().encode(p)
    let fromJSON = try JSONDecoder().decode(Plan.self, from: json)
    precondition(
      fromJSON.minimumChecking == p.minimumChecking && fromJSON.automaticBudget == p.automaticBudget
    )

    let plist = try PropertyListEncoder().encode(p)
    let fromPlist = try PropertyListDecoder().decode(Plan.self, from: plist)
    precondition(
      fromPlist.minimumChecking == p.minimumChecking
        && fromPlist.automaticBudget == p.automaticBudget)
  }
}
