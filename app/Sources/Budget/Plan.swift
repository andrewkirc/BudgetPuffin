// SPDX-License-Identifier: MPL-2.0
import Foundation

// Shared, deterministic model. All money is integer cents.
let cal = Calendar(identifier: .gregorian)
func day(_ m: Int, _ d: Int) -> Date {
  cal.date(from: DateComponents(year: m == 12 ? 2026 : 2027, month: m, day: d))!
}
let snapshot = day(12, 18)
let horizon = day(6, 30)
extension Date {
  func plus(_ days: Int) -> Date { cal.date(byAdding: .day, value: days, to: self)! }
  var brief: String { formatted(.dateTime.month(.abbreviated).day()) }
  // The same, for lines that wrap. The month never leaves its day.
  var unbroken: String { brief.replacingOccurrences(of: " ", with: "\u{A0}") }
  var weekend: Bool { [1, 7].contains(cal.component(.weekday, from: self)) }
}
extension Int {
  var usd: String {
    (Double(self) / 100).formatted(.currency(code: "USD").locale(Locale(identifier: "en_US")))
  }
}
func share(_ amount: Int, _ percent: Int) -> Int {
  Int((Double(amount) * Double(percent) / 100).rounded())
}
// Raw values are saved in budgets. Add cases, but never change one.
enum Frequency: String, CaseIterable, Codable {
  case once = "Once"
  case weekly = "Weekly"
  case biweekly = "Every two weeks"
  case twice = "Twice a month"
  case four = "Every four weeks"
  case five = "Every five weeks"
  case monthly = "Monthly"
  case quarterly = "Every three months"
  case semiannual = "Every six months"
  case yearly = "Yearly"
}
struct Rule: Identifiable, Codable, Equatable {
  var id = UUID()
  var name: String
  var amount: Int
  var start: Date
  var frequency: Frequency = .once, until: Date = horizon, active = true
  // Days of the month this lands on, when the start date alone can't say. 31 is the
  // last day. Two days for twice a month. Nil follows the start date.
  var monthDays: [Int]?
  // True when `until` was chosen, false when the series never ends. Older saves have
  // no value and filled in a date five years ahead.
  var ends: Bool?
  // Where the bank's payments come from, so a new name here still matches them.
  var merchant: String?
}
struct Booking: Identifiable {
  let id: UUID, date: Date, name: String, amount: Int
  // The date a schedule first gave this payment. It differs from `date` once it's moved.
  var original: Date?
  var merchant: String?
  var due: Date { original ?? date }
  var key: String { id.uuidString + "-" + String(Int(due.timeIntervalSince1970)) }
}
struct Charge: Identifiable, Codable, Equatable {
  var id = UUID()
  var name: String
  var amount: Int
  var card: Card
  // Snapshot the rule once. Posting updates the amount, never the allocation.
  var cardShare: Split?
  var overrideShare: Split?
  var pending = false
  var purchaseDate = snapshot
  var dueDate = day(1, 21)
  var reversalOf: UUID?
  var source: String?
  var refundShares: Amounts?
  var match: String?
  var items = [ReceiptItem]()
  // Set by "Split an expense". The event is a label. The purchase is stored here once.
  var event: UUID?
  var note: String?
  var foreign: ForeignAmount?
  // The bank's own copy of a purchase paid from checking. Nil until one is found.
  // Empty means the person said that no listed entry is this purchase.
  var bankEntry: String?
  // The day a purchase left a manual checking balance, when that's later than the day it
  // was made. Set when a bank is disconnected before it reported the purchase.
  var leftChecking: Date?
  var leaves: Date { max(purchaseDate, leftChecking ?? purchaseDate) }
  var autoSplit: Bool { items.isEmpty && cardShare != nil && overrideShare == nil }
  var mine: Int { allocations[Member.owner] ?? 0 }
  var owed: Int { amount - mine }
}
struct Flow: Identifiable {
  var id: Int
  var date: Date
  var name: String
  var amount: Int
  var balance: Int = 0
  var schedule: UUID?
  var cleared = false
  var isAllowance = false
  // With `schedule`, identifies one payment even after its date moves.
  var due: Date?
  var origin = FlowOrigin.other
  var note: String?  // How an estimate was made.
}
// Where a row comes from, so the ledger can explain it and open the right place.
enum FlowOrigin: Equatable {
  case other, opening, savings, transfer, cards
  case bank(String)
  // An entry checking shows that isn't final, by its bank ID.
  case pending(String)
  // Dates here are the ones on the schedule. A late bill is counted today.
  case schedule(UUID, Date)
  case overdue(UUID, Date)
  case planned(UUID, String)
  case purchase(UUID)
  case card(Card)
  // A payment the card already has and checking doesn't show yet.
  case paying(Card, UUID?)
  case share(Int)
  case payback(UUID)
  // Spending inside the budget period, and the estimate that continues after it.
  case allowance, later
}
struct ClearedCash: Codable, Identifiable, Equatable {
  var id: String
  var date: Date
  var name: String
  var amount: Int
}

