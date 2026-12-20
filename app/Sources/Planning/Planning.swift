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
  var value: Int { balance + holdings.reduce(0) { $0 + $1.value } }
  var available: Int { kind == .cash ? max(0, value - locked) : 0 }
  var gap: Int { max(0, target - value) }
  func pace(_ months: Int) -> Int { (gap + months - 1) / months }
}

struct Debt: Identifiable, Codable {
  var id = UUID()
  var name: String
  var owner: Int
  var amount: Int
  var apr: Int
  var payment: Int
  var extra: Int = 0
  var limit: Int = 0
  var card: Card?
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
}

struct Home: Codable {
  var value = BudgetSeed.homeValue, appreciation = 300, months = 315
  var loan = Debt(
    name: "Townhome", owner: 0, amount: BudgetSeed.homePrincipal, apr: 325, payment: 0)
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
  var modelCards = false
  func payoffDebts(_ p: Plan, owner: Int?) -> [Debt] {
    let standalone = debts.filter { owner == nil || $0.owner == owner }
    guard modelCards, owner == nil || owner == 0 else { return standalone }
    return standalone
      + p.cards.compactMap { card -> Debt? in
        let balance = p.posted(card)
        guard balance > 0 else { return nil }
        var terms = cardPlans[card] ?? Debt(
          id: card.id, name: "", owner: 0, amount: 0, apr: 0,
          payment: p.isDemo ? 20000 : 0, card: card)
        terms.name = p.cardName(card)
        terms.amount = balance
        return terms
      }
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
  mutating func reconcile(_ ids: [Int]) {
    accounts.removeAll { !ids.contains($0.owner) }
    debts.removeAll { !ids.contains($0.owner) }
    profiles = profiles.filter { ids.contains($0.key) }
    for id in ids where profiles[id] == nil { profiles[id] = Profile() }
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
    return Statement(
      accounts: accounts.filter { owner == nil || $0.owner == owner },
      debts: debts.filter { owner == nil || $0.owner == owner },
      checking: primary ? p.currentChecking : 0,
      cards: primary ? p.cards.map(p.posted).reduce(0, +) : 0,
      pending: primary ? p.cards.map(p.pending).reduce(0, +) : 0,
      property: part(home.value, owner), mortgage: part(home.loan.amount, owner))
  }
  func safety(_ s: Statement, owner: Int?) -> Safety {
    let people = profiles.filter { owner == nil || owner == $0.key }.map { key, value in
      var copy = value
      copy.homeCredit = part(mortgagePrepaid, key)
      copy.homeMonths = mortgageMonths
      return copy
    }
    return Safety(cash: s.available - (holdCards ? s.cards + s.pending : 0), people: people)
  }
  func projection(owner: Int?, rate: Int) -> [FuturePoint] {
    let rows = home.schedule
    let participants = profiles.filter { owner == nil || $0.key == owner }
    let weights = profiles.mapValues { _ in 1 }
    let event = apportion(windfall - cost, weights: weights)
    var balance = Double(
      accounts.filter { $0.kind.invested && (owner == nil || $0.owner == owner) }.reduce(0) {
        $0 + $1.value
      })
    var points = [FuturePoint]()
    var overflow = false
    for year in 0...years {
      if year > 0 {
        let deposit = participants.values.reduce(0.0) { sum, p in
          guard p.age + year - 1 < p.stop else { return sum }
          return sum + Double(p.monthly) * pow(1 + Double(p.raise) / 10000, Double(year - 1))
        }
        if year == eventYear {
          balance += Double(participants.keys.reduce(0) { $0 + event[$1, default: 0] })
        }
        for _ in 1...12 {
          balance += deposit
          if balance > 0 { balance *= 1 + Double(rate) / 120000 }
        }
      }
      // Cap extreme scenarios before converting compounded doubles back to cents.
      if balance > 1e18 {
        overflow = true
        balance = 1e18
      }
      points.append(
        FuturePoint(
          id: year, portfolio: Int(balance.rounded()),
          equity: part(home.projectedValue(year), owner)
            - part(home.projectedValue(year) - home.equity(at: year, schedule: rows), owner),
          real: Int((balance / pow(1 + Double(inflation) / 10000, Double(year))).rounded()),
          overflow: overflow))
    }
    return points
  }
}

struct Statement {
  let accounts: [Account], debts: [Debt]
  let checking: Int, cards: Int, pending: Int, property: Int, mortgage: Int
  var goals: [Account] { accounts.filter { $0.target > 0 } }
  func gap(pooled: Bool) -> Int {
    pooled ? max(0, goals.reduce(0) { $0 + $1.target - $1.value }) : goals.reduce(0) { $0 + $1.gap }
  }
  func pace(_ months: Int, pooled: Bool) -> Int {
    pooled ? (gap(pooled: true) + months - 1) / months : goals.reduce(0) { $0 + $1.pace(months) }
  }
  var assets: Int { accounts.reduce(checking + property) { $0 + $1.value } }
  var loans: Int { debts.reduce(0) { $0 + $1.amount } }
  var liabilities: Int { mortgage + cards + loans }
  var worth: Int { assets - liabilities }
  var cash: Int { accounts.filter { $0.kind == .cash }.reduce(checking) { $0 + $1.value } }
  var available: Int { accounts.reduce(checking) { $0 + $1.available } }
  var invested: Int { accounts.filter { $0.kind.invested }.reduce(0) { $0 + $1.value } }
}
