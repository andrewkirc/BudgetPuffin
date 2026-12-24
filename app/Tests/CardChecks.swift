// SPDX-License-Identifier: MPL-2.0
import Foundation

// Card payments, refunds and what the app settles without asking. Every name is made up.
@main struct CardChecks {
  static func main() throws {
    checkWording()
    checkPaymentsAreRecorded()
    checkSamePriceTwice()
    checkCancelledOrders()
    checkPlannedPurchases()
    checkRefunds()
    try checkChangingADecision()
    try checkCorrections()
    checkRenamedPurchase()
    checkAcceptingSuggestions()
    try checkPaymentsOnTheirWay()
    checkCheckingFirst()
    checkEverySide()
    checkPendingBill()
    checkVagueText()
    checkLoansAtTheCardsBank()
    checkTwoCardsAtOneBank()
    checkFixedOrder()
    checkClearedPayoff()
    checkAccountsThatStopped()
    checkManyEntries()
    checkLargeBudget()
    try checkEarlierRows()
    checkSwappedAccounts()
    checkOldestRows()
    checkUnnamedDebits()
    checkScheduledPayoff()
    checkBillNames()
    checkMovedPayment()
    checkHoldsUnderNewIDs()
    checkNewMonth()
    checkForecast()
    checkPaidBeforeItShows()
    checkReviewAmounts()
    checkInstallments()
    try checkChosenPayoff()
    checkPeriodLines()
    checkRandomMonths()
    print("Card payments, refunds and automatic decisions passed")
  }

  static let now = day(12, 18)

  static func row(
    _ id: String, _ account: String, _ date: Date, _ name: String, _ amount: Int,
    payee: String? = nil, pending: Bool = false
  ) -> BankTransaction {
    BankTransaction(
      id: id, account: account, date: date, name: name, amount: amount, pending: pending,
      payee: payee)
  }

  static func account(
    _ id: String, _ name: String, _ balance: Int, bank: String, updated: Date = now
  ) -> BankAccount {
    BankAccount(
      id: id, name: name, currency: "USD", balance: balance, available: nil, updated: updated,
      institution: bank)
  }

  static let rewards = Card(), travel = Card()

  // One checking account and two cards at two banks.
  static func linked(on date: Date = now, checking: Int = 500_000, owed: Int = 90_000) -> Plan {
    var plan = Plan.personal(on: date)
    plan.cardAccounts = [CardAccount(id: rewards, name: "Rewards"), CardAccount(id: travel, name: "Travel")]
    plan.feed.linked = true
    plan.feed.accounts = [
      account("chk", "Alder Bank · Checking (1111)", checking, bank: "Alder Bank", updated: date),
      account("rew", "Birch Bank · Rewards (2222)", -owed, bank: "Birch Bank", updated: date),
      account("trv", "Cedar Card · Travel (3333)", -40_000, bank: "Cedar Card", updated: date),
    ]
    precondition(
      plan.mapBank(["chk": .checking, "rew": .card(rewards), "trv": .card(travel)]))
    return plan
  }

  // What the bank sends on one day. Balances stay as they were unless given.
  static func refresh(
    _ plan: inout Plan, _ rows: [BankTransaction], on date: Date? = nil,
    balances: [String: Int] = [:], since: Date? = nil
  ) {
    let now = date ?? plan.today
    plan.advance(to: now)
    plan.receiveBank(
      BankBatch(
        accounts: plan.feed.accounts.map {
          var next = account(
            $0.id, $0.name, balances[$0.id] ?? $0.balance, bank: $0.institution!, updated: now)
          next.reportedKind = $0.reportedKind
          return next
        }, transactions: rows),
      window: DateInterval(start: since ?? min(plan.periodStart, now.plus(-10)), end: now), now: now)
  }

  // The same steps as setup: the accounts, 89 days of history, then the days this budget keeps.
  static func connect(
    _ plan: inout Plan, _ mapping: [String: BankDestination], _ accounts: [BankAccount],
    _ rows: [BankTransaction], on now: Date
  ) {
    plan.advance(to: now)
    let saved = plan.feed.accounts.filter { plan.feed.mapping[$0.id] != nil }
    if !plan.feed.linked {
      plan.feed.id = UUID()
      plan.feed.linked = true
    }
    plan.receiveBank(BankBatch(accounts: accounts, transactions: []), window: nil, now: now)
    precondition(plan.mapBank(mapping), "Couldn’t map \(mapping.keys)")
    let since = now.addingTimeInterval(-89 * 86400)
    let start = max(since, plan.feed.firstDay(period: plan.periodStart))
    let history = rows.filter { $0.date >= since && $0.date <= now && mapping[$0.account] != nil }
    plan.feed.accounts = saved.filter { mapping[$0.id] != nil }
    plan.feed.keepEarlier(
      history, from: accounts, since: since, period: plan.periodStart, today: now)
    plan.receiveBank(
      BankBatch(accounts: accounts, transactions: history.filter { $0.date >= start || $0.pending }),
      window: DateInterval(start: start, end: now), now: now)
  }

  static func checkWording() {
    func reads(_ name: String, _ payee: String? = nil, at bank: String = "Birch Bank") -> CardCredit {
      row("w", "rew", now, name, 5_000, payee: payee).cardCredit(at: bank)
    }
    for text in [
      "Payment Thank You - Web", "AUTOMATIC PAYMENT - THANK YOU", "Payment Received",
      "ONLINE PAYMENT 123456 THANK YOU", "BIRCH BANK AUTOPAY 881 PPD ID: 99", "Mobile Pymt",
      "ACH Credit Payment", "Transfer From Checking ...1111", "BILL PAY PAYMENT",
      "Credit Card Payment", "Electronic Payment Received-Thank",
    ] { precondition(reads(text) == .payment, text) }
    precondition(reads("0042 XX77 ACH", "Payment") == .payment)
    precondition(reads("BIRCH 4410 WEB", "Birch Bank Payment") == .payment)
    // Money back, whoever sends it.
    for text in [
      "Harbor Outfitters", "Statement Credit", "Travel Credit $200/yr", "CASH BACK REWARD",
      "Annual Fee Refund", "Rewards Redemption", "Maple Hotel Credit", "Late fee reversal",
      "Interest Adjustment",
    ] { precondition(reads(text) == .refund, text) }
    // Could be either, so it asks.
    for text in [
      "Payment Reversal", "Returned Payment", "Autopay Credit", "Thank You",
      "Maple Payment Systems", "Refund Payment",
    ] { precondition(reads(text) == .unclear, text) }
    precondition(reads("Juniper Payments", "Juniper Cafe") == .unclear)
  }

  static func checkPaymentsAreRecorded() {
    var plan = linked()
    let before = plan.automaticBudget!
    refresh(
      &plan,
      [
        row("p", "rew", day(12, 15), "Payment Thank You - Web", 30_000),
        row("c", "chk", day(12, 16), "BIRCH BANK CARD PAYMENT", -30_000),
        row("fee", "rew", day(12, 14), "Annual fee refund", 9_555),
        row("k", "trv", day(12, 14), "Statement credit", 2_500),
      ])
    precondition(plan.payments.count == 1 && plan.payments[0].card == rewards)
    precondition(plan.payments[0].amount == 30_000 && plan.payments[0].date == day(12, 15))
    // The fee and the reward are money back, never payments.
    precondition(plan.feed.reviews.map(\.id).sorted() == ["fee", "k"])
    precondition(plan.automaticBudget!.spending == before.spending)
    precondition(plan.feed.records["p"]?.decided == true)
    for record in plan.feed.reviews {
      let question = plan.question(for: record)
      guard case .add = question.main.decision else { fatalError("Money back comes first") }
      precondition(question.safe && !question.why.isEmpty)
    }
    // A store's refund isn't called a reward, even when no purchase here has its price.
    var store = linked()
    refresh(
      &store,
      [
        row("o", "trv", day(12, 14), "HARBOR OUTFITTERS REFUND", 3_100),
        row("k", "trv", day(12, 14), "Statement credit", 2_500),
      ])
    func why(_ id: String) -> String { store.question(for: store.feed.records[id]!).why }
    precondition(why("o").contains("gave some money back") && why("k").contains("reward"))

    // The bank says nothing useful, but this checking account paid that bank the same amount.
    var vague = linked()
    refresh(
      &vague,
      [
        row("p", "rew", day(12, 15), "Thank you", 30_000),
        row("c", "chk", day(12, 16), "BIRCH BANK CARD PAYMENT", -30_000),
      ])
    precondition(vague.payments.count == 1 && vague.feed.reviewCount == 0)
    // With nothing to go on, the careful answer is the big button and it's never automatic.
    var alone = linked()
    refresh(&alone, [row("p", "rew", day(12, 15), "Thank you", 30_000)])
    let question = alone.question(for: alone.feed.reviews[0])
    guard case .payment(nil) = question.main.decision else { fatalError("Payment comes first") }
    precondition(!question.safe && alone.payments.isEmpty)
    // A shop with "payment" in its name gave money back for something bought there.
    var shop = linked()
    refresh(
      &shop,
      [
        row("b", "rew", day(12, 5), "Maple Payment Systems", -8_000),
        row("r", "rew", day(12, 9), "Maple Payment Systems", 8_000),
      ])
    precondition(shop.payments.isEmpty && shop.charges.count == 2 && shop.spent == 0)

    // Entered by hand first, then reported by the bank: one payment.
    var entered = linked()
    entered.payments = [CardPayment(card: rewards, amount: 30_000, date: day(12, 14))]
    refresh(&entered, [row("p", "rew", day(12, 15), "Payment Thank You - Web", 30_000)])
    precondition(entered.payments.count == 1 && entered.feed.reviewCount == 0)
    // Two equal payments from the bank are two payments.
    refresh(&entered, [row("q", "rew", day(12, 17), "Payment Thank You - Web", 30_000)])
    precondition(entered.payments.count == 2 && entered.feed.reviewCount == 0)
  }

  static func checkSamePriceTwice() {
    var plan = linked()
    let coffee = row("a", "rew", day(12, 10), "Juniper Cafe", -1_250)
    refresh(&plan, [coffee, row("b", "rew", day(12, 12), "Juniper Cafe", -1_250)])
    precondition(plan.charges.count == 2 && plan.feed.reviewCount == 0 && plan.spent == 2_500)
    // The same list again changes nothing.
    let once = plan
    refresh(&plan, [coffee, row("b", "rew", day(12, 12), "Juniper Cafe", -1_250)])
    precondition(plan.charges == once.charges && plan.payments == once.payments)
    // A hold that posts under a new ID while the bank still lists the hold has to ask.
    var hold = linked()
    refresh(&hold, [row("h", "rew", day(12, 12), "Juniper Cafe", -1_250, pending: true)])
    refresh(
      &hold,
      [
        row("h", "rew", day(12, 12), "Juniper Cafe", -1_250, pending: true),
        row("n", "rew", day(12, 13), "Juniper Cafe", -1_250),
      ])
    precondition(hold.charges.count == 1 && hold.feed.reviewCount == 1)
    // Once the hold is gone from the list, the posted entry takes its place.
    var gone = linked()
    refresh(&gone, [row("h", "rew", day(12, 12), "Juniper Cafe", -1_250, pending: true)])
    refresh(&gone, [row("n", "rew", day(12, 13), "Juniper Cafe", -1_250)])
    refresh(&gone, [row("n", "rew", day(12, 13), "Juniper Cafe", -1_250)])
    precondition(gone.charges.count == 1 && gone.feed.reviewCount == 0 && !gone.charges[0].pending)
  }

  static func checkCancelledOrders() {
    var plan = linked()
    let hold = row("h", "rew", day(12, 14), "Tidewater Books", -6_400, pending: true)
    let credit = row("k", "rew", day(12, 15), "Tidewater Books", 6_400, pending: true)
    refresh(&plan, [hold, credit])
    precondition(plan.charges.isEmpty && plan.spent == 0 && plan.pending(rewards) == 0)
    precondition(plan.decidedEntries.map(\.id) == ["h"])
    precondition(plan.decision(for: plan.decidedEntries[0]).hasPrefix("Cancelled"))
    // The shop charged it after all.
    refresh(&plan, [row("h", "rew", day(12, 14), "Tidewater Books", -6_400), credit])
    precondition(plan.spent == 6_400 && plan.charges.count == 1)
    // Another shop, another amount, or two weeks apart is not a cancelled order.
    for other in [
      row("k", "rew", day(12, 15), "Harbor Outfitters", 6_400, pending: true),
      row("k", "rew", day(12, 15), "Tidewater Books", 6_333, pending: true),
      row("k", "trv", day(12, 15), "Tidewater Books", 6_400, pending: true),
    ] {
      var kept = linked()
      refresh(&kept, [hold, other])
      precondition(kept.charges.count == 1 && kept.spent == 6_400)
    }
  }

  static func checkPlannedPurchases() {
    func planned(_ amount: Int, _ merchant: String? = nil) -> Plan {
      var plan = linked()
      plan.rules = [
        Rule(name: "Fern Grocer", amount: amount, start: day(12, 16), until: day(12, 31), merchant: merchant)
      ]
      return plan
    }
    var close = planned(12_000)
    refresh(&close, [row("g", "rew", day(12, 15), "Fern Grocer", -13_140)])
    precondition(close.charges.count == 1 && close.charges[0].match != nil && close.bookings.isEmpty)
    precondition(close.decision(for: close.decidedEntries[0]).contains("planned"))
    // Far from the plan, it asks and the plan stays.
    var far = planned(12_000)
    refresh(&far, [row("g", "rew", day(12, 15), "Fern Grocer", -31_000)])
    precondition(far.charges.isEmpty && far.feed.reviewCount == 1 && far.bookings.count == 1)
    let question = far.question(for: far.feed.reviews[0])
    precondition(question.main.reserve != nil && !question.safe)
    // The menu names the plan. The button stays short enough for one line on a phone.
    precondition(question.main.title.contains("Fern") && question.main.button.count <= 22)
    // The same amount at another shop is not proof.
    var other = planned(12_000)
    refresh(&other, [row("g", "rew", day(12, 15), "Harbor Outfitters", -12_000)])
    precondition(other.feed.reviewCount == 1 && other.bookings.count == 1)
    precondition(other.question(for: other.feed.reviews[0]).main.reserve == nil)
    precondition(other.question(for: other.feed.reviews[0]).main.button.count <= 22)
  }

  static func checkRefunds() {
    var plan = linked()
    refresh(
      &plan,
      [
        row("b", "rew", day(12, 5), "Harbor Outfitters", -7_777),
        row("r", "rew", day(12, 11), "HARBOR OUTFITTERS", 7_777),
      ])
    precondition(plan.feed.reviewCount == 0 && plan.spent == 0 && plan.payments.isEmpty)
    let refund = plan.charges.first { $0.reversalOf != nil }!
    precondition(plan.charges.first { $0.id == refund.reversalOf }?.name == "Harbor Outfitters")
    // Part of the price could be anything. The suggestion is money back.
    var part = linked()
    refresh(
      &part,
      [
        row("b", "rew", day(12, 5), "Harbor Outfitters", -7_777),
        row("r", "rew", day(12, 11), "Harbor Outfitters", 2_222),
      ])
    precondition(part.feed.reviewCount == 1 && part.question(for: part.feed.reviews[0]).safe)
    // Two purchases this could undo, one of them shared: ask which.
    var shared = linked()
    refresh(
      &shared,
      [
        row("b", "rew", day(12, 5), "Harbor Outfitters", -7_777),
        row("c", "rew", day(12, 7), "Harbor Outfitters", -7_777),
      ])
    shared.setHousehold(shared.members + [Member(id: 1, name: "Robin")])
    shared.charges[0].overrideShare = Split(people: [0, 1])
    refresh(&shared, [row("r", "rew", day(12, 11), "Harbor Outfitters", 7_777)])
    precondition(shared.feed.reviewCount == 1)
  }

