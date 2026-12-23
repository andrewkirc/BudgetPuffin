// SPDX-License-Identifier: MPL-2.0
import CryptoKit
import Foundation

@main struct RegisterChecks {
  static func main() throws {
    sample()
    horizonLeavesTheBudgetAlone()
    laterSpending()
    plannedPurchasesContinue()
    byHand()
    linked()
    transfersBetweenChecking()
    disconnected()
    purchasesTheBankReports()
    clearSkipAndRestore()
    shortfalls()
    months()
    searching()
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
    let total = r.ahead.filter(\.counts).reduce(0) { $0 + $1.amount }
    precondition(r.ending == r.current + total, label)
    precondition(r.ahead.allSatisfy { $0.date >= r.today && $0.date <= r.end }, label)
    let ids = (r.past + r.ahead).map(\.id)
    precondition(Set(ids).count == ids.count, "\(label): row ids must be unique")
    precondition(zip(r.closes, r.closes.dropFirst()).allSatisfy { $0.date < $1.date }, label)
    // Each month picks up where the last one ended.
    var carried = r.opening
    for month in r.summaries {
      precondition(month.end == carried + month.net, "\(label): month")
      precondition(month.lowest <= min(carried, month.end) || month.from != month.id, label)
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

    // When checking can't support all of it, go by what it can.
    var tight = plan()
    tight.checking = 170_000
    tight.schedules[1].rule.start = day(1, 12)
    tight.schedules.append(repeating("Gym", -4_500, day(1, 10), tight))
    let limited = tight.automaticBudget!
    precondition(limited.available > 0 && limited.available < limited.remaining)
    let expected = Register(tight).suggested
    precondition(abs(expected - limited.available) <= 50)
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
    precondition(Register(own).suggested == 190_000)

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

    // Disconnecting then starts the manual balance on that purchase's day. Older
    // balances and everything the bank posted since stay as they were.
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
    precondition(early.checkingDate == day(1, 7))
    by = check(early, "early start")
    precondition(by.current == 240_000)
    precondition(by.past.map(\.name) == ["Payroll", "Shoes", "Gas", "Coffee"], "Each row once")
    precondition(by.balance(on: day(1, 6)) == linked.balance(on: day(1, 6)))
    precondition(by.balance(on: day(1, 8)) == linked.balance(on: day(1, 8))! - 10_000)
    // A date you choose yourself is a fresh start. Later bank entries aren't in it.
    early.charges.removeAll { $0.name == "Shoes" }
    early.checking = 100_000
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
    // Saved by 0.5.0, before either value existed.
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .appendingPathComponent("Fixtures/budget-0.5.0.plist")
    let old = try PropertyListDecoder().decode(BudgetBook.self, from: Data(contentsOf: url)).plan
    precondition(old.ledgerMonths == nil && old.laterSpending == nil && old.lookAhead == 3)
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
