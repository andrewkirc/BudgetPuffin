// SPDX-License-Identifier: MPL-2.0
import CryptoKit
import Foundation

@main struct LiveChecks {
  static func main() throws {
    let date = cal.date(from: DateComponents(year: 2028, month: 2, day: 28))!
    var book = BudgetBook.personal(on: date)
    var p = book.plan
    precondition(!p.isDemo && p.today == date && p.days.count == 2)
    precondition(p.spent == 0 && p.tab == 0 && p.schedules.isEmpty && p.rules.isEmpty)
    precondition(book.ledgers.isEmpty && book.finances.summary(p, owner: nil).worth == 0)
    precondition(book.finances.home.schedule.isEmpty && book.finances.profiles.count == 1)
    p.cap = 200_000
    p.checking = 150_000
    p.setHousehold(p.members + [Member(id: 1, name: "Alex")])
    p.paymentDay[.marriott] = 31
    precondition(p.nextPayment(for: .marriott) == date.plus(1))
    var dinner = p.newCharge(on: .marriott, name: "Dinner", amount: 8000, pending: true)
    precondition(dinner.purchaseDate == date && dinner.dueDate == date.plus(1))
    precondition(dinner.mine == 4000)
    dinner.items = [ReceiptItem(name: "Pasta", cents: 8000)]
    p.charges.append(dinner)
    precondition(p.spent == 4000 && p.posted(.marriott) == 0)
    p.charges[0].post(9600)
    p.settlements.append(Settlement(date: date, member: 1, amount: 2000))
    precondition(p.tab == 2800 && p.charges[0].items.count == 2)
    precondition(p.currentChecking == 152_000)
    p.rules = [Rule(name: "Market", amount: 20000, start: date, frequency: .weekly, until: p.limit)]
    let reserve = p.bookings[0]
    let before = p.remaining
    p.charges.append(p.newCharge(name: "Market", amount: 18650, match: reserve.key))
    precondition(p.remaining == before + 1350 && p.bookings.isEmpty)
    let after = p.remaining
    p.payments.append(CardPayment(card: .chase, amount: 18650, date: date, fromChecking: true))
    precondition(p.posted(.chase) == 0 && p.remaining == after && p.currentChecking == 133350)
    precondition(p.daily.last?.balance == -50000 && p.remaining > 0)
    p.includeUnspent = false
    precondition(p.daily.last?.balance == 126550)
    let rent = CashSchedule(rule: Rule(name: "Rent", amount: -20000, start: date, until: p.limit))
    p.schedules = [rent]
    let withRent = p.daily.last!.balance
    p.clearCash(rent, date: date)
    p.clearCash(rent, date: date)
    precondition(p.daily.last?.balance == withRent && p.currentChecking == 113350)
    p.schedules.removeAll()
    precondition(p.currentChecking == 113350)
    p.undoCash(rent.key(date))
    precondition(p.currentChecking == 133350)
    p.feed.linked = true
    p.feed.mapping["bank-1"] = .checking
    p.cardBalances[.marriott] = 25000
    precondition(
      p.currentChecking == p.checking && p.posted(.marriott) == 25000 && p.remaining == after)
    p.advance(to: date.plus(2))
    precondition(p.days.count == 31 && p.periodStart == p.today && p.spent == 0)
    precondition(p.bookings.count == 4 && p.tab == 2800 && p.posted(.chase) == 0)
    p.monthly = false
    p.advance(to: p.end.plus(3))
    precondition(p.days.isEmpty && p.average == 0 && !p.daily.isEmpty)
    p.buffer = 12345
    book.plan = p
    book.finances.reconcile(p.members.map(\.id))
    book.finances.accounts = [Account(name: "My savings", owner: 0, kind: .cash, balance: 50000)]
    book.ledgers = [Ledger(name: "My trip", kind: .travel, people: p.members)]
    try testStore(book)
    var aging = Plan.personal(on: date)
    aging.checking = 100000
    aging.schedules = [
      CashSchedule(rule: Rule(name: "Rent", amount: -120000, start: date, until: date)),
      CashSchedule(rule: Rule(name: "Pay", amount: 40000, start: date, until: date)),
    ]
    aging.advance(to: date.plus(1))
    precondition(aging.overdueCash.count == 2 && aging.daily.last?.balance == -20000)
    aging.clearCash(aging.schedules[0], date: date)
    precondition(aging.currentChecking == -20000 && aging.daily.last?.balance == -20000)
    aging.clearCash(aging.schedules[1], date: date)
    precondition(aging.overdueCash.isEmpty && aging.currentChecking == 20000)
    aging.setHousehold(aging.members + [Member(id: 1, name: "Alex")])
    var returned = aging.newCharge(on: .marriott, name: "Shoes", amount: 10000)
    returned.dueDate = date
    aging.charges = [returned]
    precondition(aging.refund(returned.id))
    precondition(aging.receivables.isEmpty && aging.daily.last?.balance == 20000)
    aging.settlements = [Settlement(date: date, member: 1, amount: 5000)]
    precondition(aging.receivables.first?.amount == -5000 && aging.daily.last?.balance == 20000)
    aging.settlements.append(Settlement(date: date, member: 1, amount: -5000))
    precondition(aging.tab == 0 && aging.currentChecking == 20000 && aging.receivables.isEmpty)
    print("Live periods, month-end payments, reconciliation, encrypted restart and recovery passed")
  }

  static func testStore(_ book: BudgetBook) throws {
    let dir = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let key = SymmetricKey(size: .bits256)
    func store() -> BudgetStore { BudgetStore(folder: dir) { _ in key } }
    let original = store()
    try original.save(book)
    let file = dir.appendingPathComponent("budget.sealed")
    let bytes = try Data(contentsOf: file)
    precondition(bytes.range(of: Data("My savings".utf8)) == nil)
    let reader = store()
    var loaded = try reader.open()
    precondition(loaded.plan.feed.id == book.plan.feed.id && loaded.plan.buffer == 0)
    precondition(
      loaded.plan.members == book.plan.members && loaded.plan.charges == book.plan.charges)
    precondition(
      loaded.finances.accounts[0].balance == 50000 && loaded.ledgers[0].name == "My trip")
    precondition(loaded.plan.cardBalances[.marriott] == 25000 && loaded.plan.payments.count == 1)
    loaded.plan.cap += 1234
    try reader.save(loaded)
    do {
      try original.save(book)
      fatalError("Overwrote a newer save")
    } catch StoreError.changedElsewhere {}
    do {
      try reader.save(.demo)
      fatalError("Persisted demo")
    } catch StoreError.invalidData {}
    let locked = BudgetStore(folder: dir) { create in
      precondition(!create)
      throw StoreError.cannotUnlock
    }
    do {
      _ = try locked.open()
      fatalError("Opened locked book")
    } catch StoreError.cannotUnlock {}
    try Data(bytes.dropLast(5)).write(to: file)
    do {
      _ = try reader.open()
      fatalError("Accepted corrupted file")
    } catch {}
    let recover = try store().recover()
    precondition(recover.plan.cap == book.plan.cap)
  }
}
