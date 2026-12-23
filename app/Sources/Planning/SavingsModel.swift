// SPDX-License-Identifier: MPL-2.0
import Foundation

// Balance history, transfers into savings and bank-linked accounts. Everything here
// runs from one place, BudgetBook.settleSavings, after any change to the budget.

// What an account held at the end of a day. One per account per day.
struct BalancePoint: Codable, Equatable {
  enum Source: String, Codable { case start, edit, bank, transfer, price }
  var account: UUID
  var day: Date
  var cents: Int
  var source: Source
}

// Money added to an account when a payment cleared. Undo takes this exact amount
// back out of this account, even if the schedule changed in between. An amount of
// zero marks a payment the balance already included, so it can't be added later.
struct SavingsTransfer: Identifiable, Codable, Equatable {
  var id: String  // The cleared payment's key.
  var account: UUID
  var amount: Int
  var transaction: String?  // The posted bank entry, when there is one.
  // Someone undid it while checking was typed by hand, so the money is back there. If
  // checking is linked again, the bank's entry stands and the money moves once more.
  var returned: Bool?
}

// MARK: - Balance history

struct BalanceChange: Equatable {
  var cents: Int
  // Nil means a full month. Otherwise the first day this balance was tracked.
  var since: Date?
  var label: String {
    let when = since.map { "since \($0.brief)" } ?? "since last month"
    return cents == 0 ? "No change \(when)" : "\(cents.signedUSD) \(when)"
  }
}

struct DayTotal: Equatable {
  var day: Date
  var cents: Int
}
extension [DayTotal] {
  // The totals from one day on, opening with the balance carried into that day.
  func since(_ start: Date) -> [DayTotal] {
    let later = filter { $0.day >= start }
    guard later.first?.day != start, let carried = last(where: { $0.day < start }) else {
      return later
    }
    return [DayTotal(day: start, cents: carried.cents)] + later
  }
}

extension Finances {
  static let historyLimit = 600

  func points(for id: UUID) -> [BalancePoint] {
    (history ?? []).filter { $0.account == id }.sorted { $0.day < $1.day }
  }

  // Compare with the balance a month ago, or with the first one if tracking is newer.
  func change(_ account: Account, today: Date) -> BalanceChange? {
    let rows = points(for: account.id)
    let month = cal.date(byAdding: .month, value: -1, to: cal.startOfDay(for: today))!
    if let past = rows.last(where: { $0.day <= month }) {
      return BalanceChange(cents: account.value - past.cents, since: nil)
    }
    guard let first = rows.first, first.day < cal.startOfDay(for: today) else { return nil }
    return BalanceChange(cents: account.value - first.cents, since: first.day)
  }

  func change(owner: Int?, scope: SavingsScope, today: Date) -> BalanceChange? {
    let changes = accounts.filter {
      (owner == nil || $0.owner == owner) && scope.includes($0.kind)
    }.compactMap { change($0, today: today) }
    guard !changes.isEmpty else { return nil }
    return BalanceChange(
      cents: changes.reduce(0) { $0 + $1.cents },
      since: changes.contains { $0.since == nil } ? nil : changes.compactMap(\.since).min())
  }

  // The recorded total for each day something changed, ending with today.
  func timeline(owner: Int?, scope: SavingsScope, today: Date) -> [DayTotal] {
    let mine = accounts.filter { (owner == nil || $0.owner == owner) && scope.includes($0.kind) }
    let ids = Set(mine.map(\.id))
    var latest = [UUID: Int]()
    var total = 0
    var result = [DayTotal]()
    for row in (history ?? []).filter({ ids.contains($0.account) }).sorted(by: { $0.day < $1.day })
    where row.day <= today {
      total += row.cents - latest[row.account, default: 0]
      latest[row.account] = row.cents
      if result.last?.day == row.day { result.removeLast() }
      result.append(DayTotal(day: row.day, cents: total))
    }
    let now = DayTotal(day: cal.startOfDay(for: today), cents: mine.reduce(0) { $0 + $1.value })
    if result.last?.day == now.day { result.removeLast() }
    return result + [now]
  }

