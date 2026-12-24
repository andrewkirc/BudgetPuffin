// SPDX-License-Identifier: MPL-2.0
import Foundation

enum BankDestination: Hashable, Codable {
  case checking
  case card(Card)

  func name(in plan: Plan) -> String {
    switch self {
    case .checking: "Checking"
    case .card(let card): plan.cardName(card)
    }
  }
}

struct BankAccount: Identifiable, Codable, Equatable {
  let id: String
  let name: String
  let currency: String
  let balance: Int
  let available: Int?
  let updated: Date
  // Only normalized hints survive decoding. Older plans have no hint.
  enum Kind: String, Codable {
    case checking, savings, investment, loan, creditCard, unsupported
  }
  var reportedKind: Kind?
  var institution: String?
  var issue: String?
  var observedPending = false
  // Contiguous range queried successfully, independent of the issuer's balance timestamp.
  var since: Date?
  var through: Date?
  // What an investment account holds, when the bank lists it. Never added to the balance.
  var holdings: [BankHolding]?
  // What usually goes into a loan each month, from the loan's own entries.
  var loanPayment: Int?
}

struct BankHolding: Codable, Equatable {
  let symbol: String
  let name: String
  let shares: Double?
  let value: Int
  var listed: Date?  // When the bank last put this list together.
}

struct BankTransaction: Identifiable, Codable, Equatable {
  let id: String
  let account: String
  let date: Date
  let name: String
  let amount: Int  // Positive is money into the account, including credits to cards.
  let pending: Bool
  var payment = false
  // What the bank feed calls the other side, and its note. Older saved entries have neither.
  var payee: String?
  var memo: String?

  static let statement = "apple-csv"
  var source: String { account == Self.statement ? "Apple Card CSV" : "SimpleFIN" }
}

struct BankRecord: Identifiable, Codable, Equatable {
  enum Status: Codable, Equatable {
    case review
    case charge(UUID)
    case payment(UUID)
    case ignored, superseded, expired, awaitingCredit, checking
  }
  var transaction: BankTransaction
  let destination: BankDestination
  var status: Status = .review
  var missingSince: Date?
  var arrived: Date?  // The refresh that first listed it. Older saves don't have it.
  // Nil is an explicit personal allocation, including when a rule is added later.
  var splitAtArrival: Split?
  var splitIdentities: [Int: UUID]?
  // True when the app settled this without asking. Activity lists these so they can be changed.
  var decided: Bool?
  // True once someone takes a decision back. The app never decides it again.
  var asked: Bool?
  // The other half of a purchase the shop cancelled before it was final.
  var cancels: String?
  // The hold whose purchase this entry took over. Older saves don't have it.
  var replaces: String?
  var id: String { transaction.id }
  var chargeID: UUID? {
    if case .charge(let id) = status { return id }
    return nil
  }
}

struct CheckingMatch: Codable, Equatable {
  var scheduleID: UUID
  var date: Date
  var key: String { CashSchedule.key(scheduleID: scheduleID, date: date) }
}

enum BankPreference: String, Codable {
  case skip, savings, investment
}

struct BankFeed: Codable, Equatable {
  var id = UUID()
  var linked = false
  var automatic = true
  var needsToken = false
  var issue: String?
  var lastSync: Date?
  var statementDate: Date?
  var statementCard: Card?
  var attempts = [Date]()
  var accounts = [BankAccount]()
  var mapping = [String: BankDestination]()
  // This survives disconnect alongside the records. Older saved feeds have no
  // explicit lower bound, so use their earliest successful query if available.
  private var importStarts: [String: Date]? = [:]
  var records = [String: BankRecord]()
  // Card activity from before the first import, and the first day it covers for each card
  // and for checking.
  private(set) var earlier: [String: EarlierRow]?
  private var earlierSince: [Card: Date]?
  var checkingMatches = [String: CheckingMatch]()
  // Loan accounts the user chose during setup. They are never mapped, so their
  // balances and rows never reach checking, cards or spending. Setup only uses
  // their history to recognize repayments and draws. Optional for older saves.
  private var loanAccounts: Set<String>? = []
  var loans: Set<String> { (loanAccounts ?? []).subtracting(mapping.keys) }
  mutating func setLoans(_ ids: Set<String>) {
    loanAccounts = ids.subtracting(mapping.keys)
    for id in ids { savedPreferences?[id] = nil }
  }

  // Missing on older feeds. Keep scoped IDs across temporary discovery gaps.
  private var savedPreferences: [String: BankPreference]?
  var preferences: [String: BankPreference] {
    let payments = loans
    return (savedPreferences ?? [:]).filter { mapping[$0.key] == nil && !payments.contains($0.key) }
  }

  mutating func setPreferences(_ values: [String: BankPreference]) {
    let payments = loans
    savedPreferences = values.filter { mapping[$0.key] == nil && !payments.contains($0.key) }
  }

  // Everything a bank refresh can change without the person editing anything.
  struct RefreshStamp: Equatable {
    let id: UUID
    let attempts: Int
    let needsToken: Bool
    let issue: String?
    let lastSync: Date?
    let records: Int
    let accounts: [String]
  }
  var refreshStamp: RefreshStamp {
    RefreshStamp(
      id: id, attempts: attempts.count, needsToken: needsToken, issue: issue, lastSync: lastSync,
      records: records.count,
      accounts: accounts.map {
        "\($0.id)|\($0.balance)|\($0.available ?? 0)|\($0.updated)|\($0.issue ?? "")"
      })
  }

  var checkingLinked: Bool { linked && mapping.values.contains(.checking) }
  // Several checking accounts count as one checking balance.
  var checkingIDs: Set<String> { Set(mapping.filter { $0.value == .checking }.keys) }
  var linkedChecking: [BankAccount] {
    guard linked else { return [] }
    return accounts.filter { mapping[$0.id] == .checking }
  }
  // Available balance counts only when every linked checking account reports
  // one. Mixing available and posted balances would count holds twice.
  var checkingAvailable: Int? {
    let rows = linkedChecking
    guard !rows.isEmpty else { return nil }
    var total = 0
    for row in rows {
      guard let available = row.available else { return nil }
      total += available
    }
    return total
  }
  // The accounts that made up checking when the bank was disconnected. Older saves
  // have no value, so every account with checking history counts there.
  private(set) var lastChecking: Set<String>?
  // Scheduled card payments the cards already had by then. That balance leaves them out.
  private(set) var cardBills: [ClearedCash]?
  // The accounts whose transfers stay inside the checking balance.
  var checkingPool: Set<String> {
    if checkingLinked { return checkingIDs }
    if let lastChecking { return lastChecking }
    return Set(records.values.filter { $0.destination == .checking }.map(\.transaction.account))
  }
  var linkedCards: Set<Card> {
    guard linked else { return [] }
    return Set(
      mapping.values.compactMap {
        if case .card(let card) = $0 { return card }
        return nil
      })
  }
  func account(for target: BankDestination) -> BankAccount? {
    guard linked else { return nil }
    return accounts.first { mapping[$0.id] == target }
  }
  var reviewCount: Int { records.values.filter { $0.status == .review }.count }
  var protectedMembers: Set<Int> {
    records.values.reduce(into: Set<Int>()) { result, record in
      if record.status == .review || record.status == .awaitingCredit,
        let split = record.splitAtArrival
      {
        result.formUnion(split.people)
      }
    }
  }
  fileprivate func importStart(for id: String, period: Date) -> Date {
    let saved = importStarts?[id] ?? accounts.first(where: { $0.id == id })?.since
    return min(saved ?? period, period)
  }

