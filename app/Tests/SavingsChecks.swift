// SPDX-License-Identifier: MPL-2.0
import CryptoKit
import Foundation

@main struct SavingsChecks {
  // A bill with "save" in its name isn't always money you put aside.
  static func savingWords() {
    func saves(_ name: String) -> Bool {
      CashSchedule(rule: Rule(name: name, amount: -2_500, start: Date(), frequency: .monthly))
        .soundsLikeSaving
    }
    for name in ["Save for a trip", "Auto save", "Save 50", "Transfer to savings", "Roth IRA"] {
      precondition(saves(name), name)
    }
    for name in ["Save the Bay", "Save Mart", "Rent"] { precondition(!saves(name), name) }
  }

  static func main() throws {
    savingWords()
    growth()
    contributions()
    editedDuringRefresh()
    endedPayments()
    changedPayments()
    shortSeries()
    oneTimeCosts()
    addsUp()
    history()
    chartLines()
    transfers()
    earlierTransfers()
    endingASeries()
    pausedWhileHeld()
    matchedTransfers()
    postedTransfers()
    linkedDestination()
    try reconnects()
    postedStaysPut()
    postedAmounts()
    movedPayments()
    randomTransfers()
    bankAccounts()
    oneBankEach()
    familiarAccounts()
    goals()
    lateGoals()
    sentences()
    assumptions()
    sample()
    try saved()
    print("Savings forecasts, history, transfers, bank links and goals passed")
  }

  // Apply a change the way the app does, and check a second pass changes nothing.
  static func after(_ book: inout BudgetBook, _ change: (inout BudgetBook) -> Void) {
    let before = book
    change(&book)
    book.settleSavings(after: before)
    var again = book
    precondition(!again.settleSavings(after: book), "Settling twice must do nothing")
  }

  static func start(_ date: Date = day(1, 4)) -> BudgetBook {
    var book = BudgetBook.personal(on: date)
    book.plan.checking = 200_000
    book.settleSavings(after: nil)
    return book
  }

  static func schedule(
    _ cents: Int, _ frequency: Frequency = .monthly, from date: Date = day(1, 10),
    into account: UUID? = nil, name: String = "Transfer to savings"
  ) -> CashSchedule {
    CashSchedule(
      rule: Rule(
        name: name, amount: -cents, start: date, frequency: frequency,
        until: cal.date(byAdding: .year, value: 5, to: date)!), saveTo: account)
  }

  static func fund(_ kind: AssetKind, _ cents: Int, owner: Int = 0) -> Account {
    Account(name: kind.title, owner: owner, kind: kind, balance: cents)
  }

  static func growth() {
    precondition(abs(pow(monthlyGrowth(850), 12) - 1.085) < 1e-12)
    precondition(monthlyGrowth(0) == 1)
    var f = start().finances
    f.accounts = [fund(.market, 100_000), fund(.cash, 100_000)]
    f.rate = 850
    // A year of 8.5% is exactly 8.5%. Cash earns nothing until someone enters a rate.
    var year = f.outlook(nil, owner: nil, months: 12)
    precondition(year.balances[12] == 108_500 + 100_000 && year.growth(at: 12) == 8_500)
    precondition(year.added[12] == 0)
    f.accounts[1].yearlyReturn = 400
    f.accounts[0].yearlyReturn = 1000
    year = f.outlook(nil, owner: nil, months: 12)
    precondition(year.balances[12] == 110_000 + 104_000)
    // A second scenario sets every investment to one return and leaves cash alone.
    precondition(f.outlook(nil, owner: nil, months: 12, rate: 0).balances[12] == 204_000)
    // One-time money lands after N full years.
    f.accounts = [fund(.market, 100_000)]
    f.windfall = 50_000
    f.eventYear = 1
    f.rate = 0
    let once = f.outlook(nil, owner: nil, months: 24)
    precondition(once.balances[11] == 100_000 && once.balances[12] == 150_000)
    precondition(once.oneTime[12] == 50_000 && once.growth(at: 24) == 0)
    precondition(f.outlook(nil, owner: nil, scope: .savings, months: 24).oneTime[24] == 0)
    f.rate = 2000
    f.accounts[0].balance = 90_000_000_000
    let huge = f.outlook(nil, owner: nil, months: 1200)
    precondition(huge.overflow != nil && huge.balances[1200] <= 1_000_000_000_000_000_000)
  }

  // A bank refresh that lands while an account is open for editing isn't lost.
  static func editedDuringRefresh() {
    var f = Finances()
    let opened = fund(.cash, 100_000)
    f.accounts = [opened]
    f.accounts[0].balance = 120_000
    f.accounts[0].bankUpdated = day(1, 6)
    var draft = opened
    draft.target = 500_000
    f.save(draft, opened: opened)
    precondition(f.accounts[0].balance == 120_000 && f.accounts[0].target == 500_000)
    precondition(f.accounts[0].bankUpdated == day(1, 6))
    draft.balance = 90_000
    f.save(draft, opened: opened)
    precondition(f.accounts.count == 1 && f.accounts[0].balance == 90_000)
    f.save(fund(.cash, 1), opened: opened)
    precondition(f.accounts.count == 2)
    // Turning off bank updates stays off, and the total stays put.
    var invested = fund(.market, 500_000)
    invested.bankAccount = "roth"
    invested.bankUpdated = day(1, 6)
    invested.holdings = [Holding(symbol: "VTI", units: 2_000_000, price: 1_000)]
    f.accounts = [invested]
    var stopped = invested
    stopped.stopBankUpdates()
    f.save(stopped, opened: invested)
    precondition(f.accounts[0].bankAccount == nil && f.accounts[0].bankUpdated == nil)
    precondition(f.accounts[0].value == 500_000 && f.accounts[0].holdingsValue > 0)
  }

  static func contributions() {
    var book = start()
    book.finances.accounts = [fund(.cash, 100_000), fund(.market, 100_000)]
    let cash = book.finances.accounts[0].id
    let market = book.finances.accounts[1].id
    book.finances.accounts[0].contribution = 7_500
    func now(_ i: Int) -> Contributions {
      book.finances.contributions(to: book.finances.accounts[i], book.plan)
    }
    precondition(now(0).monthly == 7_500 && !now(0).scheduled)
    // Schedules win over the amount someone entered, and use an average month.
    book.plan.schedules = [schedule(40_000, into: cash), schedule(65_000, .biweekly, into: market)]
    precondition(now(0).monthly == 40_000 && now(0).scheduled && now(1).monthly == 140_833)
    precondition(schedule(10_000, .weekly).rule.monthlyAmount == -43_333)
    // 365 days a year, 35 days apart. The Ledger's average month says the same.
    precondition(schedule(10_000, .five).rule.monthlyAmount == -8_690)
    book.plan.schedules[0].rule.active = false
    precondition(now(0).monthly == 7_500, "A paused schedule falls back to the entered amount")
    book.plan.schedules[0].rule.active = true
    // A real end date stops the deposits. The form's five-year default doesn't.
    precondition(now(0).streams[0].through == .max)
    book.plan.schedules[0].rule.until = day(6, 10)
    precondition(now(0).streams[0].through == 6)
    let stops = book.finances.outlook(book.plan, owner: nil, scope: .savings, months: 24)
    precondition(stops.added[6] == 240_000)
    // The amount someone typed covers the months after that.
    precondition(stops.added[24] == 240_000 + 18 * 7_500)
    // A single transfer counts once, and not after it has cleared.
    book.plan.schedules = [schedule(40_000, .once, from: day(3, 10), into: cash)]
    precondition(now(0).once == [3: 40_000] && now(0).monthly == 7_500)
    book.plan.cleared = [book.plan.schedules[0].key(day(3, 10))]
    precondition(now(0).once.isEmpty)

    // The Retirement deposit is the total. A schedule into an account is part of it. New
    // budgets count retirement accounts only, until someone includes other investments.
    book.finances.otherInvestments = true
    book.plan.schedules = [schedule(40_000, into: market)]
    book.finances.rate = 0
    book.finances.profiles = [0: Profile(age: 40, stop: 60, monthly: 100_000)]
    func added(_ scope: SavingsScope) -> Int {
      book.finances.outlook(book.plan, owner: nil, scope: scope, months: 12).added[12]
    }
    precondition(added(.investments) == 1_200_000)
    precondition(book.finances.unassignedDeposit(book.plan, owner: nil) == 60_000)
    book.plan.schedules[0].rule.amount = -150_000
    precondition(added(.investments) == 1_800_000)
    precondition(book.finances.unassignedDeposit(book.plan, owner: nil) == 0)
    precondition(added(.savings) == 90_000 && added(.everything) == 1_890_000)
    let page = book.finances.projection(book.plan, owner: nil)
    precondition(page[1].portfolio == 100_000 + 1_800_000, "Retirement uses the same forecast")
    // Saving stops at the chosen age. Someone already past it keeps their schedules.
    book.finances.profiles = [0: Profile(age: 59, stop: 60, monthly: 0)]
    precondition(
      book.finances.outlook(book.plan, owner: nil, scope: .savings, months: 24).added[24] == 90_000)
    book.finances.profiles = [0: Profile(age: 65, stop: 60, monthly: 100_000)]
    precondition(added(.savings) == 90_000 && added(.investments) == 1_800_000)
    precondition(book.finances.monthsToRetirement(owner: nil) == nil)
    book.finances.profiles = [0: Profile()]
    precondition(book.finances.monthsToRetirement(owner: nil) == nil, "No age entered yet")
    book.finances.profiles[0]?.ageConfirmed = true
    precondition(book.finances.monthsToRetirement(owner: nil) == 27 * 12)
  }

