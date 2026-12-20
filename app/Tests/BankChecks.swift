// SPDX-License-Identifier: MPL-2.0
import Foundation

@main struct BankChecks {
  static func main() {
    verifyReplayAndReconnect()
    verifyManualMatchesAndRefunds()
    verifyReleaseAndReserve()
    verifyStatement()
    print("Bank demo checks passed")
  }

  static func verifyReplayAndReconnect() {
    var p = Plan()
    var bank = BankDemo()
    let baseline = p.spent
    bank.connect()
    precondition(p.spent == baseline && bank.updated[.apple] == nil)
    bank.expire(.sampleShared)
    let time = bank.updated[.sampleShared]
    _ = bank.sync(&p)
    precondition(
      p.charges.isEmpty && bank.updated[.sampleShared] == time && bank.updated[.primary] != time)
    bank.connect()
    _ = bank.sync(&p)
    precondition(p.pending(.sampleShared) == 8000 && p.spent == baseline + 4000)
    let dinner = p.charges[0]
    bank.disconnect()
    _ = bank.sync(&p)
    precondition(p.phase == 1 && p.pending(.sampleShared) == 8000)
    bank.connect()
    _ = bank.sync(&p)
    precondition(p.charges.count == 1 && p.charges[0].id == dinner.id)
    precondition(
      p.pending(.sampleShared) == 0 && p.posted(.sampleShared) == Card.sampleShared.opening + 9600)
    let remainder = p.remaining
    _ = bank.sync(&p)
    precondition(p.remaining == remainder + 1350)
    bank.disconnect()
    bank.connect()
    _ = bank.sync(&p)
    precondition(p.charges.count == 2 && p.remaining == remainder + 1350)
  }

  static func verifyManualMatchesAndRefunds() {
    var p = Plan()
    var bank = BankDemo()
    let startingBalance = p.remaining
    var dinner = p.newCharge(on: .sampleShared, name: "Bistro", amount: 8000, pending: true)
    dinner.overrideShare = Split(people: [0, 1], otherPercent: 37)
    dinner.dueDate = day(2, 13)
    dinner.items = [
      ReceiptItem(name: "Entrees", cents: 5999),
      ReceiptItem(name: "Drinks", cents: 2001, split: .group([1])),
    ]
    p.charges = [dinner]
    _ = bank.sync(&p)
    precondition(bank.review == .dinner && p.charges.count == 1)
    precondition(!p.refund(dinner.id))
    _ = bank.accept(&p, matching: dinner.id)
    p.cardSplits = [:]
    _ = bank.sync(&p)
    let posted = p.charges[0]
    precondition(posted.id == dinner.id && posted.overrideShare == dinner.overrideShare)
    precondition(posted.items.count == 3 && posted.items.last?.cents == 1600)
    precondition(p.refund(posted.id) && !p.refund(posted.id))
    precondition(!p.canItemize(posted) && !p.canItemize(p.charges[0]))
    precondition(p.charges[0].dueDate == dinner.dueDate)
    precondition(p.charges[0].allocations == posted.allocations.mapValues { -$0 })
    precondition(p.remaining == startingBalance && p.split == 0 && p.tab == Plan().tab)
    p.removeActivity(posted.id)
    precondition(p.charges.count == 2)
    p.removeActivity(p.charges[0].id)
    precondition(p.canItemize(posted) && p.charges.count == 1)
  }

  static func verifyReleaseAndReserve() {
    var p = Plan()
    var bank = BankDemo()
    let initial = p.remaining
    let reserve = BankDemo.Import.groceries.reserve(in: p)!
    _ = bank.sync(&p)
    p.charges[0].match = reserve.key
    precondition(p.remaining == initial + 16000)
    p.removeActivity(p.meal)
    precondition(p.remaining == initial && p.phase == 2)
    let groceries = p.newCharge(name: "Market", amount: 18000, pending: true)
    p.charges = [groceries]
    _ = bank.sync(&p)
    precondition(bank.review == .groceries)
    _ = bank.accept(&p, matching: groceries.id, useReserve: true)
    precondition(p.charges.count == 1 && p.charges[0].amount == 18650 && !p.charges[0].pending)
    precondition(p.charges[0].match == reserve.key && p.remaining == initial + 1350)
  }

  static func verifyStatement() {
    var p = Plan()
    var bank = BankDemo()
    let initial = p.remaining
    _ = bank.importApple()
    precondition(bank.review == .apple && p.charges.isEmpty)
    bank.cancelReview()
    precondition(bank.review == nil && p.charges.isEmpty)
    _ = bank.importApple()
    _ = bank.accept(&p, useReserve: true)
    precondition(p.remaining == initial + 550 && p.charges[0].card == .apple)
    _ = bank.importApple()
    precondition(bank.review == nil && p.charges.count == 1)
  }
}
