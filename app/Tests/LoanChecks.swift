// SPDX-License-Identifier: MPL-2.0
import CryptoKit
import Foundation

// Bank loans, holdings and the defaults that make the long view believable. All made up.
@main struct LoanChecks {
  static func main() throws {
    newLoans()
    refreshes()
    try keepsAfterDisconnect()
    newBankIDs()
    try paymentAfterReconnect()
    removed()
    typedDebts()
    familiarLoans()
    homes()
    otherRoles()
    payments()
    usualPayments()
    clearedPayment()
    try ownPayments()
    typedPayment()
    bills()
    mortgagePayments()
    escrow()
    typedMortgage()
    unknownMortgage()
    changedBill()
    stoppedMortgage()
    try olderBudgets()
    cards()
    carriedCard()
    unknownTerms()
    try holdings()
    oldHoldings()
    names()
    returns()
    retirement()
    clearedAge()
    print("Bank loans, payments, holdings, names, returns and retirement passed")
  }

  // Apply a change the way the app does, and check a second pass changes nothing.
  static func after(_ book: inout BudgetBook, _ change: (inout BudgetBook) -> Void) {
    let before = book
    change(&book)
    book.settleSavings(after: before)
    var again = book
    precondition(!again.settleSavings(after: book), "Settling twice must do nothing")
  }

  static func bank(_ id: String, _ name: String, _ cents: Int, _ date: Date = day(1, 4))
    -> BankAccount
  {
    var account = BankAccount(
      id: id, name: "Harbor · " + name, currency: "USD", balance: cents, available: nil,
      updated: date)
    account.institution = "Harbor"
    return account
  }

  static let mortgage = bank("m", "HOME MORTGAGE (0001)", -20_000_000)
  static let car = bank("c", "Truck Loan (0002)", -1_500_000)

  // A budget with linked checking and these loans, before anything has settled.
  static func linked(_ loans: [BankAccount], _ others: [BankAccount] = []) -> BudgetBook {
    var book = BudgetBook.personal(on: day(1, 4))
    book.plan.feed.linked = true
    book.plan.feed.accounts = [bank("check", "Checking", 200_000)] + loans + others
    precondition(book.plan.mapBank(["check": .checking]))
    book.plan.feed.setLoans(Set(loans.map(\.id)))
    return book
  }

  static func bill(_ name: String, _ cents: Int, _ frequency: Frequency = .monthly) -> CashSchedule {
    CashSchedule(
      rule: Rule(
        name: name, amount: -cents, start: day(1, 10), frequency: frequency, until: Rule.never,
        ends: false))
  }

  static func totals(_ book: BudgetBook) -> Statement {
    book.finances.summary(book.plan, owner: nil)
  }

  static func newLoans() {
    let second = bank("c2", "TRUCK LOAN - 0003 (0003)", -900_000)
    var book = linked([mortgage, car, second])
    let before = totals(book).worth
    book.settleSavings(after: nil)
    // The mortgage goes with the home, and each car loan is one debt.
    precondition(book.finances.home.loan.amount == 20_000_000)
    precondition(book.finances.debts.map(\.amount) == [1_500_000, 900_000])
    precondition(book.finances.debts.map(\.name) == ["Truck Loan", "Harbor · TRUCK LOAN - 0003 (0003)"])
    precondition(totals(book).mortgage == 20_000_000 && totals(book).loans == 2_400_000)
    precondition(totals(book).worth == before - 22_400_000, "Each loan counts once")
    precondition(book.finances.second.loan.amount == 0 && book.finances.accounts.isEmpty)
    precondition(book.finances.loanOffers(book.plan.feed).isEmpty)
    // The bank sends no rate, so nothing is worked out from one.
    precondition(book.finances.loanPlaces.allSatisfy { book.finances[$0]?.rate == nil })
    precondition(book.finances.debts.allSatisfy { $0.outlook == .needsRate })
    precondition(!book.finances.home.ready && book.finances.home.term == nil)
    var same = book
    precondition(!same.settleSavings(after: book))
  }

  static func refreshes() {
    var book = linked([mortgage, car])
    book.settleSavings(after: nil)
    after(&book) {
      $0.finances.debts[0].rate = 650
      $0.finances.debts[0].name = "The blue car"
      $0.finances.home.value = 30_000_000
    }
    after(&book) {
      $0.plan.feed.accounts[1] = bank("m", "HOME MORTGAGE (0001)", -19_900_000, day(1, 6))
      $0.plan.feed.accounts[2] = bank("c", "Truck Loan (0002)", -1_460_000, day(1, 6))
    }
    precondition(book.finances.home.loan.amount == 19_900_000)
    precondition(book.finances.home.equity == 10_100_000)
    precondition(book.finances.debts.map(\.amount) == [1_460_000])
    precondition(book.finances.debts[0].name == "The blue car" && book.finances.debts[0].rate == 650)
    // An older report changes nothing. A loan with a problem, or gone, keeps its balance.
    after(&book) { $0.plan.feed.accounts[2] = car }
    precondition(book.finances.debts[0].amount == 1_460_000)
    after(&book) {
      $0.plan.feed.accounts[2] = bank("c", "Truck Loan (0002)", 0, day(1, 8))
      $0.plan.feed.accounts[2].issue = "Check the connection."
    }
    precondition(book.finances.debts[0].amount == 1_460_000)
    after(&book) { $0.plan.feed.accounts.remove(at: 2) }
    precondition(book.finances.debts[0].amount == 1_460_000 && book.finances.debts.count == 1)
    // Some lenders send what you owe as a positive balance.
    after(&book) {
      $0.plan.feed.accounts.append(bank("c", "Truck Loan (0002)", 1_420_000, day(1, 9)))
    }
    precondition(book.finances.debts[0].amount == 1_420_000)
    // A loan that reaches zero stays, and says it's paid off.
    after(&book) { $0.plan.feed.accounts[2] = bank("c", "Truck Loan (0002)", 0, day(1, 10)) }
    precondition(book.finances.debts[0].outlook == .paidOff && totals(book).loans == 0)
  }

  static func keepsAfterDisconnect() throws {
    var book = linked([mortgage, car])
    book.settleSavings(after: nil)
    after(&book) {
      $0.finances.debts[0].rate = 650
      $0.finances.home.loan.rate = 400
      $0.finances.home.term = 300
    }
    let backup = try BudgetBackup(book: book)
    var restored = try BudgetBackup.open(backup.file, code: backup.code)
    after(&book) { $0.plan.unlinkBank() }
    func reconnect(_ book: inout BudgetBook) {
      precondition(!book.plan.feed.linked && book.finances.home.loan.amount == 20_000_000)
      precondition(book.finances.debts.map(\.amount) == [1_500_000])
      precondition(!book.plan.feed.supplies(book.finances.debts[0]))
      let id = book.finances.debts[0].id
      after(&book) {
        $0.plan.feed.id = UUID()
        $0.plan.feed.linked = true
        $0.plan.feed.accounts = [
          bank("m", "HOME MORTGAGE (0001)", -19_800_000, day(2, 4)),
          bank("c", "Truck Loan (0002)", -1_400_000, day(2, 4)),
        ]
        $0.plan.feed.setLoans(["m", "c"])
      }
      // The same two loans pick up where they left off, with the terms someone entered.
      precondition(book.finances.home.loan.amount == 19_800_000 && book.finances.home.ready)
      precondition(book.finances.debts.map(\.amount) == [1_400_000])
      precondition(book.finances.debts[0].id == id && book.finances.debts[0].rate == 650)
    }
    reconnect(&book)
    reconnect(&restored)
    precondition(restored.finances.home.loan.rate == 400 && restored.finances.home.term == 300)
  }

  // Connecting again can give the same loans new ids. Nothing counts twice, and the terms,
  // payments and bills stay with each loan.
  static func newBankIDs() {
    var book = linked([mortgage, car])
    book.plan.schedules = [
      bill("HOME PMT", 220_000), bill("MOTORS 1", 20_000), bill("MOTORS 2", 21_000),
    ]
    book.plan.schedules[0].paysLoan = "m"
    book.plan.schedules[1].paysLoan = "c"
    book.plan.schedules[2].paysLoan = "c"
    book.settleSavings(after: nil)
    after(&book) {
      $0.finances.home.loan.rate = 400
      $0.finances.home.term = 300
      $0.finances.debts[0].payment = 40_000
    }
    let worth = totals(book).worth
    func essentials() -> Int { book.finances.essentials(book.plan).reduce(0) { $0 + $1.cents } }
    precondition(essentials() == 261_000 && book.plan.monthlyBills == 261_000)
    after(&book) { $0.plan.unlinkBank() }
    after(&book) {
      $0.plan.feed.id = UUID()
      $0.plan.feed.linked = true
      $0.plan.feed.accounts = [
        bank("m9", "HOME MORTGAGE (0001)", -20_000_000, day(1, 8)),
        bank("c9", "Truck Loan (0002)", -1_500_000, day(1, 8)),
      ]
      $0.plan.feed.setLoans(["m9", "c9"])
    }
    precondition(totals(book).worth == worth, "Nothing counts until someone answers")
    let offers = book.finances.loanOffers(book.plan.feed)
    precondition(offers.map(\.likely) == [.home, .debt(book.finances.debts[0].id)])
    after(&book) {
      for offer in offers {
        precondition($0.finances.trackLoan(offer.bank, linking: offer.likely, $0.plan.feed))
      }
    }
    precondition(totals(book).worth == worth && book.finances.debts.count == 1)
    precondition(book.finances.home.loan.rate == 400 && book.finances.home.term == 300)
    precondition(book.finances.home.loan.bill == book.plan.schedules[0].id)
    precondition(book.finances.debts[0].payment == 40_000)
    precondition(book.finances.loanOffers(book.plan.feed).isEmpty)
    precondition(essentials() == 261_000, "The two halves still are the car payment")
    after(&book) {
      $0.plan.feed.accounts[1] = bank("c9", "Truck Loan (0002)", -1_460_000, day(1, 9))
    }
    precondition(book.finances.debts[0].amount == 1_460_000)
  }

