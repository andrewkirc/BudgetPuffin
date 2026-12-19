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
struct Split: Equatable, Codable {
  var people: Set<Int>
  var otherPercent: Int?
  static let personal = Split(people: [Member.owner])
  var weights: Amounts {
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

extension Plan {
  var isSolo: Bool { members.count == 1 }
  var everyone: Split { Split(people: Set(members.map(\.id))) }
  var january: Int { includeOpening ? BudgetSeed.january : 0 }
  var future: Int { includeOpening ? BudgetSeed.future : 0 }
  func balance(for member: Int) -> Int {
    let opening = member == 1 ? due + january + future : 0
    return opening - settlements.filter { $0.member == member }.reduce(0) { $0 + $1.amount }
      + charges.reduce(0) { $0 + ($1.allocations[member] ?? 0) }
  }
  mutating func setHousehold(_ people: [Member]) {
    let ids = Set(people.map(\.id))
    guard people.first?.id == Member.owner, feed.protectedMembers.isSubset(of: ids),
      settlements.allSatisfy({ ids.contains($0.member) }),
      !charges.contains(where: { charge in
        members.contains { !ids.contains($0.id) && charge.involves($0.id) }
      })
    else { return }
    if !isDemo && isSolo && people.count >= 2 && cardSplits[.marriott] == nil {
      cardSplits[.marriott] = Split(people: [Member.owner, people[1].id])
    }
    sharedMembers.formIntersection(ids)
    members = people
    if !ids.contains(1) {
      includeOpening = false
      received = false
    }
    cardSplits = cardSplits.compactMapValues { rule in
      var updated = rule
      updated.people.formIntersection(ids)
      if updated.people.subtracting([Member.owner]).isEmpty { return nil }
      return updated
    }
  }
}
