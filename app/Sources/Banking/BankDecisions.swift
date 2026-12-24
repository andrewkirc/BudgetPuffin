// SPDX-License-Identifier: MPL-2.0
import Foundation

// What the bank's own text settles is recorded without asking, and Activity lists it so it
// can be changed. Everything else waits, with the reason and a careful first choice.
extension Plan {
  private struct Answer {
    let decision: BankDecision
    var reserve: String?
  }

  // Run after every import. Purchases come first, so a refund can find the one it's for.
  mutating func settleReviews() {
    guard !isDemo else { return }
    dropCancelledHolds()
    let waiting = feed.reviews.filter { $0.asked != true }
    for record in waiting.filter({ $0.transaction.amount < 0 })
      + waiting.filter({ $0.transaction.amount > 0 })
    {
      guard let answer = certainAnswer(record),
        resolveBank(record.id, as: answer.decision, reserve: answer.reserve)
      else { continue }
      feed.records[record.id]?.decided = true
    }
  }

  // A shop that cancels an order can send a credit for the same amount before either is final.
  // Neither will ever post, so neither counts. If one does post after all, it's a real entry.
  private mutating func dropCancelledHolds() {
    let holds = feed.records.values.filter {
      $0.transaction.pending && $0.asked != true && $0.missingSince == nil
        && $0.destination != .checking
    }.sorted { ($0.transaction.date, $0.id) < ($1.transaction.date, $1.id) }
    var used = Set<String>()
    for credit in holds where credit.status == .awaitingCredit {
      let row = credit.transaction
      let found = holds.first { hold in
        let other = hold.transaction
        guard !used.contains(hold.id), other.account == row.account, other.amount == -row.amount,
          row.isFrom(other), abs(other.date.timeIntervalSince(row.date)) <= 7 * 86400
        else { return false }
        if hold.status == .review { return true }
        guard let charge = charges.first(where: { $0.id == hold.chargeID }) else { return false }
        return isUntouched(charge, from: other)
      }
      guard let found else { continue }
      used.insert(found.id)
      if let id = found.chargeID { removeActivity(id) }
      for (id, partner) in [(found.id, credit.id), (credit.id, found.id)] {
        feed.records[id]?.status = .expired
        feed.records[id]?.cancels = partner
        feed.records[id]?.decided = true
      }
    }
  }

  // The other half is final after all, so this one is an entry of its own again. If the bank
  // no longer lists it, it stays gone.
  mutating func separateHold(_ id: String, listed: Bool) {
    guard var record = feed.records[id], record.status == .expired else { return }
    if listed { record.status = record.transaction.amount > 0 ? .awaitingCredit : .review }
    record.cancels = nil
    record.decided = nil
    feed.records[id] = record
  }

  // Nobody has changed the purchase this hold made.
  private func isUntouched(_ charge: Charge, from row: BankTransaction) -> Bool {
    charge.pending && charge.amount == -row.amount && !hasDetails(charge)
      && [row.name, row.purchaseName].contains(charge.name)
  }

  // What someone added to a purchase. The bank can't give it back.
  private func hasDetails(_ charge: Charge) -> Bool {
    !charge.items.isEmpty || charge.overrideShare != nil || charge.event != nil || charge.note != nil
  }

  func cardCredit(_ row: BankTransaction, _ facts: ReviewFacts? = nil) -> CardCredit {
    let bank = feed.accounts.first { $0.id == row.account }?.name ?? ""
    let reading = row.cardCredit(at: bank)
    guard reading == .unclear, case .card(let card) = feed.records[row.id]?.destination else {
      return reading
    }
    // A shop you bought from on this card can have "payment" in its name.
    let facts = facts ?? ReviewFacts(self)
    if facts.shops[card]?.contains(row.merchant) == true { return .refund }
    let paid = facts.checking[-row.amount]?.contains {
      abs($0.date.timeIntervalSince(row.date)) <= 7 * 86400
        && (facts.payer.rank($0, for: card) ?? 9) <= 1
    }
    return paid == true ? .payment : .unclear
  }

