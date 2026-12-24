// SPDX-License-Identifier: MPL-2.0
import CryptoKit
import Foundation

@main struct RegisterChecks {
  static func main() throws {
    sample()
    horizonLeavesTheBudgetAlone()
    laterSpending()
    pendingTwins()
    plannedPurchasesContinue()
    byHand()
    linked()
    transfersBetweenChecking()
    disconnected()
    purchasesTheBankReports()
    whatAnEntryPaid()
    clearSkipAndRestore()
    shortfalls()
    months()
    searching()
    clearedEarlyOrLate()
    closesMatchTheBudget()
    remembersTheLastAnswer()
    anyOrderAddsUp()
    onTheWayAndWhichCard()
    try saving()
    staysQuick()
    print("Register, look-ahead, history, shortfall and monthly checks passed")
  }

  // Every register has to add up, whatever it's built from.
  @discardableResult
  static func check(_ p: Plan, _ label: String) -> Register {
    let r = Register(p)
    precondition(r.current == p.currentChecking, label)
    var balance = r.opening
    var last = r.start
    for row in r.past {
      if row.counts { balance += row.amount }
      precondition(row.balance == balance && row.date >= last && row.date <= r.today, label)
      last = row.date
    }
    precondition(balance == r.current, "\(label): today's row must equal checking")
    precondition(r.balance(on: r.start.plus(-1)) == nil, label)
    // Unfold everyday spending to check each day.
    func days(_ row: LedgerEntry) -> [LedgerEntry] {
      row.parts.isEmpty ? [row] : row.parts.flatMap(days)
    }
    for row in r.ahead where !row.parts.isEmpty {
      precondition(row.amount == days(row).reduce(0) { $0 + $1.amount }, label)
      precondition(row.balance == days(row).last!.balance, label)
      precondition(row.from == days(row).first!.date && row.date == days(row).last!.date, label)
    }
    // A day's last row, the banner and the chart all name the same balance.
    for (row, next) in zip(r.ahead, r.ahead.dropFirst().map(Optional.some) + [nil])
    where row.counts && row.date != next?.date {
      precondition(row.balance == r.balance(on: row.date), "\(label): one balance a day")
    }
    let total = r.ahead.filter(\.counts).reduce(0) { $0 + $1.amount }
    precondition(r.ending == r.current + total, label)
    precondition(r.ahead.allSatisfy { $0.date >= r.today && $0.date <= r.end }, label)
    let ids = (r.past + r.ahead).map(\.id)
    precondition(Set(ids).count == ids.count, "\(label): row ids must be unique")
    precondition(zip(r.closes, r.closes.dropFirst()).allSatisfy { $0.date < $1.date }, label)
    precondition(r.closes.first!.date == r.start && r.closes.last!.date <= r.end, label)
    precondition(r.balance(on: r.end.plus(1)) == nil, label)
    let sections = r.months(earlier: true).map(\.id)
    precondition(zip(sections, sections.dropFirst()).allSatisfy { $0 < $1 }, "\(label): months")
    // Each month picks up where the last one ended.
    var carried = r.opening
    for month in r.summaries {
      precondition(month.end == carried + month.net, "\(label): month")
      // The lowest day counts the balance it was handed, unless the first day changed it.
      let quiet = !r.closes.contains { $0.date == month.from }
      precondition(month.lowest <= (quiet ? min(carried, month.end) : month.end), label)
      carried = month.end
    }
    precondition(carried == r.ending, label)
    return r
  }

  static func same(_ a: [Flow], _ b: [Flow]) -> Bool {
    a.count == b.count
      && zip(a, b).allSatisfy {
        $0.id == $1.id && $0.date == $1.date && $0.name == $1.name && $0.amount == $1.amount
          && $0.balance == $1.balance && $0.schedule == $1.schedule
      }
  }

  static func repeating(
    _ name: String, _ amount: Int, _ start: Date, _ p: Plan, _ frequency: Frequency = .monthly
  ) -> CashSchedule {
    CashSchedule(
      rule: Rule(name: name, amount: amount, start: start, frequency: frequency, until: p.limit))
  }

  // A paycheck, rent and $1,500 a month left for everything else.
  static func plan(on date: Date = day(1, 4)) -> Plan {
    var p = Plan.personal(on: date)
    p.checking = 400_000
    p.schedules = [
      repeating("Pay", 300_000, day(1, 15), p), repeating("Rent", -150_000, day(1, 20), p),
    ]
    return p
  }

  static func bank(_ p: inout Plan, _ accounts: [(String, Int)], since: Date) {
    p.feed.linked = true
    p.feed.accounts = accounts.map {
      BankAccount(
        id: $0.0, name: $0.0, currency: "USD", balance: $0.1, available: nil, updated: p.today)
    }
    precondition(p.mapBank(Dictionary(uniqueKeysWithValues: accounts.map { ($0.0, .checking) })))
    for i in p.feed.accounts.indices { p.feed.accounts[i].since = since }
  }

  static func row(
    _ id: String, _ date: Date, _ name: String, _ amount: Int, _ account: String = "a",
    pending: Bool = false
  ) -> BankTransaction {
    BankTransaction(
      id: id, account: account, date: date, name: name, amount: amount, pending: pending)
  }

  // A pending deposit is listed but not counted, and a card payment row knows its card.
  static func onTheWayAndWhichCard() {
    var p = plan()
    bank(&p, [("a", 400_000)], since: day(1, 1))
    let other = p.saveCard(name: "Second")!
    p.record(p.newCharge(on: other, name: "Shoes", amount: 6_000))
    p.receiveTransactions([row("old", day(1, 2), "Grocer", -700)], for: .checking)
    let before = Register(p)
    precondition(before.ahead.contains { $0.source == .cards && $0.card == other })
    p.feed.records["in"] = BankRecord(
      transaction: row("in", day(1, 3), "MOBILE DEPOSIT 88", 12_345, pending: true),
      destination: .checking, status: .checking)
    let after = Register(p)
    let waiting = after.ahead.first { $0.id == "pending-in" }
    precondition(waiting?.counts == false && waiting?.source == .bank("in"))
    precondition(after.ending == before.ending && after.low == before.low)
    precondition(Register.matches(waiting!, "deposit 88") && Register.matches(waiting!, "Jan 4"))
    // It's listed today. The bank's own day finds it too.
    precondition(Register.matches(waiting!, "Jan 3") && !Register.matches(waiting!, "Jan 2"))
    // A row is found by the day it's listed under, which isn't always today.
    let posted = after.past.first { $0.id == "bank-old" }!
    precondition(Register.matches(posted, "Jan 2") && !Register.matches(posted, "Jan 4"))
  }

  // Two pending entries can look the same. Each keeps its own row, words and place to open.
  static func pendingTwins() {
    var p = plan()
    bank(&p, [("a", 400_000)], since: day(1, 1))
    let pay = CashSchedule(
      rule: Rule(
        name: "Fernway payroll", amount: 50_000, start: day(1, 5), frequency: .monthly,
        until: p.limit))
    p.schedules = [pay]
    func add(_ entry: BankTransaction) {
      p.feed.records[entry.id] = BankRecord(
        transaction: entry, destination: .checking, status: .checking)
    }
    add(row("one", day(1, 4), "Fernway payroll", 50_000, pending: true))
    p.feed.checkingMatches["one"] = CheckingMatch(scheduleID: pay.id, date: day(1, 5))
    add(row("two", day(1, 4), "MOBILE DEPOSIT 88", 50_000, pending: true))
    // The first is the planned pay. The second still shows, and isn't counted yet.
    var r = Register(p)
    var held = r.ahead.filter { if case .bank = $0.source { return true } else { return false } }
    precondition(held.map(\.source) == [.bank("one"), .bank("two")], "\(held)")
    precondition(held.map(\.counts) == [true, false])

    // A row left behind by a replaced account looks the same as the new one.
    for (id, account) in [("a-old", "gone"), ("b-new", "a")] {
      var hold = row(id, day(1, 3), "Quarry Hardware", -7_300, account, pending: true)
      hold.memo = "AISLE NINE"
      add(hold)
    }
    r = Register(p)
    held = r.ahead.filter { $0.amount == -7_300 }
    precondition(held.map(\.source) == [.bank("b-new")] && held.map(\.id) == ["pending-b-new"])
    precondition(Register.matches(held[0], "aisle") && Register.matches(held[0], "quarry"))
    precondition(Register.matches(held[0], "Jan 3"))
  }

