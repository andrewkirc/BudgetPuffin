// SPDX-License-Identifier: MPL-2.0
import Foundation

// Loans the bank sends. Each one keeps a single debt current: your home's loan for a
// mortgage, or an entry on Debt payoff for anything else. The rules are the ones linked
// savings accounts follow, and BudgetBook.settleSavings runs both.

// Where a loan is kept. The second home is only a comparison and stays out of net worth,
// so a real loan never goes there.
enum LoanPlace: Hashable {
  case home
  case debt(UUID)
}

struct LoanOffer: Identifiable {
  let bank: BankAccount
  // Debts already entered that could be the same loan, the likely one first.
  let matches: [LoanPlace]
  let likely: LoanPlace?
  // Probably here already, by name or for nearly the same amount.
  let familiar: Bool
  var id: String { bank.id }
}

// Words that say what a loan is for.
private func mentions(_ text: String, _ terms: [String]) -> Bool {
  let words = text.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
  return terms.contains { " \(words) ".contains(" \($0) ") }
}
private let homeLoans = ["mortgage", "mortgages", "mtg", "home loan"]
private let otherLoans = [
  "auto", "car", "vehicle", "truck", "boat", "rv", "student", "personal",
  "heloc", "equity", "second", "2nd", "line of credit",
]

// A payment or a bill for a loan, whoever the lender is.
func namesLoan(_ text: String) -> Bool {
  mentions(text, homeLoans + ["loan", "loans", "lending", "heloc", "line of credit"])
}

// Paid along with a mortgage, but not the mortgage itself.
private let mortgageCover = ["mortgage insurance", "mortgage protection", "pmi"]

extension CashSchedule {
  var isLoan: Bool { paysLoan != nil || namesLoan(rule.name + " " + (rule.merchant ?? "")) }
  fileprivate var soundsLikeMortgage: Bool {
    let text = rule.name + " " + (rule.merchant ?? "")
    return mentions(text, homeLoans) && !mentions(text, otherLoans + mortgageCover)
  }
}

extension BankAccount {
  // Some lenders send what you owe as a negative balance and others as a positive one.
  var owed: Int { abs(balance) }

  // A mortgage goes with your home. The account's own name wins over its lender's.
  var isMortgage: Bool { !mentions(accountName, otherLoans) && mentions(name, homeLoans) }
}

// What goes into a loan each month, from the loan's own entries. Two equal payments about a
// month apart are the least that shows it. A single one could be a payoff or a little extra,
// unless it's the payment already known.
func usualLoanPayment(_ rows: [BankTransaction], known: Int? = nil) -> Int? {
  let paid = Dictionary(grouping: rows.filter { !$0.pending && $0.amount > 0 }, by: \.amount)
    .mapValues { $0.map(\.date).sorted() }
  let monthly = paid.filter { cents, dates in
    let days = dates.last!.timeIntervalSince(dates[0]) / 86400 / Double(max(1, dates.count - 1))
    return cents == known || (24...38).contains(days)
  }
  guard let latest = monthly.values.compactMap(\.last).max() else { return nil }
  // One that stopped has been replaced. Of those still coming in, any extra is the smaller one.
  return monthly.filter { latest.timeIntervalSince($0.value.last!) <= 38 * 86400 }.keys.max()
}

extension BankFeed {
  // Accounts the person marked as loans, with a balance we can use.
  var loanBalances: [BankAccount] {
    guard linked else { return [] }
    let ids = loans
    return accounts.filter { ids.contains($0.id) && $0.currency == "USD" && $0.issue == nil }
  }

  // The same meaning as for savings accounts in SavingsModel.swift.
  func supplies(_ debt: Debt) -> Bool {
    linked && debt.bankAccount.map(loans.contains) == true
  }
  func updates(_ debt: Debt) -> Bool {
    supplies(debt) && accounts.contains { $0.id == debt.bankAccount }
  }

  mutating func noteLoanPayments(_ rows: [BankTransaction]) {
    let ids = loans
    let grouped = Dictionary(grouping: rows, by: \.account)
    for i in accounts.indices where ids.contains(accounts[i].id) {
      let paid = grouped[accounts[i].id] ?? []
      let known = accounts[i].loanPayment
      accounts[i].loanPayment = usualLoanPayment(paid, known: known) ?? known
    }
  }
}

extension Finances {
  // Every loan that counts toward net worth.
  var loanPlaces: [LoanPlace] { [.home] + debts.map { .debt($0.id) } }

