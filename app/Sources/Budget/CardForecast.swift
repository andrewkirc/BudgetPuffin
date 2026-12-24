// SPDX-License-Identifier: MPL-2.0
import Foundation

// How much of a card to expect to pay each month. Nil in the plan means the app estimates it.
enum CardPayoff: Codable, Equatable {
  case full
  case fixed(Int)
}

// What each card will likely take from checking, and when. A bank asks for the balance on the
// last statement, about 25 days before the payment is due. Anything bought since waits a month.
struct CardForecast {
  struct Due: Equatable {
    let date: Date
    let amount: Int
    let note: String
  }
  static let statementDays = 25
  static let fullNote = "Estimate from today’s card balance"

  private let plan: Plan
  private let card: Card
  private let today: Date
  private let total: Int  // Posted and pending, less what already left checking.
  private let first: Date
  private let statement: Int?  // What is left of the last statement. Nil when nobody knows.
  let repeated: Int?  // The same amount every month.
  private let given: Int  // Paid of this month's, when it's the same amount every month.

  // Card activity for the statement estimate. Positive lowers what you owe.
  fileprivate struct Row {
    let day: Date
    let amount: Int
    let payment: Bool
  }

  // One forecast for every card whose payment you don't schedule yourself.
  static func all(_ plan: Plan, early: [CardCash.Payment] = []) -> [Card: CardForecast] {
    var rows = [Card: [Row]]()
    for payment in plan.payments where !plan.feed.linkedCards.contains(payment.card) {
      rows[payment.card, default: []].append(
        Row(day: cal.startOfDay(for: payment.date), amount: payment.amount, payment: true))
    }
    let accounts = plan.feed.linked ? plan.feed.mapping : [:]
    let facts = ReviewFacts(plan)
    for record in plan.feed.records.values where !record.transaction.pending {
      let row = record.transaction
      guard case .card(let card) = accounts[row.account] else { continue }
      var paid = plan.isWaitingPayment(record, facts)
      if case .payment = record.status { paid = true }
      rows[card, default: []].append(
        Row(day: cal.startOfDay(for: row.date), amount: row.amount, payment: paid))
    }
    for row in (plan.feed.earlier ?? [:]).values where row.former != true {
      guard let card = row.card else { continue }
      rows[card, default: []].append(
        Row(day: cal.startOfDay(for: row.date), amount: row.amount, payment: row.payment))
    }
    return plan.cards.filter { !plan.manualSchedules.contains($0) }.reduce(into: [:]) {
      let card = $1
      $0[card] = CardForecast(
        plan, card, rows: rows[card] ?? [], early: early.filter { $0.card == card })
    }
  }

