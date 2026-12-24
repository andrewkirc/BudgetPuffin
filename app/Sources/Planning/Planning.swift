// SPDX-License-Identifier: MPL-2.0
import Foundation

// Money is in cents. Rates are in basis points and quantities in millionths.
struct Holding: Identifiable, Codable {
  var id = UUID()
  var symbol: String
  var units: Int
  var price: Int
  var value: Int { Int((Double(units) / 1e6 * Double(price)).rounded()) }
}
enum AssetKind: String, CaseIterable, Codable {
  case cash = "Cash"
  case market = "Investments"
  case retirement = "Retirement"
  case vehicle = "Vehicles"
  case other = "Other assets"
  var invested: Bool { self == .market || self == .retirement }
  // Money you put away. Vehicles and property count toward net worth only.
  var saved: Bool { self == .cash || invested }
  // Stored names stay as they are, so older budgets open. These are the words people read.
  var title: String {
    switch self {
    case .cash: "Savings"
    case .market: "Investments"
    default: rawValue
    }
  }
}
struct Account: Identifiable, Codable {
  var id = UUID()
  var name: String
  var owner: Int
  var kind: AssetKind
  var balance: Int = 0
  var target: Int = 0
  var locked: Int = 0
  var holdings: [Holding] = []
  // Optional, because budgets saved before 0.6.0 don't have these.
  var contribution: Int?  // Cents a month, when no schedule saves into this account.
  var yearlyReturn: Int?  // Basis points a year. Nil follows the type's default.
  var targetDate: Date?
  // The bank account that supplies this balance. Kept after a disconnect so that
  // connecting again updates this account and doesn't add a second one.
  var bankAccount: String?
  var bankUpdated: Date?
  // What the bank lists inside the account. It explains the balance and never adds to it.
  // Holdings someone typed stay in `holdings`.
  var bankHoldings: [BankHolding]?
  var holdingsValue: Int { holdings.reduce(0) { $0 + $1.value } }
  // A bank balance already includes the holdings.
  var value: Int { bankAccount == nil ? balance + holdingsValue : balance }
  var available: Int { kind == .cash ? max(0, value - locked) : 0 }
  var gap: Int { max(0, target - value) }
  func pace(_ months: Int) -> Int { (gap + months - 1) / months }
}

struct Debt: Identifiable, Codable, Equatable {
  var id = UUID()
  var name: String
  var owner: Int
  var amount: Int
  var apr: Int
  var payment: Int
  var extra: Int = 0
  var limit: Int = 0
  var card: Card?
  // Optional, because older budgets don't have these. A rate nobody entered isn't 0%.
  var rateUnknown: Bool?
  // The bank loan that supplies the balance. Kept after a disconnect, like a savings account's.
  var bankAccount: String?
  var bankUpdated: Date?
  var bill: UUID?  // The repeating bill that pays it, which sets the payment.
  // The payment the bank last showed. While `payment` still matches, nobody changed it.
  var bankPayment: Int?
  // True once someone enters their own amount. No bill or bank changes it then. False when
  // it's left over from a bill that's gone. Older budgets don't say.
  var ownPayment: Bool?
  var hasOwnPayment: Bool { ownPayment ?? (bill == nil && payment != bankPayment ?? 0) }
  var otherBills: Set<UUID>?  // Bills someone said don't pay it.
  var rate: Int? {
    get { rateUnknown == true ? nil : apr }
    set {
      apr = newValue ?? 0
      rateUnknown = newValue == nil ? true : nil
    }
  }
  func payment(for months: Int) -> Int {
    guard apr > 0 else { return (amount + months - 1) / months }
    let rate = Double(apr) / 120000
    return Int(ceil(Double(amount) * rate / (1 - pow(1 + rate, -Double(months)))))
  }
  struct Period {
    var left: Int
    var principal: Int
    var interest: Int
  }
  // A scheduled term adjusts the last installment for cent-rounding.
  func schedule(_ monthly: Int, term: Int? = nil) -> [Period] {
    var left = amount
    var rows = [Period]()
    for n in 1...(term ?? 1200) {
      if left == 0 { break }
      let interest = Int((Double(left) * Double(apr) / 120000).rounded())
      let principal = n == term ? left : min(left, monthly - interest)
      if principal < 0 || (principal == 0 && term == nil) { break }
      left -= principal
      rows.append(Period(left: left, principal: principal, interest: interest))
    }
    return rows
  }
  func payoff(_ monthly: Int) -> (months: Int, interest: Int)? {
    if amount == 0 { return (0, 0) }
    let rows = schedule(monthly)
    guard rows.last?.left == 0 else { return nil }
    return (rows.count, rows.reduce(0) { $0 + $1.interest })
  }