  fileprivate mutating func record(
    _ account: Account, on day: Date, source: BalancePoint.Source, keep: Bool = false
  ) {
    var rows = points(for: account.id)
    // A clock or time zone change can put today before the last entry.
    if let last = rows.last, last.day >= day {
      rows[rows.count - 1].cents = account.value
      if !keep { rows[rows.count - 1].source = source }
    } else {
      rows.append(
        BalancePoint(account: account.id, day: day, cents: account.value, source: source))
    }
    if rows.count > Self.historyLimit {
      // Keep each day for about a year, then the last entry of each month.
      let recent = day.plus(-400)
      var month = [Date: BalancePoint]()
      for row in rows where row.day < recent {
        month[cal.dateInterval(of: .month, for: row.day)!.start] = row
      }
      rows = month.values.sorted { $0.day < $1.day } + rows.filter { $0.day >= recent }
      rows = Array(rows.suffix(Self.historyLimit))
    }
    history = (history ?? []).filter { $0.account != account.id } + rows
  }
}

// MARK: - Bank accounts

struct BankOffer: Identifiable {
  let bank: BankAccount
  let role: BankPreference
  // Accounts already on the page that could be the same money. Same name first.
  let matches: [Account]
  var id: String { bank.id }
  // Only a shared name is a good enough reason to suggest one.
  var likely: Account? {
    matches.first.flatMap { bank.names.contains($0.name.lowercased()) ? $0 : nil }
  }
}

extension BankAccount {
  fileprivate var names: [String] {
    [name.lowercased(), shortName.lowercased(), tidyName.lowercased()]
  }

  // "Chase · Savings" reads as "Savings" under its bank.
  var shortName: String {
    guard let institution, name.hasPrefix(institution + " · ") else { return name }
    return String(name.dropFirst(institution.count + 3))
  }

  // Banks end a name with its last digits, sometimes twice: "HOME LOAN - 0001 (0001)".
  private static let ending = try! NSRegularExpression(
    pattern: #"(?:\((\d{3,6})\)|(?:\.{2,}|[x*•]{2,}|ending in|[-#]) ?(\d{3,6}))\s*$"#,
    options: .caseInsensitive)
  private static let extras = CharacterSet(charactersIn: " -–·:,")

  private var pieces: (name: String, digits: String?) {
    let odd: Set<Character> = ["®", "™", "©", "\u{FFFD}"]
    var text = shortName.filter { !odd.contains($0) }.trimmingCharacters(in: Self.extras)
    var digits: String?
    while let match = Self.ending.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
      let range = Range(match.range, in: text),
      let found = [1, 2].compactMap({ Range(match.range(at: $0), in: text) }).first,
      digits == nil || digits! == text[found]
    {
      digits = String(text[found])
      text = text[..<range.lowerBound].trimmingCharacters(in: Self.extras)
    }
    return (text.isEmpty ? shortName : text, digits)
  }

  // The name people know, without the digits and capitals. A long retirement name often says
  // what it is only at the end: "Someday money - Long range mix - Roth IRA".
  var tidyName: String {
    let name = pieces.name
    let last = name.components(separatedBy: " - ").last ?? name
    let kinds = ["ira", "roth", "401k", "403b"]
    let words = last.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
    return BankName.calmed(
      name.count > 30 && kinds.contains(where: words.contains) ? last : name)
  }

  // Which bank it's at and the last digits: "Harbor Bank ••0001".
  var origin: String? {
    // Some connections add a note after the bank's name: "Harbor Bank (Personal login)".
    let bank = (institution ?? "").prefix { $0 != "(" }.trimmingCharacters(in: .whitespaces)
    let parts = [bank, pieces.digits.map { "••" + $0.suffix(4) } ?? ""].filter { !$0.isEmpty }
    return parts.isEmpty ? nil : parts.joined(separator: " ")
  }
}

extension BankFeed {
  func origin(of bank: String?) -> String? {
    linked ? accounts.first { $0.id == bank }?.origin : nil
  }
}

extension BankFeed {
  // Accounts the person marked as savings or investments, with a balance we can use.
  var savings: [(bank: BankAccount, role: BankPreference)] {
    guard linked else { return [] }
    let roles = preferences
    return accounts.compactMap { account in
      guard let role = roles[account.id], role != .skip, account.currency == "USD",
        account.issue == nil
      else { return nil }
      return (account, role)
    }
  }

