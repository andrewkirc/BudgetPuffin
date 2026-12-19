// SPDX-License-Identifier: MPL-2.0
import SwiftUI

private actor MemoryVault: BankCredentials {
  var item: String?
  func save(_ value: String, for id: UUID) { item = value }
  func read(_ id: UUID) throws -> String {
    guard let item else { throw BankFailure.missing }
    return item
  }
  func remove(_ id: UUID) { item = nil }
}

private final class TestBook {
  var value = Plan.personal(on: snapshot)
  var plan: Binding<Plan> { Binding(get: { self.value }, set: { self.value = $0 }) }
}

@main struct FeedChecks {
  static let now = snapshot.addingTimeInterval(12 * 3600)
  static let claim = "https://beta-bridge.simplefin.org/simplefin/claim/FIXTURE-01"
  static let token = Data(claim.utf8).base64EncodedString()
  static let access = "https://fixture:fake%3Asecret@beta-bridge.simplefin.org/simplefin"
  static let timestamp = Int(now.timeIntervalSince1970)
  static let json = """
    {"errlist":[],"connections":[{"conn_id":"x","name":"Sample"}],
    "accounts":[
      {"conn_id":"x","id":"1","currency":"USD","name":"Charge card",
       "balance":"-80.01","available-balance":"400.25","balance-date":\(timestamp),
       "transactions":[{"id":"123","description":"Dinner","amount":"-80.00",
       "pending":true,"posted":0,"transacted_at":\(timestamp)}]},
      {"conn_id":"y","id":"1","currency":"USD","name":"Checking","balance":"500.00",
       "balance-date":\(timestamp),"transactions":[{"id":"123","description":"Deposit",
       "amount":"80","posted":\(timestamp)}]},
      {"conn_id":"y","id":"2","currency":"EUR","name":"Euro","balance":"10",
       "balance-date":\(timestamp),"transactions":[]}
    ]}
    """
  static let range = DateInterval(start: snapshot.plus(-5), end: now)
  static let client = SimpleFIN { req in
    if req.httpMethod == "POST" { return (Data(access.utf8), 200) }
    return (Data(json.utf8), 200)
  }

  static func main() async throws {
    try await verifyProtocol()
    try await verifyMapping()
    verifyReconciliation()
    verifyManualPostingMatch()
    try verifyLateActivity()
    try verifyReviewSplits()
    try verifyAppleCard()
    try await verifyCoordinator()
    print("SimpleFIN, reconciliation and Apple Card CSV fixtures passed")
    if CommandLine.arguments.contains("--demo") { try await publicDemo() }
  }

  static func verifyProtocol() async throws {
    precondition(bankCents("-123.4500") == -12345 && bankCents("0.01") == 1)
    for bad in ["", "1.001", "12.1.1", "1e3", "123.", ".09", "99999999999", "3,409.00"] {
      precondition(bankCents(bad) == nil)
    }
    let post = try SimpleFIN.claimRequest(" \n" + token)
    precondition(post.httpMethod == "POST" && post.httpBody?.isEmpty == true)
    precondition(post.url?.absoluteString == claim)
    for url in [
      "http://bridge.simplefin.org/simplefin/claim/token", claim + "?foo",
      claim + "#fragment", claim + "/..", claim + "%2F",
      "https://fake@bridge.simplefin.org/simplefin/claim/123",
      "https://bridge.simplefin.org.example.org/simplefin/claim/123",
    ] {
      precondition((try? SimpleFIN.claimRequest(Data(url.utf8).base64EncodedString())) == nil)
    }
    let key = try await client.claim(token)
    let request = try SimpleFIN.accountRequest(key, window: range)
    precondition(request.url?.user == nil && request.url?.password == nil)
    precondition(
      request.value(forHTTPHeaderField: "Authorization") == "Basic "
        + Data("fixture:fake:secret".utf8).base64EncodedString())
    let url = request.url!.absoluteString
    precondition(
      url.contains("/accounts?version=2&pending=1&start-date=") && url.contains("&end-date="))
    precondition((try? SimpleFIN.accountRequest(access + "?x", window: nil)) == nil)
    precondition(
      (try? SimpleFIN.accountRequest(
        access.replacingOccurrences(of: "https", with: "http"), window: nil)) == nil)
    precondition(
      (try? SimpleFIN.accountRequest(access, window: DateInterval(start: now.plus(-91), end: now)))
        == nil)
    for (status, error) in [
      (401, BankFailure.revoked), (403, .revoked), (402, .subscription), (429, .limit),
      (500, .network), (302, .network),
    ] {
      let mock = SimpleFIN { _ in (Data(), status) }
      do {
        _ = try await mock.accounts(key, window: nil, now: now)
        preconditionFailure()
      } catch let actual as BankFailure { precondition(actual == error) }
      do {
        _ = try await mock.claim(token)
        preconditionFailure()
      } catch let actual as BankFailure { precondition(actual == .claim) }
    }
    let bad = SimpleFIN { _ in (Data("wrong".utf8), 200) }
    do {
      _ = try await bad.accounts(key, window: range, now: now)
      preconditionFailure()
    } catch let actual as BankFailure { precondition(actual == .response) }
    let partial = json.replacingOccurrences(
      of: "\"errlist\":[]",
      with: """
        "errlist":[{"code":"con.auth","msg":"<script>secret</script>","conn_id":"x"}]
        """)
    let mock = SimpleFIN { _ in (Data(partial.utf8), 200) }
    let batch = try await mock.accounts(key, window: range, now: now)
    precondition(batch.accounts[0].issue != nil && batch.accounts[1].issue == nil)
    precondition(batch.transactions.count == 1 && batch.issue?.contains("secret") == false)
  }