  // Only a repeating payment that is still running replaces the amount someone typed.
  static func endedPayments() {
    var book = start(day(1, 15))
    book.finances.accounts = [fund(.cash, 100_000)]
    book.finances.accounts[0].contribution = 20_000
    let id = book.finances.accounts[0].id
    func now() -> Contributions {
      book.finances.contributions(to: book.finances.accounts[0], book.plan)
    }
    func added(_ month: Int) -> Int {
      book.finances.outlook(book.plan, owner: nil, months: 24).added[month]
    }
    // A one-time payment, cleared or still to come, sits on top of it.
    book.plan.schedules = [schedule(50_000, .once, from: day(1, 10), into: id)]
    book.plan.cleared = [book.plan.schedules[0].key(day(1, 10))]
    precondition(!now().scheduled && now().monthly == 20_000 && added(12) == 240_000)
    book.plan.schedules = [schedule(100_000, .once, from: day(2, 20), into: id)]
    precondition(!now().scheduled && now().monthly == 20_000 && added(12) == 340_000)
    // So does a repeating payment that has made its last payment.
    book.plan.schedules = [schedule(40_000, into: id)]
    book.plan.schedules[0].rule.until = day(1, 10)
    precondition(!now().scheduled && added(12) == 240_000)
    book.plan.schedules[0].rule.until = day(2, 9)
    precondition(!now().scheduled && added(12) == 240_000, "No payment is left before that date")
    // While one runs it sets the pace. After its last payment the typed amount counts again.
    book.plan.schedules[0].rule.until = day(4, 9)
    precondition(now().scheduled && now().monthly == 40_000 && now().note.contains("$200"))
    precondition(added(2) == 80_000 && added(12) == 80_000 + 10 * 20_000)
    book.finances.accounts[0].contribution = nil

    // "This and later" ends one part and starts another. No month counts both.
    for today in [day(1, 1), day(1, 4), day(1, 9), day(1, 10), day(1, 15), day(1, 31)] {
      for frequency in [Frequency.weekly, .biweekly, .monthly, .five] {
        for amount in [40_000, 55_000] {
          let whole = schedule(40_000, frequency, into: id)
          book.plan.today = today
          book.plan.schedules = [whole]
          let before = added(24)
          let split = whole.dates(through: day(5, 31)).last!
          var first = whole
          first.rule.until = split.plus(-1)
          book.plan.schedules = [first, schedule(amount, frequency, from: split, into: id)]
          let rate = -whole.rule.monthlyAmount
          let late = -book.plan.schedules[1].rule.monthlyAmount
          for month in 1...24 {
            precondition(
              [rate, late].contains(now().regular(in: month)), "\(today) \(frequency) \(month)")
          }
          precondition(now().monthly == rate, "The pace shown is today's")
          if amount == 40_000 { precondition(added(24) == before, "\(today) \(frequency)") }
        }
      }
    }
    // Splitting at the next payment leaves an old part whose last date is still ahead.
    book.plan.today = day(1, 15)
    var old = schedule(40_000, into: id)
    old.rule.until = day(2, 9)
    book.plan.schedules = [old, schedule(40_000, from: day(2, 10), into: id)]
    precondition(now().monthly == 40_000 && added(12) == 480_000)
    // The same after running for years, when the last date is far from the first.
    book.plan.schedules[0].rule.start = day(1, 10).plus(-1826)
    precondition(now().monthly == 40_000 && added(12) == 480_000)
    // A payment that already cleared is in the balance, so it isn't still to come.
    book.plan.today = day(1, 10)
    book.plan.schedules = [schedule(40_000, into: id)]
    book.plan.schedules[0].rule.until = day(3, 31)
    precondition(added(12) == 120_000)
    book.plan.cleared = [book.plan.schedules[0].key(day(1, 10))]
    precondition(added(12) == 80_000)
    // One skipped or paid early changes only its own month, in any series.
    for ends in [day(1, 10).plus(1826), day(5, 31)] {
      book.plan.today = day(1, 8)
      book.plan.cleared = []
      book.plan.schedules = [schedule(40_000, into: id)]
      book.plan.schedules[0].rule.until = ends
      let all = added(12)
      let key = book.plan.schedules[0].key(day(2, 10))
      precondition(all == (ends > day(5, 31) ? 480_000 : 200_000) && added(2) == 80_000)
      book.plan.skipped = [key]
      precondition(added(1) == 40_000 && added(2) == 40_000 && added(12) == all - 40_000)
      precondition(now().monthly == 40_000)
      book.plan.skipped = [
        CashSchedule.key(scheduleID: book.plan.schedules[0].id, date: day(2, 11))
      ]
      precondition(added(12) == all, "Not one of its payments")
      book.plan.skipped = []
      // Undone, so it's still to come.
      var row = SavingsTransfer(id: key, account: id, amount: 0)
      book.finances.transfers = [row]
      precondition(added(12) == all)
      row.amount = 40_000
      book.finances.transfers = [row]
      precondition(added(12) == all - 40_000)
      row.returned = true
      book.finances.transfers = [row]
      precondition(added(12) == all)
      book.finances.transfers = nil
    }
    // The first or last one of a series that ends counts once too, even when another
    // payment lands in the same month. A skipped month doesn't fall back to typed amounts.
    func ending(_ frequency: Frequency, _ first: Date, _ last: Date, skip: [Date]) -> [Int] {
      book.plan.today = day(1, 15)
      book.plan.schedules = [schedule(40_000, frequency, from: first, into: id)]
      book.plan.schedules[0].rule.until = last
      book.plan.skipped = Set(skip.map(book.plan.schedules[0].key))
      defer { book.plan.skipped = [] }
      return [added(1), added(12)]
    }
    let all = ending(.biweekly, day(1, 16), day(5, 31), skip: [])[1]
    for (skip, count) in [
      ([day(1, 16)], 1), ([day(1, 16), day(1, 30)], 2), ([day(5, 22)], 1), ([day(3, 13)], 1),
    ] {
      let after = ending(.biweekly, day(1, 16), day(5, 31), skip: skip)[1]
      precondition(after == all - count * 40_000, "\(skip)")
    }
    book.finances.accounts[0].contribution = 10_000
    precondition(ending(.monthly, day(1, 16), day(4, 16), skip: [day(1, 16)])[0] == 0)
    book.finances.accounts[0].contribution = nil
    // Every payment that's left counts once, wherever the months begin and end.
    for (today, first, last, frequency, count) in [
      (day(1, 1), day(1, 3), day(2, 14), Frequency.weekly, 7),
      (day(1, 1), day(1, 3), day(2, 14), .biweekly, 4),
      (day(1, 1), day(1, 28), day(1, 28).plus(1826), .weekly, 49),
      (day(1, 29), day(2, 28), day(5, 28), .monthly, 4),
      (day(1, 31), day(2, 28), day(5, 28), .monthly, 4),
    ] {
      book.plan.today = today
      book.plan.schedules = [schedule(40_000, frequency, from: first, into: id)]
      book.plan.schedules[0].rule.until = last
      precondition(added(12) == count * 40_000, "\(frequency) \(first)")
    }
    // The month a series ends in can hold some of its payments. The amount someone typed
    // only fills up the rest of that month.
    for (typed, filled) in [(50_000, 200_000), (300_000, 300_000)] {
      book.plan.today = day(1, 1)
      book.finances.accounts[0].contribution = typed
      book.plan.schedules = [schedule(100_000, .weekly, from: day(1, 3), into: id)]
      book.plan.schedules[0].rule.until = day(2, 14)
      precondition(added(1) == 500_000 && added(2) == 500_000 + filled)
      precondition(added(3) == 500_000 + filled + typed)
    }
    book.finances.accounts[0].contribution = nil
    // The last payment came early, or both land in one month. The Retirement deposit and
    // the typed amount still know that this month has its money.
    let kinds = [AssetKind.cash, .retirement]
    for (kind, dates) in kinds.flatMap({ kind in [[20], [16, 30]].map { (kind, $0) } }) {
      for early in [false, true] where !early || dates.count == 1 {
        book.plan.today = day(1, 15)
        book.finances.accounts = [fund(kind, 0)]
        let account = book.finances.accounts[0].id
        book.finances.accounts[0].contribution = kind == .cash ? 50_000 : nil
        book.finances.profiles = [
          0: Profile(age: 40, stop: 60, monthly: kind == .cash ? 0 : 100_000)
        ]
        book.plan.schedules = [
          schedule(
            100_000 / dates.count, dates.count == 1 ? .monthly : .biweekly,
            from: day(1, dates[0]), into: account)
        ]
        book.plan.schedules[0].rule.until = day(1, 31)
        if early {
          book.finances.accounts[0].balance = 100_000
          book.plan.cleared = [book.plan.schedules[0].key(day(1, 20))]
        }
        let ahead = book.finances.outlook(book.plan, owner: nil, months: 2).added
        let now = early ? 100_000 : 0
        let later = kind == .cash ? 50_000 : 100_000
        precondition(
          now + ahead[1] == 100_000 && now + ahead[2] == 100_000 + later,
          "\(kind) \(dates) \(early) \(ahead)")
        book.plan.cleared = []
      }
    }
    // A second payment that ends within a month counts toward the Retirement deposit too.
    book.plan.today = day(1, 1)
    book.finances.accounts = [fund(.retirement, 0)]
    book.finances.accounts[0].id = id
    book.finances.profiles = [0: Profile(age: 40, stop: 60, monthly: 300_000)]
    for (last, months) in [(day(1, 17), [350_000, 650_000]), (day(2, 14), [550_000, 850_000])] {
      book.plan.schedules = [
        schedule(50_000, from: day(1, 15), into: id),
        schedule(100_000, .weekly, from: day(1, 3), into: id),
      ]
      book.plan.schedules[1].rule.until = last
      precondition([added(1), added(2)] == months, "\(last)")
    }
    // An older payment that goes on, or a new one of its own, doesn't replace the one that
    // ends. The deposit fills up what's left of $7,500.
    book.finances.profiles = [0: Profile(age: 40, stop: 60, monthly: 750_000)]
    for start in [day(1, 1).plus(-364), day(1, 1)] {
      book.plan.schedules = [
        schedule(75_000, .weekly, from: start, into: id),
        schedule(100_000, .weekly, from: day(1, 3), into: id),
      ]
      book.plan.schedules[1].rule.until = day(1, 24)
      precondition(added(1) == 800_000, "\(start)")
      precondition(book.finances.unassignedDeposit(book.plan, owner: 0) == 25_000)
    }
    // The amount someone typed counts until the payments start, and the account says so.
    book.finances.profiles = [:]
    book.finances.accounts[0].contribution = 10_000
    book.plan.schedules = [schedule(40_000, from: day(3, 10), into: id)]
    precondition(added(2) == 20_000 && added(3) == 60_000)
    precondition(now().note.contains("Until they start, your $100") && now().monthly == 40_000)
    book.finances.accounts = [fund(.cash, 100_000)]
    book.finances.accounts[0].id = id
    // After five years an average month takes over without losing or repeating any.
    for (frequency, yearly) in [(Frequency.weekly, 52), (.biweekly, 26), (.monthly, 12)] {
      book.plan.schedules = [schedule(40_000, frequency, from: day(1, 20), into: id)]
      let long = book.finances.outlook(book.plan, owner: nil, months: 240).added
      precondition(abs(long[240] - 20 * yearly * 40_000) <= 30 * 40_000, "\(frequency)")
      precondition(
        abs(long[72] - long[60] - (long[60] - long[48])) <= 2 * 40_000, "\(frequency)")
    }
    // Leaving out a payment never takes money out of the account.
    for frequency in [Frequency.weekly, .biweekly, .five] {
      let one = ending(frequency, day(1, 20), day(1, 20).plus(1826), skip: [])
      let less = ending(frequency, day(1, 20), day(1, 20).plus(1826), skip: [day(1, 20)])
      precondition(less[0] >= 0 && one[1] - less[1] == 40_000, "\(frequency)")
    }
  }

