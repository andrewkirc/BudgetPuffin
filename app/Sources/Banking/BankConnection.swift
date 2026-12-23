// SPDX-License-Identifier: MPL-2.0
import Security
import SwiftUI

protocol BankCredentials: Sendable {
  func read(_ id: UUID) async throws -> String
  func save(_ access: String, for id: UUID) async throws
  func remove(_ id: UUID) async throws
}

// SecItem queries can block for a Keychain prompt. Keep them off the UI actor.
// The Mac's login Keychain supports the local build without a provisioning profile.
actor BankKeychain: BankCredentials {
  private static func query(_ id: UUID? = nil) -> [String: Any] {
    let service = (Bundle.main.bundleIdentifier ?? "BudgetPuffin") + ".SimpleFIN"
    var attributes: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
    ]
    if let id { attributes[kSecAttrAccount as String] = id.uuidString }
    #if os(macOS) && BUDGETPUFFIN_CLOUD
      attributes[kSecUseDataProtectionKeychain as String] = true
    #endif
    return attributes
  }

  func save(_ access: String, for id: UUID) throws {
    var item = Self.query(id)
    item[kSecValueData as String] = Data(access.utf8)
    #if os(iOS) || BUDGETPUFFIN_CLOUD
      item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    #endif
    item[kSecAttrLabel as String] = "BudgetPuffin · SimpleFIN"
    let result = SecItemAdd(item as CFDictionary, nil)
    if result == errSecDuplicateItem {
      let data = [kSecValueData as String: Data(access.utf8)]
      guard SecItemUpdate(Self.query(id) as CFDictionary, data as CFDictionary) == errSecSuccess
      else { throw BankFailure.keychain }
    } else if result != errSecSuccess {
      throw BankFailure.keychain
    }
  }

  func read(_ id: UUID) throws -> String {
    var item = Self.query(id)
    item[kSecReturnData as String] = true
    item[kSecMatchLimit as String] = kSecMatchLimitOne
    var result: CFTypeRef?
    let status = SecItemCopyMatching(item as CFDictionary, &result)
    if status == errSecItemNotFound { throw BankFailure.missing }
    guard status == errSecSuccess, let data = result as? Data,
      let access = String(data: data, encoding: .utf8)
    else { throw BankFailure.keychain }
    return access
  }

  func remove(_ id: UUID) throws {
    try Self.delete(Self.query(id))
  }

  // Include abandoned setup drafts, which may have a different feed ID.
  static func removeAll() throws {
    try delete(query())
  }

  private static func delete(_ attributes: [String: Any]) throws {
    let status = SecItemDelete(attributes as CFDictionary)
    guard status == errSecSuccess || status == errSecItemNotFound else {
      throw BankFailure.keychain
    }
  }
}

@MainActor final class BankConnection: ObservableObject {
  @Published private(set) var busy = false
  private let client: SimpleFIN
  private let vault: any BankCredentials

  init(client: SimpleFIN = SimpleFIN(), vault: any BankCredentials = BankKeychain()) {
    self.client = client
    self.vault = vault
  }

  // A cancelled draft must not reset the rolling limit for the same connection.
  // Accepted drafts and ordinary refreshes also persist their attempts in the feed.
  private static var requests: [UUID: [Date]] = [:]

  static func clearRequests() {
    requests.removeAll()
  }

  static func reserveRequest(for feed: inout BankFeed, now: Date) throws {
    let recent = requests[feed.id, default: []].filter { now.timeIntervalSince($0) < 86400 }
    var attempts = feed.attempts.filter { now.timeIntervalSince($0) < 86400 }
    if recent.count > attempts.count { attempts = recent }
    guard feed.linked, !feed.needsToken else { throw BankFailure.missing }
    guard attempts.count < BankFeed.requestLimit else { throw BankFailure.limit }
    attempts.append(now)
    requests[feed.id] = attempts
    feed.attempts = attempts
  }