  static func sample() {
    var p = Plan.demo
    let r = check(p, "sample")
    precondition(r.current == 140_000 && r.ending == 141_500 && r.end == horizon)
    precondition(r.low == .init(date: day(6, 21), balance: -51_000, cause: "Card payment"))
    precondition(r.short == r.low && r.coverFirst == nil && r.coverAll == 51_000)
    precondition(r.laterFrom == nil && r.past.isEmpty)
    let daily = p.daily
    precondition(r.closes.map(\.balance) == daily.map(\.balance))
    precondition(r.closes.map(\.date) == daily.map(\.date))
    p.lookAhead = 24
    p.laterSpending = 500_000
    precondition(Register(p).ending == 141_500, "The sample keeps its own dates")
    p.buffer = r.coverAll
    let covered = check(p, "sample what-if")
    precondition(covered.low.balance == 0 && covered.short == nil && covered.coverAll == 0)
    precondition(covered.ahead.contains { $0.state == .simulated && $0.amount == 51_000 })
    p.buffer = 0
    let pay = p.schedules.first { $0.rule.name == "Paycheck" }!
    p.cleared.insert(pay.key(pay.rule.start))
    precondition(check(p, "sample cleared").ahead.contains { $0.state == .cleared })
  }

  static func horizonLeavesTheBudgetAlone() {
    var cards = plan()
    cards.record(cards.newCharge(on: .primary, name: "Shoes", amount: 9_900))
    cards.rules = [
      Rule(name: "Gifts", amount: 5_000, start: day(1, 9), frequency: .weekly, until: cards.limit)
    ]
    var tight = plan(on: day(1, 12))
    tight.checking = 20_000
    tight.minimumChecking = 15_000
    var late = plan(on: day(1, 25))
    late.checkingDate = day(1, 1)
    var custom = plan()
    custom.monthly = false
    custom.end = day(3, 15)
    var feed = plan()
    bank(&feed, [("a", 250_000)], since: day(1, 1))
    feed.receiveTransactions(
      [
        row("1", day(1, 2), "Grocer", -8_000), row("2", day(1, 4), "Cafe", -900, pending: true),
      ], for: .checking)
    for (index, original) in [plan(), cards, tight, late, custom, feed].enumerated() {
      let budget = original.automaticBudget!
      let flows = original.flows
      for months in Plan.lookAheads {
        for spending in [nil, 0, 90_000, 999_999_999] as [Int?] {
          var p = original
          p.lookAhead = months
          p.laterSpending = spending
          precondition(p.automaticBudget == budget, "Budget \(index) changed at \(months) months")
          precondition(p.forecastEnd == original.forecastEnd && same(p.flows, flows))
          check(p, "plan \(index), \(months) months")
        }
      }
    }
    precondition(plan().lookAhead == 3 && plan().ledgerMonths == nil)
  }

  static func laterSpending() {
    var p = plan()
    p.lookAhead = 12
    let budget = p.automaticBudget!
    precondition(budget.spending == 0 && budget.available == 150_000)
    var r = check(p, "later")
    precondition(r.suggested == 150_000 && r.monthly == 150_000 && r.laterFrom == day(2, 1))
    // Spending lowers what's available by the same amount, so the estimate holds steady.
    p.record(p.newCharge(on: .checking, name: "Market", amount: 4_000))
    precondition(Register(p).suggested == 150_000)
    // Whole months add up to the exact cent, whatever their length.
    p.laterSpending = 100_001
    r = check(p, "later exact")
    precondition(r.suggested == 150_000 && r.monthly == 100_001)
    let later = r.ahead.filter { $0.source == .rate }
    precondition(later.count == 12 && later.allSatisfy { $0.state == .estimated })
    precondition(later.dropLast().allSatisfy { $0.amount == -100_001 && !$0.parts.isEmpty })
    precondition(later[0].from == day(2, 1) && later[0].date == day(2, 28))
    // The budget's own days come first, by week, and never overlap the estimate.
    let near = r.ahead.filter { $0.source == .allowance }
    precondition(near.count == 4 && near.allSatisfy { $0.date < day(2, 1) })
    precondition(near[1].from == day(1, 11) && near[1].date == day(1, 17), "Monday to Sunday")
    p.laterSpending = 0
    precondition(!check(p, "later zero").ahead.contains { $0.source == .rate })

    // A normal month decides, so nothing unusual repeats. Skip a bill, add a bonus or
    // a one-off cost, buy something planned, or set up before the first paycheck.
    var unusual = [plan(), plan(), plan(), plan(), plan()]
    unusual[0].skipped = [unusual[0].schedules[1].key(day(1, 20))]
    unusual[1].schedules.append(
      CashSchedule(rule: Rule(name: "Bonus", amount: 200_000, start: day(1, 8))))
    unusual[2].schedules.append(
      CashSchedule(rule: Rule(name: "Tires", amount: -60_000, start: day(1, 8))))
    unusual[3].rules = [Rule(name: "Haircut", amount: 4_000, start: day(1, 4), until: horizon)]
    let key = unusual[3].bookings[0].key
    unusual[3].record(
      unusual[3].newCharge(on: .checking, name: "Haircut", amount: 4_000, match: key))
    precondition(unusual[3].automaticBudget!.spending == 4_000)
    for i in unusual[4].schedules.indices { unusual[4].schedules[i].rule.start = day(2, 3) }
    precondition(unusual[4].automaticBudget!.available == 0)
    for (index, p) in unusual.enumerated() {
      precondition(check(p, "unusual \(index)").suggested == 150_000, "Unusual month \(index)")
    }
    // Biweekly pay lands three times in some months. Count the average.
    var biweekly = plan()
    biweekly.schedules[0].rule = Rule(
      name: "Pay", amount: 140_000, start: day(1, 1), frequency: .biweekly, until: biweekly.limit)
    precondition(biweekly.automaticBudget!.income == 420_000)
    precondition(
      abs(Register(biweekly).suggested - (Frequency.biweekly.perMonth(140_000) - 150_000)) <= 100)
    // A repeating planned purchase has its own rows.
    var repeats = plan()
    repeats.rules = [
      Rule(name: "Gifts", amount: 5_000, start: day(1, 9), frequency: .monthly, until: repeats.limit)
    ]
    precondition(Register(repeats).suggested == 145_000)

    // Tight checking shows up in the forecast. It doesn't change what the plan leaves.
    var tight = plan()
    tight.checking = 170_000
    tight.schedules[1].rule.start = day(1, 12)
    tight.schedules.append(repeating("Gym", -4_500, day(1, 10), tight))
    let limited = tight.automaticBudget!
    precondition(limited.available > 0 && limited.available < limited.remaining)
    let expected = Register(tight).suggested
    precondition(expected == 145_500)
    // One skipped bill or one-time cost must not change every month after it.
    var once = [tight, tight, tight, tight]
    once[0].skipped = [once[0].schedules[2].key(day(1, 10))]
    once[1].schedules.append(
      CashSchedule(rule: Rule(name: "Bonus", amount: 20_000, start: day(1, 8))))
    once[2].schedules.append(
      CashSchedule(rule: Rule(name: "Tires", amount: -3_000, start: day(1, 8))))
    once[3].buffer = 50_000
    precondition(once[0].automaticBudget!.available > limited.available)
    for (index, p) in once.enumerated() {
      precondition(check(p, "tight \(index)").suggested == expected, "Tight month \(index)")
    }
    // So skipping a bill leaves you exactly that much better off, two years out.
    for i in once.indices { once[i].lookAhead = 24 }
    tight.lookAhead = 24
    let gained = tight.automaticBudget!.available - once[0].automaticBudget!.available + 4_500
    precondition(Register(once[0]).ending == Register(tight).ending + gained)

    // Once a period is over, the estimate starts today.
    var over = plan()
    over.monthly = false
    over.end = day(1, 30)
    over.record(over.newCharge(on: .checking, name: "Market", amount: 60_000))
    over.today = day(2, 3)
    let finished = check(over, "period over")
    precondition(finished.laterFrom == day(2, 3) && finished.suggested == 150_000)

    // A card you schedule yourself is paid through its own bill.
    var own = plan()
    own.manualSchedules = [.primary]
    own.record(own.newCharge(on: .primary, name: "Sofa", amount: 190_000))
    precondition(Register(own).suggested == 150_000)
    own.manualSchedules = []
    precondition(Register(own).suggested == 150_000, "Never more than the plan leaves")
    // With nothing left after bills, go by what's been spent, and say so.
    own.schedules.removeFirst()
    let pace = check(own, "no income")
    precondition(pace.suggested == 190_000 && !pace.fromPlan && Register(plan()).fromPlan)
    // A planned purchase the bank refunded was never part of that pace.
    var back = plan(on: day(1, 10))
    back.schedules.removeFirst()
    bank(&back, [("a", 400_000)], since: day(1, 1))
    back.receiveTransactions(
      [row("p", day(1, 8), "Whole Foods", -20_000), row("m", day(1, 9), "Market", -30_000)],
      for: .checking)
    var food = back.newCharge(on: .checking, name: "Groceries", amount: 20_000)
    food.purchaseDate = day(1, 8)
    food.bankEntry = "p"
    food.match = "planned"
    back.charges = [food]
    precondition(back.automaticBudget!.spending == 50_000 && Register(back).suggested == 30_000)
    back.receiveTransactions([row("b", day(1, 10), "Whole Foods", 20_000)], for: .checking)
    precondition(back.automaticBudget!.spending == 30_000 && Register(back).suggested == 30_000)
    own.manualSchedules = [.primary]
    precondition(Register(own).suggested == 0)
    // $500 in a week is $2,174 a month.
    var week = plan()
    week.schedules.removeFirst()
    week.monthly = false
    week.end = day(1, 7)
    week.record(week.newCharge(on: .primary, name: "Food", amount: 50_000))
    precondition(Register(week).suggested == 217_400 && !Register(week).fromPlan)
    // Little in checking and a lot spent never raises it past the plan.
    var broke = plan()
    broke.checking = 10_000
    broke.record(broke.newCharge(on: .primary, name: "Sofa", amount: 200_000))
    precondition(broke.automaticBudget!.remaining < 0 && Register(broke).suggested == 150_000)

    // One estimated card payment. Later spending already leaves checking day by day.
    var card = plan()
    card.record(card.newCharge(on: .primary, name: "Shoes", amount: 6_000))
    card.lookAhead = 12
    precondition(check(card, "card").ahead.filter { $0.source == .cards }.count == 1)
  }

