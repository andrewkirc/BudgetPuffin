// SPDX-License-Identifier: MPL-2.0
import Foundation

// A made-up bank that answers like Bridge does and counts what it was asked for.
private actor PretendBank {
  struct Entry {
    let account: String
    let name: String
    let cents: Int
    let day: Int
  }
  var accounts: [(id: String, bank: String, name: String, cents: Int, available: Int?)]
  let entries: [Entry]
  private(set) var balances = 0
  private(set) var history = 0
  var historyStatus = 200

  init(
    _ accounts: [(id: String, bank: String, name: String, cents: Int, available: Int?)],
    _ entries: [Entry]
  ) {
    self.accounts = accounts
    self.entries = entries
  }

  func answerHistory(with status: Int) { historyStatus = status }
  func rename(_ id: String, to name: String) {
    for index in accounts.indices where accounts[index].id == id { accounts[index].name = name }
  }

  func respond(_ request: URLRequest) throws -> (Data, Int) {
    if request.httpMethod == "POST" { return (Data(FeedChecks.access.utf8), 200) }
    let items =
      URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
    func time(_ name: String) -> Int? { items.first { $0.name == name }?.value.flatMap(Int.init) }
    let window = time("start-date").flatMap { start in time("end-date").map { start..<$0 } }
    if window == nil {
      balances += 1
    } else {
      history += 1
      if historyStatus != 200 { return (Data(), historyStatus) }
    }
    func dollars(_ cents: Int) -> String { String(format: "%.2f", Double(cents) / 100) }
    let banks = Set(accounts.map(\.bank)).sorted()
    let list = accounts.map { account in
      var row: [String: Any] = [
        "conn_id": account.bank, "id": account.id, "name": account.name, "currency": "USD",
        "balance": dollars(account.cents), "balance-date": FeedChecks.timestamp,
      ]
      if let available = account.available { row["available-balance"] = dollars(available) }
      row["transactions"] = entries.enumerated().compactMap { index, entry -> [String: Any]? in
        let posted = FeedChecks.timestamp - entry.day * 86400 - 3600
        guard entry.account == account.id, window?.contains(posted) == true else { return nil }
        return [
          "id": "e\(index)", "description": entry.name, "amount": dollars(entry.cents),
          "posted": posted,
        ]
      }
      return row
    }
    let reply: [String: Any] = [
      "errlist": [], "connections": banks.map { ["conn_id": $0, "name": $0] }, "accounts": list,
    ]
    return (try JSONSerialization.data(withJSONObject: reply), 200)
  }
}