  // A payment changed once counts on its new day for its new amount, as in the Ledger.
  static func changedPayments() {
    var book = start(day(1, 15))
    book.finances.accounts = [fund(.cash, 0)]
    let id = book.finances.accounts[0].id
    func added(_ months: Int...) -> [Int] {
      let all = book.finances.outlook(book.plan, owner: nil, months: 24).added
      return months.map { all[$0] }
    }
    func edit(_ original: Date, to date: Date? = nil, _ cents: Int? = nil) {
      book.plan.schedules[0].setEdit(OccurrenceEdit(date: date, amount: cents), on: original)
    }
    // One time. Its first day can pass while the payment waits.
    book.plan.schedules = [schedule(40_000, .once, from: day(1, 20), into: id)]
    precondition(added(1, 3) == [40_000, 40_000])
    edit(day(1, 20), to: day(3, 20), -55_000)
    precondition(added(1, 2, 3, 24) == [0, 0, 55_000, 55_000])
    book.plan.today = day(2, 15)
    precondition(added(1, 2, 24) == [0, 55_000, 55_000])
    book.plan.skipped = [book.plan.schedules[0].key(day(1, 20))]
    precondition(added(24) == [0])
    book.plan.skipped = []
    book.plan.today = day(1, 15)

    for ends in [day(1, 10).plus(1826), day(6, 30)] {
      let rest = ends > day(6, 30) ? 19 : 0
      var whole = schedule(40_000, into: id)
      whole.rule.until = ends
      book.plan.schedules = [whole]
      precondition(added(1, 2, 5, 24) == [40_000, 80_000, 200_000, 200_000 + rest * 40_000])
      edit(day(3, 10), -100_000)
      precondition(added(1, 2, 5, 24) == [40_000, 140_000, 260_000, 260_000 + rest * 40_000])
      edit(day(3, 10), to: day(4, 20))
      precondition(added(1, 2, 3, 4) == [40_000, 40_000, 80_000, 160_000])
      precondition(added(24) == [200_000 + rest * 40_000])
      // Put off from before today, moved past the end, or already paid.
      edit(day(3, 10), to: nil)
      edit(day(1, 10), to: day(1, 25))
      precondition(added(1, 2) == [80_000, 120_000])
      book.plan.cleared = [book.plan.schedules[0].key(day(1, 10))]
      precondition(added(1, 2) == [40_000, 80_000])
      book.plan.cleared = []
      edit(day(1, 10), to: nil)
      if rest == 0 {
        edit(day(6, 10), to: day(8, 20))
        precondition(added(4, 5, 7, 8, 24) == [160_000, 160_000, 160_000, 200_000, 200_000])
      }
    }
    // A yearly payment counts on its day. Skipping or changing one leaves the next alone.
    for (frequency, times) in [(Frequency.yearly, 5), (.semiannual, 10), (.quarterly, 20)] {
      book.plan.schedules = [schedule(120_000, frequency, from: day(2, 1), into: id)]
      let cycle = 60 / times
      let whole = added(cycle)[0]
      book.plan.skipped = [book.plan.schedules[0].key(day(2, 1))]
      let left = book.finances.contributions(to: book.finances.accounts[0], book.plan)
      precondition((1...cycle).allSatisfy { left.total(in: $0) == 0 }, "\(frequency)")
      precondition(whole == 120_000 && left.total(in: cycle + 1) == 120_000)
      book.plan.skipped = []
      edit(day(2, 1), to: day(2, 20), -90_000)
      precondition(added(cycle) == [90_000] && added(2) == [90_000], "\(frequency)")
      // The same late in its cycle, when the last one is long paid.
      book.plan.schedules[0].overrides = nil
      book.plan.today = cal.date(byAdding: .month, value: cycle - 1, to: day(2, 15))!
      let next = cal.date(byAdding: .month, value: cycle, to: day(2, 1))!
      precondition(added(cycle) == [120_000], "\(frequency)")
      edit(next, to: next.plus(1))
      precondition(added(cycle) == [120_000], "\(frequency)")
      edit(next, to: nil)
      book.plan.skipped = [book.plan.schedules[0].key(next)]
      precondition(added(cycle) == [0], "\(frequency)")
      book.plan.skipped = []
      book.plan.today = day(1, 15)
    }
    // A payment covers the time since the one before it. Changing the later ones, or
    // giving the series a last date, doesn't let the Retirement deposit in as well.
    book.plan.today = day(1, 1)
    book.finances.accounts = [fund(.retirement, 0)]
    book.finances.accounts[0].id = id
    book.finances.profiles = [0: Profile(age: 40, stop: 60, monthly: 100_000)]
    for (frequency, months) in [(Frequency.yearly, 12), (.semiannual, 6), (.quarterly, 3)] {
      for first in [day(12, 15), day(12, 15).plus(365)] {
        let payment = schedule(months * 100_000, frequency, from: first, into: id)
        book.plan.schedules = [payment]
        book.plan.schedules[0].rule.ends = false
        let whole = added(12, 24)
        precondition(whole[1] == 2_400_000, "\(frequency) \(first)")
        let later = cal.date(byAdding: .year, value: 2, to: day(12, 15))!
        book.plan.changeLater(payment.id, from: later, date: later, amount: -months * 100_000 - 100)
        precondition(book.plan.schedules.count == 2, "\(frequency)")
        precondition(added(12, 24) == [whole[0], whole[1] + 100], "\(frequency) \(first)")
        book.plan.schedules = [payment]
        book.plan.schedules[0].rule.ends = true
        book.plan.schedules[0].rule.until = day(12, 15).plus(365)
        precondition(added(12, 24) == whole, "\(frequency) \(first)")
      }
    }
    // The last one, put off until later, still counts for its month.
    book.plan.today = day(1, 15)
    book.plan.schedules = [schedule(100_000, from: day(1, 10), into: id)]
    book.plan.schedules[0].rule.until = day(1, 10)
    edit(day(1, 10), to: day(1, 25))
    precondition(added(1, 2) == [100_000, 200_000])
    book.finances.profiles = [:]
    book.finances.accounts = [fund(.cash, 0)]
    book.finances.accounts[0].id = id
    // Several in one month can each move by a day.
    book.plan.schedules = [schedule(40_000, .weekly, from: day(1, 16), into: id)]
    let weekly = added(1, 2, 12)
    for week in 1...3 { edit(day(1, 16).plus(week * 7), to: day(1, 16).plus(week * 7 + 1)) }
    precondition(added(1, 2, 12) == weekly)
    // Paid the Friday before, a payment counts in the month of that Friday.
    func weekend(_ start: Date, on today: Date) -> [Int] {
      book.plan.today = today
      book.plan.schedules = [schedule(40_000, from: start, into: id)]
      book.plan.schedules[0].beforeWeekend = true
      return added(1, 2)
    }
    precondition(weekend(day(2, 14), on: day(1, 13)) == [40_000, 80_000])
    precondition(weekend(day(1, 17), on: day(1, 16)) == [0, 40_000])
    // Unless it was moved to a day that's still ahead.
    for ends in [day(1, 17).plus(1826), day(6, 30)] {
      precondition(weekend(day(1, 17), on: day(1, 16)) == [0, 40_000])
      book.plan.schedules[0].rule.until = ends
      edit(day(1, 17), to: day(1, 18))
      precondition(added(1, 2, 6) == [40_000, 80_000, 240_000])
    }
    book.plan.today = day(1, 15)
    // One taken out of the series for good.
    book.plan.schedules = [schedule(40_000, from: day(1, 20), into: id)]
    book.plan.schedules[0].exceptions = [day(2, 20)]
    precondition(added(1, 2, 3) == [40_000, 40_000, 80_000])
    // A twice-a-month payment the bank posted early, next to one that was moved.
    var linked = linked([])
    after(&linked) { $0.finances.accounts = [fund(.cash, 0)] }
    after(&linked) { $0.plan.today = day(1, 10) }
    var twice = schedule(40_000, .twice, into: linked.finances.accounts[0].id)
    twice.rule.monthDays = [10, 12]
    twice.rule.until = day(5, 31)
    after(&linked) { $0.plan.schedules = [twice] }
    func total() -> Int {
      linked.finances.outlook(linked.plan, owner: nil, months: 12).added[12]
    }
    precondition(total() == 400_000)
    after(&linked) {
      $0.plan.schedules[0].setEdit(OccurrenceEdit(date: day(1, 20)), on: day(1, 10))
    }
    precondition(total() == 400_000)
    post(&linked, "early", -40_000, day(1, 10), checking: 160_000)
    precondition(total() == 360_000)
    // The goal and the forecast agree on when it's reached.
    book.plan.schedules = [schedule(40_000, into: id)]
    edit(day(2, 10), -140_000)
    book.finances.accounts[0].target = 200_000
    precondition(book.finances.goal(book.finances.accounts[0], book.plan).arrival == 3)
    precondition(added(2, 3) == [180_000, 220_000])
  }

  // A cost comes out of the investments, so the rest grows at its own return.
  // Payments that stop count exactly as many times as they happen.
  static func shortSeries() {
    func added(
      _ frequency: Frequency, _ start: Date, _ until: Date, _ cents: Int, cleared: [Date] = []
    ) -> Int {
      var book = self.start(day(1, 15))
      book.finances.accounts = [fund(.cash, 0)]
      var item = schedule(cents, into: book.finances.accounts[0].id)
      item.rule.frequency = frequency
      item.rule.start = start
      item.rule.until = until
      book.plan.schedules = [item]
      for date in cleared { book.plan.clearCash(item, date: date) }
      return book.finances.outlook(book.plan, owner: nil, months: 12).added[12]
    }
    precondition(added(.monthly, day(2, 15), day(3, 15), 20_000) == 40_000)
    precondition(added(.monthly, day(2, 15), day(2, 15), 20_000) == 20_000)
    precondition(added(.monthly, day(1, 15), day(3, 15), 20_000) == 60_000)
    precondition(added(.monthly, day(1, 15), day(3, 15), 20_000, cleared: [day(1, 15)]) == 40_000)
    precondition(added(.monthly, day(1, 17), day(3, 17), 10_000, cleared: [day(1, 17)]) == 20_000)
    precondition(added(.monthly, day(1, 10), day(3, 10), 10_000) == 20_000)
    precondition(added(.weekly, day(1, 15), day(1, 29), 10_000) == 30_000)
    precondition(added(.biweekly, day(1, 15), day(1, 29), 20_000) == 40_000)

    // Two parts of one series leave no month out between them.
    var book = self.start(day(1, 15))
    var account = fund(.cash, 0)
    account.contribution = 10_000
    book.finances.accounts = [account]
    var one = schedule(20_000, into: account.id)
    one.rule.start = day(2, 15)
    one.rule.until = day(3, 15)
    var two = schedule(30_000, into: account.id)
    two.rule.start = day(4, 15)
    two.rule.until = day(4, 15).plus(1825)
    book.plan.schedules = [one, two]
    let all = book.finances.contributions(to: account, book.plan)
    precondition((1...5).map { all.regular(in: $0) } == [10_000, 20_000, 20_000, 30_000, 30_000])
  }

  static func oneTimeCosts() {
    var f = start().finances
    f.accounts = [fund(.market, 200_000)]
    f.accounts[0].yearlyReturn = 1_000
    f.rate = 0
    f.cost = 150_000
    f.eventYear = 1
    var line = f.outlook(nil, owner: nil, months: 36)
    precondition(line.balances[12] == 70_000 && line.balances[24] == 77_000)
    precondition(line.balances[36] == 84_700 && line.oneTime[36] == -150_000)
    // Two accounts share it in proportion.
    f.accounts.append(fund(.retirement, 100_000))
    line = f.outlook(nil, owner: nil, months: 24)
    let rest = (220_000.0 + 100_000 - 150_000) / 320_000
    precondition(line.balances[12] == 170_000)
    precondition(
      line.balances[24] == Int((220_000 * rest * 1.1).rounded() + (100_000 * rest).rounded()))
    // More than there is waits as a shortfall, without interest, until deposits cover it.
    f.accounts = [fund(.market, 100_000)]
    f.accounts[0].yearlyReturn = 1_000
    f.accounts[0].contribution = 1_000
    f.cost = 200_000
    line = f.outlook(nil, owner: nil, months: 120)
    precondition(line.balances[12] < 0 && line.balances[13] == line.balances[12] + 1_000)
    precondition(line.balances[120] > 0)
    precondition(f.outlook(nil, owner: nil, scope: .savings, months: 24).oneTime[24] == 0)
  }

  static func chartLines() {
    // An account last changed before the chart begins still has a line across it.
    let rows = [
      DayTotal(day: day(1, 1).plus(-540), cents: -1_000_000),
      DayTotal(day: day(1, 1).plus(-420), cents: 1_500_000),
      DayTotal(day: day(1, 1), cents: 1_500_000),
    ]
    let first = day(1, 1).plus(-365)
    precondition(rows.since(first) == [DayTotal(day: first, cents: 1_500_000), rows[2]])
    precondition(rows.since(rows[0].day) == rows && rows.since(rows[1].day) == Array(rows[1...]))
    precondition(rows.since(day(1, 1).plus(-900)) == rows && [DayTotal]().since(first).isEmpty)
    // Long forecasts draw fewer points, and always both ends.
    for months in [0, 1, 12, 60, 120, 121, 240, 372, 720] {
      let line = Array(repeating: 0, count: months + 1)
      let plotted = SavingsOutlook(balances: line, added: line, oneTime: line).plotted
      precondition(plotted.first == 0 && plotted.last == months && plotted.count <= 121)
      precondition(plotted == Array(Set(plotted)).sorted())
      if months <= 120 { precondition(plotted.count == months + 1) }
      // One-time money arrives after full years, so the line has to pass through them.
      let years = stride(from: 0, through: months, by: 12)
      precondition(Set(plotted).isSuperset(of: years), "\(months)")
    }
  }

  static func addsUp() {
    let f = Finances.sample
    let p = Plan.demo
    for month in [0, 1, 12, 60, 240, 372] {
      func total(_ owner: Int?, _ scope: SavingsScope) -> Int {
        f.outlook(p, owner: owner, scope: scope, months: 372).balances[month]
      }
      precondition(total(nil, .everything) == total(nil, .savings) + total(nil, .investments))
      precondition(total(nil, .everything) == total(0, .everything) + total(1, .everything))
    }
    precondition(
      f.outlook(p, owner: nil, months: 0).start == f.summary(p, owner: nil).saved)
    let all = f.outlook(p, owner: nil, months: 120)
    precondition(all.balances[120] == all.start + all.added[120] + all.growth(at: 120))
    // Everyone's monthly deposits: $1,900 for retirement plus $395 into savings.
    precondition(all.added[1] == 100_000 + 90_000 + 5_000 + 15_000 + 7_500 + 12_000)
  }