struct CardPayment: Identifiable, Codable, Equatable {
  var id = UUID()
  var card: Card
  var amount: Int
  var date: Date
  var fromChecking = false
  var source: String?
  // True once you say it came from an account that isn't in this budget.
  var elsewhere: Bool?
}

struct Plan: Codable, Equatable {
  var isDemo = true
  var today = snapshot, periodStart = snapshot, checkingDate = snapshot
  var monthly = false, excludeToday = false
  var feed = BankFeed()
  var cardAccounts = BudgetSeed.cards
  var cardBalances: [Card: Int] = [:]
  var manualOpening: [Card: Int] = [:]
  var payments = [CardPayment]()
  var paymentDay: [Card: Int] = [:]
  var manualSchedules = Set<Card>()
  // Your own choice for each card's next payment. Without one the app estimates it.
  var cardPayoffs: [Card: CardPayoff]?
  var useAvailable = false
  var cashHistory = [ClearedCash]()
  var limit: Date { isDemo ? horizon : cal.date(byAdding: .year, value: 5, to: today)! }
  var forecastEnd: Date { isDemo ? end : max(end, today.plus(31)) }
  var year: Int { cal.component(.year, from: today) }
  var periodCharges: [Charge] {
    isDemo
      ? charges : charges.filter { $0.purchaseDate >= periodStart && $0.purchaseDate < end.plus(1) }
  }
  var cap = BudgetSeed.cap, end = horizon, weekendPercent = 75, checking = BudgetSeed.checking,
    minimumChecking = 0, buffer = 0
  var transfer = true, early = true, received = false, phase = 0
  var charges = [Charge]()
  var allowanceStart = snapshot.plus(1)
  var sharedMembers: Set<Int> = [1]
  var householdSync = false
  var settlements = [Settlement]()
  var sharedExpenses: [SharedExpense]?
  var carryDecember = false
  var schedules = CashSchedule.samples
  var cleared = Set<String>()
  // Payments an edit just gave new keys, old to new. Savings catches up and clears it.
  var renamedPayments: [String: String]?
  var skipped = Set<String>()
  var members = Member.sample
  var includeOpening = true
  // Set once a checking balance is typed in, so $0 counts as an answer.
  var balanceEntered: Bool?
  var cardSplits: [Card: Split] = [.sampleShared: Split(people: [0, 1])]
  // How far the ledger looks ahead. Separate from the budget period, so a longer
  // view never changes the daily allowance. Older saves have no value.
  var ledgerMonths: Int?
  // Everyday spending per month after this period. Nil follows the current plan.
  var laterSpending: Int?
  func newCharge(
    on card: Card = .primary, id: UUID = UUID(), name: String = "",
    amount: Int = 0, pending: Bool = false, match: String? = nil
  ) -> Charge {
    Charge(
      id: id, name: name, amount: amount, card: card, cardShare: cardSplits[card],
      pending: pending, purchaseDate: today,
      dueDate: isDemo ? day(1, 21) : nextPayment(for: card), match: match)
  }
  var rules = BudgetSeed.rules
  var automaticBudget: AutomaticBudget? {
    isDemo ? nil : AutomaticBudget(plan: self)
  }
  var days: [Date] {
    let start: Date
    let last: Date
    if isDemo {
      start = allowanceStart
      last = end
    } else {
      let current = cal.startOfDay(for: today)
      let floorStart = cal.startOfDay(for: periodStart)
      let requested = cal.startOfDay(for: allowanceStart)
      start = max(
        floorStart, max(current, max(requested, excludeToday ? current.plus(1) : current)))
      last = cal.startOfDay(for: end)
    }
    guard start <= last else { return [] }
    return (0...cal.dateComponents([.day], from: start, to: last).day!).map {
      start.plus($0)
    }
  }
  var weekdays: Int { days.filter { !$0.weekend }.count }
  var weekends: Int { days.count - weekdays }
  var bookings: [Booking] {
    let taken = Set(charges.compactMap { $0.match })
    return rules.flatMap { r in
      r.dates(from: periodStart, through: end).map {
        Booking(id: r.id, date: $0, name: r.name, amount: r.amount, merchant: r.merchant)
      }
    }
    .filter { $0.date >= periodStart && !taken.contains($0.key) }.sorted { $0.date < $1.date }
  }
  var planned: Int { bookings.reduce(0) { $0 + $1.amount } }
  var spent: Int {
    let opening = isDemo ? cards.reduce(0) { $0 + $1.opening } : 0
    return opening + periodCharges.reduce(0) { $0 + $1.mine }
      + periodExpenses.reduce(0) { $0 + $1.mine }
  }
  var remaining: Int {
    if let budget = automaticBudget { return budget.remaining }
    return cap - planned - spent
  }
  var split: Int { charges.reduce(0) { $0 + $1.owed } }
  var due: Int { !includeOpening || received ? 0 : BudgetSeed.december }
  var tab: Int { members.dropFirst().reduce(0) { $0 + balance(for: $1.id) } }
  var weekendPool: Int {
    weekdays == 0 ? max(0, remaining) : weekends == 0 ? 0 : share(max(0, remaining), weekendPercent)
  }
  var weekday: Int {
    if let budget = automaticBudget { return budget.weekday }
    return weekdays == 0
      ? 0 : Int((Double(max(0, remaining) - weekendPool) / Double(weekdays)).rounded())
  }
  var weekend: Int {
    if let budget = automaticBudget { return budget.weekend }
    return weekends == 0 ? 0 : Int((Double(weekendPool) * 2 / Double(weekends)).rounded())
  }
  var average: Int {
    if let budget = automaticBudget { return budget.average }
    return days.isEmpty ? 0 : Int((Double(max(0, remaining)) / Double(days.count)).rounded())
  }
  func posted(_ card: Card) -> Int {
    if let reported = cardBalances[card] { return reported }
    let opening = isDemo ? card.opening : manualOpening[card, default: 0]
    let activity = charges.filter { $0.card == card && !$0.pending }.reduce(0) { $0 + $1.amount }
    let paid = payments.filter { $0.card == card }.reduce(0) { $0 + $1.amount }
    return opening + activity - paid
  }
  func pending(_ card: Card) -> Int {
    charges.filter { $0.card == card && $0.pending }.reduce(0) { $0 + $1.amount }
  }
  var meal = UUID(), grocery = UUID()
  mutating func sync() -> String {
    switch phase {
    case 0:
      let dinner = newCharge(
        on: .sampleShared, id: meal, name: "Dinner", amount: 8000, pending: true)
      charges.insert(dinner, at: 0)
      phase = 1
      return
        "\(cardName(dinner.card)) · Dinner pending. You \(dinner.mine.usd), others \(dinner.owed.usd)."
    case 1:
      phase = 2
      guard let i = charges.firstIndex(where: { $0.id == meal }) else {
        return "Dinner hold missing."
      }
      charges[i].post(9600)
      return
        "Dinner posted at $96 with tip. You \(charges[i].mine.usd), others \(charges[i].owed.usd)."
    case 2:
      let b = bookings.first { $0.name == "Groceries" && $0.date == day(12, 20) }
      let purchase = newCharge(
        on: .primary, id: grocery, name: "Groceries", amount: 18650, match: b?.key)
      charges.insert(purchase, at: 0)
      phase = 3
      return b == nil
        ? "Groceries posted without a matching reserve."
        : "Groceries posted for $186.50. The Dec 20 reserve was released."
    default: return "No new activity. Replaying the feed leaves totals unchanged."
    }
  }
  // Keep card purchases separate from payments. A new shared amount has a
  // matching card outflow and a receipt, so it never creates free cash.
  var flows: [Flow] {
    if !isDemo { return liveFlows }
    var rows = [Flow]()
    func add(
      _ date: Date, _ name: String, _ amount: Int, schedule: UUID? = nil, done: Bool = false,
      due: Date? = nil, _ origin: FlowOrigin = .other
    ) {
      if date <= end && (amount != 0 || rows.isEmpty) {
        rows.append(
          Flow(
            id: rows.count, date: date, name: name, amount: amount, schedule: schedule,
            cleared: done, due: due, origin: origin))
      }
    }
    add(snapshot, "Opening checking", checking, done: true, .opening)
    if transfer { add(snapshot, "From savings", BudgetSeed.savingsTransfer, .savings) }
    if buffer > 0 { add(snapshot, "Extra transfer from savings", buffer, .transfer) }
    if received && includeOpening {
      add(snapshot, memberName(1) + " · December paid", BudgetSeed.december, done: true, .share(1))
    }
    for payment in settlements where payment.toChecking {
      add(
        snapshot, memberName(payment.member) + (payment.amount < 0 ? " · you paid" : " · paid you"),
        payment.amount, done: true, .payback(payment.id))
    }
    for bill in receivables {
      add(max(snapshot, bill.date), bill.name, bill.amount, .share(bill.member))
    }
    for schedule in schedules {
      for item in schedule.occurrences(through: end) where !skipped.contains(item.key) {
        add(
          item.date, item.name, item.amount, schedule: schedule.id,
          done: cleared.contains(item.key), due: item.original,
          .schedule(schedule.id, item.original))
      }
    }
    for purchase in offCard where purchase.card == .checking && purchase.purchaseDate <= end {
      add(
        max(snapshot, purchase.purchaseDate), purchase.name, -purchase.amount, done: true,
        .purchase(purchase.id))
    }
    // The issuer still collects other members’ shares on the statement date,
    // even when their reimbursement is due later.
    add(day(1, 21), "Shared card spending", -(split - offCard.reduce(0) { $0 + $1.owed }), .cards)
    let count = (1...6).filter { day($0, 21) <= end }.count
    // Your share of a bill someone else paid goes to them, not to a card.
    let payments = max(
      0,
      max(cap, spent + planned) - offCard.reduce(0) { $0 + $1.mine }
        - periodExpenses.reduce(0) { $0 + $1.mine })
    for m in 0..<count {
      add(
        day(m + 1, 21), "Card payment",
        -(payments / count) - (m + 1 == count ? payments % count : 0), .cards)
    }
    rows.sort { $0.date == $1.date ? $0.id < $1.id : $0.date < $1.date }
    var cash = 0
    for i in rows.indices {
      cash += rows[i].amount
      rows[i].balance = cash
    }
    return rows
  }
  var daily: [Flow] {
    let all = flows
    return all.enumerated().compactMap { i, r in
      i + 1 == all.count || all[i + 1].date != r.date ? r : nil
    }
  }
}

