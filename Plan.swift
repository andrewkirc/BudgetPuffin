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
enum Frequency: String, CaseIterable {
  case once = "Once"
  case weekly = "Weekly"
  case biweekly = "Every two weeks"
  case monthly = "Monthly"
  case five = "Every five weeks"
}
struct Rule: Identifiable {
  var id = UUID()
  var name: String
  var amount: Int
  var start: Date
  var frequency: Frequency = .once, until: Date = horizon, active = true
  func dates(through end: Date) -> [Date] {
    guard active else { return [] }
    var d = start
    var n = 0
    var result = [Date]()
    while d <= min(end, until) {
      result.append(d)
      n += 1
      switch frequency {
      case .once: return result
      case .monthly: d = cal.date(byAdding: .month, value: n, to: start)!
      case .weekly: d = d.plus(7)
      case .biweekly: d = d.plus(14)
      case .five: d = d.plus(35)
      }
    }
    return result
  }
}
struct Booking: Identifiable {
  let id: UUID, date: Date, name: String, amount: Int
  var key: String { id.uuidString + "-" + String(Int(date.timeIntervalSince1970)) }
}
// A rule belongs to a particular card, even when several share an issuer.
enum Card: String, CaseIterable, Identifiable {
  case marriott = "Marriott AMEX Business"
  case chase = "Chase"
  case amex = "Other Amex"
  case apple = "Apple Card"
  case capitalOne = "Capital One"
  var id: Self { self }
  var opening: Int { BudgetSeed.cardBalances[self, default: 0] }
}
struct Charge: Identifiable {
  var id = UUID()
  var name: String
  var amount: Int
  var card: Card
  // Snapshot the rule once. Posting updates the amount, never the allocation.
  var cardShare: Split?
  var overrideShare: Split?
  var pending = false
  var match: String?
  var items = [ReceiptItem]()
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
}
struct Plan {
  var cap = BudgetSeed.cap, end = horizon, weekendPercent = 75, checking = BudgetSeed.checking,
    buffer = 0
  var transfer = true, early = true, received = false, phase = 0
  var charges = [Charge]()
  var members = Member.sample
  var includeOpening = true
  var cardSplits: [Card: Split] = [.marriott: Split(people: [0, 1])]
  func newCharge(
    on card: Card = .chase, id: UUID = UUID(), name: String = "",
    amount: Int = 0, pending: Bool = false, match: String? = nil
  ) -> Charge {
    Charge(
      id: id, name: name, amount: amount, card: card, cardShare: cardSplits[card],
      pending: pending, match: match)
  }
  var rules = BudgetSeed.rules
  var days: [Date] {
    (1...max(1, cal.dateComponents([.day], from: snapshot, to: end).day!)).map { snapshot.plus($0) }
  }
  var weekdays: Int { days.filter { !$0.weekend }.count }
  var weekends: Int { days.count - weekdays }
  var bookings: [Booking] {
    let taken = Set(charges.compactMap { $0.match })
    return rules.flatMap { r in
      r.dates(through: end).map { Booking(id: r.id, date: $0, name: r.name, amount: r.amount) }
    }
    .filter { !taken.contains($0.key) }.sorted { $0.date < $1.date }
  }
  var planned: Int { bookings.reduce(0) { $0 + $1.amount } }
  var spent: Int {
    Card.allCases.reduce(0) { $0 + $1.opening } + charges.reduce(0) { $0 + $1.mine }
  }
  var remaining: Int { cap - planned - spent }
  var split: Int { charges.reduce(0) { $0 + $1.owed } }
  var due: Int { !includeOpening || received ? 0 : BudgetSeed.december }
  var tab: Int { due + january + future + split }
  var weekendPool: Int {
    weekdays == 0 ? max(0, remaining) : weekends == 0 ? 0 : share(max(0, remaining), weekendPercent)
  }
  var weekday: Int {
    weekdays == 0 ? 0 : Int((Double(max(0, remaining) - weekendPool) / Double(weekdays)).rounded())
  }
  var weekend: Int {
    weekends == 0 ? 0 : Int((Double(weekendPool) * 2 / Double(weekends)).rounded())
  }
  var average: Int { Int((Double(max(0, remaining)) / Double(days.count)).rounded()) }
  func posted(_ card: Card) -> Int {
    card.opening + charges.filter { $0.card == card && !$0.pending }.reduce(0) { $0 + $1.amount }
  }
  func pending(_ card: Card) -> Int {
    charges.filter { $0.card == card && $0.pending }.reduce(0) { $0 + $1.amount }
  }
  var meal = UUID(), grocery = UUID()
  mutating func sync() -> String {
    switch phase {
    case 0:
      let dinner = newCharge(on: .marriott, id: meal, name: "Dinner", amount: 8000, pending: true)
      charges.insert(dinner, at: 0)
      phase = 1
      return
        "Marriott AMEX Business · Dinner pending. You \(dinner.mine.usd), others \(dinner.owed.usd)."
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
        on: .chase, id: grocery, name: "Groceries", amount: 18650, match: b?.key)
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
    var rows = [Flow]()
    func add(_ date: Date, _ name: String, _ amount: Int) {
      if date <= end && amount != 0 {
        rows.append(Flow(id: rows.count, date: date, name: name, amount: amount))
      }
    }
    add(snapshot, "Opening checking", checking)
    if transfer { add(snapshot, "From savings", BudgetSeed.savingsTransfer) }
    if includeOpening {
      add(
        received ? snapshot : day(12, 21), received ? "Household · received" : "Household · due",
        BudgetSeed.december)
    }
    add(day(12, 25), "Chase payment", -BudgetSeed.chasePayment)
    add(day(12, 21), "Amex payments (grouped)", -BudgetSeed.amexPayment)
    add(day(12, 23), "U.S. Bank payment", -BudgetSeed.bankPayment)
    add(day(12, 31), "Apple Card payment", -BudgetSeed.applePayment)
    add(day(12, 26), "Electricity", -BudgetSeed.electricity)
    var pay = day(12, 26)
    while pay <= end {
      add(pay, "Paycheck", BudgetSeed.paycheck)
      add(pay, "Investments", -BudgetSeed.investment)
      pay = pay.plus(14)
    }
    add(day(1, 21), "Household · next settlement", january + split)
    add(day(1, 21), "Shared card spending", -split)
    if early {
      add(day(2, 21), "Household · future balance", future)
    } else {
      for m in 3...5 { add(day(m, 21), "Household · monthly settlement", future / 3) }
    }
    if buffer > 0 { add(snapshot, "Extra transfer from savings", buffer) }
    let count = (1...6).filter { day($0, 21) <= end }.count
    let payments = max(cap, spent + planned)
    for m in 1...6 {
      add(day(m, 1), "Mortgage", -BudgetSeed.mortgage)
      add(day(m, 3), "Reimbursements", BudgetSeed.reimbursements)
      if m != 4 { add(day(m, 5), "HOA", -BudgetSeed.association) }
      add(day(m, 7), "Auto loan 1", -BudgetSeed.auto1)
      add(day(m, 9), "Gas and water", -BudgetSeed.utilities)
      add(day(m, 10), "Student loan", -BudgetSeed.student)
      add(day(m, 13), "Auto loan 2", -BudgetSeed.auto2)
      if m <= count {
        add(day(m, 21), "Card payment", -(payments / count) - (m == count ? payments % count : 0))
      }
      add(day(m, 26), "Electricity", -BudgetSeed.electricity)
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
