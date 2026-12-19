import Foundation

// A simulated read-only bank feed. Nothing here talks to a bank. The engine
// applies provider-style events to the plan so that one purchase is counted
// once, however many times it is delivered.
struct BankTxn: Identifiable, Equatable {
  var id: String
  // The provider's previous pending ID, when it links a final charge to its hold.
  var replaces: String?
  var card: Card
  var merchant: String
  var amount: Int
  var pending = false
  var date = snapshot
}
enum FeedEvent: Equatable {
  case txn(BankTxn)
  case removed(String)
  case expired(Card)
}
struct FeedNote: Identifiable, Equatable {
  enum Kind: String {
    case added, hold, posted, adjusted, matched, duplicate, released, refund, review, reconnect,
      skipped, info
  }
  var id = UUID()
  var kind: Kind
  var title: String
  var detail: String
  var charge: UUID?
}
struct ReviewItem: Identifiable, Equatable {
  enum Question: Equatable {
    // A charge that may be the purchase a planned expense was holding money for.
    case reserve(charge: UUID, key: String, name: String, date: Date, amount: Int)
    // A final charge that may be an open hold, delivered without a link.
    case posting(txn: BankTxn, hold: UUID)
  }
  var id = UUID()
  var question: Question
}
struct Connection: Identifiable, Equatable {
  enum Status: String { case live, reconnect, importOnly }
  var id: String
  var name: String
  var card: Card?
  var source: Source
  var status = Status.live
  // Minutes since the last successful update on the demo clock.
  var minutes: Int
  var pendingSupported = true
  var freshness: String {
    switch minutes {
    case ..<1: "Just now"
    case ..<60: "\(minutes) min ago"
    case ..<1440: "\(minutes / 60) h ago"
    default: "\(minutes / 1440) d ago"
    }
  }
  var stale: Bool { minutes >= 1440 }
  static var sample: [Connection] {
    [
      Connection(id: "checking", name: "Checking", source: .simplefin, minutes: 12),
      Connection(
        id: "marriott", name: Card.marriott.rawValue, card: .marriott, source: .simplefin,
        minutes: 12),
      Connection(id: "chase", name: Card.chase.rawValue, card: .chase, source: .simplefin, minutes: 12),
      Connection(id: "amex", name: Card.amex.rawValue, card: .amex, source: .simplefin, minutes: 190),
      Connection(
        id: "apple", name: Card.apple.rawValue, card: .apple, source: .appleCard,
        status: .importOnly, minutes: 8640, pendingSupported: false),
      Connection(
        id: "capitalOne", name: Card.capitalOne.rawValue, card: .capitalOne, source: .simplefin,
        minutes: 12, pendingSupported: false),
    ]
  }
}
struct BankFeed {
  // False until the simulated onboarding finishes, or after Disconnect.
  var linked = true
  var connections = Connection.sample
  var seen = Set<String>()
  var review = [ReviewItem]()
  var released = [Charge]()
  var log = [FeedNote]()
  var cursor = 0
  var imports = 0

