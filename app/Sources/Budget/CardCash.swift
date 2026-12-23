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
    var id: UUID?  // The payment in the plan. Nil when it's only a bank entry so far.
    var onCard = true  // The card's balance already includes it.
    var elsewhere = false
    var text: BankTransaction?
    var past = false  // From before the first import.
  }
  private struct Debit {
    let id: String
    let amount: Int
    let day: Date
    var row: BankTransaction?
    var pays: [Card]?
    var use = Use.open
  }
  // What already explains a checking entry.
  enum Use { case open, bill, other }

  // The bank's checking entry for each payment in the plan.
  private(set) var paid = [UUID: String]()
  // Checking entries that paid a card. They only moved money, so they aren't spending.
  private(set) var moved = Set<String>()
  // On the card, but not out of checking yet.
  private(set) var onTheWay = [Payment]()
  // Out of checking, but not on the card yet, so the bank still says you owe it.
  private(set) var early = [Card: Int]()

  // A bank can take a few days to show the other side. After a week it isn't coming.
  static let patience = 7

  init(_ plan: Plan, rows: [(row: BankTransaction, day: Date)], use: (String) -> Use) {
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
      } else {
        let cards = debit.pays ?? []
        fit = cards.contains(payment.card) ? 1 : cards.isEmpty ? 2 : nil
      }
      guard let fit else { return nil }
      switch debit.use {
      case .other: return nil
      // A bill with another name is only this payment if you schedule the card's payments.
      case .bill where fit > 2: return plan.manualSchedules.contains(payment.card) ? fit : nil
      default: return fit > 2 && (payment.elsewhere || payment.past) ? nil : fit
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
      if debits[j].use == .open { moved.insert(debits[j].id) }
    }

    func updated(_ card: Card) -> Date {
      cal.startOfDay(for: plan.feed.account(for: .card(card))?.updated ?? plan.today)
    }
    // Paid, but the card's balance doesn't show it. Only for a while, or a payment the bank
    // reports in another way would be taken off twice.
    for (i, j) in partner
    where !payments[i].onCard && Self.days(debits[j].day, updated(payments[i].card)) < Self.patience {
      early[payments[i].card, default: 0] += payments[i].amount
    }
    let paidDebits = Set(partner.values)
    for (j, debit) in debits.enumerated() where !paidDebits.contains(j) && debit.use != .other {
      guard let row = debit.row else { continue }
      let cards = payer.cards(paidBy: row)
      guard !cards.isEmpty else { continue }
      let exact = payer.rank(row, for: cards[0]) == 0
      let recent = Self.days(debit.day, cards.map(updated).min()!) < Self.patience
      // The number says which card it paid. Only the bank's name could be a card that isn't
      // linked, unless earlier entries like it did reach these cards.
      let known = exact || debits.indices.contains { k in
        guard paidDebits.contains(k) else { return false }
        return debits[k].row.map { !Set(payer.cards(paidBy: $0)).isDisjoint(with: cards) }
          ?? !Set(debits[k].pays ?? []).isDisjoint(with: cards)
      } && !debits.indices.contains { k in
        guard !paidDebits.contains(k), k != j else { return false }
        let pays = debits[k].row.map(payer.cards(paidBy:)) ?? debits[k].pays ?? []
        return !Set(pays).isDisjoint(with: cards)
          && Self.days(debits[k].day, updated(cards[0])) >= Self.patience
      }
      if exact || (known && recent), debit.use == .open { moved.insert(debit.id) }
      guard known, recent else { continue }
      // Two cards at one bank can share the text. The total owed is right either way.
      let card = cards.max {
        plan.posted($0) - early[$0, default: 0] < plan.posted($1) - early[$1, default: 0]
      }!
      early[card, default: 0] += debit.amount
    }

    guard plan.feed.checkingLinked else { return }
    let balance = cal.startOfDay(for: plan.checkingDate)
    let since = plan.feed.checkingSince.map { cal.startOfDay(for: $0).plus(3) }
    let otherChecking = plan.feed.accounts.contains {
      plan.feed.mapping[$0.id] == nil && $0.reportedKind == .checking
    }
    // Is this card usually paid from this checking? The latest payment that shows it decides.
    func paidFromHere(_ index: Int) -> Bool {
      let payment = payments[index]
      if let mask = payment.text.flatMap({ BankName.mask(in: $0.name) }),
        let source = plan.feed.accounts.first(where: { $0.digits == mask }),
        plan.feed.mapping[source.id] != .card(payment.card)
      {
        return plan.feed.mapping[source.id] == .checking
      }
      let others = payments.indices.filter { $0 != index && payments[$0].card == payment.card }
        .sorted { payments[$0].day > payments[$1].day }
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
    onTheWay = payments.indices.filter { i in
      partner[i] == nil && payments[i].onCard && !payments[i].elsewhere
        && Self.days(payments[i].day, balance) < Self.patience && paidFromHere(i)
    }.map { payments[$0] }
  }

  // Everything that paid a card, from the plan, from entries still waiting for an answer, and
  // from before the first import.
  private static func payments(_ plan: Plan) -> [Payment] {
    var entries = [UUID: BankTransaction]()
    var waiting = [Payment]()
    for record in plan.feed.records.values {
      let row = record.transaction
      if case .payment(let id) = record.status {
        entries[id] = row
      } else if case .card(let card) = record.destination, row.amount > 0,
        record.status == .review || record.status == .awaitingCredit, plan.cardCredit(row) != .refund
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
      return Payment(card: card, amount: row.amount, day: cal.startOfDay(for: row.date), past: true)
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
  // What the checking and card balances count twice right now, less what neither counts.
  var cardMoneyMoving: Int {
    guard !isDemo, feed.checkingLinked else { return 0 }
    let cards = AutomaticBudget.cardCash(for: self)
    return cards.onTheWay.reduce(0) { $0 + $1.amount } - cards.early.values.reduce(0, +)
  }

  // Nothing in this checking account will match it, so stop holding the money. The card's
  // next payments aren't held either, until one shows up in checking.
  mutating func paidElsewhere(_ id: UUID) {
    guard let i = payments.firstIndex(where: { $0.id == id }) else { return }
    payments[i].elsewhere = true
  }
}
