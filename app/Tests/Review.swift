// SPDX-License-Identifier: MPL-2.0
// Opt-in, local QA only. A standard build does not compile this file.
import SwiftUI

extension BudgetBook {
  static var reviewFixture: BudgetBook {
    var sample = BudgetBook.personal()
    var p = sample.plan
    p.setHousehold(p.members + [Member(id: 1, name: "Member 2")])
    let shared = p.saveCard(name: "Shared card")!
    p.cardSplits[shared] = p.everyone
    p.schedules = [
      CashSchedule(
        rule: Rule(name: "Take-home pay", amount: 150000, start: p.today, until: p.today))
    ]
    p.checking = 120000
    p.rules = [Rule(name: "Groceries", amount: 20000, start: p.today, until: p.limit)]
    let hold = BankTransaction(
      id: "dinner", account: "test", date: p.today, name: "Dinner", amount: -8000, pending: true)
    p.receiveTransactions([hold], for: .card(shared))
    let final = BankTransaction(
      id: "dinner", account: "test", date: p.today, name: "Dinner", amount: -9600, pending: false)
    p.receiveTransactions([final], for: .card(shared))
    let grocery = BankTransaction(
      id: "grocery", account: "test2", date: p.today, name: "Groceries", amount: -18650,
      pending: false)
    p.receiveTransactions([grocery], for: .card(.primary))
    precondition(p.charges.count == 1 && p.charges[0].mine == 4800 && p.feed.reviewCount == 1)
    sample.plan = p
    sample.finances.reconcile(p.members.map(\.id))
    return sample
  }
}