  // The bank's payment is still followed after a reconnect, under the same id or a new one.
  // One someone typed or cleared is theirs, and stays.
  static func paymentAfterReconnect() throws {
    func loan(_ id: String, _ payment: Int?, _ date: Date) -> BankAccount {
      var account = bank(id, "Truck Loan (0002)", -1_500_000, date)
      account.loanPayment = payment
      return account
    }
    for id in ["c", "c9"] {
      for (mine, before, later) in [(nil, 42_500, 43_000), (50_000, 50_000, 50_000), (0, 0, 0)] {
        var start = linked([loan("c", 41_000, day(1, 4))])
        start.settleSavings(after: nil)
        if let mine { after(&start) { $0.finances.debts[0].payment = mine } }
        let backup = try BudgetBackup(book: start)
        after(&start) { $0.plan.unlinkBank() }
        for var book in [start, try BudgetBackup.open(backup.file, code: backup.code)] {
          func receive(_ payment: Int?, _ date: Date) {
            after(&book) {
              $0.plan.feed.accounts = [loan(id, payment, date)]
              $0.plan.feed.setLoans([id])
            }
          }
          after(&book) {
            $0.plan.feed.id = UUID()
            $0.plan.feed.linked = true
          }
          receive(42_500, day(1, 8))
          after(&book) {
            for offer in $0.finances.loanOffers($0.plan.feed) {
              $0.finances.trackLoan(offer.bank, linking: offer.likely, $0.plan.feed)
            }
          }
          precondition(book.finances.debts.map(\.payment) == [before], "\(id) \(mine ?? -1)")
          // One reply without a payment changes nothing, and the next one is followed again.
          receive(nil, day(1, 9))
          precondition(book.finances.debts[0].payment == before)
          receive(43_000, day(1, 10))
          precondition(book.finances.debts[0].payment == later)
        }
      }
    }
  }

  static func removed() {
    var book = linked([mortgage, car])
    book.settleSavings(after: nil)
    let whole = book
    after(&book) { $0.finances.debts.removeAll() }
    after(&book) { $0.plan.feed.lastSync = day(1, 6) }
    precondition(book.finances.debts.isEmpty && book.finances.leftOut == ["c"])
    precondition(book.finances.hiddenLoans(book.plan.feed).map(\.id) == ["c"])
    precondition(book.finances.loanOffers(book.plan.feed).isEmpty)
    // Undo puts the earlier copy back as it was.
    var undone = whole
    precondition(!undone.settleSavings(after: whole) && undone.finances.debts == whole.finances.debts)
    after(&book) { $0.finances.bringBack("c") }
    precondition(book.finances.debts.map(\.amount) == [1_500_000])
    // Stopping updates keeps the loan and its balance, and it isn't added a second time.
    after(&book) { $0.finances.home.loan.stopBankUpdates() }
    after(&book) { $0.finances.debts[0].stopBankUpdates() }
    after(&book) {
      $0.plan.feed.accounts[2] = bank("c", "Truck Loan (0002)", -1_000_000, day(1, 9))
      $0.plan.feed.accounts[1] = bank("m", "HOME MORTGAGE (0001)", -1, day(1, 9))
    }
    precondition(book.finances.home.loan.amount == 20_000_000)
    precondition(book.finances.debts.map(\.amount) == [1_500_000])
    // Choosing the type again asks, because it could be the loan that's still here.
    after(&book) { $0.plan.feed.setLoans(["m"]) }
    after(&book) { $0.plan.feed.setLoans(["m", "c"]) }
    precondition(book.finances.debts.count == 1)
    precondition(book.finances.loanOffers(book.plan.feed).map(\.id) == ["c"])
  }

  static func typedDebts() {
    var book = linked([car, bank("s", "Student Loan (0004)", -700_000)])
    book.finances.debts = [
      Debt(name: "Family", owner: 0, amount: 50_000, apr: 0, payment: 5_000),
      Debt(name: "truck loan", owner: 0, amount: 1_520_000, apr: 590, payment: 41_000),
    ]
    book.settleSavings(after: nil)
    precondition(totals(book).loans == 1_570_000, "Nothing counts until someone answers")
    let offers = book.finances.loanOffers(book.plan.feed)
    precondition(offers.map(\.id) == ["c", "s"])
    let mine = LoanPlace.debt(book.finances.debts[1].id)
    precondition(offers[0].likely == mine && offers[0].matches.first == mine)
    precondition(offers[1].likely == nil && offers[1].matches.count == 2)
    after(&book) {
      let feed = $0.plan.feed
      precondition($0.finances.trackLoan(offers[0].bank, linking: mine, feed))
      // A loan follows one bank account.
      precondition(!$0.finances.trackLoan(offers[1].bank, linking: mine, feed))
      precondition(!$0.finances.trackLoan(offers[0].bank, feed))
    }
    // The bank supplies the balance. What someone typed stays.
    precondition(book.finances.debts[1].amount == 1_500_000 && book.finances.debts[1].rate == 590)
    precondition(book.finances.debts[1].payment == 41_000 && book.finances.debts.count == 2)
    after(&book) { $0.finances.trackLoan(offers[1].bank, $0.plan.feed) }
    precondition(totals(book).loans == 50_000 + 1_500_000 + 700_000)
    after(&book) { $0.finances.leaveOut("other") }
    precondition(book.finances.loanOffers(book.plan.feed).isEmpty)
    // A nickname hides the match, but nearly the same amount shows it. Two such debts don't.
    var nickname = linked([car])
    nickname.finances.debts = [
      Debt(name: "Big Red", owner: 0, amount: 1_530_000, apr: 590, payment: 41_000),
      Debt(name: "Family", owner: 0, amount: 50_000, apr: 0, payment: 5_000),
    ]
    nickname.settleSavings(after: nil)
    func guess() -> LoanPlace? { nickname.finances.loanOffers(nickname.plan.feed)[0].likely }
    precondition(guess() == .debt(nickname.finances.debts[0].id))
    nickname.finances.debts[1].amount = 1_480_000
    precondition(guess() == nil)
    // A typed 0% is an answer.
    precondition(book.finances.debts[0].rate == 0)
    precondition(book.finances.debts[0].outlook == .done(months: 10, interest: 0))
  }

  // Adding everything at once leaves out loans that are probably here already.
  static func familiarLoans() {
    var book = linked([car, bank("s", "Student Loan (0004)", -700_000)])
    book.finances.debts = [
      Debt(name: "Big Red", owner: 0, amount: 1_530_000, apr: 590, payment: 41_000),
      Debt(name: "Family", owner: 0, amount: 1_480_000, apr: 0, payment: 5_000),
    ]
    book.settleSavings(after: nil)
    func familiar() -> [Bool] { book.finances.loanOffers(book.plan.feed).map(\.familiar) }
    // Either could be the truck, so neither is suggested. It still isn't new.
    precondition(book.finances.loanOffers(book.plan.feed)[0].likely == nil)
    precondition(familiar() == [true, false])
    book.finances.debts[1] = Debt(name: "Student", owner: 0, amount: 900_000, apr: 0, payment: 0)
    precondition(familiar() == [true, true], "Part of the name is enough")
    book.finances.debts[1].name = "Family"
    precondition(familiar() == [true, false])
    // Some lenders send what's owed as a positive balance.
    book.plan.feed.accounts[1] = bank("c", "Truck Loan (0002)", 1_500_000)
    precondition(familiar() == [true, false])
  }