  static func checkChangingADecision() throws {
    var plan = linked()
    let rows = [
      row("p", "rew", day(12, 15), "Payment Thank You - Web", 30_000),
      row("b", "rew", day(12, 5), "Harbor Outfitters", -7_777),
      row("r", "rew", day(12, 11), "Harbor Outfitters", 7_777),
      row("h", "rew", day(12, 14), "Tidewater Books", -6_400, pending: true),
      row("k", "rew", day(12, 15), "Tidewater Books", 6_400, pending: true),
    ]
    refresh(&plan, rows)
    let first = plan
    // Undo puts the entry back in the list, and the next refresh leaves it there.
    precondition(plan.reopenBank("p") && plan.payments.isEmpty && plan.feed.reviews.map(\.id) == ["p"])
    refresh(&plan, rows)
    precondition(plan.payments.isEmpty && plan.feed.reviews.map(\.id) == ["p"])
    precondition(!plan.question(for: plan.feed.reviews[0]).safe)
    precondition(plan.resolveBank("p", as: .payment(nil)) && plan.payments.count == 1)
    // A purchase that was given back has to lose its refund first.
    precondition(!plan.reopenBank("b") && plan.reopenBank("r") && plan.spent == 7_777)
    precondition(plan.reopenBank("b") && plan.spent == 0)
    // A cancelled order can count again.
    precondition(plan.reopenBank("h") && plan.feed.reviews.contains { $0.id == "h" })
    precondition(plan.resolveBank("h", as: .add) && plan.spent == 6_400)
    // Anything added to a purchase would go with it, so the app asks first.
    precondition(!plan.reopeningLosesDetails(plan.feed.records["h"]!))
    let added: [(inout Charge) -> Void] = [
      { $0.items = [ReceiptItem(name: "Atlas", cents: 6_400)] }, { $0.note = "For the trip" },
      { $0.event = UUID() }, { $0.overrideShare = .personal },
    ]
    for add in added {
      var edited = plan
      add(&edited.charges[edited.charges.firstIndex { $0.id == edited.feed.records["h"]!.chargeID }!])
      precondition(edited.reopeningLosesDetails(edited.feed.records["h"]!))
    }
    // A tip came with the final amount. Asking again gives back the hold as it was.
    for receipt in [false, true] {
      var dinner = linked()
      let hold = row("t", "rew", day(12, 14), "Juniper Cafe", -8_000, pending: true)
      refresh(&dinner, [hold])
      if receipt {
        dinner.charges[0].items = [ReceiptItem(name: "Dinner for two", cents: 8_000)]
      }
      let before = dinner.charges
      refresh(&dinner, [row("t2", "rew", day(12, 15), "Juniper Cafe", -9_600)])
      if dinner.feed.reviewCount == 1 {
        precondition(dinner.resolveBank("t2", as: .link(before[0].id)))
      }
      precondition(dinner.spent == 9_600 && dinner.charges.count == 1)
      precondition(!dinner.reopeningLosesDetails(dinner.feed.records["t2"]!))
      precondition(dinner.reopenBank("t2") && dinner.spent == 8_000)
      precondition(dinner.charges.map(\.amount) == [8_000] && dinner.charges[0].pending)
      precondition(dinner.charges[0].items == before[0].items)
      precondition(dinner.feed.records["t"]?.chargeID == before[0].id)
      precondition(dinner.feed.reviews.map(\.id) == ["t2"])
      precondition(dinner.feed.records["t2"]?.replaces == nil)
      precondition(dinner.resolveBank("t2", as: .link(before[0].id)) && dinner.spent == 9_600)
      // The bank says money came in after all. It isn't the purchase that hold became.
      refresh(&dinner, [row("t2", "rew", day(12, 15), "Juniper Cafe", 9_600)])
      precondition(dinner.feed.records["t2"]?.replaces == nil)
      precondition(dinner.feed.records["t2"]?.status == .review)
    }
    // The app's own Undo restores the whole plan, and saving keeps every answer.
    let saved = try JSONDecoder().decode(Plan.self, from: JSONEncoder().encode(first))
    precondition(saved == first && saved.decidedEntries.count == first.decidedEntries.count)
    // An answer from an older version, still waiting, is settled by the next refresh.
    var older = first
    older.payments = []
    older.feed.records["p"]?.status = .review
    older.feed.records["p"]?.decided = nil
    refresh(&older, rows)
    precondition(older.payments.count == 1 && older.feed.reviewCount == 0)
  }

  // The bank can correct an entry that was already sorted. The old amount stops counting, and
  // accepting the entry again doesn't count it twice.
  static func checkCorrections() throws {
    // What was spent after the first list, once the bank corrected it, and after accepting
    // whatever it asks.
    func spent(_ first: [BankTransaction], _ next: [BankTransaction], asks: Bool = false) throws
      -> (plan: Plan, spent: [Int])
    {
      var plan = linked()
      refresh(&plan, first)
      plan.acceptSafeReviews()
      var all = [plan.spent]
      refresh(&plan, next)
      precondition((plan.feed.reviewCount == 1) == asks, "\(plan.feed.reviews.map(\.id))")
      all.append(plan.spent)
      for record in plan.feed.reviews {
        precondition(plan.feed.records[record.id]?.decided == nil)
        let answer = plan.question(for: record).main
        precondition(plan.resolveBank(record.id, as: answer.decision))
      }
      all.append(plan.spent)
      let settled = plan
      refresh(&plan, next)
      precondition(plan.charges == settled.charges && plan.payments == settled.payments)
      precondition(plan.spent == all[2] && plan.automaticBudget!.spending == all[2])
      var book = BudgetBook.personal(on: now)
      book.plan = plan
      book.plan.cardAccounts.append(CardAccount(id: .primary, name: "Card 1"))
      _ = try BudgetBackup.prepare(book)
      return (plan, all)
    }
    func buy(_ cents: Int) -> BankTransaction { row("b", "rew", day(12, 5), "Harbor Outfitters", cents) }
    func back(_ cents: Int) -> BankTransaction {
      row("r", "rew", day(12, 11), "HARBOR OUTFITTERS", cents)
    }
    // A $64 refund was really $51.
    let refund = try spent([buy(-6_400), back(6_400)], [buy(-6_400), back(5_100)], asks: true)
    precondition(refund.spent == [0, 6_400, 1_300], "\(refund.spent)")
    precondition(refund.plan.charges.map(\.amount).sorted() == [-5_100, 6_400])
    // Part of the price and a reward aren't tied to one purchase, so they just follow the bank.
    let part = try spent([buy(-6_400), back(2_200)], [buy(-6_400), back(2_300)])
    precondition(part.spent == [4_200, 4_100, 4_100], "\(part.spent)")
    func reward(_ cents: Int) -> BankTransaction {
      row("k", "rew", day(12, 11), "Statement credit", cents)
    }
    let credit = try spent([reward(2_500)], [reward(2_600)])
    precondition(credit.spent == [-2_500, -2_600, -2_600], "\(credit.spent)")
    // The purchase itself, alone, with a refund for the old price, and with one for the new.
    let price = try spent([buy(-6_400)], [buy(-7_000)])
    precondition(price.spent == [6_400, 7_000, 7_000])
    let dearer = try spent([buy(-6_400), back(6_400)], [buy(-7_000), back(6_400)], asks: true)
    precondition(dearer.spent == [0, 7_000, 600], "\(dearer.spent)")
    let both = try spent([buy(-6_400), back(6_400)], [buy(-7_000), back(7_000)])
    precondition(both.spent == [0, 0, 0] && both.plan.charges.count == 2)
    // Money out that was really money in, and the other way around.
    let turned = try spent([buy(-6_400)], [buy(500)], asks: true)
    precondition(turned.spent == [6_400, 0, -500], "\(turned.spent)")
    let charged = try spent([buy(-6_400), back(6_400)], [buy(-6_400), back(-500)])
    precondition(charged.spent == [0, 6_900, 6_900], "\(charged.spent)")
    // A refund you recorded means all of it came back, whatever it cost.
    for (account, name) in [("rew", "Harbor Outfitters"), ("chk", "QUARRY HARDWARE")] {
      var own = linked()
      let first = row("b", account, day(12, 15), name, -6_400)
      if account == "chk" {
        var charge = own.newCharge(on: .checking, name: "Quarry Hardware", amount: 6_400)
        charge.purchaseDate = day(12, 15)
        own.record(charge)
      }
      refresh(&own, [first])
      precondition(own.refund(own.charges[0].id))
      let id = own.charges[0].id
      refresh(&own, [row("b", account, day(12, 15), name, -7_000)])
      precondition(own.charges.map(\.amount) == [-7_000, 7_000] && own.charges[0].id == id, account)
      precondition(own.spent == 0 && own.feed.reviewCount == 0)
    }

    // A card payment follows the bank too, whoever entered it.
    func pay(_ cents: Int) -> BankTransaction {
      row("p", "rew", day(12, 15), "Payment Thank You - Web", cents)
    }
    let left = row("c", "chk", day(12, 15), "BIRCH BANK CARD PAYMENT", -25_000)
    for byHand in [false, true] {
      var plan = linked()
      if byHand { plan.payments = [CardPayment(card: rewards, amount: 30_000, date: day(12, 14))] }
      refresh(&plan, [pay(30_000)])
      refresh(&plan, [pay(25_000), left], balances: ["rew": -65_000, "chk": 475_000])
      precondition(plan.payments.map(\.amount) == [25_000] && plan.feed.reviewCount == 0)
      precondition(held(plan).isEmpty && worth(plan) == 370_000)
      precondition(plan.automaticBudget!.transfers == 0 && plan.automaticBudget!.spending == 0)
      precondition(plan.reopenBank("p") && plan.payments.count == (byHand ? 1 : 0))
    }
    // It never reached the card. Then nothing is on its way.
    var returned = linked()
    refresh(&returned, [pay(30_000)])
    refresh(&returned, [pay(-30_000)])
    precondition(returned.payments.isEmpty && held(returned).isEmpty)

    // Money out of checking for a purchase really came in. It was never a purchase.
    for amount in [5_000, 5_500] {
      var bought = linked()
      let hold = row("b", "chk", day(12, 15), "QUARRY HARDWARE", -5_000, pending: amount == 5_500)
      refresh(&bought, [hold])
      var charge = bought.newCharge(on: .checking, name: "Quarry Hardware", amount: 5_000)
      charge.purchaseDate = day(12, 15)
      bought.record(charge)
      precondition(bought.charges[0].bankEntry == "b" && bought.automaticBudget!.spending == 5_000)
      refresh(&bought, [row("b", "chk", day(12, 15), "QUARRY HARDWARE", amount)])
      let budget = bought.automaticBudget!
      precondition(bought.charges.isEmpty && budget.spending == 0 && budget.otherIncome == amount)
    }

    // You paid Robin back, for a trip or not. The bank's final amount can be another one, or
    // go the other way. It's one payment all along.
    func sent(_ cents: Int, pending: Bool = false) -> BankTransaction {
      row("z", "chk", day(12, 15), "ZELLE TO ROBIN", cents, pending: pending)
    }
    let trip = UUID()
    for pending in [true, false] {
      for event in [nil, trip] {
        for amount in [-7_500, -6_500, 7_000] {
          var people = linked()
          people.setHousehold(people.members + [Member(id: 1, name: "Robin")])
          refresh(&people, [sent(-7_000, pending: pending)])
          people.settle(
            Settlement(
              date: day(12, 15), member: 1, amount: -7_000, method: .checking,
              events: event.map { [$0: -7_000] }, bankEntry: "z"))
          refresh(&people, [sent(amount)])
          let paid = people.settlements[0]
          precondition(people.settlements.count == 1 && paid.amount == amount)
          precondition(paid.bankEntry == "z" && people.openEntries().isEmpty)
          precondition(people.unreportedSettlements.isEmpty)
          precondition(people.automaticBudget!.spending == 0)
          precondition(people.automaticBudget!.otherIncome == 0)
          // All of it stays with the trip, so nothing is left over at Home.
          precondition(paid.home == (event == nil ? amount : 0))
          precondition(event == nil || paid.events == [trip: amount])
        }
      }
    }
    // What it covered can be entries kept only inside the trip. They keep all of it.
    for final in [-12_000, -8_000, 12_000] {
      var inside = Settlement(member: 1, amount: -10_000, entries: [trip: -10_000])
      inside.post(final)
      precondition(inside.entries == [trip: final] && inside.events == nil && inside.home == 0)
    }
    // One that covered Home first and then two trips gives back the trips' part last.
    let other = UUID()
    var spread = Settlement(
      member: 1, amount: -9_000, events: [trip: -3_000], entries: [other: -4_000])
    spread.post(-8_000)
    precondition(spread.home == -1_000 && spread.places == [trip, other])
    spread.post(-6_000)
    precondition(spread.home == 0 && spread.events == [trip: -2_000])
    precondition(spread.entries == [other: -4_000])
    spread.post(-6_500)
    precondition(spread.home == -500 && spread.events == [trip: -2_000])
    spread.post(6_500)
    precondition(spread.home == 6_500 && spread.places.isEmpty)
  }

  // A purchase you renamed can have two bank entries. The refund may only read like one of
  // them, and it doesn't matter which.
  static func checkRenamedPurchase() {
    for seed in 0..<12 {
      var plan = linked()
      refresh(&plan, [row("x\(seed)", "rew", day(12, 5), "HO 5512 ONLINE", -7_777)])
      plan.charges[0].name = "Birthday present"
      let id = plan.charges[0].id
      var other = BankRecord(
        transaction: row("y\(seed)", "rew", day(12, 5), "Harbor Outfitters", -7_777),
        destination: .card(rewards))
      other.status = .charge(id)
      plan.feed.records["y\(seed)"] = other
      refresh(&plan, [row("r", "rew", day(12, 11), "Harbor Outfitters", 7_777)])
      precondition(plan.charges.first?.reversalOf == id && plan.spent == 0, "\(seed)")
    }
  }

  static func checkAcceptingSuggestions() {
    var plan = linked()
    refresh(
      &plan,
      [
        row("k", "rew", day(12, 14), "Statement credit", 2_500),
        row("t", "rew", day(12, 14), "Thank you", 9_000),
      ])
    precondition(plan.feed.reviewCount == 2 && plan.safeReviews.map(\.id) == ["k"])
    precondition(plan.acceptSafeReviews() == 1 && plan.spent == -2_500)
    precondition(plan.feed.reviews.map(\.id) == ["t"] && plan.acceptSafeReviews() == 0)
  }

  // Everything checking will have once all that is known has happened, without the allowance.
  static func total(_ plan: Plan) -> Int {
    plan.flows.filter { !$0.isAllowance }.reduce(0) { $0 + $1.amount }
  }
  static let finances: Finances = {
    var finances = Finances()
    finances.accounts = []
    finances.debts = []
    finances.home.value = 0
    finances.home.loan.amount = 0
    return finances
  }()
  static func worth(_ plan: Plan) -> Int { finances.summary(plan, owner: nil).worth }
  static func moving(_ plan: Plan) -> Int { finances.summary(plan, owner: nil).moving() }
  static func held(_ plan: Plan) -> [Flow] {
    plan.flows.filter { if case .paying = $0.origin { true } else { false } }
  }
  static func estimates(_ plan: Plan) -> [Flow] {
    plan.flows.filter { if case .card = $0.origin { true } else { false } }
  }

  static func checkPaymentsOnTheirWay() throws {
    var plan = linked(on: day(12, 10))
    refresh(&plan, [], on: day(12, 14))
    let before = total(plan)
    let onCard = row("p", "rew", day(12, 16), "Payment Thank You - Web", 30_000)
    let left = row("c", "chk", day(12, 18), "BIRCH BANK CARD PAYMENT", -30_000)
    refresh(&plan, [onCard], on: day(12, 16), balances: ["rew": -60_000])
    precondition(held(plan).map(\.amount) == [-30_000] && held(plan)[0].date == day(12, 16))
    precondition(held(plan)[0].name == "On its way to Rewards")
    // A card that still has the bank's long name is shortened inside the sentence.
    var long = plan
    long.saveCard(rewards, name: "Birch Bank · Rewards (2222)")
    precondition(held(long)[0].name == "On its way to Birch Bank Rewards ·2222")
    precondition(total(plan) == before && plan.currentChecking == 500_000)
    // Net worth and the emergency fund count the money once too, before and after disconnecting.
    precondition(worth(plan) == 370_000 && moving(plan) == 30_000)
    precondition(finances.safety(finances.summary(plan, owner: nil), owner: nil).cash == 370_000)
    var apart = plan
    apart.unlinkBank()
    precondition(worth(apart) == 370_000 && moving(apart) == 0)
    let row = Register(plan).ahead.first { $0.note?.hasPrefix("On its way") == true }!
    precondition(row.source == .paying(plan.payments[0].id) && row.counts)
    // When it empties checking, the warning reads as a sentence.
    var short = plan
    short.checking = 10_000
    precondition(Register(short).short?.cause == "Rewards payment")
    // The bank's available balance can't show a payment it hasn't listed.
    var available = plan
    available.useAvailable = true
    precondition(held(available).count == 1)

    // Checking lists it as pending, then posts it. It's never held twice.
    var posted = plan
    refresh(
      &posted, [onCard, self.row("c", "chk", day(12, 17), "BIRCH BANK CARD PAYMENT", -30_000, pending: true)],
      on: day(12, 17))
    precondition(held(posted).isEmpty && total(posted) == before)
    agree(posted, 370_000, "Pending in checking")
    refresh(&posted, [onCard, left], on: day(12, 18), balances: ["chk": 470_000])
    precondition(held(posted).isEmpty && total(posted) == before)
    agree(posted, 370_000, "Posted in checking")
    precondition(posted.automaticBudget!.spending == 0)

    // Checking never shows it. It's held for a week and then let go.
    var never = plan
    refresh(&never, [onCard], on: day(12, 22))
    precondition(held(never).count == 1)
    refresh(&never, [onCard], on: day(12, 23))
    precondition(held(never).isEmpty)
    // That card isn't paid from here, so the next payment isn't held either.
    let next = self.row("q", "rew", day(12, 26), "Payment Thank You - Web", 10_000)
    refresh(&never, [onCard, next], on: day(12, 26), balances: ["rew": -50_000])
    precondition(never.payments.count == 2 && held(never).isEmpty)

    // One tap says the same thing at once. Undo is the plan from before.
    var told = plan
    told.paidElsewhere(told.payments[0].id)
    precondition(held(told).isEmpty && total(told) == before + 30_000)
    refresh(&told, [onCard, next], on: day(12, 26), balances: ["rew": -50_000])
    precondition(held(told).isEmpty)
    // Once a payment does show up in checking, the card is paid from here again.
    refresh(
      &told, [onCard, next, self.row("d", "chk", day(12, 26), "BIRCH BANK CARD PAYMENT", -10_000)],
      on: day(12, 26), balances: ["chk": 490_000])
    let third = self.row("r", "rew", day(12, 28), "Payment Thank You - Web", 4_000)
    refresh(&told, [onCard, next, third], on: day(12, 28), balances: ["rew": -46_000])
    precondition(held(told).map(\.amount) == [-4_000])

    // Another checking account the budget leaves out could have paid it. Don't guess.
    var other = linked(on: day(12, 10))
    other.feed.accounts.append(
      BankAccount(
        id: "oth", name: "Dune Bank · Checking (4444)", currency: "USD", balance: 1_000,
        available: nil, updated: day(12, 10), reportedKind: .checking, institution: "Dune Bank"))
    refresh(&other, [onCard], on: day(12, 16), balances: ["rew": -60_000])
    precondition(other.payments.count == 1 && held(other).isEmpty)
    // The card's own text can name the account it came from.
    for (digits, count) in [("4444", 0), ("1111", 1)] {
      var named = other
      named.payments = []
      named.feed.records = [:]
      refresh(
        &named, [self.row("p", "rew", day(12, 16), "Payment from account ...\(digits)", 30_000)],
        on: day(12, 16))
      precondition(named.payments.count == 1 && held(named).count == count)
    }

    // Disconnecting takes the money out for good. Nothing will report it later.
    var gone = plan
    gone.unlinkBank()
    precondition(gone.currentChecking == 470_000 && gone.posted(rewards) == 60_000)
    let copy = try JSONDecoder().decode(Plan.self, from: JSONEncoder().encode(plan))
    precondition(copy == plan && total(copy) == before)
  }