  static func plannedPurchasesContinue() {
    var p = plan()
    p.lookAhead = 6
    let rule = Rule(
      name: "Haircut", amount: 4_000, start: day(1, 10), frequency: .monthly, until: day(5, 10))
    p.rules = [rule]
    let rows = { (p: Plan) in Register(p).ahead.filter { $0.name == "Haircut" } }
    precondition(rows(p).map(\.date) == (1...5).map { day($0, 10) }, "Once per month")
    check(p, "planned")
    // Buying one ahead of time replaces that reserve only.
    let march = Booking(id: rule.id, date: day(3, 10), name: rule.name, amount: rule.amount)
    p.record(p.newCharge(on: .checking, name: "Haircut", amount: 3_500, match: march.key))
    precondition(rows(p).filter { $0.state == .expected }.count == 4)
    precondition(!rows(p).contains { $0.date == day(3, 10) })
  }

  static func byHand() {
    var p = plan(on: day(1, 10))
    p.checkingDate = day(1, 5)
    p.setHousehold(p.members + [Member(id: 1, name: "Riley")])
    p.payments = [
      CardPayment(card: .primary, amount: 20_000, date: day(1, 6), fromChecking: true),
      CardPayment(card: .primary, amount: 7_700, date: day(1, 6), fromChecking: false),
      CardPayment(card: .primary, amount: 8_800, date: day(1, 2), fromChecking: true),
    ]
    p.settlements = [Settlement(date: day(1, 7), member: 1, amount: 5_000)]
    p.cashHistory = [ClearedCash(id: "pay", date: day(1, 7), name: "Bonus", amount: 100_000)]
    var coffee = p.newCharge(on: .checking, name: "Coffee", amount: 1_200)
    coffee.purchaseDate = day(1, 8)
    p.record(coffee)
    p.record(p.newCharge(on: .cash, name: "Tip", amount: 500))
    var r = check(p, "by hand")
    precondition(r.start == day(1, 5) && r.opening == 400_000 && !r.fromBank)
    precondition(r.current == 400_000 - 20_000 + 5_000 + 100_000 - 1_200)
    precondition(r.past.map(\.name) == ["Card 1 payment", "Riley", "Bonus", "Coffee"])
    precondition(r.past.allSatisfy { $0.state == .cleared })
    precondition(r.past[3].source == .charge(coffee.id) && r.past[0].source == .cards)
    precondition(r.balance(on: day(1, 6)) == 380_000 && r.balance(on: day(1, 9)) == r.current)
    precondition(r.balance(on: day(1, 4)) == nil)

    // A refund puts the money back in its own row.
    precondition(p.refund(coffee.id))
    r = check(p, "refund by hand")
    precondition(r.past.last?.amount == 1_200 && r.past.last?.kind == .income)

    // Money in comes before money out on the same day, so no row looks short
    // on a day that ends fine.
    var busy = plan(on: day(1, 10))
    busy.checking = 10_000
    busy.schedules = [
      repeating("Rent", -150_000, day(1, 15), busy), repeating("Pay", 300_000, day(1, 15), busy),
    ]
    busy.skipped = []
    r = check(busy, "same day")
    let names = r.ahead.filter { $0.date == day(1, 15) && !$0.isEveryday }.map(\.name)
    precondition(names == ["Pay", "Rent"] && r.short == nil)

    // A new budget has nothing behind it.
    r = check(Plan.personal(on: day(1, 10)), "empty")
    precondition(r.past.isEmpty && r.ahead.isEmpty && r.ending == 0 && r.low.cause == nil)
  }

  static func linked() {
    var p = plan(on: day(1, 10))
    // Entered by hand before linking. The bank's balance already covers these.
    p.record(p.newCharge(on: .checking, name: "Coffee", amount: 1_200))
    p.cashHistory = [ClearedCash(id: "old", date: day(1, 9), name: "Bonus", amount: 100_000)]
    bank(&p, [("a", 250_000)], since: day(1, 1))
    p.receiveTransactions(
      [
        row("1", day(1, 2), "Payroll", 300_000), row("2", day(1, 3), "Rent", -150_000),
        row("3", day(1, 8), "Grocer", -8_000), row("4", day(1, 8), "Grocer refund", 2_000),
        row("5", day(1, 10), "Cafe", -900, pending: true),
      ], for: .checking)
    var r = check(p, "linked")
    precondition(r.fromBank && r.start == day(1, 1) && r.current == 250_000)
    precondition(r.opening == 250_000 - 300_000 + 150_000 + 8_000 - 2_000)
    let posted = r.past.filter { $0.state == .posted }
    precondition(posted.map(\.name) == ["Payroll", "Rent", "Grocer refund", "Grocer"])
    precondition(posted[1].kind == .bill && posted[3].kind == .spending)
    precondition(r.balance(on: day(1, 3)) == 256_000)
    // Marking something cleared never moves a bank balance. It waits for its entry.
    let waiting = r.past.filter { $0.state == .cleared }
    precondition(waiting.map(\.name) == ["Bonus"] && !waiting[0].counts)
    // A hold isn't posted yet, so it's still ahead.
    let hold = r.ahead.filter { $0.name == "Cafe" }
    precondition(hold.count == 1 && hold[0].amount == -900 && hold[0].state == .expected)
    p.checking = 350_000
    p.receiveTransactions([row("6", day(1, 9), "ACH credit", 100_000)], for: .checking)
    r = check(p, "linked cleared")
    precondition(!r.past.contains { $0.name == "Bonus" }, "The bank entry replaces it")

    // The available balance starts lower. Say so in a row of its own.
    p.feed.accounts[0] = BankAccount(
      id: "a", name: "a", currency: "USD", balance: 350_000, available: 340_000, updated: p.today,
      since: day(1, 1))
    p.useAvailable = true
    r = check(p, "available")
    precondition(r.current == 350_000 && r.ahead.contains { $0.id == "holds" && $0.amount == -10_000 })
    precondition(!r.ahead.contains { $0.name == "Cafe" }, "Its holds already include the cafe")
    // It can also be the higher one, with a deposit on its way. That isn't spending.
    p.feed.accounts[0] = BankAccount(
      id: "a", name: "a", currency: "USD", balance: 350_000, available: 370_000, updated: p.today,
      since: day(1, 1))
    let higher = check(p, "available is higher").ahead.first { $0.id == "holds" }!
    precondition(higher.amount == 20_000 && higher.kind == .income && higher.name != "Bank holds")

    // Cleared before the bank's history starts. The bank's balance covers it already.
    var before = plan(on: day(1, 10))
    before.cashHistory = [
      ClearedCash(id: "old", date: day(1, 5), name: "Electric", amount: -9_000)
    ]
    bank(&before, [("a", 250_000)], since: day(1, 10))
    r = check(before, "cleared before history")
    precondition(r.start == day(1, 10) && r.past.isEmpty)

    // A late bill skipped before then stays in view, so it can come back.
    var early = plan(on: day(1, 22))
    bank(&early, [("a", 250_000)], since: day(1, 21))
    let rent = early.schedules[1].key(day(1, 20))
    precondition(check(early, "late").ahead.contains { $0.id == rent && $0.state == .overdue })
    early.skipped = [rent]
    r = check(early, "late and skipped")
    let skipped = (r.past + r.ahead).first { $0.id == rent }!
    precondition(skipped.state == .skipped && skipped.date == day(1, 21))
    precondition(skipped.note == "Skipped · Due \(day(1, 20).brief)")

    // With two accounts, start where both have history.
    var two = plan(on: day(1, 10))
    bank(&two, [("a", 100_000), ("b", 50_000)], since: day(1, 1))
    two.feed.accounts[1].since = day(1, 6)
    two.receiveTransactions(
      [row("1", day(1, 3), "Grocer", -1_000), row("2", day(1, 7), "Cafe", -500)], for: .checking)
    r = check(two, "two accounts")
    precondition(r.start == day(1, 6) && r.past.map(\.name) == ["Cafe"] && r.opening == 150_500)
    // An account you stop using leaves the balance and the register together.
    precondition(two.mapBank(["b": .checking]))
    r = check(two, "one account")
    precondition(r.current == 50_000 && r.past.isEmpty)
  }