  static func homes() {
    // A home loan typed by hand could be this one.
    var book = linked([mortgage, car])
    book.finances.home.value = 25_000_000
    book.finances.home.loan.amount = 20_100_000
    book.finances.home.loan.rate = 375
    book.finances.home.term = 280
    book.settleSavings(after: nil)
    precondition(book.finances.debts.map(\.amount) == [1_500_000], "A car loan isn't in question")
    let offer = book.finances.loanOffers(book.plan.feed)[0]
    precondition(offer.id == "m" && offer.likely == .home)
    precondition(totals(book).mortgage == 20_100_000)
    after(&book) { $0.finances.trackLoan(offer.bank, linking: .home, $0.plan.feed) }
    precondition(totals(book).mortgage == 20_000_000 && book.finances.home.term == 280)
    precondition(book.finances.home.loan.rate == 375 && book.finances.home.ready)

    // A vague name for nearly the same amount might be the home's loan too.
    var vague = linked([bank("v", "LOAN 0009", -20_050_000)])
    vague.finances.home.loan.amount = 20_100_000
    vague.settleSavings(after: nil)
    precondition(vague.finances.loanOffers(vague.plan.feed)[0].matches == [.home])
    precondition(vague.finances.debts.isEmpty)

    // A second mortgage is a real debt, and the second home is only a comparison.
    var two = linked([mortgage, bank("m2", "Rental mortgage (0005)", -9_000_000)])
    two.settleSavings(after: nil)
    precondition(two.finances.home.loan.amount == 20_000_000)
    precondition(two.finances.debts.map(\.amount) == [9_000_000])
    precondition(two.finances.second.loan.amount == 0)
    precondition(totals(two).liabilities == 29_000_000)
    // The wrong one landed on the home. Moving them changes no total.
    after(&two) { $0.finances.moveHomeLoan(named: "Lake house") }
    precondition(two.finances.home.loan.amount == 0 && two.finances.debts.count == 2)
    after(&two) { $0.finances.makeHomeLoan($0.finances.debts[0].id) }
    precondition(two.finances.home.loan.amount == 9_000_000)
    precondition(two.finances.debts.map(\.name) == ["Lake house"])
    precondition(totals(two).liabilities == 29_000_000 && two.finances.leftOut?.isEmpty != false)
    after(&two) {
      $0.plan.feed.accounts[1] = bank("m", "HOME MORTGAGE (0001)", -19_000_000, day(1, 8))
    }
    precondition(two.finances.debts[0].amount == 19_000_000)

    func isMortgage(_ name: String) -> Bool { bank("x", name, -1).isMortgage }
    precondition(isMortgage("HOME LOAN (0001)") && isMortgage("30YR MTG 0001"))
    precondition(!isMortgage("Home equity line") && !isMortgage("Second mortgage"))
    precondition(!isMortgage("Truck Loan") && !isMortgage("LOAN 0001"))
    var lender = bank("x", "Loan 0001", -1)
    lender.institution = "Sample Mortgage Co"
    let named = BankAccount(
      id: "y", name: "Sample Mortgage Co · Loan 0001", currency: "USD", balance: -1, available: nil,
      updated: day(1, 4), institution: "Sample Mortgage Co")
    precondition(named.isMortgage && !lender.isMortgage)
  }

  // Money can't be a loan and something else. Changing the type moves it and counts it once.
  static func otherRoles() {
    var book = linked([mortgage, car])
    book.settleSavings(after: nil)
    after(&book) {
      let card = $0.plan.saveCard(name: "Store card")!
      precondition($0.plan.mapBank(["check": .checking, "c": .card(card)]))
    }
    precondition(book.finances.debts.isEmpty && totals(book).cards == 1_500_000)
    precondition(book.finances.leftOut?.isEmpty != false)
    after(&book) { $0.plan.feed.setPreferences(["m": .savings]) }
    precondition(totals(book).mortgage == 20_000_000, "A loan stays one until it's changed")
    after(&book) {
      $0.plan.feed.setLoans([])
      $0.plan.feed.setPreferences(["m": .savings])
    }
    precondition(totals(book).mortgage == 0 && book.finances.accounts.count == 1)
    after(&book) { $0.plan.feed.setLoans(["m"]) }
    precondition(totals(book).mortgage == 20_000_000 && book.finances.accounts.isEmpty)
    // Skipping keeps the last balance, as it does for savings.
    after(&book) {
      $0.plan.feed.setLoans([])
      $0.plan.feed.setPreferences(["m": .skip])
    }
    precondition(totals(book).mortgage == 20_000_000)
    precondition(!book.plan.feed.supplies(book.finances.home.loan))
  }

  static func row(_ id: String, _ cents: Int, _ date: Date, pending: Bool = false)
    -> BankTransaction
  {
    BankTransaction(
      id: id, account: "c", date: date, name: "PAYMENT RECEIVED", amount: cents, pending: pending)
  }

  static func payments() {
    let last = day(12, 8)
    let start = last.plus(-62)
    let usual = [
      row("a", 41_000, start), row("b", 41_000, last.plus(-31)), row("c", 41_000, last),
    ]
    precondition(usualLoanPayment(usual) == 41_000)
    // Interest, a pending payment and extra principal don't change what's usual.
    let mixed = usual + [
      row("d", -6_100, day(12, 9)), row("e", 20_000, last.plus(-18)),
      row("f", 41_000, day(12, 9), pending: true),
    ]
    precondition(usualLoanPayment(mixed) == 41_000)
    // One payment, or two the same week, say nothing about a month.
    precondition(usualLoanPayment([usual[0]]) == nil && usualLoanPayment([]) == nil)
    precondition(usualLoanPayment([usual[0], row("g", 41_000, start.plus(4))]) == nil)

    var book = linked([car])
    book.plan.feed.noteLoanPayments(mixed)
    book.settleSavings(after: nil)
    precondition(book.finances.debts[0].payment == 41_000)
    after(&book) { $0.finances.debts[0].rate = 0 }
    precondition(book.finances.debts[0].outlook == .done(months: 37, interest: 0))
    // A short refresh with one payment keeps what's known, and a new amount is followed.
    func refresh(_ cents: Int, _ rows: [BankTransaction], _ date: Date) {
      after(&book) {
        $0.plan.advance(to: date)
        $0.plan.receiveBank(
          BankBatch(
            accounts: [
              bank("check", "Checking", 200_000, date), bank("c", "Truck Loan (0002)", cents, date),
            ], transactions: rows),
          window: DateInterval(start: date.plus(-40), end: date.addingTimeInterval(3600)),
          now: date.addingTimeInterval(3600))
      }
    }
    refresh(-1_459_000, [row("h", 41_000, day(1, 7))], day(1, 8))
    precondition(book.finances.debts[0].payment == 41_000)
    precondition(book.finances.debts[0].amount == 1_459_000)
    refresh(-1_380_000, [row("i", 42_500, day(2, 7)), row("j", 42_500, day(3, 7))], day(3, 8))
    precondition(book.finances.debts[0].payment == 42_500)
    // Loan entries never become spending or checking activity.
    precondition(book.plan.charges.isEmpty && book.plan.feed.records.isEmpty)
    // An amount someone typed stays.
    after(&book) { $0.finances.debts[0].payment = 50_000 }
    refresh(-1_330_000, [row("k", 43_000, day(4, 7)), row("l", 43_000, day(5, 7))], day(5, 8))
    precondition(book.finances.debts[0].payment == 50_000)
  }

  // Extra payments never pass for the usual one, and the answer is the same every time.
  static func usualPayments() {
    let last = day(12, 8)
    func every(_ days: Int, _ count: Int, _ cents: Int, until end: Date = last)
      -> [BankTransaction]
    {
      (0..<count).map { row("\(cents)-\($0)", cents, end.plus(-days * $0)) }
    }
    let usual = every(31, 3, 41_000)
    precondition(usualLoanPayment(usual + every(7, 9, 2_000)) == 41_000, "A little each week")
    precondition(usualLoanPayment(usual + every(31, 3, 5_000)) == 41_000, "Extra on the same day")
    precondition(
      usualLoanPayment(usual + every(31, 3, 5_000, until: last.plus(7))) == 41_000,
      "Extra later in the month")
    // A lower payment that took over from the old one is the usual one now.
    let earlier = last.plus(-62)
    precondition(
      usualLoanPayment(every(31, 2, 41_000, until: earlier) + every(31, 2, 39_000)) == 39_000)
    // A short refresh can show the payment once and the extra twice.
    var book = linked([car])
    func note(_ rows: [BankTransaction]) -> Int? {
      book.plan.feed.noteLoanPayments(rows)
      return book.plan.feed.accounts[1].loanPayment
    }
    precondition(note(usual) == 41_000)
    precondition(note(every(31, 1, 41_000, until: last.plus(-7)) + every(31, 2, 5_000)) == 41_000)
    precondition(note(every(31, 1, 41_000, until: earlier) + every(31, 2, 39_000)) == 39_000)
  }

  // Clearing the payment is an answer too, and it stays, whatever the bank shows next.
  static func clearedPayment() {
    var book = linked([car])
    book.plan.feed.accounts[1].loanPayment = 41_000
    book.settleSavings(after: nil)
    precondition(book.finances.debts[0].payment == 41_000)
    after(&book) { $0.finances.debts[0].payment = 0 }
    precondition(book.finances.debts[0].payment == 0)
    func refresh(_ cents: Int, _ date: Date) {
      after(&book) {
        $0.plan.feed.accounts[1] = bank("c", "Truck Loan (0002)", -1_460_000, date)
        $0.plan.feed.accounts[1].loanPayment = cents
      }
    }
    refresh(41_000, day(1, 7))
    precondition(book.finances.debts[0].payment == 0 && book.finances.debts[0].amount == 1_460_000)
    refresh(42_000, day(1, 8))
    precondition(book.finances.debts[0].payment == 0)
    // Typing what the bank shows follows it again.
    after(&book) { $0.finances.debts[0].payment = 42_000 }
    refresh(43_000, day(1, 9))
    precondition(book.finances.debts[0].payment == 43_000)
    // Budgets saved before the bank's payment was noted go by the one they last had.
    book.finances.debts[0].bankPayment = nil
    refresh(44_000, day(1, 10))
    precondition(book.finances.debts[0].payment == 44_000)
    after(&book) { $0.finances.debts[0].payment = 50_000 }
    book.finances.debts[0].bankPayment = nil
    refresh(45_000, day(1, 11))
    precondition(book.finances.debts[0].payment == 50_000)
  }

