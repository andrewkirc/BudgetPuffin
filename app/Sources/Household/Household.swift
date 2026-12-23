// SPDX-License-Identifier: MPL-2.0
import Foundation

struct Member: Identifiable, Equatable, Codable {
  let id: Int
  var name: String
  var sharingID = UUID()
  static let owner = 0
  static let sample = [Member(id: 0, name: "You"), Member(id: 1, name: "Member 2")]
}

typealias Amounts = [Int: Int]

// An equal split can include any group. A custom percentage goes to the
// selected recipients collectively, with the balance going to the cardholder.
// Custom weights give each person their own part, such as 50/30/20 or exact cents.
struct Split: Equatable, Codable {
  var people: Set<Int>
  var otherPercent: Int?
  var custom: Amounts?
  static let personal = Split(people: [Member.owner])
  // Shares that add up to 100% are percentages. Anything else is an amount.
  var percents: Amounts? {
    guard let custom else { return nil }
    let sum = custom.values.reduce(0, +)
    return sum == 100 ? custom.mapValues { $0 * 100 } : sum == 10_000 ? custom : nil
  }
  var weights: Amounts {
    if let custom { return custom.filter { people.contains($0.key) } }
    var w = Dictionary(uniqueKeysWithValues: people.map { ($0, 1) })
    if let pct = otherPercent {
      let others = people.subtracting([Member.owner])
      guard !others.isEmpty else { return [Member.owner: 1] }
      for id in others { w[id] = pct }
      w[Member.owner] = (100 - pct) * others.count
    }
    return w
  }
  func title(_ members: [Member]) -> String {
    let selected = members.filter { people.contains($0.id) }
    if custom != nil {
      guard let percents else {
        return "Custom split · " + selected.map(\.name).joined(separator: ", ")
      }
      return selected.map {
        let part = percents[$0.id, default: 0]
        return "\($0.name) \(part / 100)" + (part % 100 == 0 ? "%" : String(format: ".%02d%%", part % 100))
      }.joined(separator: " · ")
    }
    if let pct = otherPercent {
      let names = selected.filter { $0.id != Member.owner }.map(\.name).joined(separator: ", ")
      return "\(100-pct)% you · \(pct)% \(names)"
    }
    if selected.count == 1 { return selected[0].name }
    if selected.count == members.count { return members.count == 2 ? "50/50" : "Everyone equally" }
    return selected.map(\.name).joined(separator: ", ")
  }
}

// Largest remainder allocation with a stable tie break. All sums are exact cents.
func apportion(_ cents: Int, weights: Amounts) -> Amounts {
  let positive = weights.filter { $0.value > 0 }
  let sum = positive.values.reduce(0, +)
  guard sum > 0 else { return [Member.owner: cents] }
  var amounts = Amounts()
  var fractions = [(Int, Int)]()
  for (id, w) in positive {
    let product = abs(cents).multipliedFullWidth(by: w)
    let result = sum.dividingFullWidth(product)
    amounts[id] = result.quotient
    fractions.append((id, result.remainder))
  }
  fractions.sort { $0.1 == $1.1 ? $0.0 > $1.0 : $0.1 > $1.1 }
  let extras = abs(cents) - amounts.values.reduce(0, +)
  for (id, _) in fractions.prefix(extras) { amounts[id, default: 0] += 1 }
  return cents < 0 ? amounts.mapValues { -$0 } : amounts
}

enum ItemSplit: Equatable, Codable {
  case original
  case group(Set<Int>)
  case proportional
}
struct ReceiptItem: Identifiable, Codable, Equatable {
  var id = UUID()
  var name: String
  var cents: Int
  var split: ItemSplit = .original
}

extension Charge {
  var defaultSplit: Split { overrideShare ?? cardShare ?? .personal }
  var allocations: Amounts {
    if let refundShares { return refundShares }
    if items.isEmpty { return apportion(amount, weights: defaultSplit.weights) }
    var result = Amounts()
    var extras = 0
    for item in items {
      let weights: Amounts
      switch item.split {
      case .proportional:
        extras += item.cents
        continue
      case .original: weights = defaultSplit.weights
      case .group(let ids): weights = Split(people: ids).weights
      }
      result.merge(apportion(item.cents, weights: weights), uniquingKeysWith: +)
    }
    let basis = result.values.contains(where: { $0 > 0 }) ? result : defaultSplit.weights
    result.merge(apportion(extras, weights: basis), uniquingKeysWith: +)
    return result
  }
  mutating func post(_ finalAmount: Int) {
    let delta = finalAmount - amount
    if delta != 0 && !items.isEmpty {
      items.append(ReceiptItem(name: "Posting adjustment", cents: delta, split: .proportional))
    }
    amount = finalAmount
    pending = false
  }
  func involves(_ member: Int) -> Bool {
    if [cardShare, overrideShare].contains(where: { $0?.people.contains(member) == true }) {
      return true
    }
    return items.contains {
      if case .group(let ids) = $0.split { return ids.contains(member) }
      return false
    }
  }
}