  // The sample feed, one batch per update. Later batches replay earlier
  // transactions on purpose to show that duplicates change nothing.
  static let dinnerHold = BankTxn(
    id: "sf-1001", card: .marriott, merchant: "Dinner · Market Street Cafe", amount: 8000,
    pending: true)
  static let dinnerFinal = BankTxn(
    id: "sf-1002", replaces: "sf-1001", card: .marriott, merchant: "Dinner · Market Street Cafe",
    amount: 9600)
  static let groceries = BankTxn(
    id: "sf-1003", card: .chase, merchant: "Groceries · Fresh Fields", amount: 18650)
  static let script: [[FeedEvent]] = [
    [.txn(dinnerHold)],
    [.txn(dinnerFinal)],
    [.txn(groceries)],
    [
      .txn(dinnerFinal), .txn(groceries),
      .txn(BankTxn(id: "sf-1004", card: .chase, merchant: "Fuel stop", amount: 7500, pending: true)),
    ],
    [
      .removed("sf-1004"),
      .txn(BankTxn(id: "sf-1005", card: .chase, merchant: "Fuel stop", amount: 4137)),
    ],
    [.txn(BankTxn(id: "sf-1006", card: .chase, merchant: "UNIV BURSAR PAYMENT", amount: 9500))],
    [
      .txn(
        BankTxn(
          id: "sf-1007", card: .marriott, merchant: "Market Street Cafe refund", amount: -1200))
    ],
    [
      .txn(BankTxn(id: "sf-1008", card: .capitalOne, merchant: "Bookshop", amount: 2740)),
      .expired(.amex),
    ],
  ]
  static let previews = [
    "Next: an $80.00 dinner hold arrives on Marriott AMEX Business.",
    "Next: the dinner posts at $96.00 with the tip.",
    "Next: $186.50 of groceries meets the $200.00 plan for Dec 20.",
    "Next: the bank repeats two charges, and a fuel hold appears.",
    "Next: the fuel hold drops and the real amount posts.",
    "Next: a charge that might be a planned expense needs a look.",
    "Next: a refund follows the split of the dinner it belongs to.",
    "Next: a posted-only card updates, and one connection asks to reconnect.",
    "The sample feed is complete. Another update replays it to prove nothing is counted twice.",
  ]
  var preview: String { BankFeed.previews[min(cursor, BankFeed.previews.count - 1)] }
}

// Words that carry no merchant identity.
private let filler: Set<String> = ["the", "and", "refund", "return", "payment", "hold", "inc"]
func words(_ text: String) -> Set<String> {
  Set(
    text.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted)
      .filter { $0.count >= 3 && !filler.contains($0) })
}
func similar(_ a: String, _ b: String) -> Bool {
  let x = words(a)
  let y = words(b)
  guard !x.isEmpty, !y.isEmpty else { return false }
  return x.isSubset(of: y) || y.isSubset(of: x) || x.intersection(y).count >= 2
}

extension Plan {
  func connection(for card: Card) -> Connection? { feed.connections.first { $0.card == card } }
  func supportsPending(_ card: Card) -> Bool { connection(for: card)?.pendingSupported ?? true }
  var holds: [Charge] { charges.filter { $0.pending } }
  var pendingTotal: Int { holds.reduce(0) { $0 + $1.amount } }
  var needsReconnect: [Connection] { feed.connections.filter { $0.status == .reconnect } }

  // The planned expense a confirmed merchant name belongs to.
  func alias(for merchant: String) -> String? {
    let name = words(merchant)
    return aliases.first { words($0.key).isSubset(of: name) }?.value
  }
  // Find the reserve a new charge most likely pays for. A confident match is
  // applied. A possible match waits for review, and until then both the charge
  // and the reserve stay counted, so spending money is never overstated.
  func reserveMatch(for charge: Charge) -> (booking: Booking, confident: Bool)? {
    guard charge.amount > 0, charge.match == nil, charge.refundOf == nil else { return nil }
    func gap(_ b: Booking) -> Int {
      abs(cal.dateComponents([.day], from: charge.date, to: b.date).day ?? 99)
    }
    let known = alias(for: charge.name)
    let near = bookings.filter { $0.amount > 0 && gap($0) <= 6 }
    let named = near.filter {
      (similar($0.name, charge.name) || $0.name == known)
        && charge.amount * 100 >= $0.amount * 60 && charge.amount * 100 <= $0.amount * 125
    }
    if let best = named.min(by: { gap($0) < gap($1) }) { return (best, true) }
    let sameAmount = near.filter { gap($0) <= 3 && abs($0.amount - charge.amount) * 100 <= $0.amount }
    if let best = sameAmount.min(by: { gap($0) < gap($1) }) { return (best, false) }
    return nil
  }

  private func shares(_ c: Charge) -> String {
    isSolo || c.owed == 0
      ? "All yours." : "You \(c.mine.usd), others \(c.owed.usd)."
  }

