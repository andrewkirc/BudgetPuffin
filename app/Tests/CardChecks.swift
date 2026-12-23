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
          account(
            $0.id, $0.name, balances[$0.id] ?? $0.balance, bank: $0.institution!, updated: now)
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
    // The same amount at another shop is not proof.
    var other = planned(12_000)
    refresh(&other, [row("g", "rew", day(12, 15), "Harbor Outfitters", -12_000)])
    precondition(other.feed.reviewCount == 1 && other.bookings.count == 1)
    precondition(other.question(for: other.feed.reviews[0]).main.reserve == nil)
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
}