  // While this is true the bank balance is the truth, and nothing here adjusts it.
  func supplies(_ account: Account) -> Bool {
    guard linked, let id = account.bankAccount, let role = preferences[id] else { return false }
    return role != .skip
  }

  // The same, and the bank still lists it. Only then is the account taken.
  func updates(_ account: Account) -> Bool {
    supplies(account) && accounts.contains { $0.id == account.bankAccount }
  }
}

extension Finances {
  private func matches(for bank: BankAccount, role: BankPreference, _ feed: BankFeed) -> [Account] {
    let open = accounts.filter {
      (role == .savings ? $0.kind == .cash : $0.kind.invested) && !feed.updates($0)
    }
    let same = open.filter { bank.names.contains($0.name.lowercased()) }
    return same + open.filter { row in !same.contains { $0.id == row.id } }
  }

  // Ask before adding a bank account that may already be on the page.
  func bankOffers(_ feed: BankFeed) -> [BankOffer] {
    feed.savings.compactMap { bank, role in
      guard leftOut?.contains(bank.id) != true,
        !accounts.contains(where: { $0.bankAccount == bank.id })
      else { return nil }
      return BankOffer(bank: bank, role: role, matches: matches(for: bank, role: role, feed))
    }
  }

  func hiddenBanks(_ feed: BankFeed) -> [BankOffer] {
    feed.savings.filter { leftOut?.contains($0.bank.id) == true }
      .map { BankOffer(bank: $0.bank, role: $0.role, matches: []) }
  }

  // Save an edited account. A bank refresh or a cleared transfer can change the balance
  // while the editor is open, so the newer one stays unless you typed a different amount.
  mutating func save(_ draft: Account, opened: Account) {
    guard let i = accounts.firstIndex(where: { $0.id == draft.id }) else {
      accounts.append(draft)
      return
    }
    var next = draft
    // Turning off bank updates here is an edit too, and it stays.
    if draft.bankAccount == opened.bankAccount {
      if draft.balance == opened.balance { next.balance = accounts[i].balance }
      next.bankAccount = accounts[i].bankAccount
      next.bankUpdated = accounts[i].bankUpdated
      next.bankHoldings = accounts[i].bankHoldings
    }
    accounts[i] = next
  }

  // Add a bank account, or let it update one that's here. An account follows one bank
  // account at a time, so a second one is refused and nothing changes.
  @discardableResult
  mutating func track(
    _ bank: BankAccount, as role: BankPreference, linking id: UUID? = nil, _ feed: BankFeed
  ) -> Bool {
    guard role != .skip, !accounts.contains(where: { $0.bankAccount == bank.id }) else {
      return false
    }
    if let id {
      guard let i = accounts.firstIndex(where: { $0.id == id }), !feed.updates(accounts[i]) else {
        return false
      }
      leftOut?.remove(bank.id)
      accounts[i].bankAccount = bank.id
      accounts[i].balance = bank.balance
      accounts[i].bankUpdated = bank.updated
      accounts[i].take(bank.holdings)
      return true
    }
    leftOut?.remove(bank.id)
    let taken = Set(accounts.map { $0.name.lowercased() })
    let short = bank.tidyName
    let words = Set(bank.name.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init))
    let retirement = !words.isDisjoint(with: [
      "ira", "roth", "401k", "401", "403b", "403", "457b", "pension", "retirement", "sep",
    ])
    var account = Account(
      name: String((taken.contains(short.lowercased()) ? bank.name : short).prefix(80)),
      owner: Member.owner, kind: role == .savings ? .cash : retirement ? .retirement : .market,
      balance: bank.balance, bankAccount: bank.id, bankUpdated: bank.updated)
    account.take(bank.holdings)
    if role != .savings && bank.soundsSteady { account.yearlyReturn = Self.steadyReturn }
    accounts.append(account)
    return true
  }

  // Bonds and cash don't grow like stocks. Shown on the account's row and editable there.
  static let steadyReturn = 400

  mutating func leaveOut(_ id: String) { leftOut = (leftOut ?? []).union([id]) }

  // Consider it again. It's added if it can't be here already, and offered if it could.
  mutating func bringBack(_ id: String) { leftOut?.remove(id) }
}