extension FeedChecks {
  static func verifyAccountNames() {
    func account(_ bank: String?, _ name: String) -> BankAccount {
      BankAccount(
        id: "a", name: bank.map { $0 + " · " + name } ?? name, currency: "USD", balance: 0,
        available: nil, updated: now, institution: bank)
    }
    func check(_ bank: String?, _ name: String, _ label: String, card: String? = nil) {
      let account = account(bank, name)
      precondition(account.label == label, "\(name): \(account.label)")
      precondition(account.cardLabel == card ?? label, "\(name): \(account.cardLabel)")
      precondition(account.accountName == name)
    }
    // Everyone writes these plans with a small letter.
    check("Vanguard", "ACME CORP 401(K) PLAN", "Acme Corp 401(k) Plan")
    // The bank isn't repeated, and the digits show once.
    check("Harbor Bank", "HARBOR BANK REWARDS CARD ...1234 (1234)", "Rewards Card ·1234",
      card: "Harbor Bank Rewards Card ·1234")
    check("Harbor Bank", "Tide Points (0417)", "Tide Points ·0417")
    check("Harbor Bank", "Tide Points - 0417", "Tide Points ·0417")
    check("Harbor Bank", "Tide Points xxxx0417", "Tide Points ·0417")
    check("Harbor Bank", "Tide Points 88120417 (0417)", "Tide Points ·0417")
    check("Harbor Bank", "Tide Points", "Tide Points")
    // Two different numbers stay. Only the last one is the account's.
    check("Harbor Bank", "Plan 2040 (0417)", "Plan 2040 ·0417")
    // Marks and garbled characters go. Letters next to the digits don't.
    check("Harbor Bank", "Tide\u{FFFD} Points® (0417)", "Tide Points ·0417")
    check("Harbor Bank", "Tidex 0417", "Tidex ·0417")
    // A name that only says "card" also needs its bank in places that don't show it.
    check("Harbor Bank (Personal login)", "CREDIT CARD (0417)", "Credit Card ·0417",
      card: "Harbor Bank Credit Card ·0417")
    check("Gull Card", "Primary holder", "Primary holder", card: "Gull Card")
    check(nil, "Everyday", "Everyday")
    // What's left has to be recognizable.
    check("Harbor Bank", "Harbor Go Card (0417)", "Harbor Go Card ·0417")
    check(
      "Harbor Bank", "Nest Egg - Steady Mix - Employer 403b (0417)",
      "Employer 403b ·0417")
    let long = account(
      "Harbor Bank", "Tide Points Preferred Travel Partner Signature Business Rewards (0417)")
    precondition(long.label.count <= 56 && long.label.hasSuffix("… ·0417"), long.label)
    precondition(account("Harbor Bank (Personal login)", "x").bankLabel == "Harbor Bank")
    precondition(account(nil, "x").bankLabel == "Other accounts")
  }

