// SPDX-License-Identifier: MPL-2.0
import SwiftUI

private actor MemoryVault: BankCredentials {
  var item: String?
  private var key: UUID?
  private let cancelOnSave: Bool
  init(cancelOnSave: Bool = false) { self.cancelOnSave = cancelOnSave }
  func save(_ value: String, for id: UUID) {
    key = id
    item = value
    if cancelOnSave { withUnsafeCurrentTask { $0?.cancel() } }
  }
  func read(_ id: UUID) throws -> String {
    guard id == key, let item else { throw BankFailure.missing }
    return item
  }
  func remove(_ id: UUID) { if id == key { item = nil } }
}

// Holds the claim request open so a test can tap again while it runs.
private actor ClaimGate {
  private(set) var claims = 0
  private var waiting: CheckedContinuation<Void, Never>?
  private var open = false
  func enter() async {
    claims += 1
    if !open { await withCheckedContinuation { waiting = $0 } }
  }
  func release() {
    open = true
    waiting?.resume()
    waiting = nil
  }
}

@MainActor private final class TestBook {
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
    try await verifySetup()
    await verifyConnect()
    await verifyCancelledSetup()
    await verifyInvestmentSetup()
    try await verifyLoanSetup()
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
    let future = json.replacingOccurrences(
      of: #""id":"123","description":"Deposit""#,
      with: """
        "id":"future","description":"Later","amount":"100","posted":\(timestamp + 120000)},
        {"id":"123","description":"Deposit"
        """)
    let dated = SimpleFIN { _ in (Data(future.utf8), 200) }
    let current = try await dated.accounts(key, window: range, now: now)
    precondition(current.accounts[1].issue == nil && current.transactions.count == 2)
    precondition(!current.transactions.contains { $0.name == "Later" })
    let upcoming = try await dated.accounts(key, window: range, now: now.plus(2))
    precondition(upcoming.transactions.contains { $0.name == "Later" })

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
    precondition(p.mapBank([card: .card(.primary), cash: .checking]))
    p.receiveBank(batch, window: range, now: now)
    precondition(
      p.currentChecking == 50000 && p.posted(.primary) == 8001 && p.pending(.primary) == 8000)
    precondition(p.feed.checkingLinked && p.feed.linkedCards == [.primary])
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
    precondition(p.feed.issue != nil && p.posted(.primary) == 8001 && p.charges.count == 1)
    p.unlinkBank()
    precondition(!p.feed.linked && p.posted(.primary) == 8001 && p.currentChecking == 50000)
    p.feed.linked = true
    p.receiveBank(batch, window: nil, now: now)
    precondition(p.mapBank([card: .card(.primary), cash: .checking]))
    p.receiveBank(batch, window: range, now: now)
    precondition(p.charges.count == 1)
    let start = now.plus(-360)
    var requests = 0
    while let query = p.feed.window(start: start, now: now, history: requests > 0) {
      precondition(query.duration < 45 * 86400 && requests < 12)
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
    p.cardSplits[.primary] = p.everyone
    let target = BankDestination.card(.primary)
    func row(_ id: String, _ cents: Int, _ pending: Bool = false) -> BankTransaction {
      BankTransaction(
        id: id, account: "a", date: snapshot, name: "Bistro", amount: cents, pending: pending)
    }
    var original = p.newCharge(on: .primary, name: "Bistro", amount: 8000, pending: true)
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
    precondition(p.pending(.primary) == 0 && p.charges[0].amount == 1100)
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
    precondition(other.pending(.primary) == 1100)
    let later = now.plus(8)
    let fresh = BankAccount(
      id: "a", name: "Issuer", currency: "USD", balance: 0, available: nil, updated: later)
    let interval = other.feed.window(start: snapshot, now: later)!
    other.receiveBank(BankBatch(accounts: [fresh], transactions: []), window: interval, now: later)
    precondition(other.pending(.primary) == 0)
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
    precondition(other.pending(.primary) == 0 && other.spent == 0)
  }