  // Always in one order. A restart can read a dictionary in another.
  var earlierInOrder: [(id: String, row: EarlierRow)] {
    (earlier ?? [:]).map { (id: $0.key, row: $0.value) }
      .sorted { ($0.row.date, $0.id) < ($1.row.date, $1.id) }
  }

  // The first day of activity any account in use keeps. What was pending then can post for an
  // earlier day.
  func firstDay(period: Date) -> Date {
    let open = records.values.filter {
      $0.transaction.pending && mapping[$0.transaction.account] == $0.destination
        && ![.ignored, .superseded, .expired].contains($0.status)
    }.map(\.transaction.date)
    return (open + mapping.keys.map { importStart(for: $0, period: period) }).min() ?? period
  }

  // The first day whose card rows are all here. Nil until the card's first refresh.
  func knownSince(_ card: Card) -> Date? {
    guard let account = account(for: .card(card)), let since = account.since else { return nil }
    let start = max(since, importStarts?[account.id] ?? since)
    return min(start, earlierSince?[card] ?? start)
  }

  // Keep what a card's next payment depends on, and no names. `replied` is what the bank sent,
  // because a first setup hasn't saved any accounts yet. `since` is the first day asked for.
  mutating func keepEarlier(
    _ rows: [BankTransaction], from replied: [BankAccount], since: Date?, period: Date, today: Date
  ) {
    var named = self
    named.accounts = replied
    let payer = CardPayer(named)
    let banks = Dictionary(replied.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
    let recent = rows.filter {
      !$0.pending && $0.amount != 0 && records[$0.id] == nil && mapping[$0.account] != nil
        && $0.date < importStart(for: $0.account, period: period)
    }
    let read = Set(replied.filter { $0.issue == nil }.map(\.id))
    // What this reply covers from its first day on. Checking is one balance, so it needs every
    // account.
    var covered = Set<Card>()
    for (id, target) in mapping {
      guard let since, since < importStart(for: id, period: period) else { continue }
      if case .card(let card) = target {
        if read.contains(id) { covered.insert(card) }
      } else if checkingIDs.isSubset(of: read) {
        covered.insert(.checking)
      }
    }
    let sent = Dictionary(grouping: rows, by: \.amount)
    func isSent(_ row: EarlierRow) -> Bool {
      let target = row.card.map(BankDestination.card) ?? .checking
      return (sent[row.amount] ?? []).contains {
        $0.date == row.date && mapping[$0.account] == target
      }
    }
    var kept = [String: EarlierRow]()
    // A period that starts earlier turns some of these into activity.
    for (id, row) in earlier ?? [:] where records[id] == nil {
      let card = row.card ?? .checking
      if let since, covered.contains(card), row.date >= since,
        earlierSince?[card].map({ row.date >= $0 }) != true
      {
        // Connecting again can give the same rows new IDs. What the bank sends now replaces
        // them. An account that isn't used any more can't send its payments again.
        guard row.card == nil || row.payment, !isSent(row) else { continue }
        kept[id] = row
        if row.payment { kept[id]?.former = true }
      } else {
        kept[id] = row
      }
    }
    // When each card got its payments, by amount.
    var paid = [Int: [Date]]()
    func note(_ row: BankTransaction) { paid[row.amount, default: []].append(row.date) }
    for row in kept.values where row.payment { paid[row.amount, default: []].append(row.date) }
    func pays(_ row: BankTransaction) -> Bool {
      guard row.amount > 0, case .card = mapping[row.account] else { return false }
      return row.cardCredit(at: banks[row.account] ?? "") == .payment
    }
    for row in rows where !row.pending && pays(row) { note(row) }
    for record in records.values where !record.transaction.pending {
      var isPayment = pays(record.transaction)
      if case .payment = record.status { isPayment = true }
      if isPayment { note(record.transaction) }
    }
    for row in recent {
      guard case .card(let card) = mapping[row.account] else { continue }
      let payment = pays(row)
      let old = kept[row.id]
      kept[row.id] = EarlierRow(
        date: row.date, amount: row.amount, card: card, payment: payment,
        id: payment ? old?.id ?? UUID() : nil, elsewhere: old?.elsewhere)
    }
    let known = Dictionary(
      (earlier ?? [:]).values.compactMap { row in
        row.pays.flatMap { $0.isEmpty ? nil : ("\(row.amount) \(row.date)", $0) }
      }, uniquingKeysWith: { $0 == $1 ? $0 : [] })
    for row in recent where mapping[row.account] == .checking && row.amount < 0 {
      let cards = payer.cards(paidBy: row)
      // Some banks only write "ACH withdrawal". The amount and day can still say what it paid.
      let near = (paid[-row.amount] ?? []).contains {
        abs($0.timeIntervalSince(row.date)) <= Double(CardCash.patience) * 86400
      }
      guard !cards.isEmpty || near, !namesLoan(row.text) else { continue }
      kept[row.id] = EarlierRow(
        date: row.date, amount: row.amount,
        pays: cards.isEmpty && !CardPayer.paysSomeCard(row) ? nil : cards)
      // It names a bank the card has moved away from. It's still that card's payment.
      if cards.isEmpty, let old = known["\(row.amount) \(row.date)"], !old.isEmpty {
        kept[row.id]?.pays = old
        kept[row.id]?.former = true
      }
    }
    // Two monthly payments and what was bought before them reach back almost four months.
    let first = today.plus(-120)
    kept = kept.filter { $0.value.date >= first }
    earlier = kept.isEmpty ? nil : kept
    if let since {
      for card in covered {
        earlierSince = (earlierSince ?? [:]).merging([card: since]) { min($0, $1) }
      }
    }
    // It covers no more than what was kept.
    earlierSince = earlierSince?.mapValues { max($0, first) }
  }

  mutating func paidElsewhere(_ id: UUID) {
    guard let key = earlier?.first(where: { $0.value.id == id })?.key else { return }
    earlier?[key]?.elsewhere = true
  }

  // Days saved with the feed, for a backup to check.
  var savedStarts: [Date] {
    Array((importStarts ?? [:]).values) + Array((earlierSince ?? [:]).values)
  }

  // The first day every checking account's card payments are here.
  var checkingSince: Date? {
    let rows = linkedChecking
    let starts = rows.compactMap { account in
      account.since.map { max($0, importStarts?[account.id] ?? $0) }
    }
    guard starts.count == rows.count, let start = starts.max() else { return nil }
    return min(start, earlierSince?[.checking] ?? start)
  }

  fileprivate mutating func rememberChecking(_ ids: Set<String>, paid bills: [ClearedCash]) {
    lastChecking = ids
    cardBills = bills.isEmpty ? nil : bills
  }
  fileprivate mutating func rememberStart(for id: String, period: Date) {
    let start = importStart(for: id, period: period)
    if importStarts == nil { importStarts = [:] }
    importStarts?[id] = start
  }
  var reviews: [BankRecord] {
    records.values.filter { $0.status == .review }
      .sorted { ($0.transaction.date, $0.id) < ($1.transaction.date, $1.id) }
  }
  var skippedEntries: [BankRecord] {
    records.values.filter { $0.status == .ignored }
      .sorted { ($0.transaction.date, $0.id) > ($1.transaction.date, $1.id) }
  }
  var checkingTransactions: [BankTransaction] {
    records.values.filter { $0.status == .checking }.map(\.transaction)
      // Entries from the same day keep their order from one launch to the next.
      .sorted { ($0.date, $0.id) > ($1.date, $1.id) }
  }

  mutating func disconnect() {
    linked = false
    needsToken = false
    lastSync = nil
    issue = nil
    mapping.removeAll()
    accounts.removeAll()
    // Nobody knows what happens until the next connection.
    earlierSince = nil
    loanAccounts = []
    savedPreferences = nil
  }

  mutating func setMapping(_ proposed: [String: BankDestination]) -> Bool {
    // Each card has one account. Any number of accounts can be checking.
    let cards = proposed.values.filter { $0 != .checking }
    guard linked, Set(cards).count == cards.count else { return false }
    for (id, target) in proposed where mapping[id] != target {
      guard accounts.contains(where: { $0.id == id && $0.currency == "USD" && $0.issue == nil })
      else { return false }
      // Existing purchases keep their original card and allocation after disconnect.
      if records.values.contains(where: {
        $0.transaction.account == id && $0.destination != target && $0.status != .ignored
      }) {
        return false
      }
    }
    for i in accounts.indices where mapping[accounts[i].id] != proposed[accounts[i].id] {
      accounts[i].since = nil
      accounts[i].through = nil
    }
    // What came before the first import belongs to the account it's from, not to the card. Its
    // payments still explain what left checking.
    for target in Set(mapping.values) {
      let old = Set(mapping.filter { $0.value == target }.keys)
      let new = Set(proposed.filter { $0.value == target }.keys)
      guard old != new else { continue }
      var card = Card.checking
      if case .card(let linked) = target { card = linked }
      earlierSince?[card] = nil
      guard card != .checking, !new.isEmpty, !old.isSubset(of: new) else { continue }
      earlier = earlier?.compactMapValues { row in
        var row = row
        if row.card == card {
          guard row.payment else { return nil }
          row.former = true
        } else if row.pays == [card] {
          row.former = true
        }
        return row
      }
    }
    mapping = proposed
    loanAccounts?.subtract(proposed.keys)
    for id in proposed.keys { savedPreferences?[id] = nil }
    return true
  }

  static let requestLimit = 24

  func canRefresh(automatically: Bool, now: Date) -> Bool {
    guard linked, !needsToken, !automatically || (automatic && !mapping.isEmpty) else {
      return false
    }
    guard !automatically || attempts.last.map({ now.timeIntervalSince($0) >= 6 * 3600 }) != false
    else { return false }
    return attempts.filter { now.timeIntervalSince($0) < 86400 }.count < Self.requestLimit
  }

  // Each request spans fewer than 45 days, including daylight saving changes.
  // Always refresh recent activity first, then fill older gaps newest to oldest.
  func window(start: Date, now: Date, history: Bool = false) -> DateInterval? {
    let active = accounts.filter { mapping[$0.id] != nil }
    guard let start = active.map({ importStart(for: $0.id, period: start) }).min() else {
      return nil
    }
    if history {
      guard
        let edge = active.filter({ $0.issue == nil }).compactMap(\.since)
          .filter({ $0 > start }).max()
      else { return nil }
      return DateInterval(start: max(start, edge.plus(-39)), end: min(now, edge.plus(5)))
    }
    let earliestHold =
      records.values.filter {
        $0.transaction.pending && mapping[$0.transaction.account] != nil
          && ([.checking, .review, .awaitingCredit].contains($0.status) || $0.chargeID != nil)
      }.map(\.transaction.date).min() ?? now
    let cursor = active.map { $0.through ?? start }.min() ?? start
    let from = min(cursor.plus(-5), earliestHold, now.plus(-5))
    return DateInterval(start: max(now.plus(-44), from), end: now)
  }
}

struct BankBatch {
  var accounts: [BankAccount]
  var transactions: [BankTransaction]
  var issue: String?
}

extension Plan {
  // Discovery gets balances only. No imported value changes a budget before mapping.
  mutating func receiveBank(_ batch: BankBatch, window: DateInterval?, now: Date) {
    guard !isDemo, feed.linked else { return }
    let existing = Dictionary(uniqueKeysWithValues: feed.accounts.map { ($0.id, $0) })
    let grouped = Dictionary(grouping: batch.transactions, by: \.account)
    var updated = [BankAccount]()
    var checkingSynced = false
    for var account in batch.accounts {
      let old = existing[account.id]
      if let old {
        if feed.mapping[account.id] != nil && account.currency != old.currency {
          account.issue = "Account currency changed. Review the mapping before importing."
        }
        if account.updated < old.updated && account.issue == nil {
          account.issue = "Older balance received. Keeping the last update."
        }
        if let issue = account.issue {
          account = old
          account.issue = issue
        }
        account.since = old.since
        account.through = old.through
        account.observedPending = old.observedPending
        // Nil means this reply left them out, not that there are none.
        account.holdings = account.holdings ?? old.holdings
        account.loanPayment = old.loanPayment
      }
      if let window, let target = feed.mapping[account.id], account.issue == nil,
        account.currency == "USD"
      {
        feed.rememberStart(for: account.id, period: periodStart)
        let rows = grouped[account.id] ?? []
        account.observedPending = account.observedPending || rows.contains(where: \.pending)
        if let through = account.through, through >= window.start, let since = account.since,
          since <= window.end
        {
          account.since = min(since, window.start)
          account.through = max(through, window.end)
        } else {
          account.since = window.start
          account.through = window.end
        }
        switch target {
        case .checking: checkingSynced = true
        case .card(let card): cardBalances[card] = -account.balance
        }
        let known = Set(feed.records.keys)
        receiveTransactions(rows, for: target, matching: false)
        if window.end >= now, account.updated >= now.plus(-2) {
          expireHolds(account: account, rows: rows, known: known, window: window, now: now)
        }
      }
      updated.append(account)
    }
    for var missing in existing.values
    where feed.mapping[missing.id] != nil
      && !updated.contains(where: { $0.id == missing.id })
    {
      missing.issue = "Account missing. Check access in SimpleFIN."
      updated.append(missing)
    }
    feed.accounts = updated
    if let window {
      feed.keepEarlier(
        batch.transactions.filter { row in updated.contains { $0.id == row.account && $0.issue == nil } },
        from: updated,
        since: window.end >= periodStart ? window.start : nil, period: periodStart, today: today)
      settleReviews()
    }
    feed.noteLoanPayments(batch.transactions)
    if checkingSynced {
      totalLinkedChecking()
      // Wait for the whole update. A hold can go missing as it posts under a new ID.
      matchBankEntries()
    }
    feed.issue = batch.issue ?? updated.first(where: { $0.issue != nil })?.issue
    if window != nil
      && updated.contains(where: {
        feed.mapping[$0.id] != nil && $0.issue == nil
      })
    {
      feed.lastSync = now
    }
  }