  static func transfersBetweenChecking() {
    var p = plan(on: day(1, 10))
    bank(&p, [("a", 100_000), ("b", 50_000)], since: day(1, 1))
    let grocer = row("1", day(1, 3), "Grocer", -1_000)
    p.receiveTransactions(
      [
        grocer, row("out", day(1, 5), "Transfer to checking", -30_000),
        row("in", day(1, 6), "Deposit", 30_000, "b"),
      ], for: .checking)
    var r = check(p, "transfer")
    precondition(r.past.map(\.name) == ["Grocer"] && r.opening == 151_000)
    // Halfway through, the arrival is in the balance and the departure isn't.
    var half = plan(on: day(1, 10))
    bank(&half, [("a", 100_000), ("b", 50_000)], since: day(1, 1))
    half.receiveTransactions(
      [
        row("out", day(1, 9), "Transfer to checking", -30_000, pending: true),
        row("in", day(1, 9), "Deposit", 30_000, "b"),
      ], for: .checking)
    r = check(half, "half transfer")
    precondition(r.past.map(\.amount) == [30_000])
    precondition(r.ahead.contains { $0.name == "Transfer to checking" && $0.amount == -30_000 })
    precondition(r.balance(on: day(1, 8)) == 120_000)
  }

  static func disconnected() {
    var p = plan(on: day(1, 10))
    let rent = CashSchedule(rule: Rule(name: "Rent", amount: -90_000, start: day(1, 9)))
    p.schedules.append(rent)
    bank(&p, [("a", 250_000)], since: day(1, 1))
    p.receiveTransactions(
      [
        row("1", day(1, 2), "Payroll", 300_000), row("2", day(1, 9), "Rent", -90_000),
        row("3", day(1, 10), "Cafe", -900),
      ], for: .checking)
    // Cleared by hand and also posted by the bank. It's one payment.
    p.clearCash(rent, date: day(1, 9))
    let before = check(p, "before")
    p.unlinkBank()
    precondition(p.currentChecking == 250_000)
    var r = check(p, "disconnected")
    precondition(r.current == before.current && r.fromBank)
    precondition(r.past.map(\.name) == ["Payroll", "Rent", "Cafe"], "Rent shows once")
    precondition(r.balance(on: day(1, 8)) == before.balance(on: day(1, 8)))
    // From here on you keep it up by hand, on top of the same history.
    p.advance(to: day(1, 12))
    p.record(p.newCharge(on: .checking, name: "Coffee", amount: 1_200))
    r = check(p, "disconnected by hand")
    precondition(r.current == 248_800 && r.past.map(\.name).last == "Coffee")
    precondition(r.balance(on: day(1, 10)) == 250_000)
    // Leaving an account out before disconnecting keeps it out.
    var two = plan(on: day(1, 10))
    bank(&two, [("a", 100_000), ("b", 50_000)], since: day(1, 1))
    two.receiveTransactions(
      [
        row("1", day(1, 2), "Grocer", -20_000), row("2", day(1, 8), "Gas", -30_000),
        row("3", day(1, 3), "Books", -5_000, "b"), row("4", day(1, 9), "Tea", -1_000, "b"),
      ], for: .checking)
    precondition(two.mapBank(["b": .checking]))
    let one = check(two, "one account left")
    two.unlinkBank()
    r = check(two, "one account disconnected")
    precondition(two.feed.lastChecking == ["b"] && r.past == one.past && r.opening == one.opening)

    // A purchase the bank hadn't reported leaves on the day you disconnect, even when
    // it's older than everything the bank has, or than a second account's history.
    for accounts in [1, 2] {
      var shoes = plan(on: day(1, 3))
      bank(
        &shoes, Array([("a", 250_000), ("b", 50_000)].prefix(accounts)), since: day(12, 25))
      var purchase = shoes.newCharge(on: .checking, name: "Shoes", amount: 10_000)
      purchase.purchaseDate = day(12, 30)
      shoes.record(purchase)
      shoes.receiveTransactions([row("g", day(1, 1), "Gas", -4_000)], for: .checking)
      if accounts == 2 {
        shoes.receiveTransactions([row("t", day(1, 2), "Tea", -400, "b")], for: .checking)
      }
      shoes.unlinkBank()
      r = check(shoes, "older than the bank, \(accounts)")
      precondition(r.past.last?.name == "Shoes" && r.past.last?.date == day(1, 3))
    }

    // Paid by hand, posted by the bank, then disconnected the same day. Each shows
    // once, and a payment to or from someone keeps their name.
    var paid = plan(on: day(1, 10))
    paid.setHousehold(paid.members + [Member(id: 1, name: "Riley"), Member(id: 2, name: "Sam")])
    paid.payments = [
      CardPayment(card: .primary, amount: 50_000, date: day(1, 10), fromChecking: true)
    ]
    paid.settlements = [
      Settlement(date: day(1, 10), member: 1, amount: -7_000),
      Settlement(date: day(1, 10), member: 2, amount: 3_300),
    ]
    let byHand = check(paid, "paid by hand")
    precondition(byHand.past.map(\.name) == ["Sam", "Card 1 payment", "Riley"])
    bank(&paid, [("a", 100_000)], since: day(1, 1))
    paid.receiveTransactions(
      [
        row("1", day(1, 9), "Card epay", -50_000), row("2", day(1, 10), "Venmo", -7_000),
        row("3", day(1, 10), "Zelle", 3_300),
      ], for: .checking)
    let posted = check(paid, "paid and posted")
    precondition(posted.past.map(\.name) == ["Card epay", "Sam", "Riley"])
    paid.unlinkBank()
    r = check(paid, "paid and disconnected")
    precondition(r.past.map(\.name) == ["Card epay", "Sam", "Riley"])
    precondition(r.current == 100_000 && r.balance(on: day(1, 9)) == posted.balance(on: day(1, 9)))

    // Linking again puts the bank back in charge.
    bank(&p, [("a", 245_000)], since: day(1, 1))
    r = check(p, "linked again")
    precondition(r.current == 245_000 && !r.past.contains { $0.name == "Coffee" })
  }