  enum Outlook: Equatable {
    case paidOff, needsRate, needsPayment, never
    case done(months: Int, interest: Int)
  }
  // Nothing is worked out from a rate or payment that nobody entered.
  var outlook: Outlook {
    if amount == 0 { return .paidOff }
    if rate == nil { return .needsRate }
    if payment + extra == 0 { return .needsPayment }
    return payoff(payment + extra).map { .done(months: $0.months, interest: $0.interest) } ?? .never
  }
}

struct Home: Codable, Equatable {
  var value = BudgetSeed.homeValue, appreciation = 300, months = 315
  var loan = Debt(
    name: "Townhome", owner: 0, amount: BudgetSeed.homePrincipal, apr: 325, payment: 0)
  // Optional, because older budgets don't have it. True until someone enters the time left.
  var termUnknown: Bool?
  var term: Int? {
    get { termUnknown == true ? nil : months }
    set {
      months = newValue ?? 360
      termUnknown = newValue == nil ? true : nil
    }
  }
  // Payments, interest and equity ahead mean nothing without a rate and the time left.
  var ready: Bool { loan.amount == 0 || (loan.rate != nil && term != nil) }
  var equity: Int { value - loan.amount }
  var payment: Int { loan.payment(for: months) }
  var schedule: [Debt.Period] { loan.schedule(payment + loan.extra, term: months) }
  func projectedValue(_ years: Int) -> Int {
    Int((Double(value) * pow(1 + Double(appreciation) / 10000, Double(years))).rounded())
  }
  func equity(at years: Int, schedule: [Debt.Period]) -> Int {
    let n = min(years * 12, schedule.count)
    return projectedValue(years) - (n == 0 ? loan.amount : schedule[n - 1].left)
  }
}

struct Profile: Codable {
  var bills = 0, weekly = 0, weeks = 0, prepaid = 0, prepaidMonths = 0
  var homeCredit = 0, homeMonths = 0
  var age = 35, stop = 62, monthly = 0, raise = 0
  var ageConfirmed: Bool?
  // 35 and 62 are placeholders until someone enters an age. New budgets say so with false.
  // Older ones say nothing, and there a deposit counted as an answer too.
  var hasAge: Bool { ageConfirmed ?? (age != 35 || stop != 62 || monthly > 0) }
  // Without an age, deposits go on. The page asks for one.
  func deposits(in month: Int) -> Bool { !hasAge || age * 12 + month <= stop * 12 }
  // Smooth weekly benefits across months, without ever exceeding the week cap.
  func benefit(through month: Int) -> Int {
    weekly * min(weeks * 12, month * 52) / 12
  }
}

struct Safety {
  var cash: Int
  var people: [Profile]
  var bills: Int { people.reduce(0) { $0 + $1.bills } }
  func runway(benefits: Bool) -> Double? {
    guard bills > 0 else { return nil }
    var balance = cash
    if balance < 0 { return 0 }
    for m in 1...1200 {
      let cost = people.reduce(0) {
        $0
          + max(
            0,
            $1.bills - (m <= $1.prepaidMonths ? $1.prepaid : 0)
              - (m <= $1.homeMonths ? $1.homeCredit : 0))
      }
      let income =
        benefits ? people.reduce(0) { $0 + $1.benefit(through: m) - $1.benefit(through: m - 1) } : 0
      let outflow = cost - income
      if outflow > balance { return Double(m - 1) + Double(balance) / Double(outflow) }
      balance -= outflow
    }
    return 1200
  }
}

