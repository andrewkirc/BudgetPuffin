// SPDX-License-Identifier: MPL-2.0
import Foundation

// The demo uses cents, basis points and millionths of a share.
enum BudgetSeed {
  static let cap = 2_100_000
  static let checking = 140000
  static let december = 210000
  static let january = 360000
  static let future = 450000
  static let amex = Card()
  static let postedOnly = Card()
  static let cards = [
    CardAccount(id: .sampleShared, name: "Shared card"),
    CardAccount(id: .primary, name: "Chase"),
    CardAccount(id: amex, name: "Amex"),
    CardAccount(id: .apple, name: "Apple Card"),
    CardAccount(id: postedOnly, name: "Capital One"),
    CardAccount(id: Card(), name: "Discover"),
    CardAccount(id: Card(), name: "Other card"),
  ]
  static let cardBalances: [Card: Int] = [
    .sampleShared: 0, .primary: 110000, amex: 185000, .apple: 42500, postedOnly: 22500,
  ]
  static var rules: [Rule] {
    [
      Rule(name: "Groceries", amount: 20000, start: day(12, 20), frequency: .five),
      Rule(name: "Haircut", amount: 4000, start: day(1, 15), frequency: .monthly),
      Rule(name: "Household supplies", amount: 6000, start: day(1, 15), frequency: .monthly),
      Rule(name: "Health insurance", amount: 32000, start: day(1, 5), frequency: .monthly),
      Rule(name: "Car wash", amount: 1800, start: day(1, 3), frequency: .monthly),
      Rule(name: "Laptop", amount: 5500, start: day(1, 1), frequency: .monthly, until: day(4, 1)),
      Rule(name: "Phone", amount: 6500, start: day(1, 1), frequency: .monthly),
      Rule(name: "Tuition installment", amount: 9500, start: day(12, 18), frequency: .monthly),
      Rule(name: "Payment plan", amount: 3000, start: day(1, 8), frequency: .monthly),
      Rule(name: "Maintenance", amount: 42000, start: snapshot),
      Rule(name: "Installment adjustment", amount: -32000, start: snapshot),
      Rule(name: "Family gifts", amount: 22500, start: snapshot),
      Rule(name: "Winter trip", amount: 135000, start: day(1, 27)),
      Rule(name: "Weekend away", amount: 160000, start: day(3, 12)),
      Rule(name: "Festival", amount: 145000, start: day(4, 7)),
    ]
  }
  static let savingsTransfer = 30000
  static let chasePayment = 32500
  static let amexPayment = 213000
  static let bankPayment = 38500
  static let applePayment = 40000
  static let electricity = 12500
  static let paycheck = 270000
  static let investment = 65000
  static let mortgage = 165000
  static let reimbursements = 32500
  static let association = 15000
  static let auto1 = 27500
  static let utilities = 8500
  static let student = 18500
  static let auto2 = 35000
  static var accounts: [Account] {
    [
      Account(name: "Discover Savings", owner: 0, kind: .cash, balance: 25000),
      Account(name: "Chase Savings", owner: 0, kind: .cash, balance: 75000, target: 120000),
      Account(name: "Betterment Checking", owner: 0, kind: .cash, balance: 110000),
      Account(name: "Cash Reserve", owner: 0, kind: .cash, balance: 525000, target: 750000),
      Account(name: "Safety Net", owner: 0, kind: .market, balance: 255000, target: 500000),
      Account(name: "IRA", owner: 0, kind: .retirement, balance: 3_500_000, target: 5_000_000),
      Account(name: "Bonds", owner: 0, kind: .market, balance: 110000, target: 100000),
      Account(
        name: "Robinhood", owner: 0, kind: .market, target: 750000,
        holdings: [
          Holding(symbol: "SGOL", units: 100_000_000, price: 4500),
          Holding(symbol: "VT", units: 30_000_000, price: 15000),
        ]),
      Account(name: "Brokerage & crypto", owner: 0, kind: .market, balance: 35000),
      Account(name: "Vehicle", owner: 0, kind: .vehicle, balance: 1_600_000),
      Account(name: "Chase Savings", owner: 1, kind: .cash, balance: 100000, target: 250000),
      Account(name: "Cash Reserve", owner: 1, kind: .cash, balance: 465000, target: 750000),
      Account(name: "Safety Net", owner: 1, kind: .market, balance: 378000, target: 750000),
      Account(name: "IRA", owner: 1, kind: .retirement, balance: 4_200_000, target: 7_500_000),
      Account(name: "Self-directed", owner: 1, kind: .market, balance: 235000, target: 500000),
      Account(name: "401(k)", owner: 1, kind: .retirement, balance: 1_900_000),
      Account(name: "Vehicle", owner: 1, kind: .vehicle, balance: 2_300_000),
    ]
  }
  static var debts: [Debt] {
    [
      Debt(name: "Auto loan", owner: 0, amount: 1_150_000, apr: 580, payment: 35000),
      Debt(name: "Student loan", owner: 0, amount: 825000, apr: 450, payment: 25000),
      Debt(name: "Auto loan", owner: 1, amount: 1_430_000, apr: 635, payment: 35000),
      Debt(name: "Student loan", owner: 1, amount: 420000, apr: 500, payment: 17500),
    ]
  }
  static let profiles = [
    0: Profile(
      bills: 250000, weekly: 39000, weeks: 26, prepaid: 35000, prepaidMonths: 4, age: 32, stop: 62,
      monthly: 100000),
    1: Profile(bills: 230000, weekly: 39000, weeks: 26, age: 37, stop: 62, monthly: 90000),
  ]
  static let homeValue = 35_000_000
  static let homePrincipal = 26_000_000
  static let prepaidHome = 165000
  static let secondValue = 48_500_000
  static let secondPrincipal = 38_500_000
}
