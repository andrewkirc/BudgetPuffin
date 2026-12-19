import Foundation

// Household setup, who can see what, and a simulated sync between members.
// Each person would sign in with their own Apple Account. Nothing here
// contacts iCloud.
enum HouseholdKind: String, CaseIterable, Identifiable {
  case solo = "Just me"
  case couple = "Two of us"
  case family = "Family"
  var id: Self { self }
  var size: Int {
    switch self {
    case .solo: 1
    case .couple: 2
    case .family: 4
    }
  }
}
struct Seat: Equatable {
  var account: String
  var joined = true
}
// The shared tab and each person's own share are always visible to them.
// Everything else is private until the cardholder chooses to share it.
struct Access: Equatable {
  var allowance = false
  var checking = false
  var cards = true
  var longView = false
  var events = true
}
struct SyncEvent: Identifiable, Equatable {
  var id = UUID()
  var member: Int
  var device: String
  var text: String
}
struct Proposal: Identifiable, Equatable {
  var id = UUID()
  var member: Int
  var bucket: String
  var date: Date
  var text: String
}
struct Sharing {
  var seats: [Int: Seat] = [
    0: Seat(account: "you@example.com"), 1: Seat(account: "member2@example.com"),
  ]
  var access = Access()
  var on = true
  var cursor = 0
  var log = [SyncEvent]()
  var proposal: Proposal?
}
// What one member would see on their own device.
struct MemberView {
  var member: Member
  var balance: Int
  var buckets: [Bucket]
  var charges: [(name: String, total: Int, share: Int, pending: Bool)]
  var allowance: Int?
  var lowPoint: Int?
  var hidden: [String]
}

extension Plan {
  var kind: HouseholdKind { members.count == 1 ? .solo : members.count == 2 ? .couple : .family }
  // Members a preset would remove but cannot, because charges involve them.
  func blockers(for kind: HouseholdKind) -> [Member] {
    members.dropFirst(kind.size).filter { m in charges.contains { $0.involves(m.id) } }
  }
  // Resize the household. Existing card rules are left alone.
  mutating func apply(_ kind: HouseholdKind) {
    guard blockers(for: kind).isEmpty else { return }
    var people = Array(members.prefix(kind.size))
    var next = max(1, (members.map(\.id).max() ?? 0) + 1)
    if !people.contains(where: { $0.id == 1 }) && kind.size > 1 { next = 1 }
    while people.count < kind.size {
      people.append(Member(id: next, name: "Member \(next + 1)"))
      next = max(next, people.map(\.id).max() ?? 0) + 1
    }
    setHousehold(people)
    seatEveryone()
  }
  mutating func seatEveryone() {
    let ids = Set(members.map(\.id))
    sharing.seats = sharing.seats.filter { ids.contains($0.key) }
    for m in members where sharing.seats[m.id] == nil {
      sharing.seats[m.id] = Seat(account: "member\(m.id + 1)@example.com", joined: false)
    }
  }
  func visible(to id: Int) -> MemberView? {
    guard let member = members.first(where: { $0.id == id }), id != Member.owner else { return nil }
    let low = daily.min { $0.balance < $1.balance }?.balance
    var hidden = [String]()
    if !sharing.access.allowance { hidden.append("Your daily allowance and budget") }
    if !sharing.access.checking { hidden.append("Your checking forecast") }
    if !sharing.access.cards { hidden.append("Card balances") }
    if !sharing.access.longView { hidden.append("Net worth, goals and retirement") }
    hidden.append("Purchases that are only yours")
    return MemberView(
      member: member, balance: balance(for: id), buckets: buckets(for: id),
      charges: charges.compactMap { c in
        let part = c.allocations[id] ?? 0
        return part == 0 ? nil : (c.name, c.amount, part, c.pending)
      },
      allowance: sharing.access.allowance ? weekday : nil,
      lowPoint: sharing.access.checking ? low : nil, hidden: hidden)
  }
  // The next simulated change arriving from another member's device.
  @discardableResult mutating func syncHousehold() -> SyncEvent {
    let event: SyncEvent
    let other = members.first { $0.id != Member.owner }
    switch (sharing.cursor, other) {
    case (_, nil):
      event = SyncEvent(
        member: 0, device: "This device", text: "You are the only member. Nothing to sync.")
    case (0, let m?) where balance(for: m.id) > 0:
      let amount = min(50000, balance(for: m.id))
      receive(amount, from: m.id, note: "Recorded on \(m.name)’s iPhone")
      event = SyncEvent(
        member: m.id, device: "\(m.name)’s iPhone",
        text: "\(m.name) recorded a \(amount.usd) payment toward the tab.")
      sharing.cursor = 1
    case (1, let m?):
      if let bucket = buckets(for: m.id).first(where: { $0.left > 0 }) {
        let date = bucket.date.plus(7)
        sharing.proposal = Proposal(
          member: m.id, bucket: bucket.id, date: date,
          text: "\(m.name) asked to move \(bucket.left.usd) from \(bucket.date.brief) to \(date.brief).")
        event = SyncEvent(
          member: m.id, device: "\(m.name)’s iPhone",
          text: "\(m.name) asked for a new due date. It waits for your answer.")
      } else {
        event = SyncEvent(
          member: m.id, device: "\(m.name)’s iPhone", text: "\(m.name) is all settled up.")
      }
      sharing.cursor = 2
    default:
      event = SyncEvent(
        member: 0, device: "This device", text: "Everything is in sync. Nothing changed.")
    }
    sharing.log.insert(event, at: 0)
    return event
  }
  mutating func answer(_ proposal: Proposal, accept: Bool) {
    sharing.proposal = nil
    guard accept,
      let bucket = buckets(for: proposal.member).first(where: { $0.id == proposal.bucket })
    else { return }
    setDue(bucket, to: proposal.date)
  }
}