  static func history() {
    var book = start()
    after(&book) { $0.finances.accounts = [fund(.cash, 100_000)] }
    let id = book.finances.accounts[0].id
    precondition(book.finances.points(for: id).map(\.cents) == [100_000])
    precondition(book.finances.points(for: id)[0].source == .start)
    precondition(book.finances.change(book.finances.accounts[0], today: day(1, 4)) == nil)
    // Several edits in one day leave one entry.
    after(&book) { $0.finances.accounts[0].balance = 110_000 }
    after(&book) { $0.finances.accounts[0].balance = 120_000 }
    precondition(book.finances.points(for: id).map(\.cents) == [120_000])
    after(&book) { $0.plan.advance(to: day(1, 20)) }
    precondition(book.finances.points(for: id).count == 1, "A quiet day adds nothing")
    after(&book) { $0.finances.accounts[0].balance = 150_000 }
    precondition(book.finances.points(for: id).map(\.source) == [.start, .edit])
    let early = book.finances.change(book.finances.accounts[0], today: day(1, 20))
    precondition(early == BalanceChange(cents: 30_000, since: day(1, 4)))
    precondition(early?.label == "+$300.00 since Jan 4")
    let month = book.finances.change(book.finances.accounts[0], today: day(2, 10))
    precondition(month == BalanceChange(cents: 30_000, since: nil))
    precondition(month?.label == "+$300.00 since last month")
    precondition(BalanceChange(cents: 0, since: nil).label == "No change since last month")
    // A price change is its own kind of entry.
    after(&book) {
      $0.plan.advance(to: day(2, 1))
      $0.finances.accounts.append(
        Account(
          name: "Fund", owner: 0, kind: .market,
          holdings: [Holding(symbol: "VT", units: 10_000_000, price: 10_000)]))
    }
    let stock = book.finances.accounts[1].id
    after(&book) { $0.plan.advance(to: day(2, 2)) }
    after(&book) { $0.finances.accounts[1].holdings[0].price = 11_000 }
    precondition(book.finances.points(for: stock).map(\.source) == [.start, .price])
    precondition(book.finances.points(for: stock).last?.cents == 110_000)
    // The chart's past carries each account forward until it changes.
    let line = book.finances.timeline(owner: nil, scope: .everything, today: day(2, 3))
    precondition(line.map(\.cents) == [120_000, 150_000, 250_000, 260_000, 260_000])
    precondition(line.last?.day == day(2, 3))
    precondition(book.finances.timeline(owner: nil, scope: .savings, today: day(2, 3)).count == 3)
    // History leaves with its account.
    after(&book) { $0.finances.accounts.remove(at: 1) }
    precondition(book.finances.points(for: stock).isEmpty && book.finances.history?.count == 2)
    // Years of daily changes stay bounded and keep the oldest months.
    let clock = Date()
    for n in 1...1500 {
      let before = book
      book.plan.today = day(2, 3).plus(n)
      book.finances.accounts[0].balance += 100
      book.settleSavings(after: before)
    }
    let rows = book.finances.points(for: id)
    precondition(rows.count <= Finances.historyLimit && rows.last?.cents == 300_000)
    precondition(rows[0].day < day(3, 1) && rows == rows.sorted { $0.day < $1.day })
    precondition(Date().timeIntervalSince(clock) < 20)
  }

  // A transfer made before you entered your balances is in them already.
  static func earlierTransfers() {
    var book = start(day(1, 20))
    after(&book) { $0.finances.accounts = [fund(.cash, 100_000)] }
    let cash = book.finances.accounts[0].id
    func add(_ book: inout BudgetBook) -> String {
      let next = schedule(40_000, from: day(2, 10), into: cash)
      after(&book) { $0.plan.addSchedule(next, countingEarlier: true) }
      let made = book.plan.schedules[0]
      after(&book) { $0.plan.settlePast(made.id) }
      return made.key(day(1, 10))
    }
    var early = book
    let key = add(&early)
    precondition(early.plan.cleared == [key] && early.plan.automaticBudget!.bills == 40_000)
    precondition(early.plan.currentChecking == 200_000)
    precondition(early.finances.accounts[0].balance == 100_000)
    after(&early) { $0.plan.undoCash(key) }
    precondition(early.finances.accounts[0].balance == 100_000)
    // Each balance goes by its own day. Only checking is older than this payment.
    book.plan.checkingDate = day(1, 5)
    _ = add(&book)
    precondition(book.plan.currentChecking == 160_000)
    precondition(book.finances.accounts[0].balance == 100_000)
    // Both are older here, so the money moves from one to the other and back.
    var older = start(day(1, 5))
    after(&older) { $0.finances.accounts = [fund(.cash, 100_000)] }
    after(&older) { $0.finances.accounts[0].id = cash }
    after(&older) { $0.plan.advance(to: day(1, 20)) }
    let moved = add(&older)
    precondition(older.plan.currentChecking == 160_000)
    precondition(older.finances.accounts[0].balance == 140_000)
    after(&older) { $0.plan.undoCash(moved) }
    precondition(older.plan.currentChecking == 200_000)
    precondition(older.finances.accounts[0].balance == 100_000)
  }

  // Pausing or removing a series writes down what was already paid. That moves nothing.
  static func endingASeries() {
    for change in 0..<2 {
      var book = start(day(1, 5))
      after(&book) { $0.finances.accounts = [fund(.cash, 100_000)] }
      after(&book) {
        $0.plan.schedules = [
          schedule(40_000, from: day(1, 8), into: $0.finances.accounts[0].id)
        ]
      }
      after(&book) { $0.plan.advance(to: day(1, 12)) }
      after(&book) { $0.plan.setChecking(160_000, on: day(1, 12)) }
      let worth = book.finances.summary(book.plan, owner: nil).worth
      let id = book.plan.schedules[0].id
      after(&book) { change == 0 ? $0.plan.setActive(id, false) : $0.plan.removeSchedule(id) }
      precondition(book.plan.currentChecking == 160_000, "\(change)")
      precondition(book.finances.accounts[0].balance == 100_000, "\(change)")
      precondition(book.finances.summary(book.plan, owner: nil).worth == worth, "\(change)")
    }
  }

  // Pausing a series while the bank still holds its payment moves nothing yet. The amount
  // that posts is the one that moves, and taking back the match takes it back out.
  static func pausedWhileHeld() {
    for change in 0..<3 {
      var book = linked([])
      after(&book) { $0.finances.accounts = [fund(.cash, 100_000)] }
      after(&book) {
        $0.plan.schedules = [schedule(40_000, into: $0.finances.accounts[0].id)]
      }
      post(&book, "hold", -40_000, day(1, 10), checking: 200_000, pending: true)
      let id = book.plan.schedules[0].id
      after(&book) {
        var edited = $0.plan.schedules[0]
        switch change {
        case 0: $0.plan.setActive(id, false)
        case 1:
          edited.rule.name = "Rainy day"
          $0.plan.saveSchedule(edited)
        default:
          edited.rule.amount = -50_000
          $0.plan.saveSchedule(edited)
        }
      }
      precondition(book.finances.accounts[0].balance == 100_000, "\(change)")
      post(&book, "posted", -41_000, day(1, 12), checking: 159_000)
      precondition(book.finances.accounts[0].balance == 141_000, "\(change)")
      after(&book) { $0.plan.matchChecking("posted", occurrence: nil) }
      precondition(change != 0 || book.finances.accounts[0].balance == 100_000, "\(change)")
    }
  }

  // Clearing a transfer moves the money instead of losing it.
  static func transfers() {
    var book = start()
    after(&book) { $0.finances.accounts = [fund(.cash, 100_000), fund(.market, 50_000)] }
    let cash = book.finances.accounts[0].id
    let market = book.finances.accounts[1].id
    after(&book) { $0.plan.schedules = [schedule(40_000, into: cash), schedule(9_900)] }
    func worth() -> Int { book.finances.summary(book.plan, owner: nil).worth }
    func clear(_ i: Int = 0, _ date: Date = day(1, 10)) {
      after(&book) { $0.plan.clearCash($0.plan.schedules[i], date: date) }
    }
    let opening = worth()
    let key = book.plan.schedules[0].key(day(1, 10))
    clear()
    precondition(book.plan.currentChecking == 160_000)
    precondition(book.finances.accounts[0].balance == 140_000 && worth() == opening)
    precondition(book.finances.points(for: cash).last?.source == .start, "Same day as the start")
    // Other edits, refreshes and a second clear don't add it again.
    after(&book) { $0.plan.minimumChecking = 5 }
    after(&book) { $0.plan.advance(to: day(1, 11)) }
    clear()
    precondition(book.finances.accounts[0].balance == 140_000)
    after(&book) { $0.plan.undoCash(key) }
    precondition(book.finances.accounts[0].balance == 100_000 && worth() == opening)
    precondition(book.finances.transfers?.isEmpty == true)
    precondition(book.finances.points(for: cash).last?.source == .transfer)
    after(&book) { $0.plan.undoCash(key) }
    precondition(book.finances.accounts[0].balance == 100_000)

    // Undo takes back what went in, where it went, whatever changed in between.
    clear()
    after(&book) {
      $0.plan.schedules[0].rule.amount = -70_000
      $0.plan.schedules[0].saveTo = market
      $0.finances.accounts[0].balance = 155_000
    }
    precondition(book.finances.accounts.map(\.balance) == [155_000, 50_000])
    after(&book) { $0.plan.undoCash(key) }
    precondition(book.finances.accounts.map(\.balance) == [115_000, 50_000])
    clear()
    precondition(book.finances.accounts.map(\.balance) == [115_000, 120_000])
    // Removing the schedule keeps the payment and the money it moved.
    after(&book) { $0.plan.schedules.remove(at: 0) }
    precondition(book.finances.accounts[1].balance == 120_000)
    after(&book) { $0.plan.undoCash(key) }
    precondition(book.finances.accounts[1].balance == 50_000)

    // Without an account, clearing works as it always has. Choosing one later doesn't
    // add payments that cleared before, because the balance already includes them.
    clear()
    precondition(book.finances.accounts.map(\.balance) == [115_000, 50_000])
    after(&book) { $0.plan.schedules[0].saveTo = cash }
    precondition(book.finances.accounts[0].balance == 115_000)
    clear(0, day(2, 10))
    precondition(book.finances.accounts[0].balance == 124_900)
    after(&book) { $0.plan.undoCash($0.plan.schedules[0].key(day(1, 10))) }
    precondition(book.finances.accounts[0].balance == 124_900, "Nothing was added for this one")
    clear()
    precondition(book.finances.accounts[0].balance == 124_900, "And nothing is added again")
    // Skipping a cleared payment takes the money back out.
    let second = book.plan.schedules[0].key(day(2, 10))
    after(&book) {
      $0.plan.skipped.insert(second)
      $0.plan.cleared.remove(second)
    }
    precondition(book.finances.accounts[0].balance == 115_000)
    // Income never goes into savings this way, and a deleted account frees the schedule.
    after(&book) { $0.plan.schedules[0].rule.amount = 9_900 }
    clear(0, day(3, 10))
    precondition(book.finances.accounts[0].balance == 115_000)
    after(&book) { $0.finances.accounts.remove(at: 0) }
    precondition(book.plan.schedules[0].saveTo == nil && book.finances.transfers?.isEmpty == true)

    // Undo in the app restores an older copy. Money moves back with it.
    book = start()
    after(&book) { $0.finances.accounts = [fund(.cash, 100_000)] }
    after(&book) { $0.plan.schedules = [schedule(40_000, into: $0.finances.accounts[0].id)] }
    let earlier = book
    clear()
    // The app settles the copy against itself, so nothing in it counts as a new edit.
    book = earlier
    precondition(!book.settleSavings(after: earlier))
    precondition(book.finances.accounts[0].balance == 100_000)

    // The sample's checking never moves when a payment clears, so savings doesn't either.
    var demo = BudgetBook.demo
    let total = demo.finances.summary(demo.plan, owner: nil).worth
    after(&demo) { $0.plan.schedules[6].saveTo = $0.finances.accounts[0].id }
    func ahead() -> Int { demo.finances.outlook(demo.plan, owner: nil, months: 12).added[12] }
    let coming = ahead()
    after(&demo) { $0.plan.clearCash($0.plan.schedules[6], date: day(12, 26)) }
    precondition(ahead() == coming, "So it's still counted as money to come")
    precondition(demo.finances.summary(demo.plan, owner: nil).worth == total)
  }

  static func bank(
    _ id: String, _ name: String, _ cents: Int, _ date: Date = day(1, 4), issue: String? = nil
  ) -> BankAccount {
    var account = BankAccount(
      id: id, name: name, currency: "USD", balance: cents, available: nil, updated: date)
    account.institution = "Harbor"
    account.issue = issue
    return account
  }

  static func linked(_ rows: [BankAccount], roles: [String: BankPreference] = [:]) -> BudgetBook {
    var book = start()
    book.plan.feed.linked = true
    book.plan.feed.accounts = [bank("check", "Harbor · Checking", 200_000)] + rows
    precondition(book.plan.mapBank(["check": .checking]))
    book.plan.feed.setPreferences(roles)
    return book
  }

  static func post(
    _ book: inout BudgetBook, _ id: String, _ cents: Int, _ date: Date, checking: Int,
    pending: Bool = false, savings: [BankAccount] = []
  ) {
    after(&book) {
      $0.plan.advance(to: date)
      let row = BankTransaction(
        id: id, account: "check", date: date, name: "Transfer to savings", amount: cents,
        pending: pending)
      $0.plan.receiveBank(
        BankBatch(
          accounts: [bank("check", "Harbor · Checking", checking, date)] + savings,
          transactions: [row]),
        window: DateInterval(start: date.plus(-5), end: date.addingTimeInterval(3600)),
        now: date.addingTimeInterval(3600))
    }
  }