  // "An amount I enter" is an answer, even when a bill pays the loan. It outlasts a backup, a
  // change to that bill, a new connection and Undo.
  static func ownPayments() throws {
    func loan(_ id: String, _ payment: Int, _ date: Date) -> BankAccount {
      var account =
        id.hasPrefix("m")
        ? bank(id, "HOME MORTGAGE (0001)", -20_000_000, date)
        : bank(id, "Truck Loan (0002)", -1_500_000, date)
      account.loanPayment = payment
      return account
    }
    func connect(_ book: inout BudgetBook, _ loan: BankAccount) {
      after(&book) {
        $0.plan.feed.id = UUID()
        $0.plan.feed.linked = true
        $0.plan.feed.accounts = [loan]
        $0.plan.feed.setLoans([loan.id])
      }
      after(&book) {
        for offer in $0.finances.loanOffers($0.plan.feed) {
          $0.finances.trackLoan(offer.bank, linking: offer.likely, $0.plan.feed)
        }
      }
    }
    for id in ["c", "m"] {
      var book = linked([loan(id, 41_000, day(1, 4))])
      book.plan.schedules = [bill("SAMPLE PMT", 41_000)]
      book.plan.schedules[0].paysLoan = id
      book.settleSavings(after: nil)
      let place = book.finances.place(of: id)!
      let paid = book.plan.schedules[0].id
      precondition(book.finances[place]?.bill == paid)
      let linkedBook = book
      func mine(_ book: BudgetBook, _ cents: Int = 50_000, _ step: String) {
        let debt = book.finances[book.finances.loanPlaces.last!]!
        precondition(debt.bill == nil && debt.payment == cents, "\(id) \(step) \(debt.payment)")
      }
      func check(_ book: BudgetBook, _ cents: Int) throws {
        var edited = book
        after(&edited) { $0.plan.advance(to: day(2, 12)) }
        after(&edited) { $0.plan.changeLater(paid, from: day(2, 10), date: nil, amount: -45_000) }
        precondition(edited.plan.schedules.count == 2, "The change starts a new series")
        mine(edited, cents, "bill")
        after(&edited) {
          $0.plan.feed.accounts = [loan(id, 45_000, day(2, 12))]
        }
        mine(edited, cents, "sync")
        let backup = try BudgetBackup(book: book)
        var restored = try BudgetBackup.open(backup.file, code: backup.code)
        mine(restored, cents, "backup")
        connect(&restored, loan(id, 45_000, day(1, 8)))
        mine(restored, cents, "restored")
        var again = book
        after(&again) { $0.plan.unlinkBank() }
        connect(&again, loan(id + "9", 45_000, day(1, 8)))
        mine(again, cents, "new id")
        // Choosing the bill again follows it again.
        after(&again) { $0.finances[$0.finances.loanPlaces.last!]?.bill = paid }
        after(&again) { $0.plan.changeLater(paid, from: day(2, 10), date: nil, amount: -46_000) }
        for (date, payment) in [(day(1, 8), 41_000), (day(2, 12), 46_000)] {
          after(&again) { $0.plan.advance(to: date) }
          precondition(again.finances[again.finances.loanPlaces.last!]?.payment == payment)
        }
      }
      // The editor saves both at once. The Mortgage page saves each as it's entered.
      after(&book) {
        $0.finances[place]?.bill = nil
        $0.finances[place]?.payment = 50_000
      }
      try check(book, 50_000)
      // One saved before budgets noted whose payment it is.
      var saved = book
      saved.finances[place]?.ownPayment = nil
      try check(saved, 50_000)
      var steps = linkedBook
      after(&steps) { $0.finances[place]?.bill = nil }
      try check(steps, 41_000)
      after(&steps) { $0.finances[place]?.payment = 50_000 }
      try check(steps, 50_000)
      after(&steps) { $0.finances[place]?.payment = 41_000 }
      try check(steps, 41_000)
      // Undo puts the bill back, and it's followed as before.
      var undone = linkedBook
      precondition(!undone.settleSavings(after: linkedBook))
      after(&undone) { $0.plan.changeLater(paid, from: day(1, 10), date: nil, amount: -45_000) }
      precondition(undone.finances[place]?.payment == 45_000)
      // An amount typed while its bill is paused is your own. Pausing by itself changes nothing.
      var paused = linkedBook
      after(&paused) { $0.plan.schedules[0].rule.active = false }
      var resumed = paused
      after(&resumed) { $0.plan.schedules[0].rule.active = true }
      after(&resumed) { $0.plan.changeLater(paid, from: day(1, 10), date: nil, amount: -45_000) }
      precondition(resumed.finances[place]?.payment == 45_000)
      after(&paused) { $0.finances[place]?.payment = 65_000 }
      mine(paused, 65_000, "paused")
      after(&paused) { $0.plan.schedules[0].rule.active = true }
      mine(paused, 65_000, "resumed")
      try check(paused, 65_000)
      // A bill that's gone wasn't turned down, so the next one seen paying it is followed.
      var next = linkedBook
      after(&next) { $0.plan.schedules = [] }
      precondition(next.finances[place]?.bill == nil && next.finances[place]?.payment == 41_000)
      after(&next) {
        $0.plan.schedules = [bill("OTHER PMT", 43_000)]
        $0.plan.schedules[0].paysLoan = id
      }
      precondition(next.finances[place]?.payment == 43_000)
    }
  }

  // The bank showing the same amount for a while doesn't make a typed one the bank's.
  static func typedPayment() {
    func loan(_ payment: Int, _ date: Date) -> BankAccount {
      var account = bank("c", "Truck Loan (0002)", -1_500_000, date)
      account.loanPayment = payment
      return account
    }
    func sync(_ book: inout BudgetBook, _ payment: Int, _ days: Int) {
      after(&book) { $0.plan.feed.accounts[1] = loan(payment, day(1, 4).plus(days)) }
    }
    var typed = linked([loan(41_000, day(1, 4))])
    typed.settleSavings(after: nil)
    after(&typed) { $0.finances.debts[0].payment = 50_000 }
    // The same for one typed before the loan was linked.
    var older = linked([loan(41_000, day(1, 4))])
    older.finances.debts = [
      Debt(name: "Truck Loan", owner: 0, amount: 1_500_000, apr: 0, payment: 50_000)
    ]
    older.settleSavings(after: nil)
    after(&older) {
      let offer = $0.finances.loanOffers($0.plan.feed)[0]
      $0.finances.trackLoan(offer.bank, linking: offer.likely, $0.plan.feed)
    }
    for var book in [typed, older] {
      sync(&book, 50_000, 1)
      sync(&book, 42_000, 2)
      precondition(book.finances.debts.map(\.payment) == [50_000])
    }
    // Nor does linking it, when a bill lands there too, whatever the bank says about it.
    for sent in [nil, 41_000, 50_000] {
      var book = linked([loan(41_000, day(1, 4))])
      book.plan.feed.accounts[1].loanPayment = sent
      book.finances.debts = [
        Debt(name: "Truck Loan", owner: 0, amount: 1_500_000, apr: 0, payment: 0)
      ]
      book.settleSavings(after: nil)
      after(&book) { $0.finances.debts[0].payment = 50_000 }
      after(&book) {
        $0.plan.schedules = [bill("SAMPLE PMT", 41_000)]
        $0.plan.schedules[0].paysLoan = "c"
      }
      after(&book) {
        let offer = $0.finances.loanOffers($0.plan.feed)[0]
        $0.finances.trackLoan(offer.bank, linking: offer.likely, $0.plan.feed)
      }
      precondition(book.finances.debts.map(\.payment) == [50_000], "\(sent ?? 0)")
      precondition(book.finances.debts[0].bill == nil)
    }
    // A bill found while the editor is open isn't turned down by saving something else.
    let opened = typed.finances.debts[0]
    var draft = opened
    draft.rate = 590
    let paid = bill("SAMPLE PMT", 41_000)
    after(&typed) {
      $0.plan.schedules = [paid]
      $0.finances.debts[0].bill = paid.id
    }
    after(&typed) { $0.finances.save(draft, opened: opened) }
    precondition(typed.finances.debts[0].bill == paid.id && typed.finances.debts[0].rate == 590)
  }

  // A mortgage counts once in the emergency fund, whatever its bank says about the payment.
  static func mortgagePayments() {
    func essentials(_ book: BudgetBook) -> Int {
      book.finances.essentials(book.plan).reduce(0) { $0 + $1.cents }
    }
    var book = linked([mortgage])
    book.plan.schedules = [bill("Electric", 10_000), bill("HOME PMT", 220_000)]
    book.settleSavings(after: nil)
    after(&book) { $0.finances.home.loan.rate = 600 }
    precondition(book.finances.loansWithoutPayment(book.plan) == ["your mortgage"])
    precondition(essentials(book) == 230_000)
    // With the rate and the time left, the principal and interest are known.
    after(&book) { $0.finances.home.term = 360 }
    let terms = book.finances.home.payment
    precondition(terms > 100_000 && book.finances.home.loan.payment == 0)
    precondition(book.finances.loansWithoutPayment(book.plan).isEmpty)
    // The large bill could be the payment, so counting both waits for an answer.
    precondition(book.finances.mortgageBill(book.plan) == .unsure([book.plan.schedules[1]]))
    precondition(essentials(book) == 230_000)
    after(&book) { $0.finances.home.loan.otherBills = [$0.plan.schedules[1].id] }
    precondition(essentials(book) == 230_000 + terms)
    // An amount someone enters is better than the one worked out, and they can take it back.
    after(&book) { $0.finances.home.loan.payment = 150_000 }
    precondition(essentials(book) == 380_000)
    after(&book) { $0.finances.home.loan.payment = 0 }
    precondition(essentials(book) == 230_000 + terms)
    // Choosing the bill that pays it counts it once.
    after(&book) { $0.finances.home.loan.bill = $0.plan.schedules[1].id }
    precondition(book.finances.home.loan.payment == 220_000 && essentials(book) == 230_000)
  }

