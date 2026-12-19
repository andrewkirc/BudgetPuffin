// SPDX-License-Identifier: MPL-2.0
#if EDITORIAL_CLOUD
  import CloudKit
  import Foundation

  // An invitation has its own zone. A zone can contain only a single statement and
  // its private CKShare. Never put the app's private store in one of these zones.
  struct CloudStatement: Identifiable {
    static let containerID = "iCloud.local.budgetpuffin.editorial"
    private static let prefix = "Statement-"
    private static let type = "MemberStatement"
    private static var container: CKContainer { CKContainer(identifier: containerID) }

    let id: CKRecordZone.ID
    let memberID: UUID
    let share: CKShare
    let archive: StatementArchive?
    private let record: CKRecord?

    enum Problem: LocalizedError {
      case changed, invalid, account
      var errorDescription: String? {
        switch self {
        case .changed: "Access or the statement changed. Refresh iCloud before sharing again."
        case .invalid: "This invitation is unavailable or isn't a private BudgetPuffin statement."
        case .account: "Use a different Apple Account for the invited member."
        }
      }
    }

    var recipient: CKShare.Participant? {
      guard share.publicPermission == .none, share.participants.count == 2,
        let person = share.participants.first(where: { $0.role == .privateUser }),
        person.permission == .readOnly,
        person.acceptanceStatus == .pending || person.acceptanceStatus == .accepted
      else { return nil }
      return person
    }

    var authorization: StatementApproval? {
      guard let recipient, let version = record?.recordChangeTag,
        share.currentUserParticipant?.role == .owner, archive != nil
      else { return nil }
      return StatementApproval(
        member: memberID, recipient: recipient.participantID, version: version)
    }

    private static func member(in zone: CKRecordZone.ID) -> UUID? {
      guard zone.zoneName.hasPrefix(prefix) else { return nil }
      return UUID(uuidString: String(zone.zoneName.dropFirst(prefix.count)))
    }

    private static func recordID(_ zone: CKRecordZone.ID) -> CKRecord.ID {
      CKRecord.ID(recordName: "Current", zoneID: zone)
    }

    static func list(owned: Bool) async throws -> [Self] {
      let db = owned ? container.privateCloudDatabase : container.sharedCloudDatabase
      let zones = try await db.allRecordZones()
      var entries = [Self]()
      for zone in zones where member(in: zone.zoneID) != nil {
        do {
          entries.append(try await load(zone.zoneID, from: db))
        } catch let error as CKError
          where [.unknownItem, .zoneNotFound, .userDeletedZone].contains(error.code)
        {
          // An invitation can disappear after listing. A failed initial save
          // can also leave an empty private zone without a share.
          continue
        }
      }
      return entries.sorted {
        ($0.archive?.created ?? .distantPast) > ($1.archive?.created ?? .distantPast)
      }
    }

    private static func load(_ zone: CKRecordZone.ID, from db: CKDatabase) async throws -> Self {
      let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zone)
      let key = recordID(zone)
      let results = try await db.records(for: [shareID, key])
      guard let memberID = member(in: zone), let share = try results[shareID]?.get() as? CKShare
      else { throw Problem.invalid }
      let record = try? results[key]?.get()
      var archive: StatementArchive?
      if record?.recordType == type, let payload = record?["statement"] as? Data {
        archive = try? StatementArchive.decode(payload)
      }
      return Self(id: zone, memberID: memberID, share: share, archive: archive, record: record)
    }

    static func invite(_ email: String, member: UUID, statement: MemberStatement) async throws
      -> Self
    {
      let bytes = try StatementArchive(statement).encoded()
      let participant = try await container.shareParticipant(forEmailAddress: email)
      let owner = try await container.userRecordID()
      guard participant.userIdentity.userRecordID != owner else { throw Problem.account }
      let db = container.privateCloudDatabase
      let zone = CKRecordZone(zoneName: prefix + member.uuidString)
      _ = try await db.save(zone)
      let record = CKRecord(recordType: type, recordID: recordID(zone.zoneID))
      record["statement"] = bytes
      let share = CKShare(recordZoneID: zone.zoneID)
      share[CKShare.SystemFieldKey.title] = "BudgetPuffin household statement"
      share.publicPermission = .none
      participant.permission = .readOnly
      share.addParticipant(participant)
      // This must be a new record AND a new share. Never overwrite an earlier
      // recipient's statement when another device has already shared this member.
      try Task.checkCancellation()
      let entry = try await save(record, share: share)
      guard entry.recipient != nil, entry.archive?.statement == statement else {
        throw Problem.changed
      }
      return entry
    }

    private static func save(_ record: CKRecord, share: CKShare) async throws -> Self {
      let saved = try await container.privateCloudDatabase.modifyRecords(
        saving: [record, share], deleting: [], savePolicy: .ifServerRecordUnchanged,
        atomically: true)
      guard let newRecord = try saved.saveResults[record.recordID]?.get(),
        let newShare = try saved.saveResults[share.recordID]?.get() as? CKShare,
        let id = member(in: record.recordID.zoneID), let bytes = newRecord["statement"] as? Data
      else { throw Problem.changed }
      return try Self(
        id: record.recordID.zoneID, memberID: id, share: newShare,
        archive: StatementArchive.decode(bytes), record: newRecord)
    }

    static func publish(
      _ statement: MemberStatement, member: UUID, using approval: StatementApproval,
      automatically: Bool = false
    )
      async throws -> Self
    {
      let zone = CKRecordZone(zoneName: prefix + member.uuidString).zoneID
      let db = container.privateCloudDatabase
      let current = try await load(zone, from: db)
      guard current.authorization == approval, let record = current.record,
        !automatically || current.recipient?.acceptanceStatus == .accepted,
        current.archive?.statement.member == statement.member
      else { throw Problem.changed }
      if current.archive?.statement == statement { return current }
      record["statement"] = try StatementArchive(statement).encoded()
      try Task.checkCancellation()
      let updated = try await save(record, share: current.share)
      guard approval.matchesRecipient(of: updated.authorization),
        updated.archive?.statement == statement
      else { throw Problem.changed }
      return updated
    }

    static func lookup(_ address: String) async throws -> CKShare.Metadata {
      guard let url = URL(string: address.trimmingCharacters(in: .whitespacesAndNewlines)),
        url.scheme == "https", let host = url.host?.lowercased(),
        host == "icloud.com" || host.hasSuffix(".icloud.com")
      else { throw Problem.invalid }
      let metadata = try await container.shareMetadata(for: url)
      guard metadata.containerIdentifier == containerID else { throw Problem.invalid }
      return metadata
    }

    static func accept(_ metadata: CKShare.Metadata) async throws -> Self {
      let key = metadata.share.recordID
      guard metadata.containerIdentifier == containerID, member(in: key.zoneID) != nil,
        key.recordName == CKRecordNameZoneWideShare, metadata.share.publicPermission == .none,
        metadata.participantRole == .privateUser, metadata.participantPermission == .readOnly,
        metadata.participantStatus == .pending || metadata.participantStatus == .accepted
      else { throw Problem.invalid }
      var zone = key.zoneID
      if metadata.participantStatus == .pending {
        zone = try await container.accept(metadata).recordID.zoneID
      }
      return try await load(zone, from: container.sharedCloudDatabase)
    }

    func revoke() async throws {
      guard share.currentUserParticipant?.role == .owner else { throw Problem.invalid }
      let db = Self.container.privateCloudDatabase
      let latest = try await db.record(for: share.recordID)
      guard let tag = share.recordChangeTag, tag == latest.recordChangeTag
      else { throw Problem.changed }
      try Task.checkCancellation()
      _ = try await db.deleteRecordZone(withID: id)
    }

    func leave() async throws {
      _ = try await Self.container.sharedCloudDatabase.deleteRecord(withID: share.recordID)
    }
  }
#endif