  // One purchase is one row, before and after the bank reports it, linked or not.
  static func purchasesTheBankReports() {
    var p = plan(on: day(1, 10))
    bank(&p, [("a", 250_000)], since: day(1, 1))
    let coffee = p.newCharge(on: .checking, name: "Coffee", amount: 1_200)
    p.record(coffee)
    func rows(_ r: Register) -> [LedgerEntry] {
      (r.past + r.ahead).filter { $0.source == .charge(coffee.id) }
    }
    let waiting = check(p, "waiting")
    precondition(rows(waiting).map(\.state) == [.expected] && waiting.current == 250_000)
    precondition(rows(waiting)[0].amount == -1_200 && rows(waiting)[0].name == "Coffee")
    p.receiveTransactions([row("t", day(1, 10), "SQ *BLUE", -1_200, pending: true)], for: .checking)
    let pending = check(p, "pending")
    precondition(rows(pending).map(\.note) == ["Pending at your bank"])
    precondition(pending.ending == waiting.ending)
    p.checking = 248_800
    p.receiveTransactions([row("t", day(1, 10), "SQ *BLUE", -1_200)], for: .checking)
    let posted = check(p, "posted")
    precondition(rows(posted).map(\.state) == [.posted] && rows(posted)[0].name == "Coffee")
    precondition(!posted.past.contains { $0.name == "SQ *BLUE" })
    precondition(posted.ending == waiting.ending)

    // Disconnecting keeps the single row. A later edit moves the balance once.
    p.unlinkBank()
    var by = check(p, "purchase disconnected")
    precondition(rows(by).count == 1 && by.current == 248_800)
    precondition(by.opening == 250_000 && by.start == day(1, 10))
    var edited = p.charges[0]
    edited.post(1_500)
    p.record(edited)
    by = check(p, "purchase edited")
    precondition(rows(by).map(\.amount) == [-1_500] && by.current == 248_500)
    precondition(by.opening == 250_000 && by.start == day(1, 10))

    // One the bank hadn't reported yet also stays a single row.
    var q = plan(on: day(1, 10))
    bank(&q, [("a", 250_000)], since: day(1, 1))
    q.record(q.newCharge(on: .checking, name: "Shoes", amount: 10_000))
    q.unlinkBank()
    by = check(q, "unreported")
    precondition(by.current == 240_000)
    precondition((by.past + by.ahead).filter { $0.name == "Shoes" }.count == 1)

    // So does one with only a hold. The bank is gone, so the hold can't linger as pending.
    var held = plan(on: day(1, 10))
    bank(&held, [("a", 250_000)], since: day(1, 1))
    held.record(held.newCharge(on: .checking, name: "Coffee", amount: 1_200))
    held.receiveTransactions(
      [row("h", day(1, 10), "SQ *BLUE", -1_200, pending: true)], for: .checking)
    held.unlinkBank()
    for days in [0, 5] {
      held.advance(to: day(1, 10).plus(days))
      by = check(held, "held, \(days) days on")
      precondition(by.current == 248_800)
      precondition((by.past + by.ahead).filter { $0.name == "Coffee" }.count == 1)
      precondition(!by.ahead.contains { $0.note == "Pending at your bank" })
    }

    // An earlier one leaves on the day you disconnect. Older balances and everything the
    // bank posted stay as they were.
    var early = plan(on: day(1, 10))
    bank(&early, [("a", 250_000)], since: day(1, 1))
    for (name, cents, date) in [("Shoes", 10_000, day(1, 7)), ("Coffee", 1_200, day(1, 9))] {
      var purchase = early.newCharge(on: .checking, name: name, amount: cents)
      purchase.purchaseDate = date
      early.record(purchase)
    }
    early.receiveTransactions(
      [
        row("1", day(1, 2), "Payroll", 300_000), row("2", day(1, 8), "Gas", -4_000),
        row("3", day(1, 9), "Coffee", -1_200),
      ], for: .checking)
    let linked = check(early, "before an early start")
    early.unlinkBank()
    precondition(early.checkingDate == day(1, 10))
    by = check(early, "early purchase")
    precondition(by.current == 240_000)
    precondition(by.past.map(\.name) == ["Payroll", "Gas", "Coffee", "Shoes"], "Each row once")
    for date in [day(1, 6), day(1, 8), day(1, 9)] {
      precondition(by.balance(on: date) == linked.balance(on: date))
    }
    // A date you choose yourself is a fresh start. Later bank entries aren't in it.
    early.charges.removeAll { $0.name == "Shoes" }
    early.setChecking(100_000, on: day(1, 7))
    by = check(early, "your own start")
    precondition(by.balance(on: day(1, 7)) == 100_000 && !by.past.contains { $0.name == "Gas" })

    // A purchase dated ahead leaves checking on its own day.
    var later = plan(on: day(1, 10))
    var chair = later.newCharge(on: .checking, name: "Chair", amount: 50_000)
    chair.purchaseDate = day(2, 20)
    later.record(chair)
    by = check(later, "dated ahead")
    precondition(by.current == 400_000 && by.past.isEmpty)
    precondition(by.ahead.filter { $0.name == "Chair" }.map(\.date) == [day(2, 20)])
  }

  static func clearSkipAndRestore() {
    var p = plan(on: day(1, 4))
    p.lookAhead = 3
    let rent = p.schedules[1]
    let key = rent.key(day(1, 20))
    let ending = Register(p).ending
    p.clearCash(rent, date: day(1, 20))
    var r = check(p, "cleared early")
    precondition(r.current == 250_000 && r.ending == ending, "Clearing moves it, once")
    precondition(r.past.map(\.name) == ["Rent"] && r.past[0].source == .cleared(key))
    precondition(!r.ahead.contains { $0.id == key })
    p.undoCash(key)
    r = check(p, "undo")
    precondition(r.current == 400_000 && r.past.isEmpty && r.ahead.contains { $0.id == key })

    // Skip one inside the budget window and one far beyond it. Both can come back.
    let far = rent.key(day(3, 20))
    p.skipped = [key, far]
    r = check(p, "skipped")
    let skipped = r.ahead.filter { $0.state == .skipped }
    precondition(skipped.map(\.id) == [key, far] && skipped.allSatisfy { !$0.counts })
    p.skipped.remove(far)
    precondition(check(p, "restored").ahead.first { $0.id == far }?.state == .expected)
    // Paying a far-off bill today takes it out of the later months too.
    p.clearCash(rent, date: day(3, 20))
    r = check(p, "paid ahead")
    precondition(r.current == 250_000 && !r.ahead.contains { $0.id == far })

    // A late bill is set aside today. Late income is only listed.
    var late = plan(on: day(1, 4))
    late.advance(to: day(1, 22))
    r = check(late, "late")
    let overdue = r.ahead.filter { $0.state == .overdue }
    precondition(overdue.map(\.name) == ["Rent", "Pay"] && overdue.map(\.counts) == [true, false])
    precondition(overdue.allSatisfy { $0.date == day(1, 22) })
    precondition(overdue[0].source == .schedule(late.schedules[1].id, day(1, 20)))
  }