  static func verifyMapping() async throws {
    var p = Plan.personal(on: now)
    p.feed.linked = true
    let batch = try await client.accounts(access, window: range, now: now)
    let card = batch.accounts[0].id
    let cash = batch.accounts[1].id
    precondition(card != cash && batch.transactions[0].id != batch.transactions[1].id)
    p.receiveBank(batch, window: nil, now: now)
    precondition(p.charges.isEmpty && p.checking == 0)
    precondition(!p.mapBank([cash: .checking, card: .checking]))
    precondition(!p.mapBank([batch.accounts[2].id: .checking]))
    precondition(p.mapBank([card: .card(.marriott), cash: .checking]))
    p.receiveBank(batch, window: range, now: now)
    precondition(
      p.currentChecking == 50000 && p.posted(.marriott) == 8001 && p.pending(.marriott) == 8000)
    precondition(p.feed.checkingLinked && p.feed.linkedCards == [.marriott])
    precondition(p.feed.accounts[0].available == 40025 && p.feed.accounts[0].observedPending)
    let data = try JSONEncoder().encode(p)
    let text = String(decoding: data, as: UTF8.self)
    precondition(!text.contains("secret") && !text.contains(token))
    let id = p.feed.id
    p = try JSONDecoder().decode(Plan.self, from: data)
    precondition(id == p.feed.id)
    p.receiveBank(batch, window: range, now: now)
    precondition(p.charges.count == 1 && p.feed.checkingTransactions.count == 1)
    let schedule = CashSchedule(rule: Rule(name: "Deposit", amount: 8000, start: snapshot))
    p.schedules = [schedule]
    let tx = p.feed.checkingTransactions[0]
    let item = p.bankOccurrences(for: tx)[0]
    precondition(p.matchChecking(tx.id, occurrence: item))
    precondition(p.currentChecking == 50000 && p.cleared.contains(schedule.key(snapshot)))
    precondition(!p.matchChecking(tx.id, occurrence: item))
    precondition(p.matchChecking(tx.id, occurrence: nil) && p.cleared.isEmpty)
    var missing = batch
    missing.accounts.removeFirst()
    p.receiveBank(missing, window: range, now: now)
    precondition(p.feed.issue != nil && p.posted(.marriott) == 8001 && p.charges.count == 1)
    p.unlinkBank()
    precondition(!p.feed.linked && p.posted(.marriott) == 8001 && p.currentChecking == 50000)
    p.feed.linked = true
    p.receiveBank(batch, window: nil, now: now)
    precondition(p.mapBank([card: .card(.marriott), cash: .checking]))
    p.receiveBank(batch, window: range, now: now)
    precondition(p.charges.count == 1)
    let start = now.plus(-360)
    var requests = 0
    while let query = p.feed.window(start: start, now: now, history: requests > 0) {
      precondition(query.duration < 90 * 86400 && requests < 8)
      p.receiveBank(batch, window: query, now: now)
      requests += 1
    }
    precondition(requests > 3 && p.feed.accounts[0].since == start)
    p.feed.attempts = [now.plus(-1)]
    precondition(p.feed.canRefresh(automatically: true, now: now))
    p.feed.attempts = [now]
    precondition(!p.feed.canRefresh(automatically: true, now: now))
    p.feed.attempts = Array(repeating: now, count: 24)
    precondition(!p.feed.canRefresh(automatically: false, now: now))
  }