extension BankAccount {
  fileprivate var soundsSteady: Bool {
    let words = shortName.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
    return [
      "bond", "bonds", "treasury", "treasuries", "fixed income", "money market", "stable value",
      "cash", "emergency", "rainy day", "safety net",
    ].contains { " \(words) ".contains(" \($0) ") }
  }
}

extension Account {
  // Keep the account and its total, and stop taking balances from the bank.
  mutating func stopBankUpdates() {
    guard bankAccount != nil else { return }
    balance -= holdingsValue  // The bank balance included them. The total stays put.
    bankAccount = nil
    bankUpdated = nil
    bankHoldings = nil
  }

  // A reply without a list keeps the last one. An empty list means there are none now.
  fileprivate mutating func take(_ list: [BankHolding]?) {
    guard let list else { return }
    bankHoldings = list.isEmpty ? nil : list
  }

  // What's inside the account, largest first. The lines add up to the balance, or show no
  // amounts when the bank's prices are too far from it to make sense.
  var holdingLines: [HoldingLine] {
    guard let bankHoldings, !bankHoldings.isEmpty else { return [] }
    let gap = balance - bankHoldings.reduce(0) { $0 + $1.value }
    let off = gap < 0 && -gap > abs(balance) / 20
    var lines = bankHoldings.sorted { $0.value > $1.value }.map {
      HoldingLine(
        title: $0.symbol.isEmpty ? $0.name : $0.symbol,
        detail: $0.symbol.isEmpty || $0.symbol == $0.name ? nil : $0.name,
        cents: off ? nil : $0.value)
    }
    if gap > 0 { lines.append(HoldingLine(title: "Cash and other", cents: gap)) }
    if gap < 0 && !off { lines.append(HoldingLine(title: "Priced at a different time", cents: gap)) }
    return lines
  }

  // Set when the list is from an earlier day than the balance.
  var holdingsDate: Date? {
    guard let listed = bankHoldings?.compactMap(\.listed).min(), let bankUpdated,
      cal.startOfDay(for: listed) < cal.startOfDay(for: bankUpdated)
    else { return nil }
    return listed
  }
}

struct HoldingLine: Equatable {
  var title: String
  var detail: String?
  var cents: Int?
}

// MARK: - One pass after every change

extension BudgetBook {
  // Update linked balances, move cleared transfers into their account once and note
  // today's balances. `before` is the same budget just before this change. Running it
  // again without a new change does nothing. Returns true if the budget changed.
  @discardableResult
  mutating func settleSavings(after before: BudgetBook?) -> Bool {
    let before = before.flatMap { $0.plan.isDemo == plan.isDemo ? $0 : nil }
    let start = (finances, plan.schedules, plan.cashHistory)
    let renamed = plan.renamedPayments != nil
    var sources = [UUID: BalancePoint.Source]()
    if !plan.isDemo {
      refreshLinkedAccounts(after: before, &sources)
      settleLoans(after: before)
      forgetRemovedAccounts()
      moveTransfers(after: before, &sources)
    } else {
      forgetRemovedAccounts()
      plan.renamedPayments = nil
    }

    let today = cal.startOfDay(for: plan.today)
    var last = [UUID: BalancePoint]()
    for row in finances.history ?? [] where last[row.account].map({ $0.day <= row.day }) != false {
      last[row.account] = row
    }
    for account in finances.accounts where last[account.id]?.cents != account.value {
      let prior = before?.finances.accounts.first { $0.id == account.id }
      let priced = prior.map {
        $0.balance == account.balance && $0.holdingsValue != account.holdingsValue
      }
      finances.record(
        account, on: today,
        source: last[account.id] == nil
          ? .start : sources[account.id] ?? (priced == true ? .price : .edit),
        // The first entry stays marked as the start, even when it changes that day.
        keep: last[account.id].map { $0.source == .start && $0.day == today } == true)
    }
    return renamed || finances.history != start.0.history || finances.transfers != start.0.transfers
      || finances.leftOut != start.0.leftOut
      || finances.debts != start.0.debts || finances.home != start.0.home
      || !finances.accounts.elementsEqual(start.0.accounts, by: { $0.isSame(as: $1) })
      || !plan.schedules.elementsEqual(start.1) {
        $0.saveTo == $1.saveTo && $0.saveToBank == $1.saveToBank
      } || !plan.cashHistory.elementsEqual(start.2) { $0.amount == $1.amount }
  }