  // Clearing one payment must find its own bank entry, and never the one before it.
  static func clearedEarlyOrLate() {
    let cycles: [(Frequency, [Date], next: Date, today: Date)] = [
      (.weekly, [day(1, 1), day(1, 8), day(1, 15)], day(1, 22), day(1, 21)),
      (.biweekly, [day(1, 1), day(1, 15)], day(1, 29), day(1, 28)),
      (.monthly, [day(1, 29)], day(2, 28), day(2, 12)),
    ]
    for (frequency, posted, next, today) in cycles {
      for amount in [200_000, -50_000] {
        let label = "\(frequency.rawValue) \(amount)"
        var p = Plan.personal(on: today)
        p.lookAhead = 1
        p.checking = 0
        p.schedules = [
          repeating("Other", 300_000, day(3, 3), p),
          CashSchedule(
            rule: Rule(
              name: "Childcare", amount: amount, start: posted[0], frequency: frequency,
              until: day(6, 1))),
        ]
        bank(&p, [("a", 900_000)], since: day(1, 1))
        for (i, date) in posted.enumerated() {
          p.receiveTransactions([row("\(i)", date, "Childcare", amount)], for: .checking)
        }
        let before = p.automaticBudget!
        let start = check(p, label)
        precondition(p.overdueCash.isEmpty && before.spending == 0, label)
        p.clearCash(p.schedules[1], date: next)
        let after = p.automaticBudget!
        precondition(after.income == before.income && after.bills == before.bills, label)
        precondition(after.spending == 0 && p.overdueCash.isEmpty, label)
        var r = check(p, "\(label) cleared early")
        // It stays in view to take back, and it's no longer ahead.
        let waiting = r.past.filter { $0.state == .cleared }
        precondition(waiting.map(\.source) == [.cleared(p.schedules[1].key(next))], label)
        precondition(!r.ahead.contains { $0.id == p.schedules[1].key(next) }, label)
        if next <= p.end && amount < 0 { precondition(r.ending >= start.ending, label) }
        // Then its own entry takes its place.
        p.advance(to: next)
        p.receiveTransactions([row("own", next, "Childcare", amount)], for: .checking)
        r = check(p, "\(label) arrived")
        precondition(!r.past.contains { $0.state == .cleared } && p.overdueCash.isEmpty, label)
        precondition(p.automaticBudget!.spending == 0, label)
      }
    }
    sameAmounts()
    heldBill()
    paybacksAndHolds()
    connectedAgain()
    // Paid and cleared well after it was due. It's one bill, not a bill and spending.
    for (frequency, late) in [(Frequency.weekly, 4), (.biweekly, 9), (.monthly, 14)] {
      var p = Plan.personal(on: day(1, 4).plus(late))
      p.schedules = [repeating("Lessons", -9_000, day(1, 4), p, frequency)]
      bank(&p, [("a", 900_000)], since: day(1, 1))
      p.receiveTransactions([row("own", p.today, "Check 101", -9_000)], for: .checking)
      let expected = p.schedules[0].dates(through: p.end).count * 9_000
      p.clearCash(p.schedules[0], date: day(1, 4))
      let budget = p.automaticBudget!
      let label = "\(frequency.rawValue), \(late) days late"
      precondition(budget.bills == expected && budget.spending == 0, label)
      precondition(p.overdueCash.isEmpty, label)
      precondition(check(p, label).past.map(\.id) == ["bank-own"], label)
    }
  }

  // A bill you cleared while the bank still holds it is one bill, not a bill and spending.
  static func heldBill() {
    var p = Plan.personal(on: day(1, 10))
    p.schedules = [
      repeating("Paycheck", 400_000, day(1, 1), p), repeating("Rent", -150_000, day(1, 10), p),
    ]
    bank(&p, [("a", 400_000)], since: day(1, 1))
    p.receiveTransactions(
      [
        row("pay", day(1, 1), "Paycheck", 400_000),
        row("hold", day(1, 10), "Rent", -150_000, pending: true),
      ], for: .checking)
    let before = p.automaticBudget!
    precondition(before.bills == 150_000 && before.spending == 0)
    let ahead = check(p, "held").ahead.map(\.amount)
    p.clearCash(p.schedules[1], date: day(1, 10))
    let after = p.automaticBudget!
    precondition(after.bills == 150_000 && after.spending == 0)
    precondition(after.remaining == before.remaining && after.lowestBalance == before.lowestBalance)
    precondition(check(p, "held and cleared").ahead.map(\.amount) == ahead)
  }

  // A payback keeps its own bank entry, and shows while the bank still holds it.
  static func paybacksAndHolds() {
    var p = Plan.personal(on: day(1, 10))
    p.setHousehold(p.members + [Member(id: 1, name: "Riley")])
    p.schedules = [repeating("Venmo", -20_000, day(1, 10), p)]
    bank(&p, [("a", 200_000)], since: day(1, 1))
    let paid = row("riley", day(1, 10), "Venmo", -20_000)
    p.receiveTransactions(
      [row("hold", day(1, 10), "Venmo", -20_000, pending: true), paid], for: .checking)
    var payback = Settlement(date: day(1, 10), member: 1, amount: -20_000, method: .checking)
    payback.bankEntry = "riley"
    p.settlements = [payback]
    p.setActive(p.schedules[0].id, false)
    p.advance(to: day(1, 12))
    p.receiveBank(
      BankBatch(accounts: p.feed.accounts, transactions: [paid]),
      window: DateInterval(start: day(1, 1), end: day(1, 12)), now: day(1, 12))
    precondition(p.settlements[0].bankEntry == "riley" && p.feed.checkingMatches["riley"] == nil)

    p = Plan.personal(on: day(1, 10))
    p.setHousehold(p.members + [Member(id: 1, name: "Riley")])
    bank(&p, [("a", 100_000)], since: day(1, 1))
    p.receiveTransactions(
      [row("in", day(1, 10), "Venmo Riley", 5_000, pending: true)], for: .checking)
    let received = Settlement(date: day(1, 10), member: 1, amount: 5_000, method: .checking)
    p.settle(received)
    precondition(p.settlements[0].bankEntry == "in")
    let shown = check(p, "payment on its way").past.filter { $0.source == .payback(received.id) }
    precondition(shown.count == 1 && !shown[0].counts)
  }

  // The same account under a new number lists its history again.
  static func connectedAgain() {
    var p = Plan.personal(on: day(1, 10))
    bank(&p, [("a", 100_000)], since: day(1, 1))
    p.receiveTransactions(
      [
        row("old", day(1, 5), "Market", -8_000), row("older", day(1, 4), "Bakery", -1_000),
        row("hold", day(1, 9), "Gas", -4_000, pending: true),
      ], for: .checking)
    precondition(p.automaticBudget!.spending == 13_000)
    p.unlinkBank()
    bank(&p, [("b", 96_000)], since: day(1, 1))
    p.receiveTransactions(
      [row("new", day(1, 5), "MARKET", -8_000, "b"), row("gas", day(1, 10), "Gas", -4_000, "b")],
      for: .checking)
    // What only the first account listed is still money you spent.
    precondition(p.automaticBudget!.spending == 13_000)
    precondition(check(p, "connected again").ahead.allSatisfy { $0.amount != -4_000 })
  }

  // Payments for the same amount only take an entry that can be theirs.
  static func sameAmounts() {
    func two(_ today: Date, clear: [String], _ rows: [BankTransaction]) -> Plan {
      var p = Plan.personal(on: today)
      p.schedules = [
        repeating("Pay", 300_000, day(1, 28), p), repeating("Internet", -5_000, day(1, 5), p),
        repeating("Phone", -5_000, day(1, 10), p),
      ]
      bank(&p, [("a", 300_000)], since: day(1, 1))
      p.receiveTransactions(rows, for: .checking)
      for item in p.schedules where clear.contains(item.rule.name) {
        p.clearCash(item, date: item.rule.start)
      }
      return p
    }
    func waiting(_ p: Plan, _ label: String) -> [String] {
      check(p, label).past.filter { $0.state == .cleared }.map(\.name)
    }
    // The phone bill was cleared by hand. The internet bill's entry isn't proof of it.
    var p = two(day(1, 12), clear: ["Phone"], [row("i", day(1, 5), "Internet", -5_000)])
    precondition(waiting(p, "one cleared") == ["Phone"] && p.overdueCash.isEmpty)
    p = two(day(1, 8), clear: ["Phone"], [row("i", day(1, 5), "Internet", -5_000)])
    precondition(waiting(p, "one cleared early") == ["Phone"] && p.overdueCash.isEmpty)
    p = two(day(1, 12), clear: ["Internet", "Phone"], [row("p", day(1, 10), "Phone", -5_000)])
    precondition(waiting(p, "both cleared") == ["Internet"])
    // A name that says nothing can still be the one you cleared.
    p = two(
      day(1, 12), clear: ["Phone"],
      [row("i", day(1, 5), "Internet", -5_000), row("p", day(1, 11), "ACH 8841", -5_000)])
    precondition(waiting(p, "unclear name").isEmpty && p.overdueCash.isEmpty)
    precondition(p.automaticBudget!.spending == 0)

    // The bank's entry for a card payment you recorded isn't a gym payment.
    p = Plan.personal(on: day(1, 12))
    p.schedules = [repeating("Gym", -5_000, day(1, 1), p)]
    bank(&p, [("a", 300_000)], since: day(1, 1))
    p.payments = [
      CardPayment(card: .primary, amount: 5_000, date: day(1, 10), fromChecking: true)
    ]
    p.receiveTransactions([row("c", day(1, 10), "ACH DEBIT CARD", -5_000)], for: .checking)
    p.clearCash(p.schedules[0], date: day(1, 1))
    precondition(waiting(p, "card payment") == ["Gym"] && p.automaticBudget!.spending == 0)

    // Two late weeks and one entry. The closer week takes it, with the bank's amount.
    p = Plan.personal(on: day(1, 10))
    p.schedules = [repeating("Gym", -5_000, day(12, 29), p, .weekly)]
    bank(&p, [("a", 300_000)], since: day(12, 20))
    let weeks = p.schedules[0].dates(through: p.end).filter { $0 >= p.periodStart }.count
    p.receiveTransactions([row("g", day(1, 9), "Gym", -6_000)], for: .checking)
    p.clearCash(p.schedules[0], date: day(12, 29))
    p.clearCash(p.schedules[0], date: day(1, 5))
    precondition(p.automaticBudget!.bills == weeks * 5_000 + 1_000)
  }