  // The checking balance is the sum of every linked checking account's latest
  // reported balance, dated by the oldest of those reports. An account with a
  // problem keeps its last good balance until it updates.
  fileprivate mutating func totalLinkedChecking() {
    let rows = feed.linkedChecking
    guard let oldest = rows.map(\.updated).min() else { return }
    checking = rows.reduce(0) { $0 + $1.balance }
    checkingDate = cal.startOfDay(for: oldest)
  }

  mutating func receiveTransactions(
    _ rows: [BankTransaction], for target: BankDestination, matching: Bool = true
  ) {
    guard !isDemo else { return }
    let planned = bookings
    for row in rows.sorted(by: { $0.date < $1.date }) where row.amount != 0 && row.date <= today {
      if var record = feed.records[row.id] {
        guard record.destination == target else { continue }
        let old = record.transaction
        guard old.pending || !row.pending else { continue }  // Never regress a posted charge.
        record.missingSince = nil
        record.transaction = row
        if record.status == .awaitingCredit && !row.pending {
          record.status = .review
        }
        if record.status == .expired && !row.pending {
          record.status = target == .checking ? .checking : .review
          if let other = record.cancels {
            separateHold(other, listed: rows.contains { $0.id == other })
          }
          record.cancels = nil
        }
        // A replaced hold that posts after all is a real entry of its own.
        if target == .checking && record.status == .superseded && !row.pending {
          record.status = .checking
        }
        if let id = record.chargeID, let index = charges.firstIndex(where: { $0.id == id }),
          old.pending != row.pending || old.amount != row.amount
        {
          if row.amount < 0 && canItemize(charges[index]) {
            if !row.pending || (charges[index].pending && charges[index].amount == -old.amount) {
              charges[index].post(-row.amount)
              charges[index].pending = row.pending
            }
          } else if old.amount != row.amount, !correct(id, to: row) {
            // Avoid silently changing a linked refund or crossing from debit to credit.
            record.status = .review
          }
        }
        if case .payment(let id) = record.status, old.amount != row.amount,
          let index = payments.firstIndex(where: { $0.id == id })
        {
          if row.amount > 0 {
            payments[index].amount = row.amount
          } else {
            removePayment(of: record)
            record.status = .review
          }
        }
        // It's waiting for an answer again, so the app didn't sort it, and it replaces nothing.
        if record.status == .review {
          record.decided = nil
          record.replaces = nil
        }
        feed.records[row.id] = record
        guard target == .checking, old.amount != row.amount else { continue }
        // A tip or final total can change a purchase the bank first reported as pending. When
        // the money really came in, it wasn't a purchase at all.
        if let bought = charges.first(where: {
          $0.bankEntry == row.id && ($0.amount == -old.amount || row.amount > 0)
        }) {
          _ = correct(bought.id, to: row)
        }
        // A payment between people is still the same payment.
        if let index = settlements.firstIndex(where: { $0.bankEntry == row.id }) {
          settlements[index].post(row.amount)
        }
        continue
      }
      var record = BankRecord(transaction: row, destination: target)
      // An issuer can first report a purchase after the budget rolls over.
      // Keep late activity for household and checking history. Only the
      // original import boundary excludes overlap from before the first sync.
      if row.account != BankTransaction.statement
        && row.date < feed.importStart(for: row.account, period: periodStart)
      {
        // What isn't final yet still has to be paid.
        guard row.pending || bankMatches(record).contains(where: \.pending) else { continue }
      }
      switch target {
      case .checking:
        record.status = .checking
      case .card(let card):
        if !row.payment, let split = cardSplits[card] {
          record.splitAtArrival = split
          record.splitIdentities = Dictionary(
            uniqueKeysWithValues:
              members.filter { split.people.contains($0.id) }.map { ($0.id, $0.sharingID) })
        }
        if row.pending && row.amount > 0 {
          record.status = .awaitingCredit
        } else if row.amount < 0 && bankMatches(record).isEmpty
          && !hasBankReserve(record, in: planned)
        {
          record.status = .charge(addBankCharge(record, card: card))
        }
      }
      feed.records[row.id] = record
    }
    if matching {
      settleReviews()
      if target == .checking { matchBankEntries() }
    }
  }