  // The lender counts principal and interest. The bill that names it has taxes on top.
  static func escrow() {
    func lender(_ name: String) -> BudgetBook {
      var loan = BankAccount(
        id: "l", name: "Birchwood Credit · \(name) (0001)", currency: "USD", balance: -20_000_000,
        available: nil, updated: day(1, 4))
      loan.institution = "Birchwood Credit"
      loan.loanPayment = 180_000
      var book = linked([loan])
      book.plan.schedules = [bill("BIRCHWOOD CREDIT PMT", 220_000)]
      book.settleSavings(after: nil)
      return book
    }
    // Nothing comes on top of a car loan, so a bill that far off isn't assumed to pay it.
    precondition(lender("Truck Loan").finances.debts[0].bill == nil)
    let home = lender("HOME MORTGAGE")
    precondition(home.finances.essentials(home.plan).map(\.cents) == [220_000])
    precondition(home.finances.home.loan.bill == home.plan.schedules[0].id)
  }

  // A mortgage typed by hand counts too, once, with or without a bank.
  static func typedMortgage() {
    func essentials(_ book: BudgetBook) -> Int {
      book.finances.essentials(book.plan).reduce(0) { $0 + $1.cents }
    }
    func home(_ schedules: [CashSchedule]) -> BudgetBook {
      var book = BudgetBook.personal(on: day(1, 4))
      book.finances.home.loan.amount = 20_000_000
      book.finances.home.loan.rate = 600
      book.finances.home.term = 360
      book.plan.schedules = schedules
      book.settleSavings(after: nil)
      return book
    }
    let electric = bill("Electric", 10_000)
    let alone = home([electric])
    let terms = alone.finances.home.payment
    precondition(terms > 100_000 && essentials(alone) == 10_000 + terms)
    let line = alone.finances.essentials(alone.plan).last!
    precondition(line.name == "Mortgage" && line.note?.contains("rate and months left") == true)
    precondition(alone.finances.essentials(alone.plan)[0].note == nil)
    // A bill that says it's the mortgage is the payment, with taxes and insurance on top.
    let named = home([electric, bill("BIRCHWOOD MORTGAGE", 220_000)])
    precondition(essentials(named) == 230_000 && named.finances.mortgageBill(named.plan).paying?.count == 1)
    // So is one for the same payment to the cent, and one someone chose.
    precondition(essentials(home([electric, bill("HOME PMT", terms)])) == 10_000 + terms)

    // Any other bill that's large enough could be it. Ask, and count neither answer twice.
    var asked = home([electric, bill("ACME SERVICING", 220_000)])
    precondition(asked.finances.mortgageBill(asked.plan) == .unsure([asked.plan.schedules[1]]))
    precondition(essentials(asked) == 230_000)
    var chosen = asked
    after(&chosen) { $0.finances.home.loan.bill = $0.plan.schedules[1].id }
    precondition(chosen.finances.home.loan.payment == 220_000 && essentials(chosen) == 230_000)
    after(&asked) { $0.finances.home.loan.otherBills = [$0.plan.schedules[1].id] }
    precondition(essentials(asked) == 230_000 + terms)
    // The answer outlasts an edit to that bill. A new bill is a new question.
    let old = asked.plan.schedules[1]
    after(&asked) {
      var next = old
      next.rule.id = UUID()
      next.rule.amount = -230_000
      next.continues = old.id
      $0.plan.schedules[1] = next
    }
    precondition(asked.finances.mortgageBill(asked.plan) == .none)
    after(&asked) {
      $0.plan.changeLater($0.plan.schedules[1].id, from: day(3, 10), date: nil, amount: -235_000)
    }
    precondition(asked.plan.schedules.count == 3, "The second change starts another series")
    precondition(asked.finances.mortgageBill(asked.plan) == .none)
    after(&asked) { $0.plan.schedules.append(bill("Tuition", 300_000)) }
    precondition(asked.finances.mortgageBill(asked.plan) == .unsure([asked.plan.schedules[3]]))
    // Two that say mortgage, or one too small to be all of it, don't settle it either.
    let halves = home([bill("MTG 1", terms / 2), bill("MTG 2", terms / 2)])
    precondition(halves.finances.mortgageBill(halves.plan) == .unsure(halves.plan.schedules))
    // A bill that pays another loan isn't the mortgage.
    var car = home([bill("ACME SERVICING", 220_000)])
    car.finances.debts = [Debt(name: "Truck", owner: 0, amount: 900_000, apr: 0, payment: 0)]
    after(&car) { $0.finances.debts[0].bill = $0.plan.schedules[0].id }
    precondition(essentials(car) == 220_000 + terms)
    // Without a rate or a payment there's nothing to count, and the page says so.
    var bare = home([electric])
    after(&bare) { $0.finances.home.loan.rate = nil }
    precondition(essentials(bare) == 10_000)
    precondition(bare.finances.loansWithoutPayment(bare.plan) == ["your mortgage"])
    // The sample's own bill for its mortgage counts once.
    let sample = Finances.sample.essentials(.demo)
    precondition(sample.allSatisfy { $0.note == nil } && sample.contains { $0.name == "Mortgage" })
    // Its Mortgage page shows that bill's amount and says what pays it.
    precondition(Finances.sample.home.loan.payment == BudgetSeed.mortgage)
    precondition(
      Finances.sample.mortgageNote(.demo)
        == "Your bill Mortgage pays this, $1,650.00 a month. Emergency fund counts it once."
        + " It can include taxes and insurance.")
  }

  // With no payment and no terms there's nothing to compare a bill with. A name alone isn't
  // an answer, and every page says the same.
  static func unknownMortgage() {
    func home(_ schedules: [CashSchedule]) -> BudgetBook {
      var book = linked([mortgage])
      book.plan.schedules = schedules
      book.settleSavings(after: nil)
      return book
    }
    func note(_ book: BudgetBook) -> String { book.finances.mortgageNote(book.plan) }
    // Insurance is paid along with a mortgage. It isn't the mortgage, whatever is known.
    var cover = home([bill("Mortgage insurance", 8_000)])
    precondition(cover.finances.mortgageBill(cover.plan) == .none)
    precondition(cover.finances.loansWithoutPayment(cover.plan) == ["your mortgage"])
    precondition(note(cover) == "Emergency fund uses this once you add it.")
    after(&cover) { $0.finances.home.loan.payment = 180_000 }
    precondition(cover.finances.essentials(cover.plan).map(\.cents) == [8_000, 180_000])
    // A small one or a large one with the right name could be it, so ask.
    for cents in [8_000, 220_000] {
      var book = home([bill("Electric", 300_000), bill("BIRCHWOOD MORTGAGE", cents)])
      precondition(book.finances.mortgageBill(book.plan) == .unsure([book.plan.schedules[1]]))
      precondition(book.finances.loansWithoutPayment(book.plan) == ["your mortgage"])
      precondition(note(book).contains("may already pay this"))
      after(&book) { $0.finances.home.loan.bill = $0.plan.schedules[1].id }
      precondition(book.finances.loansWithoutPayment(book.plan).isEmpty)
      precondition(note(book).hasPrefix("Your bill BIRCHWOOD MORTGAGE pays this, "))
      precondition(book.finances.essentials(book.plan).map(\.cents) == [300_000, cents])
    }
    // Two bills the bank saw paying it are the payment, so nothing is missing.
    var halves = home([bill("PMT 1", 90_000), bill("PMT 2", 100_000)])
    after(&halves) { for i in 0...1 { $0.plan.schedules[i].paysLoan = "m" } }
    precondition(halves.finances.loansWithoutPayment(halves.plan).isEmpty)
    precondition(
      note(halves) == "Your bills PMT 1 and PMT 2 pay this, $1,900.00 a month."
        + " Emergency fund counts it once. You can leave this empty.")
  }

