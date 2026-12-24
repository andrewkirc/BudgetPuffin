// SPDX-License-Identifier: MPL-2.0
import Foundation

// A card payment shows up twice: as money leaving checking, and as money reaching the card.
// Either side can come first, days apart. This pairs them, so a payment is counted once and
// its money is never in both places, or in neither.
struct CardCash {
  struct Payment {
    let card: Card
    let amount: Int
    let day: Date
    var id: UUID?  // The payment it was recorded as. Nil when it's only a bank entry so far.
    var onCard = true  // The card's balance already includes it.
    var elsewhere = false
    var text: BankTransaction?
    var past = false  // From before the first import.
    var former = false  // On an account the card used before.
  }
  private struct Debit {
    let id: String
    let amount: Int
    let day: Date
    var row: BankTransaction?
    var pays: [Card]?
    var use = Use.open
    var isOpen: Bool { if case .open = use { true } else { false } }
    var isOther: Bool { if case .other = use { true } else { false } }
  }
  // What already explains a checking entry. A bill's name can say which card it pays.
  enum Use { case open, bill([Card]), other }

  // The bank's checking entry for each payment in the plan.
  private(set) var paid = [UUID: String]()
  // Checking entries that paid a card. They only moved money, so they aren't spending.
  private(set) var moved = [String: Card]()
  // On the card, but not out of checking yet.
  private(set) var onTheWay = [Payment]()
  // Out of checking, or pending there, but not on the card yet, so its bank still says you owe it.
  private(set) var early = [Payment]()
  // The same, added up for each card.
  private(set) var owedLess = [Card: Int]()
  // What checking only lists as pending. Its posted balance still has this money.
  private(set) var pending = 0

  // A bank can take a few days to show the other side. After a week it isn't coming.
  static let patience = 7