  // Apply one provider transaction. Safe to call again with the same data.
  @discardableResult mutating func ingest(_ t: BankTxn, source: Source = .simplefin) -> FeedNote {
    if feed.seen.contains(t.id) {
      guard let i = charges.firstIndex(where: { $0.bankID == t.id }) else {
        return FeedNote(
          kind: .duplicate, title: "Already handled",
          detail: "\(t.merchant) \(t.amount.usd) was not counted again.")
      }
      if charges[i].amount == t.amount && charges[i].pending == t.pending {
        return FeedNote(
          kind: .duplicate, title: "Already imported",
          detail: "\(t.merchant) \(t.amount.usd) was not counted again.", charge: charges[i].id)
      }
      // The provider changed a transaction it already sent.
      let was = charges[i].amount
      if charges[i].pending && !t.pending {
        charges[i].held = was
        charges[i].post(t.amount)
      } else {
        charges[i].adjust(to: t.amount)
      }
      return FeedNote(
        kind: .adjusted, title: "\(charges[i].name) changed to \(t.amount.usd)",
        detail: "It was \(was.usd). The split stayed the same. \(shares(charges[i]))",
        charge: charges[i].id)
    }
    feed.seen.insert(t.id)
    // A final charge linked to its hold is the same purchase.
    if let old = t.replaces, let i = charges.firstIndex(where: { $0.bankID == old }) {
      let was = charges[i].amount
      charges[i].held = was
      charges[i].post(t.amount)
      charges[i].bankID = t.id
      charges[i].date = t.date
      return FeedNote(
        kind: .posted, title: "\(charges[i].name) posted at \(t.amount.usd)",
        detail: was == t.amount
          ? "The hold became the final charge. \(shares(charges[i]))"
          : "The hold was \(was.usd). The split carried over. \(shares(charges[i]))",
        charge: charges[i].id)
    }
    if t.amount < 0 { return refund(t, source: source) }
    // A final charge that looks like an open hold, sent without a link.
    if !t.pending,
      let hold = charges.first(where: { $0.pending && $0.card == t.card && similar($0.name, t.merchant) })
    {
      feed.review.append(ReviewItem(question: .posting(txn: t, hold: hold.id)))
      return FeedNote(
        kind: .review, title: "One purchase or two?",
        detail:
          "\(t.merchant) \(t.amount.usd) may be the final amount for your \(hold.amount.usd) hold. It is not counted until you decide.",
        charge: hold.id)
    }
    return add(t, source: source)
  }

  private mutating func add(_ t: BankTxn, source: Source) -> FeedNote {
    var c = newCharge(
      on: t.card, name: t.merchant, amount: t.amount, pending: t.pending && supportsPending(t.card))
    c.bankID = t.id
    c.source = source
    c.date = t.date
    let found = reserveMatch(for: c)
    if let found, found.confident { c.match = found.booking.key }
    charges.insert(c, at: 0)
    if let found {
      let b = found.booking
      if found.confident {
        let freed = b.amount - c.amount
        return FeedNote(
          kind: .matched, title: "\(c.name) matched \(b.name)",
          detail:
            "\(c.amount.usd) replaced the \(b.amount.usd) plan for \(b.date.brief). "
            + (freed >= 0
              ? "\(freed.usd) is back in your spending money."
              : "It ran \((-freed).usd) over the plan."),
          charge: c.id)
      }
      feed.review.append(
        ReviewItem(
          question: .reserve(charge: c.id, key: b.key, name: b.name, date: b.date, amount: b.amount)))
      return FeedNote(
        kind: .review, title: "Is this a planned expense?",
        detail:
          "\(c.name) \(c.amount.usd) might be your \(b.name) plan for \(b.date.brief). Both stay counted until you decide.",
        charge: c.id)
    }
    return FeedNote(
      kind: c.pending ? .hold : .added,
      title: c.pending ? "Hold · \(c.name)" : "Posted · \(c.name)",
      detail:
        "\(c.amount.usd) on \(c.card.rawValue)\(c.autoSplit ? ", split by the card rule" : ""). \(shares(c))",
      charge: c.id)
  }