  subscript(_ place: LoanPlace) -> Debt? {
    get {
      switch place {
      case .home: home.loan
      case .debt(let id): debts.first { $0.id == id }
      }
    }
    set {
      switch place {
      case .home: home.loan = newValue ?? .unknownHome
      case .debt(let id):
        guard let i = debts.firstIndex(where: { $0.id == id }) else { return }
        if let newValue { debts[i] = newValue } else { debts.remove(at: i) }
      }
    }
  }

  func place(of bank: String) -> LoanPlace? {
    loanPlaces.first { self[$0]?.bankAccount == bank }
  }

  fileprivate func loan(_ id: UUID) -> Debt? {
    home.loan.id == id ? home.loan : debts.first { $0.id == id }
  }

  // Ask before adding a loan that may already be here.
  func loanOffers(_ feed: BankFeed) -> [LoanOffer] {
    feed.loanBalances.compactMap { bank in
      guard leftOut?.contains(bank.id) != true, place(of: bank.id) == nil else { return nil }
      let names = [bank.name, bank.accountName, bank.title].map { $0.lowercased() }
      func near(_ place: LoanPlace) -> Bool { isNear(bank.owed, self[place]?.amount ?? 0) }
      let open = loanPlaces.filter { place in
        guard let debt = self[place], debt.amount > 0, !feed.updates(debt) else { return false }
        // A car loan isn't the home's loan, unless it's for nearly the same amount.
        return place != .home || bank.isMortgage || near(place)
      }
      let close = open.filter(near)
      let likely =
        bank.isMortgage && open.contains(.home)
        ? .home
        : open.first { names.contains(self[$0]?.name.lowercased() ?? "") }
          ?? (close.count == 1 ? close[0] : nil)
      return LoanOffer(
        bank: bank, matches: open.filter { $0 == likely } + open.filter { $0 != likely },
        likely: likely,
        familiar: likely != nil
          || open.contains { near($0) || bank.sharesName(with: self[$0]?.name ?? "") })
    }
  }

  func hiddenLoans(_ feed: BankFeed) -> [BankAccount] {
    feed.loanBalances.filter { leftOut?.contains($0.id) == true && place(of: $0.id) == nil }
  }

  // Count a loan the bank sends, or let it update one that's here. A loan follows one bank
  // account at a time, so a second one is refused and nothing changes.
  @discardableResult
  mutating func trackLoan(_ bank: BankAccount, linking place: LoanPlace? = nil, _ feed: BankFeed)
    -> Bool
  {
    guard self.place(of: bank.id) == nil else { return false }
    if let place {
      guard var debt = self[place], !feed.updates(debt) else { return false }
      debt.follow(bank)
      self[place] = debt
    } else if bank.isMortgage && home.loan.amount == 0 && home.loan.bankAccount == nil {
      home.loan.follow(bank)
      // Whatever stood here was for no loan at all. Ask for the real terms.
      if home.loan.apr == 0 { home.loan.rate = nil }
      if home.months == 360 { home.term = nil }
    } else {
      let taken = Set(debts.map { $0.name.lowercased() })
      let name = taken.contains(bank.title.lowercased()) ? bank.name : bank.title
      var debt = Debt(
        name: String(name.prefix(80)), owner: Member.owner, amount: 0, apr: 0, payment: 0,
        rateUnknown: true)
      debt.follow(bank)
      debts.append(debt)
    }
    leftOut?.remove(bank.id)
    return true
  }

  // Save an edited debt. The bank can send a newer balance while the editor is open.
  mutating func save(_ draft: Debt, opened: Debt) {
    if let card = draft.card {
      cardPlans[card] = draft
      // A card joins the page here and not when the editor opens, so Cancel changes nothing.
      if !modelCards { carriedCards = (carriedCards ?? []).union([card]) }
    } else if let i = debts.firstIndex(where: { $0.id == draft.id }) {
      var next = draft
      if draft.bankAccount == opened.bankAccount {
        if draft.amount == opened.amount { next.amount = debts[i].amount }
        if draft.payment == opened.payment {
          next.payment = debts[i].payment
          if draft.bill == opened.bill { next.bill = debts[i].bill }
        }
        next.ownPayment = debts[i].ownPayment
        next.bankAccount = debts[i].bankAccount
        next.bankUpdated = debts[i].bankUpdated
        next.bankPayment = debts[i].bankPayment
      }
      debts[i] = next
    } else {
      debts.append(draft)
    }
  }

  // A loan's name doesn't always say what it's for, so it can move.
  mutating func moveHomeLoan(named name: String) {
    var debt = home.loan
    debt.id = UUID()
    debt.name = name
    debts.append(debt)
    home.loan = .unknownHome
    home.term = nil
  }