  // Checking can post first. The card still says you owe it all, but you don't.
  static func checkCheckingFirst() {
    var plan = linked(on: day(12, 10))
    let old = [
      row("p0", "rew", day(12, 2), "Payment Thank You - Web", 5_000),
      row("c0", "chk", day(12, 2), "BIRCH BANK CARD PAYMENT", -5_000),
    ]
    refresh(&plan, old, on: day(12, 14))
    let before = total(plan)
    let left = row("c", "chk", day(12, 16), "BIRCH BANK CARD PAYMENT", -30_000)
    refresh(&plan, old + [left], on: day(12, 16), balances: ["chk": 470_000])
    precondition(total(plan) == before && plan.automaticBudget!.spending == 0)
    let owned = worth(plan)
    precondition(moving(plan) == -30_000)
    var gone = plan
    gone.unlinkBank()
    precondition(worth(gone) == owned)
    precondition(gone.currentChecking == 470_000 && gone.posted(rewards) == 60_000)
    refresh(
      &plan, old + [left, row("p", "rew", day(12, 17), "Payment Thank You - Web", 30_000)],
      on: day(12, 17), balances: ["rew": -60_000])
    precondition(total(plan) == before && held(plan).isEmpty && plan.payments.count == 2)

    // Nothing says this bank's card is one of yours yet, so it isn't taken off what you owe.
    var unknown = linked(on: day(12, 10))
    refresh(&unknown, [left], on: day(12, 16), balances: ["chk": 470_000])
    precondition(total(unknown) == total(linked(on: day(12, 10))) - 30_000)
    // The card's number does say so.
    var exact = linked(on: day(12, 10))
    refresh(
      &exact, [row("c", "chk", day(12, 16), "Payment to card ending in 2222", -30_000)],
      on: day(12, 16), balances: ["chk": 470_000])
    precondition(total(exact) == total(linked(on: day(12, 10))) && exact.automaticBudget!.spending == 0)
    // Two banks took the same amount on days next to each other. Each finds its own.
    var twins = linked(on: day(12, 10))
    refresh(
      &twins,
      [
        row("a", "rew", day(12, 14), "AUTOPAY PAYMENT", 4_000),
        row("b", "trv", day(12, 15), "AUTOPAY PAYMENT", 4_000),
        row("x", "chk", day(12, 15), "BIRCH BANK AUTOPAY", -4_000),
        row("y", "chk", day(12, 14), "CEDAR CARD AUTOPAY", -4_000),
      ], on: day(12, 16))
    let paid = AutomaticBudget.cardCash(for: twins).paid
    func payment(_ card: Card) -> UUID { twins.payments.first { $0.card == card }!.id }
    precondition(paid == [payment(rewards): "x", payment(travel): "y"])
  }

  // Today, Ledger, net worth and the emergency fund all start from the same money.
  // Where the Ledger ends, three months on. Everyday spending is only a guess, so leave it out.
  static func ledger(_ plan: Plan) -> Int {
    var known = plan
    known.laterSpending = 0
    return Register(known).ending
      - plan.flows.filter(\.isAllowance).reduce(0) { $0 + $1.amount }
  }
  static func agree(_ plan: Plan, _ cents: Int, _ name: String) {
    let statement = finances.summary(plan, owner: nil)
    let safe = finances.safety(statement, owner: nil).cash
    precondition(
      total(plan) == cents && statement.worth == cents && safe == cents,
      "\(name): forecast \(total(plan)), net worth \(statement.worth), emergency fund \(safe)")
    precondition(ledger(plan) == cents, "\(name): ledger \(ledger(plan))")
  }

  // A $300 payment, with each side missing, pending or posted. Nothing you own or owe changes,
  // whatever is disconnected on the way.
  static func checkEverySide() {
    enum Side: CaseIterable { case missing, pending, posted }
    let old = [
      row("p0", "rew", day(12, 2), "Payment Thank You - Web", 5_000),
      row("c0", "chk", day(12, 2), "BIRCH BANK CARD PAYMENT", -5_000),
    ]
    for card in Side.allCases {
      for checking in Side.allCases {
        var plan = linked(on: day(12, 10))
        refresh(&plan, old, on: day(12, 14))
        var rows = old
        if card != .missing {
          rows.append(
            row("p", "rew", day(12, 16), "Payment Thank You - Web", 30_000, pending: card == .pending))
        }
        if checking != .missing {
          rows.append(
            row("c", "chk", day(12, 16), "BIRCH BANK CARD PAYMENT", -30_000, pending: checking == .pending))
        }
        refresh(
          &plan, rows, on: day(12, 16),
          balances: [
            "rew": card == .posted ? -60_000 : -90_000, "chk": checking == .posted ? 470_000 : 500_000,
          ])
        let name = "Card \(card), checking \(checking)"
        // Known to have left once the card has it or checking lists it.
        let paid = card == .posted || checking != .missing
        func all(_ plan: Plan, _ state: String) {
          agree(plan, 370_000, name + state)
          // Without paying off cards first, a payment only ever lowers the cash.
          var early = finances
          early.holdCards = false
          let cash = early.safety(early.summary(plan, owner: nil), owner: nil).cash
          precondition(cash == (paid ? 470_000 : 500_000), "\(name + state): \(cash)")
          // It only moved money, so it takes nothing from what's left to spend.
          let budget = plan.automaticBudget!
          precondition(budget.spending == 0 && budget.transfers == 0, name + state)
        }
        all(plan, "")
        var gone = plan
        gone.unlinkBank()
        all(gone, ", disconnected")
        precondition(gone.currentChecking == (paid ? 470_000 : 500_000), name)
        precondition(gone.posted(rewards) == (paid ? 60_000 : 90_000), name)
        precondition(!Register(gone).ahead.contains { $0.note == "Pending at your bank" }, name)
        gone.advance(to: day(12, 28))
        all(gone, ", days later")
        for left in [
          ["rew": BankDestination.card(rewards), "trv": .card(travel)],
          ["chk": .checking, "trv": .card(travel)],
        ] {
          var part = plan
          precondition(part.mapBank(left))
          all(part, left["chk"] == nil ? ", checking left out" : ", card left out")
        }
        // The other side arrives. A payment recorded on the way out isn't recorded again.
        var next = gone
        next.feed.linked = true
        next.feed.accounts = linked(on: day(12, 28)).feed.accounts
        precondition(next.mapBank(["chk": .checking, "rew": .card(rewards), "trv": .card(travel)]))
        refresh(
          &next,
          old + [
            row("p", "rew", day(12, 16), "Payment Thank You - Web", 30_000),
            row("c", "chk", day(12, 16), "BIRCH BANK CARD PAYMENT", -30_000),
          ], on: day(12, 28), balances: ["rew": -60_000, "chk": 470_000])
        agree(next, 370_000, name + ", connected again")
        precondition(next.payments.count == 2 && next.feed.reviewCount == 0, name)
      }
    }
  }

  // The payment is also a bill you scheduled, and checking lists it as pending.
  static func checkPendingBill() {
    var plan = linked(on: day(12, 10))
    plan.manualSchedules = [rewards]
    plan.schedules = [
      CashSchedule(
        rule: Rule(
          name: "Birch Bank card payment", amount: -30_000, start: day(12, 17), until: day(12, 17)))
    ]
    refresh(
      &plan,
      [
        row("p", "rew", day(12, 15), "Payment Thank You - Web", 30_000),
        row("c", "chk", day(12, 16), "BIRCH BANK CARD PAYMENT", -30_000, pending: true),
      ], on: day(12, 16), balances: ["rew": -60_000])
    let known = total(plan)
    precondition(worth(plan) == 370_000 && plan.automaticBudget!.bills == 30_000)
    plan.unlinkBank()
    precondition(worth(plan) == 370_000 && total(plan) == known && plan.currentChecking == 470_000)
  }

  // "Electronic payment" for exactly what one card owes pays that card, on every page. Anything
  // less certain is money out until the card shows it.
  static func checkVagueText() {
    for pending in [true, false] {
      var plan = linked(on: day(12, 10))
      let vague = row("c", "chk", day(12, 16), "Electronic Payment", -90_000, pending: pending)
      refresh(&plan, [vague], on: day(12, 16), balances: ["chk": pending ? 500_000 : 410_000])
      let name = "Pending \(pending)"
      // $5,000, less what both cards owe.
      agree(plan, 370_000, name)
      precondition(estimates(plan).map(\.amount).reduce(0, +) == -40_000, name)
      var gone = plan
      gone.unlinkBank()
      precondition(worth(gone) == 370_000 && ledger(gone) == 370_000, name + ", disconnected")
      precondition(gone.currentChecking == 410_000 && gone.posted(rewards) == 0, name)
      gone.record(gone.newCharge(on: rewards, name: "Snack", amount: 1_000))
      precondition(worth(gone) == 369_000 && ledger(gone) == 369_000, name)
      // Once the card owes something else, only the card can say what it was.
      let more = row("t", "rew", day(12, 17), "Fern Grocer", -2_000)
      let posted = row("c", "chk", day(12, 16), "Electronic Payment", -90_000)
      refresh(&plan, [more, posted], on: day(12, 17), balances: ["chk": 410_000, "rew": -92_000])
      agree(plan, 278_000, name + ", after another purchase")
      let paid = row("p", "rew", day(12, 17), "Payment Thank You - Web", 90_000)
      refresh(&plan, [more, posted, paid], on: day(12, 18), balances: ["rew": -2_000])
      precondition(worth(plan) == 368_000 && ledger(plan) == 368_000, name + ", on the card")
      precondition(plan.automaticBudget!.spending == 2_000, name)
    }

    // One payment for the same amount could be all of these instead.
    func none(_ name: String, _ plan: Plan) {
      let cash = AutomaticBudget.cardCash(for: plan)
      precondition(cash.early.isEmpty && cash.moved.isEmpty, "\(name): \(cash.early)")
    }
    func vague(_ cents: Int, _ name: String = "ONLINE PAYMENT") -> BankTransaction {
      row("c", "chk", day(12, 16), name, -cents)
    }
    func paid(_ rows: [BankTransaction], owed: Int, _ change: (inout Plan) -> Void = { _ in }) -> Plan {
      var plan = linked(on: day(12, 10))
      change(&plan)
      refresh(&plan, rows, on: day(12, 16), balances: ["rew": -owed])
      return plan
    }
    // The exact amount, so the rest of these each show one reason not to.
    precondition(AutomaticBudget.cardCash(for: paid([vague(90_000)], owed: 90_000)).early.count == 1)
    none("another amount", paid([vague(88_000)], owed: 90_000))
    none("somebody", paid([vague(90_000, "Quarry Water online payment")], owed: 90_000))
    let bought = row("s", "rew", day(12, 15), "Harbor Outfitters", -50_000)
    none(
      "a card that owes nothing",
      paid([bought, row("r", "rew", day(12, 16), "Harbor Outfitters", 50_000), vague(50_000)], owed: 0))
    none(
      "what it owed the day before",
      paid([row("s", "rew", day(12, 16), "Fern Grocer", -2_000), vague(1_250)], owed: 3_250))
    none("two cards that owe the same", paid([vague(40_000)], owed: 40_000))
    var loan = vague(90_000, "HOLLOW HILL MORTGAGE")
    loan.payment = true
    none("a name on something marked as a payment", paid([loan], owed: 90_000))
    none(
      "a bill due in two days",
      paid([vague(90_000)], owed: 90_000) {
        $0.schedules = [CashSchedule(rule: Rule(name: "Rent", amount: -90_000, start: day(12, 18)))]
      })
    none(
      "a bill you cleared",
      paid([vague(90_000)], owed: 90_000) {
        let rent = CashSchedule(rule: Rule(name: "Rent", amount: -90_000, start: day(12, 15)))
        $0.schedules = [rent]
        $0.advance(to: day(12, 15))
        $0.clearCash(rent, date: day(12, 15))
      })
    none(
      "a payback to someone",
      paid([vague(90_000)], owed: 90_000) {
        $0.setHousehold($0.members + [Member(id: 1, name: "Robin")])
        $0.settlements = [Settlement(date: day(12, 15), member: 1, amount: -90_000)]
      })
    none(
      "a card without its bank",
      paid([vague(90_000)], owed: 90_000) {
        precondition($0.mapBank(["chk": .checking, "trv": .card(travel)]))
        precondition($0.posted(rewards) == 90_000)
      })
    var away = linked(on: day(12, 10))
    let first = row("p", "rew", day(12, 9), "Payment Thank You - Web", 5_000)
    refresh(&away, [first], on: day(12, 10))
    away.paidElsewhere(away.payments[0].id)
    refresh(&away, [first, vague(90_000)], on: day(12, 16))
    none("a card paid from somewhere else", away)

    // One from before the first import never counts, and neither does the old payment of a card
    // that moved to another account.
    for name in ["ONLINE PAYMENT", "BIRCH BANK CARD PAYMENT"] {
      var plan = Plan.personal(on: day(1, 2))
      plan.cardAccounts = linked().cardAccounts
      let left = row("c", "chk", day(12, 30), name, -40_000)
      let accounts = linked(on: day(1, 2), checking: 460_000).feed.accounts + [
        account("new", "Dune Union · Everyday (4444)", -70_000, bank: "Dune Union", updated: day(1, 2))
      ]
      for card in ["rew", "new"] {
        connect(
          &plan, ["chk": .checking, card: .card(rewards), "trv": .card(travel)], accounts, [left],
          on: day(1, 2))
      }
      none("\(name) before the first import", plan)
      precondition(worth(plan) == 350_000 && ledger(plan) == 350_000, "\(name): \(worth(plan))")
    }
  }

  // A loan at a card's bank reads like the card's own payment. It never lowers what the card
  // owes, and a card payment never settles the loan's bill.
  static func checkLoansAtTheCardsBank() {
    let before = [
      row("p0", "rew", day(12, 2), "Payment Thank You - Web", 5_000),
      row("c0", "chk", day(12, 2), "BIRCH BANK CARD PAYMENT", -5_000),
    ]
    func bill(_ name: String, _ cents: Int, _ loan: String? = nil) -> CashSchedule {
      var made = CashSchedule(rule: Rule(name: name, amount: -cents, start: day(12, 16)))
      made.paysLoan = loan
      return made
    }
    func plan(
      _ bills: [CashSchedule], _ rows: [BankTransaction], _ balances: [String: Int],
      on date: Date = day(12, 16), manual: Bool = false
    ) -> Plan {
      var plan = linked(on: day(12, 10))
      plan.feed.accounts.append(
        account("own", "Birch Bank · Truck Loan (6666)", -900_000, bank: "Birch Bank", updated: day(12, 10)))
      plan.feed.setLoans(["own"])
      plan.schedules = bills
      if manual { plan.manualSchedules = [rewards] }
      refresh(&plan, before + rows, on: date, balances: balances)
      return plan
    }
    func same(_ plan: Plan, _ cents: Int, _ name: String) {
      precondition(moving(plan) == 0 && worth(plan) == cents, "\(name): \(worth(plan))")
      var gone = plan
      gone.unlinkBank()
      precondition(gone.payments.count == plan.payments.count, name + ", disconnected")
      precondition(worth(gone) == cents && gone.posted(rewards) == plan.posted(rewards), name)
    }
    // Its own text says it's a loan, or the bill it's matched to does.
    for (text, name) in [
      ("BIRCH BANK AUTO LOAN PAYMENT", "Birch Bank Truck Loan"),
      ("BIRCH BANK MORTGAGE PAYMENT", "Home"), ("BIRCH BANK HOME MTG AUTOPAY", "Birch Bank"),
      ("BIRCH BANK PAYMENT ENDING IN 6666", "Truck"), ("BIRCH BANK PAYMENT", "Birch Bank Truck Loan"),
      ("BIRCH BANK PAYMENT", "Birch Bank payment"),
    ] {
      let left = row("l", "chk", day(12, 16), text, -45_000)
      for (bills, manual) in [
        ([bill(name, 45_000, "own")], false), ([bill(name, 45_000, "own")], true), ([], false),
      ] where !bills.isEmpty || text != "BIRCH BANK PAYMENT" {
        let name = "\(text), \(bills.count) bills, manual \(manual)"
        let plan = plan(bills, [left], ["chk": 455_000], manual: manual)
        same(plan, 325_000, name)
        precondition(plan.automaticBudget!.bills == (bills.isEmpty ? 0 : 45_000), name)
        // A card payment for the same amount is another payment, and it's still on its way.
        let paid = row("p", "rew", day(12, 16), "Payment Thank You - Web", 45_000)
        let both = self.plan(
          both: plan, before + [left, paid], ["rew": -45_000, "chk": 455_000])
        precondition(held(both).map(\.amount) == [-45_000], name + ", with a card payment")
        precondition(worth(both) == 325_000, name)
      }
    }
    // The loan is due today, and only the card's payment has shown up, on either side.
    for manual in [false, true] {
      for cents in [30_000, 45_000] {
        for name in ["Birch Bank Truck Loan", "Birch Bank mortgage payment", "Birch Bank payment"] {
          var bills = [bill(name, 45_000, "own")]
          // The bank calls both by its own name.
          bills[0].rule.merchant = "birch bank"
          let paid = row("p", "rew", day(12, 16), "Payment Thank You - Web", cents)
          let left = row(
            "c", "chk", day(12, 16), "BIRCH BANK CARD PAYMENT", -cents, payee: "Birch Bank")
          for (rows, balances) in [
            ([paid], ["rew": -90_000 + cents]), ([left], ["chk": 500_000 - cents]),
            ([paid, left], ["rew": -90_000 + cents, "chk": 500_000 - cents]),
          ] {
            let plan = plan(bills, rows, balances, manual: manual)
            let title = "\(name), \(cents), \(rows.map(\.id)), manual \(manual)"
            precondition(worth(plan) == 370_000, "\(title): \(worth(plan))")
            precondition(
              plan.flows.contains { $0.name == name && $0.amount == -45_000 }, title + ": the bill")
          }
        }
      }
    }
  }
  private static func plan(
    both plan: Plan, _ rows: [BankTransaction], _ balances: [String: Int]
  ) -> Plan {
    var plan = plan
    refresh(&plan, rows, balances: balances)
    return plan
  }