  private mutating func refund(_ t: BankTxn, source: Source) -> FeedNote {
    let original = charges.first {
      $0.card == t.card && $0.amount >= -t.amount && $0.refundOf == nil
        && similar($0.name, t.merchant)
    }
    var c = newCharge(on: t.card, name: t.merchant, amount: t.amount)
    c.bankID = t.id
    c.source = source
    c.date = t.date
    if let original {
      c.cardShare = original.cardShare
      c.overrideShare = original.overrideShare
      c.refundOf = original.id
      let weights = original.allocations.filter { $0.value > 0 }
      if !weights.isEmpty { c.fixedWeights = weights }
    }
    charges.insert(c, at: 0)
    return FeedNote(
      kind: .refund, title: "Refund \((-t.amount).usd) · \(original?.name ?? t.merchant)",
      detail: original == nil
        ? "No matching purchase was found, so the card rule applies. You get \((-c.mine).usd) back."
        : "It follows the split of the purchase. You get \((-c.mine).usd) back, others \((-c.owed).usd).",
      charge: c.id)
  }

  // A hold disappeared before posting. Nothing stays counted, and a plan it
  // was matched to is reserved again.
  @discardableResult mutating func release(bankID: String) -> FeedNote {
    feed.seen.insert(bankID)
    guard let i = charges.firstIndex(where: { $0.bankID == bankID && $0.pending }) else {
      return FeedNote(kind: .info, title: "Nothing to release", detail: "That hold was already gone.")
    }
    return release(at: i)
  }
  @discardableResult mutating func releaseHold(_ id: UUID) -> FeedNote? {
    guard let i = charges.firstIndex(where: { $0.id == id && $0.pending }) else { return nil }
    return release(at: i)
  }
  private mutating func release(at i: Int) -> FeedNote {
    let hold = charges.remove(at: i)
    feed.released.insert(hold, at: 0)
    feed.review.removeAll {
      if case .posting(_, let id) = $0.question { return id == hold.id }
      if case .reserve(let id, _, _, _, _) = $0.question { return id == hold.id }
      return false
    }
    return FeedNote(
      kind: .released, title: "Hold released · \(hold.name)",
      detail: "\(hold.amount.usd) dropped off before posting. Nothing stays counted"
        + (hold.match == nil ? "." : ", and its plan is reserved again."))
  }

  @discardableResult mutating func apply(_ event: FeedEvent, source: Source = .simplefin)
    -> FeedNote
  {
    switch event {
    case .txn(let t): return ingest(t, source: source)
    case .removed(let id): return release(bankID: id)
    case .expired(let card):
      if let i = feed.connections.firstIndex(where: { $0.card == card }) {
        feed.connections[i].status = .reconnect
      }
      return FeedNote(
        kind: .reconnect, title: "\(card.rawValue) needs to be reconnected",
        detail: "Its last balance is kept. A missing feed does not mean zero spending.")
    }
  }

  // Run the next sample update. After the script ends, replay all of it.
  @discardableResult mutating func syncNext() -> [FeedNote] {
    guard feed.linked else {
      return [
        FeedNote(
          kind: .info, title: "No accounts connected",
          detail: "Connect the sample accounts, or add charges by hand.")
      ]
    }
    var notes = [FeedNote]()
    if feed.cursor < BankFeed.script.count {
      notes = BankFeed.script[feed.cursor].map { apply($0) }
      feed.cursor += 1
    } else {
      let before = (remaining, tab, charges.count)
      var count = 0
      for case .txn(let t) in BankFeed.script.flatMap({ $0 }) {
        if ingest(t).kind == .duplicate { count += 1 }
      }
      let same = before == (remaining, tab, charges.count)
      notes = [
        FeedNote(
          kind: .duplicate, title: "All caught up",
          detail: same
            ? "The bank repeated \(count) transactions. Nothing was counted twice."
            : "The feed changed a transaction it had already sent.")
      ]
    }
    for i in feed.connections.indices where feed.connections[i].status == .live {
      feed.connections[i].minutes = 0
    }
    feed.log.insert(contentsOf: notes, at: 0)
    return notes
  }