  // `awaited` says something else still waits for an entry like this one. `held` leaves out
  // payments you said are already in the balance.
  init(
    _ plan: Plan, rows: [(row: BankTransaction, day: Date)], use: (String) -> Use,
    awaited: (BankTransaction, Card) -> Bool = { _, _ in false },
    held: ([Payment]) -> [Payment] = { $0 }
  ) {
    let payer = CardPayer(plan.feed)
    let payments = Self.payments(plan)
    var debits = rows.filter { $0.row.amount < 0 }.map {
      Debit(id: $0.row.id, amount: -$0.row.amount, day: $0.day, row: $0.row, use: use($0.row.id))
    }
    debits += (plan.feed.earlier ?? [:]).filter { $0.value.card == nil && $0.value.amount < 0 }.map {
      Debit(
        id: $0.key, amount: -$0.value.amount, day: cal.startOfDay(for: $0.value.date),
        pays: $0.value.pays)
    }
    guard !payments.isEmpty || !debits.isEmpty else { return }

    // 0 to 3, best first. Nil can't be this payment.
    func rank(_ debit: Debit, _ payment: Payment) -> Int? {
      let fit: Int?
      if let row = debit.row {
        fit = payer.rank(row, for: payment.card)
      } else if let cards = debit.pays {
        fit = cards.contains(payment.card) ? 1 : cards.isEmpty ? 2 : nil
      } else {
        fit = 3
      }
      guard let fit else { return nil }
      switch debit.use {
      case .other: return nil
      // A bill with another name is only this payment if you schedule the card's payments.
      case .bill where fit > 2: return plan.manualSchedules.contains(payment.card) ? fit : nil
      default: return fit > 2 && payment.elsewhere ? nil : fit
      }
    }
    var pairs = [(payment: Int, debit: Int, rank: Int)]()
    let amounts = Dictionary(grouping: debits.indices) { debits[$0].amount }
    for (i, payment) in payments.enumerated() {
      let reach = payment.id == nil && !payment.past ? 5 : 7
      for j in amounts[payment.amount] ?? [] where abs(Self.days(payment.day, debits[j].day)) <= reach {
        if let rank = rank(debits[j], payment) { pairs.append((i, j, rank)) }
      }
    }
    // Best text first. Of equal payments the older one arrives first, so a newer one still waits.
    pairs.sort {
      ($0.rank, payments[$0.payment].day, debits[$0.debit].day, debits[$0.debit].id, $0.payment)
        < ($1.rank, payments[$1.payment].day, debits[$1.debit].day, debits[$1.debit].id, $1.payment)
    }
    var partner = [Int: Int]()
    var taken = Set<Int>()
    var named = Set<Card>()
    for pair in pairs where partner[pair.payment] == nil && !taken.contains(pair.debit) {
      // Once a card's payments can be told by their text, the same amount alone isn't enough.
      if pair.rank < 3 {
        named.insert(payments[pair.payment].card)
      } else if named.contains(payments[pair.payment].card) {
        continue
      }
      partner[pair.payment] = pair.debit
      taken.insert(pair.debit)
    }
    for (i, j) in partner where debits[j].row != nil {
      if let id = payments[i].id { paid[id] = debits[j].id }
      if debits[j].isOpen { moved[debits[j].id] = payments[i].card }
    }

    // An account that stopped updating will never show the other side, so its week runs by the
    // calendar instead.
    let today = cal.startOfDay(for: plan.today)
    func seen(_ updated: Date?) -> Date {
      let day = cal.startOfDay(for: updated ?? today)
      return Self.days(day, today) < Self.patience ? day : today
    }
    func updated(_ card: Card) -> Date { seen(plan.feed.account(for: .card(card))?.updated) }
    func note(_ row: BankTransaction?) {
      if let row, row.pending, plan.feed.checkingLinked { pending -= row.amount }
    }
    func owe(less payment: Payment) {
      early.append(payment)
      owedLess[payment.card, default: 0] += payment.amount
    }
    // Paid, but the card's balance doesn't show it. Only for a while, or a payment the bank
    // reports in another way would be taken off twice.
    for (i, j) in partner.sorted(by: { $0.key < $1.key }) {
      if !payments[i].onCard {
        guard Self.days(debits[j].day, updated(payments[i].card)) < Self.patience else { continue }
        owe(less: payments[i])
      }
      note(debits[j].row)
    }

    let paidDebits = Set(partner.values)
    // The linked cards each checking entry pays, by its text or the bill it is.
    let pays = debits.map { debit -> [Card] in
      let named = debit.row.map(payer.cards(paidBy:)) ?? debit.pays ?? []
      if named.isEmpty, case .bill(let cards) = debit.use { return cards }
      return named
    }
    let reached = Set(paidDebits.flatMap { pays[$0] })
    // The two oldest that found no payment, for each card. One can be the entry being read.
    var unmatched = [Card: [Int]]()
    for j in debits.indices.sorted(by: { debits[$0].day < debits[$1].day })
    where !paidDebits.contains(j) {
      for card in pays[j] where unmatched[card, default: []].count < 2 {
        unmatched[card, default: []].append(j)
      }
    }
    for (j, debit) in debits.enumerated() where !paidDebits.contains(j) && !debit.isOther {
      let cards = pays[j]
      guard !cards.isEmpty else { continue }
      let exact = debit.row.map { payer.rank($0, for: cards[0]) == 0 } ?? false
      // Any of these cards could be the one, so each gets its week to show it.
      let latest = cards.map(updated).min()!
      let recent = Self.days(debit.day, latest) < Self.patience
      // The number says which card it paid. Only the bank's name could be a card that isn't
      // linked, unless earlier entries like it did reach these cards.
      let known =
        exact
        || !reached.isDisjoint(with: cards)
          && !cards.flatMap { unmatched[$0] ?? [] }.contains {
            $0 != j && Self.days(debits[$0].day, latest) >= Self.patience
          }
      if exact || (known && recent), debit.isOpen { moved[debit.id] = cards[0] }
      guard known, recent else { continue }
      // Two cards at one bank can share the text. The total owed is right either way.
      let card = cards.max {
        plan.posted($0) - owedLess[$0, default: 0] < plan.posted($1) - owedLess[$1, default: 0]
      }!
      owe(
        less: Payment(card: card, amount: debit.amount, day: debit.day, onCard: false, text: debit.row))
      note(debit.row)
    }
    // Exactly what a card owes, or owed at the end of a day since its last statement.
    func owes(_ card: Card, _ cents: Int, since first: Date) -> Bool {
      let posted = plan.posted(card) - owedLess[card, default: 0]
      var left = posted + plan.pending(card)
      if cents == posted || cents == left { return true }
      let facts = ReviewFacts(plan)
      var bought = [Date: Int]()
      func add(_ date: Date, _ amount: Int) {
        if date >= first { bought[cal.startOfDay(for: date), default: 0] += amount }
      }
      for charge in plan.charges where charge.card == card { add(charge.purchaseDate, charge.amount) }
      // The balance has these too: what waits for an answer, and what came before the first import.
      for record in plan.feed.reviews
      where record.destination == .card(card) && !record.transaction.pending
        && !plan.isWaitingPayment(record, facts)
      { add(record.transaction.date, -record.transaction.amount) }
      for row in (plan.feed.earlier ?? [:]).values where row.card == card && !row.payment {
        add(row.date, -row.amount)
      }
      for day in bought.sorted(by: { $0.key > $1.key }) {
        left -= day.value
        if left == cents { return true }
      }
      return false
    }
    // A payment that names nobody, for exactly what one card owes, is that card's.
    for (j, debit) in debits.enumerated()
    where !paidDebits.contains(j) && debit.isOpen && moved[debit.id] == nil {
      let recent = plan.cards.filter { Self.days(debit.day, updated($0)) < Self.patience }
      guard !recent.isEmpty, debit.row.map(CardPayer.namesNobody) ?? (debit.pays == []),
        let card = recent.first(where: {
          owes($0, debit.amount, since: debit.day.plus(-CardForecast.statementDays))
        }), debit.row.map({ awaited($0, card) }) != true
      else { continue }
      moved[debit.id] = card
      owe(
        less: Payment(card: card, amount: debit.amount, day: debit.day, onCard: false, text: debit.row))
      note(debit.row)
    }

    guard plan.feed.checkingLinked else { return }
    let balance = plan.feed.linkedChecking.map { seen($0.updated) }.min() ?? today
    let since = plan.feed.checkingSince.map { cal.startOfDay(for: $0).plus(3) }
    let otherChecking = plan.feed.accounts.contains {
      plan.feed.mapping[$0.id] == nil && $0.reportedKind == .checking
    }
    // The account the card's own text says it came from.
    func source(_ payment: Payment) -> BankAccount? {
      guard let mask = payment.text.flatMap({ BankName.mask(in: $0.name) }),
        let source = plan.feed.accounts.first(where: { $0.digits == mask }),
        plan.feed.mapping[source.id] != .card(payment.card)
      else { return nil }
      return source
    }
    // Is this card usually paid from this checking? The latest payment that shows it decides.
    func paidFromHere(_ index: Int) -> Bool {
      let payment = payments[index]
      if let source = source(payment) { return plan.feed.mapping[source.id] == .checking }
      // Another account the card used before may have been paid from somewhere else.
      let account = payment.text?.account
      let former = account.map { plan.feed.mapping[$0] != .card(payment.card) } ?? payment.former
      let others = payments.indices.filter {
        $0 != index && payments[$0].card == payment.card && (former || !payments[$0].former)
          && (account == nil || payments[$0].text.map { $0.account == account } != false)
      }.sorted { payments[$0].day > payments[$1].day }
      for i in others {
        if partner[i] != nil { return true }
        if payments[i].elsewhere { return false }
        if payments[i].onCard, let since, payments[i].day >= since,
          Self.days(payments[i].day, balance) >= Self.patience
        {
          return false
        }
      }
      return !otherChecking
    }
    onTheWay = held(
      payments.indices.filter { i in
        guard partner[i] == nil, payments[i].onCard, !payments[i].elsewhere else { return false }
        // Without a name in the text, any of the checking accounts could still show it.
        let read = source(payments[i]).map { seen($0.updated) } ?? balance
        return Self.days(payments[i].day, read) < Self.patience && paidFromHere(i)
      }.map { payments[$0] })
  }