  // The bank corrected an entry that was already sorted. What it made here follows the new
  // amount. False means someone has to sort it again, and the old amount no longer counts.
  private mutating func correct(_ id: UUID, to row: BankTransaction) -> Bool {
    guard let charge = charges.first(where: { $0.id == id }) else { return true }
    // A full refund gives back exactly what was paid, so it can't stay as it is.
    let refund = charges.first { $0.reversalOf == id }
    let entries = feed.records.values.filter { $0.chargeID == refund?.id && refund != nil }
    if let refund { removeActivity(refund.id) }
    for entry in entries {
      feed.records[entry.id]?.status = .review
      feed.records[entry.id]?.decided = nil
      feed.records[entry.id]?.replaces = nil
    }
    guard charge.reversalOf == nil, (charge.amount > 0) == (row.amount < 0),
      let index = charges.firstIndex(where: { $0.id == id })
    else {
      removeActivity(id)
      return false
    }
    charges[index].post(-row.amount)
    // One you recorded yourself means all of it came back.
    if let refund, entries.isEmpty, self.refund(id) {
      charges[0].id = refund.id
      charges[0].purchaseDate = refund.purchaseDate
      charges[0].source = refund.source
    }
    return true
  }

  // One entered by hand stays, and so does one another entry shows too.
  mutating func removePayment(of record: BankRecord) {
    let shared = feed.records.values.contains { $0.id != record.id && $0.status == record.status }
    guard case .payment(let id) = record.status, !shared else { return }
    payments.removeAll { $0.id == id && $0.source == record.transaction.source }
  }

  private mutating func addBankCharge(_ record: BankRecord, card: Card, reserve: String? = nil)
    -> UUID
  {
    let row = record.transaction
    var charge = newCharge(
      on: card, name: row.purchaseName, amount: -row.amount, pending: row.pending, match: reserve)
    charge.cardShare = record.splitAtArrival
    charge.purchaseDate = row.date
    charge.source = row.source
    charges.insert(charge, at: 0)
    return charge.id
  }

  private func hasBankReserve(_ record: BankRecord, in planned: [Booking]) -> Bool {
    !plannedMatches(record.transaction, in: planned).isEmpty
  }

  // Planned purchases this could be, nearest first. The same shop, or else the same amount
  // when nobody knows which shop the plan meant.
  func plannedMatches(_ row: BankTransaction, in planned: [Booking]) -> [(booking: Booking, named: Bool)] {
    planned.compactMap { booking -> (booking: Booking, named: Bool)? in
      guard booking.amount > 0, abs(booking.date.timeIntervalSince(row.date)) < 8 * 86400 else { return nil }
      if row.isFrom(booking.name) || booking.merchant == row.merchant {
        // The same shop can also sell something else that day, for a very different amount.
        return isSimilar(booking.amount, row.amount) ? (booking, true) : nil
      }
      return booking.amount == -row.amount && booking.merchant == nil ? (booking, false) : nil
    }.sorted {
      (abs($0.booking.date.timeIntervalSince(row.date)), abs($0.booking.amount + row.amount), $0.booking.date)
        < (abs($1.booking.date.timeIntervalSince(row.date)), abs($1.booking.amount + row.amount), $1.booking.date)
    }
  }

  // The bank lists both, so the same price is only a coincidence.
  private func isApart(_ other: BankRecord, from row: BankTransaction) -> Bool {
    let entry = other.transaction
    guard other.id != row.id, entry.account == row.account, entry.amount < 0 else { return false }
    if entry.pending { return row.pending && other.missingSince == nil }
    // Something bought on a later day isn't an old purchase that's still pending.
    return !row.pending || row.date > entry.date
  }

