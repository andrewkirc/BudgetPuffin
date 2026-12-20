// SPDX-License-Identifier: MPL-2.0
import CryptoKit
import Foundation

// Wallet CSV exports have no transaction IDs. Keep the ordinal of identical
// rows so two genuine same-day purchases survive a replay of the statement.
struct AppleStatement: Identifiable {
  let id = UUID()
  let rows: [BankTransaction]
  static let limit = 8 * 1024 * 1024
  private static let invalid = BankFailure.statement(
    "Choose an Apple Card CSV export with dates, description, merchant, type and Amount (USD).")

  static func read(_ file: URL) async throws -> AppleStatement {
    let granted = file.startAccessingSecurityScopedResource()
    defer { if granted { file.stopAccessingSecurityScopedResource() } }
    let handle = try FileHandle(forReadingFrom: file)
    defer { try? handle.close() }
    return try AppleStatement(data: handle.read(upToCount: limit + 1) ?? Data())
  }

  init(data: Data) throws {
    guard data.count <= Self.limit else {
      throw BankFailure.statement("Choose a CSV smaller than 8 MB.")
    }
    guard let text = String(data: data, encoding: .utf8) else { throw Self.invalid }
    let table = try Self.parse(text)
    guard let first = table.first, table.count > 1 else { throw Self.invalid }
    let header = first.map { $0.lowercased() }
    guard Set(header).count == header.count,
      let dateIndex = header.firstIndex(of: "transaction date"),
      let description = header.firstIndex(of: "description"),
      let merchant = header.firstIndex(of: "merchant"),
      let kind = header.firstIndex(of: "type"),
      let amount = header.firstIndex(of: "amount (usd)")
    else { throw Self.invalid }
    var counts = [String: Int]()
    var output = [BankTransaction]()
    for (i, line) in table.enumerated().dropFirst() {
      let problem = BankFailure.statement(
        "Check row \(i+1) for a valid date, type and amount. No rows imported.")
      guard line.count == header.count, let date = Self.date(line[dateIndex]),
        let cents = bankCents(line[amount]), cents != 0
      else { throw problem }
      let type = line[kind].lowercased()
      switch type {
      case "purchase", "debit", "interest", "fee", "installment":
        guard cents > 0 else { throw problem }
      case "credit", "refund", "return", "payment":
        guard cents < 0 else { throw problem }
      default: throw problem
      }
      let name = line[merchant].isEmpty ? line[description] : line[merchant]
      guard !name.isEmpty, name.count <= 500 else { throw problem }
      let parts = cal.dateComponents([.year, .month, .day], from: date)
      let payer = header.firstIndex(of: "purchased by").map { line[$0] } ?? ""
      let identity = [
        String(parts.year!), String(parts.month!), String(parts.day!), type,
        String(cents), line[description], payer,
      ]
      let digest = SHA256.hash(data: try JSONEncoder().encode(identity))
      let key = Data(digest).base64EncodedString()
      counts[key, default: 0] += 1
      output.append(
        BankTransaction(
          id: "csv-\(key)-\(counts[key]!)", account: BankTransaction.statement, date: date,
          name: name, amount: -cents, pending: false, payment: type == "payment"))
    }
    rows = output
  }

  private static func date(_ text: String) -> Date? {
    let parts = text.split(separator: "/", omittingEmptySubsequences: false)
    guard parts.count == 3, (1...2).contains(parts[0].count), (1...2).contains(parts[1].count),
      parts[2].count == 4, parts.allSatisfy({ $0.allSatisfy { $0.isASCII && $0.isNumber } }),
      let month = Int(parts[0]), let day = Int(parts[1]), let year = Int(parts[2]),
      (2000...2199).contains(year)
    else { return nil }
    let values = DateComponents(year: year, month: month, day: day)
    guard values.isValidDate(in: cal) else { return nil }
    return cal.date(from: values)
  }

  private static func parse(_ original: String) throws -> [[String]] {
    enum State { case start, plain, quoted, endQuote }
    var input = original
    if input.first == "\u{feff}" { input.removeFirst() }
    input.append("\n")
    var result = [[String]]()
    var line = [String]()
    var field = ""
    var state = State.start
    for c in input {
      if state == .quoted {
        if c == "\"" { state = .endQuote } else { field.append(c) }
      } else if c == "," || c.isNewline {
        guard line.count < 64, result.count < 50_000 else { throw invalid }
        line.append(field.trimmingCharacters(in: .whitespacesAndNewlines))
        field = ""
        state = .start
        if c.isNewline {
          if !line.allSatisfy(\.isEmpty) { result.append(line) }
          line = []
        }
      } else if c == "\"" {
        if state == .endQuote { field.append(c) } else if state != .start { throw invalid }
        state = .quoted
      } else {
        guard state != .endQuote else { throw invalid }
        field.append(c)
        state = .plain
      }
    }
    guard state == .start else { throw invalid }
    return result
  }

  func newRows(in plan: Plan, for card: Card?) -> [BankTransaction] {
    let prefix = card.map { $0.id.uuidString + "-" } ?? ""
    return rows.compactMap { row in
      guard row.date <= plan.today else { return nil }
      let id = prefix + row.id
      guard card == nil || plan.feed.records[id] == nil else { return nil }
      return BankTransaction(
        id: id, account: row.account, date: row.date, name: row.name, amount: row.amount,
        pending: row.pending, payment: row.payment)
    }
  }

  func apply(to plan: inout Plan, card: Card) -> String {
    guard !plan.isDemo else { return "Open your personal budget before importing a statement." }
    let pending = newRows(in: plan, for: card)
    guard !pending.isEmpty else { return "No new Apple Card transactions through today." }
    guard plan.cards.contains(card) else { return "Choose a card before importing." }
    plan.receiveTransactions(pending, for: .card(card))
    plan.feed.statementCard = card
    plan.feed.statementDate = .now
    let review = pending.filter { plan.feed.records[$0.id]?.status == .review }.count
    return "Imported \(pending.count) Apple Card entries."
      + (review > 0 ? " Review \(review) in Activity." : "")
  }
}