struct FuturePoint: Identifiable {
  let id: Int
  let portfolio: Int
  let equity: Int
  let real: Int
  let overflow: Bool
}

struct Finances: Codable {
  var accounts = BudgetSeed.accounts
  var debts = BudgetSeed.debts
  var cardPlans = [Card: Debt]()
  // Every card with a balance is on Debt payoff. Otherwise only the ones someone added.
  var modelCards = false
  var carriedCards: Set<Card>?
  func payoffDebts(_ p: Plan, owner: Int?) -> [Debt] {
    let standalone = debts.filter { owner == nil || $0.owner == owner }
    guard owner == nil || owner == 0 else { return standalone }
    return standalone
      + p.cards.compactMap { card -> Debt? in
        guard p.posted(card) > 0, modelCards || carriedCards?.contains(card) == true else {
          return nil
        }
        return cardDebt(card, p)
      }
  }
  // A card as a debt, with the terms someone entered. Asking for one doesn't add it.
  func cardDebt(_ card: Card, _ p: Plan) -> Debt {
    var terms = cardPlans[card] ?? Debt(
      id: card.id, name: "", owner: 0, amount: 0, apr: 0,
      payment: p.isDemo ? 20000 : 0, card: card, rateUnknown: p.isDemo ? nil : true)
    terms.name = p.cardName(card)
    terms.amount = p.posted(card)
    return terms
  }
  var home = Home()
  var second = Home(
    value: BudgetSeed.secondValue, appreciation: 300, months: 360,
    loan: Debt(
      name: "Second home", owner: 0, amount: BudgetSeed.secondPrincipal, apr: 600, payment: 0))
  var profiles = BudgetSeed.profiles
  var holdCards = true, mortgagePrepaid = BudgetSeed.prepaidHome, mortgageMonths = 2
  var goalMonths = 12, pooled = false
  var years = 31, rate = 850, inflation = 250, eventYear = 5, windfall = 0, cost = 0
  var alternative = 550
  var ownership = 50
  var coOwner: Int? = 1
  // Optional, because budgets saved before 0.6.0 don't have these.
  var history: [BalancePoint]?
  var transfers: [SavingsTransfer]?
  // Bank accounts someone removed from Savings or Debt payoff. A refresh must not add them back.
  var leftOut: Set<String>?
  // Whether Retirement counts investments outside retirement accounts. Nil in older budgets,
  // where it always did.
  var otherInvestments: Bool?
  var retirementScope: SavingsScope { otherInvestments == false ? .retirement : .investments }
  mutating func reconcile(_ ids: [Int]) {
    accounts.removeAll { !ids.contains($0.owner) }
    debts.removeAll { !ids.contains($0.owner) }
    profiles = profiles.filter { ids.contains($0.key) }
    for id in ids where profiles[id] == nil { profiles[id] = Profile(ageConfirmed: false) }
    if !ids.contains(coOwner ?? -1) {
      ownership = 100
      coOwner = ids.first { $0 != 0 }
    }
  }
  func part(_ amount: Int, _ owner: Int?) -> Int {
    guard let owner else { return amount }
    let first = share(amount, ownership)
    return owner == 0 ? first : owner == coOwner ? amount - first : 0
  }
  func summary(_ p: Plan, owner: Int?) -> Statement {
    let primary = owner == nil || owner == 0
    let cards = primary && !p.isDemo && p.feed.linked ? AutomaticBudget.cardCash(for: p) : nil
    return Statement(
      accounts: accounts.filter { owner == nil || $0.owner == owner },
      debts: debts.filter { owner == nil || $0.owner == owner },
      checking: primary ? p.currentChecking : 0,
      cards: primary ? p.cards.map(p.posted).reduce(0, +) : 0,
      pending: primary ? p.cards.map(p.pending).reduce(0, +) : 0,
      property: part(home.value, owner), mortgage: part(home.loan.amount, owner),
      leaving: cards?.leaving ?? 0, early: cards?.owedLess.values.reduce(0, +) ?? 0)
  }
  func safety(_ s: Statement, owner: Int?) -> Safety {
    let people = profiles.filter { owner == nil || owner == $0.key }.map { key, value in
      var copy = value
      copy.homeCredit = part(mortgagePrepaid, key)
      copy.homeMonths = mortgageMonths
      return copy
    }
    return Safety(
      cash: s.available - s.moving(afterCards: holdCards) - (holdCards ? s.cards + s.pending : 0),
      people: people)
  }
  // Yearly view of the same forecast the Savings page draws, plus the home. A rate
  // answers "what if every investment returned this?" Nil uses each account's own.
  func projection(_ p: Plan? = nil, owner: Int?, rate: Int? = nil) -> [FuturePoint] {
    projection(
      from: outlook(p, owner: owner, scope: retirementScope, months: years * 12, rate: rate),
      owner: owner)
  }
  func projection(from outlook: SavingsOutlook, owner: Int?) -> [FuturePoint] {
    // Equity needs both a value and the loan's real terms.
    let known = home.value > 0 && home.ready
    let rows = known ? home.schedule : []
    return (0...years).map { year in
      let balance = outlook.balances[year * 12]
      let worth = home.projectedValue(year)
      return FuturePoint(
        id: year, portfolio: balance,
        equity: known
          ? part(worth, owner) - part(worth - home.equity(at: year, schedule: rows), owner) : 0,
        real: Int((Double(balance) / pow(1 + Double(inflation) / 10000, Double(year))).rounded()),
        overflow: outlook.overflow.map { year * 12 >= $0 } ?? false)
    }
  }
}