struct CashSchedule: Identifiable, Codable, Equatable {
  var rule: Rule
  var exceptions: Set<Date> = []
  // Bank-detected income can share a name, amount and payday across checking accounts.
  var incomeAccount: String? = nil
  // One-time changes, by the original date of the payment they change.
  var overrides: [String: OccurrenceEdit]? = nil
  // Weekend dates move back to Friday.
  var beforeWeekend: Bool? = nil
  // The earlier part of this series, kept as it was when a later edit took over. That part
  // can be gone by now.
  var continues: UUID? = nil
  // The savings account this payment goes into. Bank setup only knows the bank's
  // ID, which becomes an account once that bank account is on the Savings page.
  var saveTo: UUID? = nil
  var saveToBank: String? = nil
  // The linked loan this bill pays, when the bank showed the money landing there.
  var paysLoan: String? = nil
  // A payment kept by itself after its series changed or went. Lists leave it out.
  var alone: Bool? = nil
  var id: UUID { rule.id }
  static func key(scheduleID: UUID, date: Date) -> String {
    scheduleID.uuidString + String(Int(date.timeIntervalSince1970))
  }
  func key(_ date: Date) -> String { Self.key(scheduleID: id, date: date) }

  static var samples: [CashSchedule] {
    func item(
      _ name: String, _ cents: Int, _ start: Date, _ frequency: Frequency = .once,
      skip: Set<Date> = []
    ) -> CashSchedule {
      CashSchedule(
        rule: Rule(name: name, amount: cents, start: start, frequency: frequency), exceptions: skip)
    }
    return [
      item("Chase payment", -BudgetSeed.chasePayment, day(12, 25)),
      item("Amex payments", -BudgetSeed.amexPayment, day(12, 21)),
      item("U.S. Bank payment", -BudgetSeed.bankPayment, day(12, 23)),
      item("Apple Card payment", -BudgetSeed.applePayment, day(12, 31)),
      item("Electricity", -BudgetSeed.electricity, day(12, 26), .monthly),
      item("Paycheck", BudgetSeed.paycheck, day(12, 26), .biweekly),
      item("Investments", -BudgetSeed.investment, day(12, 26), .biweekly),
      item("Mortgage", -BudgetSeed.mortgage, day(1, 1), .monthly),
      item("Reimbursements", BudgetSeed.reimbursements, day(1, 3), .monthly),
      item("HOA", -BudgetSeed.association, day(1, 5), .monthly, skip: [day(4, 5)]),
      item("Auto loan 1", -BudgetSeed.auto1, day(1, 7), .monthly),
      item("Gas and water", -BudgetSeed.utilities, day(1, 9), .monthly),
      item("Student loan", -BudgetSeed.student, day(1, 10), .monthly),
      item("Auto loan 2", -BudgetSeed.auto2, day(1, 13), .monthly),
    ]
  }
}

