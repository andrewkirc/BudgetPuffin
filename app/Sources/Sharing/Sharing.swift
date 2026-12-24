// SPDX-License-Identifier: MPL-2.0
import Foundation

// A revision belongs to one member and one invited CloudKit participant. Never
// advance approval to a new recipient if sharing changes while a save is in flight.
struct StatementApproval: Codable, Equatable {
  let member: UUID
  let recipient: String
  let version: String

  func matchesRecipient(of other: Self?) -> Bool {
    guard let other else { return false }
    return member == other.member && recipient == other.recipient
  }
}

// This is the entire payload for both file export and CloudKit. Only amounts assigned
// to this member cross the boundary. Never encode Charge, Member or Plan here.
struct MemberStatement: Codable, Equatable {
  struct Row: Codable, Equatable {
    let name: String
    let share: Int
    let purchased: String
    let due: String
    let pending: Bool
    // Only present on a bill this member paid. Their share of it isn't here, and the
    // amount is negative because it lowers what they owe. Older versions still add it up.
    var paidByMember: Bool? = nil
  }
  struct Payment: Codable, Equatable {
    let date: String
    let amount: Int
  }

  let member: String
  let rows: [Row]
  let payments: [Payment]
  let balance: Int
  var paid: Int { payments.reduce(0) { $0 + $1.amount } }

  static func make(from plan: Plan, for person: Member) -> MemberStatement? {
    guard !plan.isDemo, person.id != Member.owner, plan.members.contains(person),
      plan.members.filter({ $0.sharingID == person.sharingID }).count == 1,
      plan.members.filter({ $0.id == person.id }).count == 1
    else { return nil }
    let rows = plan.charges.compactMap { charge -> Row? in
      guard let share = charge.allocations[person.id], share != 0 else { return nil }
      return Row(
        name: charge.name, share: share, purchased: dayString(charge.purchaseDate),
        due: dayString(charge.dueDate), pending: charge.pending)
    }
    let paid = plan.expenses.compactMap { bill -> Row? in
      guard bill.payer == person.id, bill.mine != 0 else { return nil }
      return Row(
        name: bill.name, share: -bill.mine, purchased: dayString(bill.date),
        due: dayString(bill.due ?? bill.date), pending: false, paidByMember: true)
    }
    // Entries kept only in an event stay out of the file, so leave out the part of a
    // payment that covered them. `outside` tells the sender what that adds up to.
    let payments = plan.settlements.filter { $0.member == person.id && $0.planned != 0 }.map {
      Payment(date: dayString($0.date), amount: $0.planned)
    }
    return MemberStatement(
      member: person.name, rows: rows + paid, payments: payments, balance: plan.balance(for: person.id))
  }

  // What the file doesn't say: the balance from entries kept only inside events.
  static func outside(_ book: TabBook, for person: Member) -> Int {
    book.person(person.sharingID).map {
      book.balance($0) - book.plan.balance(for: person.id)
    } ?? 0
  }

  // Keep calendar days stable for a reader in another time zone.
  private static func dayString(_ date: Date) -> String {
    let parts = cal.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
  }

  private static func validDay(_ text: String) -> Bool {
    guard text.utf8.count == 10 else { return false }
    let parts = text.split(separator: "-").compactMap { Int($0) }
    guard parts.count == 3, (1...9999).contains(parts[0]),
      let value = cal.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    else { return false }
    return dayString(value) == text
  }

  private static func label(_ value: String) -> Bool {
    (1...1024).contains(value.utf8.count)
      && !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && value.unicodeScalars.allSatisfy {
        !$0.properties.isBidiControl && $0.properties.generalCategory != .control
      }
  }

  fileprivate var valid: Bool {
    // Bound every operand before adding any amounts from an untrusted file.
    guard Self.label(member), rows.count + payments.count <= 10_000,
      payments.allSatisfy({
        $0.amount != 0 && (-1_000_000_000_000...1_000_000_000_000).contains($0.amount)
          && Self.validDay($0.date)
      }
      ),
      rows.allSatisfy({
        $0.share != 0 && (-1_000_000_000_000...1_000_000_000_000).contains($0.share)
          && Self.label($0.name) && Self.validDay($0.purchased) && Self.validDay($0.due)
      })
    else { return false }
    return rows.reduce(-paid) { $0 + $1.share } == balance
  }
}

struct StatementArchive: Codable {
  enum Problem: LocalizedError {
    case invalid, tooLarge
    var errorDescription: String? {
      switch self {
      case .invalid: "Check the statement format, names, dates and totals."
      case .tooLarge: "A statement must fit in 750 KB."
      }
    }
  }
  private static let format = "budgetpuffin.member.usd-cents.v1"
  private static let limit = 750_000
  private let format: String
  let created: Date
  let statement: MemberStatement

  init(_ statement: MemberStatement, created: Date = Date()) {
    format = Self.format
    self.created = created
    self.statement = statement
  }

  func encoded() throws -> Data {
    guard statement.valid else { throw Problem.invalid }
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    let data = try encoder.encode(self)
    guard data.count <= Self.limit else { throw Problem.tooLarge }
    return data
  }

  static func decode(_ data: Data) throws -> StatementArchive {
    guard data.count <= limit else { throw Problem.tooLarge }
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    guard let file = try? decoder.decode(Self.self, from: data),
      file.format == format, file.statement.valid
    else { throw Problem.invalid }
    return file
  }

  static func read(_ url: URL) throws -> StatementArchive {
    let access = url.startAccessingSecurityScopedResource()
    defer { if access { url.stopAccessingSecurityScopedResource() } }
    let properties = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
    guard properties.isRegularFile == true else { throw Problem.invalid }
    if let size = properties.fileSize, size > limit { throw Problem.tooLarge }
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    return try decode(handle.read(upToCount: limit + 1) ?? Data())
  }
}
