// SPDX-License-Identifier: MPL-2.0
import Darwin
import Foundation
import Security

// One test connection per macOS login, shared by worktrees. Never use the app's
// service or feed IDs. Keep only the credential and rolling request times.
private struct DiscoveryVault {
  struct Record: Codable {
    let access: String
    var attempts: [Date] = []
  }

  let slot: String
  private var query: [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "local.budgetpuffin.discovery.SimpleFIN",
      kSecAttrAccount as String: slot,
    ]
  }

  func exists() throws -> Bool {
    let status = SecItemCopyMatching(query as CFDictionary, nil)
    if status == errSecItemNotFound { return false }
    guard status == errSecSuccess else { throw BankFailure.keychain }
    return true
  }

  func load() throws -> Record {
    var item = query
    item[kSecReturnData as String] = true
    var result: CFTypeRef?
    let status = SecItemCopyMatching(item as CFDictionary, &result)
    if status == errSecItemNotFound { throw BankFailure.missing }
    guard status == errSecSuccess, let data = result as? Data else { throw BankFailure.keychain }
    return try JSONDecoder().decode(Record.self, from: data)
  }

  func create(_ record: Record) throws {
    var item = query
    item[kSecAttrLabel as String] = "BudgetPuffin · SimpleFIN discovery test"
    item[kSecValueData as String] = try JSONEncoder().encode(record)
    guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw BankFailure.keychain }
  }

  func update(_ record: Record) throws {
    let fields = [kSecValueData as String: try JSONEncoder().encode(record)]
    guard SecItemUpdate(query as CFDictionary, fields as CFDictionary) == errSecSuccess
    else { throw BankFailure.keychain }
  }

  func forget() throws {
    let status = SecItemDelete(query as CFDictionary)
    guard status == errSecSuccess || status == errSecItemNotFound else { throw BankFailure.keychain }
  }
}

@MainActor enum SimpleFINDiscovery {
  enum Output: String { case check, counts, names }

  static func run(_ args: [String]) async {
    guard args.count == 1, let mode = args.first,
      Output(rawValue: mode) != nil || ["status", "connect", "forget", "self-test"].contains(mode)
    else {
      print("Usage: sh app/Tests/feed.sh --live status|connect|check|counts|names|forget|self-test")
      exit(2)
    }
    guard ProcessInfo.processInfo.environment["CI"] == nil else {
      print("Personal SimpleFIN checks are disabled in CI.")
      exit(2)
    }
    do {
      try await perform(mode)
    } catch BankFailure.missing {
      print("No usable test connection. Check --live status before setting up access.")
      exit(1)
    } catch let failure as BankFailure {
      print(failure.localizedDescription)
      exit(1)
    } catch {
      // Never print network errors, request URLs or raw provider responses.
      print("Could not complete the SimpleFIN test.")
      exit(1)
    }
  }