  mutating func makeHomeLoan(_ id: UUID) {
    guard home.loan.amount == 0, var debt = self[.debt(id)] else { return }
    debts.removeAll { $0.id == id }
    debt.name = home.loan.name
    debt.owner = home.loan.owner
    home.loan = debt
    if home.months == 360 { home.term = nil }
  }

  // What someone still has to pay each month without income: repeating bills from checking,
  // and payments on the mortgage and bank loans that none of those bills covers.
  func essentials(_ p: Plan) -> [Essential] {
    let bills = p.repeatingBills
    let loans = loanPlaces.compactMap { place -> Essential? in
      let payment = monthlyPayment(place)
      guard let debt = self[place], debt.owner == Member.owner, debt.amount > 0, payment > 0
      else { return nil }
      let added = "Added because none of these bills pays it. "
      if place == .home {
        guard mortgageBill(p) == .none else { return nil }
        return Essential(
          name: "Mortgage", cents: payment,
          note: added
            + (debt.payment == 0
              ? "Worked out from the rate and months left, without taxes or insurance."
              : debt.bankAccount != nil && debt.payment == debt.bankPayment
                ? "Your bank shows this payment." : "The amount is on Mortgage."))
      }
      guard debt.bankAccount != nil,
        !bills.contains(where: {
          $0.id == debt.bill || $0.rule.monthlyAmount == -payment
        }), p.bills(paying: debt).isEmpty
      else { return nil }
      return Essential(
        name: debt.name, cents: payment, note: added + "The amount is on Debt payoff.")
    }
    return bills.map { Essential(name: $0.rule.name, cents: -$0.rule.monthlyAmount) } + loans
  }

  // Whether repeating bills already are the mortgage payment. When these bills could be and
  // nothing settles it, the payment isn't counted until someone chooses.
  enum MortgageBill: Equatable {
    case paid([CashSchedule])
    case none
    case unsure([CashSchedule])
    var paying: [CashSchedule]? { if case .paid(let bills) = self { bills } else { nil } }
  }

  func mortgageBill(_ p: Plan) -> MortgageBill {
    let loan = home.loan
    let payment = monthlyPayment(.home)
    let taken = Set(debts.compactMap(\.bill))
    let said = loan.otherBills ?? []
    let bills = p.repeatingBills
    if let bill = bills.first(where: { $0.id == loan.bill }) { return .paid([bill]) }
    let paying = p.bills(paying: loan)
    if !paying.isEmpty { return .paid(paying) }
    let open = bills.filter {
      $0.paysLoan == nil && !taken.contains($0.id)
        // Editing a series can carry it on as a new one, any number of times.
        && !p.lineage(of: $0).contains {
          said.contains($0.id) || $0.continues.map(said.contains) == true
        }
    }
    let named = open.filter(\.soundsLikeMortgage)
    // With no amount to compare, a name is a reason to ask and not an answer.
    guard payment > 0 else { return named.isEmpty ? .none : .unsure(named) }
    if let bill = open.first(where: { -$0.rule.monthlyAmount == payment }) { return .paid([bill]) }
    // Taxes and insurance can make a bill larger than the loan's own figure, but not smaller.
    let large = open.filter { -$0.rule.monthlyAmount >= payment - payment / 10 }
    if named.count == 1, large.contains(named[0]) { return .paid(named) }
    let could = open.filter { large.contains($0) || named.contains($0) }
    return could.isEmpty ? .none : .unsure(could)
  }

  // How Emergency fund counts the payment, shown under it on Mortgage.
  func mortgageNote(_ p: Plan) -> String {
    let payment = home.loan.payment
    switch mortgageBill(p) {
    case .paid(let bills):
      let names = ListFormatter.localizedString(byJoining: bills.map(\.rule.name))
      return (bills.count == 1 ? "Your bill \(names) pays" : "Your bills \(names) pay")
        + " this, \(bills.monthly.usd) a month. Emergency fund counts it once."
        + (payment == 0 ? " You can leave this empty." : "")
        + (home.ready && bills.monthly > home.payment ? " It can include taxes and insurance." : "")
    case .unsure:
      return "One of your bills may already pay this. Choose it here or on Emergency fund."
    case .none where payment > 0:
      return "Emergency fund uses this. It can include taxes and insurance."
    case .none:
      return home.ready
        ? "Until you add it, Emergency fund uses \(home.payment.usd), your principal and interest."
        : "Emergency fund uses this once you add it."
    }
  }

