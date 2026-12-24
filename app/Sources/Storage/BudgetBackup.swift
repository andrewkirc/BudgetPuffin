// SPDX-License-Identifier: MPL-2.0
import CryptoKit
import Foundation

// Portable archives have a separate format and a new key for every export.
// Only the authenticated ciphertext goes to the file picker.
struct BudgetBackup {
  let file: Data
  let code: String
  static let limit = 32 * 1024 * 1024
  private static let header = Data("BudgetPuffin/1\n".utf8)

  enum Problem: LocalizedError {
    case tooLarge, invalid, wrongCode, unsupported
    var errorDescription: String? {
      switch self {
      case .tooLarge: "Backups are limited to 32 MB."
      case .invalid: "This budget contains invalid or unsupported data."
      case .wrongCode: "Check the recovery code and make sure the backup file is intact."
      case .unsupported: "Choose a supported encrypted BudgetPuffin backup."
      }
    }
  }

  // The copy a backup holds. Any personal budget the app can save has to pass, or its
  // owner could never back it up. The tests run this after every kind of edit.
  static func prepare(_ book: BudgetBook) throws -> BudgetBook {
    guard !book.plan.isDemo else { throw Problem.invalid }
    var copy = book
    if copy.plan.feed.linked { copy.plan.unlinkBank() }
    detach(&copy)
    try validate(copy)
    return copy
  }

  init(book: BudgetBook) throws {
    let copy = try Self.prepare(book)
    let key = SymmetricKey(size: .bits256)
    let bytes = try JSONEncoder().encode(copy)
    guard bytes.count <= Self.limit else { throw Problem.tooLarge }
    let box = try AES.GCM.seal(bytes, using: key, authenticating: Self.header)
    guard let combined = box.combined else { throw Problem.invalid }
    guard combined.count + Self.header.count <= Self.limit else { throw Problem.tooLarge }
    file = Self.header + combined
    code = key.withUnsafeBytes { Data($0).base64EncodedString() }
  }

  static func open(_ file: Data, code: String) throws -> BudgetBook {
    guard file.count <= limit else { throw Problem.tooLarge }
    guard file.starts(with: header) else { throw Problem.unsupported }
    let text = code.trimmingCharacters(in: .whitespacesAndNewlines)
    guard text.utf8.count == 44, let key = Data(base64Encoded: text), key.count == 32,
      key.base64EncodedString() == text,
      let box = try? AES.GCM.SealedBox(combined: file.dropFirst(header.count)),
      let bytes = try? AES.GCM.open(box, using: SymmetricKey(data: key), authenticating: header)
    else { throw Problem.wrongCode }
    guard var book = try? JSONDecoder().decode(BudgetBook.self, from: bytes) else {
      throw Problem.invalid
    }
    try validate(book)
    // Restoring the same file twice must never reuse permission or Keychain IDs.
    detach(&book)
    return book
  }

  private static func detach(_ book: inout BudgetBook) {
    func fresh(_ member: Member) -> Member { Member(id: member.id, name: member.name) }
    let previous = book.plan.members
    book.plan.members = book.plan.members.map(fresh)
    // Preserve the identity of each split captured at import, including a stale
    // reference to someone who has since left the household.
    var replacements = Dictionary(
      zip(previous, book.plan.members).map {
        ($0.sharingID, $1.sharingID)
      }, uniquingKeysWith: { first, _ in first })
    for key in book.plan.feed.records.keys {
      if let identities = book.plan.feed.records[key]?.splitIdentities {
        book.plan.feed.records[key]?.splitIdentities = identities.mapValues {
          replacements[$0] ?? UUID()
        }
      }
    }
    // Someone in your household is the same person in every event, and a guest is the
    // same guest in each one. Joined people have to stay joined or balances split up.
    for i in book.ledgers.indices {
      book.ledgers[i].people = book.ledgers[i].people.map { person in
        let identity = replacements[person.sharingID] ?? UUID()
        replacements[person.sharingID] = identity
        return Member(id: person.id, name: person.name, sharingID: identity)
      }
    }
    book.plan.sharedMembers = []
    book.plan.householdSync = false
    book.plan.buffer = 0
    // Keep imported transaction IDs and their matches for replay after reconnection.
    book.plan.feed.id = UUID()
    book.plan.feed.attempts = []
    book.plan.feed.disconnect()
    // Savings accounts keep their bank IDs too, so reconnecting updates them and
    // never adds a second copy. This also drops references to deleted accounts.
    book.settleSavings(after: nil)
  }
}