  // A bill that changes later counts once until then, and it still is the same bill.
  static func changedBill() {
    var book = BudgetBook.personal(on: day(1, 4))
    book.finances.home.loan.amount = 20_000_000
    book.finances.home.loan.rate = 600
    book.finances.home.term = 360
    book.plan.schedules = [bill("Electric", 10_000), bill("BIRCHWOOD MORTGAGE", 220_000)]
    book.settleSavings(after: nil)
    after(&book) {
      $0.plan.changeLater($0.plan.schedules[1].id, from: day(2, 10), date: nil, amount: -225_000)
    }
    precondition(book.plan.schedules.count == 3, "The change starts a new series")
    func check(_ book: BudgetBook, _ part: Int?, _ cents: Int, _ step: String) {
      let plan = book.plan
      let each = book.finances.essentials(plan).map(\.cents)
      precondition(each == [10_000, cents], "\(step): \(each)")
      // The Spending plan counts the same bills, and money going into savings.
      let listed = plan.schedules.filter { plan.nextOpen($0, plan.paymentStatus) != nil }
      let average = plan.averageMonth(income: false, of: listed.filter { $0.saveTo == nil })
      precondition(plan.monthlyBills == (part == nil ? 10_000 : 10_000 + cents), step)
      precondition(plan.monthlyBills == average, "\(step): \(plan.monthlyBills), not \(average)")
      guard let part else { return }
      precondition(book.finances.mortgageBill(plan) == .paid([plan.schedules[part]]), step)
    }
    check(book, 1, 220_000, "until then")
    // Whatever comes after, this month's bill is still due. Choosing it means the whole series.
    var chosen = book
    after(&chosen) { $0.finances.home.loan.bill = $0.plan.schedules[1].id }
    let terms = book.finances.home.payment
    let account = Account(name: "House fund", owner: 0, kind: .cash)
    let nexts: [(String, (inout CashSchedule) -> Void, Bool)] = [
      ("changed", { _ in }, true),
      ("paused", { $0.rule.active = false }, false),
      ("once", { $0.rule.frequency = .once }, false),
      ("savings", { $0.saveTo = account.id }, false),
    ]
    for (step, change, goesOn) in nexts {
      for var next in [book, chosen] {
        let picked = next.finances.home.loan.bill != nil
        after(&next) {
          $0.finances.accounts.append(account)
          change(&$0.plan.schedules[2])
        }
        check(next, 1, 220_000, step)
        if picked { precondition(next.finances.home.loan.payment == 220_000, step) }
        after(&next) { $0.plan.advance(to: day(2, 12)) }
        after(&next) {
          for part in $0.plan.schedules {
            for date in part.dates(through: day(2, 12)) { $0.plan.clearCash(part, date: date) }
          }
        }
        check(
          next, goesOn ? 2 : nil, goesOn ? 225_000 : picked ? 220_000 : terms, step + " later")
        if picked { precondition(next.finances.home.loan.payment == (goesOn ? 225_000 : 220_000)) }
      }
    }
  }

  // Stopping the bank's updates changes who keeps the balance, not what's owed each month.
  static func stoppedMortgage() {
    func essentials(_ book: BudgetBook) -> Int {
      book.finances.essentials(book.plan).reduce(0) { $0 + $1.cents }
    }
    var loan = mortgage
    loan.loanPayment = 180_000
    var book = linked([loan])
    book.settleSavings(after: nil)
    precondition(essentials(book) == 180_000)
    after(&book) { $0.finances.home.loan.stopBankUpdates() }
    precondition(book.finances.home.loan.bankAccount == nil && essentials(book) == 180_000)
    // The bills the bank showed paying it still do.
    var halves = linked([loan])
    halves.plan.schedules = [bill("PMT 1", 90_000), bill("PMT 2", 100_000)]
    for i in 0...1 { halves.plan.schedules[i].paysLoan = "m" }
    halves.settleSavings(after: nil)
    precondition(essentials(halves) == 190_000)
    after(&halves) { $0.finances.home.loan.stopBankUpdates() }
    precondition(essentials(halves) == 190_000)
  }

  static func bills() {
    func paying(_ schedules: [CashSchedule]) -> BudgetBook {
      var book = linked([car])
      book.plan.feed.noteLoanPayments([
        row("a", 41_000, day(12, 7).plus(-30)), row("b", 41_000, day(12, 7)),
      ])
      book.plan.schedules = schedules
      book.settleSavings(after: nil)
      return book
    }
    func essentials(_ book: BudgetBook) -> Int {
      book.finances.essentials(book.plan).reduce(0) { $0 + $1.cents }
    }
    // Without a bill for it, the payment is added to what you'd have to pay.
    let alone = paying([bill("Rent", 120_000)])
    precondition(alone.finances.debts[0].bill == nil && essentials(alone) == 161_000)
    precondition(alone.finances.essentials(alone.plan).map(\.name) == ["Rent", "Truck Loan"])

    // Exactly one bill for the same cents is the one that pays it, and it counts once.
    var book = paying([bill("Rent", 120_000), bill("SAMPLE MOTORS PMT", 41_000)])
    precondition(book.finances.debts[0].bill == book.plan.schedules[1].id)
    precondition(essentials(book) == 161_000 && essentials(book) == book.plan.monthlyBills)
    // Changing the bill changes the payment once the change starts, even as a new series.
    let old = book.plan.schedules[1]
    after(&book) {
      var next = old
      next.rule.id = UUID()
      next.rule.amount = -45_000
      next.rule.start = day(2, 10)
      next.continues = old.id
      $0.plan.schedules[1].rule.until = day(2, 9)
      $0.plan.schedules[1].rule.ends = true
      $0.plan.schedules.append(next)
    }
    precondition(book.finances.debts[0].bill == book.plan.schedules[1].id)
    precondition(book.finances.debts[0].payment == 41_000)
    after(&book) { $0.plan.advance(to: day(2, 12)) }
    precondition(book.finances.debts[0].bill == book.plan.schedules[2].id)
    precondition(book.finances.debts[0].payment == 45_000)
    // Someone who enters their own amount instead isn't overruled later.
    after(&book) {
      $0.finances.debts[0].bill = nil
      $0.finances.debts[0].payment = 41_000
    }
    after(&book) { $0.plan.feed.lastSync = day(1, 6) }
    precondition(book.finances.debts[0].bill == nil)
    // A deleted bill leaves the last payment behind.
    after(&book) { $0.finances.debts[0].bill = $0.plan.schedules[0].id }
    precondition(book.finances.debts[0].payment == 120_000)
    after(&book) { $0.plan.schedules.remove(at: 0) }
    precondition(book.finances.debts[0].bill == nil && book.finances.debts[0].payment == 120_000)

    // Two that fit: don't guess. Still never count the payment twice.
    let two = paying([bill("SAMPLE MOTORS PMT", 41_000), bill("Piano lessons", 41_000)])
    precondition(two.finances.debts[0].bill == nil && essentials(two) == 82_000)

    // The bank showed this bill landing in the loan. It is the payment, even when the lender
    // reports another amount, or none.
    func seen(_ name: String, _ cents: Int, in loan: String) -> CashSchedule {
      var made = bill(name, cents)
      made.paysLoan = loan
      return made
    }
    var landed = paying([bill("Rent", 120_000), seen("SAMPLE MOTORS PMT", 48_000, in: "c")])
    precondition(landed.finances.debts[0].bill == landed.plan.schedules[1].id)
    precondition(landed.finances.debts[0].payment == 48_000 && essentials(landed) == 168_000)
    // Someone who enters their own amount keeps it, and the bill is still counted once.
    after(&landed) {
      $0.finances.debts[0].bill = nil
      $0.finances.debts[0].payment = 41_000
    }
    after(&landed) { $0.plan.feed.lastSync = day(1, 6) }
    precondition(landed.finances.debts[0].bill == nil && landed.finances.debts[0].payment == 41_000)
    precondition(essentials(landed) == 168_000)
    // Two halves of one payment are both bills, and the loan adds nothing.
    let halves = paying([seen("MOTORS 1", 20_000, in: "c"), seen("MOTORS 2", 21_000, in: "c")])
    precondition(halves.finances.debts[0].bill == nil && essentials(halves) == 41_000)

    // A loan alone at its bank is paid by the one bill that names the bank.
    func lender(_ loans: Int, _ schedules: [CashSchedule]) -> BudgetBook {
      var debts: [BankAccount] = []
      for number in 1...loans {
        var account = BankAccount(
          id: "n\(number)", name: "Birchwood Credit · Truck Loan (000\(number))", currency: "USD",
          balance: -900_000, available: nil, updated: day(1, 4))
        account.institution = "Birchwood Credit"
        debts.append(account)
      }
      var book = linked(debts)
      book.plan.schedules = schedules
      book.settleSavings(after: nil)
      return book
    }
    let named = lender(1, [bill("Rent", 120_000), bill("BIRCHWOOD CREDIT PMT", 30_000)])
    precondition(named.finances.debts[0].bill == named.plan.schedules[1].id)
    precondition(named.finances.debts[0].payment == 30_000 && essentials(named) == 150_000)
    // With two loans there, or two bills that name it, don't guess.
    let pair = lender(2, [bill("BIRCHWOOD CREDIT PMT", 30_000)])
    precondition(pair.finances.debts.allSatisfy { $0.bill == nil } && essentials(pair) == 30_000)
    let both = lender(1, [bill("BIRCHWOOD CREDIT PMT", 30_000), bill("Birchwood Credit card", 9_000)])
    precondition(both.finances.debts[0].bill == nil && essentials(both) == 39_000)
    // Without a payment, say which loan is missing.
    var quiet = linked([mortgage, car])
    quiet.settleSavings(after: nil)
    precondition(quiet.finances.loansWithoutPayment(quiet.plan) == ["your mortgage", "Truck Loan"])
    precondition(quiet.finances.essentials(quiet.plan).isEmpty)
  }

