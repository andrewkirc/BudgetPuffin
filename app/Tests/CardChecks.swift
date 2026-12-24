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
    checkClearedPayoff()
    checkAccountsThatStopped()
    checkManyEntries()
    try checkEarlierRows()
    checkSwappedAccounts()
    checkOldestRows()
    checkUnnamedDebits()
    checkScheduledPayoff()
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

  // "Electronic payment" for exactly what one card owes pays that card, on every page.
  static func checkVagueText() {
    for owed in [90_000, 91_000] {
      for pending in [true, false] {
        var plan = linked(on: day(12, 10), owed: owed)
        var vague = row("c", "chk", day(12, 16), "Electronic Payment", -90_000, pending: pending)
        vague.payment = true
        let shop = row("s", "rew", day(12, 15), "Harbor Outfitters", -1_000)
        refresh(
          &plan, [vague, shop], on: day(12, 16),
          balances: ["rew": -owed, "chk": pending ? 500_000 : 410_000])
        let name = "Owes \(owed), pending \(pending)"
        guard owed == 90_000 else {
          // Another amount could be for any card, so nobody guesses.
          precondition(AutomaticBudget.cardCash(for: plan).early.isEmpty, name)
          continue
        }
        // $5,000, less $900 and $400 on the cards.
        agree(plan, 370_000, name)
        precondition(estimates(plan).map(\.amount) == [-40_000], name)
        precondition(plan.likelyDues()[rewards] == nil, name)
        var gone = plan
        gone.unlinkBank()
        agree(gone, 370_000, name + ", disconnected")
        precondition(gone.currentChecking == 410_000 && gone.posted(rewards) == 0, name)
        gone.record(gone.newCharge(on: rewards, name: "Snack", amount: 1_000))
        precondition(worth(gone) == 369_000 && ledger(gone) == 369_000, name + ", then a purchase")
        // The card shows it a day later.
        refresh(
          &plan,
          [
            row("c", "chk", day(12, 16), "Electronic Payment", -90_000), shop,
            row("p", "rew", day(12, 17), "Payment Thank You - Web", 90_000),
          ], on: day(12, 17), balances: ["rew": 0, "chk": 410_000])
        agree(plan, 370_000, name + ", on the card")
      }
    }
    // A payback to someone, or a bill you cleared, for the same amount could be what it was.
    for payback in [true, false] {
      var plan = linked(on: day(12, 10))
      plan.setHousehold(plan.members + [Member(id: 1, name: "Robin")])
      if payback {
        plan.settlements = [Settlement(date: day(12, 15), member: 1, amount: -90_000)]
      } else {
        let rent = CashSchedule(rule: Rule(name: "Rent", amount: -90_000, start: day(12, 15)))
        plan.schedules = [rent]
        plan.clearCash(rent, date: day(12, 15))
      }
      var vague = row("c", "chk", day(12, 16), "Electronic Payment", -90_000)
      vague.payment = true
      refresh(&plan, [vague], on: day(12, 16), balances: ["chk": 410_000])
      precondition(AutomaticBudget.cardCash(for: plan).early.isEmpty)
      precondition(worth(plan) == 280_000)
    }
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
    let time = clock.measure { cards = CardCash(plan, rows: rows) { _ in .open } }
    precondition(cards!.moved.count == 501 && cards!.early.count == 500)
    // It took seven seconds when every entry was compared with every other one.
    precondition(time < .seconds(2), "\(time)")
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

  // Some banks only write "ACH withdrawal". Around the start of the period, the amount and the
  // day still say it paid the card.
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
    precondition(swapped.feed.earlier!.values.filter { $0.card == rewards }.count == 3)
    precondition(swapped.feed.knownSince(rewards) == fresh.feed.knownSince(rewards))
    precondition(estimates(swapped).map(\.amount) == estimates(fresh).map(\.amount))
    precondition(swapped.likelyDues() == fresh.likelyDues() && worth(swapped) == worth(fresh))
    // Before the next refresh nobody knows what the new account did, so plan for all of it.
    var waiting = open(["rew"])
    precondition(waiting.mapBank(["chk": .checking, "new": .card(rewards), "trv": .card(travel)]))
    precondition(waiting.feed.earlier?.values.contains { $0.card == rewards } != true)
    precondition(waiting.feed.knownSince(rewards) == nil)
    precondition(waiting.likelyDues()[rewards]?.amount == 70_000)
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

        // Net worth is what has posted. A payment never moves it, whichever side came first.
        let isPayment = { (row: BankTransaction) in
          texts.values.contains(row.name) || row.account != "chk" && row.cardCredit() == .payment
        }
        let settled = rows.filter { !$0.pending && !isPayment($0) }.reduce(0) { $0 + $1.amount }
        let own = opening - owed["rew"]! - owed["trv"]! + settled
        precondition(worth(plan) == own, "Seed \(seed), \(today.brief): worth \(worth(plan)), not \(own)")
        // Without the bank, what checking listed as pending has left it. Nothing else changes.
        if seed % 4 == 0 {
          var gone = plan
          gone.unlinkBank()
          let left = AutomaticBudget.lookAhead(for: gone, through: end).flows
            .filter { $0.origin != .allowance && $0.origin != .later }.reduce(0) { $0 + $1.amount }
          let holds = rows.filter { $0.account == "chk" && $0.pending && !isPayment($0) }
            .reduce(0) { $0 + $1.amount }
          precondition(left == known, "Seed \(seed), \(today.brief): \(left) after disconnecting")
          precondition(worth(gone) == own + holds, "Seed \(seed), \(today.brief): worth after")
          precondition(gone.automaticBudget!.remaining == plan.automaticBudget!.remaining)
        }

        // Spending is every purchase in this period, less refunds, and never a payment. An
        // entry that waits for an answer doesn't count yet.
        let budget = plan.automaticBudget!
        let asked = Set(plan.feed.reviews.map(\.id))
        let spent = changes.filter {
          $0.date >= plan.periodStart && $0.date <= plan.end && !asked.contains($0.id)
        }.reduce(0) { $0 - $1.amount }
        precondition(
          budget.spending == spent,
          "Seed \(seed), \(today.brief): \(budget.spending) spent, not \(spent)")
        for part in budget.parts {
          precondition(items(plan, part) == budget.amount(part), "Seed \(seed): \(part)")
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
