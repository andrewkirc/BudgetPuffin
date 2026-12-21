// SPDX-License-Identifier: MPL-2.0
import Foundation

extension FeedChecks {
  @MainActor static func verifyRolePreferences() async throws {
    let batch = try await client.accounts(access, window: range, now: now)
    // Both connections report account "1". Preferences follow the scoped ID.
    let first = batch.accounts[0].id
    let second = batch.accounts[1].id
    precondition(first != second)
    var feed = BankFeed()
    feed.linked = true
    feed.accounts = batch.accounts
    feed.setLoans(["loan"])
    let legacy = try JSONEncoder().encode(feed)
    feed = try JSONDecoder().decode(BankFeed.self, from: legacy)
    precondition(feed.preferences.isEmpty && feed.loans == ["loan"])

    let roles: [String: BankPreference] = [
      first: .savings, second: .skip, "temporarily-missing": .investment,
    ]
    feed.setPreferences(roles)
    let saved = try JSONEncoder().encode(feed)
    feed = try JSONDecoder().decode(BankFeed.self, from: saved)
    precondition(feed.preferences == roles && feed.mapping.isEmpty && feed.loans == ["loan"])
    precondition(!feed.setMapping(["missing": .checking]))
    precondition(feed.preferences == roles)
    precondition(feed.setMapping([second: .checking]))
    precondition(feed.preferences == [first: .savings, "temporarily-missing": .investment])
    feed.setPreferences([first: .skip, second: .investment, "loan": .savings])
    precondition(feed.preferences == [first: .skip])
    feed.setLoans([first])
    precondition(feed.preferences.isEmpty && feed.loans == [first])
    precondition(feed.setMapping([:]))
    feed.setLoans([])
    precondition(feed.preferences.isEmpty)

    feed.setPreferences(roles)
    feed.setLoans(["loan"])
    feed.disconnect()
    precondition(feed.preferences.isEmpty && feed.loans.isEmpty && feed.accounts.isEmpty)
    let detached = try JSONEncoder().encode(feed)
    let restored = try JSONDecoder().decode(BankFeed.self, from: detached)
    precondition(restored.preferences.isEmpty && restored.loans.isEmpty)
  }
}