  // A new bank ID is never enough to replace a manual charge or a different hold.
  func bankMatches(_ record: BankRecord, _ facts: ReviewFacts? = nil) -> [Charge] {
    guard case .card(let card) = record.destination else { return [] }
    let row = record.transaction
    let facts = facts ?? ReviewFacts(self)
    return facts.charges(for: row.amount).filter {
      guard $0.card == card,
        row.amount > 0 || facts.entries[$0.id]?.contains(where: { isApart($0, from: row) }) != true
      else { return false }
      if row.amount > 0 {
        return $0.amount == -row.amount
          || ($0.amount == row.amount && !$0.pending && facts.canItemize($0))
      }
      guard $0.amount > 0, abs($0.purchaseDate.timeIntervalSince(row.date)) < 15 * 86400 else {
        return false
      }
      if $0.amount == -row.amount { return true }
      guard $0.pending || $0.source == nil, facts.canItemize($0) else { return false }
      let name = $0.name.trimmingCharacters(in: .whitespacesAndNewlines)
      return [row.name, row.title].contains { text in
        name.localizedCaseInsensitiveCompare(text) == .orderedSame
          || (min(name.count, text.count) >= 4
            && (name.localizedCaseInsensitiveContains(text)
              || text.localizedCaseInsensitiveContains(name)))
      }
    }
  }

  enum BankDecision {
    case add
    case link(UUID)
    case payment(UUID?)
    case ignore
  }

  @discardableResult
  mutating func resolveBank(_ id: String, as decision: BankDecision, reserve: String? = nil) -> Bool
  {
    guard !isDemo, var record = feed.records[id], record.status == .review,
      case .card(let card) = record.destination
    else { return false }
    let row = record.transaction
    if let reserve, row.amount > 0 || !bookings.contains(where: { $0.key == reserve }) {
      return false
    }
    switch decision {
    case .ignore: record.status = .ignored
    case .payment(let existing):
      guard row.amount > 0 && !row.pending else { return false }
      if let existing {
        guard
          payments.contains(where: {
            $0.id == existing && $0.card == card && $0.amount == row.amount
          })
        else { return false }
        record.status = .payment(existing)
      } else {
        // Two cards can share a bank. Disconnecting then records a best guess, and this was it.
        let shown = feed.records.values.map(\.status)
        payments.removeAll {
          $0.source != nil && $0.card != card && $0.amount == row.amount && cardBalances[$0.card] != nil
            && abs($0.date.timeIntervalSince(row.date)) <= 7 * 86400 && !shown.contains(.payment($0.id))
        }
        let payment = CardPayment(
          card: card, amount: row.amount, date: row.date, source: row.source)
        payments.append(payment)
        record.status = .payment(payment.id)
      }
    case .add:
      guard row.amount < 0 || !row.pending else { return false }
      // A skipped or expired review can be reopened after a member left.
      // Never charge a new person who happens to have the same numeric ID.
      if let split = record.splitAtArrival {
        guard
          split.people.allSatisfy({ id in
            members.contains { $0.id == id && $0.sharingID == record.splitIdentities?[id] }
          })
        else { return false }
      }
      record.status = .charge(addBankCharge(record, card: card, reserve: reserve))
    case .link(let existing):
      guard let index = charges.firstIndex(where: { $0.id == existing }),
        bankMatches(record).contains(where: { $0.id == existing })
      else { return false }
      if row.amount > 0 && charges[index].amount > 0 {
        guard !row.pending, refund(existing) else { return false }
        charges[0].source = row.source
        charges[0].purchaseDate = row.date
        record.status = .charge(charges[0].id)
      } else {
        let prior = feed.records.values.filter { $0.chargeID == existing }
        // A local "posted" entry is just an estimate on a linked card. Keep
        // it in the payment forecast until the bank confirms the posting.
        if row.pending && (prior.contains { !$0.transaction.pending } || hasRefund(charges[index]))
        {
          record.status = .superseded
          break
        }
        if row.pending {
          charges[index].pending = true
        } else if row.amount < 0 && canItemize(charges[index]) {
          charges[index].post(-row.amount)
        }
        for old in prior where old.transaction.pending {
          feed.records[old.id]?.status = .superseded
          record.replaces = old.id
        }
        if charges[index].match == nil { charges[index].match = reserve }
        charges[index].source = row.source
        record.status = .charge(existing)
      }
    }
    record.decided = nil
    feed.records[id] = record
    return true
  }

  private mutating func expireHolds(
    account: BankAccount, rows: [BankTransaction], known: Set<String>, window: DateInterval,
    now: Date
  ) {
    let present = Set(rows.map(\.id))
    for id in present.subtracting(known) { feed.records[id]?.arrived = now }
    let unresolved = Set(feed.reviews.flatMap { bankMatches($0).map(\.id) })
    followHolds(in: account.id, rows, new: present.subtracting(known))
    for var record in feed.records.values
    where record.transaction.account == account.id
      && record.transaction.pending && !present.contains(record.id)
      && record.status != .ignored && record.status != .superseded && record.status != .expired
      && record.transaction.date >= cal.startOfDay(for: window.start)
    {
      guard let since = record.missingSince else {
        feed.records[record.id]?.missingSince = now
        continue
      }
      guard account.updated >= since.plus(7) else { continue }
      if let id = record.chargeID, let charge = charges.first(where: { $0.id == id }) {
        guard charge.pending, !unresolved.contains(id), charge.items.isEmpty,
          charge.amount == -record.transaction.amount,
          charge.overrideShare == nil,
          [record.transaction.name, record.transaction.purchaseName].contains(charge.name)
        else { continue }
        removeActivity(id)
      }
      record.status = .expired
      feed.records[record.id] = record
      unmatch(record.id)
    }
  }

  // A hold that pays a bill can vanish because it posted under a new ID. Move the match to
  // that entry: same account and merchant, up to ten days later, and not claimed by another
  // payment. An equal amount is the best fit. If several fit as well, the person decides.
  // Any other hold only has to stop counting, so it needs no match.
  private mutating func followHolds(
    in account: String, _ listed: [BankTransaction], new: Set<String>
  ) {
    let present = Set(listed.map(\.id))
    let rows = feed.records.values.filter {
      $0.status == .checking && $0.transaction.account == account
    }.map(\.transaction)
    let gone = rows.filter { $0.pending && !present.contains($0.id) }.sorted { $0.id < $1.id }
    guard !gone.isEmpty else { return }
    let automatic = Dictionary(
      paymentStatus.matches.map { ($0.row, $0.schedule) }, uniquingKeysWith: { first, _ in first })
    let bought = Set(charges.compactMap(\.bankEntry) + settlements.compactMap(\.bankEntry))
    func rank(_ hold: BankTransaction, _ row: BankTransaction) -> Int? {
      let gap = cal.dateComponents(
        [.day], from: cal.startOfDay(for: hold.date), to: cal.startOfDay(for: row.date)).day ?? .max
      guard (-1...10).contains(gap), row.amount.signum() == hold.amount.signum(),
        row.isFrom(hold)
      else { return nil }
      return row.amount == hold.amount ? 0 : 1
    }
    for hold in gone where !bought.contains(hold.id) {
      let match = feed.checkingMatches[hold.id]
      let bill = match?.scheduleID ?? automatic[hold.id]
      let fits = rows.compactMap { row -> (row: BankTransaction, rank: Int)? in
        guard !row.pending, !bought.contains(row.id), feed.checkingMatches[row.id] == nil,
          bill == nil || automatic[row.id] == nil || automatic[row.id] == bill
        else { return nil }
        return rank(hold, row).map { (row, $0) }
      }
      guard let best = fits.map(\.rank).min(), case let choices = fits.filter({ $0.rank == best }),
        choices.count == 1, case let row = choices[0].row, bill != nil || automatic[row.id] != nil,
        !gone.contains(where: { $0.id != hold.id && rank($0, row) ?? .max <= best })
      else { continue }
      if let match { feed.checkingMatches[row.id] = match }
      feed.checkingMatches[hold.id] = nil
      feed.records[hold.id]?.status = .superseded
    }

    // One from before the first import isn't in the records.
    func isPlain(_ row: BankTransaction) -> Bool {
      (feed.records[row.id]?.status ?? .checking) == .checking && !bought.contains(row.id)
        && feed.checkingMatches[row.id] == nil && automatic[row.id] == nil
        && feed.records[row.id]?.replaces == nil
    }
    // The final entry is new, or it was listed beside the hold for a while.
    func arrived(_ row: BankTransaction) -> Date { feed.records[row.id]?.arrived ?? .distantPast }
    var posted = listed.filter { !$0.pending && isPlain($0) }
    for best in 0...1 {
      for hold in gone where isPlain(hold) {
        let fits = posted.indices.filter {
          rank(hold, posted[$0]) == best && isSimilar(hold.amount, posted[$0].amount)
            && (new.contains(posted[$0].id) || best == 0 && arrived(posted[$0]) >= arrived(hold))
        }
        func order(_ i: Int) -> (Int, TimeInterval) {
          (new.contains(posted[i].id) ? 0 : 1, abs(posted[i].date.timeIntervalSince(hold.date)))
        }
        guard let i = fits.min(by: { order($0) < order($1) }) else { continue }
        feed.records[posted.remove(at: i).id]?.replaces = hold.id
        feed.records[hold.id]?.status = .superseded
      }
    }
  }

