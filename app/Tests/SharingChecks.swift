// SPDX-License-Identifier: MPL-2.0
import Foundation

@main struct SharingChecks {
  static func main() throws {
    var plan = Plan.personal(on: day(12, 19))
    let alex = Member(id: 1, name: "Alex")
    let sam = Member(id: 2, name: "Sam")
    plan.setHousehold([Member(id: 0, name: "Private owner"), alex, sam])
    let approval = StatementApproval(member: alex.sharingID, recipient: "R1", version: "initial")
    let updated = StatementApproval(member: alex.sharingID, recipient: "R1", version: "updated")
    precondition(approval != updated && approval.matchesRecipient(of: updated))
    precondition(!approval.matchesRecipient(of: nil))
    precondition(
      !approval.matchesRecipient(
        of:
          StatementApproval(member: sam.sharingID, recipient: "R1", version: "initial")))
    precondition(
      !approval.matchesRecipient(
        of:
          StatementApproval(member: alex.sharingID, recipient: "R2", version: "initial")))
    precondition(MemberStatement.make(from: Plan.demo, for: Member.sample[1]) == nil)
    precondition(MemberStatement.make(from: plan, for: plan.members[0]) == nil)
    precondition(MemberStatement.make(from: plan, for: Member(id: 1, name: "Alex")) == nil)
    precondition(MemberStatement.make(from: plan, for: alex)?.balance == 0)
    let restored = try JSONDecoder().decode(Plan.self, from: JSONEncoder().encode(plan))
    precondition(restored.members[1].sharingID == alex.sharingID)
    var bad = plan
    bad.members[2].sharingID = alex.sharingID
    precondition(MemberStatement.make(from: bad, for: alex) == nil)

    let own = plan.newCharge(name: "Private purchase", amount: 12456)
    var other = plan.newCharge(name: "Someone else", amount: 1046)
    other.overrideShare = Split(people: [sam.id])
    var dinner = plan.newCharge(on: .primary, name: "Dinner", amount: 5001, pending: true)
    dinner.purchaseDate = day(12, 19)
    dinner.dueDate = day(1, 21)
    dinner.source = "Bank reference"
    dinner.match = "Budget rule"
    dinner.items = [
      ReceiptItem(name: "Private line", cents: 3000, split: .group([Member.owner])),
      ReceiptItem(name: "Other line", cents: 2001, split: .group([alex.id, sam.id])),
    ]
    plan.charges = [own, other, dinner]
    plan.settlements = [
      Settlement(date: day(12, 20), member: alex.id, amount: 275),
      Settlement(date: day(12, 21), member: sam.id, amount: 521),
    ]
    let preview = MemberStatement.make(from: plan, for: alex)!
    precondition(preview.rows.count == 1 && preview.rows[0].share == 1000)
    precondition(preview.rows[0].pending && preview.rows[0].purchased == "2026-12-19")
    precondition(preview.rows[0].due == "2027-01-21")
    precondition(preview.payments.count == 1 && preview.paid == 275)
    precondition(preview.balance == 725 && preview.balance == plan.balance(for: alex.id))
    let archive = try StatementArchive(preview, created: snapshot).encoded()
    let decoded = try StatementArchive.decode(archive)
    precondition(decoded.statement == preview && decoded.created == snapshot)
    let file = String(decoding: archive, as: UTF8.self)
    for secret in [
      "Private", "Someone else", "Other line", "Sam", "Bank reference", "Budget rule",
      dinner.id.uuidString, dinner.card.id.uuidString, plan.cardName(dinner.card), alex.sharingID.uuidString, "5001", "521",
    ] { precondition(!file.contains(secret)) }
    let top = try JSONSerialization.jsonObject(with: archive) as! [String: Any]
    let payload = top["statement"] as! [String: Any]
    let row = (payload["rows"] as! [[String: Any]])[0]
    precondition(Set(top.keys) == ["format", "created", "statement"])
    precondition(Set(payload.keys) == ["member", "payments", "rows", "balance"])
    precondition(Set(row.keys) == ["name", "share", "purchased", "due", "pending"])
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    try archive.write(to: url)
    let opened = try StatementArchive.read(url)
    precondition(opened.statement == preview)

    plan.charges[2].post(5200)
    let posted = MemberStatement.make(from: plan, for: alex)!
    precondition(!posted.rows[0].pending && posted.balance == plan.balance(for: alex.id))
    precondition(plan.refund(dinner.id))
    let credit = MemberStatement.make(from: plan, for: alex)!
    precondition(credit.rows.count == 2 && credit.balance == -275)
    let roundTrip = try StatementArchive.decode(StatementArchive(credit).encoded())
    precondition(roundTrip.statement == credit)
    let forSam = MemberStatement.make(from: plan, for: sam)!
    precondition(forSam.balance == 525 && forSam.rows.count == 3 && forSam.payments.count == 1)
    plan.members[1].name = "Alex Renamed"
    precondition(MemberStatement.make(from: plan, for: alex) == nil)
    precondition(MemberStatement.make(from: plan, for: plan.members[1])?.balance == -275)

    plan.settlements.append(Settlement(date: plan.today, member: 1, amount: -275))
    let settled = MemberStatement.make(from: plan, for: plan.members[1])!
    let paidBack = try StatementArchive.decode(StatementArchive(settled).encoded())
    precondition(paidBack.statement.balance == 0 && paidBack.statement.paid == 0)

    func reject(_ data: Data) { precondition((try? StatementArchive.decode(data)) == nil) }
    reject(Data())
    reject(Data(repeating: 32, count: 750_001))
    reject(try JSONEncoder().encode(plan))
    for (find, replacement) in [
      ("usd-cents.v1", "usd-cents.v2"), ("2027-01-21", "2027-02-31"),
      ("Dinner", ""), ("Dinner", "Bad\\u202ename"),
      ("\"balance\":725", "\"balance\":724"), ("\"share\":1000", "\"share\":\(Int.max)"),
      ("\"amount\":275", "\"amount\":\(Int.min)"),
    ] {
      precondition(file.contains(find))
      reject(Data(file.replacingOccurrences(of: find, with: replacement).utf8))
    }
    print(
      "Member statements, identity boundaries, exact allocations, refunds and untrusted files passed"
    )
  }
}