  static func verifyManualPostingMatch() {
    var p = Plan.personal(on: now)
    p.feed.linked = true
    let card = BankAccount(
      id: "a", name: "Issuer", currency: "USD", balance: 0, available: nil, updated: now)
    p.feed.accounts = [card]
    let destination = BankDestination.card(.primary)
    precondition(p.mapBank(["a": destination]))
    precondition(p.saveCard(.primary, name: "Everyday") == .primary)
    precondition(p.feed.mapping["a"] == destination)
    let original = p.newCharge(on: .primary, name: "Market", amount: 5000)
    p.charges = [original]
    func row(_ id: String, pending: Bool) -> BankTransaction {
      BankTransaction(
        id: id, account: "a", date: snapshot, name: "Market", amount: -5000, pending: pending)
    }
    p.receiveTransactions([row("bank", pending: true)], for: destination)
    precondition(p.resolveBank("bank", as: .link(original.id)))
    precondition(p.pending(.primary) == 5000 && p.posted(.primary) == 0 && p.spent == 5000)
    precondition(
      p.liveFlows.contains { $0.name == "Everyday · estimated payment" && $0.amount == -5000 })
    let posted = BankAccount(
      id: "a", name: "Issuer", currency: "USD", balance: -5000, available: nil, updated: now)
    p.receiveBank(
      BankBatch(accounts: [posted], transactions: [row("bank", pending: false)]),
      window: range, now: now)
    precondition(p.pending(.primary) == 0 && p.posted(.primary) == 5000 && p.spent == 5000)
    p.receiveTransactions([row("late", pending: true)], for: destination)
    precondition(p.resolveBank("late", as: .link(original.id)))
    precondition(p.pending(.primary) == 0 && p.charges.count == 1)
    precondition(
      p.liveFlows.filter { $0.name == "Everyday · estimated payment" }.map(\.amount) == [-5000])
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
    let mapping: [String: BankDestination] = ["card": .card(.primary), "cash": .checking]
    let late = BankTransaction(
      id: "late", account: "card", date: prior, name: "Hotel",
      amount: -8000, pending: false)
    let deposit = BankTransaction(
      id: "deposit", account: "cash", date: prior, name: "Deposit",
      amount: 10000, pending: false)
    let lateBatch = BankBatch(accounts: both, transactions: [late, deposit])
    var original = Plan.personal(on: prior)
    original.members = Member.sample
    original.cardSplits[.primary] = original.everyone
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
    precondition(history.mapBank(["card": .card(.primary)]))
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
    var pages = 0
    while let older = history.feed.window(
      start: history.periodStart, now: monthsLater, history: true)
    {
      pages += 1
      precondition(older.duration < 45 * 86400 && pages <= 5)
      let page = older.contains(prior) ? lateBatch : BankBatch(accounts: both, transactions: [])
      history.receiveBank(page, window: older, now: monthsLater)
    }
    precondition(history.charges.count == 1 && history.feed.checkingTransactions.isEmpty)
    precondition(
      history.feed.window(start: history.periodStart, now: monthsLater, history: true) == nil)
  }

  static func verifyReviewSplits() throws {
    let destination = BankDestination.card(.primary)
    let incoming = BankTransaction(
      id: "split", account: "a", date: snapshot, name: "Market",
      amount: -5000, pending: false)
    for shared in [false, true] {
      var p = Plan.personal(on: now)
      p.members = Member.sample
      let original = shared ? Split(people: [0, 1], otherPercent: 38) : nil
      p.cardSplits[.primary] = original
      p.rules = [Rule(name: "Market", amount: 5000, start: snapshot)]
      p.receiveTransactions([incoming], for: destination)
      precondition(p.feed.reviewCount == 1 && p.feed.protectedMembers.contains(1) == shared)
      p.cardSplits[.primary] = shared ? nil : p.everyone
      p = try JSONDecoder().decode(Plan.self, from: JSONEncoder().encode(p))
      p.receiveTransactions([incoming], for: destination)
      precondition(p.resolveBank("split", as: .add))
      precondition(p.charges[0].cardShare == original && p.split == (shared ? 1900 : 0))
      precondition(p.feed.protectedMembers.isEmpty)
    }
    var reopened = Plan.personal(on: now)
    reopened.members = Member.sample
    reopened.cardSplits[.primary] = reopened.everyone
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
    let destination = p.saveCard(name: "Wallet")!
    _ = file.apply(to: &p, card: destination)
    precondition(p.feed.statementCard == destination)
    precondition(p.feed.reviewCount == 2 && p.charges.count == 1 && p.payments.count == 1)
    for review in p.feed.reviews { precondition(p.resolveBank(review.id, as: .add)) }
    precondition(p.charges.count == 3 && p.spent == 8673 && p.posted(destination) == 2673)
    _ = file.apply(to: &p, card: destination)
    precondition(file.newRows(in: p, for: destination).isEmpty && p.charges.count == 3)
    precondition(file.newRows(in: p, for: .primary).count == 4)
    let overlap = try AppleStatement(data: Data((header + credit + meal).utf8))
    precondition(overlap.newRows(in: p, for: destination).isEmpty)
    for bad in [
      "", "x", "\"broken", meal.replacingOccurrences(of: "45.99", with: "45.999"),
      meal.replacingOccurrences(of: "12/12", with: "02/31"),
      meal.replacingOccurrences(of: "Purchase", with: "Unknown"),
    ] {
      precondition((try? AppleStatement(data: Data((header + bad).utf8))) == nil)
    }
    var demo = Plan.demo
    _ = file.apply(to: &demo, card: .primary)
    precondition(demo.charges.isEmpty)
  }