  // Answer a review question. Confirming a planned expense also teaches the
  // app that merchant, so the next one matches without asking.
  @discardableResult mutating func resolve(_ item: ReviewItem, accept: Bool) -> FeedNote {
    feed.review.removeAll { $0.id == item.id }
    let note: FeedNote
    switch item.question {
    case .reserve(let id, let key, let name, let date, let amount):
      guard let i = charges.firstIndex(where: { $0.id == id }) else {
        return FeedNote(kind: .info, title: "Nothing to match", detail: "That charge was removed.")
      }
      if accept && bookings.contains(where: { $0.key == key }) {
        charges[i].match = key
        aliases[words(charges[i].name).sorted().joined(separator: " ")] = name
        let freed = amount - charges[i].amount
        note = FeedNote(
          kind: .matched, title: "\(charges[i].name) matched \(name)",
          detail:
            "The \(date.brief) plan is no longer reserved. "
            + (freed == 0
              ? "Your spending money is unchanged, and the next one will match by itself."
              : freed > 0
                ? "\(freed.usd) is back in your spending money."
                : "It ran \((-freed).usd) over the plan."),
          charge: id)
      } else {
        note = FeedNote(
          kind: .info, title: "Kept separate",
          detail: "\(charges[i].name) counts on its own. The \(name) plan stays reserved.",
          charge: id)
      }
    case .posting(let t, let hold):
      if accept, let i = charges.firstIndex(where: { $0.id == hold && $0.pending }) {
        let was = charges[i].amount
        charges[i].held = was
        charges[i].post(t.amount)
        charges[i].bankID = t.id
        note = FeedNote(
          kind: .posted, title: "\(charges[i].name) posted at \(t.amount.usd)",
          detail: "The \(was.usd) hold became the final charge. \(shares(charges[i]))",
          charge: hold)
      } else {
        note = add(t, source: .simplefin)
      }
    }
    feed.log.insert(note, at: 0)
    return note
  }

  mutating func reconnect(_ id: String) {
    guard let i = feed.connections.firstIndex(where: { $0.id == id }) else { return }
    feed.connections[i].status = feed.connections[i].source == .appleCard ? .importOnly : .live
    feed.connections[i].minutes = 0
    feed.log.insert(
      FeedNote(
        kind: .info, title: "\(feed.connections[i].name) reconnected",
        detail: "Read-only access was renewed in the simulation. No password was entered."),
      at: 0)
  }
  // Leave or rejoin the simulated provider. Existing charges are kept.
  mutating func setLinked(_ on: Bool) {
    feed.linked = on
    if on {
      for i in feed.connections.indices where feed.connections[i].status == .reconnect {
        feed.connections[i].status = .live
        feed.connections[i].minutes = 0
      }
    }
  }
}