extension Workspace {
  @MainActor static func checkStorage() -> Bool {
    let output = ProcessInfo.processInfo.environment["BUDGETPUFFIN_TEST_OUTPUT"].map {
      URL(fileURLWithPath: $0)
    }
    let marker = (output ?? URL.temporaryDirectory).appendingPathComponent(
      "budget-storage-check.txt")
    let directory = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let account = "BudgetPuffin-test-" + UUID().uuidString
    defer {
      try? FileManager.default.removeItem(at: directory)
      try? LocalKey.remove(account: account)
    }
    do {
      func newStore() -> BudgetStore {
        BudgetStore(folder: directory, removeKey: { try LocalKey.remove(account: account) }) {
          try LocalKey.load(create: $0, account: account)
        }
      }
      try "started".write(to: marker, atomically: true, encoding: .utf8)
      let store = newStore()
      var book = BudgetBook.personal()
      book.plan.minimumChecking = 30_000
      book.plan.checking = 132000
      book.plan.charges = [book.plan.newCharge(name: "Market", amount: 1003)]
      let test = BudgetSession(store: store)
      test.start(book)
      test.book.plan.minimumChecking += 100
      guard test.failure == nil else { throw StoreError.invalidData }
      try "saved".write(to: marker, atomically: true, encoding: .utf8)
      let reopened = try newStore().open()
      guard reopened.plan.minimumChecking == 30_100, reopened.plan.spent == 1003 else {
        throw StoreError.invalidData
      }
      // Undo restores one edit, and never reaches past newer work or a bank refresh.
      var (before, start) = (test.book, test.revision)
      test.book.plan.minimumChecking += 100
      guard test.offerUndo(to: before, from: start), test.canUndo else { throw StoreError.invalidData }
      test.undo()
      guard test.book.plan.minimumChecking == 30_100, !test.canUndo else {
        throw StoreError.invalidData
      }
      (before, start) = (test.book, test.revision)
      test.book.plan.minimumChecking += 100
      test.offerUndo(to: before, from: start)
      test.book.plan.minimumChecking += 100
      guard !test.canUndo else { throw StoreError.invalidData }
      (before, start) = (test.book, test.revision)
      test.book.plan.minimumChecking += 100
      test.book.plan.feed.lastSync = .now
      guard !test.offerUndo(to: before, from: start) else { throw StoreError.invalidData }
      // Importing a statement adds bank entries too, and it's one change someone made.
      (before, start) = (test.book, test.revision)
      let row = BankTransaction(
        id: "row", account: "file", date: test.book.plan.today, name: "Cafe", amount: -1_250,
        pending: false)
      test.book.plan.receiveTransactions([row], for: .card(.primary))
      guard test.offerUndo(to: before, from: start, inOneStep: true), test.canUndo else {
        throw StoreError.invalidData
      }
      test.undo()
      guard test.book.plan.charges.count == 1, test.book.plan.feed.records.isEmpty else {
        throw StoreError.invalidData
      }
      // Undo also puts savings back, and never acts on the older copy as a new edit.
      let day = test.book.plan.today
      let fund = Account(name: "Fund", owner: 0, kind: .cash, balance: 10_000)
      test.book.finances.accounts = [fund]
      test.book.plan.schedules = [
        CashSchedule(
          rule: Rule(
            name: "Fund", amount: -5_000, start: day, frequency: .monthly, until: day.plus(90)),
          saveTo: fund.id)
      ]
      func holds(_ cents: Int, _ accounts: Int = 1) -> Bool {
        test.book.finances.accounts.count == accounts
          && test.book.finances.accounts[0].balance == cents
      }
      test.book.plan.clearCash(test.book.plan.schedules[0], date: day)
      guard holds(15_000) else { throw StoreError.invalidData }
      (before, start) = (test.book, test.revision)
      test.book.plan.undoCash(test.book.plan.schedules[0].key(day))
      guard holds(10_000), test.offerUndo(to: before, from: start) else {
        throw StoreError.invalidData
      }
      test.undo()
      guard holds(15_000), test.book.finances.transfers?.count == 1 else {
        throw StoreError.invalidData
      }
      let bank = BankAccount(
        id: "bank", name: "Bank savings", currency: "USD", balance: 7_000, available: nil,
        updated: .now)
      var linked = test.book
      linked.plan.feed.linked = true
      linked.plan.feed.accounts = [bank]
      linked.plan.feed.setPreferences(["bank": .savings])
      test.book = linked
      guard holds(15_000) else { throw StoreError.invalidData }
      (before, start) = (test.book, test.revision)
      test.book.finances.track(bank, as: .savings, test.book.plan.feed)
      guard holds(15_000, 2), test.offerUndo(to: before, from: start) else {
        throw StoreError.invalidData
      }
      test.undo()
      guard holds(15_000), test.book.finances.leftOut?.isEmpty != false,
        test.book.finances.bankOffers(test.book.plan.feed).count == 1
      else { throw StoreError.invalidData }
      try store.erase {}
      guard !newStore().exists,
        (try? LocalKey.load(create: false, account: account)) == nil
      else { throw StoreError.invalidData }
      try store.save(.personal())
      let fresh = try newStore().open()
      guard fresh.plan.charges.isEmpty, !store.hasBackup else { throw StoreError.invalidData }
      try "passed".write(to: marker, atomically: true, encoding: .utf8)
      return true
    } catch {
      try? "failed".write(to: marker, atomically: true, encoding: .utf8)
      return false
    }
  }
  @MainActor func runReview() async {
    let args = ProcessInfo.processInfo.arguments
    #if os(iOS)
      if let prepare = ButtonCheck.prepare { return prepare(self) }
      if args.contains("button-check") { return await ButtonCheck.run(args) }
    #endif
    if args.contains("storage-check") {
      note = Self.checkStorage() ? "Encrypted storage and Keychain verified" : "Storage test failed"
      return
    }
    if args.contains("live-check") && args.contains("resolve") && !p.isDemo {
      precondition(p.resolveBank("grocery", as: .add, reserve: p.bookings.first?.key))
      precondition(p.automaticBudget?.remaining == 126550 && p.planned == 0 && p.tab == 4800)
    }
    if !p.isDemo && args.contains("bridge") { sync() }
    if args.contains("dark") { UserDefaults.standard.set("dark", forKey: "appearance") }
    if args.contains("light") { UserDefaults.standard.set("light", forKey: "appearance") }
    if args.contains("post") {
      for _ in 1...3 { sync() }
      note = ""
      precondition(p.charges.count == 2 && p.remaining == 735750)
    }
    for item in Page.allCases where args.contains(item.rawValue) {
      page = item
    }
    #if os(macOS)
      if let path = ProcessInfo.processInfo.environment["BUDGETPUFFIN_SNAPSHOTS"] {
        // Render only the prototype's own content view. Never capture the desktop.
        do {
          try await Task.sleep(for: .milliseconds(750))
          guard let window = NSApp.windows.first(where: { $0.title.contains("BudgetPuffin") }),
            let content = window.contentView
          else { fatalError("BudgetPuffin window not found") }
          window.setContentSize(.init(width: 1310, height: 845))
          for item in Page.allCases {
            page = item
            try await Task.sleep(for: .milliseconds(480))
            let rep = content.bitmapImageRepForCachingDisplay(in: content.bounds)!
            content.cacheDisplay(in: content.bounds, to: rep)
            let data = rep.representation(using: .png, properties: [:])!
            try data.write(
              to: URL(fileURLWithPath: path).appendingPathComponent("Mac-" + item.rawValue + ".png")
            )
          }
          NSApp.terminate(nil)
        } catch { fatalError(error.localizedDescription) }
      }
    #endif
  }
}