  // Deleting an account takes its history and its place in schedules with it.
  private mutating func forgetRemovedAccounts() {
    let ids = Set(finances.accounts.map(\.id))
    if finances.history?.contains(where: { !ids.contains($0.account) }) == true {
      finances.history?.removeAll { !ids.contains($0.account) }
    }
    if finances.transfers?.contains(where: { !ids.contains($0.account) }) == true {
      finances.transfers?.removeAll { !ids.contains($0.account) }
    }
    for i in plan.schedules.indices {
      if let id = plan.schedules[i].saveTo, !ids.contains(id) { plan.schedules[i].saveTo = nil }
      // Setup matched this transfer to a bank account before it had an account here.
      if let bank = plan.schedules[i].saveToBank,
        let account = finances.accounts.first(where: { $0.bankAccount == bank })
      {
        if plan.schedules[i].saveTo == nil { plan.schedules[i].saveTo = account.id }
        plan.schedules[i].saveToBank = nil
      }
    }
  }

  private mutating func refreshLinkedAccounts(
    after before: BudgetBook?, _ sources: inout [UUID: BalancePoint.Source]
  ) {
    let feed = plan.feed
    guard feed.linked else { return }
    // Money counted in checking, on a card or as a loan can't also be savings.
    let elsewhere = Set(feed.mapping.keys).union(feed.loans)
    for account in finances.accounts {
      guard let bank = account.bankAccount, elsewhere.contains(bank),
        let i = finances.accounts.firstIndex(where: { $0.id == account.id })
      else { continue }
      if account.target == 0 && account.locked == 0 && account.contribution == nil
        && account.holdings.isEmpty
      {
        finances.accounts.remove(at: i)
      } else {
        // Keep the goal someone set here. Its money now shows in the other place.
        finances.accounts[i].bankAccount = nil
        finances.accounts[i].bankUpdated = nil
        finances.accounts[i].bankHoldings = nil
        finances.accounts[i].balance = -account.holdingsValue
        sources[account.id] = .bank
      }
    }

    if let before, before.plan.feed.id == feed.id {
      let kept = Set(finances.accounts.compactMap(\.bankAccount))
      for account in before.finances.accounts {
        // Someone removed a linked account. Don't add it back on the next refresh.
        if let bank = account.bankAccount, !kept.contains(bank), !elsewhere.contains(bank) {
          finances.leaveOut(bank)
        }
      }
    }
    let roles = feed.preferences
    let earlier = before?.plan.feed.preferences ?? roles
    let seen = Set(before?.plan.feed.savings.map(\.bank.id) ?? [])
    let first = before?.finances.history == nil
    for (bank, role) in feed.savings {
      // Choosing the type again is a clear request to see the account.
      let chosen = earlier[bank.id] != role
      if chosen && finances.leftOut?.contains(bank.id) == true {
        finances.leftOut?.remove(bank.id)
      }
      if let i = finances.accounts.firstIndex(where: { $0.bankAccount == bank.id }) {
        if chosen && earlier[bank.id] != nil
          && (role == .savings) != (finances.accounts[i].kind == .cash)
        {
          finances.accounts[i].kind = role == .savings ? .cash : .market
        }
        guard bank.updated >= finances.accounts[i].bankUpdated ?? .distantPast else { continue }
        if finances.accounts[i].balance != bank.balance {
          finances.accounts[i].balance = bank.balance
          sources[finances.accounts[i].id] = .bank
        }
        finances.accounts[i].bankUpdated = bank.updated
        finances.accounts[i].take(bank.holdings)
      } else if first || chosen || !seen.contains(bank.id)
        || before?.finances.leftOut?.contains(bank.id) == true,
        let offer = finances.bankOffers(feed).first(where: { $0.id == bank.id }),
        offer.matches.isEmpty
      {
        // New here, and nothing on the page could be the same money. An account still
        // waiting for an answer keeps waiting, whatever else changes.
        finances.track(bank, as: role, feed)
      }
    }
  }