  private func certainAnswer(_ record: BankRecord) -> Answer? {
    guard case .card(let card) = record.destination else { return nil }
    let row = record.transaction
    let facts = ReviewFacts(self)
    if row.amount > 0 {
      switch cardCredit(row, facts) {
      case .payment:
        let known = payments.filter {
          $0.card == card && $0.amount == row.amount
            && abs($0.date.timeIntervalSince(row.date)) <= 7 * 86400
        }
        let claimed = claims(on: known.map(\.id))
        // Entered by hand before the bank reported it.
        if let entered = known.first(where: { claimed[$0.id] == nil }) {
          return Answer(decision: .payment(entered.id))
        }
        // A statement file and the bank can both list one payment.
        guard claimed.values.allSatisfy({ $0 == row.account }) else { return nil }
        return Answer(decision: .payment(nil))
      case .refund:
        let bought = refundable(row, on: card, facts).filter { alike(row, $0, facts) }
        guard let latest = bought.first,
          bought.allSatisfy({ $0.allocations == latest.allocations })
        else { return nil }
        return Answer(decision: .link(latest.id))
      case .unclear: return nil
      }
    }
    let matches = bankMatches(record, facts)
    let plans = plannedMatches(row, in: facts.bookings)
    if matches.isEmpty {
      guard !plans.isEmpty else { return Answer(decision: .add) }
      // The nearest one planned at that shop. Two at the same price each take their own date.
      let close = plans.filter { $0.named && isClose(-row.amount, to: $0.booking.amount) }
      let exact = close.first { $0.booking.amount == -row.amount }
      guard let plan = exact ?? (Set(close.map(\.booking.id)).count == 1 ? close.first : nil) else {
        return nil
      }
      return Answer(decision: .add, reserve: plan.booking.key)
    }
    // The hold is gone from the bank's list and the same shop posted the same amount.
    let same = matches.filter { $0.amount == -row.amount }
    guard !row.pending, same.count == 1, hold(behind: same[0].id, for: row)?.missingSince != nil else {
      return nil
    }
    return Answer(decision: .link(same[0].id))
  }

  private func hold(behind charge: UUID, for row: BankTransaction) -> BankRecord? {
    feed.records.values.first {
      $0.chargeID == charge && $0.transaction.pending && $0.transaction.account == row.account
        && row.isFrom($0.transaction)
    }
  }

  // Which bank account each payment came from. A payment entered by hand has none.
  private func claims(on ids: [UUID]) -> [UUID: String] {
    feed.records.values.reduce(into: [:]) { result, record in
      if case .payment(let id) = record.status, ids.contains(id) {
        result[id] = record.transaction.account
      }
    }
  }

  // Purchases this credit could return in full, newest first.
  private func refundable(_ row: BankTransaction, on card: Card, _ facts: ReviewFacts) -> [Charge] {
    facts.charges(for: row.amount).filter {
      $0.card == card && $0.amount == row.amount && !$0.pending && facts.canItemize($0)
        && $0.purchaseDate <= row.date && row.date.timeIntervalSince($0.purchaseDate) <= 120 * 86400
    }.sorted { $0.purchaseDate > $1.purchaseDate }
  }

  private func alike(_ row: BankTransaction, _ charge: Charge, _ facts: ReviewFacts) -> Bool {
    if row.isFrom(charge.name) { return true }
    // A purchase can have a hold and a final entry, each with its own text.
    if facts.entries[charge.id]?.contains(where: { row.isFrom($0.transaction) }) == true {
      return true
    }
    // "Maplepass Credit" for a purchase from "Maple Pass".
    let (a, b) = (CardText.squashed(row.title), CardText.squashed(charge.name))
    return min(a.count, b.count) >= 5 && (a.contains(b) || b.contains(a))
  }

  // Planned amounts are round numbers and prices creep up.
  private func isClose(_ amount: Int, to planned: Int) -> Bool {
    abs(amount - planned) <= max(500, planned / 4)
  }
}