  static func verifyReconciliation() {
    var p = Plan.personal(on: now)
    p.members = Member.sample
    p.cardSplits[.marriott] = p.everyone
    let target = BankDestination.card(.marriott)
    func row(_ id: String, _ cents: Int, _ pending: Bool = false) -> BankTransaction {
      BankTransaction(
        id: id, account: "a", date: snapshot, name: "Bistro", amount: cents, pending: pending)
    }
    var original = p.newCharge(on: .marriott, name: "Bistro", amount: 8000, pending: true)
    original.items = [ReceiptItem(name: "Food", cents: 8000)]
    original.overrideShare = Split(people: [0, 1], otherPercent: 38)
    original.match = "reservation"
    p.charges = [original]
    p.receiveTransactions([row("x", -8000, true)], for: target)
    precondition(p.feed.reviewCount == 1 && p.resolveBank("x", as: .link(original.id)))
    p.cardSplits = [:]
    p.receiveTransactions([row("x", -9600)], for: target)
    precondition(
      p.charges.count == 1 && p.charges[0].id == original.id && p.charges[0].items.count == 2)
    precondition(
      !p.charges[0].pending && p.charges[0].amount == 9600 && p.charges[0].match == "reservation")
    precondition(p.charges[0].overrideShare == original.overrideShare)
    p.receiveTransactions([row("x", -8000, true), row("credit", 9600)], for: target)
    precondition(!p.charges[0].pending && p.feed.reviewCount == 1)
    precondition(p.resolveBank("credit", as: .link(original.id)))
    precondition(p.spent == 0 && p.tab == 0 && p.charges[0].reversalOf == original.id)
    p.receiveTransactions([row("payment", 12000)], for: target)
    precondition(
      p.resolveBank("payment", as: .payment(nil)) && p.payments.count == 1 && p.spent == 0)
    p.receiveTransactions([row("hold", -1000, true), row("posted", -1100)], for: target)
    precondition(p.feed.reviewCount == 1 && p.resolveBank("posted", as: .link(p.charges[0].id)))
    precondition(p.pending(.marriott) == 0 && p.charges[0].amount == 1100)
    p.rules = [Rule(name: "Bistro", amount: 1300, start: snapshot)]
    p.receiveTransactions([row("meal", -1200)], for: target)
    precondition(p.feed.reviewCount == 1 && !p.resolveBank("meal", as: .add, reserve: "wrong"))
    precondition(p.resolveBank("meal", as: .add, reserve: p.bookings[0].key) && p.planned == 0)
    p.removeActivity(p.charges[0].id)
    p.receiveTransactions([row("meal", -1200)], for: target)
    precondition(p.planned == 1300)
    var other = Plan.personal(on: now)
    other.feed.linked = true
    let account = BankAccount(
      id: "a", name: "Issuer", currency: "USD", balance: 0, available: nil, updated: now)
    other.feed.accounts = [account]
    precondition(other.mapBank(["a": target]))
    other.receiveTransactions([row("lost", -1100, true)], for: target)
    other.receiveBank(BankBatch(accounts: [account], transactions: []), window: range, now: now)
    precondition(other.pending(.marriott) == 1100)
    let later = now.plus(8)
    let fresh = BankAccount(
      id: "a", name: "Issuer", currency: "USD", balance: 0, available: nil, updated: later)
    let interval = other.feed.window(start: snapshot, now: later)!
    other.receiveBank(BankBatch(accounts: [fresh], transactions: []), window: interval, now: later)
    precondition(other.pending(.marriott) == 0)
    other.receiveTransactions([row("lost", -1100)], for: target)
    precondition(other.feed.reviewCount == 1 && other.resolveBank("lost", as: .add))
    precondition(other.charges[0].amount == 1100)
    other.receiveTransactions([row("pending-credit", 300, true)], for: target)
    precondition(other.feed.reviewCount == 0)
    other.receiveTransactions([row("pending-credit", 300)], for: target)
    precondition(other.feed.reviewCount == 1 && other.resolveBank("pending-credit", as: .ignore))
    precondition(other.feed.skippedEntries.first?.id == "pending-credit")
    other.receiveTransactions([row("old-month", -1200, true)], for: target)
    other.advance(to: day(1, 1))
    precondition(other.feed.window(start: other.periodStart, now: other.today)!.start <= snapshot)
    other.receiveTransactions([row("new-month", -1400)], for: target)
    let id = other.charges.first(where: { $0.pending })!.id
    precondition(other.resolveBank("new-month", as: .link(id)))
    precondition(other.pending(.marriott) == 0 && other.spent == 0)
  }