  static func discardSetup(
    _ draft: BankFeed, keeping saved: BankFeed?, vault: any BankCredentials = BankKeychain()
  ) async throws {
    guard draft.linked, draft.id != saved?.id else { return }
    try await vault.remove(draft.id)
  }

  func disconnect(plan: Binding<Plan>, notice: Binding<String>) {
    guard !busy, !plan.wrappedValue.isDemo, plan.wrappedValue.feed.linked else { return }
    let id = plan.wrappedValue.feed.id
    busy = true
    Task {
      defer { busy = false }
      do {
        try await vault.remove(id)
        guard !plan.wrappedValue.isDemo, plan.wrappedValue.feed.id == id else { return }
        plan.wrappedValue.unlinkBank()
        notice.wrappedValue =
          "Disconnected. Your balances and activity stay. You can end access at SimpleFIN Bridge."
      } catch {
        guard !plan.wrappedValue.isDemo, plan.wrappedValue.feed.id == id else { return }
        plan.wrappedValue.feed.issue =
          "Couldn't remove the Keychain entry. Revoke access in SimpleFIN Bridge and retry."
      }
    }
  }

  func refresh(plan: Binding<Plan>, notice: Binding<String>, automatic: Bool = false) {
    guard !busy, !plan.wrappedValue.isDemo else { return }
    let feed = plan.wrappedValue.feed
    if !feed.canRefresh(automatically: automatic, now: .now) {
      if !automatic {
        notice.wrappedValue =
          !feed.linked || feed.needsToken
          ? "Open Activity to connect SimpleFIN." : BankFailure.limit.localizedDescription
      }
      return
    }
    busy = true
    Task {
      defer { busy = false }
      func current() -> Bool {
        !plan.wrappedValue.isDemo && plan.wrappedValue.feed.id == feed.id && !Task.isCancelled
      }
      do {
        guard current() else { return }
        let access = try await vault.read(feed.id)
        guard current(), plan.wrappedValue.feed.linked else { return }
        let now = Date()
        let mapping = plan.wrappedValue.feed.mapping
        let start = plan.wrappedValue.periodStart
        var window = plan.wrappedValue.feed.window(start: start, now: now)
        for _ in 0..<4 {
          let batch = try await client.accounts(access, window: window, now: now) { _ in
            guard current(), plan.wrappedValue.feed.linked, plan.wrappedValue.feed.mapping == mapping
            else { throw CancellationError() }
            try Self.reserveRequest(for: &plan.wrappedValue.feed, now: .now)
          }
          guard current(), plan.wrappedValue.feed.linked, plan.wrappedValue.feed.mapping == mapping
          else { return }
          plan.wrappedValue.receiveBank(batch, window: window, now: now)
          if mapping.isEmpty || plan.wrappedValue.feed.issue != nil { break }
          window = plan.wrappedValue.feed.window(start: start, now: now, history: true)
          if window == nil { break }
        }
        if plan.wrappedValue.feed.issue == nil && window != nil && !mapping.isEmpty {
          plan.wrappedValue.feed.issue = "Older activity remains. Refresh again to continue."
        }
        if !automatic {
          let count = plan.wrappedValue.feed.reviewCount
          notice.wrappedValue =
            plan.wrappedValue.feed.issue != nil
            ? "We couldn’t update everything. See Activity."
            : mapping.isEmpty
              ? "Choose the accounts to import in Activity."
              : count > 0 ? "Updated. Review \(plural(count, "entry", "entries")) in Activity." : "Your accounts are up to date."
        }
      } catch is CancellationError {
        return
      } catch {
        guard current() else { return }
        let error = error as? BankFailure ?? .network
        if error == .missing || error == .revoked { plan.wrappedValue.feed.needsToken = true }
        plan.wrappedValue.feed.issue = error.localizedDescription
        if !automatic { notice.wrappedValue = error.localizedDescription }
      }
    }
  }
}