// The amount on a bill in another currency, kept beside the converted dollars.
struct ForeignAmount: Codable, Equatable {
  var currency: String
  var amount: Int
  var rate: Int  // USD per unit, to 4 places
  var usd: Int { Int((Double(amount) * Double(rate) / 10000).rounded()) }
  var valid: Bool {
    (1...999_999_999).contains(amount) && (1...9_999_999).contains(rate)
      && currency.count == 3 && currency.allSatisfy { $0.isASCII && $0.isUppercase }
  }
}

// A bill someone else paid. Purchases you pay for stay in `charges`, so checking,
// cash and card balances keep a single source and nothing counts twice.
struct SharedExpense: Identifiable, Codable, Equatable {
  var id = UUID()
  var date: Date
  var name: String
  var payer: Int
  var amount: Int
  var shares: Amounts  // Exact cents, fixed when saved. They add up to the amount.
  var due: Date?
  var event: UUID?
  var note: String?
  var foreign: ForeignAmount?
  var mine: Int { shares[Member.owner] ?? 0 }

  func valid(_ ids: Set<Int>) -> Bool {
    // Bound each share before adding them, because a backup can hold anything.
    guard payer != Member.owner, ids.contains(payer), (1...100_000_000_000).contains(amount),
      !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !shares.isEmpty,
      shares.allSatisfy({ ids.contains($0.key) && (0...amount).contains($0.value) }),
      shares.count <= 512
    else { return false }
    return shares.values.reduce(0, +) == amount
  }
}

extension Plan {
  var expenses: [SharedExpense] {
    get { sharedExpenses ?? [] }
    set { sharedExpenses = newValue.isEmpty ? nil : newValue }
  }
  // Your share of a bill someone else paid is spending on the day it happened.
  // Paying them back later moves cash, not spending.
  var periodExpenses: [SharedExpense] {
    isDemo
      ? expenses : expenses.filter { $0.date >= periodStart && $0.date < end.plus(1) }
  }
  func memberName(_ id: Int) -> String { members.first { $0.id == id }?.name ?? "Someone" }

  var isSolo: Bool { members.count == 1 }
  var everyone: Split { Split(people: Set(members.map(\.id))) }
  var january: Int { includeOpening ? BudgetSeed.january : 0 }
  var future: Int { includeOpening ? BudgetSeed.future : 0 }
  func openingTab(for member: Int) -> Int { member == 1 ? due + january + future : 0 }
  // What this person owes you for everything in the plan. Entries kept only in an
  // event are added by `TabBook`, along with the payments that covered them.
  func balance(for member: Int) -> Int {
    openingTab(for: member)
      + charges.reduce(0) { $0 + ($1.allocations[member] ?? 0) }
      - expenses.reduce(0) { $0 + ($1.payer == member ? $1.mine : 0) }
      - settlements.reduce(0) { $0 + ($1.member == member ? $1.planned : 0) }
  }
  // Names stay unique so a statement or a split never points at the wrong person.
  func uniqueName(_ name: String) -> String {
    let taken = Set(members.map { $0.name.lowercased() })
    let base = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard taken.contains(base.lowercased()) else { return base }
    return (2...).lazy.map { "\(base) \($0)" }.first { !taken.contains($0.lowercased()) }!
  }
  // Someone you only knew from an event joins your people the first time you
  // settle up or split a bill with them. Their identity stays the same.
  @discardableResult
  mutating func join(_ identity: UUID, name: String) -> Int {
    if let known = members.first(where: { $0.sharingID == identity }) { return known.id }
    let id = (members.map(\.id).max() ?? 0) + 1
    members.append(Member(id: id, name: uniqueName(name), sharingID: identity))
    return id
  }
  // Purchases outlive a deleted event, so they move Home with their payments.
  // The part of a payment that covered the event's own entries goes with them.
  mutating func forgetEvent(_ id: UUID) {
    for i in charges.indices where charges[i].event == id { charges[i].event = nil }
    expenses = expenses.map {
      var expense = $0
      if expense.event == id { expense.event = nil }
      return expense
    }
    for i in settlements.indices { settlements[i].events?[id] = nil }
  }
  // Give someone another month on everything that is already late.
  mutating func carry(_ member: Int) {
    let next = cal.date(byAdding: .month, value: 1, to: today)!
    for i in charges.indices
    where charges[i].dueDate < today && charges[i].allocations[member, default: 0] != 0 {
      charges[i].dueDate = next
    }
    expenses = expenses.map {
      var expense = $0
      if expense.payer == member, expense.due ?? expense.date < today { expense.due = next }
      return expense
    }
  }
  mutating func setHousehold(_ people: [Member]) {
    let ids = Set(people.map(\.id))
    guard people.first?.id == Member.owner, feed.protectedMembers.isSubset(of: ids),
      settlements.allSatisfy({ ids.contains($0.member) }),
      expenses.allSatisfy({ ids.contains($0.payer) && ids.isSuperset(of: $0.shares.keys) }),
      !charges.contains(where: { charge in
        members.contains { !ids.contains($0.id) && charge.involves($0.id) }
      })
    else { return }
    sharedMembers.formIntersection(ids)
    members = people
    if !ids.contains(1) {
      includeOpening = false
      received = false
    }
    cardSplits = cardSplits.compactMapValues { rule in
      var updated = rule
      updated.people.formIntersection(ids)
      updated.custom = updated.custom?.filter { ids.contains($0.key) }
      if updated.custom?.values.contains(where: { $0 > 0 }) == false { return nil }
      if updated.people.subtracting([Member.owner]).isEmpty { return nil }
      return updated
    }
  }
}