struct Settlement: Identifiable, Codable, Equatable {
  var id = UUID()
  var date = snapshot
  var toChecking = true
  var member: Int
  var amount: Int  // Positive when they paid you, negative when you paid them.
  // Older payments have none of these and count toward Home, oldest share first.
  var method: Method?
  var note: String?
  // How much of this covered purchases labeled with an event, and how much covered
  // entries kept only inside that event. The rest is Home.
  var events: [UUID: Int]?
  var entries: [UUID: Int]?
  // The bank's own copy of this payment, once one is found.
  var bankEntry: String?
  // The day it left checking, when that is later than the day it was paid.
  var leftChecking: Date?
  var leaves: Date { max(date, leftChecking ?? date) }
  // A group payment records that amounts cancelled out. No money moved.
  enum Method: String, Codable { case checking, cash, bank, group }
  var reachesBank: Bool { method != .cash && method != .group }

  // The part that pays for purchases in the plan.
  var planned: Int { amount - (entries ?? [:]).values.reduce(0, +) }
  var home: Int { planned - (events ?? [:]).values.reduce(0, +) }
  var places: Set<UUID> { Set((events ?? [:]).keys).union((entries ?? [:]).keys) }
  func covered(in event: UUID) -> Int { (events?[event] ?? 0) + (entries?[event] ?? 0) }
  // An amount of zero can still clear one place against another.
  var isEmpty: Bool { amount == 0 && (events ?? [:]).isEmpty && (entries ?? [:]).isEmpty }