  // Two cards at one bank share the text of their payments. One card gets it, everywhere.
  static func checkTwoCardsAtOneBank() {
    let rows = [
      row("p0", "rew", day(12, 2), "Payment Thank You - Web", 5_000),
      row("c0", "chk", day(12, 2), "BIRCH BANK CARD PAYMENT", -5_000),
      row("p1", "trv", day(12, 3), "Payment Thank You - Web", 6_000),
      row("c1", "chk", day(12, 3), "BIRCH BANK CARD PAYMENT", -6_000),
    ]
    func paid(_ cents: Int, days: [Card: Int] = [:], _ bills: [CashSchedule] = []) -> Plan {
      var plan = Plan.personal(on: day(12, 10))
      plan.cardAccounts = linked().cardAccounts
      var accounts = linked(on: day(12, 10)).feed.accounts
      accounts[2] = account(
        "trv", "Birch Bank · Travel (3333)", -40_000, bank: "Birch Bank", updated: day(12, 10))
      connect(
        &plan, ["chk": .checking, "rew": .card(rewards), "trv": .card(travel)], accounts, rows,
        on: day(12, 10))
      plan.paymentDay = days
      plan.schedules = bills
      if !bills.isEmpty { plan.manualSchedules = [travel] }
      refresh(
        &plan, rows + [row("c", "chk", day(12, 16), "BIRCH BANK CARD PAYMENT", -cents)],
        on: day(12, 16), balances: ["chk": 500_000 - cents])
      return plan
    }
    func check(_ plan: Plan, _ card: Card, _ name: String) {
      let cash = AutomaticBudget.cardCash(for: plan)
      precondition(cash.early.map(\.card) == [card] && cash.moved["c"] == card, name)
      precondition(worth(plan) == 370_000, name)
    }
    check(paid(40_000), travel, "what one owes")
    check(paid(90_000, days: [travel: 17]), rewards, "what one owes, with the other due")
    check(paid(5_500, days: [rewards: 28, travel: 17]), travel, "due the next day")
    check(paid(5_500, days: [rewards: 28, travel: 3]), rewards, "neither due")
    check(paid(5_500), rewards, "what's owed the most on")
    // Its own bill is settled by the card it went to, and not by the other one's payment.
    let own = CashSchedule(rule: Rule(name: "Travel payment", amount: -5_500, start: day(12, 17)))
    let settled = paid(5_500, days: [rewards: 28, travel: 17], [own])
    check(settled, travel, "its own bill")
    precondition(!settled.flows.contains { $0.name == "Travel payment" })
    // Disconnecting records the best guess. Once the other card shows the payment, that's gone.
    var again = paid(5_500)
    again.unlinkBank()
    connect(
      &again, ["chk": .checking, "rew": .card(rewards), "trv": .card(travel)],
      [account("chk", "Alder Bank · Checking (1111)", 494_500, bank: "Alder Bank", updated: day(12, 18)),
        account("rew", "Birch Bank · Rewards (2222)", -90_000, bank: "Birch Bank", updated: day(12, 18)),
        account("trv", "Birch Bank · Travel (3333)", -34_500, bank: "Birch Bank", updated: day(12, 18))],
      rows + [row("c", "chk", day(12, 16), "BIRCH BANK CARD PAYMENT", -5_500),
        row("p", "trv", day(12, 17), "Payment Thank You - Web", 5_500)], on: day(12, 18))
    precondition(again.payments.filter { $0.amount == 5_500 }.map(\.card) == [travel])
    for gone in ["", "rew", "trv"] {
      var part = again
      precondition(part.mapBank(part.feed.mapping.filter { $0.key != gone }))
      let cash = AutomaticBudget.cardCash(for: part)
      precondition(cash.onTheWay.isEmpty && cash.early.isEmpty && worth(part) == 370_000, "without \(gone)")
    }
  }

  // The order things were saved in changes nothing. A restart can read them in another one.
  static func checkFixedOrder() {
    var seen = Set<[Int]>()
    for seed in 0..<12 {
      let first = day(1, 2)
      func old(_ id: String, _ account: String, _ date: Date, _ name: String, _ cents: Int) -> BankTransaction {
        row("\(id)\(seed * 7919)", account, date, name, cents)
      }
      let thanks = "Payment Thank You - Web", text = "BIRCH BANK CARD PAYMENT"
      let rows = [
        old("a", "rew", day(12, 2).plus(-33), thanks, 20_000), old("b", "rew", day(12, 2).plus(-33), thanks, 5_000),
        old("c", "rew", day(12, 2), thanks, 20_000), old("d", "chk", day(12, 2), text, -20_000),
        old("e", "rew", day(12, 2).plus(-70), "Harbor Outfitters", -200_000),
        old("f", "chk", day(12, 30), text, -9_000), old("g", "chk", day(12, 30), text, -4_000),
        old("h", "chk", day(12, 30), text, -2_500), old("i", "chk", day(12, 30), text, -1_500),
      ]
      var plan = Plan.personal(on: first)
      plan.cardAccounts = linked().cardAccounts
      var accounts = linked(on: first, owed: 45_000).feed.accounts
      accounts[2] = account(
        "trv", "Birch Bank · Travel (3333)", -40_000, bank: "Birch Bank", updated: first)
      connect(
        &plan, ["chk": .checking, "rew": .card(rewards), "trv": .card(travel)], accounts, rows,
        on: first)
      let cash = AutomaticBudget.cardCash(for: plan), dues = plan.likelyDues()
      seen.insert(
        [rewards, travel].flatMap { [cash.owedLess[$0] ?? 0, dues[$0]?.amount ?? 0] })
    }
    precondition(seen.count == 1, "\(seen)")
  }

  // You cleared the card payment you scheduled, so checking already has it.
  static func checkClearedPayoff() {
    var plan = linked(on: day(12, 10))
    plan.manualSchedules = [rewards]
    let bill = CashSchedule(
      rule: Rule(
        name: "Birch Bank card payment", amount: -30_000, start: day(12, 15), until: day(12, 15)))
    plan.schedules = [bill]
    let paid = row("p", "rew", day(12, 15), "Payment Thank You - Web", 30_000)
    refresh(&plan, [paid], on: day(12, 16), balances: ["rew": -60_000])
    precondition(held(plan).map(\.amount) == [-30_000] && worth(plan) == 370_000)
    plan.clearCash(bill, date: day(12, 15))
    func check(_ plan: Plan, _ cents: Int, _ held: [Int], _ name: String) {
      let statement = finances.summary(plan, owner: nil)
      precondition(CardChecks.held(plan).map(\.amount) == held, name)
      precondition(statement.leaving == -held.reduce(0, +), "\(name): \(statement.leaving)")
      precondition(statement.worth == cents, "\(name): \(statement.worth)")
      precondition(finances.safety(statement, owner: nil).cash == cents, name)
      var gone = plan
      gone.unlinkBank()
      precondition(worth(gone) == cents, "\(name), disconnected: \(worth(gone))")
      precondition(gone.currentChecking == 500_000 + held.reduce(0, +), name)
    }
    check(plan, 400_000, [], "Cleared")
    // It says nothing about a second payment the same week.
    let more = row("q", "rew", day(12, 14), "Payment Thank You - Web", 4_000)
    refresh(&plan, [more, paid], on: day(12, 17), balances: ["rew": -56_000])
    check(plan, 400_000, [-4_000], "Two payments")
  }

  // Like `refresh`, but these accounts fail and keep their last balance and date.
  static func refresh(
    _ plan: inout Plan, _ rows: [BankTransaction], on now: Date, balances: [String: Int] = [:],
    since: Date? = nil, failing: Set<String>
  ) {
    plan.advance(to: now)
    let accounts = plan.feed.accounts.map { old in
      let failed = failing.contains(old.id)
      var next = account(
        old.id, old.name, balances[old.id] ?? old.balance, bank: old.institution!,
        updated: failed ? old.updated : now)
      if failed { next.issue = "Sign in again" }
      return next
    }
    plan.receiveBank(
      BankBatch(accounts: accounts, transactions: rows),
      window: DateInterval(start: since ?? min(plan.periodStart, now.plus(-10)), end: now), now: now)
  }

  // A payment waits a week for every account that could still show it. One that stopped
  // updating can't make it wait for good.
  static func checkAccountsThatStopped() {
    let old = [
      row("p0", "rew", day(12, 2), "Payment Thank You - Web", 5_000),
      row("c0", "chk", day(12, 2), "BIRCH BANK CARD PAYMENT", -5_000),
    ]
    let start = day(12, 1)
    var two = linked(on: start)
    two.feed.accounts.append(
      account("two", "Dune Bank · Checking (4444)", 100_000, bank: "Dune Bank", updated: start))
    precondition(
      two.mapBank([
        "chk": .checking, "two": .checking, "rew": .card(rewards), "trv": .card(travel),
      ]))
    refresh(&two, old, on: day(12, 3))
    // On the card the 14th and never in checking. Which days is it held?
    func days(_ text: String, _ failing: (Int) -> Set<String>) -> [Int] {
      var plan = two
      return (14...31).filter { date in
        refresh(
          &plan, old + [row("p", "rew", day(12, 14), text, 30_000)], on: day(12, date),
          balances: ["rew": -60_000], failing: failing(date))
        return !held(plan).isEmpty
      }
    }
    precondition(days("Payment Thank You - Web") { _ in [] } == Array(14...20))
    precondition(days("Payment Thank You - Web") { _ in ["two"] } == Array(14...20))
    // The second account was last read the 18th. It gets until the 21st, not just until the
    // first one has had its week. After that nobody expects it to update.
    precondition(days("Payment Thank You - Web") { $0 > 18 ? ["two"] : [] } == Array(14...24))
    // The card's text says the first account paid it, so only that one matters.
    precondition(
      days("Payment from account ...1111") { $0 > 18 ? ["two"] : [] } == Array(14...20))

    // Two cards at one bank, and one of them stopped.
    var cards = linked(on: start)
    let cash = Card()
    cards.cardAccounts.append(CardAccount(id: cash, name: "Cash"))
    cards.feed.accounts.append(
      account("csh", "Birch Bank · Cash (5555)", -50_000, bank: "Birch Bank", updated: start))
    precondition(
      cards.mapBank([
        "chk": .checking, "csh": .card(cash), "rew": .card(rewards), "trv": .card(travel),
      ]))
    refresh(&cards, old, on: day(12, 3))
    for failing in [Set<String>(), ["csh"], ["rew", "csh"]] {
      var plan = cards
      let less = (14...31).filter { date in
        refresh(
          &plan, old + [row("c", "chk", day(12, 14), "BIRCH BANK CARD PAYMENT", -30_000)],
          on: day(12, date), balances: ["chk": 470_000], failing: failing)
        return moving(plan) != 0
      }
      precondition(less == Array(14...20), "\(failing): \(less)")
    }
  }

  // Years of history name the card's bank over and over. Reading it stays quick.
  static func checkManyEntries() {
    var plan = linked()
    refresh(
      &plan,
      [
        row("p0", "rew", day(12, 2), "Payment Thank You - Web", 5_000),
        row("c0", "chk", day(12, 2), "BIRCH BANK CARD PAYMENT", -5_000),
      ])
    for i in 0..<500 {
      let entry = row("e\(i)", "chk", now.plus(-(i % 6)), "BIRCH BANK CARD PAYMENT", -(10_000 + i))
      plan.feed.records[entry.id] = BankRecord(
        transaction: entry, destination: .checking, status: .checking)
    }
    let rows = plan.feed.checkingTransactions.map { ($0, cal.startOfDay(for: $0.date)) }
    let clock = ContinuousClock()
    var cards: CardCash?
    let time = clock.measure { cards = CardCash(plan, rows: rows) { _ in nil } }
    precondition(cards!.moved.count == 501 && cards!.early.count == 500)
    // It took seven seconds when every entry was compared with every other one.
    precondition(time < .seconds(2), "\(time)")
  }

  // Ten cards, 5,000 entries and 200 payments that name nobody. A busy Mac gets plenty of room.
  static func checkLargeBudget() {
    var plan = linked()
    let cards = [rewards, travel] + (3...10).map { _ in Card() }
    var mapping = plan.feed.mapping
    for (i, card) in cards.enumerated().dropFirst(2) {
      plan.cardAccounts.append(CardAccount(id: card, name: "Card \(i)"))
      plan.feed.accounts.append(
        account("c\(i)", "Dune Union · Everyday (700\(i))", -80_000 - i, bank: "Dune Union"))
      mapping["c\(i)"] = .card(card)
    }
    precondition(plan.mapBank(mapping))
    for i in 0..<5_000 {
      let date = now.plus(-(i % 17)), vague = i % 24 == 0
      let card = i % 2 == 0 ? nil : cards[i / 2 % 10]
      let entry = row(
        "e\(i)", card == nil ? "chk" : "card", date, vague && card == nil ? "ONLINE PAYMENT" : "Fern Grocer",
        -(1_000 + i))
      var record = BankRecord(
        transaction: entry, destination: card.map(BankDestination.card) ?? .checking,
        status: .checking)
      if let card {
        var charge = plan.newCharge(on: card, name: entry.name, amount: -entry.amount)
        charge.purchaseDate = date
        plan.charges.append(charge)
        record.status = .charge(charge.id)
      }
      plan.feed.records[entry.id] = record
    }
    let time = ContinuousClock().measure { _ = AutomaticBudget.cardCash(for: plan) }
    if ProcessInfo.processInfo.environment["TIMES"] != nil { print("Large budget: \(time)") }
    precondition(time < .seconds(5), "\(time)")
  }

  // What's kept from before the first import counts once, and only claims the days it covers.
  static func checkEarlierRows() throws {
    let first = day(12, 1)
    let bought = row("o", "rew", first.plus(-26), "Fern Grocer", -40_000)
    let paid = row("p", "rew", first.plus(-6), "Payment Thank You - Web", 12_000)
    let left = row("c", "chk", first.plus(-6), "BIRCH BANK CARD PAYMENT", -12_000)
    let rows = [bought, paid, left, row("n", "rew", day(12, 10), "Harbor Outfitters", -20_000)]
    let since = now.plus(-80)
    func start(failing: Set<String> = []) -> Plan {
      var plan = linked()
      plan.manualSchedules = [travel]
      plan.paymentDay[rewards] = 28
      refresh(&plan, [], on: now, since: first, failing: [])
      refresh(&plan, rows, on: now, since: since, failing: failing)
      return plan
    }
    var plan = start()
    precondition(Set(plan.feed.earlier!.keys) == ["o", "p", "c"])
    // A period that starts earlier makes two of them activity.
    plan.periodStart = first.plus(-10)
    refresh(&plan, rows, on: now, since: since, failing: [])
    precondition(plan.feed.records["p"] != nil && plan.feed.records["c"] != nil)
    precondition(Set(plan.feed.earlier!.keys) == ["o"], "\(plan.feed.earlier!.keys)")

    // An account that failed sent nothing, so nothing is known about its earlier days.
    let failed = start(failing: ["rew"])
    precondition(failed.feed.knownSince(rewards) == first)
    precondition(failed.feed.knownSince(travel) == since && failed.feed.checkingSince == since)
    let half = start(failing: ["chk"])
    precondition(half.feed.checkingSince == first && half.feed.knownSince(rewards) == since)

    // Weeks without a bank leave a gap. The history starts again with the new connection, and
    // rows that come back under new IDs aren't there twice.
    var gap = start()
    precondition(gap.feed.knownSince(rewards) == since && gap.feed.checkingSince == since)
    gap.unlinkBank()
    let later = day(1, 20)
    gap.advance(to: later)
    gap.feed.linked = true
    gap.feed.accounts = linked(on: later).feed.accounts
    precondition(gap.mapBank(["chk": .checking, "rew": .card(rewards), "trv": .card(travel)]))
    refresh(&gap, [], on: later, since: day(1, 10), failing: [])
    precondition(gap.feed.knownSince(rewards) == day(1, 10))
    precondition(gap.feed.checkingSince == day(1, 10))
    let again = [bought, paid, left].map {
      row($0.id + "-new", $0.account, $0.date, $0.name, $0.amount)
    }
    refresh(&gap, again, on: later, since: first.plus(-30), failing: [])
    precondition(
      Set(gap.feed.earlier!.keys) == ["o-new", "p-new", "c-new"], "\(gap.feed.earlier!.keys)")
    precondition(gap.feed.knownSince(rewards) == first.plus(-30))
    let copy = try JSONDecoder().decode(Plan.self, from: JSONEncoder().encode(gap))
    precondition(copy == gap)
  }

