// SPDX-License-Identifier: MPL-2.0
import Foundation
import SwiftUI

// Savings and investments through real setup and refresh code, with fixtures only.
extension FeedChecks {
  @MainActor static func verifySavingsLinks() async throws {
    actor Vault: BankCredentials {
      var items = [UUID: String]()
      func save(_ value: String, for id: UUID) { items[id] = value }
      func read(_ id: UUID) throws -> String {
        guard let value = items[id] else { throw BankFailure.missing }
        return value
      }
      func remove(_ id: UUID) { items[id] = nil }
    }
    final class Bridge: @unchecked Sendable { var json = "" }
    @MainActor final class Book {
      var value = BudgetBook.personal(on: snapshot)
      func update(_ change: (inout BudgetBook) -> Void) {
        let before = value
        change(&value)
        value.settleSavings(after: before)
      }
      var plan: Binding<Plan> {
        Binding(get: { self.value.plan }, set: { next in self.update { $0.plan = next } })
      }
    }
    // Refresh uses the real clock, so these balances are dated from today.
    let clock = Date()
    func fixture(savings: String, roth: String, hours: Int = 0) -> String {
      let stamp = Int(clock.timeIntervalSince1970) - 7200 + hours * 60
      let rows = [62, 32, 2].map { days in
        let posted = stamp - days * 86400
        return (
          "{\"id\":\"c\(days)\",\"description\":\"Harbor autosave\",\"amount\":\"-250\",\"posted\":\(posted)}",
          "{\"id\":\"s\(days)\",\"description\":\"Deposit\",\"amount\":\"250\",\"posted\":\(posted)}"
        )
      }
      return """
        {"errlist":[],"connections":[{"conn_id":"h","name":"Harbor"}],"accounts":[
        {"conn_id":"h","id":"c","currency":"USD","name":"Checking","balance":"1200",
         "balance-date":\(stamp),"transactions":[\(rows.map(\.0).joined(separator: ","))]},
        {"conn_id":"h","id":"s","currency":"USD","name":"Online Savings","balance":"\(savings)",
         "balance-date":\(stamp),"transactions":[\(rows.map(\.1).joined(separator: ","))]},
        {"conn_id":"h","id":"r","currency":"USD","name":"Roth IRA","balance":"\(roth)",
         "balance-date":\(stamp),"transactions":[]}]}
        """
    }
    let bridge = Bridge()
    let client = SimpleFIN { request in
      request.httpMethod == "POST" ? (Data(access.utf8), 200) : (Data(bridge.json.utf8), 200)
    }
    let vault = Vault()
    func connect(_ book: Book) async throws {
      let setup = BankSetupModel(client: client, vault: vault)
      setup.start(book.value.plan, updating: true)
      await setup.discover(token: token, now: clock)
      setup.acceptSuggestions()
      var ready: Plan?
      await setup.review(now: clock) { plan, history, transfers in
        var plan = plan
        plan.applyReviewedPayments(plan.paymentSuggestions(from: history, savings: transfers))
        ready = plan
      }
      guard let ready else { preconditionFailure(setup.problem ?? "Review failed") }
      book.update { $0.plan = ready }
    }

    bridge.json = fixture(savings: "5250.00", roth: "9000.00")
    let book = Book()
    book.value = .personal(on: clock)
    try await connect(book)
    func balances() -> [String: Int] {
      Dictionary(uniqueKeysWithValues: book.value.finances.accounts.map { ($0.name, $0.value) })
    }
    // Marking the accounts puts their balances on the page. Checking is unchanged.
    precondition(balances() == ["Online Savings": 525_000, "Roth IRA": 900_000])
    precondition(book.value.finances.accounts.map(\.kind) == [.cash, .retirement])
    precondition(book.value.plan.checking == 120_000 && book.value.plan.cards == [.primary])
    precondition(book.value.plan.feed.mapping.count == 1 && book.value.plan.charges.isEmpty)
    let savings = book.value.finances.accounts[0]
    // The transfer setup found now has a destination, so the forecast knows about it.
    let schedule = book.value.plan.schedules.first { $0.rule.amount == -25_000 }
    precondition(schedule?.saveTo == savings.id && schedule?.saveToBank == nil)
    precondition(
      book.value.finances.contributions(to: savings, book.value.plan).monthly == 25_000)

    // A refresh updates both balances without adding accounts.
    let connection = BankConnection(client: client, vault: vault)
    var notice = ""
    func refresh() async {
      connection.refresh(
        plan: book.plan, notice: Binding(get: { notice }, set: { notice = $0 }))
      while connection.busy { await Task.yield() }
    }
    bridge.json = fixture(savings: "5500.00", roth: "8900.10", hours: 1)
    await refresh()
    precondition(balances() == ["Online Savings": 550_000, "Roth IRA": 890_010], notice)
    precondition(book.value.plan.checking == 120_000)
    precondition(book.value.finances.transfers?.isEmpty != false, "The bank balance is the truth")

    // Disconnect keeps the last balances. A new token finds the same accounts.
    connection.disconnect(
      plan: book.plan, notice: Binding(get: { notice }, set: { notice = $0 }))
    while connection.busy { await Task.yield() }
    precondition(!book.value.plan.feed.linked && balances()["Online Savings"] == 550_000)
    bridge.json = fixture(savings: "5600.00", roth: "9100.00", hours: 2)
    try await connect(book)
    precondition(balances() == ["Online Savings": 560_000, "Roth IRA": 910_000])
    precondition(book.value.finances.accounts[0].id == savings.id)

    // A new budget that already lists savings by hand is asked, not given a duplicate.
    let manual = Book()
    manual.value = .personal(on: clock)
    manual.update {
      $0.finances.accounts = [
        Account(name: "Online savings", owner: 0, kind: .cash, balance: 500_000)
      ]
    }
    try await connect(manual)
    precondition(manual.value.finances.accounts.map(\.kind) == [.cash, .retirement])
    precondition(manual.value.finances.accounts[0].balance == 500_000)
    let offers = manual.value.finances.bankOffers(manual.value.plan.feed)
    precondition(offers.count == 1 && offers[0].matches.first?.name == "Online savings")
    precondition(manual.value.plan.schedules.contains { $0.saveToBank == offers[0].id })
    manual.update {
      $0.finances.track(
        offers[0].bank, as: offers[0].role, linking: offers[0].matches[0].id, $0.plan.feed)
    }
    precondition(manual.value.finances.accounts.count == 2)
    precondition(manual.value.finances.accounts[0].balance == 560_000)
    precondition(
      manual.value.plan.schedules.contains { $0.saveTo == manual.value.finances.accounts[0].id })

    // Loans and holdings, from the first setup through a refresh and a disconnect.
    func loans(owed: String, home: String, holdings: String, hours: Int = 0) -> String {
      let stamp = Int(clock.timeIntervalSince1970) - 7200 + hours * 60
      func paid(_ id: String, _ text: String, _ amount: String) -> String {
        [62, 32, 2].map {
          "{\"id\":\"\(id)\($0)\",\"description\":\"\(text)\",\"amount\":\"\(amount)\",\"posted\":\(stamp - $0 * 86400)}"
        }.joined(separator: ",")
      }
      return """
        {"errlist":[],"connections":[{"conn_id":"h","name":"Harbor"}],"accounts":[
        {"conn_id":"h","id":"c","currency":"USD","name":"Checking (0001)","balance":"1200",
         "balance-date":\(stamp),"holdings":[],"transactions":[\(paid("c", "SAMPLE MOTORS PMT", "-350"))]},
        {"conn_id":"h","id":"a","currency":"USD","name":"Truck Loan (0002)","balance":"\(owed)",
         "balance-date":\(stamp),"holdings":[],"transactions":[\(paid("a", "Payment received", "350"))]},
        {"conn_id":"h","id":"m","currency":"USD","name":"HOME LOAN (0003)","balance":"\(home)",
         "balance-date":\(stamp),"holdings":[],"transactions":[]},
        {"conn_id":"h","id":"r","currency":"USD","name":"Roth IRA (0004)","balance":"9000",
         "balance-date":\(stamp),"transactions":[],"holdings":[\(holdings)]}]}
        """
    }
    let fund =
      "{\"symbol\":\"AAA\",\"description\":\"Sample Fund\",\"shares\":\"2\",\"market_value\":\"8950.125\"}"
    bridge.json = loans(owed: "-9000.00", home: "-200000.00", holdings: fund)
    let owing = Book()
    owing.value = .personal(on: clock)
    try await connect(owing)
    func f() -> Finances { owing.value.finances }
    precondition(f().home.loan.amount == 20_000_000 && f().home.loan.payment == 0)
    precondition(f().debts.map(\.name) == ["Truck Loan"] && f().debts[0].amount == 900_000)
    precondition(f().debts[0].payment == 35_000 && f().debts[0].rate == nil)
    let bill = owing.value.plan.schedules.first { $0.rule.amount == -35_000 }
    precondition(bill != nil && f().debts[0].bill == bill?.id)
    precondition(f().accounts.map(\.name) == ["Roth IRA"] && f().accounts[0].value == 900_000)
    precondition(f().accounts[0].holdingLines.map(\.cents) == [895_013, 4_987])
    precondition(
      f().summary(owing.value.plan, owner: nil).worth == 120_000 + 900_000 - 900_000 - 20_000_000)
    bridge.json = loans(owed: "-8650.00", home: "-199500.00", holdings: fund, hours: 1)
    connection.refresh(plan: owing.plan, notice: Binding(get: { notice }, set: { notice = $0 }))
    while connection.busy { await Task.yield() }
    precondition(f().home.loan.amount == 19_950_000 && f().debts.map(\.amount) == [865_000], notice)
    precondition(owing.value.plan.charges.isEmpty && f().accounts[0].bankHoldings?.count == 1)
    // Changing accounts keeps both when this reply leaves out holdings and loan payments.
    bridge.json = bridge.json.replacingOccurrences(of: "\"holdings\":[\(fund)]", with: "\"extra\":{}")
      .replacingOccurrences(of: "\"amount\":\"350\"", with: "\"amount\":\"-350\"")
    let manage = BankSetupModel(client: client, vault: vault)
    manage.start(owing.value.plan, updating: true)
    await manage.discover(now: clock)
    var managed: Plan?
    await manage.review(now: clock) { plan, _, _ in managed = plan }
    let kept = managed?.feed.accounts ?? []
    precondition(kept.count == 4, manage.problem ?? "")
    precondition(kept.compactMap(\.holdings).contains { $0.count == 1 })
    precondition(kept.compactMap(\.loanPayment) == [35_000])
    connection.disconnect(plan: owing.plan, notice: Binding(get: { notice }, set: { notice = $0 }))
    while connection.busy { await Task.yield() }
    precondition(f().home.loan.amount == 19_950_000 && f().debts.map(\.amount) == [865_000])
    precondition(f().debts[0].bill == bill?.id)
  }
}