  private static func perform(_ mode: String) async throws {
    // Serialize claims and quota updates across threads and worktrees.
    let path = FileManager.default.temporaryDirectory.appendingPathComponent(
      "local.budgetpuffin.discovery.lock").path
    let fd = open(path, O_CREAT | O_RDWR | O_NOFOLLOW, 0o600)
    guard fd >= 0 else { throw BankFailure.setup("Could not open the local test lock.") }
    defer { close(fd) }
    guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
      throw BankFailure.setup("Another SimpleFIN test is running. Try again after it finishes.")
    }
    let vault = DiscoveryVault(slot: "discovery-v1")
    switch mode {
    case "status":
      print(try vault.exists() ? "Test connection saved." : "No test connection saved.")
    case "connect":
      guard try await connect(vault, using: SimpleFIN(), token: readToken) else {
        print("Connection already saved. Use --live check. No token read.")
        return
      }
      print("Test connection saved in Keychain. Use --live check to reuse it.")
    case "forget":
      try vault.forget()
      print("Local test connection removed. Revoke that test authorization separately in Bridge.")
    case "self-test":
      try await selfTest()
    default:
      guard let output = Output(rawValue: mode) else { throw BankFailure.response }
      let model = try await discover(vault, using: SimpleFIN())
      print(try report(model, output: output))
    }
  }

  private static func connect(
    _ vault: DiscoveryVault, using client: SimpleFIN, token: () throws -> String
  ) async throws -> Bool {
    guard try !vault.exists() else { return false }
    let access = try await client.claim(token())
    do {
      try vault.create(.init(access: access))
      guard try vault.load().access == access else { throw BankFailure.keychain }
      return true
    } catch {
      throw BankFailure.setup(
        "Token claimed. Could not verify Keychain storage. Check --live status and revoke unused access in Bridge.")
    }
  }

  private static func readToken() throws -> String {
    if isatty(STDIN_FILENO) == 0 {
      let data = FileHandle.standardInput.readData(ofLength: 8193)
      return String(decoding: data, as: UTF8.self)
    }
    var buffer = [CChar](repeating: 0, count: 8194)
    guard readpassphrase("SimpleFIN setup token (hidden): ", &buffer, buffer.count, RPP_REQUIRE_TTY) != nil
    else { throw BankFailure.token }
    return String(cString: buffer)
  }

  private static func discover(_ vault: DiscoveryVault, using client: SimpleFIN) async throws
    -> BankSetupModel
  {
    var record = try vault.load()
    var plan = Plan.personal()
    plan.feed.linked = true
    plan.feed.attempts = record.attempts
    let batch = try await client.accounts(record.access, window: nil, now: .now) { _ in
      try BankConnection.reserveRequest(for: &plan.feed, now: .now)
      record.attempts = plan.feed.attempts
      try vault.update(record)
    }
    plan.feed.accounts = batch.accounts
    let model = BankSetupModel()
    model.start(plan)
    return model
  }

  private static func classification(_ row: BankAccount, in model: BankSetupModel) -> String {
    guard row.selectable else { return "Unavailable" }
    let choice = model.choices[row.id]
    guard let use = choice ?? model.hint(for: row) else { return "Unclassified" }
    let role = switch use {
    case .checking: "checking"
    case .savings: "savings"
    case .investment: "investment"
    case .loan: "loan"
    case .card, .newCard: "credit card"
    case .skip: "skip"
    }
    return choice == nil ? "Hint: \(role)" : "Suggested: \(role)"
  }

  static func report(_ model: BankSetupModel, output: Output = .check) throws -> String {
    let rows = model.draft.feed.accounts
    let unknown = model.unresolved.filter { model.hint(for: $0) == nil }
    let hints = model.unresolved.count - unknown.count
    let unavailable = rows.filter { !$0.selectable }.count
    var lines = [
      "\(rows.count) accounts, \(model.suggested.count) suggested, \(hints) hints, "
        + "\(unknown.count) unclassified, \(unavailable) unavailable"
    ]
    if output == .counts { return lines[0] }
    let encoder = JSONEncoder()
    encoder.outputFormatting = .withoutEscapingSlashes
    for row in output == .names ? unknown : rows {
      var fields = [row.bank, row.accountName]
      if output == .check { fields.append(classification(row, in: model)) }
      lines.append(String(decoding: try encoder.encode(fields), as: UTF8.self))
    }
    return lines.joined(separator: "\n")
  }

  // Opt-in local Keychain round trip. No network, no developer credentials.
  private static func selfTest() async throws {
    let vault = DiscoveryVault(slot: UUID().uuidString)
    do {
      guard try await connect(vault, using: FeedChecks.client, token: { FeedChecks.token }),
        try await !connect(vault, using: FeedChecks.client, token: { throw BankFailure.token })
      else { throw BankFailure.response }
      let client = SimpleFIN { request in
        guard request.httpMethod == "GET", request.url?.query == "version=2&pending=1&balances-only=1"
        else { throw BankFailure.response }
        return (Data(FeedChecks.json.utf8), 200)
      }
      for count in 1...2 {
        let model = try await discover(vault, using: client)
        guard try vault.exists(), try vault.load().attempts.count == count,
          model.suggested.count == 2 else { throw BankFailure.response }
      }
    } catch {
      try vault.forget()
      throw error
    }
    try vault.forget()
    guard try !vault.exists() else { throw BankFailure.keychain }
    print("Synthetic Keychain reuse, quota and cleanup passed.")
  }
}