// What questions look up, read once for a whole list of them. Going through every purchase and
// bank entry again for each question made a long list slow to draw.
final class ReviewFacts {
  private let plan: Plan
  init(_ plan: Plan) { self.plan = plan }

  lazy var bookings = plan.bookings
  lazy var payer = CardPayer(plan.feed)
  private lazy var refunded = Set(plan.charges.compactMap(\.reversalOf))
  func canItemize(_ charge: Charge) -> Bool { charge.amount > 0 && !refunded.contains(charge.id) }
  // The bank's entries for each purchase.
  lazy var entries = plan.feed.records.values.reduce(into: [UUID: [BankRecord]]()) {
    if let id = $1.chargeID { $0[id, default: []].append($1) }
  }
  // Checking entries by amount.
  lazy var checking = plan.feed.records.values.reduce(into: [Int: [BankTransaction]]()) {
    if $1.status == .checking { $0[$1.transaction.amount, default: []].append($1.transaction) }
  }
  // Where each card was used.
  lazy var shops = plan.feed.records.values.reduce(into: [Card: Set<String>]()) {
    if case .card(let card) = $1.destination, $1.transaction.amount < 0 {
      $0[card, default: []].insert($1.transaction.merchant)
    }
  }
  private lazy var amounts = Dictionary(grouping: plan.charges.indices) {
    plan.charges[$0].amount.magnitude
  }
  // Not final or typed in by hand, so the bank's amount can still be another one.
  private lazy var open = plan.charges.indices.filter {
    plan.charges[$0].pending || plan.charges[$0].source == nil
  }

  // Everything that could belong with a bank entry for this amount, in the plan's order.
  func charges(for amount: Int) -> [Charge] {
    var found = amounts[amount.magnitude] ?? []
    if amount < 0 { found = Set(found).union(open).sorted() }
    return found.map { plan.charges[$0] }
  }
}

// MARK: - What to ask

// One entry the app can't settle alone: why, and what each button does.
struct BankQuestion {
  struct Choice: Identifiable {
    let id: Int
    let title: String
    let decision: Plan.BankDecision
    var reserve: String?
    // A button stays on one line. The reason above it already names the entry.
    var short: String?
    var button: String { short ?? title }
  }
  let why: String
  let main: Choice
  var others = [Choice]()
  // The main choice fits so well that "Accept all" can include it.
  var safe = false
}

extension Plan {
  func question(for record: BankRecord, _ facts: ReviewFacts? = nil) -> BankQuestion {
    let facts = facts ?? ReviewFacts(self)
    return record.transaction.amount > 0
      ? creditQuestion(record, facts) : purchaseQuestion(record, facts)
  }

