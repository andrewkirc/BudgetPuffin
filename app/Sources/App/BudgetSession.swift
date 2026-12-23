// SPDX-License-Identifier: MPL-2.0
import SwiftUI

#if BUDGETPUFFIN_REVIEW
  import CryptoKit
#endif

@MainActor final class BudgetSession: ObservableObject {
  enum Screen { case start, book, locked }
  @Published private(set) var screen: Screen = .start
  @Published private(set) var failure: String?
  @Published private(set) var canRecover = false
  let connection = BankConnection()
  private(set) lazy var pendingSetup = PendingBankSetup(store: store)
  @Published var editor: Editor?
  @Published private(set) var erasing = false
  // Today sums up a new bank setup until it's dismissed or the app closes.
  @Published var justSetUp = false
  // Every edit moves this forward, so Undo never overwrites newer work.
  private(set) var revision = 0
  private struct UndoPoint {
    let book: BudgetBook
    let revision: Int
  }
  @Published private var undoPoint: UndoPoint?
  private var settling = false
  private var restoring = false
  @Published var book = BudgetBook.demo {
    didSet {
      // Every edit, bank refresh and undo passes through here, so savings balances
      // and their history can't miss one. Setting the book runs this again.
      var next = book
      if !settling, next.settleSavings(after: screen != .book ? nil : restoring ? book : oldValue) {
        settling = true
        book = next
        settling = false
        return
      }
      revision += 1
      if screen == .book && !book.plan.isDemo { save() }
    }
  }
  private let store: BudgetStore

  init(store: BudgetStore? = nil) {
    #if BUDGETPUFFIN_REVIEW
      let transientKey = SymmetricKey(size: .bits256)
      self.store =
        store
        ?? BudgetStore(folder: URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)) {
          _ in transientKey
        }
    #else
      self.store = store ?? BudgetStore()
    #endif
    #if BUDGETPUFFIN_REVIEW
      if ProcessInfo.processInfo.arguments.contains("live-check") && store == nil {
        start(.reviewFixture)
      } else if !ProcessInfo.processInfo.arguments.contains("welcome") {
        demo()
      }
    #else
      if self.store.exists { load() }
    #endif
  }

  var hasPersonalBook: Bool { store.exists }

  var canUndo: Bool { undoPoint?.revision == revision }

  // Offer one step back to the book as it was before an edit. A bank refresh in
  // between brings new transactions, and restoring the old copy would drop them.
  // Nothing can come in between when the edit happened in one step.
  @discardableResult
  func offerUndo(to before: BudgetBook, from start: Int, inOneStep: Bool = false) -> Bool {
    let safe =
      revision != start
      && (inOneStep || before.plan.feed.refreshStamp == book.plan.feed.refreshStamp)
      && before.plan.isDemo == book.plan.isDemo && before.plan.today == book.plan.today
      && !erasing
    undoPoint = safe ? UndoPoint(book: before, revision: revision) : nil
    return safe
  }

  func undo() {
    guard canUndo, let point = undoPoint else { return }
    undoPoint = nil
    // An earlier copy already has its balances. It isn't a new edit to act on.
    restoring = true
    book = point.book
    restoring = false
  }

  func clearUndo() { undoPoint = nil }
  func load(recover: Bool = false) {
    screen = .locked
    canRecover = false
    do {
      var next = try recover ? store.recover() : store.open()
      let saved = next
      next.plan.advance(to: .now)
      next.finances.reconcile(next.plan.members.map(\.id))
      next.settleSavings(after: saved)
      // Already compared with the saved copy, so it isn't a budget seen for the first time.
      settling = true
      book = next
      settling = false
      if next.plan.feed.linked { try? pendingSetup.clear() }
      failure = nil
      screen = .book
      // Balance history starts the first time an older budget opens.
      if saved.finances.history == nil && next.finances.history != nil { save() }
    } catch StoreError.cannotUnlock {
      failure = "Unlock this device and allow Keychain access to open your budget."
    } catch StoreError.newerVersion {
      failure = "Open your budget with the newer version of BudgetPuffin that saved it."
    } catch {
      failure = "Your saved budget couldn’t be opened. The file has been preserved."
      canRecover = store.hasBackup
    }
  }

  func save() {
    guard !erasing else { return }
    do {
      try store.save(book)
      if book.plan.feed.linked && pendingSetup.exists { try? pendingSetup.clear() }
      if failure != nil { failure = nil }
    } catch StoreError.changedElsewhere {
      failure =
        "Another copy changed your budget. Changes in this window are unsaved. Close the other copy and reopen the saved budget."
    } catch StoreError.cannotUnlock {
      failure = "Changes are unsaved. Unlock your device and allow Keychain access, then retry."
    } catch {
      failure = "Changes are unsaved. Check available storage and retry before closing."
    }
  }

  func erase() async throws {
    guard screen == .book, !book.plan.isDemo, !connection.busy, !erasing else {
      throw StoreError.invalidData
    }
    erasing = true
    defer { erasing = false }
    // Keychain can prompt. Keep the confirmation open and suspend autosaves
    // until the store has finished checking and removing this revision.
    try await Task.detached { [store] in
      try store.erase {
        #if !BUDGETPUFFIN_REVIEW
          try BankKeychain.removeAll()
        #endif
      }
    }.value
    try pendingSetup.clear()
    HouseholdSharing.resetDevice()
    BankConnection.clearRequests()
    for key in [
      "appearance", "hideBankRow", "savings.years", "savings.scope", "savings.compare",
    ] { UserDefaults.standard.removeObject(forKey: key) }
    screen = .start
    editor = nil
    justSetUp = false
    undoPoint = nil
    book = .demo
    failure = nil
    canRecover = false
  }

  func start(_ newBook: BudgetBook) {
    guard !store.exists, !newBook.plan.isDemo else { return }
    screen = .book
    book = newBook
  }

  func demo() {
    guard failure == nil else { return }
    book = .demo
    screen = .book
  }

  func leaveDemo() {
    if store.exists { load() } else { screen = .start }
  }
}