  // A card can move to another account. What the first one did before isn't on the new one.
  static func checkSwappedAccounts() {
    let start = day(12, 18).plus(-80)
    func rows(_ account: String, _ name: String, _ cents: Int) -> [BankTransaction] {
      [
        row(account + "a", account, day(12, 1).plus(-20), "Harbor Outfitters", -cents),
        row(account + "p", account, day(12, 1).plus(-4), "Payment Thank You - Web", cents),
        row(account + "c", "chk", day(12, 1).plus(-3), name + " CARD PAYMENT", -cents),
        row(account + "b", account, day(12, 1).plus(-1), "Fern Grocer", -cents),
        row(account + "n", account, day(12, 5), "Tidewater Books", -cents - 100),
      ]
    }
    func open(_ cards: [String]) -> Plan {
      var plan = linked(owed: 60_000)
      plan.feed.accounts.append(account("new", "Dune Union · Everyday (4444)", -70_000, bank: "Dune Union"))
      let old = rows("rew", "BIRCH BANK", 20_000), new = rows("new", "DUNE UNION", 30_000)
      for card in cards {
        precondition(plan.mapBank(["chk": .checking, card: .card(rewards), "trv": .card(travel)]))
        refresh(&plan, (old + new).filter { $0.account != (card == "rew" ? "new" : "rew") }, since: start)
      }
      return plan
    }
    let fresh = open(["new"]), swapped = open(["rew", "new"])
    func own(_ plan: Plan) -> Int {
      plan.feed.earlier!.values.filter { $0.card == rewards && $0.former != true }.count
    }
    precondition(own(swapped) == 3 && own(fresh) == 3)
    precondition(swapped.feed.knownSince(rewards) == fresh.feed.knownSince(rewards))
    precondition(estimates(swapped).map(\.amount) == estimates(fresh).map(\.amount))
    precondition(swapped.likelyDues() == fresh.likelyDues() && worth(swapped) == worth(fresh))
    // Before the next refresh nobody knows what the new account did, so plan for all of it.
    var waiting = open(["rew"])
    precondition(waiting.mapBank(["chk": .checking, "new": .card(rewards), "trv": .card(travel)]))
    precondition(own(waiting) == 0)
    precondition(waiting.feed.knownSince(rewards) == nil)
    precondition(waiting.likelyDues()[rewards]?.amount == 70_000)
    // What was pending at the old account, or on its way there, isn't owed on the new one.
    let mine: [String: BankDestination] = [
      "chk": .checking, "rew": .card(rewards), "trv": .card(travel),
    ]
    let next: [String: BankDestination] = [
      "chk": .checking, "new": .card(rewards), "trv": .card(travel),
    ]
    var moved = open(["rew"])
    let hold = row("h", "rew", day(12, 17), "Harbor Outfitters", -5_000, pending: true)
    let paid = row("c", "chk", day(12, 17), "BIRCH BANK CARD PAYMENT", -6_000)
    refresh(&moved, [hold, paid], balances: ["chk": 494_000])
    precondition(moved.pending(rewards) == 5_000 && moving(moved) == -6_000, "\(moving(moved))")
    let elsewhere = moved.feed.accounts
    precondition(moved.mapBank(next))
    precondition(moved.pending(rewards) == 0 && moving(moved) == 0, "\(moving(moved))")
    precondition(moved.mapBank(mine) && moved.pending(rewards) == 5_000)
    // Disconnecting records the payment. The new account still never gets it.
    moved.unlinkBank()
    connect(&moved, next, elsewhere, [paid], on: now)
    precondition(moving(moved) == 0 && worth(moved) == 494_000 - 110_000, "\(moving(moved))")
    // A payment to the old account from around the first import only moved money, whichever side
    // came first. That stays true after the switch.
    for (card, out) in [(day(12, 30), day(1, 1)), (day(1, 1), day(12, 30))] {
      let first = day(1, 2)
      let sides = [
        row("p", "rew", card, "Payment Thank You - Web", 6_000),
        row("c", "chk", out, "BIRCH BANK CARD PAYMENT", -6_000),
      ]
      func accounts(_ date: Date) -> [BankAccount] {
        linked(on: date).feed.accounts + [
          account("new", "Dune Union · Everyday (4444)", -70_000, bank: "Dune Union", updated: date)
        ]
      }
      for offline in [false, true] {
        var plan = Plan.personal(on: first)
        plan.cardAccounts = linked().cardAccounts
        connect(&plan, mine, accounts(first), sides, on: first)
        func check(_ state: String, _ cents: Int) {
          let name = "\(card.brief), \(offline ? "offline" : "linked"), \(state)"
          precondition(plan.automaticBudget!.remaining == 0, name)
          precondition(moving(plan) == 0 && worth(plan) == cents, "\(name): \(worth(plan))")
        }
        check("first setup", 370_000)
        if offline { plan.unlinkBank() }
        connect(&plan, next, accounts(first), sides, on: first)
        check("the new account", 390_000)
        refresh(&plan, sides, on: day(1, 3), since: day(12, 25))
        check("a refresh", 390_000)
        connect(&plan, mine, accounts(day(1, 3)), sides, on: day(1, 3))
        check("the old account again", 370_000)
        precondition(plan.feed.earlier!.count == 1)
      }
    }
    // How the old account was paid says nothing about the new one.
    var later = linked(on: day(12, 1))
    later.feed.accounts.append(
      account(
        "new", "Dune Union · Everyday (4444)", -70_000, bank: "Dune Union", updated: day(12, 1)))
    refresh(&later, [row("p", "rew", day(12, 2), "Payment Thank You - Web", 6_000)], on: day(12, 14))
    precondition(later.mapBank(next))
    refresh(&later, [row("q", "new", day(12, 13), "Payment Thank You - Web", 8_000)], on: day(12, 14))
    precondition(held(later).map(\.amount) == [-8_000], "\(held(later))")
    // Another checking account beside the first keeps what's known, for the days both cover.
    var beside = open(["rew"])
    let kept = beside.feed.earlier
    precondition(
      beside.mapBank([
        "chk": .checking, "new": .checking, "rew": .card(rewards), "trv": .card(travel),
      ]))
    precondition(beside.feed.earlier == kept && beside.feed.checkingSince == nil)
  }

  // Two equal payments aren't an installment when what was bought before the first is all
  // there was to pay. That purchase is almost four months old by the time it matters.
  static func checkOldestRows() {
    let start = day(12, 18), later = day(12, 18).plus(30)
    let rows = [
      row("a", "rew", later.plus(-109), "Harbor Outfitters", -30_000),
      row("p1", "rew", later.plus(-90), "Payment Thank You - Web", 30_000),
      row("b", "rew", later.plus(-80), "Fern Grocer", -20_000),
      row("c", "rew", later.plus(-60), "Fern Grocer", -30_000),
      row("p2", "rew", later.plus(-45), "Payment Thank You - Web", 30_000),
    ]
    var plan = linked(owed: 50_000)
    plan.paymentDay = [rewards: 21]
    refresh(&plan, rows, on: start, since: start.plus(-89))
    refresh(&plan, [], on: later)
    let due = plan.likelyDues()[rewards]!
    precondition(due.note == "Estimate of your last statement" && due.amount == 50_000, "\(due)")
    // Months later the oldest rows are gone, and nothing claims to know those days.
    for day in stride(from: 40, through: 120, by: 10) {
      refresh(&plan, [], on: start.plus(day))
      let first = plan.feed.knownSince(rewards)!
      precondition(first >= start.plus(day - 120), "\(day)")
      precondition(plan.feed.earlier?.values.allSatisfy { $0.date >= start.plus(day - 120) } != false)
    }
  }

  // Some banks only write "ACH withdrawal". Around the start of the period, the amount and the
  // day still say it paid the card.
  static func checkUnnamedDebits() {
    let first = day(12, 1), on = day(12, 3)
    func plan(_ card: Date, _ checking: Date?, _ amount: Int = 30_000) -> Plan {
      var plan = linked(on: on)
      var rows = [row("p", "rew", card, "Payment Thank You - Web", 30_000)]
      if let checking { rows.append(row("c", "chk", checking, "ACH WITHDRAWAL", -amount)) }
      refresh(&plan, rows, on: on, since: on.plus(-60), failing: [])
      return plan
    }
    for (card, checking) in [
      (first.plus(-2), first.plus(-1)), (first.plus(-2), first), (first.plus(-1), day(12, 2)),
      (day(12, 2), first.plus(-1)),
    ] {
      let name = "\(card.brief), \(checking.brief)"
      let plan = plan(card, checking)
      precondition(held(plan).isEmpty && worth(plan) == 370_000, name)
      precondition(plan.automaticBudget!.spending == 0, name)
      if checking < first { precondition(plan.feed.earlier?["c"]?.pays == nil, name) }
    }
    // Another amount, or two weeks apart, is something else.
    for other in [plan(first.plus(-2), first, 29_900), plan(first.plus(-12), first)] {
      precondition(other.automaticBudget!.spending > 0)
    }
    // Checking never shows it. The Ledger still has a way to say so, and it lasts.
    var away = plan(first.plus(-2), nil)
    precondition(held(away).map(\.amount) == [-30_000])
    guard case .paying(let id)? = Register(away).ahead.first(where: { $0.note?.hasPrefix("On its") == true })?.source
    else { fatalError("The payment needs its own row") }
    precondition(away.cardPayment(id)?.amount == 30_000 && away.cardPayment(id)?.card == rewards)
    away.paidElsewhere(id)
    precondition(held(away).isEmpty)
    refresh(
      &away, [row("p", "rew", first.plus(-2), "Payment Thank You - Web", 30_000)], on: day(12, 4),
      since: on.plus(-60), failing: [])
    precondition(held(away).isEmpty && away.cardPayment(id) != nil)
  }

  // Someone who schedules a card's payment sees it once, for what the card really got.
  static func checkScheduledPayoff() {
    var plan = linked(on: day(12, 10))
    plan.manualSchedules = [rewards]
    plan.schedules = [
      CashSchedule(
        rule: Rule(
          name: "Rewards payment", amount: -28_000, start: day(12, 17), frequency: .monthly,
          until: plan.limit))
    ]
    refresh(&plan, [row("p", "rew", day(12, 16), "Payment Thank You - Web", 30_000)], on: day(12, 16),
      balances: ["rew": -60_000])
    func outflow(_ plan: Plan) -> Int {
      plan.flows.filter { $0.amount < 0 && !$0.isAllowance && $0.date < day(1, 1) }
        .filter { if case .card = $0.origin { false } else { true } }.reduce(0) { $0 - $1.amount }
    }
    precondition(held(plan).count == 1 && outflow(plan) == 30_000)
    precondition(plan.automaticBudget!.bills == 30_000)
    refresh(
      &plan,
      [
        row("p", "rew", day(12, 16), "Payment Thank You - Web", 30_000),
        row("c", "chk", day(12, 18), "BIRCH BANK CARD PAYMENT", -30_000),
      ], on: day(12, 18), balances: ["chk": 470_000])
    precondition(held(plan).isEmpty && plan.payments.count == 1)
    // It has left checking now, for another amount, and it's still the payment you scheduled.
    precondition(outflow(plan) == 0 && plan.automaticBudget!.bills == 30_000)

    // Without the bank, one that was on its way has left. It isn't planned again.
    func schedule(
      _ rows: [BankTransaction], _ balances: [String: Int], on date: Date = day(12, 16)
    ) -> Plan {
      var plan = linked(on: day(12, 10))
      plan.manualSchedules = [rewards]
      plan.schedules = [
        CashSchedule(rule: Rule(name: "Birch Bank card payment", amount: -28_000, start: day(12, 17)))
      ]
      let before = [
        row("p0", "rew", day(12, 2), "Payment Thank You - Web", 5_000),
        row("c0", "chk", day(12, 2), "BIRCH BANK CARD PAYMENT", -5_000),
      ]
      refresh(&plan, before + rows, on: date, balances: balances)
      return plan
    }
    for cents in [28_000, 30_000] {
      let paid = row("p", "rew", day(12, 16), "Payment Thank You - Web", cents)
      var gone = schedule([paid], ["rew": -90_000 + cents])
      let known = total(gone), left = gone.automaticBudget!.remaining
      precondition(outflow(gone) == cents)
      gone.unlinkBank()
      precondition(total(gone) == known && outflow(gone) == 0, "\(cents): \(total(gone))")
      precondition(gone.automaticBudget!.remaining == left && gone.currentChecking == 500_000 - cents)
      gone.advance(to: day(12, 20))
      precondition(total(gone) == known && gone.overdueCash.isEmpty)
    }
    // The same when checking shows it too. By then only the bill's name says which card it's for.
    var both = schedule(
      [
        row("p", "rew", day(12, 16), "Payment Thank You - Web", 30_000),
        row("c", "chk", day(12, 16), "BIRCH BANK CARD PAYMENT", -30_000),
      ], ["rew": -60_000, "chk": 470_000])
    precondition(both.automaticBudget!.bills == 30_000)
    both.unlinkBank()
    precondition(both.automaticBudget!.bills == 30_000, "\(both.automaticBudget!.bills)")
    // Checking shows it first, without a name. It pays the bill, and the card says the rest.
    let left = row("c", "chk", day(12, 17), "ONLINE PAYMENT", -28_000)
    var vague = schedule([left], ["chk": 472_000], on: day(12, 17))
    precondition(worth(vague) == 342_000 && outflow(vague) == 0, "\(worth(vague))")
    refresh(
      &vague, [left, row("p", "rew", day(12, 18), "Payment Thank You - Web", 28_000)],
      on: day(12, 18), balances: ["rew": -62_000])
    precondition(worth(vague) == 370_000 && outflow(vague) == 0, "\(worth(vague))")
    // A bill can have any name. The exact amount says it's the payment the card shows, and
    // nothing else does.
    for (name, loan) in [("Visa", nil), ("Visa", "own"), ("Rent", nil)] {
      var named = linked(on: day(12, 10))
      named.manualSchedules = [rewards]
      named.schedules = [CashSchedule(rule: Rule(name: name, amount: -28_000, start: day(12, 17)))]
      named.schedules[0].paysLoan = loan
      if name == "Rent" {
        named.schedules.append(
          CashSchedule(rule: Rule(name: "Rewards payment", amount: -28_000, start: day(12, 20))))
      }
      let paid = row("p", "rew", day(12, 16), "Payment Thank You - Web", 28_000)
      refresh(&named, [paid], on: day(12, 16), balances: ["rew": -62_000])
      let other = loan == nil && name == "Visa" ? 0 : 28_000
      precondition(outflow(named) == 28_000 + other, "\(name): \(outflow(named))")
      let entry = row("c", "chk", day(12, 17), "ACH WITHDRAWAL", -28_000)
      refresh(&named, [paid, entry], on: day(12, 17), balances: ["chk": 472_000])
      precondition(worth(named) == (loan == nil && name == "Visa" ? 370_000 : 342_000), name)
    }
    // A little extra a week before isn't the payment you scheduled.
    let extra = row("p", "rew", day(12, 11), "Payment Thank You - Web", 4_000)
    precondition(outflow(schedule([extra], ["rew": -86_000])) == 32_000)
  }

  // A card's payment is never taken for a bill that doesn't name the card, even when both are
  // for the same amount.
  static func checkBillNames() {
    func planned(_ bill: String, scheduled: Bool = false, linked bank: Bool = true, _ cents: Int = 50_000)
      -> Plan
    {
      var plan = linked(on: day(12, 10))
      if !bank { precondition(plan.mapBank(["chk": .checking, "trv": .card(travel)])) }
      if scheduled { plan.manualSchedules = [rewards] }
      plan.schedules = [
        CashSchedule(rule: Rule(name: bill, amount: -cents, start: day(12, 18), frequency: .monthly))
      ]
      if bank {
        refresh(
          &plan, [row("p", "rew", day(12, 16), "Payment Thank You - Web", 50_000)], on: day(12, 16),
          balances: ["rew": -40_000])
      } else {
        plan.advance(to: day(12, 16))
        plan.payments.append(CardPayment(card: rewards, amount: 50_000, date: day(12, 16)))
      }
      precondition(held(plan).map(\.amount) == [-50_000], bill)
      return plan
    }
    // What still leaves checking this month, without what the app plans for the cards itself.
    func leaves(_ plan: Plan) -> Int {
      plan.flows.filter { $0.amount < 0 && !$0.isAllowance && $0.date < day(1, 1) }
        .filter { if case .card = $0.origin { false } else { true } }.reduce(0) { $0 - $1.amount }
    }
    for bill in ["Rent payment", "Auto Pay", "Bill Pay", "Online payment", "Car insurance payment"] {
      for bank in [true, false] {
        precondition(leaves(planned(bill, linked: bank)) == 100_000, "\(bill), linked: \(bank)")
      }
    }
    for bill in ["Birch Bank card payment", "Birch Bank autopay", "Birch Bank"] {
      precondition(leaves(planned(bill)) == 50_000, bill)
      precondition(leaves(planned(bill, linked: false)) == 100_000, bill + ", not linked")
    }
    // When you schedule the card yourself, its bill can have a plainer name and a round amount.
    for (bill, bank, once) in [
      ("Card payment", true, true), ("Card payment", false, true), ("Rent payment", true, false),
      ("Rent payment", false, false), ("Birch Bank card payment", false, true),
    ] {
      let plan = planned(bill, scheduled: true, linked: bank, 48_000)
      precondition(leaves(plan) == (once ? 50_000 : 98_000), "\(bill), linked: \(bank)")
    }
  }