  // Someone matches a posted checking entry to the schedule.
  static func matchedTransfers() {
    var book = linked([])
    after(&book) { $0.finances.accounts = [fund(.cash, 100_000)] }
    after(&book) {
      $0.plan.schedules = [
        schedule(40_000, into: $0.finances.accounts[0].id, name: "Rainy day")
      ]
    }
    after(&book) { $0.plan.advance(to: day(1, 9)) }
    let row = BankTransaction(
      id: "t", account: "check", date: day(1, 9), name: "ONLINE XFER 8841", amount: -41_000,
      pending: false)
    after(&book) { $0.plan.receiveTransactions([row], for: .checking) }
    precondition(book.finances.accounts[0].balance == 100_000, "Nothing links these two yet")
    let option = book.plan.bankOccurrences(for: row)[0]
    after(&book) { precondition($0.plan.matchChecking("t", occurrence: option)) }
    precondition(book.finances.accounts[0].balance == 141_000, "The posted amount moves")
    precondition(book.finances.transfers?.first?.transaction == "t")
    after(&book) { precondition($0.plan.matchChecking("t", occurrence: nil)) }
    precondition(book.finances.accounts[0].balance == 100_000)
    // An entry from before you typed the balance is already in it.
    after(&book) { $0.plan.advance(to: day(1, 11)) }
    after(&book) { $0.finances.accounts[0].balance = 150_000 }
    after(&book) { precondition($0.plan.matchChecking("t", occurrence: option)) }
    precondition(book.finances.accounts[0].balance == 150_000)
  }

  // Linked checking settles the schedule without anyone clearing it.
  static func postedTransfers() {
    var book = linked([])
    after(&book) { $0.finances.accounts = [fund(.cash, 100_000)] }
    after(&book) { $0.plan.schedules = [schedule(40_000, into: $0.finances.accounts[0].id)] }
    let worth = book.finances.summary(book.plan, owner: nil).worth
    post(&book, "a", -40_000, day(1, 10), checking: 200_000, pending: true)
    precondition(book.finances.accounts[0].balance == 100_000, "A pending transfer isn't there yet")
    post(&book, "a", -40_000, day(1, 11), checking: 160_000)
    precondition(book.finances.accounts[0].balance == 140_000)
    precondition(book.finances.summary(book.plan, owner: nil).worth == worth)
    // Seeing the same entry again, marking it cleared or moving the schedule adds nothing.
    post(&book, "a", -40_000, day(1, 12), checking: 160_000)
    let key = book.plan.schedules[0].key(day(1, 10))
    after(&book) { $0.plan.clearCash($0.plan.schedules[0], date: day(1, 10)) }
    after(&book) { $0.plan.undoCash(key) }
    after(&book) { $0.plan.schedules[0].rule.start = day(2, 10) }
    after(&book) { $0.plan.advance(to: day(2, 1)) }
    precondition(book.finances.accounts[0].balance == 140_000)

    // Marked cleared first, then the bank reports a slightly different amount.
    after(&book) { $0.plan.clearCash($0.plan.schedules[0], date: day(2, 10)) }
    precondition(book.finances.accounts[0].balance == 180_000)
    post(&book, "b", -40_500, day(2, 10), checking: 119_500)
    precondition(book.finances.accounts[0].balance == 180_500)
    precondition(book.finances.transfers?.count == 2)

    // An entry from before the balance was typed is already part of that balance.
    after(&book) { $0.plan.advance(to: day(3, 14)) }
    after(&book) { $0.finances.accounts[0].balance = 220_000 }
    post(&book, "c", -40_000, day(3, 14), checking: 79_500)
    precondition(book.finances.accounts[0].balance == 260_000)
    var late = book
    after(&late) { $0.plan.advance(to: day(4, 14)) }
    after(&late) { $0.finances.accounts[0].balance = 300_000 }
    after(&late) {
      $0.plan.receiveTransactions(
        [
          BankTransaction(
            id: "d", account: "check", date: day(4, 10), name: "Transfer to savings",
            amount: -40_000, pending: false)
        ], for: .checking)
    }
    precondition(late.finances.accounts[0].balance == 300_000)

    // A transfer the bank already posted is in the balance, so it isn't still to come.
    for typed in [false, true] {
      for savings in [[], [bank("save", "Harbor · Savings", 100_000)]] {
        var once = linked(savings, roles: ["save": .savings])
        after(&once) {
          if let row = savings.first {
            $0.finances.track(row, as: .savings, $0.plan.feed)
          } else {
            $0.finances.accounts = [fund(.cash, 100_000)]
          }
        }
        after(&once) {
          $0.plan.schedules = [schedule(40_000, .once, into: $0.finances.accounts[0].id)]
        }
        func coming() -> [Int: Int] {
          once.finances.contributions(to: once.finances.accounts[0], once.plan).once
        }
        precondition(coming() == [1: 40_000])
        if typed {
          after(&once) { $0.plan.advance(to: day(1, 10)) }
          after(&once) { $0.finances.accounts[0].balance = 140_000 }
        }
        post(
          &once, "a", -40_000, day(1, 10), checking: 160_000,
          savings: savings.map { bank($0.id, $0.name, 140_000, day(1, 10)) })
        precondition(coming().isEmpty, "The posted transfer counted twice")
        // The same for one payment of a series. Its month adds nothing more.
        once.plan.schedules[0].rule.frequency = .monthly
        let plan = once.finances.contributions(to: once.finances.accounts[0], once.plan)
        precondition(plan.total(in: 1) == 0 && plan.total(in: 2) == 40_000)
      }
    }
  }

  // A bank-linked destination takes its balance from the bank, never from a schedule.
  static func linkedDestination() {
    var book = linked([bank("save", "Harbor · Savings", 100_000)], roles: ["save": .savings])
    book.settleSavings(after: nil)
    precondition(book.finances.accounts.map(\.balance) == [100_000])
    after(&book) { $0.plan.schedules = [schedule(40_000, into: $0.finances.accounts[0].id)] }
    post(
      &book, "a", -40_000, day(1, 10), checking: 160_000,
      savings: [bank("save", "Harbor · Savings", 100_000)])
    precondition(book.finances.accounts[0].balance == 100_000, "The bank hasn't reported it yet")
    post(
      &book, "a", -40_000, day(1, 11), checking: 160_000,
      savings: [bank("save", "Harbor · Savings", 140_000, day(1, 11))])
    precondition(book.finances.accounts[0].balance == 140_000)
    after(&book) { $0.plan.clearCash($0.plan.schedules[0], date: day(1, 10)) }
    after(&book) { $0.plan.undoCash($0.plan.schedules[0].key(day(1, 10))) }
    precondition(book.finances.accounts[0].balance == 140_000)

    // Linking an account that already holds a cleared transfer: the bank replaces the
    // total, and a later undo doesn't take the money out a second time.
    book = linked([])
    after(&book) { $0.finances.accounts = [fund(.cash, 100_000)] }
    after(&book) { $0.plan.schedules = [schedule(40_000, into: $0.finances.accounts[0].id)] }
    after(&book) { $0.plan.clearCash($0.plan.schedules[0], date: day(1, 10)) }
    precondition(book.finances.accounts[0].balance == 140_000)
    let savings = bank("save", "Harbor · Savings", 141_000)
    after(&book) {
      $0.plan.feed.accounts.append(savings)
      $0.plan.feed.setPreferences(["save": .savings])
      $0.finances.track(
        savings, as: .savings, linking: $0.finances.accounts[0].id, $0.plan.feed)
    }
    precondition(book.finances.accounts.map(\.balance) == [141_000])
    after(&book) { $0.plan.undoCash($0.plan.schedules[0].key(day(1, 10))) }
    precondition(book.finances.accounts[0].balance == 141_000)
  }

  // Marked cleared, then posted, then marked expected while linked. The bank's entry is
  // proof, so later edits to the schedule can't take the money out of savings.
  static func postedStaysPut() {
    let edits: [(inout Plan) -> Void] = [
      { $0.schedules[0].rule.start = day(2, 10) }, { $0.schedules[0].rule.amount = -90_000 },
      { $0.schedules[0].rule.active = false }, { $0.schedules.remove(at: 0) },
      { $0.schedules[0].saveTo = nil }, { $0.advance(to: day(3, 1)) },
    ]
    for (i, edit) in edits.enumerated() {
      var book = linked([])
      after(&book) { $0.finances.accounts = [fund(.cash, 100_000)] }
      after(&book) { $0.plan.schedules = [schedule(40_000, into: $0.finances.accounts[0].id)] }
      func worth() -> Int { book.finances.summary(book.plan, owner: nil).worth }
      let opening = worth()
      let key = book.plan.schedules[0].key(day(1, 10))
      after(&book) { $0.plan.advance(to: day(1, 10)) }
      after(&book) { $0.plan.clearCash($0.plan.schedules[0], date: day(1, 10)) }
      post(&book, "a", -40_000, day(1, 10), checking: 160_000)
      after(&book) { $0.plan.undoCash(key) }
      after(&book) { edit(&$0.plan) }
      precondition(book.finances.accounts[0].balance == 140_000 && worth() == opening, "Edit \(i)")
    }
  }

  // The bank took $405 for a $400 transfer. Undo returns the same cents to both sides.
  static func postedAmounts() {
    var book = linked([])
    after(&book) { $0.finances.accounts = [fund(.cash, 100_000)] }
    after(&book) { $0.plan.schedules = [schedule(40_000, into: $0.finances.accounts[0].id)] }
    func worth() -> Int { book.finances.summary(book.plan, owner: nil).worth }
    let opening = worth()
    let key = book.plan.schedules[0].key(day(1, 10))
    func clear() { after(&book) { $0.plan.clearCash($0.plan.schedules[0], date: day(1, 10)) } }
    after(&book) { $0.plan.advance(to: day(1, 10)) }
    clear()
    post(&book, "a", -40_500, day(1, 10), checking: 159_500)
    // Marking it expected and cleared again while linked changes nothing.
    after(&book) { $0.plan.undoCash(key) }
    clear()
    precondition(book.finances.accounts[0].balance == 140_500 && worth() == opening)
    after(&book) { $0.plan.unlinkBank() }
    precondition(worth() == opening)
    after(&book) { $0.plan.undoCash(key) }
    precondition(book.plan.currentChecking == 200_000)
    precondition(book.finances.accounts[0].balance == 100_000 && worth() == opening)
    clear()
    precondition(book.finances.accounts[0].balance == 140_500 && worth() == opening)

    // Undone while disconnected. Linking checking again brings back the bank's balance,
    // so the transfer stands, whatever happened to its schedule.
    after(&book) { $0.plan.undoCash(key) }
    after(&book) { $0.plan.schedules.remove(at: 0) }
    precondition(book.finances.accounts[0].balance == 100_000 && worth() == opening)
    after(&book) {
      $0.plan.feed.id = UUID()
      $0.plan.feed.linked = true
      $0.plan.feed.accounts = [bank("check", "Harbor · Checking", 159_500, day(1, 10))]
      precondition($0.plan.mapBank(["check": .checking]))
    }
    precondition(book.plan.checking == 159_500)
    precondition(book.finances.accounts[0].balance == 140_500 && worth() == opening)
    precondition(book.finances.transfers?.count == 1)
  }