  static func verifyManualPostingMatch() {
    var p = Plan.personal(on: now)
    p.feed.linked = true
    let card = BankAccount(
      id: "a", name: "Issuer", currency: "USD", balance: 0, available: nil, updated: now)
    p.feed.accounts = [card]
    let destination = BankDestination.card(.chase)
    precondition(p.mapBank(["a": destination]))
    let original = p.newCharge(on: .chase, name: "Market", amount: 5000)
    p.charges = [original]
    func row(_ id: String, pending: Bool) -> BankTransaction {
      BankTransaction(
        id: id, account: "a", date: snapshot, name: "Market", amount: -5000, pending: pending)
    }
    p.receiveTransactions([row("bank", pending: true)], for: destination)
    precondition(p.resolveBank("bank", as: .link(original.id)))
    precondition(p.pending(.chase) == 5000 && p.posted(.chase) == 0 && p.spent == 5000)
    precondition(
      p.liveFlows.contains { $0.name == "Chase · estimated payment" && $0.amount == -5000 })
    let posted = BankAccount(
      id: "a", name: "Issuer", currency: "USD", balance: -5000, available: nil, updated: now)
    p.receiveBank(
      BankBatch(accounts: [posted], transactions: [row("bank", pending: false)]),
      window: range, now: now)
    precondition(p.pending(.chase) == 0 && p.posted(.chase) == 5000 && p.spent == 5000)
    p.receiveTransactions([row("late", pending: true)], for: destination)
    precondition(p.resolveBank("late", as: .link(original.id)))
    precondition(p.pending(.chase) == 0 && p.charges.count == 1)
    precondition(
      p.liveFlows.filter { $0.name == "Chase · estimated payment" }.map(\.amount) == [-5000])
  }

  static func verifyLateActivity() throws {
    let prior = day(12, 31)
    let next = day(1, 1)
    let card = BankAccount(
      id: "card", name: "Issuer", currency: "USD", balance: -8000,
      available: nil, updated: prior)
    let cash = BankAccount(
      id: "cash", name: "Checking", currency: "USD", balance: 10000,
      available: nil, updated: prior)
    let both = [card, cash]
    let mapping: [String: BankDestination] = ["card": .card(.marriott), "cash": .checking]
    let late = BankTransaction(
      id: "late", account: "card", date: prior, name: "Hotel",
      amount: -8000, pending: false)
    let deposit = BankTransaction(
      id: "deposit", account: "cash", date: prior, name: "Deposit",
      amount: 10000, pending: false)
    let lateBatch = BankBatch(accounts: both, transactions: [late, deposit])
    var original = Plan.personal(on: prior)
    original.members = Member.sample
    original.cardSplits[.marriott] = original.everyone
    original.feed.linked = true
    original.feed.accounts = both
    precondition(original.mapBank(mapping))
    original.receiveBank(
      BankBatch(accounts: both, transactions: []),
      window: original.feed.window(start: original.periodStart, now: prior), now: prior)
    let saved = try JSONEncoder().encode(original)
    for reconnect in [false, true] {
      var p = try JSONDecoder().decode(Plan.self, from: saved)
      if reconnect { p.unlinkBank() }
      p.advance(to: next)
      if reconnect {
        p.feed.linked = true
        p.receiveBank(BankBatch(accounts: both, transactions: []), window: nil, now: next)
        precondition(p.mapBank(mapping))
      }
      let query = p.feed.window(start: p.periodStart, now: next)!
      precondition(query.start <= prior)
      p.receiveBank(lateBatch, window: query, now: next)
      p.receiveBank(lateBatch, window: query, now: next)
      precondition(p.charges.count == 1 && p.charges[0].purchaseDate == prior)
      precondition(p.periodCharges.isEmpty && p.spent == 0 && p.split == 4000 && p.tab == 4000)
      precondition(p.feed.checkingTransactions.count == 1 && p.currentChecking == 10000)
    }
    // A new January mapping must not pick up December activity from the overlap.
    var fresh = Plan.personal(on: next)
    fresh.feed.linked = true
    fresh.feed.accounts = both
    precondition(fresh.mapBank(mapping))
    fresh.receiveBank(lateBatch, window: fresh.feed.window(start: next, now: next), now: next)
    precondition(fresh.charges.isEmpty && fresh.feed.checkingTransactions.isEmpty)

    // Catch up after a longer gap. The older account's start survives a
    // disconnect, including when another account is mapped for the first time.
    var history = Plan.personal(on: prior)
    history.feed.linked = true
    history.feed.accounts = both
    precondition(history.mapBank(["card": .card(.marriott)]))
    history.unlinkBank()
    let monthsLater = day(5, 7)
    history.advance(to: monthsLater)
    history.feed.linked = true
    history.feed.accounts = both
    precondition(history.mapBank(mapping))
    let recent = history.feed.window(start: history.periodStart, now: monthsLater)!
    precondition(recent.start > prior)
    history.receiveBank(
      BankBatch(accounts: both, transactions: []), window: recent, now: monthsLater)
    let older = history.feed.window(start: history.periodStart, now: monthsLater, history: true)!
    precondition(older.contains(prior))
    history.receiveBank(lateBatch, window: older, now: monthsLater)
    precondition(history.charges.count == 1 && history.feed.checkingTransactions.isEmpty)
    precondition(
      history.feed.window(start: history.periodStart, now: monthsLater, history: true) == nil)
  }