  // Once a card moves to another account, its old payment is still its own. It doesn't show
  // that another card's payment has left checking.
  static func checkMovedPayment() {
    var plan = Plan.personal(on: day(1, 2))
    plan.cardAccounts = linked().cardAccounts
    let left = row("c", "chk", day(12, 30), "BIRCH BANK CARD PAYMENT", -40_000)
    let accounts = linked(on: day(1, 2)).feed.accounts + [
      account("new", "Dune Union · Everyday (4444)", -70_000, bank: "Dune Union", updated: day(1, 2))
    ]
    for card in ["rew", "new"] {
      connect(
        &plan, ["chk": .checking, card: .card(rewards), "trv": .card(travel)], accounts, [left],
        on: day(1, 2))
      var paid = plan
      let other = row("p", "trv", day(1, 3), "Payment Thank You - Web", 40_000)
      refresh(&paid, [left, other], on: day(1, 3), balances: ["trv": 0], since: day(12, 25))
      precondition(held(paid).map(\.amount) == [-40_000], "\(card): \(held(paid))")
    }
    // The old account can still list it late.
    let late = row("p", "rew", day(1, 2), "Payment Thank You - Web", 40_000)
    plan = Plan.personal(on: day(1, 2))
    plan.cardAccounts = linked().cardAccounts
    for card in ["rew", "new"] {
      connect(
        &plan, ["chk": .checking, card: .card(rewards), "trv": .card(travel)], accounts,
        [left, late], on: day(1, 2))
      precondition(held(plan).isEmpty, "\(card): \(held(plan))")
    }
  }

  // A hold on a purchase from checking often posts under a new ID. It's one purchase.
  static func checkHoldsUnderNewIDs() {
    func after(_ next: [BankTransaction], on date: Date = day(12, 17)) -> Int {
      var plan = linked(on: day(12, 10))
      let shop = row("old", "chk", day(12, 14), "QUARRY HARDWARE", -3_000)
      let hold = row("h", "chk", day(12, 15), "QUARRY HARDWARE", -5_000, pending: true)
      refresh(&plan, [shop, hold], on: day(12, 15), balances: ["chk": 497_000])
      precondition(total(plan) == 362_000)
      let cost = next.reduce(0) { $0 + $1.amount }
      refresh(&plan, [shop] + next, on: date, balances: ["chk": 497_000 + cost])
      return total(plan)
    }
    precondition(after([row("n", "chk", day(12, 16), "QUARRY HARDWARE", -5_000)]) == 362_000)
    // The final price can differ.
    precondition(after([row("n", "chk", day(12, 16), "QUARRY HARDWARE", -5_600)]) == 361_400)
    // Somewhere else, or nothing new at all, leaves the hold where it is.
    precondition(after([row("n", "chk", day(12, 16), "Fern Grocer", -5_000)]) == 357_000)
    precondition(after([]) == 362_000)

    // The final entry can be listed beside its hold for a while. Once the hold goes, it was that
    // purchase. Until then, and for one from before the hold, it could be another one.
    func shop(_ id: String, _ date: Date = day(12, 15), pending: Bool = false) -> BankTransaction {
      row(id, "chk", date, "QUARRY HARDWARE", -5_000, pending: pending)
    }
    func days(_ lists: [[BankTransaction]]) -> [Int] {
      var plan = linked(on: day(12, 10))
      return lists.enumerated().map { i, rows in
        let posted = rows.reduce(500_000) { $1.pending ? $0 : $0 + $1.amount }
        refresh(&plan, rows, on: day(12, 15 + i), balances: ["chk": posted])
        return (370_000 - total(plan)) / 5_000
      }
    }
    let hold = shop("h", pending: true), other = shop("i", pending: true)
    for lists in [[[hold], [hold, shop("n")], [shop("n")]], [[hold, shop("n")], [shop("n")]]] {
      let counts = days(lists + [[shop("n")], [shop("n")]])
      precondition(counts.suffix(3) == [1, 1, 1], "\(counts)")
    }
    // Two purchases at one price are still two, whichever hold goes first.
    let final = [shop("m"), shop("n")]
    for lists in [
      [[hold, other], [hold, other, shop("m")], [other, shop("m")], [other] + final, final, final],
      [[hold, other], [hold, other, shop("m")], [hold, shop("m")], final, final],
      [[hold, other], [hold, other] + final, final, final],
      [[hold, other], [hold, other, shop("m")], [shop("m")], final, final],
    ] {
      let counts = days(lists)
      precondition(counts.last == 2 && counts.dropFirst().allSatisfy { $0 > 1 }, "\(counts)")
    }
    let earlier = shop("m", day(12, 14))
    precondition(days([[earlier], [earlier, hold], [earlier], [earlier, shop("n")]]) == [1, 2, 2, 2])
  }

  // On the first days of a month, what's still open is from the month before.
  static func checkNewMonth() {
    let mapping: [String: BankDestination] = [
      "chk": .checking, "rew": .card(rewards), "trv": .card(travel),
    ]
    let december = day(12, 31), january = day(1, 2)
    func accounts(_ checking: Int, _ owed: Int, on date: Date) -> [BankAccount] {
      var rows = linked(on: date, checking: checking, owed: owed).feed.accounts
      for i in rows.indices { (rows[i].since, rows[i].through) = (nil, nil) }
      return rows
    }
    func start(_ rows: [BankTransaction], _ checking: Int, _ owed: Int, on date: Date) -> Plan {
      var plan = Plan.personal(on: date)
      plan.cardAccounts = linked().cardAccounts
      connect(&plan, mapping, accounts(checking, owed, on: date), rows, on: date)
      return plan
    }
    // A first setup counts what isn't final yet, and counts it once when it is.
    let holds = [
      row("h", "chk", december, "QUARRY HARDWARE", -5_000, pending: true),
      row("s", "rew", december, "Harbor Outfitters", -7_000, pending: true),
    ]
    for same in [true, false] {
      var plan = start(holds, 500_000, 90_000, on: january)
      precondition(ledger(plan) == 358_000 && plan.pending(rewards) == 7_000, "\(ledger(plan))")
      precondition(plan.automaticBudget!.spending == 0)
      let posted = [
        row(same ? "h" : "h2", "chk", december, "QUARRY HARDWARE", -5_000),
        row(same ? "s" : "s2", "rew", december, "Harbor Outfitters", -7_000),
      ]
      refresh(&plan, posted, on: day(1, 4), balances: ["chk": 495_000, "rew": -97_000])
      plan.acceptSafeReviews()
      precondition(ledger(plan) == 358_000 && plan.feed.reviewCount == 0, "\(same): \(ledger(plan))")
    }
    // A payment that left checking and isn't on the card yet. Without a name it's money out.
    let before = [
      row("p0", "rew", day(12, 2), "Payment Thank You - Web", 5_000),
      row("c0", "chk", day(12, 2), "BIRCH BANK CARD PAYMENT", -5_000),
    ]
    for (name, cents, left) in [
      ("BIRCH BANK CARD PAYMENT", 30_000, 370_000), ("ONLINE PAYMENT", 90_000, 280_000),
    ] {
      let paid = row("c", "chk", december, name, -cents)
      let plan = start(before + [paid], 500_000 - cents, 90_000, on: january)
      precondition(worth(plan) == left && ledger(plan) == left, "\(name): \(worth(plan))")
    }
    // What posted while the bank was disconnected isn't still pending.
    var plan = start(holds, 500_000, 90_000, on: december)
    plan.unlinkBank()
    precondition(ledger(plan) == 358_000)
    let posted = [
      row("h", "chk", december, "QUARRY HARDWARE", -5_000),
      row("s", "rew", december, "Harbor Outfitters", -7_000),
    ]
    connect(&plan, mapping, accounts(495_000, 97_000, on: january), posted, on: january)
    precondition(ledger(plan) == 358_000 && plan.pending(rewards) == 0, "\(ledger(plan))")
    // The same for a first setup in the new month, before those days were kept.
    var later = start(holds, 500_000, 90_000, on: january)
    later.unlinkBank()
    connect(&later, mapping, accounts(495_000, 97_000, on: day(1, 6)), posted, on: day(1, 6))
    precondition(ledger(later) == 358_000 && later.pending(rewards) == 0, "\(ledger(later))")
    precondition(later.automaticBudget!.spending == 0)
  }

  // The balance on the last statement is due. What you bought since waits a month.
  // Setup's review and the forecast name the same amount and day for every due day.
  static func checkReviewAmounts() {
    let rows = [
      row("o", "rew", now.plus(-40), "Fern Grocer", -50_000),
      row("n", "rew", day(12, 10), "Harbor Outfitters", -20_000),
    ]
    var partial = 0
    for dueDay in 1...31 {
      var plan = linked(owed: 70_000)
      plan.manualSchedules = [travel]
      refresh(&plan, rows, on: now, since: now.plus(-95))
      let shown = plan.likelyDues(on: [rewards: dueDay])[rewards]!
      precondition(plan.paymentDay[rewards] == nil)
      plan.applyReviewedPayments([
        PaymentSuggestion(
          kind: .payoff, name: "Rewards payoff", amount: 70_000,
          date: day(1, dueDay), frequency: .once, card: rewards)
      ])
      let first = Register(plan).ahead.first { $0.source == .cards }!
      precondition(plan.paymentDay[rewards] == dueDay)
      precondition(first.amount == -shown.amount && first.date == shown.date)
      if shown.amount < 70_000 { partial += 1 }
    }
    precondition(partial > 10)
  }

  static func checkForecast() {
    func ago(_ days: Int) -> Date { now.plus(-days) }
    // Due on the 28th, so the statement closed on Dec 3.
    func planned(_ rows: [BankTransaction], owed: Int, on date: Date = now) -> Plan {
      var plan = linked(on: date, owed: owed)
      plan.paymentDay[rewards] = 28
      plan.manualSchedules = [travel]
      refresh(&plan, rows, on: date, since: ago(95))
      return plan
    }
    let older = row("o", "rew", ago(40), "Fern Grocer", -50_000)
    let newer = row("n", "rew", day(12, 10), "Harbor Outfitters", -20_000)
    let hold = row("h", "rew", day(12, 17), "Juniper Cafe", -1_500, pending: true)
    let plan = planned([older, newer, hold], owed: 70_000)
    // Only the statement is due within this budget's window.
    precondition(estimates(plan).map(\.amount) == [-50_000] && estimates(plan)[0].date == day(12, 28))
    precondition(estimates(plan)[0].note == "Estimate of your last statement")
    let rows = Register(plan).ahead.filter { $0.source == .cards }
    precondition(rows.map(\.amount) == [-50_000, -21_500] && rows[1].date == day(1, 28))
    precondition(rows[1].note == "Estimate. Bought since your last statement")
    precondition(Set(rows.map(\.id)).count == 2)

    // Money back can't be told from the statement, so the careful amount stays due.
    let refund = planned([older, newer, row("r", "rew", day(12, 12), "Fern Grocer", 5_000)], owed: 65_000)
    precondition(estimates(refund).map(\.amount) == [-50_000])
    // Paid early: this cycle is done, and only the new purchases are left.
    let paid = planned(
      [older, newer, row("p", "rew", day(12, 15), "Payment Thank You - Web", 50_000),
        row("c", "chk", day(12, 15), "BIRCH BANK CARD PAYMENT", -50_000)], owed: 20_000)
    precondition(estimates(paid).isEmpty)
    precondition(Register(paid).ahead.filter { $0.source == .cards }.map(\.amount) == [-20_000])
    // Paid in part: the rest of the statement is still due.
    let part = planned(
      [older, newer, row("p", "rew", day(12, 15), "Payment Thank You - Web", 30_000),
        row("c", "chk", day(12, 15), "BIRCH BANK CARD PAYMENT", -30_000)], owed: 40_000)
    precondition(estimates(part).map(\.amount) == [-20_000])

    // Two days past the due day with nothing on the card: it's still coming.
    let late = planned([older, newer], owed: 70_000, on: day(12, 30))
    precondition(estimates(late).map(\.amount) == [-50_000, -20_000])
    precondition(estimates(late)[0].date == day(12, 30))
    // The app can't see back to the last statement, so it plans for the full balance.
    var short = linked(owed: 70_000)
    short.paymentDay[rewards] = 24
    short.manualSchedules = [travel]
    refresh(&short, [newer], on: now)
    precondition(estimates(short).map(\.amount) == [-70_000])
    precondition(estimates(short)[0].note == CardForecast.fullNote)
    // A purchase today only moves next month's payment.
    var today = plan
    refresh(&today, [older, newer, hold, row("t", "rew", now, "Tidewater Books", -900, pending: true)],
      on: now, since: ago(95))
    precondition(estimates(today).map(\.amount) == [-50_000])
    let (a, b) = (plan.automaticBudget!, today.automaticBudget!)
    precondition(b.spentToday == 900 && b.remaining == a.remaining - 900)
  }

  // Money that left checking counts toward this month's payment before the card shows it. Part
  // of the payment only covers that part.
  static func checkPaidBeforeItShows() {
    let first = day(12, 1)
    let old = [
      row("p0", "rew", first.plus(-20), "Payment Thank You - Web", 5_000),
      row("c0", "chk", first.plus(-20), "BIRCH BANK CARD PAYMENT", -5_000),
    ]
    // Plans to pay $200 on the 21st, unless told otherwise.
    func next(_ paid: Int, on date: Date, shown: Bool, today: Date? = nil, due: Int = 21) -> [Flow] {
      var plan = linked(on: day(12, 3))
      plan.paymentDay = [rewards: due]
      plan.manualSchedules = [travel]
      plan.cardPayoffs = [rewards: .fixed(20_000)]
      refresh(&plan, old, on: day(12, 3), since: day(12, 3).plus(-60))
      var rows = [row("c", "chk", date, "BIRCH BANK CARD PAYMENT", -paid)]
      if shown { rows.append(row("p", "rew", date, "Payment Thank You - Web", paid)) }
      refresh(
        &plan, rows, on: today ?? date,
        balances: ["chk": 500_000 - paid, "rew": shown ? paid - 90_000 : -90_000])
      return estimates(plan)
    }
    for shown in [false, true] {
      let whole = next(20_000, on: day(12, 19), shown: shown)
      precondition(whole.isEmpty, "Already paid, card shows it \(shown)")
      let more = next(26_000, on: day(12, 19), shown: shown)
      precondition(more.isEmpty)
      let part = next(5_000, on: day(12, 19), shown: shown)
      precondition(part.map(\.amount) == [-15_000] && part[0].date == day(12, 21))
      precondition(part[0].note == "The rest of the amount you set")
      // The due day passed and only part of it came. The rest can still be on its way.
      let late = next(5_000, on: day(12, 19), shown: shown, today: day(12, 23))
      precondition(late.map(\.amount) == [-15_000, -20_000] && late[0].date == day(12, 23))
      // One for the last due day leaves the next one alone.
      let before = next(20_000, on: day(12, 6), shown: shown, due: 5)
      precondition(before.map(\.amount) == [-20_000] && before[0].date == day(1, 5))
    }

    // The same for an installment the app worked out.
    func installment(_ paid: Int) -> [Flow] {
      var plan = linked(on: day(12, 18), owed: 100_000)
      plan.paymentDay[rewards] = 20
      plan.manualSchedules = [travel]
      var rows = [row("big", "rew", now.plus(-95), "Harbor Outfitters", -120_000)]
      for (i, days) in [28, 58].enumerated() {
        rows.append(row("p\(i)", "rew", now.plus(-days), "Payment Thank You - Web", 10_000))
        rows.append(row("c\(i)", "chk", now.plus(-days), "BIRCH BANK CARD PAYMENT", -10_000))
      }
      if paid > 0 { rows.append(row("c", "chk", day(12, 17), "BIRCH BANK CARD PAYMENT", -paid)) }
      refresh(&plan, rows, on: now, since: now.plus(-98))
      return estimates(plan).filter { $0.date < day(1, 1) }
    }
    precondition(installment(0).map(\.amount) == [-10_000])
    precondition(installment(10_000).isEmpty)
    let part = installment(4_000)
    precondition(part.map(\.amount) == [-6_000])
    precondition(part[0].note == "Estimate. The rest of your usual payment")

    // A payment that still waits for your answer already lowered the balance. It isn't a refund
    // that makes the statement larger.
    for text in ["Payment Thank You - Web", "Thank you"] {
      var plan = linked(owed: 70_000)
      plan.paymentDay[rewards] = 28
      plan.manualSchedules = [travel]
      refresh(
        &plan,
        [
          row("o", "rew", now.plus(-40), "Fern Grocer", -50_000),
          row("n", "rew", day(12, 10), "Harbor Outfitters", -20_000),
          row("p", "rew", day(12, 15), text, 30_000),
        ], on: now, balances: ["rew": -40_000], since: now.plus(-95))
      if plan.feed.reviewCount == 0 { precondition(plan.reopenBank("p")) }
      precondition(plan.feed.reviews.map(\.id) == ["p"])
      precondition(estimates(plan).map(\.amount) == [-20_000], text)
    }
  }