  // Paid, but still in the posted checking balance.
  var leaving: Int { onTheWay.reduce(pending) { $0 + $1.amount } }

  // Everything that paid a card, from the plan, from entries still waiting for an answer, and
  // from before the first import.
  private static func payments(_ plan: Plan) -> [Payment] {
    var entries = [UUID: BankTransaction]()
    var waiting = [Payment]()
    let facts = ReviewFacts(plan)
    for record in plan.feed.records.values {
      let row = record.transaction
      if case .payment(let id) = record.status {
        entries[id] = row
      } else if case .card(let card) = record.destination, plan.isWaitingPayment(record, facts),
        // Once a card's bank is gone, nothing that was pending there will post.
        !row.pending || plan.cardBalances[card] != nil
      {
        waiting.append(
          Payment(
            card: card, amount: row.amount, day: cal.startOfDay(for: row.date), onCard: !row.pending,
            text: row))
      }
    }
    let recorded = plan.payments.map { payment in
      let entry = entries[payment.id]
      return Payment(
        card: payment.card, amount: payment.amount,
        day: cal.startOfDay(for: entry?.date ?? payment.date), id: payment.id,
        // The bank's balance only includes what the bank has listed.
        onCard: plan.cardBalances[payment.card] == nil || entry != nil,
        elsewhere: payment.elsewhere == true, text: entry)
    }
    let past = (plan.feed.earlier ?? [:]).sorted { $0.key < $1.key }.compactMap { _, row -> Payment? in
      guard row.payment, let card = row.card, plan.cards.contains(card) else { return nil }
      return Payment(
        card: card, amount: row.amount, day: cal.startOfDay(for: row.date), id: row.id,
        elsewhere: row.elsewhere == true, past: true, former: row.former == true)
    }
    return recorded
      + waiting.sorted { ($0.day, $0.text!.id) < ($1.day, $1.text!.id) } + past
  }

  // Both are the start of a day.
  static func days(_ from: Date, _ to: Date) -> Int {
    Int((to.timeIntervalSince(from) / 86400).rounded())
  }
}

extension Plan {
  // An entry on a card that's probably a payment, before anyone says so.
  func isWaitingPayment(_ record: BankRecord, _ facts: ReviewFacts) -> Bool {
    record.transaction.amount > 0 && (record.status == .review || record.status == .awaitingCredit)
      && cardCredit(record.transaction, facts) != .refund
  }

  // A recorded payment, or one from before the first import.
  func cardPayment(_ id: UUID) -> CardPayment? {
    if let payment = payments.first(where: { $0.id == id }) { return payment }
    guard let row = feed.earlier?.values.first(where: { $0.id == id }), let card = row.card else {
      return nil
    }
    return CardPayment(id: id, card: card, amount: row.amount, date: row.date)
  }

  // Nothing in this checking account will match it, so stop holding the money. The card's
  // next payments aren't held either, until one shows up in checking.
  mutating func paidElsewhere(_ id: UUID) {
    if let i = payments.firstIndex(where: { $0.id == id }) {
      payments[i].elsewhere = true
    } else {
      feed.paidElsewhere(id)
    }
  }
}