  static func olderBudgets() throws {
    // Saved before loans had balances: the choice was there, the debts weren't.
    var saved = linked([mortgage, car])
    saved.finances.history = []
    saved.finances.modelCards = true
    saved.finances.otherInvestments = nil
    let worth = totals(saved).worth
    var opened = saved
    opened.settleSavings(after: saved)
    precondition(totals(opened).worth == worth && opened.finances.debts.isEmpty)
    precondition(opened.finances.loanOffers(opened.plan.feed).map(\.id) == ["m", "c"])
    after(&opened) {
      for offer in $0.finances.loanOffers($0.plan.feed) {
        $0.finances.trackLoan(offer.bank, $0.plan.feed)
      }
    }
    precondition(totals(opened).worth == worth - 21_500_000)

    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .appendingPathComponent("Fixtures/budget-0.5.0.plist")
    let data = try Data(contentsOf: url)
    let old = try PropertyListDecoder().decode(BudgetBook.self, from: data)
    let text = String(decoding: data, as: UTF8.self)
    for key in ["rateUnknown", "termUnknown", "bankHoldings", "carriedCards", "otherInvestments"] {
      precondition(!text.contains(key))
    }
    // Its rates, terms, cards and retirement forecast mean what they always did.
    precondition(old.finances.debts.allSatisfy { $0.rate == $0.apr })
    precondition(old.finances.home.term == old.finances.home.months && old.finances.home.ready)
    precondition(old.finances.retirementScope == .investments)
    precondition(old.finances.carriedCards == nil)
    var next = old
    next.settleSavings(after: old)
    precondition(next.finances.debts == old.finances.debts && next.finances.home == old.finances.home)
    precondition(
      next.finances.projection(next.plan, owner: nil).map(\.portfolio)
        == old.finances.projection(old.plan, owner: nil).map(\.portfolio))
    let copy = try PropertyListDecoder().decode(
      BudgetBook.self, from: PropertyListEncoder().encode(opened))
    precondition(copy.finances.debts == opened.finances.debts)
    precondition(copy.finances.home == opened.finances.home)
  }

  static func cards() {
    var book = BudgetBook.personal(on: day(1, 4))
    let travel = book.plan.saveCard(name: "Travel")!
    let store = book.plan.saveCard(name: "Store")!
    book.plan.manualOpening = [travel: 60_000, store: 20_000]
    precondition(!book.finances.modelCards, "New budgets plan to pay cards in full")
    precondition(book.finances.payoffDebts(book.plan, owner: nil).isEmpty)
    let worth = totals(book).worth
    book.finances.carriedCards = [travel]
    var debts = book.finances.payoffDebts(book.plan, owner: nil)
    precondition(debts.map(\.name) == ["Travel"] && debts[0].amount == 60_000)
    precondition(debts[0].outlook == .needsRate, "Not a debt that fails at 0%")
    debts[0].rate = 2_400
    book.finances.cardPlans[travel] = debts[0]
    precondition(book.finances.payoffDebts(book.plan, owner: nil)[0].outlook == .needsPayment)
    book.finances.modelCards = true
    precondition(book.finances.payoffDebts(book.plan, owner: nil).count == 2)
    precondition(totals(book).worth == worth && totals(book).cards == 80_000)
    book.finances.modelCards = false
    book.finances.carriedCards = []
    precondition(book.finances.payoffDebts(book.plan, owner: nil).isEmpty)
    precondition((try? BudgetBackup(book: book)) != nil)
    book.finances.carriedCards = [Card()]
    precondition((try? BudgetBackup(book: book)) == nil)
  }

  // Adding a card that carries a balance happens when its terms are saved, not before.
  static func carriedCard() {
    var book = BudgetBook.personal(on: day(1, 4))
    let travel = book.plan.saveCard(name: "Travel")!
    let store = book.plan.saveCard(name: "Store")!
    book.plan.manualOpening = [travel: 60_000, store: 20_000]
    book.settleSavings(after: nil)
    func shown() -> [String] { book.finances.payoffDebts(book.plan, owner: nil).map(\.name) }
    let before = book
    // What the editor opens with. Cancel stops here and leaves nothing behind.
    let opened = book.finances.cardDebt(travel, book.plan)
    precondition(opened.name == "Travel" && opened.amount == 60_000 && opened.rate == nil)
    precondition(shown().isEmpty && book.finances.carriedCards == nil)
    var draft = opened
    draft.rate = 2_400
    draft.payment = 5_000
    after(&book) { $0.finances.save(draft, opened: opened) }
    precondition(shown() == ["Travel"] && book.finances.carriedCards == [travel])
    precondition(book.finances.payoffDebts(book.plan, owner: nil)[0].rate == 2_400)
    // Undo puts back the copy from before the editor opened, and the card goes with it.
    book = before
    precondition(!book.settleSavings(after: before) && shown().isEmpty)
    precondition(book.finances.carriedCards == nil && book.finances.cardPlans.isEmpty)
    // With every card included, saving terms doesn't also pick this one.
    book.finances.modelCards = true
    book.finances.save(draft, opened: opened)
    precondition(shown().count == 2 && book.finances.carriedCards == nil)
  }

  static func unknownTerms() {
    var home = BudgetBook.personal(on: day(1, 4)).finances.home
    precondition(home.ready && home.loan.rate == nil && home.term == nil, "Nothing to work out")
    home.value = 30_000_000
    home.loan.amount = 20_000_000
    precondition(!home.ready)
    home.loan.rate = 0
    precondition(!home.ready)
    home.term = 240
    precondition(home.ready && home.payment == 83_334)
    home.loan.rate = nil
    precondition(!home.ready && home.loan.apr == 0)

    // The long view leaves the home out until its value and terms are known.
    var f = BudgetBook.personal(on: day(1, 4)).finances
    f.home = home
    precondition(f.projection(owner: nil).allSatisfy { $0.equity == 0 })
    f.home.loan.rate = 400
    precondition(f.projection(owner: nil)[0].equity == 10_000_000)
    f.home.value = 0
    precondition(f.projection(owner: nil).allSatisfy { $0.equity == 0 })

    var debt = Debt(name: "Car", owner: 0, amount: 100_000, apr: 0, payment: 0, rateUnknown: true)
    precondition(debt.outlook == .needsRate)
    debt.rate = 1_200
    precondition(debt.rateUnknown == nil && debt.outlook == .needsPayment)
    debt.payment = 1_000
    precondition(debt.outlook == .never)
    debt.payment = 101_000
    precondition(debt.outlook == .done(months: 1, interest: 1_000))
  }

  static func holdings() throws {
    func fund(_ cents: Int, _ list: [BankHolding]?, _ date: Date = day(1, 4)) -> BankAccount {
      var account = bank("f", "Brokerage (0006)", cents, date)
      account.holdings = list
      return account
    }
    func holding(_ symbol: String, _ cents: Int, _ listed: Date? = nil) -> BankHolding {
      BankHolding(symbol: symbol, name: symbol + " Fund", shares: 2, value: cents, listed: listed)
    }
    let list = [holding("BBB", 395_000), holding("AAA", 600_000)]
    var book = linked([], [fund(1_000_000, list)])
    book.plan.feed.setPreferences(["f": .investment])
    book.settleSavings(after: nil)
    func account() -> Account { book.finances.accounts[0] }
    func lines() -> [String] {
      account().holdingLines.map { "\($0.title) \($0.cents.map(String.init) ?? "-")" }
    }
    // Largest first, with the rest of the balance on its own line. The bank's total stands.
    precondition(lines() == ["AAA 600000", "BBB 395000", "Cash and other 5000"])
    precondition(account().value == 1_000_000 && totals(book).saved == 1_000_000)
    // Prices from another moment can come out a little high.
    after(&book) { $0.plan.feed.accounts[1] = fund(990_000, list, day(1, 5)) }
    precondition(lines().last == "Priced at a different time -5000" && account().value == 990_000)
    // Far from the balance, the amounts would only mislead.
    after(&book) { $0.plan.feed.accounts[1] = fund(500_000, list, day(1, 6)) }
    precondition(lines() == ["AAA -", "BBB -"] && account().value == 500_000)
    // A reply without a list keeps the last one. An empty list means there are none.
    after(&book) { $0.plan.feed.accounts[1] = fund(1_100_000, nil, day(1, 7)) }
    precondition(lines().last == "Cash and other 105000")
    after(&book) { $0.plan.feed.accounts[1] = fund(1_100_000, [], day(1, 8)) }
    precondition(lines().isEmpty && account().value == 1_100_000)

    // The date shows only when the list is from an earlier day.
    after(&book) {
      $0.plan.feed.accounts[1] = fund(1_100_000, [holding("AAA", 1, day(1, 9))], day(1, 9))
    }
    precondition(account().holdingsDate == nil)
    after(&book) {
      $0.plan.feed.accounts[1] = fund(1_100_000, [holding("AAA", 1, day(1, 9))], day(1, 11))
    }
    precondition(account().holdingsDate == day(1, 9))

    // What someone typed is kept and never added to the bank's total.
    let typed = Holding(symbol: "MINE", units: 1_000_000, price: 5_000)
    after(&book) { $0.finances.accounts[0].holdings = [typed] }
    precondition(account().value == 1_100_000 && account().holdings.count == 1)
    let backup = try BudgetBackup(book: book)
    let restored = try BudgetBackup.open(backup.file, code: backup.code)
    precondition(restored.finances.accounts[0].bankHoldings == account().bankHoldings)
    precondition(restored.finances.accounts[0].value == 1_100_000)
    after(&book) { $0.finances.accounts[0].stopBankUpdates() }
    precondition(account().value == 1_100_000 && account().holdingLines.isEmpty)
    precondition(account().holdings.count == 1)

    // An open editor doesn't bring back an older list.
    var editing = linked([], [fund(1_000_000, list)])
    editing.plan.feed.setPreferences(["f": .investment])
    editing.settleSavings(after: nil)
    let opened = editing.finances.accounts[0]
    after(&editing) {
      $0.plan.feed.accounts[1] = fund(1_200_000, [holding("CCC", 1_200_000)], day(1, 6))
    }
    var draft = opened
    draft.name = "Long term"
    after(&editing) { $0.finances.save(draft, opened: opened) }
    precondition(editing.finances.accounts[0].name == "Long term")
    precondition(editing.finances.accounts[0].holdingLines.map(\.title) == ["CCC"])

    // Damaged loans and holdings don't open.
    var sound = linked([mortgage, car], [fund(1_000_000, list)])
    sound.plan.feed.setPreferences(["f": .investment])
    sound.settleSavings(after: nil)
    let file = try BudgetBackup(book: sound)
    let key = SymmetricKey(data: Data(base64Encoded: file.code)!)
    let header = Data("BudgetPuffin/1\n".utf8)
    func opens(_ change: (inout Finances) -> Void) throws -> Bool {
      var book = try BudgetBackup.open(file.file, code: file.code)
      change(&book.finances)
      let box = try AES.GCM.seal(JSONEncoder().encode(book), using: key, authenticating: header)
      return (try? BudgetBackup.open(header + box.combined!, code: file.code)) != nil
    }
    let intact = try opens { _ in }
    precondition(intact)
    let changes: [(inout Finances) -> Void] = [
      { $0.debts[0].bankAccount = "m" }, { $0.debts[0].bankAccount = "" },
      { $0.accounts[0].bankAccount = "c" }, { $0.debts[0].amount = -1 },
      { $0.debts[0].payment = .max }, { $0.debts[0].bankPayment = .max }, { $0.debts[0].bankUpdated = .distantFuture },
      { $0.accounts[0].bankHoldings = [BankHolding(symbol: "A", name: "A", shares: 1, value: .max)] },
      { $0.accounts[0].bankHoldings = Array(repeating: list[0], count: 501) },
    ]
    for (i, change) in changes.enumerated() {
      let accepted = try opens(change)
      precondition(!accepted, "Damaged data \(i) should not open")
    }
  }