  @MainActor static func verifyCoordinator() async throws {
    let vault = MemoryVault()
    let liveJSON = json.replacingOccurrences(
      of: String(timestamp), with: String(Int(Date().timeIntervalSince1970)))
    let client = SimpleFIN { req in
      precondition(req.httpMethod == "GET")
      return (Data(liveJSON.utf8), 200)
    }
    let service = BankConnection(client: client, vault: vault)
    let book = TestBook()
    book.value = Plan.personal()
    book.value.feed.linked = true
    await vault.save(access, for: book.value.feed.id)
    let note = Binding.constant("")
    func wait() async { while service.busy { await Task.yield() } }
    service.refresh(plan: book.plan, notice: note)
    await wait()
    let stored = await vault.item
    precondition(stored == access && book.value.feed.linked && book.value.charges.isEmpty)
    precondition(book.value.mapBank([book.value.feed.accounts[0].id: .card(.primary)]))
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

  // Paste & Connect and the typed field share connect(). No outcome may be
  // silent, and repeated taps during a claim must not spend the token twice.
  @MainActor static func verifyConnect() async {
    let refusing = BankSetupModel(
      client: SimpleFIN { _ in preconditionFailure("refused input reached the network") },
      vault: MemoryVault())
    refusing.start(Plan.personal(on: now))
    // The dimmed button gives the app no signal, so the hint is always shown.
    // It must name the cause and the typed alternative.
    let hint = TokenEntry.pasteHint
    precondition(hint.contains("Paste & Connect") && hint.contains("enter it below"))
    precondition(TokenEntry.pasted.refusal.contains("enter it below"))
    precondition(TokenEntry.pasted.refusal != TokenEntry.typed.refusal)
    let bridgeLink = Data("https://beta-bridge.simplefin.org/simplefin/".utf8).base64EncodedString()
    let shapes = [[], [""], [" \n\t"], [token, token], ["not a setup token"], [bridgeLink]]
    for entry in [TokenEntry.pasted, .typed] {
      for entries in shapes {
        refusing.problem = nil
        await refusing.connect(entries, from: entry, now: now)
        precondition(refusing.problem == entry.refusal)
        precondition(refusing.progress == nil && !refusing.draft.feed.linked)
      }
    }

    let gate = ClaimGate()
    let setup = BankSetupModel(
      client: SimpleFIN { request in
        if request.httpMethod == "POST" {
          await gate.enter()
          return (Data(access.utf8), 200)
        }
        return (Data(json.utf8), 200)
      }, vault: MemoryVault())
    setup.start(Plan.personal(on: now))
    setup.problem = "Earlier problem"
    let first = Task { await setup.connect([" \n" + token + "\n "], from: .pasted, now: now) }
    var spins = 0
    while await gate.claims == 0 {
      spins += 1
      precondition(spins < 10_000, "claim never started")
      await Task.yield()
    }
    precondition(setup.progress == "Finding accounts…" && setup.problem == nil)
    await setup.connect([token], from: .pasted, now: now)
    await setup.connect(["not a setup token"], from: .typed, now: now)
    precondition(setup.progress == "Finding accounts…" && setup.problem == nil)
    await gate.release()
    await first.value
    let claims = await gate.claims
    precondition(claims == 1 && setup.progress == nil && setup.problem == nil)
    precondition(setup.draft.feed.linked && !setup.draft.feed.accounts.isEmpty)
  }

  @MainActor static func verifySetup() async throws {
    let vault = MemoryVault()
    let original = Plan.personal(on: now)
    let retry = BankSetupModel(
      client: SimpleFIN { request in
        request.httpMethod == "POST" ? (Data(access.utf8), 200) : (Data(), 503)
      }, vault: vault)
    retry.start(original)
    await retry.discover(token: "invalid", now: now)
    precondition(
      !retry.draft.feed.linked && retry.problem == BankFailure.token.localizedDescription)
    await retry.discover(token: token, now: now)
    await retry.discover(now: now)
    precondition(retry.draft.feed.linked && retry.draft.feed.attempts.count == 2)
    precondition(retry.problem == BankFailure.network.localizedDescription)
    let before = await vault.item
    precondition(before == nil)

    let prior = Int(now.plus(-44).timeIntervalSince1970)
    let history = """
      {"connections":[{"conn_id":"x","name":"Sample"},{"conn_id":"y","name":"Local"}],
       "accounts":[
       {"conn_id":"x","id":"1","currency":"USD","name":"Charge card",
        "balance":"-80.01","balance-date":\(timestamp),"transactions":[
        {"id":"a","description":"Lunch","amount":"-20","posted":\(timestamp)},
        {"id":"b","description":"Prior month","amount":"-80","posted":\(prior)}]},
       {"conn_id":"y","id":"1","currency":"USD","name":"Checking",
        "balance":"1000","balance-date":\(timestamp),"transactions":[
        {"id":"a","description":"Pay","amount":"200","posted":\(timestamp)},
        {"id":"b","description":"Prior pay","amount":"200","posted":\(prior)}]},
       {"conn_id":"y","id":"2","currency":"USD","name":"Savings",
        "balance":"100","balance-date":\(timestamp),"transactions":[
        {"id":"a","description":"Transfer","amount":"40","posted":\(timestamp)}]},
       {"conn_id":"y","id":"3","currency":"USD","name":"Other",
        "balance":"100","balance-date":\(timestamp),"transactions":[
        {"id":"a","description":"Skipped","amount":"-40","posted":\(timestamp)}]}
      ]}
      """
    let fixture = SimpleFIN { request in
      if request.httpMethod == "POST" { return (Data(access.utf8), 200) }
      let url = request.url!.absoluteString
      if url.contains("balances-only") {
        let discovery = history.replacingOccurrences(
          of: String(timestamp), with: String(timestamp + 3600))
        return (Data(discovery.utf8), 200)
      }
      let middle = timestamp - 44 * 86400 - 43200
      let earlier =
        url.contains("start-date=\(timestamp - 89 * 86400)")
        && url.contains("end-date=\(middle + 1)")
      let recent = url.contains("start-date=\(middle)") && url.contains("end-date=\(timestamp)")
      precondition(earlier || recent)
      // The overlap deliberately repeats transaction IDs across the two responses.
      return (Data(history.utf8), 200)
    }
    let setup = BankSetupModel(client: fixture, vault: vault)
    setup.start(original)
    await setup.discover(token: token, now: now)
    let accounts = setup.draft.feed.accounts
    let card = accounts[0]
    let cash = accounts[1]
    let savings = accounts[2]
    let other = accounts[3]
    precondition(card.institution == "Sample" && card.accountName == "Charge card")
    precondition(
      setup.choices == [
        card.id: .newCard, cash.id: .checking, savings.id: .savings, other.id: .skip,
      ])
    setup.choose(.checking, for: other)
    precondition(setup.selectionProblem != nil)
    setup.choose(.card(.primary), for: card)
    setup.choose(.card(.primary), for: other)
    precondition(setup.selectionProblem != nil)
    setup.choose(.skip, for: other)
    setup.choose(.newCard, for: card)
    precondition(setup.selectionProblem == nil)
    var reviewed = original
    await setup.review(now: now) { plan, rows, transfers in
      precondition(rows.count == 5 && transfers == [savings.id])
      precondition(rows.contains { $0.name == "Prior month" })
      precondition(rows.contains { $0.name == "Transfer" })
      precondition(!rows.contains { $0.name == "Skipped" })
      reviewed = plan
    }
    precondition(!original.feed.linked && original.charges.isEmpty && setup.draft.charges.isEmpty)
    precondition(reviewed.feed.id != original.feed.id && reviewed.feed.attempts.count == 3)
    precondition(reviewed.feed.mapping == [card.id: .card(.primary), cash.id: .checking])
    precondition(reviewed.cards == [.primary] && reviewed.cardName(.primary) == card.name)
    precondition(reviewed.charges.count == 1 && reviewed.feed.records.count == 2)
    precondition(reviewed.feed.account(for: .checking)?.since == reviewed.periodStart)
    precondition(reviewed.feed.account(for: .card(.primary))?.since == reviewed.periodStart)
    let encoded = String(decoding: try JSONEncoder().encode(reviewed), as: UTF8.self)
    precondition(!encoded.contains("Prior pay") && !encoded.contains("Transfer"))
    precondition(!encoded.contains("secret") && !encoded.contains(token))
    let saved = try await vault.read(reviewed.feed.id)
    precondition(saved == access)

    // Going back from review must not leave charges or a renamed card behind.
    setup.choose(.skip, for: card)
    var revised = reviewed
    await setup.review(now: now) { plan, _, _ in revised = plan }
    precondition(revised.feed.mapping == [cash.id: .checking] && revised.charges.isEmpty)
    precondition(revised.cardName(.primary) == "Card 1" && revised.feed.id == reviewed.feed.id)

    // Reject partial history for a selected account, even when the other bank
    // succeeded. Do not forward a partially imported plan to the parent.
    let incomplete = history.replacingOccurrences(
      of: #""id":"a","description":"Lunch""#,
      with: #""id":"","description":"Lunch""#)
    let missing = BankSetupModel(
      client: SimpleFIN { _ in (Data(incomplete.utf8), 200) }, vault: vault)
    missing.start(reviewed, updating: true)
    await missing.review(now: now) { _, _, _ in preconditionFailure() }
    precondition(missing.problem != nil && missing.draft.feed.mapping == reviewed.feed.mapping)

    // A second institution appears on refresh. No claim may be made here.
    let added = history.replacingOccurrences(
      of: #""accounts":["#,
      with: """
        "accounts":[{"conn_id":"new","id":"1","currency":"USD","name":"Visa",
        "balance":"0","balance-date":\(timestamp),"transactions":[]},
        """)
    let linked = BankSetupModel(
      client: SimpleFIN { request in
        precondition(request.httpMethod == "GET")
        return (Data(added.utf8), 200)
      }, vault: vault)
    linked.start(reviewed, updating: true)
    linked.choose(.savings, for: savings)
    await linked.discover(now: now)
    let discovered = linked.draft.feed.accounts[0]
    precondition(linked.newAccounts == [discovered.id] && linked.choices[discovered.id] == .newCard)
    precondition(
      linked.choices[card.id] == .card(.primary) && linked.choices[savings.id] == .savings)
    var updated = reviewed
    await linked.review(now: now) { plan, _, _ in updated = plan }
    precondition(updated.cards.count == 2 && updated.hasValidCards && updated.charges.count == 1)
    precondition(updated.feed.mapping[card.id] == .card(.primary))
    precondition(updated.feed.mapping[discovered.id] == .card(updated.cards[1]))
    let reopened = BankSetupModel(client: fixture, vault: vault)
    reopened.start(updated, updating: true)
    precondition(reopened.choices[discovered.id] == .card(updated.cards[1]))
    try await BankConnection.discardSetup(updated.feed, keeping: reviewed.feed, vault: vault)
    let retained = await vault.item
    precondition(retained == access)

    var capped = reviewed
    capped.feed.attempts = Array(repeating: now, count: BankFeed.requestLimit)
    let limited = BankSetupModel(client: SimpleFIN { _ in preconditionFailure() }, vault: vault)
    limited.start(capped)
    await limited.discover(now: now)
    await limited.review(now: now) { _, _, _ in preconditionFailure() }
    precondition(limited.problem == BankFailure.limit.localizedDescription)
    try await BankConnection.discardSetup(reviewed.feed, keeping: nil, vault: vault)
    let removed = await vault.item
    precondition(removed == nil)
  }

  @MainActor static func verifyCancelledSetup() async {
    let vault = MemoryVault(cancelOnSave: true)
    let setup = BankSetupModel(client: client, vault: vault)
    setup.start(.personal(on: now))
    await setup.discover(token: token, now: now)
    let euro = setup.draft.feed.accounts[2]
    setup.choose(.savings, for: euro)
    precondition(setup.choices[euro.id] == nil)
    let operation = Task {
      await setup.review(now: now) { _, _, _ in preconditionFailure() }
    }
    await operation.value
    let removed = await vault.item
    precondition(operation.isCancelled && removed == nil)
  }

  // Investment and retirement accounts are chosen one by one and stay
  // transfers-only. They never become checking, a card or imported activity.
  @MainActor static func verifyInvestmentSetup() async {
    let vault = MemoryVault()
    let day = 86400
    func posted(_ days: Int) -> Int { timestamp - days * day }
    let fixture = """
      {"errlist":[],"connections":[{"conn_id":"b","name":"Bank"},
       {"conn_id":"r","name":"Robo"},{"conn_id":"h","name":"Hood"}],
       "accounts":[
       {"conn_id":"b","id":"c","currency":"USD","name":"Checking",
        "balance":"1200","balance-date":\(timestamp),"transactions":[
        {"id":"c1","description":"ACH Debit","amount":"-250","posted":\(posted(60))},
        {"id":"c2","description":"ACH Debit","amount":"-250","posted":\(posted(30))},
        {"id":"c3","description":"ACH Debit","amount":"-250","posted":\(posted(0))},
        {"id":"c4","description":"ACH Credit","amount":"400","posted":\(posted(45))},
        {"id":"c5","description":"ACH Credit","amount":"400","posted":\(posted(15))}]},
       {"conn_id":"r","id":"g","currency":"USD","name":"General Investing",
        "balance":"25000","balance-date":\(timestamp),"transactions":[
        {"id":"g1","description":"Deposit","amount":"250","posted":\(posted(58))},
        {"id":"g2","description":"Deposit","amount":"250","posted":\(posted(28))},
        {"id":"g3","description":"Dividend","amount":"12.34","posted":\(posted(20))}]},
       {"conn_id":"r","id":"i","currency":"USD","name":"Roth IRA",
        "balance":"9000","balance-date":\(timestamp),"transactions":[
        {"id":"i1","description":"Market Buy","amount":"-100","posted":\(posted(10))}]},
       {"conn_id":"h","id":"h","currency":"USD","name":"Individual",
        "balance":"5000","balance-date":\(timestamp),"transactions":[
        {"id":"h1","description":"Withdrawal","amount":"-400","posted":\(posted(47))},
        {"id":"h2","description":"Withdrawal","amount":"-400","posted":\(posted(17))}]},
       {"conn_id":"h","id":"e","currency":"EUR","name":"Euro Brokerage",
        "balance":"10","balance-date":\(timestamp),"transactions":[]}
      ]}
      """
    let setup = BankSetupModel(
      client: SimpleFIN { request in
        request.httpMethod == "POST" ? (Data(access.utf8), 200) : (Data(fixture.utf8), 200)
      }, vault: vault)
    let original = Plan.personal(on: now)
    setup.start(original)
    await setup.discover(token: token, now: now)
    let accounts = setup.draft.feed.accounts
    guard let checking = accounts.first(where: { $0.accountName == "Checking" }),
      let robo = accounts.first(where: { $0.accountName == "General Investing" }),
      let ira = accounts.first(where: { $0.accountName == "Roth IRA" }),
      let hood = accounts.first(where: { $0.accountName == "Individual" }),
      let euro = accounts.first(where: { $0.accountName == "Euro Brokerage" })
    else { preconditionFailure() }
    let investments: Set<String> = [robo.id, ira.id, hood.id]

    // Nothing guesses an investment. The user chooses each account.
    precondition(setup.choices[checking.id] == .checking)
    precondition(investments.allSatisfy { setup.choices[$0] == .skip })
    for account in [robo, ira, hood] { setup.choose(.investment, for: account) }
    setup.choose(.investment, for: euro)
    precondition(setup.choices[euro.id] == nil)
    precondition(setup.selectionProblem == nil)

    // Investments don't stand in for checking.
    setup.choose(.skip, for: checking)
    precondition(setup.selectionProblem != nil)
    setup.choose(.checking, for: checking)
    precondition(setup.selectionProblem == nil)

    // A refresh keeps each choice.
    await setup.discover(now: now)
    precondition(investments.allSatisfy { setup.choices[$0] == .investment })
    precondition(setup.choices[checking.id] == .checking)

    var reviewed: Plan?
    var history = [BankTransaction]()
    var selected = Set<String>()
    await setup.review(now: now) { plan, rows, transfers in
      reviewed = plan
      history = rows
      selected = transfers
    }
    guard let plan = reviewed else { preconditionFailure(setup.problem ?? "Review failed") }
    precondition(selected == investments)
    precondition(history.contains { $0.account == robo.id && $0.name == "Deposit" })
    precondition(history.contains { $0.account == hood.id && $0.name == "Withdrawal" })
    precondition(!history.contains { $0.account == euro.id })
    precondition(plan.feed.mapping == [checking.id: .checking] && plan.cards == original.cards)
    // Discovery keeps every account's name and balance as connection metadata,
    // as it does for skipped accounts. Nothing maps or totals them.
    precondition(investments.allSatisfy { plan.feed.mapping[$0] == nil })
    precondition(plan.feed.records.values.allSatisfy { $0.transaction.account == checking.id })
    precondition(plan.charges.isEmpty && plan.cardBalances == original.cardBalances)
    precondition(plan.checking == checking.balance)
    let encoded = String(decoding: (try? JSONEncoder().encode(plan)) ?? Data(), as: UTF8.self)
    for text in ["Dividend", "Withdrawal", "Market Buy"] {
      precondition(!encoded.contains(text), "Saved \(text)")
    }

    // Contributions become money set aside. Withdrawals aren't income.
    let items = plan.paymentSuggestions(from: history, savings: selected)
    let contribution = items.first { $0.name == "ACH Debit" }
    precondition(contribution?.kind == .savings && contribution?.amount == 25_000)
    precondition(!items.contains { $0.kind == .income })
    precondition(items.allSatisfy { $0.card == nil && $0.kind != .reserve })
    let unselected = plan.paymentSuggestions(from: history)
    precondition(unselected.first { $0.name == "ACH Debit" }?.kind == .bill)
    precondition(unselected.contains { $0.name == "ACH Credit" && $0.kind == .income })
  }

  // Synthetic accounts only. A loan is an explicit choice that is remembered,
  // never mapped, and never moves its balance or rows into the budget.
  @MainActor static func verifyLoanSetup() async throws {
    let vault = MemoryVault()
    let prior = Int(now.plus(-31).timeIntervalSince1970)
    let history = """
      {"connections":[{"conn_id":"y","name":"Local"}],
       "accounts":[
       {"conn_id":"y","id":"1","currency":"USD","name":"Everyday checking",
        "balance":"1000","balance-date":\(timestamp),"transactions":[
        {"id":"c1","description":"Online transfer","amount":"-350","posted":\(prior)},
        {"id":"c2","description":"Online transfer","amount":"-350","posted":\(timestamp)}]},
       {"conn_id":"y","id":"2","currency":"USD","name":"Auto loan",
        "balance":"-12500","balance-date":\(timestamp),"transactions":[
        {"id":"l1","description":"Payment received","amount":"350","posted":\(prior)},
        {"id":"l2","description":"Interest accrued","amount":"-48.20","posted":\(timestamp)},
        {"id":"l3","description":"Payment received","amount":"350","posted":\(timestamp)}]}
      ]}
      """
    let fixture = SimpleFIN { request in
      request.httpMethod == "POST" ? (Data(access.utf8), 200) : (Data(history.utf8), 200)
    }
    let original = Plan.personal(on: snapshot)
    let setup = BankSetupModel(client: fixture, vault: vault)
    setup.start(original)
    await setup.discover(token: token, now: now)
    let accounts = setup.draft.feed.accounts
    guard let cash = accounts.first(where: { $0.accountName == "Everyday checking" }),
      let loan = accounts.first(where: { $0.accountName == "Auto loan" })
    else { preconditionFailure() }
    // Never inferred from a name. The user picks Loan.
    precondition(setup.choices[cash.id] == .checking && setup.choices[loan.id] == .skip)
    setup.choose(.loan, for: loan)
    precondition(setup.selectionProblem == nil)

    var reviewed: Plan?
    var selected = [BankTransaction]()
    await setup.review(now: now) { plan, rows, savings in
      precondition(savings.isEmpty)
      selected = rows
      reviewed = plan
    }
    guard var plan = reviewed else { preconditionFailure(setup.problem ?? "review failed") }
    precondition(selected.contains { $0.account == loan.id && $0.name == "Payment received" })
    precondition(plan.feed.mapping == [cash.id: .checking] && plan.feed.loans == [loan.id])
    precondition(plan.checking == 100_000 && plan.charges.isEmpty)
    precondition(!plan.feed.records.values.contains { $0.transaction.account == loan.id })
    precondition(original.feed.loans.isEmpty && !original.feed.linked)
    let encoded = String(decoding: try JSONEncoder().encode(plan), as: UTF8.self)
    precondition(!encoded.contains("Interest accrued") && !encoded.contains("Payment received"))
    let copy = try JSONDecoder().decode(Plan.self, from: JSONEncoder().encode(plan))
    precondition(copy.feed.loans == [loan.id])

    // The repayment is one confirmed bill on checking. Loan-side rows add nothing.
    let found = plan.paymentSuggestions(from: selected)
    precondition(!found.contains { $0.history.contains { $0.account == loan.id } })
    precondition(!found.contains { $0.kind == .income })
    precondition(
      found.contains {
        $0.kind == .bill && $0.amount == 35_000 && $0.included && !$0.uncertain
          && $0.history.count == 2 && $0.history.allSatisfy { $0.account == cash.id }
      })
    let budgetBefore = plan.currentChecking
    plan.applyReviewedPayments(found)
    precondition(plan.currentChecking == budgetBefore)

    // Updating accounts keeps the loan choice instead of falling back to Skip.
    let reopened = BankSetupModel(client: fixture, vault: vault)
    reopened.start(plan, updating: true)
    precondition(reopened.choices[loan.id] == .loan && reopened.choices[cash.id] == .checking)
    reopened.choose(.skip, for: loan)
    var cleared: Plan?
    await reopened.review(now: now) { next, _, _ in cleared = next }
    precondition(cleared?.feed.loans.isEmpty == true)

    plan.feed.disconnect()
    precondition(plan.feed.loans.isEmpty)
    try await BankConnection.discardSetup(copy.feed, keeping: nil, vault: vault)
  }

  // Optional check against only the provider's publicly generated DEMO token.
  // No Keychain, credential printing, personal inputs or disk persistence.
  @MainActor static func publicDemo() async throws {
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
    let current = Date()
    let vault = MemoryVault()
    let setup = BankSetupModel(vault: vault)
    setup.start(.personal(on: current))
    await setup.discover(token: String(candidate), now: current)
    let accounts = setup.draft.feed.accounts
    guard !accounts.isEmpty, setup.draft.feed.records.isEmpty,
      let first = accounts.first(where: \.selectable)
    else { throw BankFailure.setup(setup.problem ?? "Demo discovery failed") }
    if !setup.choices.values.contains(.checking) { setup.choose(.checking, for: first) }

    var reviewed: Plan?
    var count = 0
    await setup.review(now: current) { draft, history, savings in
      count = history.count
      var plan = draft
      let items = plan.paymentSuggestions(from: history, savings: savings)
      plan.applyReviewedPayments(items)
      reviewed = plan
    }
    guard let plan = reviewed, count > 0, plan.feed.checkingLinked,
      let estimate = plan.automaticBudget, estimate.available >= 0
    else {
      throw BankFailure.setup(setup.problem ?? "Demo review failed, \(count) selected transactions")
    }
    let copy = try JSONDecoder().decode(Plan.self, from: JSONEncoder().encode(plan))
    guard copy.automaticBudget == estimate else {
      throw BankFailure.setup("Demo estimate changed on reload")
    }
    try await BankConnection.discardSetup(copy.feed, keeping: nil, vault: vault)
    print("Bridge public demo passed (\(accounts.count) accounts, \(count) transactions)")
  }
}