  // The bank's final amount. What it covered changes along with it: a payment for one event
  // stays there, and any other covers Home with the difference, as long as Home has enough.
  mutating func post(_ final: Int) {
    guard final != amount else { return }
    let only = home == 0 && places.count == 1 ? places.first : nil
    let kept = (events ?? [:]).isEmpty ? \Settlement.entries : \.events
    let sign = amount.signum()
    var less = final.signum() == sign ? max(0, abs(amount) - abs(final) - max(0, home * sign)) : .max
    for path in [\Settlement.events, \.entries] {
      guard var part = self[keyPath: path] else { continue }
      for (event, cents) in part.sorted(by: { $0.key.uuidString < $1.key.uuidString })
      where less > 0 && (cents.signum() == sign || less == .max) {
        let gone = min(less, abs(cents))
        if less != .max { less -= gone }
        part[event] = gone == abs(cents) ? nil : cents - gone * sign
      }
      self[keyPath: path] = part.isEmpty ? nil : part
    }
    amount = final
    if let only, home != 0 {
      self[keyPath: kept] = (self[keyPath: kept] ?? [:]).merging([only: home], uniquingKeysWith: +)
    }
  }

  func valid(_ ids: Set<Int>) -> Bool {
    member != Member.owner && ids.contains(member) && Limits.money.contains(amount) && !isEmpty
      && Limits.holds(date) && Limits.holds(leftChecking) && Limits.holds(note)
      && [events ?? [:], entries ?? [:]].allSatisfy {
        $0.count <= 10_000 && $0.values.allSatisfy(Limits.money.contains)
      }
  }
}