  func bankOccurrences(for row: BankTransaction) -> [Booking] {
    guard !row.pending else { return [] }
    let taken = Set(feed.checkingMatches.values.map(\.key))
    return schedules.flatMap { schedule in
      schedule.occurrences(
        from: row.date.plus(-14), through: min(forecastEnd, row.date.plus(14))
      ).compactMap { item -> Booking? in
        guard item.amount.signum() == row.amount.signum(),
          !taken.contains(item.key), !skipped.contains(item.key), !cleared.contains(item.key)
        else { return nil }
        return Booking(
          id: schedule.id, date: item.date, name: item.name, amount: item.amount,
          original: item.original)
      }
    }.sorted { abs($0.amount - row.amount) < abs($1.amount - row.amount) }
  }

  // A payment stays paid when someone marked it, or when another entry also pays it.
  private mutating func unmatch(_ id: String) {
    guard let match = feed.checkingMatches.removeValue(forKey: id),
      !cashHistory.contains(where: { $0.id == match.key }),
      !feed.checkingMatches.values.contains(where: { $0.key == match.key })
    else { return }
    cleared.remove(match.key)
    dropKept(match.scheduleID)
  }

  @discardableResult
  mutating func matchChecking(_ id: String, occurrence: Booking?) -> Bool {
    guard !isDemo, let row = feed.records[id], row.status == .checking else { return false }
    if let occurrence {
      guard feed.checkingMatches[id] == nil, !row.transaction.pending,
        bankOccurrences(for: row.transaction).contains(where: { $0.key == occurrence.key }),
        let schedule = schedules.first(where: { $0.id == occurrence.id })
      else { return false }
      for i in charges.indices where charges[i].bankEntry == id { charges[i].bankEntry = nil }
      for i in settlements.indices where settlements[i].bankEntry == id {
        settlements[i].bankEntry = nil
      }
      let match = CheckingMatch(scheduleID: schedule.id, date: occurrence.due)
      cleared.insert(match.key)
      feed.checkingMatches[id] = match
    } else {
      unmatch(id)
    }
    matchBankEntries()
    return true
  }
}

extension Plan {
  // Preserve today's totals when switching from a reported posted balance
  // to the manual opening + activity model. Subsequent manual edits still work.
  @discardableResult
  mutating func mapBank(_ next: [String: BankDestination]) -> Bool {
    let prior = feed.mapping
    let cards = feed.linkedCards
    let checkingWasLinked = feed.checkingLinked
    let waiting =
      unreportedCheckingPurchases
      + charges.filter {
        $0.card == .checking && $0.amount > 0 && bankEntry(for: $0)?.pending == true
          && !hasRefund($0)
      }
    let paybacks =
      unreportedSettlements
      + settlements.filter { $0.amount < 0 && bankEntry(for: $0)?.pending == true }
    let checkingBefore = feed.checkingIDs
    // One side of a card payment can still be missing, and checking can list money that hasn't
    // left yet. After this nobody will report either.
    let open = isDemo ? nil : AutomaticBudget.unfinished(for: self)
    guard !isDemo, feed.setMapping(next) else { return false }
    for id in next.keys { feed.rememberStart(for: id, period: periodStart) }
    for card in cards.subtracting(feed.linkedCards) {
      guard let balance = cardBalances.removeValue(forKey: card) else { continue }
      let early = open?.cards.early.filter { $0.card == card } ?? []
      // Record what checking shows, or its entry there would no longer be a card payment.
      for item in early where item.id == nil {
        payments.append(
          CardPayment(card: card, amount: item.amount, date: item.day, source: item.text?.source))
      }
      manualOpening[card, default: 0] +=
        balance - early.reduce(0) { $0 + $1.amount } - posted(card)
    }
    if checkingWasLinked && !feed.checkingLinked {
      balanceEntered = true  // Zero from the bank is an answer too.
      // Purchases and paybacks the bank hadn't posted yet still have to leave the balance.
      // They leave today, whenever they were made, so editing one later still counts.
      let balance =
        checking - waiting.reduce(0) { $0 + $1.amount } + paybacks.reduce(0) { $0 + $1.amount }
        - (open?.cards.onTheWay.reduce(0) { $0 + $1.amount } ?? 0) + (open?.pending ?? 0)
      feed.rememberChecking(checkingBefore, paid: open?.bills ?? [])
      checkingDate = today
      let held = Set(
        waiting.filter { $0.purchaseDate < today }.map(\.id)
          + paybacks.filter { $0.date < today }.map(\.id))
      for i in charges.indices { charges[i].leftChecking = held.contains(charges[i].id) ? today : nil }
      for i in settlements.indices {
        settlements[i].leftChecking = held.contains(settlements[i].id) ? today : nil
      }
      checking += balance - currentChecking
    }
    // Saving the mapping confirms the preview, even if the history request fails.
    for account in feed.accounts {
      guard let target = next[account.id], prior[account.id] != target,
        case .card(let card) = target
      else { continue }
      cardBalances[card] = -account.balance
    }
    // What was pending at a card's old account never posts to its new one, and a payment
    // checking showed before the old account did never arrives there.
    for record in feed.records.values where record.transaction.pending {
      guard case .card(let card) = record.destination, feed.linkedCards.contains(card),
        let i = charges.firstIndex(where: { $0.id == record.chargeID })
      else { continue }
      charges[i].pending = feed.mapping[record.transaction.account] == record.destination
    }
    for (id, target) in next where prior[id] != target {
      guard case .card(let card) = target,
        case let used = feed.records.values.filter({ $0.destination == target }),
        !used.isEmpty, !used.contains(where: { $0.transaction.account == id })
      else { continue }
      payments.removeAll { payment in
        payment.card == card && payment.source != nil
          && !used.contains { $0.status == .payment(payment.id) }
      }
    }
    // Adding or removing a checking account changes the combined balance.
    // Its saved history can explain what you entered in the meantime.
    if feed.checkingLinked && feed.checkingIDs != checkingBefore {
      totalLinkedChecking()
      matchBankEntries()
    }
    return true
  }

