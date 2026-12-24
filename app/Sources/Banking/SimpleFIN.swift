// SPDX-License-Identifier: MPL-2.0
import Foundation

enum BankFailure: LocalizedError, Equatable {
  case token, claim, claimInterrupted, revoked, subscription, limit, network, response, missing, keychain
  case statement(String)
  case setup(String)

  var errorDescription: String? {
    switch self {
    case .token: "Paste a setup token from SimpleFIN Bridge. This app only accepts Bridge tokens."
    case .claim:
      "Couldn’t connect with this setup token. Each token works once. Create a new one in SimpleFIN Bridge and paste it here."
    case .claimInterrupted:
      "The connection was interrupted. Check your network. If the token was already used, revoke the unused connection in Bridge and create a new token."
    case .revoked:
      "SimpleFIN access expired or was revoked. Disconnect, then paste a new setup token."
    case .subscription: "Check the status of your SimpleFIN Bridge subscription."
    case .limit: "SimpleFIN request limit reached. Try again later."
    case .network: "Couldn’t reach SimpleFIN. Check your connection and try again."
    case .response:
      "SimpleFIN returned unexpected data. Previous balances and transactions are safe."
    case .missing:
      "This device is missing the SimpleFIN connection. Disconnect and use a new setup token."
    case .keychain: "Couldn’t use Keychain. Unlock the device and check Keychain access."
    case .statement(let reason), .setup(let reason): reason
    }
  }
}

// Accept signed decimal USD strings only. Extra zeroes after the cent are harmless.
// Keep input bounded and avoid floating-point rounding or a locale-dependent parser.
func bankCents(_ text: String) -> Int? {
  let parts = text.split(separator: ".", omittingEmptySubsequences: false)
  guard (1...2).contains(parts.count), text.utf8.count <= 32 else { return nil }
  let negative = text.hasPrefix("-")
  let dollars = parts[0].dropFirst(negative || text.hasPrefix("+") ? 1 : 0)
  let fraction = parts.count == 2 ? parts[1] : "0"
  guard !fraction.isEmpty, fraction.dropFirst(2).allSatisfy({ $0 == "0" }),
    dollars.allSatisfy({ $0.isASCII && $0.isNumber }),
    fraction.allSatisfy({ $0.isASCII && $0.isNumber }),
    let whole = Int(dollars), whole <= 999_999_999,
    let cents = Int((fraction + "0").prefix(2))
  else { return nil }
  return (whole * 100 + cents) * (negative ? -1 : 1)
}

private final class NoBankRedirect: NSObject, URLSessionTaskDelegate {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
  ) { completionHandler(nil) }
}

struct SimpleFIN {
  static let create = URL(string: "https://bridge.simplefin.org/simplefin/create")!
  static let manage = URL(string: "https://bridge.simplefin.org/")!
  typealias Transport = @Sendable (URLRequest) async throws -> (Data, Int)
  let transport: Transport
  static let discoveryRetries = 2
  var retryDelay: @Sendable (Int) async throws -> Void = { retry in
    try await Task.sleep(for: .seconds(retry == 1 ? 1 : 3))
  }

  init(transport: @escaping Transport = { try await send($0) }) {
    self.transport = transport
  }

  private static func send(_ request: URLRequest) async throws -> (Data, Int) {
    let config = URLSessionConfiguration.ephemeral
    config.urlCache = nil
    config.urlCredentialStorage = nil
    config.httpCookieStorage = nil
    config.httpShouldSetCookies = false
    config.timeoutIntervalForRequest = 30
    config.timeoutIntervalForResource = 90
    let session = URLSession(configuration: config, delegate: NoBankRedirect(), delegateQueue: nil)
    defer { session.invalidateAndCancel() }
    let (data, response) = try await session.data(for: request)
    guard let http = response as? HTTPURLResponse, data.count <= 32 * 1024 * 1024
    else { throw BankFailure.response }
    return (data, http.statusCode)
  }

  private static func bridge(_ string: String) -> URLComponents? {
    guard string.utf8.count <= 4096,
      let url = URLComponents(string: string, encodingInvalidCharacters: false),
      url.scheme == "https", let host = url.percentEncodedHost,
      ["bridge.simplefin.org", "beta-bridge.simplefin.org"].contains(host),
      url.port == nil, url.query == nil, url.fragment == nil
    else { return nil }
    return url
  }