  static func checkInstallments() {
    func ago(_ days: Int) -> Date { now.plus(-days) }
    func planned(_ amounts: [Int], owed: Int) -> Plan {
      var plan = linked(owed: owed)
      plan.paymentDay[rewards] = 28
      plan.manualSchedules = [travel]
      var rows = [row("big", "rew", ago(90), "Harbor Outfitters", -120_000)]
      for (i, amount) in amounts.enumerated() {
        let date = ago(20 + 30 * i)
        rows.append(row("p\(i)", "rew", date, "Payment Thank You - Web", amount))
        rows.append(row("c\(i)", "chk", date, "BIRCH BANK CARD PAYMENT", -amount))
      }
      refresh(&plan, rows, on: now, since: ago(98))
      return plan
    }
    // Two equal payments, each well below what was due: the next one is the same.
    let plan = planned([10_000, 10_000], owed: 100_000)
    precondition(estimates(plan).map(\.amount) == [-10_000])
    precondition(estimates(plan)[0].note == "Estimate. Same as your last two payments")
    var year = plan
    year.ledgerMonths = 12
    let rows = Register(year).ahead.filter { $0.source == .cards }
    precondition(rows.count == 10 && rows.reduce(0) { $0 - $1.amount } == 100_000)
    precondition(Set(rows.map(\.id)).count == rows.count)
    // Different amounts follow no pattern, so the whole statement is due.
    precondition(estimates(planned([10_000, 12_000], owed: 98_000)).map(\.amount) == [-98_000])
    // Never more than what is owed.
    precondition(estimates(planned([10_000, 10_000], owed: 6_000)).map(\.amount) == [-6_000])
  }

  static func checkChosenPayoff() throws {
    var plan = linked(owed: 90_000)
    plan.paymentDay = [rewards: 28, travel: 28]
    // Older budgets have no choice saved, and a hand-tracked card keeps its full balance.
    precondition(plan.cardPayoffs == nil && estimates(plan).map(\.amount) == [-90_000, -40_000])
    plan.cardPayoffs = [rewards: .fixed(25_000), travel: .full]
    precondition(estimates(plan).map(\.amount) == [-25_000, -40_000])
    precondition(estimates(plan)[0].note == "The amount you set")
    // This month's is paid, so the next one is due in January.
    refresh(
      &plan,
      [
        row("p", "rew", day(12, 17), "Payment Thank You - Web", 25_000),
        row("c", "chk", day(12, 17), "BIRCH BANK CARD PAYMENT", -25_000),
      ], on: now, balances: ["rew": -65_000, "chk": 475_000])
    precondition(estimates(plan).map(\.amount) == [-40_000])
    let copy = try JSONDecoder().decode(Plan.self, from: JSONEncoder().encode(plan))
    precondition(copy == plan)
  }

  // What a line's entries add up to. Bills, spending and the like are shown as money out.
  static func items(_ plan: Plan, _ part: PeriodItem.Part) -> Int {
    let total = AutomaticBudget.items(for: plan, part).reduce(0) { $0 + $1.amount }
    return [.income, .otherIncome, .leftOut].contains(part) ? total : -total
  }

  // Each line in This period is the sum of its entries, and the lines add up to what's left.
  static func checkPeriodLines() {
    var plan = linked()
    plan.schedules = [
      CashSchedule(
        rule: Rule(
          name: "Fernway payroll", amount: 300_000, start: day(12, 22), frequency: .monthly,
          until: plan.limit))
    ]
    let nov30 = day(12, 1).plus(-1)
    refresh(
      &plan,
      [
        // The card had this payment the day before the period began.
        row("p", "rew", nov30, "Payment Thank You - Web", 30_000),
        row("c", "chk", day(12, 1), "BIRCH BANK CARD PAYMENT", -30_000),
        row("b", "rew", nov30, "Harbor Outfitters", -9_000),
        row("m", "chk", day(12, 3), "HOLLOW HILL MORTGAGE", -120_000),
        row("s", "chk", day(12, 4), "ONLINE TRANSFER TO SAVINGS", -20_000),
        row("u", "chk", day(12, 4), "EPAY CREDITCARD 88", -7_000),
        row("r", "chk", day(12, 4), "Rent transfer", -11_000),
        row("z", "chk", day(12, 5), "Zelle to Robin", -2_500),
        row("g", "rew", day(12, 6), "Fern Grocer", -6_000),
        row("d", "chk", day(12, 7), "Mobile deposit", 15_000),
        row("t", "chk", day(12, 8), "Transfer from savings", 40_000),
        row("e", "chk", now, "Mobile deposit", 800, pending: true),
        row("y", "chk", day(12, 9), "Fernway payroll", 50_000),
      ], on: now, since: day(12, 1).plus(-60))
    // What came before the period is only there to match with.
    precondition(plan.charges.map(\.name) == ["Fern Grocer"] && plan.payments.isEmpty)
    let budget = plan.automaticBudget!
    precondition(budget.transfers == 147_000 && budget.spending == 11_000 + 2_500 + 6_000)
    precondition(budget.income == 300_000 && budget.otherIncome == 15_000)
    precondition(budget.leftOut == 40_000 + 800 + 50_000)
    precondition(
      budget.remaining
        == budget.income + budget.otherIncome - budget.bills - budget.spending - budget.transfers
        - budget.planned)
    for part in budget.parts {
      precondition(items(plan, part) == budget.amount(part), "\(part)")
    }
    precondition(budget.parts == [.income, .otherIncome, .bills, .transfers, .spending, .planned])
    let left = AutomaticBudget.items(for: plan, .leftOut)
    precondition(left.allSatisfy { $0.note != nil } && left.count == 3)
    // A loan payment today isn't part of today's spending. It lowers every day that's left.
    var today = plan
    refresh(&today, [row("l", "chk", now, "Hollow Hill auto loan", -30_000)], on: now)
    precondition(today.automaticBudget!.spentToday == 0 && today.automaticBudget!.transfers == 177_000)
    // With nothing to show, the extra lines stay away.
    precondition(linked().automaticBudget!.parts == [.income, .bills, .spending, .planned])
  }

  // MARK: Random months