  // The careful answer comes first: a payment never raises what's left to spend.
  private func creditQuestion(_ record: BankRecord, _ facts: ReviewFacts) -> BankQuestion {
    typealias Choice = BankQuestion.Choice
    let row = record.transaction
    guard case .card(let card) = record.destination, !row.pending else {
      return BankQuestion(
        why: "This isn’t final yet. Your spending is unchanged for now.",
        main: Choice(id: 0, title: "Skip", decision: .ignore))
    }
    let known = payments.first {
      $0.card == card && $0.amount == row.amount
        && abs($0.date.timeIntervalSince(row.date)) <= 7 * 86400
    }
    let bought = refundable(row, on: card, facts)
    let paid = Choice(id: 1, title: "It’s a card payment", decision: .payment(nil))
    let back = Choice(id: 2, title: "Money back", decision: .add)
    let refunds = bought.prefix(3).enumerated().map {
      Choice(
        id: 10 + $0.offset, title: "Refund of \($0.element.name), \($0.element.purchaseDate.brief)",
        decision: .link($0.element.id), short: "It’s a refund")
    }
    switch cardCredit(row, facts) {
    case .payment:
      if let known {
        return BankQuestion(
          why: "A \(known.amount.usd) payment on \(known.date.brief) is already here. This looks like the same one.",
          main: Choice(id: 0, title: "Same payment", decision: .payment(known.id)),
          others: [Choice(id: 1, title: "Another payment", decision: .payment(nil)), back],
          safe: record.asked != true)
      }
      return BankQuestion(
        why: "This reads like a payment to the card. It lowers what you owe, not what you spent.",
        main: paid, others: refunds + [back])
    case .unclear:
      return BankQuestion(
        why: "This could be a payment you made or money you got back. The bank’s text doesn’t say.",
        main: paid, others: refunds + [back])
    case .refund:
      if let first = refunds.first {
        return BankQuestion(
          why: "Same amount as \(bought[0].name) on \(bought[0].purchaseDate.brief).",
          main: first, others: refunds.dropFirst() + [back, paid],
          safe: record.asked != true && alike(row, bought[0], facts))
      }
      let text = CardText.words(row.name + " " + (row.payee ?? ""))
      // "Amazon refund" is from the store, even when no purchase here has its price.
      let rest = text.filter { !$0.hasPrefix("refund") && !$0.hasPrefix("return") }
      let store = rest.count < text.count && !CardText.isReturning(rest)
        && !CardText.names(in: rest, bank: []).isEmpty
      return BankQuestion(
        why: CardText.isReturning(text) && !store
          ? "This looks like a reward or a credit from the bank. It lowers what you spent."
          : "\(row.title) gave some money back. It lowers what you spent.",
        main: back, others: [paid], safe: record.asked != true)
    }
  }

  private func purchaseQuestion(_ record: BankRecord, _ facts: ReviewFacts) -> BankQuestion {
    typealias Choice = BankQuestion.Choice
    let row = record.transaction
    let matches = bankMatches(record, facts)
    let plans = plannedMatches(row, in: facts.bookings)
    let named = plans.first(where: \.named)?.booking
    let reserve = named?.key
    let add = Choice(
      id: 0, title: matches.isEmpty ? "Add as a purchase" : "A separate purchase", decision: .add,
      reserve: reserve)
    let links = matches.prefix(4).enumerated().map { index, charge in
      Choice(
        id: 10 + index,
        title: "Same as \(charge.name), \(charge.purchaseDate.brief), \(charge.amount.usd)",
        decision: .link(charge.id), reserve: reserve, short: "Same purchase")
    }
    let planned = plans.prefix(3).enumerated().map { index, plan in
      Choice(
        id: 20 + index, title: "It’s the planned \(plan.booking.name), \(plan.booking.amount.usd)",
        decision: .add, reserve: plan.booking.key, short: "It’s the planned one")
    }
    if let charge = matches.first {
      let same = matches.count == 1 && row.isFrom(charge.name)
      let entered = charge.source == nil
      let when = charge.purchaseDate.brief
      if same && charge.amount == -row.amount && entered {
        return BankQuestion(
          why: "You entered \(charge.name) for the same amount on \(when).",
          main: links[0], others: [add], safe: record.asked != true)
      }
      if same && !row.pending && charge.pending {
        return BankQuestion(
          why: charge.amount == -row.amount
            ? "\(charge.name) on \(when) has the same price and isn’t final yet."
            : "\(charge.name) on \(when) was \(charge.amount.usd) and wasn’t final. A tip can change the total.",
          main: links[0], others: [add])
      }
      return BankQuestion(
        why: "This could be a purchase that’s already here.", main: add,
        others: links + (named == nil ? planned : []))
    }
    if let named {
      return BankQuestion(
        why: "You planned \(named.amount.usd) for \(named.name) around now. This one is \((-row.amount).usd).",
        main: planned.first ?? add,
        others: planned.dropFirst()
          + [Choice(id: 1, title: "Something else. Keep the plan", decision: .add)])
    }
    if let plan = plans.first?.booking {
      return BankQuestion(
        why: "Same amount as your planned \(plan.name) on \(plan.date.brief).",
        main: Choice(
          id: 0, title: "Something else. Keep the plan", decision: .add,
          short: "Not the planned one"),
        others: planned)
    }
    return BankQuestion(
      why: "You asked to check this one.", main: add,
      others: facts.bookings.filter { $0.amount > 0 }.prefix(4).enumerated().map {
        Choice(
          id: 20 + $0.offset, title: "It’s the planned \($0.element.name), \($0.element.amount.usd)",
          decision: .add, reserve: $0.element.key)
      })
  }