  static func verifyAccountClues() {
    func account(
      _ id: String, _ name: String, _ balance: Int = 100_00, available: Int? = nil,
      holdings: [BankHolding]? = nil
    ) -> BankAccount {
      var account = BankAccount(
        id: id, name: "Harbor Bank · " + name, currency: "USD", balance: balance,
        available: available, updated: now, institution: "Harbor Bank")
      account.holdings = holdings
      return account
    }
    var next = 0
    func row(_ account: String, _ name: String, _ cents: Int, _ day: Int = 3) -> BankTransaction {
      next += 1
      return BankTransaction(
        id: "\(next)", account: account, date: now.plus(-day), name: name, amount: cents,
        pending: false)
    }
    func clues(_ accounts: [BankAccount], _ rows: [BankTransaction]) -> [String: AccountClue] {
      BankActivity(
        earlier: BankBatch(accounts: accounts, transactions: []),
        recent: BankBatch(accounts: accounts, transactions: rows), read: now
      ).clues(for: accounts)
    }
    func check(
      _ account: BankAccount, _ rows: [BankTransaction], _ use: BankUse?, certain: Bool = false
    ) {
      let clue = clues([account], rows)[account.id]
      precondition(clue?.use == use, "\(account.name): \(String(describing: clue))")
      precondition(use == nil || clue?.certain == certain, account.name)
    }

    // Two paydays say more than one, which could be a refund or a gift.
    let main = account("main", "PLUS ACCT (1234)")
    let pay = [20, 6].map { row("main", "ACORN LLC PAYROLL", 1_500_00, $0) }
    check(main, pay, .checking, certain: true)
    check(main, [pay[0]], nil)
    check(main, [], nil)

    // Holdings and trades say investment. Dividends alone could be a credit union's savings.
    let fund = BankHolding(symbol: "TIDE", name: "Tide Fund", shares: 2, value: 50_00)
    check(account("a", "Account", holdings: [fund]), [], .investment, certain: true)
    check(account("a", "Account", holdings: []), [], nil)
    let trades = ["Buy 2 shares of TIDE", "Sold 1 shares of TIDE"]
    check(account("a", "Account"), trades.map { row("a", $0, -20_00) }, .investment, certain: true)
    check(
      account("a", "Account"), [40, 9].map { row("a", "DIVIDEND PAID", 40, $0) }, .investment)

    // A card gets thank-you payments and has shops. A loan has the first without the second.
    let owed = account("a", "Account", -80_00)
    let thanks = row("a", "PAYMENT RECEIVED - THANK YOU", 60_00)
    let shops = ["CORNER BAKERY", "LAKESIDE BOOKS"].map { row("a", $0, -12_00) }
    check(owed, shops + [thanks], .newCard, certain: true)
    check(owed, [thanks, row("a", "INTEREST CHARGE", -3_00), row("a", "LATE FEE", -9_00)], .newCard)
    check(owed, shops, nil)
    // Money you have is never a card, whatever its payments say.
    check(account("a", "Account", 80_00), shops + [thanks], nil)
    // Some banks show a credit limit as money below zero. Overdrawn checking looks close.
    check(account("a", "Account", -80_00, available: -900_00), [], .newCard)
    check(account("a", "Account", -80_00, available: -80_00), [], nil)

    // Regular deposits and spending look like checking, but only as something to confirm.
    let daily = (1...8).map { row("a", "Shop \($0)", -5_00, $0) }
    check(
      account("a", "Account"), daily + [30, 2].map { row("a", "DEPOSIT", 200_00, $0) }, .checking)

    // Another account's entries name the last four digits.
    let store = account("store", "Lakeside (4321)", -20_00)
    func named(_ text: String, _ others: [BankAccount] = []) -> AccountClue? {
      clues([main, store] + others, [row("main", text, -20_00)])["store"]
    }
    precondition(named("Payment to card ending in 4321")?.use == .newCard)
    precondition(named("Payment to card ending in 4321")?.certain == true)
    precondition(named("TRANSFER TO SAV XXXX4321")?.use == .savings)
    precondition(named("Online transfer to CHK ...4321")?.use == .checking)
    precondition(named("HARBOR LOAN ACCT 4321 PMT")?.use == .loan)
    // Digits without a type, a debit card's digits and longer numbers name nothing.
    for text in [
      "ONLINE PAYMENT 4321", "DEBIT CARD 4321 CORNER BAKERY", "Payment to card 94321",
      "Payment to card ending in 9876",
    ] { precondition(named(text) == nil, text) }
    // Two accounts with those digits, or entries that disagree, name nothing either.
    precondition(named("Payment to card 4321", [account("b", "Other (4321)")]) == nil)
    precondition(
      clues([main, store], [
        row("main", "Payment to card 4321", -20_00), row("main", "TRANSFER TO SAV 4321", -5_00),
      ])["store"] == nil)
    // An account's own entries don't describe it.
    precondition(clues([store], [row("store", "SAV 4321 FEE", -1_00)])["store"] == nil)

    // Strong clues that disagree are only a hint.
    let both = clues([main, store], pay + [row("store", "TRANSFER FROM SAV 1234", 5_00)])["main"]
    precondition(both?.use == .checking && both?.certain == false)
    // An account that can't be used gets no type.
    var broken = main
    broken.issue = "Unavailable"
    check(broken, pay, nil)
  }