// A payment you record and the bank's entry for it are one payment. Remember the
// pair, so edits, disconnecting and backups never count it as spending or cash twice.
extension Plan {
  private func daysApart(_ row: BankTransaction, _ payment: Settlement) -> Int {
    cal.dateComponents(
      [.day], from: cal.startOfDay(for: payment.date), to: cal.startOfDay(for: row.date)
    ).day ?? .max
  }

  func bankEntry(for payment: Settlement) -> BankTransaction? {
    guard payment.method != .cash, let id = payment.bankEntry, let record = feed.records[id],
      record.status == .checking
    else { return nil }
    return record.transaction
  }

  // The bank dropped this hold from its list, often because it posted under a new ID.
  private func holdVanished(_ payment: Settlement) -> Bool {
    guard let row = bankEntry(for: payment) else { return false }
    return row.pending && feed.records[row.id]?.missingSince != nil
  }

  func bankMatch(for payment: Settlement) -> BankTransaction? {
    bankMatch(for: payment, in: openEntries(except: payment.id))
  }

  // The closest entry for the same amount. One that names the person comes first, and
  // one that names a bill or could be a card payment is left for that.
  private func bankMatch(for payment: Settlement, in rows: [BankTransaction]) -> BankTransaction? {
    guard payment.method != .cash, payment.amount != 0 else { return nil }
    let name = memberName(payment.member)
    func rank(_ row: BankTransaction) -> Int? {
      if sameMerchant(row.name, name) { return 0 }
      let bill = schedules.contains {
        ($0.rule.amount < 0) == (row.amount < 0) && sameMerchant($0.rule.name, row.name)
      }
      let card = payments.contains {
        $0.fromChecking && $0.amount == -row.amount
          && abs($0.date.timeIntervalSince(row.date)) <= 7 * 86400
      }
      return bill || card ? nil : 1
    }
    return rows.compactMap { row -> (row: BankTransaction, rank: Int, gap: Int)? in
      let gap = abs(daysApart(row, payment))
      guard row.amount == payment.amount, gap <= 7, let rank = rank(row) else { return nil }
      return (row, rank, gap)
    }.min { ($0.rank, $0.gap, $0.row.id) < ($1.rank, $1.gap, $1.row.id) }?.row
  }

  mutating func matchSettlements() {
    guard !isDemo, feed.checkingLinked else { return }
    let open = settlements.indices.filter {
      bankEntry(for: settlements[$0]) == nil || holdVanished(settlements[$0])
    }
    guard !open.isEmpty else { return }
    var rows = openEntries()
    for i in open {
      guard let row = bankMatch(for: settlements[i], in: rows) else { continue }
      // The final entry takes the place of its hold.
      if let hold = bankEntry(for: settlements[i]) {
        feed.records[hold.id]?.status = .superseded
      }
      settlements[i].bankEntry = row.id
      rows.removeAll { $0.id == row.id }
    }
  }

  // Save a payment and look for the bank's copy of it. Without a connection, the
  // manual balance already moves, so an older bank entry can't be this payment.
  mutating func settle(_ payment: Settlement) {
    var entry = payment
    let old = settlements.firstIndex { $0.id == entry.id }
    if entry.method == .cash {
      entry.bankEntry = nil
    } else if let row = bankEntry(for: entry), abs(daysApart(row, entry)) > 14 {
      // A new date can leave the old match behind.
      entry.bankEntry = nil
    } else if let old, settlements[old].amount != entry.amount, feed.checkingLinked,
      let better = bankMatch(for: entry)
    {
      entry.bankEntry = better.id
    }
    if let old { settlements[old] = entry } else { settlements.append(entry) }
    matchSettlements()
  }

  // Its bank entry can belong to another payment or a purchase.
  mutating func removeSettlement(_ id: UUID) {
    settlements.removeAll { $0.id == id }
    matchCheckingPurchases()
    matchSettlements()
  }

  // Money you paid from linked checking that the bank hasn't listed yet. After five
  // days, trust that the balance includes it. Money coming in waits for the bank.
  // Older payments never said how they were paid, so they keep the total they had.
  var unreportedSettlements: [Settlement] {
    guard !isDemo, feed.checkingLinked else { return [] }
    return settlements.filter {
      $0.amount < 0 && $0.method == .checking && $0.toChecking && bankEntry(for: $0) == nil
        && $0.date < today.plus(1) && $0.date >= today.plus(-5)
    }
  }
}