  static func claimRequest(_ token: String) throws -> URLRequest {
    let path = "/simplefin/claim/"
    guard token.utf8.count <= 8192,
      let data = Data(base64Encoded: token.filter { !$0.isWhitespace }),
      let link = String(data: data, encoding: .utf8), let parts = bridge(link),
      parts.user == nil, parts.password == nil, parts.percentEncodedPath.hasPrefix(path),
      let url = parts.url
    else { throw BankFailure.token }
    let code = parts.percentEncodedPath.dropFirst(path.count)
    guard !code.isEmpty, code != ".", code != "..",
      code.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "-._~=".contains($0)) })
    else { throw BankFailure.token }
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.httpBody = Data()
    request.setValue("0", forHTTPHeaderField: "Content-Length")
    request.setValue("BudgetPuffin/1.0", forHTTPHeaderField: "User-Agent")
    return request
  }

  // Only the Keychain holds the credential-bearing URL. Strip user info before
  // building a request so caches, errors and diagnostics never need the URL.
  static func accountRequest(_ access: String, window: DateInterval?) throws -> URLRequest {
    guard var parts = bridge(access),
      ["/simplefin", "/simplefin/"].contains(parts.percentEncodedPath),
      let user = parts.user, !user.isEmpty, !user.contains(":"),
      let password = parts.password, !password.isEmpty
    else { throw BankFailure.missing }
    parts.user = nil
    parts.password = nil
    parts.path = "/simplefin/accounts"
    var query = [
      URLQueryItem(name: "version", value: "2"), URLQueryItem(name: "pending", value: "1"),
    ]
    if let window {
      guard window.duration > 0 && window.duration < 90 * 86400 else { throw BankFailure.response }
      query.append(
        URLQueryItem(name: "start-date", value: String(Int(window.start.timeIntervalSince1970))))
      query.append(
        URLQueryItem(name: "end-date", value: String(Int(window.end.timeIntervalSince1970))))
    } else {
      query.append(URLQueryItem(name: "balances-only", value: "1"))
    }
    parts.queryItems = query
    guard let url = parts.url else { throw BankFailure.missing }
    var request = URLRequest(url: url)
    let auth = Data("\(user):\(password)".utf8).base64EncodedString()
    request.setValue("Basic " + auth, forHTTPHeaderField: "Authorization")
    request.setValue("BudgetPuffin/1.0", forHTTPHeaderField: "User-Agent")
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    return request
  }

  func claim(_ token: String) async throws -> String {
    let request = try Self.claimRequest(token)
    let data: Data
    let status: Int
    do { (data, status) = try await transport(request) }
    catch { throw BankFailure.claimInterrupted }
    if status >= 500 { throw BankFailure.claimInterrupted }
    do {
      guard status == 200, data.count <= 4096, let value = String(data: data, encoding: .utf8)
      else { throw BankFailure.claim }
      let access = value.trimmingCharacters(in: .whitespacesAndNewlines)
      _ = try Self.accountRequest(access, window: nil)
      return access
    } catch { throw BankFailure.claim }
  }

  // Only replay balances-only GETs. Claims are single use, and history sync
  // already splits its work across several calls within the daily quota.
  private func fetchAccounts(
    _ access: String, window: DateInterval?, beforeAttempt: @MainActor (Int) throws -> Void
  ) async throws -> (Data, Int) {
    var request = try Self.accountRequest(access, window: window)
    let retries = window == nil ? Self.discoveryRetries : 0
    for attempt in 0...retries {
      try Task.checkCancellation()
      if attempt > 0 {
        try await retryDelay(attempt)
        request.timeoutInterval = 85
      }
      try Task.checkCancellation()
      try await beforeAttempt(attempt)
      do {
        let response = try await transport(request)
        guard attempt < retries, [408, 500, 502, 503, 504].contains(response.1) else {
          return response
        }
      } catch let error as URLError where attempt < retries && [
        .timedOut, .networkConnectionLost, .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed,
      ].contains(error.code) {
        continue
      } catch is CancellationError {
        throw CancellationError()
      } catch {
        throw BankFailure.network
      }
    }
    throw BankFailure.network
  }

  func accounts(
    _ access: String, window: DateInterval?, now: Date,
    beforeAttempt: @MainActor (Int) throws -> Void = { _ in }
  ) async throws -> BankBatch {
    let result = try await fetchAccounts(access, window: window, beforeAttempt: beforeAttempt)
    switch result.1 {
    case 200: break
    case 401, 403: throw BankFailure.revoked
    case 402: throw BankFailure.subscription
    case 429: throw BankFailure.limit
    default: throw BankFailure.network
    }
    guard let payload = try? JSONDecoder().decode(AccountSet.self, from: result.0)
    else { throw BankFailure.response }
    return try payload.batch(now: now, discovery: window == nil)
  }
}