  private mutating func moveTransfers(
    after before: BudgetBook?, _ sources: inout [UUID: BalancePoint.Source]
  ) {
    let feed = plan.feed
    // Checking entries stay after a disconnect or a restore, and still settle bills.
    func settled(_ p: Plan) -> [SettledCash] {
      p.feed.records.values.contains { $0.destination == .checking }
        ? AutomaticBudget.settled(for: p) : []
    }
    var settledNow: [SettledCash]?
    func settled() -> [SettledCash] {
      if let settledNow { return settledNow }
      let rows = settled(plan)
      settledNow = rows
      return rows
    }
    func add(_ cents: Int, to id: UUID) {
      guard cents != 0, let i = finances.accounts.firstIndex(where: { $0.id == id }) else { return }
      finances.accounts[i].balance += cents
      sources[id] = .transfer
    }
    var transfers = finances.transfers ?? []
    // Editing a series can give payments new keys. Nobody undid or cleared anything, so
    // their transfers only take the new names.
    let names = plan.renamedPayments ?? [:]
    plan.renamedPayments = nil
    func renamed(_ key: String) -> String { names[key] ?? key }
    for i in transfers.indices { transfers[i].id = renamed(transfers[i].id) }
    let paid = Set((before?.plan.cleared ?? []).map(renamed))
    let undone = before == nil ? [] : paid.subtracting(plan.cleared)
    let cleared = before == nil ? [] : plan.cleared.subtracting(paid)
    let recorded = Set(transfers.map(\.id))

    // Money only moves back when someone undoes it. A posted bank entry is proof that it
    // left checking, so then it stays, unless checking got it back or the entry turned
    // out to be something else. Later edits to a schedule change nothing here.
    transfers = transfers.compactMap { row in
      guard let account = finances.accounts.first(where: { $0.id == row.account }),
        // The bank balance has it now, so there is nothing left for us to undo.
        !feed.supplies(account)
      else { return nil }
      var row = row
      let entry = row.transaction.flatMap { feed.records[$0]?.transaction }
      if row.returned == true {
        guard feed.checkingLinked, let entry else { return row }
        row.returned = nil
        row.amount = -entry.amount
        add(row.amount, to: row.account)
        return row
      }
      guard row.amount != 0 else { return row }
      // While the bank supplies checking, its amount is the one that left.
      if feed.checkingLinked, let entry, entry.amount < 0,
        row.amount != -entry.amount
      {
        add(-entry.amount - row.amount, to: row.account)
        row.amount = -entry.amount
      }
      if !undone.contains(row.id) {
        // Correcting a one-time payment that's already paid changes what left checking.
        if row.transaction == nil, let made = plan.cashHistory.last(where: { $0.id == row.id }) {
          let cents = max(0, -made.amount)
          add(cents - row.amount, to: row.account)
          row.amount = cents
        }
        return row
      }
      if let entry, let before {
        let unmatched =
          before.plan.feed.checkingMatches[entry.id] != nil && feed.checkingMatches[entry.id] == nil
        if !unmatched
          || settled().contains(where: { $0.key == row.id && $0.transaction == entry.id })
        {
          // On a balance someone types, undo puts the payment back into checking.
          guard !feed.checkingLinked,
            before.plan.cashHistory.contains(where: {
              renamed($0.id) == row.id && $0.date >= plan.checkingDate
            })
          else { return row }
          row.returned = true
        }
      }
      add(-row.amount, to: row.account)
      return row.returned == true ? row : nil
    }

    // Credit a payment when it clears. An account chosen later doesn't get old ones,
    // because its balance already includes them.
    if let before {
      let earlier = Dictionary(
        before.plan.schedules.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
      // The same schedule before this change, or the part it continues.
      func prior(_ schedule: CashSchedule) -> CashSchedule? {
        earlier[schedule.id] ?? schedule.continues.flatMap { earlier[$0] }
      }
      // Entries that had already paid for something. An edit can write that down as a
      // match, which moves no money.
      var knownBefore: Set<String>?
      func known() -> Set<String> {
        if let knownBefore { return knownBefore }
        let rows = Set(settled(before.plan).map(\.transaction))
        knownBefore = rows
        return rows
      }
      var targets = [UUID: (schedule: CashSchedule, account: Account)]()
      for schedule in plan.schedules where schedule.rule.amount < 0 {
        guard let id = schedule.saveTo, prior(schedule).map({ $0.saveTo == id }) != false,
          let account = finances.accounts.first(where: { $0.id == id }), !feed.supplies(account)
        else { continue }
        targets[schedule.id] = (schedule, account)
      }
      if !targets.isEmpty || !transfers.isEmpty {
        func target(_ key: String) -> (schedule: CashSchedule, account: Account)? {
          UUID(uuidString: String(key.prefix(36))).flatMap { targets[$0] }
        }
        for key in undone.subtracting(recorded).sorted() {
          guard let target = target(key) else { continue }
          transfers.append(SavingsTransfer(id: key, account: target.account.id, amount: 0))
        }
        for key in cleared.sorted() {
          let old = transfers.firstIndex { $0.id == key }
          // The bank already took this one, so marking it cleared can't take it again.
          if !feed.checkingLinked, let old, transfers[old].returned != true,
            transfers[old].amount != 0, transfers[old].transaction != nil
          {
            plan.cashHistory.removeAll { $0.id == key }
          }
          guard let target = target(key), old.map({ transfers[$0].returned == true }) != false
          else { continue }
          let entry =
            feed.checkingMatches.first { $0.value.key == key }.flatMap {
              feed.records[$0.key]?.transaction
            }
          if let entry, known().contains(entry.id) { continue }
          // The bank only holds this one so far. Savings get it when it posts.
          if entry?.pending == true { continue }
          let proof =
            entry?.id ?? old.flatMap { transfers[$0].transaction }
            ?? (transfers.isEmpty ? nil : settled().first { $0.key == key }?.transaction)
          if transfers.contains(where: { $0.id != key && $0.transaction == proof && proof != nil })
          {
            continue
          }
          let amount =
            entry?.amount ?? plan.cashHistory.last { $0.id == key }?.amount
            ?? target.schedule.rule.amount
          guard amount < 0 else { continue }
          if let old { transfers.remove(at: old) }
          // Made before either balance was entered, so nothing moves now.
          let made =
            entry.map { cal.startOfDay(for: $0.date) }
            ?? plan.cashHistory.last { $0.id == key }?.date
          if entry == nil || old == nil, let made,
            made < finances.lastEntered(target.account.id)
              || (entry == nil && !feed.checkingLinked && made < plan.checkingDate)
          {
            transfers.append(SavingsTransfer(id: key, account: target.account.id, amount: 0))
            continue
          }
          transfers.append(
            SavingsTransfer(
              id: key, account: target.account.id, amount: -amount,
              transaction: entry?.id ?? (old == nil ? nil : proof)))
          add(-amount, to: target.account.id)
        }

        func posted(_ p: Plan) -> Int {
          p.feed.records.values.filter { !$0.transaction.pending }.count
        }
        let old = before.plan
        // Correcting a date or amount can match an entry that already posted.
        let revised = targets.values.contains { target in
          guard let was = earlier[target.schedule.id]?.rule else { return false }
          let now = target.schedule.rule
          return was.start != now.start || was.amount != now.amount || was.name != now.name
            || was.frequency != now.frequency || was.until != now.until || was.active != now.active
        }
        if revised || old.today != plan.today || old.feed.lastSync != feed.lastSync
          || old.cleared != plan.cleared || posted(old) != posted(plan)
        {
          for row in settled() where row.amount < 0 {
            let i = transfers.firstIndex { $0.id == row.key }
            if let i, transfers[i].amount != 0 {
              // The posted amount replaces the scheduled one, on both sides.
              guard transfers[i].transaction ?? row.transaction == row.transaction,
                transfers[i].returned != true,
                !transfers.contains(where: { $0.id != row.key && $0.transaction == row.transaction }
                )
              else { continue }
              add(-row.amount - transfers[i].amount, to: transfers[i].account)
              transfers[i].amount = -row.amount
              transfers[i].transaction = row.transaction
              for j in plan.cashHistory.indices where plan.cashHistory[j].id == row.key {
                plan.cashHistory[j].amount = row.amount
              }
              continue
            }
            guard let target = targets[row.schedule], prior(target.schedule) != nil,
              !known().contains(row.transaction),
              !transfers.contains(where: { $0.transaction == row.transaction }),
              row.date >= finances.lastEntered(target.account.id)
            else { continue }
            if let i { transfers.remove(at: i) }
            transfers.append(
              SavingsTransfer(
                id: row.key, account: target.account.id, amount: -row.amount,
                transaction: row.transaction))
            add(-row.amount, to: target.account.id)
          }
        }
      }
    }
    if transfers != finances.transfers ?? [] { finances.transfers = Array(transfers.suffix(5000)) }
  }
}

extension Finances {
  // A payment that left checking before someone typed the balance, or the bank last
  // reported it, is already in it.
  fileprivate func lastEntered(_ id: UUID) -> Date {
    points(for: id).last { $0.source != .transfer && $0.source != .price }?.day ?? .distantPast
  }
}

extension Account {
  fileprivate func isSame(as other: Account) -> Bool {
    id == other.id && balance == other.balance && kind == other.kind && name == other.name
      && bankAccount == other.bankAccount && bankUpdated == other.bankUpdated
      && bankHoldings == other.bankHoldings
  }
}

// MARK: - Schedules

extension CashSchedule {
  // A payment whose name says it moves money into savings.
  var soundsLikeSaving: Bool {
    let words = Set(
      rule.name.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init))
    return !words.isDisjoint(with: [
      "savings", "saving", "save", "autosave", "invest", "investing", "investment", "investments",
      "brokerage", "ira", "roth", "401k",
    ])
  }
}

