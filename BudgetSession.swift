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
  @Published var book = BudgetBook.demo {
    didSet {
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
  func load(recover: Bool = false) {
    screen = .locked
    canRecover = false
    do {
      var next = try recover ? store.recover() : store.open()
      next.plan.advance(to: .now)
      next.finances.reconcile(next.plan.members.map(\.id))
      book = next
      failure = nil
      screen = .book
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
    do {
      try store.save(book)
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
  @State private var creating = false
  @State private var cap = ""
  @State private var checking = ""
  @State private var name = ""
  @State private var size = 1
  @State private var other = ""
  @State private var third = ""
  @State private var recover = false

  private var names: [String] {
    let names = [name, other, third].prefix(size).map {
      $0.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    return names.enumerated().map { i, name in
      name.isEmpty ? (i == 0 ? "You" : "Member \(i + 1)") : name
    }
  }
  private var valid: Bool {
    (parse(cap) ?? 0) > 0 && (checking.isEmpty || parse(checking) != nil)
      && Set(names.map { $0.lowercased() }).count == size
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 18) {
        Coast().frame(height: creating ? 116 : 195).background(Color.tide)
          .clipShape(RoundedRectangle(cornerRadius: 22)).accessibilityHidden(true)
        Text(creating ? "Your first month" : "BudgetPuffin").font(.editorial(40))
        if session.screen == .locked {
          Text(session.failure ?? "Opening your budget…")
          Button("Try again") { session.load() }.buttonStyle(.borderedProminent)
          if session.canRecover {
            Button("Recover previous save") { recover = true }
              .confirmationDialog(
                "Restore the previous save? The unreadable file will be kept.",
                isPresented: $recover
              ) {
                Button("Recover previous save") {
                  HouseholdSharing.pauseUpdates()
                  session.load(recover: true)
                }
              }
          }
        } else if creating {
          setup
        } else {
          Text("See what you can spend today and how far checking will stretch.").font(.title3)
          Button {
            creating = true
          } label: {
            Text("Start my budget").frame(maxWidth: .infinity)
          }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
          Button {
            session.demo()
          } label: {
            Text("Explore a sample household").frame(maxWidth: .infinity)
          }.buttonStyle(.bordered)
          BackupImportButton(session: session)
          StatementReaderButton()
          Label(
            "Your budget is saved on this device. Connecting a bank and sharing are optional.",
            systemImage: "lock"
          )
          .foregroundStyle(Color.subtle).font(.callout)
        }
      }.textFieldStyle(.roundedBorder).controlSize(.large)
        .frame(maxWidth: 440).padding(24).frame(maxWidth: .infinity)
    }.defaultScrollAnchor(.center, for: .alignment)
      .scrollDismissesKeyboard(.interactively).background(Color.paper.ignoresSafeArea())
  }

  @ViewBuilder var setup: some View {
    Picker("Household", selection: $size) {
      Text("Solo").tag(1)
      Text("Couple").tag(2)
      Text("Family").tag(3)
    }.pickerStyle(.segmented).labelsHidden()
    TextField("Your name · optional", text: $name)
    if size >= 2 { TextField("Member 2", text: $other) }
    if size >= 3 { TextField("Member 3", text: $third) }
    if size >= 2 {
      Text(
        "Use distinct names. Add more people in Household. Marriott AMEX Business starts with a 50/50 split between the first two members."
      ).font(.callout)
    }
    TextField("Monthly spending budget ($)", text: $cap)
    TextField("Opening checking ($) · optional", text: $checking)
    Text(
      "The budget renews on the first of each month. Edit dates anytime. Add bills in Cash flow and connect SimpleFIN in Activity."
    ).foregroundStyle(Color.subtle).font(.callout)
    HStack {
      Button("Back") { creating = false }.keyboardShortcut(.cancelAction)
      Spacer()
      Button("Create budget") {
        var book = BudgetBook.personal()
        book.plan.cap = parse(cap) ?? 0
        book.plan.checking = parse(checking) ?? 0
        book.plan.setHousehold(names.enumerated().map { Member(id: $0.offset, name: $0.element) })
        book.finances.reconcile(book.plan.members.map(\.id))
        session.start(book)
      }.disabled(!valid).buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
    }
  }
}