  // Changing a series can give payments that already cleared new dates, or a new series.
  static func movedPayments() {
    var book = start()
    after(&book) { $0.finances.accounts = [fund(.cash, 100_000)] }
    let cash = book.finances.accounts[0].id
    after(&book) { $0.plan.schedules = [schedule(40_000, into: cash)] }
    let old = book.plan.schedules[0]
    // February is paid early, then the whole series moves two days.
    after(&book) { $0.plan.clearCash(old, date: day(2, 10)) }
    var next = old
    next.rule.start = day(1, 12)
    after(&book) { precondition($0.plan.saveSchedule(next) != nil) }
    let key = book.plan.schedules[0].key(day(2, 12))
    precondition(book.plan.cleared == [key] && book.plan.renamedPayments == nil)
    precondition(book.finances.accounts[0].balance == 140_000)
    precondition(book.finances.transfers?.map(\.id) == [key])
    var removed = book
    after(&book) { $0.plan.undoCash(key) }
    precondition(book.finances.accounts[0].balance == 100_000)

    // Removing the series keeps what was paid, and undoing that still works.
    after(&removed) { $0.plan.removeSchedule($0.plan.schedules[0].id) }
    precondition(removed.finances.accounts[0].balance == 140_000)
    precondition(removed.plan.currentChecking == 160_000 && removed.plan.cleared.count == 1)
    after(&removed) { $0.plan.undoCash($0.plan.cleared.first!) }
    precondition(removed.finances.accounts[0].balance == 100_000)
    precondition(removed.plan.currentChecking == 200_000)

    // An edit writes down what the bank settled. That moves no money, whether or not the
    // savings balance already had it.
    for counted in [true, false] {
      var bank = linked([])
      after(&bank) { $0.finances.accounts = [fund(.cash, 100_000)] }
      let id = bank.finances.accounts[0].id
      after(&bank) { $0.plan.schedules = [schedule(40_000, into: counted ? id : nil)] }
      post(&bank, "a", -40_000, day(1, 10), checking: 160_000)
      if !counted { after(&bank) { $0.plan.schedules[0].saveTo = id } }
      let balance = counted ? 140_000 : 100_000
      precondition(bank.finances.accounts[0].balance == balance)
      let series = bank.plan.schedules[0].id
      after(&bank) {
        precondition(
          $0.plan.changeLater(series, from: day(2, 10), date: day(2, 12), amount: -50_000) != nil)
      }
      precondition(bank.plan.feed.checkingMatches.count == 1)
      precondition(bank.finances.accounts[0].balance == balance, "Counted \(counted)")
      post(&bank, "b", -50_000, day(2, 12), checking: 110_000)
      precondition(bank.finances.accounts[0].balance == balance + 50_000)
    }
  }