struct Statement {
  let accounts: [Account], debts: [Debt]
  let checking: Int, cards: Int, pending: Int, property: Int, mortgage: Int
  // Card payments that aren't in every balance yet: ones checking still counts, and ones the
  // cards don't show.
  var leaving = 0, early = 0
  // What to take off besides the cards. When the cards aren't taken off, a payment that left
  // checking has nothing to lower.
  func moving(afterCards: Bool = true) -> Int { leaving - (afterCards ? early : 0) }
  static func movingTitle(_ cents: Int) -> String {
    cents < 0 ? "Paid, not on the card yet" : "Card payments on the way"
  }
  var goals: [Account] { accounts.filter { $0.target > 0 } }
  func gap(pooled: Bool) -> Int {
    pooled ? max(0, goals.reduce(0) { $0 + $1.target - $1.value }) : goals.reduce(0) { $0 + $1.gap }
  }
  func pace(_ months: Int, pooled: Bool) -> Int {
    pooled ? (gap(pooled: true) + months - 1) / months : goals.reduce(0) { $0 + $1.pace(months) }
  }
  var assets: Int { accounts.reduce(checking + property) { $0 + $1.value } }
  var loans: Int { debts.reduce(0) { $0 + $1.amount } }
  var liabilities: Int { mortgage + cards + loans + moving() }
  var worth: Int { assets - liabilities }
  var cash: Int { accounts.filter { $0.kind == .cash }.reduce(checking) { $0 + $1.value } }
  var available: Int { accounts.reduce(checking) { $0 + $1.available } }
  var invested: Int { accounts.filter { $0.kind.invested }.reduce(0) { $0 + $1.value } }
  // Savings and investments without checking, which is money to spend.
  var saved: Int { accounts.filter { $0.kind.saved }.reduce(0) { $0 + $1.value } }
}