  // Until someone knows what the mortgage takes, its rate and time left give the principal
  // and interest.
  func monthlyPayment(_ place: LoanPlace) -> Int {
    let known = self[place]?.payment ?? 0
    return known == 0 && place == .home && home.ready ? home.payment : known
  }

  // The mortgage and bank loans whose monthly payment nobody knows yet, and no bill shows.
  func loansWithoutPayment(_ p: Plan) -> [String] {
    loanPlaces.compactMap { place in
      guard let debt = self[place], place == .home || debt.bankAccount != nil,
        debt.owner == Member.owner, debt.amount > 0, monthlyPayment(place) == 0,
        p.bills(paying: debt).isEmpty
      else { return nil }
      return place == .home ? "your mortgage" : debt.name
    }
  }
}

// One line of what someone has to pay each month. The note says where it's from when it
// isn't one of their bills.
struct Essential {
  var name: String
  var cents: Int
  var note: String?
}

extension Debt {
  static var unknownHome: Debt {
    Debt(name: "Home", owner: Member.owner, amount: 0, apr: 0, payment: 0, rateUnknown: true)
  }

  fileprivate mutating func follow(_ bank: BankAccount) {
    bankAccount = bank.id
    bankUpdated = bank.updated
    amount = bank.owed
    follow(payment: bank.loanPayment, known: nil)
  }

  // A payment someone typed or cleared stays. One the bank showed follows the bank. Older
  // budgets didn't note what the bank showed, so they say what was `known`.
  fileprivate mutating func follow(payment sent: Int?, known: Int?) {
    guard let sent else { return }
    if ownPayment != true {
      if payment == bankPayment ?? known ?? 0 {
        payment = sent
      } else if hasOwnPayment {
        ownPayment = true
      }
    }
    bankPayment = sent
  }

  // How a bill names the loan it was seen paying, with or without a bank.
  fileprivate var payee: String { bankAccount ?? id.uuidString }

  // Keep the loan and its balance, and stop taking new ones from the bank.
  mutating func stopBankUpdates() {
    bankAccount = nil
    bankUpdated = nil
  }
}

extension Plan {
  // Payments from checking that repeat and could be what pays a loan.
  var loanBills: [CashSchedule] {
    guard !isDemo else { return [] }
    return repeatingBills.filter { $0.rule.frequency != .once && $0.alone != true }
  }

  // The bills this loan's payment already is: the ones the bank showed landing there, whatever
  // the loan itself reports. Or else the only one that names its lender, when nothing else you
  // have is at that bank and the amounts are close.
  func bills(paying debt: Debt) -> [CashSchedule] {
    let seen = loanBills.filter { $0.paysLoan == debt.payee }
    guard seen.isEmpty, let bank = debt.bankAccount,
      let loan = feed.accounts.first(where: { $0.id == bank })
    else { return seen }
    let lender = loan.bankName
    let name = CardText.squashed(lender.components(separatedBy: "(")[0])
    let skipped = Set(feed.preferences.filter { $0.value == .skip }.keys)
    guard name.count >= 5,
      feed.accounts.filter({ $0.bankName == lender && !skipped.contains($0.id) }).count == 1
    else { return [] }
    let named = loanBills.filter {
      let over = -$0.rule.monthlyAmount - debt.payment
      return $0.paysLoan == nil
        && CardText.squashed($0.rule.name + " " + ($0.rule.merchant ?? "")).contains(name)
        // Taxes and insurance can come on top of what a mortgage's lender counts.
        && (debt.payment == 0 || abs(over) <= debt.payment / 10 || (loan.isMortgage && over > 0))
    }
    return named.count == 1 ? named : []
  }

  // Editing a series can carry it on as a new one. This is the part of it in `bills`, or else
  // the last one. Nil means the bill is gone.
  fileprivate func carriedOn(_ id: UUID, in bills: [CashSchedule]) -> CashSchedule? {
    var id = id
    var seen = Set<UUID>()
    while seen.insert(id).inserted, let next = follower(of: id) { id = next.id }
    guard let last = schedules.first(where: { $0.id == id }) else { return nil }
    let parts = Set(lineage(of: last).map(\.id))
    return bills.first { parts.contains($0.id) } ?? last
  }
}

