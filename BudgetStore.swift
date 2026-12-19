// SPDX-License-Identifier: MPL-2.0
import CryptoKit
import Foundation
import Security

struct BudgetBook: Codable {
  var version = 1
  var plan: Plan
  var finances: Finances
  var ledgers: [Ledger]

  static var demo: Self { Self(plan: .demo, finances: Finances(), ledgers: Ledger.samples()) }

  static func personal(on date: Date = .now) -> Self {
    var f = Finances()
    f.accounts = []
    f.debts = []
    f.profiles = [0: Profile()]
    f.ownership = 100
    f.coOwner = nil
    f.mortgagePrepaid = 0
    f.mortgageMonths = 0
    f.home = Home(
      value: 0, appreciation: 0, months: 360,
      loan: Debt(name: "Home", owner: 0, amount: 0, apr: 0, payment: 0))
    f.second = f.home
    f.second.loan.name = "Second home"
    f.cardPlans = f.cardPlans.mapValues {
      var d = $0
      d.payment = 0
      return d
    }
    f.modelCards = true
    return Self(plan: .personal(on: date), finances: f, ledgers: [])
  }
}

enum StoreError: Error {
  case cannotUnlock, invalidData, newerVersion, changedElsewhere
}

// One device-local key per installation. Never generate a replacement for a
// budget that already exists. Losing the key must not overwrite that budget.
enum LocalKey {
  static func load(create: Bool, account: String = "budget-v1") throws -> SymmetricKey {
    let service = (Bundle.main.bundleIdentifier ?? "local.budgetpuffin.editorial") + ".storage"
    var query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
    ]
    #if os(macOS) && EDITORIAL_CLOUD
      query[kSecUseDataProtectionKeychain as String] = true
    #endif
    var result: CFTypeRef?
    var lookup = query
    lookup[kSecReturnData as String] = true
    let status = SecItemCopyMatching(lookup as CFDictionary, &result)
    if status == errSecSuccess, let bytes = result as? Data, bytes.count == 32 {
      return SymmetricKey(data: bytes)
    }
    guard create && status == errSecItemNotFound else { throw StoreError.cannotUnlock }
    let key = SymmetricKey(size: .bits256)
    query[kSecValueData as String] = key.withUnsafeBytes { Data($0) }
    #if os(iOS) || EDITORIAL_CLOUD
      query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    #endif
    let added = SecItemAdd(query as CFDictionary, nil)
    if added == errSecDuplicateItem { return try load(create: false, account: account) }
    guard added == errSecSuccess else { throw StoreError.cannotUnlock }
    return key
  }
}

// Only personal books enter this store. The previous authenticated revision
// survives a corrupt write, and two processes cannot replace each other's work.
final class BudgetStore {
  private let folder: URL
  private let obtainKey: (Bool) throws -> SymmetricKey
  private var key: SymmetricKey?
  private var previous: Data?
  private var primary: URL { folder.appendingPathComponent("budget.sealed") }
  private var backup: URL { folder.appendingPathComponent("previous.sealed") }

  init(
    folder: URL = URL.applicationSupportDirectory.appendingPathComponent(
      "BudgetPuffin-Editorial", isDirectory: true),
    keyProvider: @escaping (Bool) throws -> SymmetricKey = { try LocalKey.load(create: $0) }
  ) {
    self.folder = folder
    self.obtainKey = keyProvider
  }

  var exists: Bool {
    FileManager.default.fileExists(atPath: primary.path) || hasBackup
  }

  var hasBackup: Bool { FileManager.default.fileExists(atPath: backup.path) }

  private func unlockedKey(creating: Bool) throws -> SymmetricKey {
    if let key { return key }
    let value = try obtainKey(creating)
    key = value
    return value
  }

  private func decode(_ data: Data) throws -> BudgetBook {
    let box = try AES.GCM.SealedBox(combined: data)
    let bytes = try AES.GCM.open(box, using: unlockedKey(creating: false))
    let book = try PropertyListDecoder().decode(BudgetBook.self, from: bytes)
    guard book.version == 1 else { throw StoreError.newerVersion }
    guard !book.plan.isDemo, book.plan.members.first?.id == Member.owner,
      book.plan.periodStart <= book.plan.end
    else { throw StoreError.invalidData }
    return book
  }

  func open() throws -> BudgetBook {
    let data = try Data(contentsOf: primary)
    let book = try decode(data)
    previous = data
    return book
  }

  private func locked<T>(_ action: () throws -> T) throws -> T {
    try FileManager.default.createDirectory(
      at: folder, withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700])
    let fd = Darwin.open(folder.appendingPathComponent("write.lock").path, O_CREAT | O_RDWR, 0o600)
    guard fd >= 0 else { throw CocoaError(.fileWriteNoPermission) }
    defer { Darwin.close(fd) }
    guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { throw StoreError.changedElsewhere }
    return try action()
  }

  private func write(_ data: Data, to url: URL) throws {
    #if os(iOS)
      try data.write(to: url, options: [.atomic, .completeFileProtection])
    #else
      try data.write(to: url, options: .atomic)
      try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    #endif
  }

  func save(_ book: BudgetBook) throws {
    guard !book.plan.isDemo else { throw StoreError.invalidData }
    var copy = book
    copy.plan.buffer = 0  // A what-if transfer never survives a relaunch.
    let data = try PropertyListEncoder().encode(copy)
    try locked {
      if let previous {
        guard try Data(contentsOf: primary) == previous else { throw StoreError.changedElsewhere }
      } else if exists {
        throw StoreError.changedElsewhere
      }
      let sealed = try AES.GCM.seal(data, using: unlockedKey(creating: !exists))
      guard let bytes = sealed.combined else { throw StoreError.invalidData }
      if let previous { try write(previous, to: backup) }
      try write(bytes, to: primary)
      previous = bytes
    }
  }

  func recover() throws -> BudgetBook {
    try locked {
      if FileManager.default.fileExists(atPath: primary.path) {
        let current = try Data(contentsOf: primary)
        if (try? decode(current)) != nil { throw StoreError.changedElsewhere }
        try write(current, to: folder.appendingPathComponent("unreadable-\(UUID()).sealed"))
      }
      let data = try Data(contentsOf: backup)
      let book = try decode(data)
      try write(data, to: primary)
      previous = data
      return book
    }
  }
}