  // Reviews whose first choice is all but certain.
  var safeReviews: [BankRecord] {
    let facts = ReviewFacts(self)
    return feed.reviews.filter { question(for: $0, facts).safe }
  }

  @discardableResult
  mutating func acceptSafeReviews() -> Int {
    var count = 0
    for record in safeReviews {
      // Each answer can change the next question.
      let question = question(for: record)
      guard question.safe,
        resolveBank(record.id, as: question.main.decision, reserve: question.main.reserve)
      else { continue }
      count += 1
    }
    return count
  }
}

// MARK: - What the app decided

extension Plan {
  // Newest first, for about as long as someone would look back.
  var decidedEntries: [BankRecord] {
    feed.records.values.filter {
      $0.decided == true && $0.transaction.date >= min(periodStart, today.plus(-31))
        // A cancelled order is one line, not two.
        && !($0.cancels != nil && $0.transaction.amount > 0)
    }.sorted { ($0.transaction.date, $0.id) > ($1.transaction.date, $1.id) }
  }

  func decision(for record: BankRecord) -> String {
    if record.cancels != nil { return "Cancelled before it was final. Not counted." }
    if case .payment = record.status { return "Card payment. Not spending." }
    guard let charge = charges.first(where: { $0.id == record.chargeID }) else { return "Not counted." }
    if let id = charge.reversalOf, let bought = charges.first(where: { $0.id == id }) {
      return "Refund of \(bought.name), \(bought.purchaseDate.brief)."
    }
    if charge.match != nil { return "Counted instead of the purchase you planned." }
    return record.transaction.pending ? "Purchase, not final yet." : "Purchase."
  }

  // A purchase with a refund has to lose the refund first.
  func canReopen(_ record: BankRecord) -> Bool {
    charges.first { $0.id == record.chargeID }.map { !hasRefund($0) } ?? true
  }

  // The purchase goes away until it's sorted again, so what was added to it is lost. One that
  // goes back to its hold keeps everything.
  func reopeningLosesDetails(_ record: BankRecord) -> Bool {
    guard let charge = charges.first(where: { $0.id == record.chargeID }), hasDetails(charge) else {
      return false
    }
    return record.replaces.flatMap { feed.records[$0] }?.status != .superseded
  }

  // Takes back any answer, the app's or your own. It waits in the review list from then on.
  @discardableResult
  mutating func reopenBank(_ id: String) -> Bool {
    guard !isDemo, let record = feed.records[id], record.destination != .checking else { return false }
    switch record.status {
    case .ignored: break
    case .expired where record.cancels != nil: break
    case .payment: removePayment(of: record)
    case .charge(let charge):
      guard let entry = charges.first(where: { $0.id == charge }), !hasRefund(entry) else { return false }
      // Give the purchase back to the hold it came from, without the tip. If no link says which
      // hold that is, don't guess.
      if let hold = record.replaces.flatMap({ feed.records[$0] }), hold.status == .superseded,
        let i = charges.firstIndex(where: { $0.id == charge })
      {
        feed.records[hold.id]?.status = .charge(charge)
        if charges[i].amount == -record.transaction.amount {
          charges[i].post(-hold.transaction.amount)
        }
        charges[i].pending = hold.transaction.pending
      } else {
        removeActivity(charge)
      }
    default: return false
    }
    for entry in [id, record.cancels].compactMap({ $0 }) {
      guard let row = feed.records[entry]?.transaction else { continue }
      feed.records[entry]?.status = row.pending && row.amount > 0 ? .awaitingCredit : .review
      feed.records[entry]?.asked = true
      feed.records[entry]?.decided = nil
      feed.records[entry]?.cancels = nil
      feed.records[entry]?.replaces = nil
    }
    return true
  }
}
