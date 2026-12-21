// SPDX-License-Identifier: MPL-2.0
import Foundation

extension FeedChecks {
  @MainActor static func verifyRecognition() async throws {
    func check(_ bank: String, _ name: String, _ likely: BankUse?, review: BankUse? = nil) {
      for balance in [-100, 0, 100] {
        var account = BankAccount(
          id: "test", name: bank + " · " + name, currency: "USD", balance: balance,
          available: nil, updated: now, institution: bank)
        precondition(account.likelyUse == likely && account.reviewHint == review, name)
        precondition((account.suggestionReason != nil) == (likely != nil || review != nil), name)
        account.issue = "Unavailable"
        precondition(account.suggestionReason == nil)
      }
    }
    check("Local", "Share Draft", .checking)
    check("Local", "High-Yield Savings", .savings)
    check("Local", "Auto loan", .loan)
    check("Local", "Mortgage", .loan)
    check("Local", "Roth IRA", .investment)
    check("Work", "401(k)", .investment)
    check("Betterment", "General Investing", .investment)
    check("Betterment", "Cash Reserve", nil, review: .savings)
    check("Apple Card", "Account holder", nil, review: .newCard)
    check("Apple Card", "Savings", nil)
    check("Apple Card – Goldman Sachs", "Account holder", nil, review: .newCard)
    check("Goldman Sachs (Apple Card)", "Account holder", nil, review: .newCard)
    check("Apple Card Savings", "Account holder", nil)
    check("Pineapple Card", "Account holder", nil)
    check("Betterment (Personal)", "Cash Reserve ••1234", nil, review: .savings)
    check("Betterment - Investments", "Cash Reserve", nil, review: .savings)
    check("BettermentPlus", "Cash Reserve", nil)
    check("JPMorgan Chase Bank, N.A.", "Freedom Unlimited", .newCard)
    check("Chase (OAuth)", "Amazon Prime Rewards", .newCard)
    check("Chase (OAuth)", "Ink Business Cash", .newCard)
    check("Chase Bank USA", "United Explorer", .newCard)
    check("Purchase Bank", "United Explorer", nil)
    check("Chase", "Freedom Flex Debit", nil)
    check("Chase", "Sapphire Preferred Checking", nil)
    check("American Express", "Blue Cash® Everyday", .newCard)
    check("Local", "Amex Blue Cash Everyday", .newCard)
    check("Capital One", "Savor", .newCard)
    check("Chase", "Sapphire Preferred", .newCard)
    check("Chase", "Freedom Unlimited", .newCard)
    check("Chase", "Sapphire Banking", nil)
    check("Chase", "Freedom", nil, review: .newCard)
    check("Chase", "Freedom Rise", .newCard)
    check("Chase", "Secure Banking", nil, review: .checking)
    check("Chase", "Personal SAV ••1234", nil, review: .savings)
    check("Chase Bank", "Regular SAV", nil, review: .savings)
    check("Chase Bank", "Marriott Bonvoy Boundless", .newCard)
    check("Chase Bank", "Amazon Visa", .newCard)
    check("Chase Bank", "Mortgage Loan", .loan)
    check("Local", "Individual", nil)
    check("Local", "CHK 1234", nil, review: .checking)
    check("Local", "CHK/SAV", nil)
    check("Chase", "Freedom SAV", nil)
    check("Chase", "Freedom Checking", .checking)
    check("Chase", "Business", nil)
    check("Capital One", "Savor Checking", nil)
    check("Betterment", "Cash Reserve Brokerage", nil)
    // Exercise the complete picker flow with qualified Bridge connection labels.
    var plan = Plan.personal(on: now)
    plan.feed.linked = true
    plan.feed.accounts = [
      ("Apple Card (Goldman Sachs)", "Account holder"),
      ("Betterment - Personal", "Cash Reserve"),
      ("JPMorgan Chase Bank, N.A.", "Freedom Unlimited"),
      ("Chase - Online", "Personal SAV"),
      ("Local Bank", "Unrecognized product"),
      ("Local Bank", "International / Savings (1234)"),
    ].enumerated().map { index, pair in
      BankAccount(
        id: String(index), name: pair.0 + " · " + pair.1, currency: "USD",
        balance: -100, available: nil, updated: now, institution: pair.0)
    }
    plan.feed.accounts[5].issue = "Synthetic provider error"
    let model = BankSetupModel(client: SimpleFIN { _ in preconditionFailure() })
    model.start(plan)
    precondition(model.choices == ["2": .newCard])
    precondition(model.unresolved.map { model.hint(for: $0) } == [.newCard, .savings, .savings, nil])
    let counts = try SimpleFINDiscovery.report(model, output: .counts)
    precondition(counts == "6 accounts, 1 suggested, 3 hints, 1 unclassified, 1 unavailable")
    let report = try SimpleFINDiscovery.report(model)
    precondition(report == """
      \(counts)
      ["Apple Card (Goldman Sachs)","Account holder","Hint: credit card"]
      ["Betterment - Personal","Cash Reserve","Hint: savings"]
      ["JPMorgan Chase Bank, N.A.","Freedom Unlimited","Suggested: credit card"]
      ["Chase - Online","Personal SAV","Hint: savings"]
      ["Local Bank","Unrecognized product","Unclassified"]
      ["Local Bank","International / Savings (1234)","Unavailable"]
      """)
    let names = try SimpleFINDiscovery.report(model, output: .names)
    precondition(names == counts + "\n[\"Local Bank\",\"Unrecognized product\"]")
    model.acceptSuggestions()
    precondition(model.unresolved.count == 4 && model.checkingTotal.count == 0)
    model.choose(.skip, for: plan.feed.accounts[0])
    precondition(model.hint(for: plan.feed.accounts[0]) == nil && model.choices["0"] == .skip)
    for name in [
      "American Express", "Discover", "Amex", "Savor", "Freedom Unlimited", "Visa Debit",
      "Prepaid Mastercard", "Loan Checking", "Investment Savings", "Health Savings", "CD",
      "Checking & Savings", "Cardinal", "1234",
    ] { check("Local", name, nil) }

    // Synthetic optional fields only. No assumptions about a live connection.
    func decoded(_ name: String, _ extra: String) async throws -> BankAccount {
      let payload = """
        {"accounts":[{"conn_id":"a","id":"b","name":"\(name)","currency":"USD",
        "balance":"1","balance-date":\(timestamp),"extra":\(extra)}]}
        """
      let client = SimpleFIN { _ in (Data(payload.utf8), 200) }
      let batch = try await client.accounts(access, window: nil, now: now)
      precondition(batch.accounts.count == 1 && batch.accounts[0].selectable)
      return batch.accounts[0]
    }
    let typed = try await decoded("Main", #"{"type":"depository","subtype":"CHECKING","raw":"secret"}"#)
    precondition(typed.likelyUse == .checking)
    let foreign = BankAccount(
      id: "foreign", name: "Checking", currency: "EUR", balance: 1, available: nil, updated: now)
    precondition(foreign.suggestionReason == nil)
    let saved = try JSONEncoder().encode(typed)
    precondition(!String(decoding: saved, as: UTF8.self).contains("secret"))
    let restored = try JSONDecoder().decode(BankAccount.self, from: saved)
    precondition(restored.likelyUse == .checking)
    for extra in ["null", "42", "[]", #""checking""#, #"{"type":[],"subtype":42}"#] {
      let account = try await decoded("Savings", extra)
      precondition(account.likelyUse == .savings && account.reportedKind == nil)
    }
    for extra in [
      #"{"type":"checking"}"#, #"{"type":"credit_card","subtype":"loan"}"#,
      #"{"subtype":"debit"}"#, #"{"type":"prepaid_card"}"#,
    ] {
      let account = try await decoded("Credit Card", extra)
      precondition(account.suggestionReason == nil)
    }
  }
}