struct StartBudget: View {
  @ObservedObject var session: BudgetSession
  @State private var start: BudgetSetup.Path?
  @State private var recover = false
  @Environment(\.dynamicTypeSize) private var type

  var body: some View {
    if let start, session.screen == .start {
      BudgetSetup(plan: .personal(), path: start, updating: false, pending: session.pendingSetup) { _ in
        self.start = nil
      } onSave: { plan in
        var book = BudgetBook.personal(on: plan.today)
        book.plan = plan
        session.start(book)
        session.justSetUp = plan.feed.linked
      }
    } else {
      GeometryReader { geo in
        let wide = geo.size.width > 810 && type <= .xxLarge
        let layout =
          wide ? AnyLayout(HStackLayout(spacing: 44)) : AnyLayout(VStackLayout(spacing: 24))
        ScrollView {
          layout {
            VStack(alignment: .leading, spacing: 18) {
              Coast().frame(height: wide ? 218 : 142).background(Color.tide)
                .clipShape(RoundedRectangle(cornerRadius: 22)).accessibilityHidden(true)
              Text(session.screen == .locked ? "BudgetPuffin" : "What can I\nspend today?")
                .font(.editorial(wide ? 51 : 39)).tracking(-1).accessibilityAddTraits(.isHeader)
            }.frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 16) {
              if session.screen == .locked {
                locked
              } else {
                welcome
              }
            }.frame(maxWidth: .infinity, alignment: .leading)
          }.frame(maxWidth: wide ? 870 : 440).padding(24).frame(maxWidth: .infinity)
        }.defaultScrollAnchor(.center, for: .alignment)
          .background(Color.paper.ignoresSafeArea())
      }
    }
  }

  @ViewBuilder private var welcome: some View {
    Text(
      "Connect your banks and we’ll find your paychecks and bills. Review them before we estimate what you can spend."
    )
    .font(.title3).fixedSize(horizontal: false, vertical: true)
    .householdInvitations(plan: nil)
    Button {
      start = .banks
    } label: {
      Label(session.pendingSetup.exists ? "Continue bank setup" : "Connect my banks", systemImage: "building.columns")
        .frame(maxWidth: .infinity, minHeight: 32)
    }.buttonStyle(.primary).controlSize(.large).keyboardShortcut(.defaultAction)
    Button {
      start = .manual
    } label: {
      Text("Set up manually").frame(maxWidth: .infinity, minHeight: 32)
    }.buttonStyle(.bordered).controlSize(.large)
    Label(
      "Read-only access through SimpleFIN. Your budget is saved on this device.",
      systemImage: "lock"
    )
    .foregroundStyle(Color.subtle).font(.callout).fixedSize(horizontal: false, vertical: true)
    Divider()
    Group {
      Button { session.demo() } label: {
        Label("Explore a sample household", systemImage: "play.circle").tappable()
      }
      BackupImportButton(session: session)
    }.buttonStyle(.borderless).font(.callout)
  }

  @ViewBuilder private var locked: some View {
    Text(session.failure ?? "Opening your budget…")
    Button("Try again") { session.load() }.buttonStyle(.primary)
    if session.canRecover {
      Button("Recover previous save") { recover = true }
        .confirmationDialog(
          "Restore the previous save? The unreadable file will be kept.", isPresented: $recover
        ) {
          Button("Recover previous save") {
            HouseholdSharing.pauseUpdates()
            session.load(recover: true)
          }
        }
    }
  }
}
