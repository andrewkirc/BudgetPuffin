import Foundation

// Money a household member has paid back. Payments are local records only.
struct Payment: Identifiable, Equatable {
  var id = UUID()
  var member: Int
  var amount: Int
  var date = snapshot
  var note = ""
}

// One dated part of a member's tab. Payments fill the oldest bucket first,
// and whatever is left carries forward until it is paid or moved.
struct Bucket: Identifiable {
  let member: Int
  let slot: Int  // 0 December, 1 January, 2 February, 3–5 March to May
  let due: Date
  var date: Date
  let opening: Int
  let added: Int
  var paid = 0
  var amount: Int { opening + added }
  var left: Int { amount - paid }
  var id: String { "\(member)-\(slot)" }
  var moved: Bool { date != due }
  var flowLabel: String {
    switch slot {
    case 0: paid > 0 ? "rest of December tab" : "due"
    case 1: "next settlement"
    case 2: "future balance"
    default: "monthly settlement"
    }
  }
}

extension Plan {
  func name(of member: Int) -> String { members.first { $0.id == member }?.name ?? "Member" }
  // New shared charges land on the January settlement. In production the card
  // due date and the settlement date would be independent.
  func added(for member: Int) -> Int {
    charges.reduce(0) { $0 + ($1.allocations[member] ?? 0) }
  }
  func buckets(for member: Int) -> [Bucket] {
    guard member != Member.owner, members.contains(where: { $0.id == member }) else { return [] }
    let added = added(for: member)
    var rows = [Bucket]()
    func add(_ slot: Int, _ due: Date, _ opening: Int, _ added: Int = 0) {
      rows.append(
        Bucket(
          member: member, slot: slot, due: due, date: dueDates["\(member)-\(slot)"] ?? due,
          opening: opening, added: added))
    }
    if member == 1 && includeOpening {
      add(0, day(12, 21), BudgetSeed.december)
      add(1, day(1, 21), BudgetSeed.january, added)
      if early {
        add(2, day(2, 21), BudgetSeed.future)
      } else {
        let part = BudgetSeed.future / 3
        for (i, month) in [3, 4, 5].enumerated() {
          add(3 + i, day(month, 21), i == 2 ? BudgetSeed.future - 2 * part : part)
        }
      }
    } else {
      add(1, day(1, 21), 0, added)
    }
    rows.sort { $0.date == $1.date ? $0.slot < $1.slot : $0.date < $1.date }
    var credit = payments.filter { $0.member == member }.reduce(0) { $0 + $1.amount }
    for i in rows.indices where credit > 0 && rows[i].amount > 0 {
      let part = min(credit, rows[i].amount)
      rows[i].paid = part
      credit -= part
    }
    return rows.filter { $0.amount != 0 || $0.paid != 0 }
  }
  func balance(for member: Int) -> Int { buckets(for: member).reduce(0) { $0 + $1.left } }
  var tab: Int { members.dropFirst().reduce(0) { $0 + balance(for: $1.id) } }
  // What is still expected on the first sample settlement date.
  var due: Int { buckets(for: 1).first { $0.slot == 0 }?.left ?? 0 }
  var paidBack: Int { payments.reduce(0) { $0 + $1.amount } }
  // The earliest unpaid amount across the household.
  var nextDue: Bucket? {
    members.dropFirst().flatMap { buckets(for: $0.id) }.filter { $0.left > 0 }
      .min { $0.date == $1.date ? $0.member < $1.member : $0.date < $1.date }
  }
  // Record money received. It never exceeds what the member owes.
  @discardableResult mutating func receive(_ amount: Int, from member: Int, note: String = "")
    -> Payment?
  {
    let owed = balance(for: member)
    guard amount > 0, owed > 0 else { return nil }
    let payment = Payment(member: member, amount: min(amount, owed), note: note)
    payments.append(payment)
    return payment
  }
  mutating func setDue(_ bucket: Bucket, to date: Date?) {
    dueDates[bucket.id] = date == bucket.due ? nil : date
  }
  // Carry an unpaid amount to the following month's settlement date.
  mutating func carry(_ bucket: Bucket) {
    let parts = cal.dateComponents([.year, .month], from: bucket.date)
    let first = cal.date(from: DateComponents(year: parts.year, month: parts.month, day: 21))!
    let next = cal.date(byAdding: .month, value: 1, to: first)!
    if next <= horizon { setDue(bucket, to: next) }
  }
}