  // The whole connection: three requests, types from activity, and no second download.
  @MainActor static func verifyActivitySetup() async throws {
    let pay = [40, 26, 12].map {
      PretendBank.Entry(account: "pay", name: "ACORN LLC PAYROLL", cents: 1_500_00, day: $0)
    }
    let rent = [50, 20].map {
      PretendBank.Entry(account: "pay", name: "BIRCH LANE RENT", cents: -700_00, day: $0)
    }
    let bank = PretendBank(
      [
        ("pay", "Harbor Bank", "PLUS ACCT (1234)", 900_00, nil),
        ("spare", "Harbor Bank", "Everyday Checking (5678)", 0, nil),
        ("store", "Harbor Bank", "Lakeside (4321)", -35_00, nil),
        ("one", "Gull Bank", "Travel Rewards Card (2222)", -10_00, nil),
        ("two", "Tern Bank", "Travel Rewards Card (3333)", -15_00, nil),
        ("odd", "Tern Bank", "Main", 25_00, nil),
        ("health", "Tern Bank", "HSA Investing", 60_00, nil),
      ],
      pay + rent + [
        .init(account: "pay", name: "Payment to card ending in 4321", cents: -20_00, day: 9),
        .init(account: "health", name: "Buy 1 shares of TIDE", cents: -10_00, day: 30),
        .init(account: "health", name: "Buy 1 shares of TIDE", cents: -10_00, day: 10),
      ])
    let vault = MemoryVault()
    let client = SimpleFIN { try await bank.respond($0) }
    // How often the balances and the history were asked for.
    func verifyRequests(_ balances: Int, _ history: Int) async {
      let asked = await [bank.balances, bank.history]
      precondition(asked == [balances, history], "\(asked)")
    }
    let setup = BankSetupModel(client: client, vault: vault)
    setup.start(.personal(on: now))
    await setup.discover(token: token, now: now)
    func find(_ name: String, in model: BankSetupModel) -> BankAccount {
      model.draft.feed.accounts.first { $0.accountName.hasPrefix(name) }!
    }
    let payday = find("PLUS", in: setup)
    let everyday = find("Everyday", in: setup)
    let store = find("Lakeside", in: setup)
    let odd = find("Main", in: setup)
    let health = find("HSA", in: setup)
    await verifyRequests(1, 2)
    precondition(setup.draft.feed.attempts.count == 3)
    precondition(setup.choices[payday.id] == .checking && setup.choices[store.id] == .newCard)
    precondition(setup.reason(for: payday) == "Your pay lands here.")
    precondition(setup.isQuiet(everyday) && !setup.isQuiet(payday))
    precondition(setup.checkingTotal == (1, payday.balance))
    // Nothing says what these are. A product the app has no place for is never chosen.
    precondition(Set(setup.asked) == [odd.id, health.id])
    precondition(setup.hint(for: odd) == nil && setup.hint(for: health) == .investment)

    // Answering keeps the account in the group that asked.
    setup.choose(.skip, for: odd)
    setup.choose(.skip, for: health)
    precondition(Set(setup.asked) == [odd.id, health.id] && setup.unresolved.isEmpty)

    // Going to the review and back never asks the bank again.
    func review(_ model: BankSetupModel, now: Date = now) async -> (plan: Plan, rows: Int)? {
      var result: (Plan, Int)?
      await model.review(now: now) { plan, rows, _ in result = (plan, rows.count) }
      return result
    }
    var found = await review(setup)
    precondition(found != nil && setup.missedPay == nil)
    let names = found!.plan.cards.map(found!.plan.cardName)
    precondition(
      Set(names) == [
        "Lakeside ·4321", "Travel Rewards Card ·2222", "Travel Rewards Card ·3333",
      ])
    // Pay that lands in a skipped account is pointed out, and one choice fixes it.
    let rows = found!.rows
    setup.choose(.checking, for: odd)
    setup.choose(.skip, for: payday)
    found = await review(setup)
    precondition(setup.missedPay?.id == payday.id && found!.rows < rows)
    setup.choose(.checking, for: payday)
    found = await review(setup)
    precondition(setup.missedPay == nil && found!.rows == rows)
    await verifyRequests(1, 2)

    // A refresh reads again and never changes an answer.
    setup.choose(.skip, for: store)
    await setup.discover(now: now)
    await verifyRequests(2, 4)
    precondition(setup.choices[store.id] == .skip)
    precondition(setup.choices[odd.id] == .checking)
    // A copy from an earlier day is too old for a review.
    _ = await review(setup, now: now.plus(1))
    await verifyRequests(2, 6)

    // Without history the names still make a list, and the review tries again.
    await bank.answerHistory(with: 503)
    let namesOnly = BankSetupModel(client: client, vault: vault)
    namesOnly.start(.personal(on: now))
    await namesOnly.discover(token: token, now: now)
    precondition(namesOnly.activity == nil && namesOnly.problem == nil)
    precondition(namesOnly.choices[everyday.id] == .checking)
    precondition(namesOnly.choices[payday.id] == nil && !namesOnly.isQuiet(everyday))
    namesOnly.skipRemaining()
    let failed = await review(namesOnly)
    precondition(failed == nil && namesOnly.problem == BankFailure.network.localizedDescription)
    await bank.answerHistory(with: 200)
    found = await review(namesOnly)
    precondition(found != nil && namesOnly.missedPay?.id == payday.id)

    // Access that ends between the two reads is still a lost connection.
    await bank.answerHistory(with: 403)
    let revoked = BankSetupModel(client: client, vault: vault)
    revoked.start(.personal(on: now))
    await revoked.discover(token: token, now: now)
    precondition(!revoked.draft.feed.linked && revoked.problem != nil)
    await bank.answerHistory(with: 200)
  }

