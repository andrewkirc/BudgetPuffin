// SPDX-License-Identifier: MPL-2.0
import CryptoKit
import Foundation

@main struct BackupChecks {
  static func main() throws {
    let date = day(12, 19)
    var book = BudgetBook.personal(on: date)
    book.ledgers = Ledger.samples()
    var p = book.plan
    p.setHousehold(p.members + [Member(id: 1, name: "Private member")])
    p.cardSplits[.primary] = p.everyone
    p.saveCard(.primary, name: "Private card")
    p.minimumChecking = 50_000
    p.buffer = 9500
    p.householdSync = true
    p.sharedMembers = [1]
    p.settlements = [Settlement(date: date, member: 1, amount: -300)]
    p.feed.linked = true
    p.feed.accounts = [
      BankAccount(
        id: "bank", name: "Checking", currency: "USD", balance: 41500, available: nil, updated: date
      ),
      BankAccount(
        id: "card", name: "Business", currency: "USD", balance: -25000, available: nil,
        updated: date),
    ]
    let mapping: [String: BankDestination] = ["bank": .checking, "card": .card(.primary)]
    precondition(p.mapBank(mapping))
    let rows = ["a", "b"].map {
      BankTransaction(
        // A statement file and the bank can both list one purchase, so the second one asks.
        id: $0, account: $0 == "a" ? "card" : BankTransaction.statement, date: date,
        name: "Private dinner", amount: -8001, pending: false)
    }
    p.receiveTransactions(rows, for: .card(.primary))
    precondition(p.charges.count == 1 && p.feed.reviewCount == 1)
    p.charges[0].items = [ReceiptItem(name: "Private receipt", cents: 8001)]
    book.plan = p
    book.finances.reconcile([0, 1])
    let first = try BudgetBackup(book: book)
    let second = try BudgetBackup(book: book)
    precondition(first.file != second.file && first.code != second.code)
    for secret in [first.code, "Private member", "Private dinner", "Private receipt"] {
      precondition(first.file.range(of: Data(secret.utf8)) == nil)
    }
    precondition(book.plan.feed.linked && book.plan.householdSync && book.plan.buffer == 9500)
    var restored = try BudgetBackup.open(first.file, code: " \(first.code)\n")
    let another = try BudgetBackup.open(first.file, code: first.code)
    var copy = restored.plan
    precondition(copy.minimumChecking == 50_000)
    precondition(copy.buffer == 0 && !copy.householdSync && copy.sharedMembers.isEmpty)
    precondition(!copy.feed.linked && copy.feed.mapping.isEmpty && copy.feed.accounts.isEmpty)
    precondition(copy.feed.id != p.feed.id && copy.feed.id != another.plan.feed.id)
    precondition(copy.members[1].sharingID != p.members[1].sharingID)
    precondition(copy.members[1].sharingID != another.plan.members[1].sharingID)
    precondition(restored.ledgers[0].people[0].sharingID != book.ledgers[0].people[0].sharingID)
    precondition(copy.posted(.primary) == 25000 && copy.currentChecking == 41500)
    precondition(copy.cardName(.primary) == "Private card" && copy.cardSplits == p.cardSplits)
    precondition(copy.charges == p.charges && copy.tab == p.tab)
    precondition(restored.ledgers[0].spent == book.ledgers[0].spent)
    copy.feed.linked = true
    copy.feed.accounts = p.feed.accounts
    precondition(copy.mapBank(mapping))
    copy.receiveTransactions(rows, for: .card(.primary))
    precondition(copy.charges.count == 1 && copy.feed.reviewCount == 1)
    precondition(copy.resolveBank(copy.feed.reviews[0].id, as: .add))
    precondition(copy.charges[0].mine == p.charges[0].mine)

    func fails(_ file: Data, _ code: String) {
      precondition((try? BudgetBackup.open(file, code: code)) == nil)
    }
    fails(first.file, second.code)
    fails(first.file, "")
    fails(first.file.dropLast(), first.code)
    fails(Data("unsealed".utf8), first.code)
    var damaged = first.file
    damaged[damaged.count / 2] ^= 1
    fails(damaged, first.code)
    precondition((try? BudgetBackup(book: .demo)) == nil)

    // Also check authenticated but malformed documents before any UI arithmetic.
    let header = Data("BudgetPuffin/1\n".utf8)
    let key = SymmetricKey(data: Data(base64Encoded: first.code)!)
    func seal(_ data: Data) throws -> Data {
      header + (try AES.GCM.seal(data, using: key, authenticating: header)).combined!
    }
    func reject(_ change: (inout BudgetBook) -> Void) throws {
      var bad = restored
      change(&bad)
      fails(try seal(JSONEncoder().encode(bad)), first.code)
    }
    // The first days a feed remembers can't be set from here. A date no calendar holds would
    // stop the app once a bank is connected again.
    func opens(_ name: String, _ value: Any) throws -> Bool {
      let data = try JSONEncoder().encode(restored)
      var file = try JSONSerialization.jsonObject(with: data) as! [String: Any]
      var plan = file["plan"] as! [String: Any]
      var feed = plan["feed"] as! [String: Any]
      feed[name] = value
      plan["feed"] = feed
      file["plan"] = plan
      let sealed = try seal(JSONSerialization.data(withJSONObject: file))
      return (try? BudgetBackup.open(sealed, code: first.code)) != nil
    }
    for (time, sound) in [(date.timeIntervalSinceReferenceDate, true), (1e300, false), (-1e300, false)] {
      let starts = try opens("importStarts", ["bank": time])
      let earlier = try opens("earlierSince", [["id": Card.primary.id.uuidString], time])
      precondition(starts == sound && earlier == sound, "\(time): \(starts), \(earlier)")
    }
    try reject { $0.version += 1 }
    try reject { $0.plan.minimumChecking = -1 }
    try reject { $0.plan.members = [] }
    try reject { $0.plan.members.append($0.plan.members[0]) }
    try reject { $0.plan.feed.linked = true }
    try reject { $0.plan.householdSync = true }
    try reject { $0.plan.manualOpening[Card()] = 123 }
    try reject { $0.plan.charges[0].amount = .min }
    try reject { $0.plan.charges[0].items[0].cents = 32 }
    try reject { $0.plan.feed.records["a"]?.splitAtArrival?.otherPercent = .max }
    try reject { $0.plan.settlements[0].member = 55 }
    try reject { $0.plan.periodStart = $0.plan.end.plus(1) }
    try reject { $0.finances.home.months = 0 }
    try reject { $0.finances.goalMonths = 0 }
    try reject { $0.ledgers[0].entries[0].exchange = .max }
    // The message after an edit says when something was taken out.
    var smaller = restored
    smaller.ledgers[0].entries.removeLast()
    precondition(smaller.holdsLess(than: restored) && !restored.holdsLess(than: smaller))
    precondition(!restored.holdsLess(than: restored))
    var goal = restored
    goal.finances.accounts.append(Account(name: "Trip", owner: 0, kind: .cash, target: 500))
    var reached = goal
    reached.finances.accounts[reached.finances.accounts.count - 1].target = 0
    precondition(reached.holdsLess(than: goal))
    smaller.plan.rules.append(
      Rule(name: "Trip", amount: 100, start: date, frequency: .once, until: date))
    precondition(!smaller.holdsLess(than: restored))
    restored.plan.refund(restored.plan.charges[0].id)
    _ = try BudgetBackup(book: restored)
    print("Encrypted backup, privacy reset, replay, wrong code and invalid data checks passed")
  }
}