struct Receivable: Identifiable {
  var id = UUID()
  var date: Date
  var name: String
  var member: Int
  var amount: Int
  var event: UUID?
  var item: UUID?  // The purchase or bill this is a share of.
}

extension Plan {
  static var demo: Plan {
    var plan = Plan()
    plan.allowanceStart = snapshot
    return plan
  }

  // What is still open with each person, on the day it's due. Positive amounts are
  // coming to you. Negative amounts are yours to pay.
  var receivables: [Receivable] {
    var bills = [Receivable]()
    if includeOpening {
      let name = memberName(1)
      bills.append(
        Receivable(
          date: carryDecember ? day(1, 21) : day(12, 21),
          name: name + (carryDecember ? " · December, carried over" : " · December"), member: 1,
          amount: due))
      bills.append(
        Receivable(date: day(1, 21), name: name + " · January", member: 1, amount: january))
      if early {
        bills.append(
          Receivable(date: day(2, 21), name: name + " · early payment", member: 1, amount: future)
        )
      } else {
        for m in 3...5 {
          bills.append(
            Receivable(
              date: day(m, 21), name: name + " · monthly share", member: 1,
              amount: future / 3 + (m == 5 ? future % 3 : 0)))
        }
      }
    }
    // A reversed purchase and its exact credit cancel on the tab even if their
    // dates differ. A paid share then becomes a credit below.
    let reversed = Set(charges.compactMap(\.reversalOf))
    for charge in charges where charge.reversalOf == nil && !reversed.contains(charge.id) {
      for (member, amount) in charge.allocations.sorted(by: { $0.key < $1.key })
      where member != Member.owner {
        bills.append(
          Receivable(
            date: charge.dueDate, name: memberName(member) + " · " + charge.name, member: member,
            amount: amount, event: charge.event, item: charge.id))
      }
    }
    for expense in expenses {
      bills.append(
        Receivable(
          date: expense.due ?? expense.date, name: memberName(expense.payer) + " · " + expense.name,
          member: expense.payer, amount: -expense.mine, event: expense.event, item: expense.id))
    }
    bills.sort { $0.date < $1.date }
    for member in members.dropFirst() {
      // Pay down the oldest shares in one direction. Return what's left over.
      func pay(_ amount: Int, event: UUID? = nil) -> Int {
        var left = amount
        for i in bills.indices
        where left != 0 && bills[i].member == member.id && bills[i].amount.signum() == left.signum()
          && (event == nil || bills[i].event == event)
        {
          let used = min(abs(left), abs(bills[i].amount)) * left.signum()
          bills[i].amount -= used
          left -= used
        }
        return left
      }
      let payments = settlements.filter { $0.member == member.id }
      // A payment for one event covers that event's shares first.
      let byEvent = payments.reduce(into: [UUID: Int]()) {
        $0.merge($1.events ?? [:], uniquingKeysWith: +)
      }
      var rest = payments.reduce(0) { $0 + $1.home }
      for (event, amount) in byEvent.sorted(by: { $0.key.uuidString < $1.key.uuidString }) {
        rest += pay(amount, event: event)
      }
      // Keep any credit if the original charge is later reversed or the sample
      // opening tab is switched off.
      rest = pay(rest)
      // One balance per person: what you owe cancels what they owe, oldest first.
      let open = bills.filter { $0.member == member.id }.map(\.amount)
      let offset = min(
        open.filter { $0 > 0 }.reduce(0, +), -open.filter { $0 < 0 }.reduce(0, +))
      _ = pay(offset)
      _ = pay(-offset)
      if rest != 0 {
        bills.append(
          Receivable(
            date: isDemo ? day(1, 21) : today,
            name: member.name + (rest > 0 ? " · credit" : " · overpaid"), member: member.id,
            amount: -rest))
      }
    }
    return bills.filter { $0.amount != 0 }.sorted { $0.date < $1.date }
  }