  static func verifyReviewSplits() throws {
    let destination = BankDestination.card(.marriott)
    let incoming = BankTransaction(
      id: "split", account: "a", date: snapshot, name: "Market",
      amount: -5000, pending: false)
    for shared in [false, true] {
      var p = Plan.personal(on: now)
      p.members = Member.sample
      let original = shared ? Split(people: [0, 1], otherPercent: 38) : nil
      p.cardSplits[.marriott] = original
      p.rules = [Rule(name: "Market", amount: 5000, start: snapshot)]
      p.receiveTransactions([incoming], for: destination)
      precondition(p.feed.reviewCount == 1 && p.feed.protectedMembers.contains(1) == shared)
      p.cardSplits[.marriott] = shared ? nil : p.everyone
      p = try JSONDecoder().decode(Plan.self, from: JSONEncoder().encode(p))
      p.receiveTransactions([incoming], for: destination)
      precondition(p.resolveBank("split", as: .add))
      precondition(p.charges[0].cardShare == original && p.split == (shared ? 1900 : 0))
      precondition(p.feed.protectedMembers.isEmpty)
    }
    var reopened = Plan.personal(on: now)
    reopened.members = Member.sample
    reopened.cardSplits[.marriott] = reopened.everyone
    reopened.rules = [Rule(name: "Market", amount: 5000, start: snapshot)]
    reopened.receiveTransactions([incoming], for: destination)
    precondition(reopened.resolveBank("split", as: .ignore))
    reopened.members[1] = Member(id: 1, name: "Someone new")
    reopened.feed.records["split"]?.status = .review
    precondition(!reopened.resolveBank("split", as: .add))
    precondition(reopened.charges.isEmpty && reopened.feed.reviewCount == 1)
  }

  static func verifyAppleCard() throws {
    let header =
      "\u{feff}Transaction Date,Clearing Date,Description,Merchant,Category,Type,Amount (USD),Purchased By\r\n"
    let meal =
      "12/12/2026,12/13/2026,\"FOOD\nSHOP\",\"Sam's, \"\"Cafe\"\"\",Food,Purchase,45.99,Member 1\r\n"
    let payment = "12/14/2026,12/14/2026,Payment,,Other,Payment,-60.00,Member 1\r\n"
    let credit = "12/15/2026,12/15/2026,Return,,Other,Credit,-5.25,Member 1\r\n"
    let file = try AppleStatement(data: Data((header + meal + meal + payment + credit).utf8))
    precondition(file.rows.count == 4 && file.rows[0].name == "Sam's, \"Cafe\"")
    var p = Plan.personal(on: now)
    _ = file.apply(to: &p)
    precondition(p.feed.reviewCount == 2 && p.charges.count == 1 && p.payments.count == 1)
    for review in p.feed.reviews { precondition(p.resolveBank(review.id, as: .add)) }
    precondition(p.charges.count == 3 && p.spent == 8673 && p.posted(.apple) == 2673)
    _ = file.apply(to: &p)
    precondition(file.newRows(in: p).isEmpty && p.charges.count == 3)
    let overlap = try AppleStatement(data: Data((header + credit + meal).utf8))
    precondition(overlap.newRows(in: p).isEmpty)
    for bad in [
      "", "x", "\"broken", meal.replacingOccurrences(of: "45.99", with: "45.999"),
      meal.replacingOccurrences(of: "12/12", with: "02/31"),
      meal.replacingOccurrences(of: "Purchase", with: "Unknown"),
    ] {
      precondition((try? AppleStatement(data: Data((header + bad).utf8))) == nil)
    }
    var demo = Plan.demo
    _ = file.apply(to: &demo)
    precondition(demo.charges.isEmpty)
  }

