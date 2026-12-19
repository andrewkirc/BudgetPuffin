import Foundation

// The two answers the app keeps side by side: spending money, and whether
// checking covers what is coming. They can disagree.
struct Outlook {
  var low: Flow
  var first: Flow?
  var end: Int
  var covered: Bool { low.balance >= 0 }
  // The smallest transfer today that keeps every closing balance at or above zero.
  var needed: Int { max(0, -low.balance) }
}
extension Plan {
  var outlook: Outlook {
    let rows = daily
    return Outlook(
      low: rows.min { $0.balance < $1.balance } ?? Flow(id: 0, date: snapshot, name: "", amount: 0),
      first: rows.first { $0.balance < 0 }, end: rows.last?.balance ?? 0)
  }
  // What leaves checking on a date, largest first.
  func causes(on date: Date) -> [Flow] {
    flows.filter { $0.date == date && $0.amount < 0 }.sorted { $0.amount < $1.amount }
  }
  // The demo day is a weekday, so today's figure is the weekday rate. On a
  // weekend the two-day rate is halved.
  var todayRate: Int { snapshot.weekend ? weekend / 2 : weekday }
  var spentToday: Int { charges.filter { $0.date == snapshot }.reduce(0) { $0 + $1.mine } }
  var committed: Int { holds.reduce(0) { $0 + $1.mine } }
  // Reserved occurrences in the next two weeks.
  var upcoming: [Booking] { bookings.filter { $0.date <= snapshot.plus(14) } }
  var openingCards: Int { Card.allCases.reduce(0) { $0 + $1.opening } }
  // Restart the spending and checking model, keeping the household and card rules.
  func restarted() -> Plan {
    var fresh = Plan()
    fresh.members = members
    fresh.includeOpening = includeOpening
    fresh.cardSplits = cardSplits
    fresh.sharing.seats = sharing.seats
    fresh.sharing.access = sharing.access
    return fresh
  }
}