  // The ledger and the budget agree about every day of the period.
  static func closesMatchTheBudget() {
    var cards = plan()
    cards.setHousehold(cards.members + [Member(id: 1, name: "Riley")])
    cards.record(cards.newCharge(on: .primary, name: "Shoes", amount: 9_900))
    cards.record(cards.newCharge(on: .checking, name: "Market", amount: 4_200))
    cards.rules = [
      Rule(name: "Gifts", amount: 5_000, start: day(1, 9), frequency: .weekly, until: cards.limit)
    ]
    var late = plan()
    late.advance(to: day(1, 22))
    var tight = plan()
    tight.checking = 20_000
    tight.minimumChecking = 15_000
    tight.buffer = 30_000
    var feed = plan(on: day(1, 10))
    bank(&feed, [("a", 250_000)], since: day(1, 1))
    feed.receiveTransactions(
      [
        row("1", day(1, 2), "Grocer", -8_000), row("2", day(1, 10), "Cafe", -900, pending: true),
      ], for: .checking)
    var custom = plan()
    custom.monthly = false
    custom.end = day(3, 15)
    for (index, p) in [plan(), cards, late, tight, feed, custom].enumerated() {
      let r = check(p, "agrees \(index)")
      precondition(same(r.flows, p.flows) && r.budget == p.automaticBudget, "Budget \(index)")
      let days = p.daily.filter { $0.date <= p.end }
      precondition(!days.isEmpty, "Budget \(index)")
      for flow in days {
        precondition(r.balance(on: flow.date) == flow.balance, "Budget \(index), \(flow.date.brief)")
      }
    }
  }

  // Redrawing reuses the last register, and any change to the plan replaces it.
  static func remembersTheLastAnswer() {
    MainActor.assumeIsolated {
      let cache = RegisterCache()
      var p = plan(on: day(1, 10))
      bank(&p, [("a", 250_000)], since: day(1, 1))
      p.receiveTransactions([row("1", day(1, 2), "Grocer", -8_000)], for: .checking)
      @MainActor func matches(_ label: String) {
        let kept = cache.register(for: p)
        let fresh = Register(p)
        precondition(kept.past == fresh.past && kept.ahead == fresh.ahead, label)
        precondition(kept.today == fresh.today && kept.budget == fresh.budget, label)
        precondition(kept.current == fresh.current && kept.keep == fresh.keep, label)
      }
      matches("first")
      matches("again")
      p.buffer = 5_000
      matches("what-if")
      p.lookAhead = 12
      matches("look ahead")
      p.receiveTransactions([row("2", day(1, 9), "Grocer", -900)], for: .checking)
      matches("new entry")
      p.feed.records["2"]?.status = .ignored
      matches("same number of entries")
      p.checking += 1
      matches("new balance")
      p.advance(to: day(1, 11))
      matches("next day")
      p.schedules[0].rule.name = "Salary"
      matches("new name")
    }
  }