  mutating func unlinkBank() {
    if mapBank([:]) { feed.disconnect() }
  }
}

// Money moved between two checking accounts in the same checking balance is
// neither income, a bill nor spending. Pair equal and opposite rows in
// different accounts of the pool, at most three days apart, when at least one
// side reads like a transfer. With a single checking account nothing is paired.
func checkingTransferIDs(in rows: [BankTransaction], pool: Set<String>) -> Set<String> {
  Set(checkingTransfers(in: rows, pool: pool).pairs.flatMap { [$0.out.id, $0.in.id] })
}

struct CheckingTransferMatches {
  var pairs = [(out: BankTransaction, in: BankTransaction)]()
  var uncertain = Set<String>()
}

func checkingTransfers(in rows: [BankTransaction], pool: Set<String>, reviewing: Bool = false)
  -> CheckingTransferMatches
{
  var result = CheckingTransferMatches()
  guard pool.count > 1 else { return result }
  let inPool = rows.filter { pool.contains($0.account) && $0.amount != 0 && $0.amount != Int.min }
  let outflows = inPool.filter { $0.amount < 0 }
  let amounts = Set(outflows.map { -$0.amount })
  let inflows = Dictionary(
    grouping: inPool.filter { amounts.contains($0.amount) && !isPayrollDescription($0.name) },
    by: \.amount)
  var pairs = [(out: BankTransaction, in: BankTransaction, gap: Int, score: Int)]()
  for out in outflows {
    // Rule out far dates first. A weekly transfer has the same amount for years.
    for inflow in inflows[-out.amount] ?? []
    where inflow.account != out.account
      && abs(inflow.date.timeIntervalSince(out.date)) < 5 * 86400
      && (looksLikeAccountTransfer(out.name) || looksLikeAccountTransfer(inflow.name))
    {
      let gap = abs(cal.dateComponents([.day], from: out.date, to: inflow.date).day ?? .max)
      guard gap <= 3 else { continue }
      // An explicit checking destination distinguishes two otherwise equal transfers.
      let score = [out.name, inflow.name].reduce(0) { score, name in
        let words = name.lowercased().split { !$0.isLetter }
        return score + (words.contains("checking") || words.contains("chk") ? 2 :
          looksLikeAccountTransfer(name) ? 1 : 0)
      }
      pairs.append((out, inflow, gap, score))
    }
  }
  pairs.sort {
    if $0.gap != $1.gap { return $0.gap < $1.gap }
    if $0.score != $1.score { return $0.score > $1.score }
    return ($0.out.date, $0.out.id, $0.in.id) < ($1.out.date, $1.out.id, $1.in.id)
  }
  var paired = Set<String>()
  var remaining = pairs[...]
  while let first = remaining.first {
    let tier = remaining.prefix { $0.gap == first.gap && $0.score == first.score }
    remaining = remaining.dropFirst(tier.count)
    let available = tier.filter { !paired.contains($0.out.id) && !paired.contains($0.in.id) }
    // During setup never use arbitrary IDs to decide which schedule to include.
    var counts = [String: Int]()
    if reviewing {
      for pair in available {
        counts[pair.out.id, default: 0] += 1
        counts[pair.in.id, default: 0] += 1
      }
    }
    for pair in available {
      if counts[pair.out.id, default: 0] > 1 || counts[pair.in.id, default: 0] > 1 {
        result.uncertain.formUnion([pair.out.id, pair.in.id])
      } else if !paired.contains(pair.out.id) && !paired.contains(pair.in.id) {
        result.pairs.append((pair.out, pair.in))
      } else { continue }
      paired.insert(pair.out.id)
      paired.insert(pair.in.id)
    }
  }
  return result
}

func looksLikeAccountTransfer(_ name: String) -> Bool {
  let words = name.lowercased().split { !($0.isLetter || $0.isNumber) }.map(String.init)
  if !Set(words).isDisjoint(with: ["transfer", "transfers", "xfer", "trnsfr", "sweep"]) {
    return true
  }
  let text = " " + words.joined(separator: " ") + " "
  return [" to checking ", " from checking ", " to chk ", " from chk "].contains {
    text.contains($0)
  }
}

// Services people use to pay each other are more likely a payback than a purchase.
func usesPaymentApp(_ name: String) -> Bool {
  let text = name.lowercased().filter { $0.isLetter }
  return ["zelle", "venmo", "paypal", "cashapp", "applecash"].contains { text.contains($0) }
}

// A purchase entered as paid from checking and the bank's entry for it are one
// purchase. Remember the pair instead of guessing again on every calculation,
// so later edits, disconnecting and backups never split it in two.
extension Plan {
  private func days(from date: Date, to row: BankTransaction) -> Int {
    cal.dateComponents(
      [.day], from: cal.startOfDay(for: date), to: cal.startOfDay(for: row.date)
    ).day ?? 0
  }

  func bankEntry(for charge: Charge) -> BankTransaction? {
    guard charge.card == .checking, let id = charge.bankEntry, let record = feed.records[id],
      record.status == .checking
    else { return nil }
    return record.transaction
  }

  // Bank entries nothing explains yet. Moves between checking accounts and card
  // payments are never purchases or paybacks. An entry belongs to one of them at most.
  func openEntries(except id: UUID? = nil) -> [BankTransaction] {
    let taken = Set(
      charges.filter { $0.id != id }.compactMap(\.bankEntry)
        + settlements.filter { $0.id != id }.compactMap(\.bankEntry))
    let rows = feed.records.values.filter {
      $0.status == .checking && feed.checkingMatches[$0.id] == nil
    }.map(\.transaction)
    let transfers = checkingTransferIDs(in: rows, pool: feed.checkingPool)
    return rows.filter {
      $0.amount != Int.min && !$0.payment && !taken.contains($0.id) && !transfers.contains($0.id)
    }
  }

  // Checking debits that nothing else explains, nearest first. The current match leads.
  func bankEntryChoices(for charge: Charge) -> [BankTransaction] {
    let current = bankEntry(for: charge)
    let others = openEntries(except: charge.id).filter {
      $0.amount < 0 && $0.id != current?.id && abs(days(from: charge.purchaseDate, to: $0)) <= 14
    }.sorted {
      (abs(-$0.amount - charge.amount), abs(days(from: charge.purchaseDate, to: $0)), $0.id)
        < (abs(-$1.amount - charge.amount), abs(days(from: charge.purchaseDate, to: $1)), $1.id)
    }
    return (current.map { [$0] } ?? []) + others
  }

  // A new date can leave the old match behind. The bank can't already have a purchase
  // from a later day.
  func keepsBankEntry(_ charge: Charge) -> Bool {
    guard let row = bankEntry(for: charge) else { return true }
    return charge.purchaseDate < today.plus(1) && abs(days(from: charge.purchaseDate, to: row)) <= 14
  }

  // A payment has no tip, so its entry has to be for the same amount.
  func keepsBankEntry(_ payment: Settlement) -> Bool {
    guard payment.reachesBank else { return false }
    guard let row = bankEntry(for: payment) else { return true }
    return row.amount == payment.amount && abs(days(from: payment.date, to: row)) <= 14
  }

  // A hold the bank dropped from its list, often because it posted under a new ID.
  private func vanished(_ row: BankTransaction) -> Bool {
    row.pending && feed.records[row.id]?.missingSince != nil
  }

  func paysCard(_ row: BankTransaction) -> Bool { cardPaid(by: row) != nil }