  // Only purchases that really repeat: the same place, about the same amount, a month or a
  // year apart, with nothing else bought there in between. At most three, or nothing.
  var suggestions: [Rule] {
    let reversed = Set(charges.compactMap(\.reversalOf))
    let known = Set((rules.map(\.name) + schedules.map(\.rule.name)).map { $0.lowercased() })
    let bought = charges.filter {
      !$0.pending && $0.amount > 0 && $0.reversalOf == nil && !reversed.contains($0.id)
    }
    let grouped = Dictionary(grouping: bought) { $0.name.lowercased() }
    let found = grouped.keys.sorted().compactMap { name -> Rule? in
      let history = grouped[name]!.sorted { $0.purchaseDate > $1.purchaseDate }
      guard history.count > 1, !known.contains(name) else { return nil }
      let last = history[0]
      let prior = history[1]
      guard last.match == nil, last.mine > 0,
        abs(last.amount - prior.amount) <= max(50, last.amount / 33)
      else { return nil }
      let gap = cal.dateComponents([.day], from: prior.purchaseDate, to: last.purchaseDate).day!
      let interval: Frequency
      let step: Calendar.Component
      switch gap {
      case 26...35: (interval, step) = (.monthly, .month)
      case 355...376: (interval, step) = (.yearly, .year)
      default: return nil
      }
      // One that's well overdue has stopped.
      guard cal.dateComponents([.day], from: last.purchaseDate, to: today).day! <= gap + 10,
        var next = cal.date(byAdding: step, value: 1, to: last.purchaseDate)
      else { return nil }
      var result = Rule(
        id: last.id, name: last.name, amount: last.mine, start: next, frequency: interval,
        until: limit)
      if !isDemo, next < today {
        guard let upcoming = result.dates(through: limit).first(where: { $0 >= today }) else {
          return nil
        }
        next = upcoming
        result.start = next
      }
      return isDemo && next > end ? nil : result
    }
    return Array(found.sorted { $0.amount > $1.amount }.prefix(3))
  }
}

extension Plan {
  static func personal(on date: Date = .now) -> Plan {
    var plan = Plan()
    plan.isDemo = false
    plan.cardAccounts = [CardAccount(id: .primary, name: "Card 1")]
    plan.today = cal.startOfDay(for: date)
    plan.checkingDate = plan.today
    plan.allowanceStart = plan.today
    plan.monthly = true
    plan.setMonth()
    plan.cap = 0
    plan.weekendPercent = 50
    plan.checking = 0
    plan.minimumChecking = 0
    plan.rules = []
    plan.schedules = []
    plan.includeOpening = false
    plan.transfer = false
    plan.early = false
    plan.sharedMembers = []
    plan.cardSplits = [:]
    plan.members = [Member(id: 0, name: "You")]
    return plan
  }

  mutating func setMonth() {
    let month = cal.dateInterval(of: .month, for: today)!
    periodStart = month.start
    end = month.end.plus(-1)
  }

  mutating func advance(to date: Date) {
    guard !isDemo else { return }
    let local = cal.startOfDay(for: date)
    guard local != today else { return }
    let customStart = allowanceStart > today.plus(1)
    today = local
    if monthly { setMonth() }
    if !customStart || allowanceStart < today {
      allowanceStart = max(periodStart, today.plus(excludeToday ? 1 : 0))
    }
  }

