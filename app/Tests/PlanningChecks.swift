// SPDX-License-Identifier: MPL-2.0
import Foundation

@main struct Checks {
  static func main() {
    var f = Finances()
    var p = Plan()
    let initial = f.summary(p, owner: nil)
    precondition(
      initial.assets == 51_853_000 && initial.liabilities == 30_185_000
        && initial.worth == 21_668_000)
    precondition(initial.cash == 1_440_000 && initial.invested == 11_513_000)
    precondition(initial.goals.count == 11 && initial.gap(pooled: false) == 6_387_000)
    precondition(initial.pace(12, pooled: false) == 532251)
    precondition(initial.gap(pooled: true) == 6_387_000 - 150000 - 10000)
    precondition(initial.goals.first { $0.name == "Robinhood" }?.value == 900000)
    precondition(f.summary(p, owner: 0).worth + f.summary(p, owner: 1).worth == initial.worth)
    f.accounts[0].locked = 1234
    f.accounts[7].holdings[0].price = 0
    let changed = f.summary(p, owner: nil)
    precondition(
      changed.available == initial.cash - 1234 && changed.worth == initial.worth - 450000)
    f = Finances()
    let before = f.safety(initial, owner: nil)
    precondition(before.cash == 1_080_000 && before.bills == 480000)
    precondition(
      abs(
        before.runway(benefits: false)!
          - (3 + Double(75000) / 445000)) < 0.00001
    )
    let withBenefits = before.runway(benefits: true)!
    precondition(
      abs(withBenefits - Double(1_080_000 + 2_028_000 + 2 * 165000 + 4 * 35000) / 480000) < 0.00001)
    precondition(Safety(cash: 100, people: []).runway(benefits: false) == nil)
    let one = Profile(bills: 10000, weekly: 100, weeks: 1, prepaid: 2000, prepaidMonths: 1)
    precondition(Safety(cash: 17900, people: [one]).runway(benefits: true) == 2)
    precondition(Safety(cash: 0, people: [one]).runway(benefits: false) == 0)
    precondition(Safety(cash: -100, people: [one]).runway(benefits: true) == 0)
    _ = p.sync()
    let pending = f.summary(p, owner: nil)
    precondition(
      pending.worth == initial.worth && f.safety(pending, owner: nil).cash == before.cash - 8000)
    f.modelCards = true
    precondition(f.payoffDebts(p, owner: nil).count == 8)
    _ = p.sync()
    let posted = f.summary(p, owner: nil)
    precondition(
      posted.pending == 0 && posted.worth == initial.worth - 9600
        && f.safety(posted, owner: nil).cash == before.cash - 9600)
    precondition(
      f.payoffDebts(p, owner: nil).reduce(0) { $0 + $1.amount } == posted.loans + posted.cards)
    precondition(f.payoffDebts(p, owner: 1).count == 2)
    f.holdCards = false
    precondition(f.safety(posted, owner: nil).cash == initial.cash)
    let plan = p.planned
    _ = p.sync()
    precondition(p.planned == plan - 20000 && p.remaining == 739200 - 4800 + 1350)
    let prior = p.remaining
    _ = p.sync()
    precondition(p.remaining == prior)
    print("Accounts, targets, reserve coverage, holds and posting passed")
    var loan = Debt(name: "Test", owner: 0, amount: 10_000_000, apr: 600, payment: 59956)
    precondition(loan.payment(for: 360) == 59956)
    let rows = loan.schedule(59956, term: 360)
    precondition(rows.count == 360 && rows[0].interest == 50000 && rows[0].principal == 9956)
    precondition(rows.last?.left == 0 && rows.reduce(0) { $0 + $1.principal } == loan.amount)
    precondition(
      loan.payoff(50000) == nil && loan.payoff(70000)!.interest < loan.payoff(59956)!.interest)
    loan.apr = 0
    loan.amount = 10001
    precondition(loan.payment(for: 10) == 1001 && loan.schedule(1000).last?.principal == 1)
    loan.amount = 0
    precondition(loan.payoff(0)?.months == 0)
    let h = f.home
    precondition(h.equity == 9_000_000 && h.payment == 122800 && h.schedule.count == 315)
    precondition(h.schedule.dropFirst(26 * 12).count == 3 && h.schedule.last?.left == 0)
    precondition(h.equity(at: 27, schedule: h.schedule) == h.projectedValue(27))
    f.second.value = 0
    precondition(f.summary(Plan(), owner: nil).worth == initial.worth)
    f.home.loan.extra = 10000
    precondition(f.home.schedule.count < h.schedule.count)
    print("Payoff, zero APR, final payments, mortgage and scenario isolation passed")
    f = Finances()
    let final = f.projection(owner: nil, rate: 850).last!
    // Independent closed form of the annuities due, followed by portfolio growth.
    // 0.6.0 changed the monthly rate. 8.5% / 12 compounds to 8.84% a year, so every
    // projection ran high. The twelfth root makes a year return exactly 8.5%.
    let r = pow(1.085, 1.0 / 12) - 1
    func fv(_ monthly: Double, _ years: Int) -> Double {
      monthly * (pow(1 + r, Double(years * 12)) - 1) / r * pow(1 + r, Double(1 + (31 - years) * 12))
    }
    let forecast = Double(initial.invested) * pow(1 + r, 372) + fv(100000, 30) + fv(90000, 25)
    // Each account and person is rounded to the cent first, so views add up exactly.
    precondition(abs(final.portfolio - Int(forecast.rounded())) <= f.accounts.count)
    precondition(
      final.real == Int((Double(final.portfolio) / pow(1.025, 31)).rounded())
        && (200_000_000...215_000_000).contains(final.real))
    precondition(
      (0...31).allSatisfy { year in
        [0, 1].reduce(0) { $0 + f.projection(owner: $1, rate: 850)[year].portfolio }
          == f.projection(owner: nil, rate: 850)[year].portfolio
      })
    f.years = 2
    f.inflation = 0
    f.accounts = [Account(name: "Fund", owner: 0, kind: .market, balance: 100000)]
    f.profiles = [
      0: Profile(age: 40, stop: 41, monthly: 1000), 1: Profile(age: 40, stop: 40, monthly: 1000),
    ]
    // $1,000 at 12% is $1,120 after a year. Twelve $10 deposits grow to $127.66.
    precondition(f.projection(owner: nil, rate: 1200)[1].portfolio == 112000 + 12766)
    precondition(f.projection(owner: nil, rate: 0).last?.portfolio == 112000)
    f.cost = 1001
    f.windfall = 100
    f.eventYear = 2
    precondition(f.projection(owner: nil, rate: 0).last?.portfolio == 111099)
    // 0.6.0 also moved one-time money. "In 2 years" arrives after two full years, so
    // the first year is untouched and the money hasn't earned anything yet.
    precondition(f.projection(owner: nil, rate: 0)[1].portfolio == 112000)
    let quiet = f.projection(owner: nil, rate: 1200)
    f.cost = 0
    f.windfall = 0
    precondition(
      quiet[1].portfolio == f.projection(owner: nil, rate: 1200)[1].portfolio
        && quiet[2].portfolio == f.projection(owner: nil, rate: 1200)[2].portfolio - 901)
    f.cost = 1001
    f.windfall = 100
    precondition(
      f.projection(owner: 0, rate: 0).last!.portfolio
        + f.projection(owner: 1, rate: 0).last!.portfolio == 111099)
    f.reconcile([0, 2])
    precondition(
      f.profiles[1] == nil && f.profiles[2]?.monthly == 0 && f.ownership == 100 && f.coOwner == 2)
    f.reconcile([0])
    precondition(f.coOwner == nil && f.debts.count == 2)
    print("Retirement, member changes, stop ages, shared events and inflation passed")
    var trip = Ledger.samples()[0]
    precondition(trip.spent == 26300 && trip.balances == [0: 8400, 1: -8100, 2: -300])
    let fresh = trip.reuse()
    precondition(
      fresh.id != trip.id && fresh.entries.isEmpty && fresh.people == trip.people
        && fresh.budget == trip.budget)
    var wedding = Ledger.samples()[1]
    precondition(wedding.spent == 200000 && wedding.planned == 840000)
    wedding.entries[2].included = true
    precondition(wedding.planned == 915000)
    var estimate = wedding.entries[1]
    estimate.kind = .charge
    wedding.save(estimate)
    precondition(
      wedding.spent == 1_040_000 && wedding.planned == 75000 && wedding.entries.count == 3)
    let family = Ledger.samples()[2]
    precondition(family.balances == [0: 6500, 1: -3500, 2: -3000])
    var refund = trip.newEntry()
    refund.kind = .refund
    refund.name = "Credit"
    refund.amount = 1001
    refund.weights = [0: 0, 1: 100, 2: 50]
    trip.save(refund)
    precondition(trip.spent == 25299 && trip.balances[0] == 7399 && refund.allocation[1] == (-667))
    refund.weights = [:]
    precondition(!refund.valid(trip.ids))
    refund.kind = .transfer
    refund.recipient = refund.payer
    precondition(!refund.valid(trip.ids))
    for var event in [trip, wedding, family] {
      precondition(event.valid && event.balances.values.reduce(0, +) == 0)
      let spending = event.spent
      for transfer in event.suggestions() {
        event.save(transfer)
        event.save(transfer)
      }
      precondition(
        event.suggestions().isEmpty && event.spent == spending
          && event.balances.values.allSatisfy { $0 == 0 })
    }
    for n in 1...500 {
      var group = fresh
      var e = group.newEntry()
      e.name = "Meal"
      e.amount = n
      e.treat = n / 5
      e.exchange = 11000
      e.currency = "EUR"
      e.weights = [0: 100, 1: 50, 2: n]
      group.save(e)
      precondition(e.allocation.values.reduce(0, +) == e.total)
      for payment in group.suggestions() { group.save(payment) }
      precondition(group.balances.values.allSatisfy { $0 == 0 })
    }
    print("Group costs, estimates, refunds, reuse and 500 weighted FX settlements passed")
  }
}