  private func cardPaid(by row: BankTransaction) -> Card? {
    guard row.amount < 0 else { return nil }
    let recorded = payments.filter { $0.amount == -row.amount && near($0.date, row) }.min {
      abs($0.date.timeIntervalSince(row.date)) < abs($1.date.timeIntervalSince(row.date))
    }
    if let recorded { return recorded.card }
    // The card's side of a payment that hasn't been reviewed yet.
    let waiting = feed.records.values.filter {
      $0.destination != .checking && $0.transaction.amount == -row.amount
        && ($0.status == .review || $0.status == .awaitingCredit)
        && near($0.transaction.date, row)
    }.min { $0.id < $1.id }
    guard case .card(let card)? = waiting?.destination else { return nil }
    return card
  }

  // What a checking entry already counts as.
  enum EntryUse: Equatable {
    case free
    // A bill or income, by its schedule and original date. The app matched it unless `chosen`.
    case payment(CheckingMatch, chosen: Bool)
    case card(Card)
    // A purchase, a payment between you and someone, a transfer or a refund.
    case other
  }

  // Read from the forecast, so the answer always agrees with the totals. It runs the
  // forecast, so ask once.
  func use(of row: BankTransaction) -> EntryUse {
    if let match = feed.checkingMatches[row.id] {
      return schedules.contains { $0.id == match.scheduleID } ? .payment(match, chosen: true) : .other
    }
    let status = paymentStatus
    if let match = status.matches.first(where: { $0.row == row.id }) {
      return .payment(CheckingMatch(scheduleID: match.schedule, date: match.date), chosen: false)
    }
    guard openEntries().contains(where: { $0.id == row.id }) else { return .other }
    guard status.explained.contains(row.id) else { return .free }
    return cardPaid(by: row).map { .card($0) } ?? .other
  }

  // The purchase this entry is, for when the app took it for a bill.
  func purchase(for row: BankTransaction) -> Charge {
    var charge = newCharge(on: .checking, name: row.purchaseName, amount: -row.amount)
    charge.purchaseDate = min(today, cal.startOfDay(for: row.date))
    charge.bankEntry = row.id
    return charge
  }

  // A bill or income that is due around then, or for exactly that amount.
  func paysSchedule(_ row: BankTransaction) -> Bool {
    schedules.contains { schedule in
      guard schedule.rule.active, (schedule.rule.amount < 0) == (row.amount < 0),
        row.isFrom(schedule.rule)
      else { return false }
      return schedule.rule.amount == row.amount
        || schedule.dates(through: row.date.plus(7)).last.map { near($0, row) } == true
    }
  }

  private func near(_ date: Date, _ row: BankTransaction) -> Bool {
    abs(date.timeIntervalSince(row.date)) <= 7 * 86400
  }

  // A purchase or a payment between you and someone that has no bank entry yet.
  private struct Waiting {
    let index: Int
    let isPayment: Bool
    let amount: Int  // As the bank lists it, so money out is negative.
    let date: Date
    let name: String
    let hold: BankTransaction?
  }

  // Purchases and payments look for their entries together, best name first and then
  // the closest day. Neither can take an entry that fits the other better.
  mutating func matchBankEntries() {
    guard !isDemo, feed.checkingLinked else { return }
    var waiting = [Waiting]()
    let refunded = Set(charges.compactMap(\.reversalOf))
    for (i, charge) in charges.enumerated()
    where charge.card == .checking && charge.amount > 0 && charge.bankEntry != ""
      && charge.purchaseDate < today.plus(1) && !refunded.contains(charge.id)
    {
      let row = bankEntry(for: charge)
      if let row, !vanished(row) { continue }
      waiting.append(
        Waiting(
          index: i, isPayment: false, amount: -charge.amount, date: charge.purchaseDate,
          name: charge.name, hold: row))
    }
    for i in settlements.indices where settlements[i].reachesBank && settlements[i].amount != 0 {
      let payment = settlements[i]
      let row = bankEntry(for: payment)
      if let row, !vanished(row) { continue }
      waiting.append(
        Waiting(
          index: i, isPayment: true, amount: payment.amount, date: payment.date,
          name: memberName(payment.member), hold: row))
    }
    guard !waiting.isEmpty else { return }

    let entries = openEntries()
    let amounts = Dictionary(grouping: entries, by: \.amount)
    let names = Dictionary(
      grouping: entries.filter { !$0.pending }, by: \.merchant)
    var known = [String: Bool]()
    // Without a shared name, leave entries that belong to a bill, a card payment or savings.
    func spokenFor(_ row: BankTransaction) -> Bool {
      if let known = known[row.id] { return known }
      let result = looksLikeAccountTransfer(row.name) || paysCard(row) || paysSchedule(row)
      known[row.id] = result
      return result
    }
    var pairs = [(item: Int, row: BankTransaction, rank: Int, gap: Int)]()
    for (i, item) in waiting.enumerated() {
      if let hold = item.hold {
        // The bank's own name for the hold is the best clue. A tip can change the total.
        for row in names[hold.merchant] ?? []
        where row.amount == hold.amount || (!item.isPayment && row.amount < 0) {
          let gap = days(from: hold.date, to: row)
          guard (-1...10).contains(gap) else { continue }
          pairs.append((i, row, row.amount == hold.amount ? 0 : 1, abs(gap)))
        }
      }
      for row in amounts[item.amount] ?? [] {
        // Banks usually post a few days late and under another name. You might record a
        // payment after it posts. An earlier purchase has to share the name.
        let gap = days(from: item.date, to: row)
        guard (item.isPayment ? -7...7 : -5...7).contains(gap) else { continue }
        let named = row.isFrom(item.name)
        // Never trade a hold that may come back for a guess.
        guard
          named
            || (item.hold == nil && (item.isPayment || (0...5).contains(gap)) && !spokenFor(row))
        else { continue }
        let rank = named ? 2 : item.isPayment && usesPaymentApp(row.name) ? 3 : 4
        pairs.append((i, row, rank, abs(gap)))
      }
    }
    pairs.sort {
      ($0.rank, $0.gap, $0.row.id, $0.item) < ($1.rank, $1.gap, $1.row.id, $1.item)
    }
    var used = Set<String>()
    var done = Set<Int>()
    for pair in pairs where !used.contains(pair.row.id) && done.insert(pair.item).inserted {
      used.insert(pair.row.id)
      let item = waiting[pair.item]
      // The final entry takes the place of its hold.
      if let hold = item.hold { feed.records[hold.id]?.status = .superseded }
      if item.isPayment {
        settlements[item.index].bankEntry = pair.row.id
      } else {
        if let hold = item.hold, item.amount == hold.amount, item.amount != pair.row.amount {
          charges[item.index].post(-pair.row.amount)
        }
        charges[item.index].bankEntry = pair.row.id
      }
    }
  }

  // Bought recently from linked checking, but not in the bank’s list yet.
  // After five days, trust that the bank balance already includes it.
  var unreportedCheckingPurchases: [Charge] {
    guard !isDemo, feed.checkingLinked else { return [] }
    let recent = charges.filter {
      $0.card == .checking && $0.amount > 0 && $0.purchaseDate < today.plus(1)
        && $0.purchaseDate >= today.plus(-5) && bankEntry(for: $0) == nil
    }
    guard !recent.isEmpty else { return [] }
    let refunded = Set(charges.compactMap(\.reversalOf))
    return recent.filter { !refunded.contains($0.id) }
  }
}
