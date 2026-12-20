// SPDX-License-Identifier: MPL-2.0
import Foundation

@main struct Check {
  static func main() {
    var p = Plan()
    precondition(p.remaining == 739200 && p.tab == 1_020_000 && p.daily.last?.balance == 141500)
    precondition(p.daily.map(\.balance).min() == -51000)
    let member = Member(id: 2, name: "Member 3")
    p.setHousehold(p.members + [member])
    _ = p.sync()
    precondition(p.charges[0].owed == 4000)
    p.cardSplits[.sampleShared] = p.everyone
    let rows = ReceiptScan.parseLines([
      "Cafe", "Mushroom pasta $24.00", "Salmon $32.00", "Garlic bread $8.00", "Lemonade $10.00",
      "Subtotal $74.00", "Sales tax $6.00", "VISA 80.00", "Total $80.00",
    ])
    precondition(rows.items.count == 5 && rows.total == 8000)
    p.charges[0].items = rows.items
    for (i, set) in [[0], [1], [0, 1, 2], [2]].enumerated() {
      p.charges[0].items[i].split = .group(Set(set))
    }
    _ = p.sync()
    precondition(p.charges.count == 1 && p.charges[0].items.count == 6)
    precondition(
      p.charges[0].allocations.values.reduce(0, +) == 9600 && p.split + p.charges[0].mine == 9600)
    precondition(p.tab == p.balance(for: 1) + p.balance(for: 2))
    print("Three members", p.charges[0].allocations)
    let amounts = p.charges[0].allocations
    p.members[2].name = "Guest"
    precondition(p.charges[0].allocations == amounts)
    var q = Plan()
    q.setHousehold([Member.sample[0]])
    precondition(q.tab == 0 && q.cardSplits.isEmpty)
    _ = q.sync()
    precondition(q.tab == 0 && q.charges[0].mine == 8000)
    var t = Plan()
    _ = t.sync()
    t.charges[0].overrideShare = Split(people: [0, 1], otherPercent: 33)
    _ = t.sync()
    precondition(t.split == 3168 && t.charges[0].mine == 6432)
    let email = ReceiptScan.parseLines([
      "Receipt", "Order summary", "Pears", "$2.49", "Apples  3.99", "Discount -$1.00",
      "Subtotal $5.48", "Sales Tax $0.52", "Order total $6.00", "Payment $6.00",
    ])
    print(email.items.map { ($0.name, $0.cents) }, email.total as Any)
    precondition(
      email.items.count == 4 && email.total == 600 && email.items.reduce(0) { $0 + $1.cents } == 600
    )
    for price in -1000...1000 {
      for weights in [[0: 1, 1: 1], [0: 1, 1: 1, 2: 1], [0: 100, 1: 25, 2: 25], [0: 0, 1: 100]] {
        let splits = apportion(price, weights: weights)
        precondition(splits.values.reduce(0, +) == price)
      }
    }
    print("Checks passed")
  }
}