  @MainActor static func verifyCoordinator() async throws {
    let vault = MemoryVault()
    let liveJSON = json.replacingOccurrences(
      of: String(timestamp), with: String(Int(Date().timeIntervalSince1970)))
    let client = SimpleFIN { req in
      (Data((req.httpMethod == "POST" ? access : liveJSON).utf8), 200)
    }
    let service = BankConnection(client: client, vault: vault)
    let book = TestBook()
    book.value = Plan.personal()
    let note = Binding.constant("")
    func wait() async { while service.busy { await Task.yield() } }
    service.refresh(plan: book.plan, notice: note, token: token)
    await wait()
    let stored = await vault.item
    precondition(stored == access && book.value.feed.linked && book.value.charges.isEmpty)
    precondition(book.value.mapBank([book.value.feed.accounts[0].id: .card(.chase)]))
    service.refresh(plan: book.plan, notice: note)
    await wait()
    precondition(book.value.charges.count == 1)
    let delayed = BankConnection(
      client: SimpleFIN { _ in
        try await Task.sleep(for: .milliseconds(20))
        return (Data(json.utf8), 200)
      }, vault: vault)
    delayed.refresh(plan: book.plan, notice: note)
    try await Task.sleep(for: .milliseconds(2))
    let original = book.value
    book.value = .demo
    while delayed.busy { await Task.yield() }
    precondition(book.value.isDemo && book.value.charges.isEmpty && book.value.feed.issue == nil)
    book.value = original
    service.disconnect(plan: book.plan, notice: note)
    await wait()
    let removed = await vault.item
    precondition(removed == nil && !book.value.feed.linked)
  }

  // Optional check against only the provider's publicly generated DEMO token.
  // No Keychain, credential printing, personal inputs or disk persistence.
  static func publicDemo() async throws {
    let session = URLSession(configuration: .ephemeral)
    defer { session.invalidateAndCancel() }
    var request = URLRequest(url: URL(string: "https://beta-bridge.simplefin.org/info/developers")!)
    request.setValue("BudgetPuffin/1.0", forHTTPHeaderField: "User-Agent")
    let (page, _) = try await session.data(for: request)
    let candidates = String(decoding: page, as: UTF8.self).split {
      !$0.isLetter && !$0.isNumber && !"+/=".contains($0)
    }
    guard
      let candidate = candidates.first(where: {
        let decoded = Data(base64Encoded: String($0)).map { String(decoding: $0, as: UTF8.self) }
        return decoded?.hasPrefix("https://beta-bridge.simplefin.org/simplefin/claim/DEMO-") == true
      })
    else { throw BankFailure.token }
    let service = SimpleFIN()
    let key = try await service.claim(String(candidate))
    let current = Date()
    let discovery = try await service.accounts(key, window: nil, now: current)
    guard !discovery.accounts.isEmpty && discovery.transactions.isEmpty else {
      throw BankFailure.response
    }
    let data = try await service.accounts(
      key, window: DateInterval(start: current.plus(-10), end: current), now: current)
    guard !data.accounts.isEmpty && !data.transactions.isEmpty else { throw BankFailure.response }
    var plan = Plan.personal(on: current)
    plan.feed.linked = true
    plan.receiveBank(discovery, window: nil, now: current)
    let first = data.transactions[0].account
    guard plan.mapBank([first: .checking]) else { throw BankFailure.response }
    let query = DateInterval(start: current.plus(-10), end: current)
    plan.receiveBank(data, window: query, now: current)
    let count = plan.feed.checkingTransactions.count
    plan = try JSONDecoder().decode(Plan.self, from: JSONEncoder().encode(plan))
    plan.receiveBank(data, window: query, now: current)
    guard plan.feed.checkingTransactions.count == count else { throw BankFailure.response }
    print(
      "Bridge public demo passed (\(data.accounts.count) accounts, \(data.transactions.count) transactions)"
    )
  }
}