extension BudgetBook {
  // Part of settleSavings. Update linked loans, add new ones, and keep each payment in step
  // with the bill that makes it.
  mutating func settleLoans(after before: BudgetBook?) {
    let feed = plan.feed
    let old = before?.finances
    if let old { noteOwnPayments(since: old) }
    if feed.linked {
      // Money counted in checking, on a card or as savings can't also be a loan.
      let elsewhere = Set(feed.mapping.keys)
        .union(feed.preferences.filter { $0.value != .skip }.keys)
      for place in finances.loanPlaces
      where finances[place]?.bankAccount.map(elsewhere.contains) == true { finances[place] = nil }
      if let old, before?.plan.feed.id == feed.id {
        for bank in old.loanPlaces.compactMap({ old[$0]?.bankAccount })
        where finances.place(of: bank) == nil && !elsewhere.contains(bank) {
          // Someone removed it or stopped its updates. The next refresh leaves it alone.
          finances.leaveOut(bank)
        }
      }
      for bank in feed.loanBalances {
        // Choosing the type again is a clear request to see the loan.
        let chosen = before.map { !$0.plan.feed.loans.contains(bank.id) } ?? false
        if chosen { finances.leftOut?.remove(bank.id) }
        if let place = finances.place(of: bank.id), var debt = finances[place] {
          guard bank.updated >= debt.bankUpdated ?? .distantPast else { continue }
          debt.amount = bank.owed
          debt.bankUpdated = bank.updated
          debt.follow(
            payment: bank.loanPayment,
            known: before?.plan.feed.accounts.first { $0.id == bank.id }?.loanPayment)
          if debt != finances[place] { finances[place] = debt }
        } else if before == nil || chosen || old?.leftOut?.contains(bank.id) == true,
          finances.loanOffers(feed).first(where: { $0.id == bank.id })?.matches.isEmpty == true
        {
          // New here, and nothing already entered could be the same loan.
          finances.trackLoan(bank, feed)
        }
      }
    }

    // Connecting again can give a loan a new id, and someone can stop its updates. The bills
    // seen paying it go along.
    for debt in finances.loanPlaces.compactMap({ finances[$0] }) {
      guard let last = old?.loan(debt.id)?.payee, last != debt.payee else { continue }
      for i in plan.schedules.indices where plan.schedules[i].paysLoan == last {
        plan.schedules[i].paysLoan = debt.payee
      }
    }

    let bills = plan.loanBills
    let earlier = Set((before?.plan.schedules ?? []).map(\.id))
    for place in finances.loanPlaces {
      guard var debt = finances[place] else { continue }
      if let id = debt.bill {
        let bill = plan.carriedOn(id, in: bills)
        debt.bill = bill?.id
        if bill == nil { debt.ownPayment = false }
        if let bill, bills.contains(where: { $0.id == bill.id }) {
          debt.payment = -bill.rule.monthlyAmount
        }
      } else if let bank = debt.bankAccount, !debt.hasOwnPayment {
        // Look only when the loan or the bill is new, so a choice someone made isn't changed
        // later.
        let fits = payers(of: debt)
        let taken = finances.loanPlaces.contains { finances[$0]?.bill == fits.first?.id }
        if fits.count == 1, !taken, old?.place(of: bank) == nil || !earlier.contains(fits[0].id) {
          debt.bill = fits[0].id
          debt.payment = -fits[0].rule.monthlyAmount
          debt.ownPayment = nil
        }
      }
      if debt != finances[place] { finances[place] = debt }
    }
  }

  // The bill that pays this loan, or any bill for the same payment to the cent.
  private func payers(of debt: Debt) -> [CashSchedule] {
    let paying = plan.bills(paying: debt)
    guard paying.isEmpty, debt.payment > 0,
      plan.feed.accounts.first(where: { $0.id == debt.bankAccount })?.loanPayment == debt.payment
    else { return paying }
    return plan.loanBills.filter { $0.rule.monthlyAmount == -debt.payment }
  }

  // Turning down the bill that pays a loan is an answer, and so is changing the payment its
  // bank showed. Choosing a bill takes that back. So does typing what the bank shows, unless
  // a bill would come with it.
  private mutating func noteOwnPayments(since old: Finances) {
    for place in finances.loanPlaces {
      guard var debt = finances[place], let was = old.loan(debt.id) else { continue }
      // An amount someone types replaces the bill, even one that's paused.
      if debt.bill == was.bill, debt.payment != was.payment, debt.bankPayment == was.bankPayment {
        debt.bill = nil
      }
      if debt.bill != nil {
        debt.ownPayment = nil
      } else if was.bill != nil {
        debt.ownPayment = true
      } else if debt.payment != was.payment, debt.bankPayment == was.bankPayment {
        let follows = debt.payment == debt.bankPayment ?? 0 && payers(of: debt).isEmpty
        debt.ownPayment = follows ? nil : true
      }
      if debt != finances[place] { finances[place] = debt }
    }
  }
}