  // Manage accounts uses the same list, on a budget that already has its bank.
  @MainActor static func verifyManagedAccounts() async throws {
    let bank = PretendBank(
      [
        ("main", "Harbor Bank", "Everyday Checking (1234)", 900_00, nil),
        ("save", "Harbor Bank", "Rainy Day Savings (5678)", 400_00, nil),
        ("card", "Harbor Bank", "Lakeside Credit Card (4321)", -35_00, nil),
      ],
      [
        .init(account: "main", name: "CORNER BAKERY", cents: -8_00, day: 0),
        .init(account: "card", name: "LAKESIDE BOOKS", cents: -12_00, day: 0),
      ])
    let vault = MemoryVault()
    let client = SimpleFIN { try await bank.respond($0) }
    let setup = BankSetupModel(client: client, vault: vault)
    setup.start(.personal(on: now))
    await setup.discover(token: token, now: now)
    precondition(setup.unresolved.isEmpty)
    var plan = Plan.personal(on: now)
    await setup.review(now: now) { next, _, _ in plan = next }
    let main = plan.feed.checkingIDs.first!
    let save = plan.feed.preferences.first { $0.value == .savings }!.key
    let card = plan.feed.accounts.first { $0.accountName.hasPrefix("Lakeside") }!
    precondition(plan.cards.map(plan.cardName) == ["Lakeside Credit Card ·4321"])

    // A card saved under the bank's own text keeps that name and is still recognized.
    var old = Plan.personal(on: now)
    guard let saved = old.saveCard(name: "Lakeside Credit Card (4321)") else {
      preconditionFailure()
    }
    let again = BankSetupModel(client: client, vault: vault)
    again.start(old, updating: true)
    await again.discover(token: token, now: now)
    precondition(again.hint(for: card) == .card(saved) && again.choices[card.id] == nil)

    // Choosing a type is saved even while the bank can't be reached.
    await bank.answerHistory(with: 503)
    let manage = BankSetupModel(client: client, vault: vault)
    manage.start(plan, updating: true)
    precondition(manage.existing && manage.unresolved.isEmpty && !manage.canSaveTypes)
    let savings = manage.draft.feed.accounts.first { $0.id == save }!
    manage.choose(.loan, for: savings)
    var ready = false
    await manage.review(now: now) { _, _, _ in ready = true }
    precondition(!ready && manage.canSaveTypes)
    var next: Plan?
    await manage.saveTypes { next = $0 }
    precondition(next?.feed.loans == [save] && next?.feed.preferences[save] == nil)
    precondition(next?.feed.mapping == plan.feed.mapping && next?.charges == plan.charges)
    precondition(next?.currentChecking == plan.currentChecking)

    // Leaving out the only checking account is allowed once a budget has imported.
    await bank.answerHistory(with: 200)
    manage.choose(.skip, for: manage.draft.feed.accounts.first { $0.id == main }!)
    precondition(manage.selectionIssue == nil && !setup.canSaveTypes)
    await manage.review(now: now) { next = $0; _ = ($1, $2) }
    precondition(next?.feed.mapping[main] == nil && next?.feed.mapping[card.id] != nil)
  }
}