// Authentication proves possession of the recovery code, not that the sender
// created a valid book. Bound inputs before calling any derived model arithmetic.
extension BudgetBackup {
  fileprivate static func distinct<T: Identifiable>(_ rows: [T]) -> Bool {
    rows.count <= 100_000 && Set(rows.map(\.id)).count == rows.count
  }

  fileprivate static func date(_ value: Date) -> Bool { Limits.holds(value) }

  fileprivate static func people(_ members: [Member]) -> Bool {
    let names = members.map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
    return members.count <= 512 && distinct(members)
      && members.allSatisfy { (0...1_000_000).contains($0.id) }
      && !names.contains("") && Set(names).count == names.count
  }

  fileprivate static let amount = Limits.money
  fileprivate static let input = 0...999_999_999

  fileprivate static func validate(_ book: BudgetBook) throws {
    let p = book.plan
    let ids = Set(p.members.map(\.id))
    func valid(_ split: Split) -> Bool { split.valid(ids) }
    guard book.version == 1, !p.isDemo, !p.includeOpening, p.members.first?.id == Member.owner,
      people(p.members), Set(p.members.map(\.sharingID)).count == ids.count,
      p.sharedMembers.isEmpty, !p.householdSync, p.buffer == 0,
      !p.feed.linked, !p.feed.needsToken, p.feed.accounts.isEmpty, p.feed.mapping.isEmpty,
      p.feed.loans.isEmpty, p.feed.preferences.isEmpty,
      p.feed.statementDate.map(date) != false, p.cardBalances.isEmpty,
      p.hasValidCards, Set(p.cards).isSuperset(of: book.finances.cardPlans.keys),
      Set(p.cards).isSuperset(of: book.finances.carriedCards ?? []),
      p.cardSplits.values.allSatisfy(valid),
      [p.today, p.periodStart, p.end, p.checkingDate, p.allowanceStart].allSatisfy(date),
      p.periodStart <= p.end, p.end <= p.limit.plus(1), input.contains(p.minimumChecking),
      amount.contains(p.checking), (0...100).contains(p.weekendPercent),
      p.paymentDay.values.allSatisfy({ (1...31).contains($0) }),
      (p.cardPayoffs ?? [:]).values.allSatisfy({
        if case .fixed(let cents) = $0 { return cents > 0 && input.contains(cents) }
        return true
      }),
      p.feed.savedStarts.count <= 2048, p.feed.savedStarts.allSatisfy(date),
      (p.feed.earlier ?? [:]).count <= 10_000,
      (p.feed.earlier ?? [:]).allSatisfy({ id, row in
        !id.isEmpty && date(row.date) && amount.contains(row.amount) && row.amount != 0
      }),
      p.ledgerMonths.map(Plan.lookAheads.contains) != false,
      p.laterSpending.map(input.contains) != false,
      p.feed.lastChecking.map({ $0.count <= 1024 && !$0.contains("") }) != false,
      distinct(p.feed.cardBills ?? []),
      (p.feed.cardBills ?? []).allSatisfy({ date($0.date) && amount.contains($0.amount) }),
      p.manualOpening.values.allSatisfy(amount.contains),
      distinct(p.settlements),
      p.settlements.allSatisfy({ $0.valid(ids) }),
      distinct(p.expenses), p.expenses.allSatisfy({ $0.valid(ids) }),
      distinct(p.cashHistory),
      p.cashHistory.allSatisfy({ date($0.date) && amount.contains($0.amount) }),
      distinct(p.payments),
      p.payments.allSatisfy({
        date($0.date) && amount.contains($0.amount) && $0.amount > 0
      }),
      distinct(p.charges), distinct(p.rules), distinct(p.schedules),
      p.rules.count + p.schedules.count <= 1024,
      (p.rules + p.schedules.map(\.rule)).allSatisfy({
        date($0.start) && date($0.until) && (-999_999_999...999_999_999).contains($0.amount)
          && $0.monthDays.map({ (1...2).contains($0.count) && $0.allSatisfy((1...31).contains) })
            != false
      }),
      p.schedules.allSatisfy({ schedule in
        schedule.exceptions.allSatisfy(date) && validEdits(schedule)
          && (schedule.saveToBank?.utf8.count ?? 0) <= 2048
          && (schedule.paysLoan?.utf8.count ?? 0) <= 2048
          && schedule.saveTo.map({ id in book.finances.accounts.contains { $0.id == id } }) != false
      }),
      p.schedules.reduce(0, { $0 + ($1.overrides?.count ?? 0) }) <= 5000, pastPayments(p) <= 100_000
    else { throw Problem.invalid }

    let charges = Dictionary(uniqueKeysWithValues: p.charges.map { ($0.id, $0) })
    for c in p.charges {
      guard amount.contains(c.amount), c.amount != 0, date(c.purchaseDate), date(c.dueDate),
        c.leftChecking.map(date) != false,
        [c.cardShare, c.overrideShare].compactMap({ $0 }).allSatisfy(valid),
        Limits.holds(c.note), c.foreign?.valid != false,
        distinct(c.items),
        c.items.allSatisfy({ item in
          guard amount.contains(item.cents) else { return false }
          if case .group(let group) = item.split {
            return !group.isEmpty && group.isSubset(of: ids)
          }
          return true
        }), c.items.isEmpty || c.items.reduce(0, { $0 + $1.cents }) == c.amount,
        (c.refundShares == nil) == (c.reversalOf == nil)
      else { throw Problem.invalid }
    }
    let refunds = p.charges.compactMap(\.reversalOf)
    guard Set(refunds).count == refunds.count else { throw Problem.invalid }
    for c in p.charges {
      if let id = c.reversalOf {
        guard let original = charges[id], original.amount > 0, original.card == c.card,
          original.reversalOf == nil,
          c.amount == -original.amount, c.refundShares == original.allocations.mapValues({ -$0 })
        else { throw Problem.invalid }
      }
    }
    // Leave headroom for card utilization in basis points, even with a one-cent limit.
    guard
      p.cards.allSatisfy({
        (-100_000_000_000_000...100_000_000_000_000).contains(p.posted($0))
      })
    else { throw Problem.invalid }
    let payments = Dictionary(uniqueKeysWithValues: p.payments.map { ($0.id, $0.card) })
    for (id, record) in p.feed.records {
      let row = record.transaction
      if let split = record.splitAtArrival {
        guard split.people.count <= 512, split.valid(split.people),
          Set((record.splitIdentities ?? [:]).keys) == split.people
        else { throw Problem.invalid }
      }
      guard !id.isEmpty, id == row.id, date(row.date), amount.contains(row.amount), row.amount != 0,
        record.missingSince.map(date) != false && record.arrived.map(date) != false
      else { throw Problem.invalid }
      switch record.status {
      case .charge(let key):
        guard let charge = charges[key], record.destination == .card(charge.card) else {
          throw Problem.invalid
        }
      case .payment(let key):
        guard let card = payments[key], record.destination == .card(card) else {
          throw Problem.invalid
        }
      case .checking:
        guard record.destination == .checking else { throw Problem.invalid }
      default: break
      }
    }
    guard
      p.feed.checkingMatches.allSatisfy({
        p.feed.records[$0.key]?.status == .checking && date($0.value.date)
          && p.cleared.contains($0.value.key)
      }), distinct(book.ledgers), book.ledgers.allSatisfy(validLedger),
      validFinances(book.finances, ids: ids)
    else { throw Problem.invalid }
  }

