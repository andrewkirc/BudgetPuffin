// SPDX-License-Identifier: MPL-2.0
import Foundation

// The access URL lives in Keychain under id. The encrypted checkpoint only
// contains the information needed to resume discovery and respect rate limits.
@MainActor final class PendingBankSetup {
  struct Checkpoint: Codable {
    var id: UUID
    var budget: UUID?  // nil for Welcome, otherwise the manual budget's feed ID
    var attempts: [Date]
    var decisions: [String: BankUse]
    var initialChecking: Set<String>?
  }

  private let store: BudgetStore
  private(set) var checkpoint: Checkpoint?
  // Kept only in memory, so going back to Welcome doesn't download everything again.
  private(set) var accounts: [BankAccount] = []
  private(set) var activity: BankActivity?
  // If a Keychain write fails after claiming, don't spend another token on retry.
  var unsavedAccess: String?
  var exists: Bool { checkpoint != nil || store.hasBankSetup }

  init(store: BudgetStore) {
    self.store = store
  }

  func resume(for budget: UUID?) throws -> Checkpoint? {
    if checkpoint == nil, let data = try store.readBankSetup() {
      checkpoint = try PropertyListDecoder().decode(Checkpoint.self, from: data)
    }
    guard checkpoint?.budget == budget else { return nil }
    return checkpoint
  }

  func keep(_ next: Checkpoint, accounts: [BankAccount], activity: BankActivity? = nil) throws {
    checkpoint = next
    self.accounts = accounts
    self.activity = activity
    try store.writeBankSetup(PropertyListEncoder().encode(next))
  }

  // Only a confirmed discard removes the new credential. Successful setup
  // transfers ownership of that same id to the saved book.
  func discard(for budget: UUID?, vault: any BankCredentials) async throws {
    guard let pending = try resume(for: budget) else { return }
    try await vault.remove(pending.id)
    try clear()
  }

  func clear() throws {
    try store.writeBankSetup(nil)
    checkpoint = nil
    accounts = []
    activity = nil
    unsavedAccess = nil
  }
}