  private init(_ plan: Plan, _ card: Card, rows: [Row], early: [CardCash.Payment]) {
    let today = cal.startOfDay(for: plan.today)
    let posted = plan.posted(card)
    let owed = posted - early.reduce(0) { $0 + $1.amount }
    var next = plan.payment(for: card, monthsLater: 0, from: today)
    if next < today { next = plan.payment(for: card, monthsLater: 1, from: today) }
    let choice = plan.cardPayoffs?[card]
    let payments = rows.filter(\.payment).sorted { ($0.day, $0.amount) > ($1.day, $1.amount) }
    // Paid toward one month's payment, even if the card doesn't show it yet.
    func given(toward due: Date) -> Int {
      (payments.map { ($0.day, $0.amount) } + early.map { ($0.day, $0.amount) })
        .filter { $0.0 > due.plus(-20) }.reduce(0) { $0 + $1.1 }
    }

    // A payment due in the last few days can still be on its way with nothing to show for it.
    let last = plan.payment(for: card, monthsLater: -1, from: next)
    var expected = 1
    if case .fixed(let cents) = choice { expected = cents }
    let since = plan.feed.knownSince(card).map { cal.startOfDay(for: $0) }
    let late =
      choice != .full && since.map { $0 <= last.plus(-Self.statementDays) } == true
      && CardCash.days(last, today) <= 5 && given(toward: last) < expected
    var first = late ? last : next
    let closed = first.plus(-Self.statementDays)

    var statement: Int?
    if choice == nil, let since, since <= closed, closed < today {
      let bought = rows.filter { !$0.payment && $0.day > closed }.reduce(0) { $0 + $1.amount }
      statement = min(max(0, owed + bought), max(0, owed))
    }

    var repeated: Int?
    if case .fixed(let cents) = choice {
      repeated = cents
    } else if let statement, let since, payments.count > 1,
      case let (a, b) = (payments[0], payments[1]), a.amount == b.amount,
      (20...45).contains(CardCash.days(b.day, a.day)), CardCash.days(a.day, today) <= 45,
      since <= b.day.plus(-Self.statementDays)
    {
      // Twice the same amount, with more due each time, is an installment.
      let left = [a, b].allSatisfy { payment in
        let day = payment.day
        let balance = posted + rows.filter { $0.day > day }.reduce(0) { $0 + $1.amount }
        let bought = rows.filter {
          !$0.payment && $0.day > day.plus(-Self.statementDays) && $0.day <= day
        }.reduce(0) { $0 + $1.amount }
        return balance + bought >= max(2_500, payment.amount / 4)
      }
      if left, statement > a.amount || given(toward: first) >= a.amount { repeated = a.amount }
    }
    // Without a statement to go by, one payment near the due date covers the month.
    if statement == nil, repeated == nil { first = cal.startOfDay(for: plan.nextPayment(for: card)) }
    self.plan = plan
    self.card = card
    self.today = today
    self.total = saturatingAdd(owed, plan.pending(card))
    self.first = first
    self.statement = statement
    self.repeated = repeated
    self.given = repeated.map { min($0, given(toward: first)) } ?? 0
  }

  // `spent` leaves out purchases from today, to compare with this morning.
  func dues(through end: Date, without spent: Int = 0) -> [Due] {
    var left = max(0, total - spent)
    guard left > 0 else { return [] }
    var dues = [Due]()
    func add(_ month: Int, _ amount: Int, _ note: String) {
      guard amount > 0 else { return }
      let date = month == 0 ? first : plan.payment(for: card, monthsLater: month, from: first)
      if date <= end { dues.append(Due(date: max(today, date), amount: amount, note: note)) }
      left -= amount
    }
    if let repeated {
      let chosen = plan.cardPayoffs?[card] != nil
      let note = chosen ? "The amount you set" : "Estimate. Same as your last two payments"
      let rest = chosen ? "The rest of the amount you set" : "Estimate. The rest of your usual payment"
      var month = 0
      while left > 0, repeated > 0, month < 1200,
        plan.payment(for: card, monthsLater: month, from: first) <= end
      {
        let part = month == 0 && given > 0
        add(month, min(part ? repeated - given : repeated, left), part ? rest : note)
        month += 1
      }
    } else if let statement {
      add(0, min(statement, left), "Estimate of your last statement")
      add(1, left, "Estimate. Bought since your last statement")
    } else {
      add(0, left, Self.fullNote)
    }
    return dues
  }
}

extension Plan {
  // What each card will likely take from checking next. The review passes the days it's about
  // to save, so it shows the amounts the forecast uses once it's confirmed.
  func likelyDues(on days: [Card: Int] = [:]) -> [Card: CardForecast.Due] {
    var draft = self
    draft.paymentDay.merge(days) { $1 }
    let early = AutomaticBudget.cardCash(for: draft).early
    return CardForecast.all(draft, early: early).compactMapValues {
      $0.dues(through: today.plus(70)).first
    }
  }

  // The payment day in another month. The 29th to 31st move to the last day of a shorter one.
  func payment(for card: Card, monthsLater: Int, from date: Date) -> Date {
    let month = cal.dateInterval(of: .month, for: date)!.start
    let target = cal.dateInterval(of: .month, for: cal.date(byAdding: .month, value: monthsLater, to: month)!)!
    let day = min(31, max(1, paymentDay[card, default: 21]))
    return min(target.start.plus(day - 1), target.end.plus(-1))
  }
}