  // Roughly how many payments came before today. The forecast goes through every one since
  // each series began, so many series with a very old start could keep the app busy.
  fileprivate static func pastPayments(_ p: Plan) -> Int {
    (p.rules + p.schedules.map(\.rule)).reduce(0) { total, rule in
      let days = min(rule.until, p.today).timeIntervalSince(rule.start) / 86400
      return total + max(0, Int(days) / rule.frequency.cycle)
    }
  }

  fileprivate static func validEdits(_ schedule: CashSchedule) -> Bool {
    (schedule.overrides ?? [:]).allSatisfy { key, edit in
      guard let time = Int(key), String(time) == key else { return false }
      return date(Date(timeIntervalSince1970: Double(time))) && edit.date.map(date) != false
        && edit.amount.map({ (-999_999_999...999_999_999).contains($0) && $0 != 0 }) != false
        && (edit.note?.count ?? 0) <= OccurrenceEdit.noteLimit
    }
  }

  fileprivate static func validLedger(_ ledger: Ledger) -> Bool {
    people(ledger.people) && input.contains(ledger.budget) && (0...9999).contains(ledger.guests)
      && distinct(ledger.entries)
      && ledger.valid
  }

  fileprivate static func validFinances(_ f: Finances, ids: Set<Int>) -> Bool {
    func debt(_ d: Debt) -> Bool {
      ids.contains(d.owner) && (0...10_000).contains(d.apr)
        // A bank can report more than someone could type.
        && d.amount >= 0 && amount.contains(d.amount) && d.payment >= 0
        && amount.contains(d.payment) && [d.extra, d.limit].allSatisfy(input.contains)
        && d.bankUpdated.map(date) != false
        && d.bankAccount.map { (1...2048).contains($0.utf8.count) } != false
        && (d.bankPayment ?? 0) >= 0 && amount.contains(d.bankPayment ?? 0)
        && (d.otherBills ?? []).count <= 10_000
    }
    let rates = -2000...2000
    return (1...60).contains(f.years) && (1...60).contains(f.eventYear)
      && rates.contains(f.rate) && rates.contains(f.alternative) && (0...2000).contains(f.inflation)
      && (0...100).contains(f.ownership) && f.coOwner.map(ids.contains) != false
      && (1...120).contains(f.goalMonths) && (0...120).contains(f.mortgageMonths)
      && [f.mortgagePrepaid, f.windfall, f.cost].allSatisfy(input.contains)
      && [f.home, f.second].allSatisfy {
        (1...600).contains($0.months) && rates.contains($0.appreciation)
          && input.contains($0.value) && debt($0.loan)
      }
      && distinct(f.debts + f.cardPlans.values) && f.debts.allSatisfy(debt)
      && f.cardPlans.allSatisfy { $0.key == $0.value.card && debt($0.value) }
      && Set(f.profiles.keys) == ids
      && f.profiles.values.allSatisfy {
        [$0.bills, $0.weekly, $0.prepaid, $0.homeCredit, $0.monthly].allSatisfy(input.contains)
          && (0...104).contains($0.weeks) && (0...120).contains($0.prepaidMonths)
          && (0...120).contains($0.homeMonths) && (0...110).contains($0.age)
          && (0...110).contains($0.stop) && (-10_000...1000).contains($0.raise)
      }
      && distinct(f.accounts) && f.accounts.reduce(0, { $0 + $1.holdings.count }) <= 10_000
      && f.accounts.allSatisfy {
        ids.contains($0.owner) && [$0.target, $0.locked].allSatisfy(input.contains)
          // A bank can report an overdrawn balance, and undoing a transfer can leave one.
          && amount.contains($0.balance) && $0.contribution.map(input.contains) != false
          && $0.yearlyReturn.map(rates.contains) != false && $0.targetDate.map(date) != false
          && $0.bankUpdated.map(date) != false
          && $0.bankAccount.map { (1...2048).contains($0.utf8.count) } != false
          && ($0.bankHoldings ?? []).count <= 500
          && ($0.bankHoldings ?? []).allSatisfy {
            amount.contains($0.value) && $0.name.count <= 200 && $0.symbol.count <= 200
              && $0.shares?.isFinite != false && $0.listed.map(date) != false
          }
          && distinct($0.holdings)
          && $0.holdings.allSatisfy {
            (1...999_999_999_999).contains($0.units) && (0...99_999_999).contains($0.price)
          }
      }
      && validSavings(f)
  }

  private static func validSavings(_ f: Finances) -> Bool {
    let accounts = Set(f.accounts.map(\.id))
    let banks =
      f.accounts.compactMap(\.bankAccount)
      + f.loanPlaces.compactMap { f[$0]?.bankAccount }
    let history = f.history ?? []
    let transfers = f.transfers ?? []
    let days = Dictionary(grouping: history, by: \.account)
    return Set(banks).count == banks.count
      && days.allSatisfy { id, rows in
        accounts.contains(id) && rows.count <= Finances.historyLimit
          && Set(rows.map(\.day)).count == rows.count
          && rows.allSatisfy { date($0.day) && amount.contains($0.cents) }
      }
      && transfers.count <= 5000 && distinct(transfers)
      && transfers.allSatisfy {
        accounts.contains($0.account) && amount.contains($0.amount) && $0.id.utf8.count <= 256
          && ($0.transaction?.utf8.count ?? 0) <= 2048
      }
      && (f.leftOut ?? []).count <= 10_000
      && (f.leftOut ?? []).allSatisfy { (1...2048).contains($0.utf8.count) }
  }
}