  // Whatever happens, in any order, the register adds up and stays in date order.
  static func anyOrderAddsUp() {
    struct Dice: RandomNumberGenerator {
      var state: UInt64
      mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
      }
    }
    let names = ["Pay", "Rent", "Gym", "Cafe", "Transfer to checking"]
    for seed in 1...60 {
      var dice = Dice(state: UInt64(seed))
      func roll(_ range: ClosedRange<Int>) -> Int { Int.random(in: range, using: &dice) }
      var p = plan(on: day(1, roll(3...28)))
      p.lookAhead = 1
      p.setHousehold(p.members + [Member(id: 1, name: "Riley")])
      p.schedules = names.prefix(3).enumerated().map { i, name in
        repeating(
          name, i == 0 ? 90_000 : -20_000 * i, day(1, roll(1...28)), p,
          Frequency.allCases[roll(0...4)])
      }
      // The order of equal rows follows the ID, so keep those the same on every run.
      for i in p.schedules.indices {
        p.schedules[i].rule.id = UUID(uuidString: "00000000-0000-0000-0000-00000000000\(i)")!
      }
      for step in 0..<14 {
        let date = p.today.plus(-roll(0...9))
        switch roll(0...10) {
        case 0:
          bank(
            &p, Array([("a", 200_000), ("b", 70_000)].prefix(roll(1...2))),
            since: p.today.plus(-roll(0...20)))
        case 1: if p.feed.linked { p.unlinkBank() }
        case 2: p.advance(to: p.today.plus(roll(1...6)))
        case 3, 4:
          guard p.feed.checkingLinked else { break }
          let amount = [90_000, -20_000, -40_000, -1_500, 7_000, -7_000][roll(0...5)]
          let account = p.feed.checkingIDs.sorted()[roll(0...p.feed.checkingIDs.count - 1)]
          p.receiveTransactions(
            [
              row(
                "\(seed)-\(step)", date, names[roll(0...4)], amount, account,
                pending: roll(0...4) == 0)
            ], for: .checking)
        case 5, 6:
          let schedule = p.schedules[roll(0...2)]
          let dates = schedule.dates(through: p.today.plus(20))
          guard let due = dates.isEmpty ? nil : dates[roll(0...dates.count - 1)] else { break }
          if roll(0...2) == 0 { p.skipped.insert(schedule.key(due)) } else {
            p.clearCash(schedule, date: due)
          }
        case 7, 8:
          var purchase = p.newCharge(
            on: roll(0...2) == 0 ? .primary : .checking, name: names[3], amount: 1_500)
          purchase.purchaseDate = date
          p.record(purchase)
        case 9:
          p.payments.append(
            CardPayment(
              card: .primary, amount: 7_000, date: date, fromChecking: !p.feed.checkingLinked))
        default:
          p.settlements.append(
            Settlement(
              date: date, toChecking: !p.feed.checkingLinked, member: 1,
              amount: roll(0...1) == 0 ? 7_000 : -7_000))
        }
        let r = check(p, "seed \(seed), step \(step)")
        precondition(same(r.flows, p.flows), "seed \(seed), step \(step)")
      }
    }
  }

  static func shortfalls() {
    var p = plan(on: day(1, 4))
    p.checking = 100_000
    p.laterSpending = 200_000
    p.lookAhead = 6
    p.schedules = [
      repeating("Pay", 200_000, day(1, 15), p), repeating("Rent", -150_000, day(1, 12), p),
      repeating("Water", -4_000, day(1, 12), p),
    ]
    let r = check(p, "short")
    precondition(r.short!.date == day(1, 12) && r.short!.cause == "Rent and 1 more")
    precondition(r.low.date > r.short!.date && r.low.balance < r.short!.balance)
    let first = r.coverFirst!
    precondition(first.month == day(1, 1) && first.amount < r.coverAll)
    p.buffer = first.amount
    let january = check(p, "covered January")
    precondition(january.closes.filter { $0.date >= r.today && $0.date < day(2, 1) }
      .map(\.balance).min() == 0)
    p.buffer = r.coverAll
    precondition(check(p, "covered").low.balance == 0)
    // Covering keeps the amount you always want in checking.
    p.buffer = 0
    p.minimumChecking = 25_000
    let kept = Register(p)
    precondition(kept.keep == 25_000)
    p.buffer = kept.coverAll
    precondition(Register(p).low.balance == 25_000 && Register(p).dip == nil)
  }

  static func months() {
    var p = plan(on: day(1, 4))
    p.laterSpending = 100_000
    let r = check(p, "months")
    precondition(r.summaries.map(\.id) == (1...4).map { day($0, 1) })
    let february = r.summaries[1]
    precondition(february.income == 300_000 && february.spent == 250_000 && february.net == 50_000)
    precondition(february.whole && february.estimated && !r.summaries[0].whole)
    precondition(!r.summaries[0].estimated && !r.summaries[3].whole)
    let sections = r.months()
    precondition(sections.map(\.id) == r.summaries.map(\.id))
    precondition(zip(sections, r.summaries).allSatisfy { $0.closing.balance == $1.end })
    precondition(sections[0].rows.prefix(2).map(\.id) == ["opening", "today"])
    precondition(r.row(for: day(2, 15), in: sections) == p.schedules[0].key(day(2, 15)))
    precondition(r.row(for: day(1, 4), in: sections) != nil)
  }

  // The bank settles a bill, pay or a card payment by its amount alone. The entry already has
  // a job then, so nothing else may claim it until someone says it was something else.
  static func whatAnEntryPaid() {
    var p = plan(on: day(1, 20))
    let card = p.saveCard(name: "Second")!
    let gym = repeating("Gym", -12_000, day(1, 15), p)
    let club = repeating("Club", -11_000, day(1, 18), p)
    let pay = repeating("Pay", 90_000, day(1, 16), p)
    p.schedules = [gym, club, pay]
    p.payments = [CardPayment(card: card, amount: 45_000, date: day(1, 17))]
    bank(&p, [("a", 250_000)], since: day(1, 1))
    p.receiveTransactions(
      [
        row("gym", day(1, 16), "NORTHSIDE LLC", -12_000), row("pay", day(1, 16), "FERNWAY", 90_000),
        row("card", day(1, 18), "EPAY 88", -45_000), row("shop", day(1, 18), "CORNER SHOP", -3_000),
        row("hold", day(1, 20), "CORNER CAFE", -700, pending: true),
      ], for: .checking)
    func use(_ id: String) -> Plan.EntryUse { p.use(of: p.feed.records[id]!.transaction) }
    let paidGym = CheckingMatch(scheduleID: gym.id, date: day(1, 15))
    precondition(use("gym") == .payment(paidGym, chosen: false))
    precondition(
      use("pay") == .payment(CheckingMatch(scheduleID: pay.id, date: day(1, 16)), chosen: false))
    precondition(use("card") == .card(card) && use("shop") == .free && use("hold") == .free)
    precondition(p.splittable(5).map(\.id) == ["shop"], "Only what nothing else explains")

    // Search finds the row by the bill's name, and it's listed as a bill.
    var rows = check(p, "matched by the bank").past
    let found = rows.filter { Register.matches($0, "gym") }
    precondition(found.map(\.id) == ["bank-gym"] && found[0].kind == .bill)
    precondition(found[0].name == "Northside LLC" && found[0].source == .bank("gym"))
    precondition(rows.first { $0.id == "bank-shop" }!.kind == .spending)

    // It was the other bill. The gym is still to pay, and undoing gives the first answer again.
    let entry = p.feed.records["gym"]!.transaction
    let other = p.bankOccurrences(for: entry).first { $0.id == club.id }!
    let spending = p.automaticBudget!.spending
    precondition(p.matchChecking("gym", occurrence: other))
    precondition(use("gym") == .payment(CheckingMatch(scheduleID: club.id, date: day(1, 18)), chosen: true))
    precondition(p.overdueCash.map(\.name) == ["Gym"] && p.automaticBudget!.spending == spending)
    precondition(p.matchChecking("gym", occurrence: nil))
    precondition(use("gym") == .payment(paidGym, chosen: false))

    // It was shopping. It counts once, as spending, and the gym is still to pay.
    let bought = p.purchase(for: entry)
    p.record(bought)
    precondition(p.charges.count == 1 && p.charges[0].bankEntry == "gym" && use("gym") == .other)
    precondition(p.overdueCash.map(\.name) == ["Gym", "Club"])
    precondition(p.automaticBudget!.spending == spending + 12_000)
    rows = check(p, "bought instead").past
    precondition(rows.filter { $0.amount == -12_000 }.map(\.source) == [.charge(bought.id)])
  }

  static func searching() {
    var p = plan(on: day(1, 10))
    p.checkingDate = day(1, 1)
    for i in 0..<6 {
      p.cashHistory.append(
        ClearedCash(id: "\(i)", date: day(1, 2 + i), name: "Café \(i)", amount: -1_250 - i))
    }
    let r = check(p, "search")
    func names(_ filter: Register.Filter = .all, _ text: String = "") -> [String] {
      r.months(filter, search: text).flatMap(\.entries).map(\.name)
    }
    precondition(r.hiddenPast == 3 && r.months()[0].entries.first?.name == "Café 3")
    precondition(r.months(earlier: true)[0].rows.prefix(2).map(\.id) == ["opening", "cleared-0"])
    precondition(names(.all, "cafe").count == 6, "Search looks at all of the past")
    precondition(names(.all, "$12.53") == ["Café 3"] && names(.all, "nothing").isEmpty)
    precondition(Set(names(.all, "1,500")) == ["Rent", "Everyday spending"])
    precondition(names(.all, "1500") == names(.all, "$1,500.00"))
    precondition(Set(names(.income)) == ["Pay"] && Set(names(.spending)) == ["Everyday spending"])
    precondition(names(.bills).contains("Rent") && !names(.bills).contains("Pay"))
  }

  static func saving() throws {
    var book = BudgetBook.personal(on: day(1, 4))
    book.plan.lookAhead = 12
    book.plan.laterSpending = 123_456
    let backup = try BudgetBackup(book: book)
    let restored = try BudgetBackup.open(backup.file, code: backup.code).plan
    precondition(restored.lookAhead == 12 && restored.laterSpending == 123_456)
    func rejects(_ change: (inout Plan) -> Void) {
      var bad = book
      change(&bad.plan)
      precondition((try? BudgetBackup(book: bad)) == nil)
    }
    rejects { $0.ledgerMonths = 0 }
    rejects { $0.ledgerMonths = .max }
    rejects { $0.laterSpending = -1 }
    rejects { $0.laterSpending = .max }
    // Which accounts were in checking survives a backup.
    var two = plan()
    bank(&two, [("a", 100_000), ("b", 50_000)], since: day(1, 1))
    precondition(two.mapBank(["b": .checking]))
    book.plan = two
    let copy = try BudgetBackup(book: book)
    let kept = try BudgetBackup.open(copy.file, code: copy.code).plan
    precondition(kept.feed.lastChecking == ["b"])
    // Saved by 0.5.0, before either value existed.
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .appendingPathComponent("Fixtures/budget-0.5.0.plist")
    let old = try PropertyListDecoder().decode(BudgetBook.self, from: Data(contentsOf: url)).plan
    precondition(old.ledgerMonths == nil && old.laterSpending == nil && old.lookAhead == 3)
    precondition(old.feed.lastChecking == nil)
    check(old, "0.5.0 budget")
  }

  // Two years ahead with a full household and three years of bank history.
  // The limit is generous because this runs unoptimized on shared machines.
  static func staysQuick() {
    var p = plan(on: day(1, 4))
    for i in 0..<20 {
      p.schedules.append(
        repeating("Bill \(i)", -1_000 - i, day(1, 5 + i), p, i % 4 == 0 ? .weekly : .monthly))
    }
    bank(&p, [("a", 900_000), ("b", 90_000)], since: day(1, 1).plus(-1_000))
    for i in 0..<2_000 {
      let entry = row(
        "t\(i)", day(1, 4).plus(-i / 2), "Shop \(i % 90)", i % 9 == 0 ? 5_000 : -700 - i,
        i % 5 == 0 ? "b" : "a")
      p.feed.records[entry.id] = BankRecord(
        transaction: entry, destination: .checking, status: .checking)
    }
    p.lookAhead = 24
    let begin = ContinuousClock.now
    let r = check(p, "two years")
    let elapsed = ContinuousClock.now - begin
    precondition(r.end == day(1, 4).plus(730) || r.end == day(1, 4).plus(731))
    print("Two years ahead: \(r.past.count) past and \(r.ahead.count) future rows in \(elapsed)")
    precondition(elapsed < .seconds(8), "The two-year view took \(elapsed)")
  }
}
