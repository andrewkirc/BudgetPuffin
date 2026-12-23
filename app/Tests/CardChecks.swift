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
    checkAcceptingSuggestions()
    try checkPaymentsOnTheirWay()
    checkCheckingFirst()
    checkScheduledPayoff()
    checkForecast()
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
    precondition(worth(plan) == 370_000 && plan.cardMoneyMoving == 30_000)
    precondition(finances.safety(finances.summary(plan, owner: nil), owner: nil).cash == 370_000)
    var apart = plan
    apart.unlinkBank()
    precondition(worth(apart) == 370_000 && apart.cardMoneyMoving == 0)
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
    refresh(&posted, [onCard, left], on: day(12, 18), balances: ["chk": 470_000])
    precondition(held(posted).isEmpty && total(posted) == before)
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
    precondition(plan.cardMoneyMoving == -30_000)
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
      let total = AutomaticBudget.items(for: plan, part).reduce(0) { $0 + $1.amount }
      precondition(abs(total) == budget.amount(part))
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

  // One entry as the bank tells it: maybe pending first, then posted, maybe under a new id.
  private struct Entry {
    let id: String
    let account: String
    let name: String
    let amount: Int
    let date: Date
    let shown: Date  // The first day the bank lists it.
    let posts: Date
    let newID: Bool
    func row(on day: Date) -> BankTransaction? {
      guard shown <= day else { return nil }
      let pending = posts > day
      return CardChecks.row(
        pending || !newID ? id : id + "-final", account, date, name, amount, pending: pending)
    }
  }

  // Weeks of made-up banking, one refresh at a time. A payment changes nothing, whichever side
  // the bank shows first. Everything else changes the total once, by its own amount.
  static func checkRandomMonths() {
    for seed in 1...80 {
      var random = Random(state: UInt64(seed))
      func roll(_ range: ClosedRange<Int>) -> Int { Int.random(in: range, using: &random) }
      func chance(_ percent: Int) -> Bool { roll(1...100) <= percent }
      let first = day(12, 3), last = day(1, 14), end = day(3, 25)
      let owed = ["rew": roll(300_000...500_000), "trv": roll(300_000...500_000)]
      let texts = ["rew": "BIRCH BANK CARD PAYMENT", "trv": "CEDAR CARD AUTOPAY"]
      let opening = roll(100_000...900_000)
      var entries = [Entry]()
      var number = 0
      func add(
        _ account: String, _ name: String, _ amount: Int, _ date: Date, wait: Int = 0,
        newID: Bool = false
      ) {
        number += 1
        entries.append(
          Entry(
            id: "e\(number)", account: account, name: name, amount: amount, date: date, shown: date,
            posts: date.plus(wait), newID: newID))
      }
      var paid = Set<Int>()
      var repeats = false
      for card in ["rew", "trv"] {
        var own = Set<Int>()
        // One payment both sides already show, so the app knows where this card is paid from.
        add(card, "Payment Thank You - Web", 10_000 + number, first)
        add("chk", texts[card]!, -(10_000 + number - 1), first)
        for _ in 0..<roll(1...4) {
          var amount = roll(2_000...40_000)
          // Now and then both cards get the same amount.
          if card == "trv", chance(30), let same = paid.sorted().first {
            amount = same
          } else {
            while !paid.insert(amount).inserted { amount += 1 }
          }
          if !own.insert(amount).inserted { repeats = true }
          let date = first.plus(roll(1...32))
          let gap = roll(-4...5)
          add(card, chance(80) ? "Payment Thank You - Web" : "AUTOPAY PAYMENT RECEIVED", amount,
            date.plus(max(0, -gap)), wait: roll(0...1))
          add("chk", texts[card]!, -amount, date.plus(max(0, gap)), wait: roll(0...1))
        }
        for i in 0..<roll(3...12) {
          let amount = roll(300...20_000), date = first.plus(roll(1...40))
          let shop = ["Fern Grocer", "Juniper Cafe", "Harbor Outfitters", "Tidewater Books"][roll(0...3)]
          add(card, shop, -amount, date, wait: roll(0...3), newID: i % 3 == 0)
          if chance(25) { add(card, shop, chance(50) ? amount : amount / 2, date.plus(roll(4...9))) }
        }
      }
      for _ in 0..<roll(0...5) {
        // Sometimes a purchase from checking costs the same as a card payment.
        let amount = chance(30) ? paid.sorted()[0] : roll(500...9_000)
        add("chk", "Quarry Hardware", -amount, first.plus(roll(1...40)), wait: roll(0...2))
      }

      var plan = linked(on: first, checking: opening, owed: owed["rew"]!)
      plan.paymentDay = [rewards: roll(1...31), travel: roll(1...31)]
      // Equal payments can be an installment, which plans for less than what's owed.
      if chance(25) || repeats { plan.cardPayoffs = [travel: .full] }
      let bill = CashSchedule(
        rule: Rule(
          name: "Orchard Electric", amount: -roll(5_000...20_000), start: day(12, roll(8...20)),
          frequency: .monthly, until: plan.limit))
      let pay = CashSchedule(
        rule: Rule(
          name: "Fernway payroll", amount: roll(100_000...300_000), start: day(12, roll(5...9)),
          frequency: .biweekly, until: plan.limit))
      plan.schedules = [bill, pay]
      var scheduled = 0
      for item in bill.occurrences(through: end) + pay.occurrences(through: end) where item.date <= end {
        scheduled += item.amount
        if item.date <= last {
          add("chk", item.name, item.amount, item.date, wait: 0)
        }
      }

      var today = first
      while today <= last {
        let rows = entries.compactMap { $0.row(on: today) }
        func balance(_ account: String, _ start: Int) -> Int {
          start + rows.filter { $0.account == account && !$0.pending }.reduce(0) { $0 + $1.amount }
        }
        let recent = today.plus(-12)
        refresh(
          &plan, rows.filter { $0.date >= recent }, on: today,
          balances: [
            "chk": balance("chk", opening), "rew": balance("rew", -owed["rew"]!),
            "trv": balance("trv", -owed["trv"]!),
          ], since: today == first ? day(12, 1).plus(-60) : recent)
        precondition(plan.feed.reviews.allSatisfy { plan.question(for: $0).main.button.count <= 22 })
        plan.acceptSafeReviews()
        if chance(10) {
          plan = try! JSONDecoder().decode(Plan.self, from: JSONEncoder().encode(plan))
        }

        // By hand: what you had, less what you owed, the schedule, and every purchase and refund.
        let changes = rows.filter { row in
          !texts.values.contains(row.name) && row.cardCredit() != .payment
            && ![bill.rule.name, pay.rule.name].contains(row.name)
            && !(row.amount > 0 && row.pending)
        }
        let expected =
          opening - owed["rew"]! - owed["trv"]! + scheduled + changes.reduce(0) { $0 + $1.amount }
        let flows = AutomaticBudget.lookAhead(for: plan, through: end).flows
        let known = flows.filter { $0.origin != .allowance && $0.origin != .later }
          .reduce(0) { $0 + $1.amount }
        precondition(known == expected, "Seed \(seed), \(today.brief): \(known) isn’t \(expected)")

        // Spending is every purchase in this period, less refunds, and never a payment.
        let budget = plan.automaticBudget!
        let spent = changes.filter { $0.date >= plan.periodStart && $0.date <= plan.end }
          .reduce(0) { $0 - $1.amount }
        if plan.feed.reviewCount == 0 {
          precondition(budget.spending == spent, "Seed \(seed), \(today.brief): \(budget.spending) spent, not \(spent)")
        }
        for part in budget.parts {
          let total = AutomaticBudget.items(for: plan, part).reduce(0) { $0 + $1.amount }
          precondition(abs(total) == abs(budget.amount(part)))
        }
        precondition(
          budget.remaining
            == budget.income + budget.otherIncome - budget.bills - budget.spending
            - budget.transfers - budget.planned)
        today = today.plus(roll(1...3))
      }
    }
  }
}