// A sample of the file Apple Card lets a cardholder export. Rows before the
// plan's opening date are already inside the opening balance.
enum AppleCard {
  static let sample = """
    Transaction Date,Clearing Date,Description,Merchant,Category,Type,Amount (USD),Purchased By
    12/18/2026,12/18/2026,"HARDWARE STORE #204","Hardware Store",Shopping,Purchase,42.18,Cardholder
    12/18/2026,12/18/2026,"CITY TRANSIT PASS","City Transit",Transportation,Purchase,27.50,Cardholder
    12/18/2026,12/18/2026,"STREAMLINE+ SUBSCRIPTION","Streamline+",Entertainment,Purchase,15.99,Cardholder
    12/18/2026,12/18/2026,"HARDWARE STORE #204 RETURN","Hardware Store return",Shopping,Credit,-9.99,Cardholder
    12/17/2026,12/17/2026,"ACH DEPOSIT INTERNET TRANSFER","Payment",Payment,Payment,-400.00,Cardholder
    12/16/2026,12/17/2026,"CORNER BAKERY","Corner Bakery",Restaurants,Purchase,12.40,Cardholder
    """
  struct Row: Equatable {
    var date: Date
    var description: String
    var merchant: String
    var type: String
    var amount: Int
    // Stable across imports, so a second import of the same file adds nothing.
    var id: String {
      var hash: UInt64 = 14_695_981_039_346_656_037
      for byte in "\(Int(date.timeIntervalSince1970))|\(description)|\(amount)".utf8 {
        hash = (hash ^ UInt64(byte)) &* 1_099_511_628_211
      }
      return "ac-" + String(hash, radix: 36)
    }
  }
  static func fields(_ line: String) -> [String] {
    var out = [String]()
    var field = ""
    var quoted = false
    for ch in line {
      if ch == "\"" {
        quoted.toggle()
      } else if ch == "," && !quoted {
        out.append(field)
        field = ""
      } else {
        field.append(ch)
      }
    }
    out.append(field)
    return out.map { $0.trimmingCharacters(in: .whitespaces) }
  }
  static func cents(_ text: String) -> Int? {
    let clean = text.replacingOccurrences(of: "$", with: "").replacingOccurrences(of: ",", with: "")
    guard let value = Decimal(string: clean, locale: Locale(identifier: "en_US_POSIX")) else {
      return nil
    }
    return NSDecimalNumber(decimal: value * 100).intValue
  }
  static func parse(_ csv: String) -> [Row] {
    let lines = csv.split(whereSeparator: \.isNewline).map(String.init)
    guard let header = lines.first.map(fields) else { return [] }
    func column(_ name: String) -> Int? { header.firstIndex { $0.hasPrefix(name) } }
    guard let d = column("Transaction Date"), let s = column("Description"),
      let m = column("Merchant"), let t = column("Type"), let a = column("Amount")
    else { return [] }
    return lines.dropFirst().compactMap { line in
      let f = fields(line)
      guard f.count > max(d, s, m, t, a), let amount = cents(f[a]) else { return nil }
      let parts = f[d].split(separator: "/").compactMap { Int($0) }
      guard parts.count == 3,
        let date = cal.date(from: DateComponents(year: parts[2], month: parts[0], day: parts[1]))
      else { return nil }
      return Row(date: date, description: f[s], merchant: f[m], type: f[t], amount: amount)
    }
  }
}

extension Plan {
  // Import a file export. Payments are not purchases, and rows from before
  // the opening balance are already counted, so both are left out.
  @discardableResult mutating func importAppleCard(_ csv: String = AppleCard.sample) -> [FeedNote] {
    let rows = AppleCard.parse(csv)
    var notes = [FeedNote]()
    var added = 0
    var repeats = 0
    for row in rows.sorted(by: { $0.amount > $1.amount }) {
      if row.type.lowercased() == "payment" {
        notes.append(
          FeedNote(
            kind: .skipped, title: "Payment left out · \((-row.amount).usd)",
            detail: "A card payment moves checking once. It is never a second purchase."))
      } else if row.date < snapshot {
        notes.append(
          FeedNote(
            kind: .skipped, title: "Before opening balance · \(row.merchant)",
            detail:
              "\(row.amount.usd) on \(row.date.brief) is already inside the \(snapshot.brief) opening balance."
          ))
      } else {
        let note = ingest(
          BankTxn(id: row.id, card: .apple, merchant: row.merchant, amount: row.amount, date: row.date),
          source: .appleCard)
        if note.kind == .duplicate { repeats += 1 } else { added += 1 }
        notes.append(note)
      }
    }
    feed.imports += 1
    if let i = feed.connections.firstIndex(where: { $0.card == .apple }) {
      feed.connections[i].minutes = 0
    }
    let summary = FeedNote(
      kind: .info, title: "Apple Card sample imported",
      detail: rows.isEmpty
        ? "No rows were found in the file."
        : "\(added) new, \(repeats) already imported, \(rows.count - added - repeats) left out.")
    notes.insert(summary, at: 0)
    feed.log.insert(contentsOf: notes, at: 0)
    return notes
  }
}