private struct AccountSet: Decodable {
  struct Notice: Decodable {
    let code: String
    let msg: String
    let conn_id: String?
    let account_id: String?
    var message: String {
      let detail = Self.clean(msg)
      return code == "con.auth" ? "Renew bank access in SimpleFIN. " + detail : detail
    }
    static func clean(_ text: String) -> String {
      // Only plain, short human-readable messages reach the UI or persisted plan.
      guard !text.contains("://"), !text.contains("@"), !text.contains("<"),
        !text.split(whereSeparator: \.isWhitespace).contains(where: { $0.count > 48 })
      else { return "Check the connection in SimpleFIN." }
      return String(
        text.components(separatedBy: .controlCharacters).joined(separator: " ").prefix(200))
    }
  }
  struct Connection: Decodable {
    let conn_id: String
    let name: String
  }
  // SimpleFIN v2 does not standardize account types. Accept only specific
  // labels in optional extra data, ignoring unexpected shapes and other keys.
  struct Extra: Decodable {
    enum Key: String, CodingKey { case type, subtype, accountType, accountSubtype }
    var kind: BankAccount.Kind?

    init(from decoder: Decoder) {
      guard let fields = try? decoder.container(keyedBy: Key.self) else { return }
      for key in fields.allKeys {
        guard let value = try? fields.decode(String.self, forKey: key), value.utf8.count <= 48
        else { continue }
        let match: BankAccount.Kind
        let label = value.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
          .replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ")
        switch label {
        case "checking", "chequing": match = .checking
        case "savings", "money market": match = .savings
        case "credit card", "creditcard": match = .creditCard
        case "investment", "brokerage", "ira", "401k": match = .investment
        case "loan", "mortgage", "auto loan", "student loan", "personal loan": match = .loan
        case "debit", "debit card", "prepaid", "prepaid card", "cd", "hsa", "certificate of deposit":
          match = .unsupported
        default: continue
        }
        kind = kind == nil || kind == match ? match : .unsupported
      }
    }
  }
  struct Account: Decodable {
    let conn_id: String
    let id, name, currency: String
    let balance, available: String?
    let updated: Int?
    let transactions: [Transaction]?
    let extra: Extra?
    let holdings: Holdings?
    enum CodingKeys: String, CodingKey {
      case conn_id, id, name, currency, balance, transactions, extra, holdings
      case available = "available-balance"
      case updated = "balance-date"
    }
  }
  struct Transaction: Decodable {
    let id, amount, description: String
    let posted, transacted_at: Int?
    let pending: Bool?
    let payee, memo: Label?
  }
  // Nice to have. An unexpected shape never costs the person their transactions.
  struct Label: Decodable {
    var text: String?
    init(from decoder: Decoder) {
      guard let value = try? decoder.singleValueContainer().decode(String.self) else { return }
      let clean = value.components(separatedBy: .controlCharacters).joined(separator: " ")
        .trimmingCharacters(in: .whitespacesAndNewlines)
      text = clean.isEmpty ? nil : String(clean.prefix(200))
    }
  }
  struct Holdings: Decodable {
    struct Row: Decodable {
      let symbol, description, shares, market_value: Label?
      let created: Moment?
    }
    var rows: [BankHolding]?
    init(from decoder: Decoder) {
      guard let list = try? decoder.singleValueContainer().decode([Row].self) else { return }
      rows = list.prefix(500).compactMap { row in
        guard let value = row.market_value?.text.flatMap(Self.cents), value != 0 else { return nil }
        let symbol = row.symbol?.text ?? ""
        let name = row.description?.text ?? symbol
        guard !name.isEmpty else { return nil }
        return BankHolding(
          symbol: symbol, name: name,
          shares: row.shares?.text.flatMap(Double.init).flatMap { $0.isFinite ? $0 : nil },
          value: value, listed: row.created?.date)
      }
    }
    // Shares times a price can have more than two decimals, unlike a balance.
    static func cents(_ text: String) -> Int? {
      if let exact = bankCents(text) { return exact }
      guard text.utf8.count <= 32, let value = Double(text), abs(value) < 1e9 else { return nil }
      return Int((value * 100).rounded())
    }
  }
  struct Moment: Decodable {
    var date: Date?
    init(from decoder: Decoder) {
      guard let time = try? decoder.singleValueContainer().decode(Int.self),
        (1...7_258_118_400).contains(time)
      else { return }
      date = Date(timeIntervalSince1970: Double(time))
    }
  }