extension Plan {
  // Savings payments with no account to receive them. The sample leaves one on purpose.
  var unassignedSavings: [CashSchedule] {
    guard !isDemo else { return [] }
    return schedules.filter {
      $0.rule.amount < 0 && $0.rule.active && $0.saveTo == nil && $0.saveToBank == nil
        && $0.soundsLikeSaving && $0.rule.until >= today
    }
  }

  // Repeating bills from checking, without money that goes into savings.
  var repeatingBills: [CashSchedule] {
    schedules.filter {
      $0.rule.monthlyAmount < 0 && $0.rule.active && $0.rule.until >= today && $0.saveTo == nil
        && $0.saveToBank == nil && !$0.soundsLikeSaving
    }
  }

  // What those come to in an average month.
  var monthlyBills: Int { repeatingBills.reduce(0) { $0 - $1.rule.monthlyAmount } }
}

// MARK: - Sample

extension Finances {
  // The sample household with eighteen months behind it, so its chart has a past.
  static var sample: Finances {
    var f = Finances()
    func edit(_ name: String, _ owner: Int, _ change: (inout Account) -> Void) {
      if let i = f.accounts.firstIndex(where: { $0.name == name && $0.owner == owner }) {
        change(&f.accounts[i])
      }
    }
    edit("Chase Savings", 0) {
      $0.contribution = 5000
      $0.targetDate = day(9, 30)
    }
    edit("Cash Reserve", 0) {
      $0.contribution = 15000
      $0.yearlyReturn = 400
      $0.targetDate = day(12, 31).plus(365)
    }
    edit("Chase Savings", 1) { $0.contribution = 7500 }
    edit("Cash Reserve", 1) {
      $0.contribution = 12000
      $0.yearlyReturn = 400
    }
    edit("IRA", 0) { $0.contribution = 40000 }
    edit("IRA", 1) { $0.contribution = 50000 }

    // Thousandths above or below a steady climb. Fixed, so the sample never changes.
    let sway = [0, 6, -7, 12, 3, -10, 8, 15, -6, 2, 13, -12, 5, 9, -4, 7, 1, -9, 4]
    var rows = [BalancePoint]()
    for account in f.accounts {
      for back in (0...18).reversed() {
        let now = account.value
        let past: Int
        if account.kind.invested {
          past = now * (1000 - 13 * back + (back == 0 ? 0 : sway[back])) / 1000
        } else if account.kind == .cash {
          past = max(now / 5, now - (account.contribution ?? 0) * back)
        } else {
          past = now * (1000 + 9 * back) / 1000
        }
        let date = cal.date(byAdding: .month, value: -back, to: snapshot)!
        if rows.last?.account == account.id, rows.last?.cents == past { continue }
        rows.append(
          BalancePoint(
            account: account.id, day: date, cents: past, source: back == 18 ? .start : .edit))
      }
    }
    f.history = rows
    return f
  }
}