  private struct Random: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
      state &+= 0x9E37_79B9_7F4A_7C15
      var z = state
      z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
      z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
      return z ^ (z >> 31)
    }
  }

  // One entry as the bank tells it: maybe pending first, then posted, maybe under a new id or
  // for another amount, and maybe corrected later.
  private struct Entry {
    enum Kind { case plain, payment, person }
    let id: String
    let account: String
    let name: String
    var kind: Kind
    let date: Date
    var shown: Date  // The first day the bank lists it.
    var posts: Date
    var newID = false
    var overlap = 0  // Days the hold stays listed beside its final entry.
    var hold: Int  // The amount while it's pending.
    var amount: Int
    var fix: (day: Date, amount: Int)?
    var typed = false  // You entered it yourself that day.
    var due: Occurrence?  // The scheduled payment it is.
    var card = ""  // The account of the card a payment goes to, for both of its sides.
    var pair = 0

    func cents(on day: Date) -> Int {
      if posts > day { return hold }
      return fix.map { $0.day <= day ? $0.amount : amount } ?? amount
    }
    // The balance can include a scheduled payment before the bank lists it.
    func posted(on day: Date) -> Bool { posts <= day }
    func overlaps(on day: Date) -> Bool { posts <= day && day < posts.plus(overlap) }
    func rows(on day: Date) -> [BankTransaction] {
      guard shown <= day else { return [] }
      let now = CardChecks.row(
        posts > day || !newID ? id : id + "-final", account, date, name, cents(on: day),
        pending: posts > day)
      return overlaps(on: day)
        ? [CardChecks.row(id, account, date, name, hold, pending: true), now] : [now]
    }
  }

  // Six weeks at a made-up bank, a few days at a time, and what a person does along the way.
  // Everything the app says is checked against what really happened.
  private struct Months {
    let seed: Int
    var random: Random
    let first = day(12, 3), last = day(1, 14), end = day(3, 25)
    var banks = [("rew", "BIRCH BANK"), ("trv", "CEDAR CARD"), ("new", "DUNE UNION")]
    var loan = "Harbor Truck Loan"
    var shared = false  // Two cards at one bank. Nobody can tell their payments apart by name.
    var opening = [String: Int]()
    var entries = [Entry]()
    var here: Set = ["chk", "rew", "trv"]  // The accounts this budget uses.
    var listed = [Int: Int]()  // Entries this budget has seen, and the last amount for each.
    var refreshed = day(12, 3)
    var arrived = Set<Int>()  // Payments a card showed while it was one of them.
    var saved = Set<Int>()  // Payments the budget recorded when it was disconnected.
    var book = BudgetBook.personal(on: day(12, 3))
    var today = day(12, 3)
    var typed: Int?  // What you entered as the loan's payment.
    var steps = [String]()

    init(_ seed: Int) {
      self.seed = seed
      random = Random(state: UInt64(seed))
      book.finances = finances
      book.plan.cardAccounts = [
        CardAccount(id: .primary, name: "Card 1"), CardAccount(id: rewards, name: "Rewards"),
        CardAccount(id: travel, name: "Travel"),
      ]
      book.plan.members.append(Member(id: 1, name: "Ivy"))
      if chance(30) { loan = "Birch Bank Truck Loan" }
      let manual = chance(30)
      shared = chance(30) && !manual
      if shared { banks[1].1 = "BIRCH BANK" }
      opening["chk"] = roll(400_000...900_000)
      for (card, bank) in banks {
        opening[card] = -roll(300_000...500_000)
        // It has been paid from here before, so its text is known.
        for back in [30, 2] {
          pay(card, 9_000 + entries.count, bank + " CARD PAYMENT", on: first.plus(-back))
        }
      }
      opening["sav"] = roll(100_000...900_000)
      opening["own"] = -roll(900_000...2_000_000)
      schedule(loan, -roll(20_000...50_000), day(12, roll(5...28)), .monthly)
      schedule("Orchard Electric", -roll(5_000...20_000), day(12, roll(8...20)), .monthly)
      schedule("Fernway payroll", roll(100_000...300_000), day(12, roll(5...9)), .biweekly)
      if manual {
        schedule("Cedar Card payment", -roll(20_000...60_000), day(12, roll(8...25)), .monthly)
        book.plan.manualSchedules = [travel]
      }
      book.plan.paymentDay = [rewards: roll(1...31), travel: roll(1...31)]
      // Equal payments can be an installment, which plans for less than what's owed.
      book.plan.cardPayoffs = [rewards: .full, travel: .full]
    }
    mutating func roll(_ range: ClosedRange<Int>) -> Int { Int.random(in: range, using: &random) }
    mutating func chance(_ percent: Int) -> Bool { roll(1...100) <= percent }

    @discardableResult
    mutating func add(
      _ account: String, _ name: String, _ cents: Int, _ kind: Entry.Kind = .plain, on date: Date,
      after days: Int = 0, wait: Int = 0
    ) -> Int {
      let shown = date.plus(days)
      entries.append(
        Entry(
          id: "e\(entries.count)", account: account, name: name, kind: kind, date: date, shown: shown,
          posts: shown.plus(wait), hold: cents, amount: cents))
      return entries.count - 1
    }
    // Both sides, each on its own day. Returns the checking side.
    @discardableResult
    mutating func pay(
      _ card: String, _ cents: Int, _ text: String, on date: Date, gap: Int = 0, wait: Int = 0
    ) -> Int {
      let out = add("chk", text, -cents, .payment, on: date.plus(max(0, gap)), wait: wait)
      let into = add(card, "Payment Thank You - Web", cents, .payment, on: date.plus(max(0, -gap)))
      entries[out].newID = chance(33)
      for i in [out, into] {
        entries[i].card = card
        entries[i].pair = into
      }
      return out
    }
    mutating func schedule(_ name: String, _ cents: Int, _ start: Date, _ often: Frequency) {
      let item = CashSchedule(
        rule: Rule(name: name, amount: cents, start: start, frequency: often, until: book.plan.limit))
      book.plan.schedules.append(item)
      for due in item.occurrences(through: last) {
        // The balance can already include it before the bank lists it. Then you mark it paid.
        let late = cents < 0 && chance(30) ? roll(1...3) : 0
        let i: Int
        if name.hasPrefix("Cedar") {
          i = pay(
            "trv", -cents, chance(50) ? "CEDAR CARD AUTOPAY" : "ONLINE PAYMENT", on: due.date,
            gap: late > 0 ? 0 : roll(-3...4))
        } else {
          i = add("chk", name == loan && name.hasPrefix("Birch") ? "BIRCH BANK TRUCK LOAN PAYMENT" : name, cents, on: due.date)
          if name == loan { add("own", "Payment", -cents * 4 / 5, on: due.date) }
        }
        entries[i].shown = entries[i].shown.plus(late)
        entries[i].due = due
      }
    }

    // MARK: What really happened

    // Money that only moved from checking to a card here, once anyone can tell. When the text
    // names nobody, that takes the card or exactly what one card owes.
    func moves(_ entry: Entry) -> Bool {
      guard entry.kind == .payment else { return false }
      if arrived.contains(entry.pair) || saved.contains(entry.pair) { return true }
      let out = entries[entry.pair - 1]
      return here.contains(entry.card) && (out.name != "ONLINE PAYMENT" || isExact(out))
    }
    func isExact(_ out: Entry) -> Bool {
      guard out.shown <= today, out.date >= today.plus(-6),
        !out.rows(on: today).allSatisfy({ book.plan.feed.records[$0.id] == nil })
      else { return false }
      return here.filter { card in
        card != "chk"
          && balance(card) + entries.reduce(0) {
            $1.card == card && $1.account == card && $1.name != out.name && !arrived.contains($1.pair)
              && entries[$1.pair - 1].name != out.name && known($1) ? $0 + $1.amount : $0
          } == out.cents(on: today)
      }.count == 1
    }
    // The card has the payment, or checking has it. Nobody can know sooner.
    func known(_ entry: Entry) -> Bool {
      arrived.contains(entry.pair)
        || entries.contains {
          $0.pair == entry.pair && $0.kind == .payment && $0.account == "chk"
            && ($0.posted(on: today) || $0.shown <= today)
        }
    }
    func balance(_ account: String) -> Int {
      entries.reduce(opening[account]!) {
        $1.account == account && $1.posted(on: today) ? $0 + $1.cents(on: today) : $0
      }
    }
    // The same, with every payment that's known.
    func real(_ account: String) -> Int {
      entries.reduce(opening[account]!) {
        $1.account == account && (moves($1) ? known($1) : $1.posted(on: today))
          ? $0 + $1.cents(on: today) : $0
      }
    }
    // Listed and not final, or entered by you and not listed.
    func open(_ account: String) -> Int {
      entries.reduce(0) {
        $1.account == account && !moves($1) && !$1.posted(on: today) && $1.date <= today
          && ($1.shown <= today || $1.typed) && $1.hold < 0 ? $0 + $1.hold : $0
      } + beside(account)
    }
    // A hold that's still listed beside its final entry. Until it goes, it could be another one.
    func beside(_ account: String) -> Int {
      entries.reduce(0) { $1.account == account && $1.overlaps(on: today) ? $0 + $1.hold : $0 }
    }
    // What the schedule still brings.
    var ahead: Int {
      let done = Set(
        entries.filter {
          $0.posted(on: today) || $0.shown <= today && $0.hold < 0 || $0.kind == .payment && known($0)
        }.compactMap(\.due?.key))
      return book.plan.schedules.flatMap { $0.occurrences(through: end) }
        .reduce(0) { done.contains($1.key) ? $0 : $0 + $1.amount }
    }
    var worth: Int { here.reduce(balance("sav") + balance("own")) { $0 + real($1) } }
    // Everything known, once it has all happened. A payment to someone else is owed back, and
    // what a card owes you stays there.
    var total: Int {
      let cards = here.filter { $0 != "chk" && !(book.plan.manualSchedules.contains(travel) && $0 == "trv") }
      let people = entries.filter { $0.kind == .person && $0.date <= today }
      return real("chk") + open("chk") + cards.reduce(0) { $0 + min(0, real($1) + open($1)) } + ahead
        - people.reduce(0) { $0 + $1.cents(on: today) }
    }

    // What's left of this period's pay after its bills and everything bought.
    var remaining: Int {
      let days = book.plan.periodStart..<book.plan.end.plus(1)
      let bills = book.plan.schedules.flatMap { $0.occurrences(through: book.plan.end) }.filter {
        days.contains($0.date)
      }
      let paid = bills.reduce(0) { sum, bill in
        let entry = entries.first { $0.due?.key == bill.key }
        guard let entry, entry.posted(on: today) || entry.shown <= today || known(entry) else {
          return sum + bill.amount
        }
        return sum + entry.cents(on: today)
      }
      // One that waits for an answer doesn't count yet.
      let asked = Set(book.plan.feed.reviews.map(\.id))
      return entries.indices.reduce(paid) { sum, i in
        let entry = entries[i]
        guard entry.due == nil, entry.kind != .person, !moves(entry), days.contains(entry.date),
          asked.isDisjoint(with: [entry.id, entry.id + "-final"]),
          let cents = listed[i] ?? (entry.typed ? entry.hold : nil), cents < 0 || entry.posted(on: today)
        else { return sum }
        return sum + cents + (entry.overlaps(on: today) ? entry.hold : 0)
      }
    }

    // MARK: What the app says

    func fail(_ text: String) -> Never {
      let recent = entries.filter { $0.date <= today && $0.date >= today.plus(-9) }.map {
        "  \($0.id) \($0.account) \($0.name) \($0.hold) → \($0.cents(on: today)), \($0.date.brief), "
          + "listed \($0.shown.brief), posts \($0.posts.brief)"
          + ($0.typed ? ", typed" : "") + ($0.newID ? ", new id" : "")
          + ($0.kind == .payment ? ", pays \($0.card) \(known($0))" : "")
      }
      let flows = AutomaticBudget.lookAhead(for: book.plan, through: end).flows
        .filter { $0.origin != .allowance && $0.origin != .later }
        .map { "  \($0.date.brief) \($0.name) \($0.amount)" }
      fatalError(
        (["Seed \(seed), \(today.brief): \(text)"] + steps.suffix(12) + recent + flows)
          .joined(separator: "\n"))
    }
    func forecast(_ plan: Plan) -> Int {
      AutomaticBudget.lookAhead(for: plan, through: end).flows
        .filter { $0.origin != .allowance && $0.origin != .later }.reduce(0) { $0 + $1.amount }
    }
    func check(_ book: BudgetBook, _ state: String, linked: Bool = true) {
      func same(_ found: Int, _ truth: Int, _ name: String) {
        if found != truth { fail("\(state): \(name) \(found), not \(truth), off by \(found - truth)") }
      }
      let plan = book.plan, statement = book.finances.summary(plan, owner: nil)
      let left = linked ? 0 : open("chk")  // Without its bank, that money has left.
      let cards = here.filter { $0 != "chk" }
      same(statement.checking - statement.leaving, real("chk") + left, "checking")
      same(statement.cards - statement.early, -cards.reduce(0) { $0 + real($1) }, "owed")
      same(statement.worth, worth + left, "net worth")
      same(
        book.finances.safety(statement, owner: nil).cash,
        worth - balance("own") + left + cards.reduce(0) { $0 + open($1) }, "emergency fund")
      if let typed, book.finances.debts.map(\.payment) != [typed] { fail("\(state): loan payment") }
      same(forecast(plan), total, "forecast")
      let budget = plan.automaticBudget!, items = AutomaticBudget.items(for: plan)
      for part in budget.parts {
        let sum = items.reduce(0) { $1.part == part ? $0 + $1.amount : $0 }
        same([.income, .otherIncome, .leftOut].contains(part) ? sum : -sum, budget.amount(part), "\(part)")
      }
      same(budget.remaining, remaining, "remaining")
    }
    func checkLedger(_ plan: Plan) {
      var later = plan
      later.laterSpending = 0
      let register = Register(later)
      let flows = AutomaticBudget.lookAhead(for: later, through: register.end).flows
      let sum = flows.reduce(0) { $0 + $1.amount }
      if register.ending != sum { fail("ledger \(register.ending), not \(sum)") }
    }
    mutating func checkAll() {
      check(book, "now")
      checkLedger(book.plan)
      // Without the bank, what checking listed as pending has left it. Nothing else changes.
      var gone = book
      gone.plan.unlinkBank()
      gone.settleSavings(after: book)
      check(gone, "disconnected", linked: false)
      checkLedger(gone.plan)
      let account = here.sorted()[roll(0...here.count - 1)]
      var part = book
      guard part.plan.mapBank(mapping(here.subtracting([account]))) else { fail("without \(account)") }
      part.settleSavings(after: book)
      check(part, "without \(account)", linked: account != "chk")
    }

    // MARK: What happens

    mutating func change(_ name: String, _ body: (inout BudgetBook) -> Void) {
      steps.append("\(today.brief): \(name)")
      let before = book
      body(&book)
      book.settleSavings(after: before)
      settleAgain()
    }
    func accounts() -> [BankAccount] {
      let travel = shared ? "Birch Bank" : "Cedar Card"
      let lender = loan.hasPrefix("Birch") ? "Birch Bank" : "Harbor Loans"
      return [("chk", "Alder Bank · Checking (1111)", "Alder Bank"),
        ("rew", "Birch Bank · Rewards (2222)", "Birch Bank"),
        ("trv", "\(travel) · Travel (3333)", travel),
        ("new", "Dune Union · Everyday (4444)", "Dune Union"),
        ("sav", "Alder Bank · Savings (5555)", "Alder Bank"),
        ("own", "\(lender) · Truck Loan (6666)", lender),
      ].map { account($0.0, $0.1, balance($0.0), bank: $0.2, updated: today) }
    }
    func rows(_ window: DateInterval) -> [BankTransaction] {
      entries.flatMap { $0.rows(on: today) }.filter { $0.date >= window.start && $0.date <= window.end }
    }
    // Something you entered is only the same purchase at another price if the bank listed the
    // first price too.
    mutating func list() {
      refreshed = today
      for i in entries.indices
      where entries[i].shown <= today && here.contains(entries[i].account) {
        if entries[i].typed, listed[i] == nil, entries[i].posts <= today {
          entries[i].amount = entries[i].hold
        }
        listed[i] = entries[i].cents(on: today)
      }
    }
    mutating func refresh() {
      list()
      let now = today, bank = self
      change("refresh") { book in
        book.plan.advance(to: now)
        var window = book.plan.feed.window(start: book.plan.periodStart, now: now)
        for _ in 0..<4 {
          guard let asked = window else { break }
          book.plan.receiveBank(
            BankBatch(accounts: bank.accounts(), transactions: bank.rows(asked)), window: asked,
            now: now)
          window = book.plan.feed.window(start: book.plan.periodStart, now: now, history: true)
        }
      }
      noteArrivals()
    }
    mutating func noteArrivals() {
      for entry in entries
      where entry.kind == .payment && entry.account != "chk" && here.contains(entry.account)
        && entry.posted(on: today)
      { arrived.insert(entry.pair) }
    }
    mutating func connect(_ mapping: [String: BankDestination]) {
      list()
      let now = today, bank = self
      let rows = entries.flatMap { $0.rows(on: today) }
      change("connect \(mapping.keys.sorted())") { book in
        CardChecks.connect(&book.plan, mapping, bank.accounts(), rows, on: now)
        book.plan.feed.setLoans(["own"])
        book.plan.feed.setPreferences(["sav": .savings])
        book.plan.feed.noteLoanPayments(rows)
      }
      here = Set(mapping.keys)
      list()
      noteArrivals()
    }
    mutating func answer() {
      book.plan.acceptSafeReviews()
      for record in book.plan.feed.reviews {
        guard let entry = entries.first(where: { record.id == $0.id || record.id == $0.id + "-final" })
        else { fail("nobody knows \(record.id)") }
        let plan = book.plan
        let decision: Plan.BankDecision
        if let old = plan.feed.records[entry.id]?.chargeID, record.id != entry.id,
          plan.bankMatches(record).contains(where: { $0.id == old })
        {
          decision = .link(old)
        } else if let typed = plan.bankMatches(record).first(where: {
          entry.typed && $0.source == nil && $0.amount == -entry.hold
        }) {
          decision = .link(typed.id)
        } else {
          decision = entry.kind == .payment && record.transaction.amount > 0 ? .payment(nil) : .add
        }
        steps.append("\(today.brief): answer \(entry.name) \(record.transaction.amount) \(decision)")
        guard book.plan.resolveBank(record.id, as: decision) else { fail("no answer for \(entry)") }
      }
    }

    // One more day of shopping, paying and paying back.
    mutating func live(using app: Bool) {
      let now = today
      if app { book.plan.advance(to: now) }
      let shops = ["Fern Grocer", "Juniper Cafe", "Harbor Outfitters", "Tidewater Books"]
      for (card, bank) in banks {
        if chance(30) {
          let i = add(card, shops[roll(0...3)], -roll(300...20_000), on: now, wait: roll(0...3))
          entries[i].newID = chance(33)
          if chance(20) { entries[i].amount -= entries[i].amount / -5 }
          if chance(10), app, here.contains(card) {
            entries[i].shown = now.plus(roll(0...2))
            entries[i].posts = max(entries[i].posts, entries[i].shown)
            enter(i)
          }
          if chance(25) {
            let back = -entries[i].amount
            add(card, entries[i].name, chance(50) ? back : back / 2, on: now.plus(roll(4...9)))
          }
        }
        // What's still on its way to the card has to fit too.
        let waiting = entries.filter { $0.account == card && $0.kind == .payment && !$0.posted(on: now) }
        let owed = -balance(card) - waiting.reduce(0) { $0 + $1.amount }
        let scheduled = card == "trv" && !book.plan.manualSchedules.isEmpty
        guard chance(10), owed > 50_000, !scheduled else { continue }
        // With two cards at one bank, another payment can be on its way to either of them.
        if chance(35), waiting.isEmpty, !shared {
          // All of it, from a bank that names nobody.
          pay(card, owed, "ONLINE PAYMENT", on: now, gap: roll(-3...3), wait: roll(0...1))
        } else if chance(25) {
          pay(card, roll(2_000...40_000), "ONLINE PAYMENT", on: now, gap: roll(0...4), wait: roll(0...1))
        } else {
          pay(
            card, roll(2_000...40_000), bank + " CARD PAYMENT", on: now, gap: roll(-3...4),
            wait: roll(0...1))
        }
      }
      if chance(15) {
        let i = add("chk", "Quarry Hardware", -roll(500...9_000), on: now, wait: roll(0...2))
        entries[i].newID = chance(33)
        if chance(20), entries[i].posts > now { entries[i].amount -= entries[i].amount / -5 }
        if entries[i].newID, entries[i].amount == entries[i].hold { entries[i].overlap = roll(0...3) }
        if chance(40), app { enter(i) }
      }
      if chance(8) {
        let cents = roll(1_000...20_000)
        add("chk", "ONLINE TRANSFER TO SAVINGS 5555", -cents, on: now)
        add("sav", "ONLINE TRANSFER FROM CHECKING 1111", cents, on: now)
      }
      if chance(8) {
        let i = add(
          "chk", "ZELLE PAYMENT TO IVY", -roll(500...9_000), .person, on: now, after: roll(0...3),
          wait: roll(0...2))
        if chance(20), entries[i].posts > entries[i].shown {
          entries[i].amount += 100
        } else {
          entries[i].newID = chance(33)
        }
        if app { enter(i) } else { entries[i].kind = .plain }
      }
      if chance(10) { correct() }
    }
    mutating func enter(_ i: Int) {
      let entry = entries[i], now = today
      entries[i].typed = true
      change("enter \(entry.name) \(entry.hold)") { book in
        if entry.kind == .person {
          book.plan.settlements.append(
            Settlement(date: now, member: 1, amount: entry.hold, method: .checking))
        } else {
          let card = ["chk": Card.checking, "trv": travel][entry.account] ?? rewards
          book.plan.charges.insert(
            book.plan.newCharge(
              on: card, name: entry.name, amount: -entry.hold, pending: card != .checking), at: 0)
        }
      }
    }
    // The bank changes its mind about an entry, on both sides if it's a payment.
    mutating func correct() {
      let recent = entries.indices.filter {
        entries[$0].posts <= refreshed && listed[$0] != nil && entries[$0].date >= today.plus(-4)
          && entries[$0].fix == nil && entries[$0].due == nil && entries[$0].overlap == 0
          && here.contains(entries[$0].account)
      }
      guard !recent.isEmpty else { return }
      let i = recent[roll(0...recent.count - 1)], pair = entries[i].pair
      let sides = entries.indices.filter {
        $0 == i || entries[i].kind == .payment && entries[$0].kind == .payment && entries[$0].pair == pair
      }
      guard sides.allSatisfy({
        entries[$0].posts <= refreshed && entries[$0].date >= today.plus(-4)
          && listed[$0] != nil && here.contains(entries[$0].account)
      }) else {
        return
      }
      // Money coming back from savings isn't income, so a transfer never turns around.
      let flips = entries[i].kind != .payment && !entries[i].name.contains("TRANSFER") && chance(30)
      let part = roll(1...4)
      for i in sides {
        let old = entries[i].amount
        entries[i].fix = (today, flips ? -old / 2 : old + old / (part * 5))
        steps.append("\(today.brief): \(entries[i].name) \(old) becomes \(entries[i].fix!.amount)")
      }
    }

    static let cards = ["rew": BankDestination.card(rewards), "new": .card(rewards), "trv": .card(travel)]
    func mapping(_ accounts: Set<String>) -> [String: BankDestination] {
      Dictionary(uniqueKeysWithValues: accounts.map { ($0, Self.cards[$0] ?? .checking) })
    }

    mutating func run() {
      // Some people start later, with the bank already full of history.
      let start = chance(40) ? first.plus(roll(1...35)) : first
      var next = start, offline = false
      while today <= last {
        if today > first { live(using: today > start) }
        guard today >= next else {
          today = today.plus(1)
          continue
        }
        if today == start { book = started() }
        if today == start || offline {
          if offline, chance(20), here.contains("rew"), settled("rew"), !shared {
            here = ["chk", "new", "trv"]
            saved = saved.filter { entries[$0].card != "rew" }  // They never reach the new account.
          }
          connect(mapping(here))
        } else {
          refresh()
        }
        offline = false
        settle()
        checkAll()
        // A review can be opened again, and answered the same way.
        if chance(10),
          let old = book.plan.decidedEntries.first(where: {
            !$0.transaction.pending && book.plan.canReopen($0)
          })
        {
          let before = book
          change("reopen \(old.transaction.name) \(old.transaction.amount)") { $0.plan.reopenBank(old.id) }
          if old.replaces == nil { checkAll() }
          if chance(50) {
            undo(to: before)
          } else {
            answer()
          }
          checkAll()
        }
        if chance(15) {
          let cents = roll(10_000...90_000)
          change("the loan’s payment is \(cents)") { $0.finances.debts[0].payment = cents }
          typed = cents
          checkAll()
        }
        // A save from an older version has none of these.
        if chance(10) {
          let saved = older(book)
          change("open an older save") { $0 = saved }
          checkAll()
        }
        if chance(15), here.allSatisfy(settled) { startOver() }
        // The first card gets another account.
        if chance(4), here.contains("rew"), settled("rew"), !shared {
          let before = (book, here, arrived, listed)
          connect(mapping(["chk", "new", "trv"]))
          settle()
          checkAll()
          if chance(40) {
            undo(to: before.0)
            (here, arrived, listed) = (before.1, before.2, before.3)
            checkAll()
          }
        }
        // A backup gives the same totals, and so does carrying on with it.
        if chance(20) {
          var gone = book
          gone.plan.unlinkBank()
          gone.settleSavings(after: book)
          let copy: BudgetBook
          do {
            let backup = try BudgetBackup(book: book)
            copy = try BudgetBackup.open(backup.file, code: backup.code)
          } catch { fail("backup: \(error)") }
          check(copy, "restored", linked: false)
          if chance(40) {
            steps.append("\(today.brief): continue without the bank")
            saved.formUnion(entries.filter { $0.account == "chk" && moves($0) }.map(\.pair))
            book = chance(50) ? copy : gone
            offline = true
          }
        }
        next = today.plus(offline ? roll(1...6) : roll(1...3))
        today = today.plus(1)
      }
    }
    // The same bank and bills, and nothing else yet.
    func started() -> BudgetBook {
      var new = BudgetBook.personal(on: today)
      new.finances = finances
      new.plan.cardAccounts = book.plan.cardAccounts
      new.plan.members = book.plan.members
      new.plan.cardPayoffs = book.plan.cardPayoffs
      new.plan.paymentDay = book.plan.paymentDay
      new.plan.manualSchedules = book.plan.manualSchedules
      new.plan.schedules = book.plan.schedules
      return new
    }
    // Someone who sets up today sees the same totals.
    func startOver() {
      var new = self
      new.book = started()
      new.steps.append("\(today.brief): start over")
      (new.listed, new.arrived, new.saved, new.typed) = ([:], [], [], nil)
      for i in entries.indices {
        new.entries[i].typed = false
        if entries[i].kind == .person { new.entries[i].kind = .plain }
      }
      new.connect(mapping(here))
      new.settle()
      new.check(new.book, "first setup")
    }
    // Nobody can say which account something you entered belongs to until the bank lists it. A
    // correction on an account that's gone never shows either.
    func settled(_ account: String) -> Bool {
      entries.indices.allSatisfy {
        guard entries[$0].account == account else { return true }
        guard let cents = listed[$0] else { return !entries[$0].typed }
        return entries[$0].fix == nil || cents == entries[$0].cents(on: today)
      }
    }
    func older(_ book: BudgetBook) -> BudgetBook {
      func strip(_ value: Any) -> Any {
        if let list = value as? [Any] { return list.map(strip) }
        guard let fields = value as? [String: Any] else { return value }
        let new = ["replaces", "decided", "earlierSince", "lastChecking", "cardBills", "ownPayment", "arrived"]
        return fields.filter { !new.contains($0.key) }.mapValues(strip)
      }
      do {
        let saved = try JSONSerialization.jsonObject(with: JSONEncoder().encode(book))
        return try JSONDecoder().decode(
          BudgetBook.self, from: JSONSerialization.data(withJSONObject: strip(saved)))
      } catch { fail("older save: \(error)") }
    }
    // Mark what the balance already includes as paid, and answer the reviews.
    mutating func settle() {
      for entry in entries where entry.posted(on: today) && entry.shown > today {
        guard let due = entry.due, !book.plan.cleared.contains(due.key),
          let item = book.plan.schedules.first(where: { $0.id == due.schedule })
        else { continue }
        change("paid \(due.name)") { $0.plan.clearCash(item, date: due.original) }
      }
      answer()
    }
    // Undo and a restart settle the same book again. That may never change it.
    func settleAgain() {
      let before = book
      var book = book
      if book.settleSavings(after: before) {
        func text(_ book: BudgetBook) -> [String] {
          let f = book.finances
          return [
            "\(f.accounts)", "\(f.debts)", "\(f.home)", "\(f.history as Any)", "\(f.transfers as Any)",
            "\(f.leftOut as Any)", "\(book.plan.schedules)", "\(book.plan.cashHistory)",
          ]
        }
        for (a, b) in zip(text(before), text(book)) where a != b { print("WAS", a, "\nNOW", b) }
        fail("settling again changed something")
      }
    }
    mutating func undo(to before: BudgetBook) {
      steps.append("\(today.brief): undo")
      book = before
      settleAgain()
    }
  }

  static func checkRandomMonths() {
    let seeds = ProcessInfo.processInfo.environment["MONTHS"]?.split(separator: "-").compactMap { Int($0) }
    for seed in (seeds?.first ?? 1)...(seeds?.last ?? 20) {
      var months = Months(seed)
      months.run()
    }
  }
}