  // Clamp a 29th–31st due day to the actual last day of each month.
  func nextPayment(for card: Card) -> Date {
    var month = cal.dateInterval(of: .month, for: today)!
    let day = min(31, max(1, paymentDay[card, default: 21]))
    func due() -> Date { min(month.start.plus(day - 1), month.end.plus(-1)) }
    func skip() { month = cal.dateInterval(of: .month, for: month.end)! }
    if due() < today { skip() }
    if isPaid(card, due: due()) { skip() }
    return due()
  }

  // This month's payment has already reached the card, so nothing more is due yet.
  private func isPaid(_ card: Card, due: Date) -> Bool {
    let first = due.plus(-15)
    let end = today.plus(1)
    guard !isDemo, first < end else { return false }
    var last: (date: Date, amount: Int)?
    func add(_ date: Date, _ amount: Int) {
      guard date >= first, date < end else { return }
      if let last, (last.date, last.amount) >= (date, amount) { return }
      last = (date, amount)
    }
    for payment in payments where payment.card == card { add(payment.date, payment.amount) }
    // One still waiting for an answer probably is the payment. Once answered, it's in `payments`
    // or it was something else.
    for record in feed.records.values
    where record.status == .review && record.transaction.amount > 0 && !record.transaction.pending
      && record.transaction.date >= first && record.destination == .card(card)
      && isCardAccountPayment(record.transaction)
    {
      add(record.transaction.date, record.transaction.amount)
    }
    guard let last else { return false }
    return coversCard(
      due: due, paid: last.date, amount: last.amount, left: max(0, posted(card) + pending(card)))
  }

  // `date` is the payment's original date, even if it was moved.
  mutating func clearCash(_ schedule: CashSchedule, date: Date) {
    let item = schedule.occurrence(on: date)
    guard !cleared.contains(item.key) && !skipped.contains(item.key) else { return }
    cleared.insert(item.key)
    if !isDemo && !cashHistory.contains(where: { $0.id == item.key }) {
      cashHistory.append(
        ClearedCash(id: item.key, date: today, name: item.name, amount: item.amount))
    }
  }

  mutating func undoCash(_ key: String) {
    guard !feed.checkingMatches.values.contains(where: { $0.key == key }) else { return }
    cleared.remove(key)
    cashHistory.removeAll { $0.id == key }
    // A payment kept on its own is something to pay again, so it goes back in the list.
    for i in schedules.indices
    where schedules[i].alone == true && key.hasPrefix(schedules[i].id.uuidString) {
      schedules[i].alone = nil
    }
  }

  // A manual opening balance precedes the day's activity. An imported posted
  // balance already includes cleared transactions, even when entered locally.
  // A balance someone types includes everything before that day.
  mutating func setChecking(_ cents: Int, on date: Date) {
    guard cents != checking || date != checkingDate else { return }
    checking = cents
    checkingDate = date
    for i in charges.indices where charges[i].leftChecking != nil { charges[i].leftChecking = nil }
    for i in settlements.indices where settlements[i].leftChecking != nil {
      settlements[i].leftChecking = nil
    }
  }

  var currentChecking: Int {
    if isDemo || feed.checkingLinked { return checking }
    var balance = checking
    for payment in payments where payment.fromChecking && payment.date >= checkingDate {
      balance -= payment.amount
    }
    for settlement in settlements where settlement.toChecking && settlement.leaves >= checkingDate {
      balance += settlement.amount
    }
    for entry in cashHistory where entry.date >= checkingDate {
      balance += entry.amount
    }
    for purchase in charges
    where purchase.card == .checking && purchase.leaves >= checkingDate
      && purchase.leaves < today.plus(1)
    {
      balance -= purchase.amount
    }
    return balance
  }

  var overdueCash: [Booking] {
    guard !isDemo else { return [] }
    return AutomaticBudget.overdueCash(for: self)
  }

  var liveFlows: [Flow] {
    AutomaticBudget.flows(for: self)
  }
}