  // The bank's list explains the bank's balance, not one someone typed since.
  static func oldHoldings() {
    func fund(_ date: Date) -> BankAccount {
      var account = bank("f", "Brokerage (0006)", 1_000_000, date)
      account.holdings = [BankHolding(symbol: "AAA", name: "AAA Fund", shares: 2, value: 900_000)]
      return account
    }
    var book = linked([], [fund(day(1, 4))])
    book.plan.feed.setPreferences(["f": .investment])
    book.settleSavings(after: nil)
    after(&book) { $0.plan.unlinkBank() }
    let opened = book.finances.accounts[0]
    func saved(_ change: (inout Account) -> Void) -> BudgetBook {
      var next = book
      var draft = opened
      change(&draft)
      after(&next) { $0.finances.save(draft, opened: opened) }
      return next
    }
    precondition(saved { $0.name = "Long term" }.finances.accounts[0].holdingLines.count == 2)
    let removed = saved { $0.bankHoldings = nil }
    precondition(removed.finances.accounts[0].value == 1_000_000)
    precondition(removed.finances.accounts[0].bankHoldings == nil)
    let typed = saved { $0.balance = 1_200_000 }
    precondition(typed.finances.accounts[0].value == 1_200_000)
    precondition(typed.finances.accounts[0].holdingLines.isEmpty, "Not cash and other")
    // Both still pick up where they left off, with the bank's list.
    for var next in [removed, typed] {
      after(&next) {
        $0.plan.feed.id = UUID()
        $0.plan.feed.linked = true
        $0.plan.feed.accounts = [fund(day(1, 8))]
        $0.plan.feed.setPreferences(["f": .investment])
      }
      precondition(next.finances.accounts.map(\.value) == [1_000_000])
      precondition(next.finances.accounts[0].holdingLines.count == 2)
    }
  }

  static func names() {
    func tidy(_ name: String) -> String { bank("x", name, 0).title }
    func origin(_ name: String) -> String? { bank("x", name, 0).origin }
    precondition(tidy("HOME LOAN - 0001 (0001)") == "Home Loan")
    precondition(origin("HOME LOAN - 0001 (0001)") == "Harbor ·0001")
    precondition(tidy("Everyday Savings ...0002") == "Everyday Savings")
    precondition(origin("Everyday Savings xx0002") == "Harbor ·0002")
    precondition(origin("Sample Card (90001)") == "Harbor ·0001", "The last four digits")
    precondition(tidy("Rewards® Savings") == "Rewards Savings" && origin("Savings") == "Harbor")
    // A year or a number that's part of the name stays.
    precondition(tidy("Vacation 2027 (0003)") == "Vacation 2027")
    precondition(tidy("Vacation 2027") == "Vacation 2027" && tidy("529 Plan") == "529 Plan")
    precondition(tidy("(0004)") == "Account")
    precondition(tidy("Someday money - Long range mix - Roth IRA (0005)") == "Roth IRA")
    precondition(tidy("Trip - Spain") == "Trip - Spain")
    var account = bank("x", "Savings (0006)", 0)
    account.institution = "Harbor (Personal login) "
    precondition(account.origin == "Harbor ·0006")
    account.institution = nil
    precondition(account.origin == "·0006")
    var book = linked([], [bank("s", "RAINY DAY SAVINGS (0007)", 5_000)])
    book.plan.feed.setPreferences(["s": .savings])
    book.settleSavings(after: nil)
    precondition(book.finances.accounts[0].name == "Rainy Day Savings")
    precondition(book.plan.feed.origin(of: "s") == "Harbor ·0007")
    precondition(book.plan.feed.origin(of: nil) == nil)
  }

  static func returns() {
    var book = linked(
      [], [
        bank("a", "Index Investing (0001)", 100), bank("b", "Bond Fund (0002)", 100),
        bank("d", "Emergency Fund (0003)", 100), bank("e", "Savings", 100),
      ])
    book.plan.feed.setPreferences([
      "a": .investment, "b": .investment, "d": .investment, "e": .savings,
    ])
    book.settleSavings(after: nil)
    precondition(book.finances.accounts.map(\.yearlyReturn) == [nil, 400, 400, nil])
    precondition(book.finances.accounts.map(book.finances.yearlyReturn) == [850, 400, 400, 0])
    // Someone's own rate, or none, is never replaced later.
    after(&book) {
      $0.finances.accounts[1].yearlyReturn = 300
      $0.finances.accounts[2].yearlyReturn = nil
    }
    after(&book) {
      $0.plan.feed.accounts[2] = bank("b", "Bond Fund (0002)", 200, day(1, 6))
      $0.plan.feed.accounts[3] = bank("d", "Emergency Fund (0003)", 200, day(1, 6))
    }
    precondition(book.finances.accounts.map(\.yearlyReturn) == [nil, 300, nil, nil])
  }

  static func retirement() {
    var book = BudgetBook.personal(on: day(1, 4))
    var ira = Account(name: "IRA", owner: 0, kind: .retirement, balance: 1_000_000)
    ira.contribution = 10_000
    var other = Account(name: "Brokerage", owner: 0, kind: .market, balance: 500_000)
    other.contribution = 30_000
    book.finances.accounts = [ira, other]
    book.finances.rate = 0
    book.finances.years = 40
    func last() -> Int { book.finances.projection(book.plan, owner: nil).last!.portfolio }
    // Retirement accounts by default, with one switch for the rest.
    precondition(book.finances.retirementScope == .retirement && last() == 1_000_000 + 4_800_000)
    book.finances.otherInvestments = true
    precondition(last() == 1_500_000 + 19_200_000)
    book.finances.otherInvestments = false
    // The typed deposit is a total for the accounts on the page.
    book.finances.profiles[0]?.monthly = 25_000
    precondition(book.finances.unassignedDeposit(book.plan, owner: nil) == 15_000)
    precondition(last() == 1_000_000 + 12_000_000, "Deposits go on until there's an age")
    precondition(book.finances.profiles[0]?.hasAge == false)
    precondition(book.finances.monthsToRetirement(owner: nil) == nil)
    book.finances.profiles[0]?.age = 50
    book.finances.profiles[0]?.stop = 60
    book.finances.profiles[0]?.ageConfirmed = true
    precondition(last() == 1_000_000 + 3_000_000)
    // Savings shows both, and its forecast still agrees.
    precondition(
      book.finances.outlook(book.plan, owner: nil, months: 12).added[12] == 12 * 55_000)
    precondition(SavingsScope.allCases.map(\.rawValue) == ["Everything", "Savings", "Investments"])
    book.finances.reconcile([0, 1])
    precondition(book.finances.profiles[1]?.hasAge == false)
    // In older budgets a deposit counted as an answer, and it still does.
    precondition(Profile(monthly: 100).hasAge && !Profile().hasAge)
  }

  // Clearing the age leaves the stop age behind. Deposits go on, and the notice agrees.
  static func clearedAge() {
    var book = BudgetBook.personal(on: day(1, 4))
    book.finances.rate = 0
    book.finances.profiles[0] = Profile(age: 35, stop: 30, monthly: 25_000, ageConfirmed: false)
    func bothSay(_ cents: Int) -> Bool {
      let next = book.finances.outlook(book.plan, owner: nil, scope: .retirement, months: 1)
      return next.added[1] == cents
        && book.finances.unassignedDeposit(book.plan, owner: nil) == cents
    }
    precondition(bothSay(25_000))
    book.finances.profiles[0]?.ageConfirmed = true
    precondition(bothSay(0))
    book.finances.profiles[0]?.stop = 36
    precondition(bothSay(25_000))
  }
}