  // Money only moves between checking and savings, so what you have never changes,
  // whatever happens to the schedule.
  static func randomTransfers() {
    struct Dice: RandomNumberGenerator {
      var state: UInt64
      mutating func next() -> UInt64 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return state ^ (state >> 29)
      }
    }
    for seed in 0..<150 {
      var dice = Dice(state: UInt64(seed) &* 7_919 &+ 3)
      var book = start(day(1, 1))
      after(&book) { $0.finances.accounts = [fund(.cash, 100_000)] }
      let cash = book.finances.accounts[0].id
      after(&book) {
        $0.plan.schedules = [
          schedule(40_000, .biweekly, from: day(1, 8), into: cash, name: "One"),
          schedule(9_900, .once, from: day(1, 9), into: cash, name: "Two"),
        ]
      }
      var log = [String]()
      for _ in 0..<25 {
        guard
          let series = book.plan.schedules.filter({ $0.alone != true }).randomElement(using: &dice)
        else { break }
        let open = book.plan.open(series, book.plan.paymentStatus).prefix(4)
        let item = open.randomElement(using: &dice)
        let choice = Int.random(in: 0..<9, using: &dice)
        let shift = Int.random(in: -3...3, using: &dice)
        let amount = -100 * Int.random(in: 1...900, using: &dice)
        log.append(
          "\(choice) \(series.rule.name) \(item?.original.brief ?? "-") \(shift) \(amount)")
        after(&book) { book in
          switch choice {
          case 0, 1: if let item { book.plan.clearCash(series, date: item.original) }
          case 2:
            if let key = book.plan.cleared.sorted().randomElement(using: &dice) {
              book.plan.undoCash(key)
            }
          case 3:
            if let item {
              _ = book.plan.changeOccurrence(
                series.id, on: item.original, date: item.date.plus(shift), amount: amount)
            }
          case 4:
            if let item {
              _ = book.plan.changeLater(
                series.id, from: item.original, date: item.original.plus(shift), amount: amount)
            }
          case 5:
            var edited = series
            edited.rule.amount = amount
            if let item { edited.rule.start = item.original.plus(shift) }
            edited.rule.frequency = [.weekly, .biweekly, .monthly, .once].randomElement(
              using: &dice)!
            _ = book.plan.saveSchedule(edited)
          case 6: if shift == 0 { book.plan.removeSchedule(series.id) }
          case 7: if let item { book.plan.skipCash(series, date: item.original) }
          default: book.plan.advance(to: book.plan.today.plus(abs(shift) * 2))
          }
        }
        let worth = book.plan.currentChecking + book.finances.accounts[0].balance
        precondition(worth == 300_000, "Seed \(seed): \(worth)\n" + log.joined(separator: "\n"))
      }
    }
  }

  // Undo and clear must agree on both sides of a transfer, whatever happened between.
  static func reconnects() throws {
    func worth(_ book: BudgetBook) -> Int { book.finances.summary(book.plan, owner: nil).worth }
    var book = linked([])
    after(&book) { $0.finances.accounts = [fund(.cash, 100_000)] }
    after(&book) { $0.plan.schedules = [schedule(40_000, into: $0.finances.accounts[0].id)] }
    let opening = worth(book)
    let key = book.plan.schedules[0].key(day(1, 10))
    func clear(_ book: inout BudgetBook) {
      after(&book) { $0.plan.clearCash($0.plan.schedules[0], date: day(1, 10)) }
    }
    func undo(_ book: inout BudgetBook, _ other: String? = nil) {
      after(&book) { $0.plan.undoCash(other ?? key) }
    }
    after(&book) { $0.plan.advance(to: day(1, 10)) }
    clear(&book)
    post(&book, "a", -40_000, day(1, 10), checking: 160_000)
    precondition(book.finances.accounts[0].balance == 140_000 && worth(book) == opening)

    // Disconnecting moves nothing. Undo then returns the money to checking, so it
    // has to leave savings, even though the bank's entry is still in the list.
    after(&book) { $0.plan.unlinkBank() }
    precondition(book.finances.accounts[0].balance == 140_000 && worth(book) == opening)
    undo(&book)
    precondition(book.plan.currentChecking == 200_000)
    precondition(book.finances.accounts[0].balance == 100_000 && worth(book) == opening)
    clear(&book)
    precondition(book.finances.accounts[0].balance == 140_000 && worth(book) == opening)

    // The same after editing the balance, a backup and a restore.
    after(&book) { $0.finances.accounts[0].balance = 150_000 }
    let backup = try BudgetBackup(book: book)
    book = try BudgetBackup.open(backup.file, code: backup.code)
    precondition(book.finances.accounts[0].balance == 150_000 && worth(book) == opening + 10_000)
    undo(&book)
    precondition(book.finances.accounts[0].balance == 110_000 && worth(book) == opening + 10_000)
    clear(&book)
    precondition(book.finances.accounts[0].balance == 150_000 && worth(book) == opening + 10_000)

    // Connecting again brings the same entry back. It is still one transfer.
    after(&book) {
      $0.plan.feed.id = UUID()
      $0.plan.feed.linked = true
      $0.plan.feed.accounts = [bank("check", "Harbor · Checking", 160_000, day(1, 10))]
      precondition($0.plan.mapBank(["check": .checking]))
    }
    post(&book, "a", -40_000, day(1, 11), checking: 160_000)
    precondition(book.finances.accounts[0].balance == 150_000 && worth(book) == opening + 10_000)
    precondition(book.finances.transfers?.count == 1)

    // A transfer the bank settled by itself stays put through a disconnect and later edits.
    var quiet = linked([])
    after(&quiet) { $0.finances.accounts = [fund(.cash, 100_000)] }
    after(&quiet) { $0.plan.schedules = [schedule(40_000, into: $0.finances.accounts[0].id)] }
    post(&quiet, "a", -40_000, day(1, 11), checking: 160_000)
    after(&quiet) { $0.plan.unlinkBank() }
    after(&quiet) { $0.plan.schedules[0].rule.amount = -45_000 }
    after(&quiet) { $0.plan.advance(to: day(1, 20)) }
    precondition(quiet.finances.accounts[0].balance == 140_000 && worth(quiet) == opening)
    precondition(quiet.plan.overdueCash.isEmpty)

    // Renamed after the bank took it, so it looks unpaid. Marking it cleared and taking
    // that back can't move the money a second time.
    var again = linked([])
    after(&again) { $0.finances.accounts = [fund(.cash, 100_000)] }
    after(&again) { $0.plan.schedules = [schedule(40_000, into: $0.finances.accounts[0].id)] }
    post(&again, "a", -40_000, day(1, 11), checking: 160_000)
    after(&again) { $0.plan.unlinkBank() }
    after(&again) {
      $0.plan.schedules[0].rule.name = "Emergency"
      $0.plan.schedules[0].rule.amount = -45_000
    }
    clear(&again)
    precondition(again.plan.currentChecking == 160_000)
    precondition(again.finances.accounts[0].balance == 140_000 && worth(again) == opening)
    undo(&again, again.plan.schedules[0].key(day(1, 10)))
    precondition(again.plan.currentChecking == 160_000)
    precondition(again.finances.accounts[0].balance == 140_000 && worth(again) == opening)

    // Undone, changed and cleared for more while disconnected. The bank's amount wins
    // once it supplies checking again.
    var more = linked([])
    after(&more) { $0.finances.accounts = [fund(.cash, 100_000)] }
    after(&more) { $0.plan.schedules = [schedule(40_000, into: $0.finances.accounts[0].id)] }
    after(&more) { $0.plan.advance(to: day(1, 10)) }
    clear(&more)
    post(&more, "a", -40_000, day(1, 10), checking: 160_000)
    after(&more) { $0.plan.unlinkBank() }
    undo(&more, more.plan.schedules[0].key(day(1, 10)))
    after(&more) {
      $0.plan.schedules[0].rule.name = "Emergency"
      $0.plan.schedules[0].rule.amount = -45_000
    }
    clear(&more)
    precondition(more.finances.accounts[0].balance == 145_000 && worth(more) == opening)
    after(&more) {
      $0.plan.feed.id = UUID()
      $0.plan.feed.linked = true
      $0.plan.feed.accounts = [bank("check", "Harbor · Checking", 160_000, day(1, 10))]
      precondition($0.plan.mapBank(["check": .checking]))
    }
    precondition(more.finances.accounts[0].balance == 140_000 && worth(more) == opening)

    // Someone matched the entry, disconnected, then removed the match.
    var matched = linked([])
    after(&matched) { $0.finances.accounts = [fund(.cash, 100_000)] }
    after(&matched) {
      $0.plan.schedules = [
        schedule(40_000, into: $0.finances.accounts[0].id, name: "Rainy day")
      ]
    }
    after(&matched) { $0.plan.advance(to: day(1, 9)) }
    let row = BankTransaction(
      id: "t", account: "check", date: day(1, 9), name: "ONLINE XFER 8841", amount: -41_000,
      pending: false)
    after(&matched) { $0.plan.receiveTransactions([row], for: .checking) }
    let option = matched.plan.bankOccurrences(for: row)[0]
    after(&matched) { precondition($0.plan.matchChecking("t", occurrence: option)) }
    after(&matched) { $0.plan.unlinkBank() }
    precondition(matched.finances.accounts[0].balance == 141_000)
    after(&matched) { precondition($0.plan.matchChecking("t", occurrence: nil)) }
    precondition(matched.finances.accounts[0].balance == 100_000)

    // The bank supplied savings when the payment cleared, so nothing was added for it.
    // Undoing and clearing again after a disconnect must not add it either.
    var supplied = linked([bank("save", "Harbor · Savings", 140_000)], roles: ["save": .savings])
    supplied.settleSavings(after: nil)
    after(&supplied) { $0.plan.schedules = [schedule(40_000, into: $0.finances.accounts[0].id)] }
    after(&supplied) { $0.plan.advance(to: day(1, 10)) }
    clear(&supplied)
    after(&supplied) { $0.plan.unlinkBank() }
    let held = worth(supplied)
    after(&supplied) { $0.plan.undoCash($0.plan.schedules[0].key(day(1, 10))) }
    clear(&supplied)
    precondition(supplied.finances.accounts[0].balance == 140_000 && worth(supplied) == held)
    precondition(supplied.finances.transfers?.map(\.amount) == [0])
    _ = try BudgetBackup(book: supplied)
    // The next payment is new money and moves as usual.
    after(&supplied) { $0.plan.clearCash($0.plan.schedules[0], date: day(2, 10)) }
    precondition(supplied.finances.accounts[0].balance == 180_000 && worth(supplied) == held)
  }

  static func bankAccounts() {
    let savings = bank("save", "Harbor · Savings", 525_000)
    let roth = bank("roth", "Harbor · Roth IRA", 900_000)
    let broken = bank("bad", "Harbor · Reserve", 0, issue: "Check the connection.")
    let roles: [String: BankPreference] = ["save": .savings, "roth": .investment, "bad": .savings]
    var book = linked([savings, roth, broken], roles: roles)
    book.settleSavings(after: nil)
    precondition(book.finances.accounts.map(\.name) == ["Savings", "Roth IRA"])
    precondition(book.finances.accounts.map(\.kind) == [.cash, .retirement])
    precondition(book.finances.accounts.allSatisfy { book.plan.feed.supplies($0) })
    let s = book.finances.summary(book.plan, owner: nil)
    precondition(s.saved == 1_425_000 && s.worth == 1_625_000 && book.plan.checking == 200_000)

    // A refresh updates the balance and its date, and never adds a copy.
    after(&book) {
      $0.plan.advance(to: day(1, 6))
      $0.plan.feed.accounts[1] = bank("save", "Harbor · Savings", 530_000, day(1, 6))
    }
    precondition(book.finances.accounts.count == 2 && book.finances.accounts[0].balance == 530_000)
    precondition(book.finances.accounts[0].bankUpdated == day(1, 6))
    let id = book.finances.accounts[0].id
    precondition(book.finances.points(for: id).map(\.source) == [.start, .bank])
    // An older report is ignored, and a missing account keeps its last balance.
    after(&book) { $0.plan.feed.accounts[1] = savings }
    precondition(book.finances.accounts[0].balance == 530_000)
    after(&book) { $0.plan.feed.accounts.remove(at: 1) }
    precondition(book.finances.accounts[0].balance == 530_000 && book.finances.accounts.count == 2)

    // Disconnect, then connect again: the same two accounts pick up where they left off.
    after(&book) { $0.plan.unlinkBank() }
    precondition(book.finances.accounts.map(\.balance) == [530_000, 900_000])
    precondition(!book.plan.feed.supplies(book.finances.accounts[0]))
    after(&book) { $0.finances.accounts[0].balance = 540_000 }
    after(&book) {
      $0.plan.feed.id = UUID()
      $0.plan.feed.linked = true
      $0.plan.feed.accounts = [bank("save", "Harbor · Savings", 555_000, day(1, 8)), roth]
      $0.plan.feed.setPreferences(roles)
    }
    precondition(book.finances.accounts.map(\.balance) == [555_000, 900_000])
    precondition(book.finances.accounts[0].id == id)

    // Deleting a linked account sticks. Choosing its type again brings it back.
    after(&book) { $0.finances.accounts.remove(at: 1) }
    after(&book) { $0.plan.feed.lastSync = day(1, 9) }
    precondition(book.finances.accounts.count == 1 && book.finances.leftOut == ["roth"])
    precondition(book.finances.hiddenBanks(book.plan.feed).map(\.id) == ["roth"])
    after(&book) { $0.plan.feed.setPreferences(["save": .savings, "roth": .skip]) }
    after(&book) { $0.plan.feed.setPreferences(["save": .savings, "roth": .investment]) }
    precondition(book.finances.accounts.count == 2 && book.finances.leftOut?.isEmpty == true)
    // Turning off updates keeps the total, and the account isn't added again.
    after(&book) { $0.finances.accounts[0].stopBankUpdates() }
    after(&book) { $0.plan.feed.lastSync = day(1, 11) }
    precondition(book.finances.accounts.map(\.value) == [555_000, 900_000])
    precondition(book.finances.accounts[0].bankAccount == nil)
    precondition(book.finances.leftOut == ["save"])

    // Moving a bank account to checking takes it out of savings, so it counts once.
    book = linked([savings], roles: ["save": .savings])
    book.settleSavings(after: nil)
    let worth = book.finances.summary(book.plan, owner: nil).worth
    var moved = book
    after(&moved) { precondition($0.plan.mapBank(["check": .checking, "save": .checking])) }
    precondition(moved.finances.accounts.isEmpty && moved.plan.checking == 725_000)
    precondition(moved.finances.summary(moved.plan, owner: nil).worth == worth)
    after(&book) { $0.finances.accounts[0].target = 1_000_000 }
    after(&book) { precondition($0.plan.mapBank(["check": .checking, "save": .checking])) }
    precondition(book.finances.accounts.map(\.value) == [0] && book.finances.accounts[0].target > 0)
    precondition(book.finances.summary(book.plan, owner: nil).worth == worth)

    // An account already on the page could be the same money. Ask first.
    book = linked([savings], roles: ["save": .savings])
    book.finances.accounts = [fund(.market, 7), fund(.cash, 500_000)]
    book.finances.accounts[1].name = "savings"
    book.finances.accounts.insert(
      Account(name: "Emergency", owner: 0, kind: .cash, balance: 9), at: 1)
    book.settleSavings(after: nil)
    precondition(book.finances.accounts.count == 3)
    let offer = book.finances.bankOffers(book.plan.feed)[0]
    precondition(offer.matches.map(\.name) == ["savings", "Emergency"])
    var added = book
    after(&added) { $0.finances.track(offer.bank, as: offer.role, $0.plan.feed) }
    precondition(added.finances.accounts.last?.name == "Harbor · Savings", "Names stay distinct")
    after(&added) { $0.finances.track(offer.bank, as: offer.role, $0.plan.feed) }
    precondition(added.finances.accounts.count == 4)
    var kept = book
    after(&kept) { $0.finances.leaveOut(offer.id) }
    precondition(kept.finances.bankOffers(kept.plan.feed).isEmpty)
    after(&book) {
      $0.finances.track(offer.bank, as: offer.role, linking: offer.matches[0].id, $0.plan.feed)
    }
    precondition(book.finances.accounts.count == 3 && book.finances.accounts[2].balance == 525_000)
    precondition(book.finances.bankOffers(book.plan.feed).isEmpty)

    // A bank total already includes the holdings someone listed.
    var fundBook = linked([roth], roles: ["roth": .investment])
    fundBook.finances.accounts = [
      Account(
        name: "Roth IRA", owner: 0, kind: .retirement, balance: 100,
        holdings: [Holding(symbol: "VT", units: 1_000_000, price: 50_000)])
    ]
    fundBook.settleSavings(after: nil)
    let mine = fundBook.finances.accounts[0].id
    after(&fundBook) { $0.finances.track(roth, as: .investment, linking: mine, $0.plan.feed) }
    precondition(fundBook.finances.accounts[0].value == 900_000)
    after(&fundBook) { $0.finances.accounts[0].stopBankUpdates() }
    precondition(fundBook.finances.accounts[0].value == 900_000)

    // Setup knows which bank account a transfer goes to. It becomes the destination.
    book = linked([savings], roles: ["save": .savings])
    book.plan.schedules = [schedule(40_000)]
    book.plan.schedules[0].saveToBank = "save"
    book.settleSavings(after: nil)
    precondition(book.plan.schedules[0].saveTo == book.finances.accounts[0].id)
    precondition(book.plan.schedules[0].saveToBank == nil)
    precondition(
      book.finances.contributions(to: book.finances.accounts[0], book.plan).monthly == 40_000)
  }

  // Adding everything at once leaves out accounts that are probably here already.
  static func familiarAccounts() {
    var book = linked(
      [
        bank("b1", "Harbor · Rainy Day Savings", 510_000), bank("b2", "Harbor · Travel", 80_000),
        bank("b3", "Harbor · Tax", 30_000),
      ], roles: ["b1": .savings, "b2": .savings, "b3": .savings])
    book.finances.accounts = [fund(.cash, 500_000)]
    book.finances.accounts[0].name = "Emergency"
    book.settleSavings(after: nil)
    func familiar() -> [Bool] { book.finances.bankOffers(book.plan.feed).map(\.familiar) }
    // Another name for nearly the same amount. The page can't be sure, so it asks.
    precondition(book.finances.bankOffers(book.plan.feed).allSatisfy { $0.likely == nil })
    precondition(familiar() == [true, false, false])
    // An overdrawn account isn't the one with that much in it. It could be the overdrawn one.
    let rainy = book.plan.feed.accounts[1]
    book.plan.feed.accounts[1] = bank("b1", "Harbor · Rainy Day Savings", -510_000)
    precondition(familiar() == [false, false, false])
    book.finances.accounts[0].balance = -500_000
    precondition(familiar() == [true, false, false])
    book.plan.feed.accounts[1] = rainy
    // An old balance with part of the same name.
    book.finances.accounts[0].name = "Travel fund"
    book.finances.accounts[0].balance = 5_000
    precondition(familiar() == [false, true, false])
    // Investments aren't savings, whatever they hold.
    book.finances.accounts[0].kind = .market
    precondition(familiar() == [false, false, false])
  }

  // Bank accounts are linked, added or left out only when someone says so.
  static func oneBankEach() {
    let first = bank("b1", "Harbor · Savings", 500_000)
    let second = bank("b2", "Harbor · Savings", 300_000)
    // Updates were turned off and the balance typed since. Later saves leave it alone.
    var book = linked([first], roles: ["b1": .savings])
    book.settleSavings(after: nil)
    after(&book) { $0.finances.accounts[0].stopBankUpdates() }
    after(&book) { $0.finances.accounts[0].balance = 600_000 }
    after(&book) {
      $0.plan.feed.setPreferences(["b1": .savings])
      precondition($0.plan.mapBank($0.plan.feed.mapping))
      $0.plan.feed.lastSync = day(1, 9)
    }
    precondition(book.finances.accounts.map(\.balance) == [600_000])
    precondition(book.finances.leftOut == ["b1"])
    // Showing it again asks first, because it could be the account that's already here.
    after(&book) { $0.finances.bringBack("b1") }
    precondition(book.finances.accounts.map(\.balance) == [600_000])
    precondition(book.finances.bankOffers(book.plan.feed).map(\.id) == ["b1"])
    // With nothing it could be, it comes straight back.
    after(&book) { $0.finances.leaveOut("b1") }
    after(&book) { $0.finances.accounts = [] }
    precondition(book.finances.accounts.isEmpty)
    after(&book) { $0.finances.bringBack("b1") }
    precondition(book.finances.accounts.map(\.balance) == [500_000])

    // Two bank accounts can't both be the one account with a goal.
    book = linked([first, second], roles: ["b1": .savings, "b2": .savings])
    book.finances.accounts = [fund(.cash, 500_000)]
    book.finances.accounts[0].target = 1_000_000
    let goal = book.finances.accounts[0].id
    book.settleSavings(after: nil)
    precondition(book.finances.bankOffers(book.plan.feed).count == 2)
    precondition(book.finances.bankOffers(book.plan.feed).allSatisfy { $0.likely?.id == goal })
    book.finances.accounts[0].name = "Emergency fund"
    precondition(book.finances.bankOffers(book.plan.feed).allSatisfy { $0.likely == nil })
    after(&book) {
      let feed = $0.plan.feed
      precondition($0.finances.track(first, as: .savings, linking: goal, feed))
      precondition(!$0.finances.track(second, as: .savings, linking: goal, feed))
      precondition(!$0.finances.track(second, as: .savings, linking: UUID(), feed))
    }
    func held() -> Bool {
      book.finances.accounts.map(\.balance) == [500_000]
        && book.finances.accounts[0].bankAccount == "b1" && book.finances.accounts[0].target > 0
        && book.finances.bankOffers(book.plan.feed).map(\.id) == ["b2"]
    }
    precondition(held(), "The other one still waits for an answer")
    after(&book) { $0.plan.feed.lastSync = day(1, 9) }
    after(&book) { $0.plan.minimumChecking = 5 }
    precondition(held())
    // A connection problem doesn't make the account free to take.
    after(&book) {
      $0.plan.feed.accounts[1].issue = "Check the connection."
      let feed = $0.plan.feed
      precondition(!$0.finances.track(second, as: .savings, linking: goal, feed))
    }
    after(&book) {
      let feed = $0.plan.feed
      precondition($0.finances.track(second, as: .savings, feed))
    }
    precondition(book.finances.accounts.map(\.balance) == [500_000, 300_000])
  }

  // A date this month or earlier, and accounts below zero.
  static func lateGoals() {
    var book = BudgetBook.personal(on: day(12, 18))
    var account = Account(name: "Trip", owner: 0, kind: .cash, balance: 599_000, target: 600_000)
    account.yearlyReturn = 850
    func outlook() -> GoalOutlook { book.finances.goal(account, book.plan) }
    for date in [day(12, 18).plus(-30), day(12, 25)] {
      for balance in [599_000, 100_000, -50_000] {
        account.balance = balance
        account.targetDate = date
        precondition(outlook().status == .behind && outlook().needed == 600_000 - balance)
      }
    }
    // The amount it asks for is enough, and a cent less isn't, from any starting point.
    account.target = 500_000
    for (rate, balance) in [(850, -500_000), (-500, 10_000), (0, -1), (2_000, -20_000)] {
      for months in [1, 12, 37] {
        account.yearlyReturn = rate
        account.balance = balance
        account.targetDate = cal.date(byAdding: .month, value: months, to: day(12, 18))
        account.contribution = nil
        let needed = outlook().needed!
        account.contribution = needed
        precondition(outlook().status == .onTrack, "\(rate) \(balance) \(months)")
        account.contribution = needed - 1
        precondition(outlook().status == .behind, "\(rate) \(balance) \(months)")
      }
    }
    // One-time payments count toward it.
    account = Account(name: "Trip", owner: 0, kind: .cash, balance: 0, target: 120_000)
    account.targetDate = cal.date(byAdding: .month, value: 6, to: day(12, 18))
    book.plan.schedules = [schedule(60_000, .once, from: day(12, 20), into: account.id)]
    precondition(outlook().needed == 10_000)
    // Deposits stop at the age someone chose, here and in the forecast.
    book.plan.schedules = []
    book.finances.profiles = [0: Profile(age: 59, stop: 60)]
    account = Account(name: "Trip", owner: 0, kind: .cash, balance: 0, target: 240_000)
    account.targetDate = cal.date(byAdding: .month, value: 24, to: day(12, 18))
    account.contribution = 10_000
    book.finances.accounts = [account]
    precondition(book.finances.outlook(book.plan, owner: nil, months: 24).balances[24] == 120_000)
    precondition(outlook().status == .behind && outlook().arrival == nil)
    precondition(outlook().needed == 20_000 && outlook().stops == 12)
    account.contribution = 20_000
    precondition(outlook().status == .onTrack && outlook().arrival == 12)
    account.contribution = nil
    precondition(outlook().needed == 20_000 && outlook().stops == 12, "Say why it's so much")
    precondition(centsOrZero("  ") == 0 && centsOrZero("") == 0 && centsOrZero("abc") == nil)
    precondition(centsOrZero("-250") == -25_000)
  }

  static func assumptions() {
    var book = start()
    book.finances.accounts = [fund(.cash, 1_000_000)]
    book.finances.rate = 850
    func text(_ scope: SavingsScope) -> String {
      book.finances.assumption(book.plan, owner: nil, scope: scope)
    }
    precondition(!text(.investments).contains("8.5%") && !text(.everything).contains("8.5%"))
    // Retirement deposits grow too, even before there's an investment account.
    book.finances.profiles = [0: Profile(age: 40, stop: 60, monthly: 50_000)]
    precondition(
      text(.investments)
        == "Assumes investments return 8.5% a year. This is an estimate, not a promise.")
    precondition(text(.everything).contains("8.5%") && !text(.savings).contains("8.5%"))
    book.finances.accounts.append(fund(.market, 1))
    book.finances.accounts[1].yearlyReturn = 400
    precondition(text(.everything).contains("each investment’s own return, or 8.5%"))
  }

  static func goals() {
    var book = BudgetBook.personal(on: day(12, 18))
    var account = Account(name: "Trip", owner: 0, kind: .cash, balance: 100_000, target: 600_000)
    func outlook() -> GoalOutlook { book.finances.goal(account, book.plan) }
    precondition(outlook().status == .noPace && outlook().arrival == nil)
    account.contribution = 40_000
    precondition(outlook().status == .going && outlook().arrival == 13)
    // Payments that end too soon fall short. That isn't about the age in Retirement.
    account.contribution = nil
    book.finances.accounts = [account]
    book.plan.schedules = [schedule(50_000, from: day(1, 15), into: account.id)]
    book.plan.schedules[0].rule.until = day(6, 15)
    for profile in [Profile(), Profile(age: 40, stop: 60)] {
      book.finances.profiles = [0: profile]
      precondition(outlook().status == .short && outlook().stops == nil && outlook().ends)
    }
    // Without an age, deposits never stop.
    book.finances.profiles = [0: Profile()]
    book.finances.accounts[0].contribution = 10_000
    book.plan.schedules = []
    precondition(book.finances.savingMonths(0) == .max)
    precondition(book.finances.outlook(book.plan, owner: nil, months: 372).added[372] == 3_720_000)
    book.finances = BudgetBook.personal(on: day(12, 18)).finances
    account.contribution = 40_000
    // $5,000 in twelve months is $416.67, rounded up to the cent so it's enough.
    account.targetDate = cal.date(from: DateComponents(year: 2027, month: 12, day: 1))
    precondition(
      outlook()
        == GoalOutlook(monthly: 40_000, arrival: 13, due: 12, needed: 41_667, status: .behind))
    account.contribution = 41_667
    precondition(outlook().status == .onTrack && outlook().arrival == 12)
    account.contribution = 41_666
    precondition(outlook().status == .behind)
    // The amount it asks for always works, with interest too.
    for rate in [0, 137, 400, 850] {
      for (cents, months) in [(1, 1), (99_999, 7), (12_345_678, 59)] {
        account.yearlyReturn = rate
        account.target = account.balance + cents
        account.targetDate = cal.date(byAdding: .month, value: months, to: day(12, 18))
        account.contribution = nil
        account.contribution = outlook().needed
        precondition(outlook().status != .behind, "\(rate) \(cents) \(months)")
      }
    }
    account.yearlyReturn = nil
    account.target = 600_000
    // A date that has passed asks for the whole gap.
    account.targetDate = day(12, 1).plus(-60)
    account.contribution = 40_000
    precondition(outlook().status == .behind && outlook().needed == 500_000)
    account.balance = 600_000
    precondition(outlook().status == .funded)
    // Schedules set the pace.
    account.balance = 100_000
    account.targetDate = nil
    book.plan.schedules = [schedule(50_000, from: day(12, 20), into: account.id)]
    precondition(outlook().monthly == 50_000 && outlook().arrival == 10)
    account.target = 0
    precondition(outlook().status == .funded && account.gap == 0)
  }

  static func sentences() {
    var f = start().finances
    f.accounts = [fund(.cash, 2_000_000)]
    f.accounts[0].contribution = 40_000
    func text(_ month: Int) -> String {
      f.outlook(nil, owner: nil, months: 120).sentence(
        at: month, when: "In 5 years", who: "you add")
    }
    precondition(text(60) == "In 5 years: about $44,000. You add $24,000.")
    f.accounts[0].yearlyReturn = 400
    precondition(text(60) == "In 5 years: about $50,900. You add $24,000 and growth adds $6,890.")
    f.accounts[0].contribution = nil
    f.accounts[0].yearlyReturn = nil
    precondition(
      text(60) == "In 5 years: about $20,000. Add a monthly amount to an account to see it grow.")
    f.accounts[0].kind = .market
    f.rate = -100
    f.cost = 100_000
    f.eventYear = 1
    precondition(
      text(12)
        == "In 5 years: about $18,800. Losses take away $200 and a one-time cost takes $1,000.")
    precondition(4_954_759_44.about == 495_000_000 && 12_345.about == 12_300 && 99.about == 100)
  }

  static func sample() {
    let book = BudgetBook.demo
    let plain = Finances()
    // The sample gains a past and monthly amounts. None of its totals move.
    let s = book.finances.summary(book.plan, owner: nil)
    precondition(s.worth == 21_668_000 && s.saved == 12_813_000)
    precondition(s.worth == plain.summary(book.plan, owner: nil).worth)
    precondition(book.plan.schedules.allSatisfy { $0.saveTo == nil })
    precondition(plain.history == nil && plain.accounts.allSatisfy { $0.contribution == nil })
    let line = book.finances.timeline(owner: nil, scope: .everything, today: snapshot)
    precondition(line.count == 19 && line.last?.cents == s.saved && line[0].cents < s.saved)
    precondition(
      book.finances.change(owner: nil, scope: .everything, today: snapshot)!.since == nil)
    var again = book
    precondition(!again.settleSavings(after: nil), "The sample starts settled")
  }

  // Save, reopen, back up and restore everything above.
  static func saved() throws {
    var book = linked(
      [bank("save", "Harbor · Savings", 525_000)], roles: ["save": .savings])
    book.finances.accounts = [fund(.market, 100_000)]
    after(&book) { $0.plan.feed.lastSync = day(1, 4) }
    precondition(book.finances.accounts.count == 2)
    after(&book) {
      $0.plan.schedules = [schedule(40_000, into: $0.finances.accounts[0].id)]
      $0.finances.accounts[0].contribution = 100
      $0.finances.accounts[0].yearlyReturn = 700
      $0.finances.accounts[0].targetDate = day(6, 1)
      $0.finances.leaveOut("other")
    }
    after(&book) { $0.plan.clearCash($0.plan.schedules[0], date: day(1, 10)) }
    precondition(book.finances.transfers?.count == 1)
    let copy = try PropertyListDecoder().decode(
      BudgetBook.self, from: PropertyListEncoder().encode(book))
    precondition(
      copy.finances.history == book.finances.history
        && copy.finances.transfers == book.finances.transfers
        && copy.finances.leftOut == ["other"] && copy.plan.schedules[0].saveTo != nil)

    let backup = try BudgetBackup(book: book)
    var restored = try BudgetBackup.open(backup.file, code: backup.code)
    precondition(!restored.plan.feed.linked && restored.finances.accounts.count == 2)
    precondition(restored.finances.accounts.map(\.value) == book.finances.accounts.map(\.value))
    precondition(restored.finances.history == book.finances.history)
    // Undo still works after a restore, and reconnecting finds the same account.
    after(&restored) { $0.plan.undoCash($0.plan.schedules[0].key(day(1, 10))) }
    precondition(restored.finances.accounts[0].balance == 100_000)
    after(&restored) {
      $0.plan.feed.linked = true
      $0.plan.feed.accounts = [bank("save", "Harbor · Savings", 600_000, day(1, 12))]
      $0.plan.feed.setPreferences(["save": .savings])
    }
    precondition(restored.finances.accounts.map(\.value) == [100_000, 600_000])

    // Reject damaged savings data before anything calculates with it.
    let header = Data("BudgetPuffin/1\n".utf8)
    let key = SymmetricKey(data: Data(base64Encoded: backup.code)!)
    let sound = try BudgetBackup.open(backup.file, code: backup.code)
    func opens(_ change: (inout BudgetBook) -> Void) throws -> Bool {
      var bad = sound
      change(&bad)
      let box = try AES.GCM.seal(JSONEncoder().encode(bad), using: key, authenticating: header)
      return (try? BudgetBackup.open(header + box.combined!, code: backup.code)) != nil
    }
    let intact = try opens { _ in }
    let overdrawn = try opens { $0.finances.accounts[1].balance = -2_500 }
    precondition(intact && overdrawn)
    let changes: [(inout BudgetBook) -> Void] = [
      { $0.finances.accounts[0].balance = .max }, { $0.finances.accounts[0].contribution = -1 },
      { $0.finances.accounts[0].yearlyReturn = 9_999 },
      { $0.finances.accounts[0].targetDate = .distantFuture },
      { $0.finances.accounts[0].bankAccount = $0.finances.accounts[1].bankAccount },
      { $0.finances.accounts[0].bankAccount = "" },
      { $0.finances.history?[0].account = UUID() }, { $0.finances.history?[0].cents = .min },
      { $0.finances.history = $0.finances.history.map { $0 + [$0[0]] } },
      { $0.finances.history?[0].day = .distantPast },
      { $0.finances.transfers?[0].account = UUID() }, { $0.finances.transfers?[0].amount = .max },
      { $0.finances.transfers = $0.finances.transfers.map { $0 + [$0[0]] } },
      { $0.plan.schedules[0].saveTo = UUID() }, { $0.finances.leftOut = [""] },
    ]
    for (i, change) in changes.enumerated() {
      let accepted = try opens(change)
      precondition(!accepted, "Damaged data \(i) should not open")
    }

    // A budget from before any of this starts its history with today's balances.
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .appendingPathComponent("Fixtures/budget-0.5.0.plist")
    var old = try PropertyListDecoder().decode(BudgetBook.self, from: Data(contentsOf: url))
    precondition(old.finances.history == nil)
    let worth = old.finances.summary(old.plan, owner: nil).worth
    precondition(old.settleSavings(after: old))
    precondition(old.finances.history?.count == old.finances.accounts.count)
    precondition(old.finances.history?.allSatisfy { $0.source == .start } == true)
    precondition(old.finances.summary(old.plan, owner: nil).worth == worth)
    precondition(!old.settleSavings(after: old))
    _ = try BudgetBackup(book: old)
  }
}