  let accounts: [Account]
  let connections: [Connection]?
  let errlist: [Notice]?
  let errors: [String]?

  // SimpleFIN IDs are unique within the parent only. Length-prefixing avoids
  // collisions even if either component contains a separator.
  static func key(_ parent: String, _ child: String) -> String {
    "\(parent.utf8.count):\(parent)\(child)"
  }

  func batch(now: Date, discovery: Bool) throws -> BankBatch {
    let notices = errlist ?? []
    if notices.contains(where: { $0.code == "gen.auth" }) { throw BankFailure.revoked }
    let messages = notices.map(\.message) + (errors ?? []).map(Notice.clean)
    let general =
      notices.contains { $0.account_id == nil && $0.conn_id == nil }
      || (notices.isEmpty && errors?.isEmpty == false)
    var batch = BankBatch(
      accounts: [], transactions: [],
      issue: messages.isEmpty ? nil : messages.joined(separator: "\n"))
    var seen = Set<String>()
    for account in accounts {
      let key = Self.key(account.conn_id, account.id)
      guard !account.id.isEmpty, !account.conn_id.isEmpty, seen.insert(key).inserted
      else { throw BankFailure.response }
      let bank = connections?.first { $0.conn_id == account.conn_id }?.name
      let display = [bank, account.name].compactMap { $0 }.joined(separator: " · ")
      let balance = account.balance.flatMap(bankCents)
      let updated = Date(timeIntervalSince1970: Double(account.updated ?? 0))
      var info = BankAccount(
        id: key, name: display, currency: account.currency, balance: balance ?? 0,
        available: account.available.flatMap(bankCents), updated: updated,
        reportedKind: account.extra?.kind, institution: bank)
      // A balances-only reply sends an empty list for every account.
      info.holdings = discovery ? nil : account.holdings?.rows
      info.issue =
        notices.first {
          ($0.conn_id == nil || $0.conn_id == account.conn_id)
            && ($0.account_id == nil || $0.account_id == account.id)
        }?.message
      if general { info.issue = batch.issue }
      if account.currency == "USD" && info.issue == nil {
        if balance == nil || updated.timeIntervalSince1970 <= 0 || updated > now.plus(1) {
          info.issue = "Missing or invalid account balance."
        } else if !discovery {
          do {
            batch.transactions += try transactions(account.transactions, key: key, now: now)
          } catch { info.issue = "Incomplete transactions. Try refreshing later." }
        }
      }
      batch.accounts.append(info)
    }
    return batch
  }

  private func transactions(_ rows: [Transaction]?, key: String, now: Date) throws
    -> [BankTransaction]
  {
    guard let rows else { throw BankFailure.response }
    var seen = Set<String>()
    let tomorrow = cal.startOfDay(for: now).plus(1)
    return try rows.compactMap { tx in
      guard !tx.id.isEmpty, seen.insert(tx.id).inserted, let amount = bankCents(tx.amount)
      else { throw BankFailure.response }
      let pending = tx.pending == true
      let when = [tx.transacted_at, tx.posted].compactMap { $0 }.first { $0 > 0 }
      guard pending || when != nil else { throw BankFailure.response }
      let date = when.map { Date(timeIntervalSince1970: Double($0)) } ?? now
      // Some institutions return future-dated rows even with end-date set.
      // The next overlapping refresh can pick them up on their effective day.
      guard date <= now.plus(7) else { throw BankFailure.response }
      guard date < tomorrow else { return nil }
      return BankTransaction(
        id: Self.key(key, tx.id), account: key, date: cal.startOfDay(for: date),
        name: tx.description.isEmpty ? tx.payee?.text ?? "Card transaction" : tx.description,
        amount: amount, pending: pending, payee: tx.payee?.text, memo: tx.memo?.text)
    }
  }
}
