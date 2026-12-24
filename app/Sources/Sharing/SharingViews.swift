// SPDX-License-Identifier: MPL-2.0
import SwiftUI
import UniformTypeIdentifiers

private struct StatementDocument: FileDocument {
  static let readableContentTypes: [UTType] = [.json]
  let data: Data

  init(_ statement: MemberStatement) throws {
    data = try StatementArchive(statement).encoded()
  }

  init(configuration: ReadConfiguration) throws {
    guard let bytes = configuration.file.regularFileContents else {
      throw StatementArchive.Problem.invalid
    }
    data = try StatementArchive.decode(bytes).encoded()
  }

  func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
    FileWrapper(regularFileWithContents: data)
  }
}

struct StatementCenter: View {
  let plan: Plan?
  var ledgers = [Ledger]()
  @Environment(\.dismiss) private var dismiss
  @State private var selected: Int?
  @State private var document: StatementDocument?
  @State private var exportFile = false
  @State private var importFile = false
  @State private var opened: StatementArchive?
  @State private var notice: String?

  private var targets: [Member] { plan?.members.filter { $0.id != Member.owner } ?? [] }
  private var member: Member? { targets.first { $0.id == selected } ?? targets.first }

  var body: some View {
    let statement = member.flatMap { person in
      plan.flatMap { MemberStatement.make(from: $0, for: person) }
    }
    VStack(spacing: 0) {
      HStack {
        Text("Statements").font(.editorial(30)).accessibilityAddTraits(.isHeader)
        Spacer()
        Button("Done") { dismiss() }.roomToTap().keyboardShortcut(.cancelAction)
      }.padding(20)
      ScrollViewReader { reader in
        ScrollView {
          VStack(alignment: .leading, spacing: 16) {
            if let notice { Text(notice).font(.callout).foregroundStyle(Color.inkAccent) }
            if let opened {
              VStack(alignment: .leading, spacing: 12) {
                Text("File copy · \(opened.created.formatted())").font(.headline)
                StatementPreview(statement: opened.statement)
                Button("Close file") { self.opened = nil }
              }.folio()
            }
            if let member, let statement {
              VStack(alignment: .leading, spacing: 12) {
                if targets.count > 1 {
                  NamePicker(
                    "Statement for",
                    selection: Binding(
                      get: { member.id }, set: { selected = $0 }
                    ), shows: member.name
                  ) {
                    ForEach(targets) { Text($0.name).tag($0.id) }
                  }
                }
                StatementPreview(statement: statement).id(member.sharingID)
                let outside = plan.map {
                  MemberStatement.outside(TabBook($0, ledgers), for: member)
                } ?? 0
                if outside != 0 {
                  Label(
                    "This file leaves out \(abs(outside).usd) that \(outside > 0 ? "\(member.name) owes you" : "you owe \(member.name)") from entries kept only in an event. Send a summary from their tab to include everything.",
                    systemImage: "info.circle"
                  ).font(.callout).fixedSize(horizontal: false, vertical: true)
                }
                Text(
                  "Review purchase names before sharing. Includes this person’s shares, bills they paid, dates and payments. Account details and receipt items stay private."
                )
                .font(.callout).foregroundStyle(Color.subtle)
                Button("Export statement", systemImage: "square.and.arrow.up") {
                  do {
                    document = try StatementDocument(statement)
                    exportFile = true
                  } catch { notice = error.localizedDescription }
                }
                Text("Anyone with the JSON file can read it. Copies can’t be revoked.")
                  .font(.footnote).foregroundStyle(Color.subtle)
              }.folio()
            }
            #if BUDGETPUFFIN_CLOUD
              CloudStatements(member: member, statement: statement)
            #endif
            VStack(alignment: .leading, spacing: 10) {
              Button("Open statement file", systemImage: "doc") { importFile = true }
              Text(
                "Open a BudgetPuffin JSON statement for review. This leaves your own budget unchanged."
              )
              .font(.callout).foregroundStyle(Color.subtle)
            }.folio()
          }.padding(.horizontal, 20).padding(.bottom, 20).id("statementTop")
        }
        .onChange(of: opened?.created) { _, _ in reader.scrollTo("statementTop", anchor: .top) }
        .onChange(of: notice) { _, _ in reader.scrollTo("statementTop", anchor: .top) }
      }
    }
    .background(Color.paper)
    .buttonStyle(.secondary).controlSize(.large)
    #if os(macOS)
      .frame(width: 540, height: 590)
    #endif
    .fileExporter(
      isPresented: $exportFile, document: document, contentType: .json,
      defaultFilename: "BudgetPuffin Statement"
    ) { result in
      switch result {
      case .success: notice = "Statement exported."
      case .failure: notice = "Couldn’t export the statement. Check the destination."
      }
      document = nil
    }
    .fileImporter(isPresented: $importFile, allowedContentTypes: [.json]) { result in
      opened = nil
      notice = nil
      do {
        opened = try StatementArchive.read(result.get())
      } catch let issue as StatementArchive.Problem {
        notice = issue.localizedDescription
      } catch {
        notice = "Couldn’t open the statement. Check the file and try again."
      }
    }
  }
}

struct StatementPreview: View {
  let statement: MemberStatement

  var body: some View {
    // Purchases and payments each give up half of this space, so their touch areas meet.
    VStack(alignment: .leading, spacing: 10) {
      Text(statement.member).font(.editorial(23)).accessibilityAddTraits(.isHeader)
      LabeledContent(
        statement.balance < 0 ? "Credit" : "Balance due", value: abs(statement.balance).usd
      )
      .font(.headline)
      DisclosureGroup {
        LazyVStack(alignment: .leading) {
          ForEach(statement.rows.indices, id: \.self) { index in
            let row = statement.rows[index]
            VStack(alignment: .leading, spacing: 4) {
              Divider()
              LabeledContent(row.name, value: row.share.usd)
              Text(
                (row.paidByMember == true
                  ? "\(row.purchased) · \(statement.member) paid · Due \(row.due)"
                  : "\(row.purchased) · \(row.pending ? "Pending" : "Posted") · Due \(row.due)").tied)
                .font(.footnote).foregroundStyle(Color.subtle)
            }
          }
        }
      } label: {
        Text("Purchases (\(statement.rows.count))").oneLine().tappable(.leading)
      }.closeTargetGap(5).disabled(statement.rows.isEmpty)
      if !statement.payments.isEmpty {
        DisclosureGroup {
          LazyVStack(alignment: .leading) {
            ForEach(statement.payments.indices, id: \.self) { index in
              let payment = statement.payments[index]
              LabeledContent(
                payment.date + (payment.amount < 0 ? " · Paid back" : ""), value: payment.amount.usd
              )
            }
          }
        } label: {
          Text("Payments · \(statement.paid.usd)").oneLine().tappable(.leading)
        }.closeTargetGap(5)
      }
      if statement.rows.contains(where: \.pending) {
        Text("Balance includes pending amounts.").font(.callout).foregroundStyle(Color.subtle)
      }
    }.monospacedDigit()
  }
}

#if BUDGETPUFFIN_CLOUD
  import CloudKit

  private struct CloudStatements: View {
    let member: Member?
    let statement: MemberStatement?
    @ObservedObject private var sharing = HouseholdSharing.shared
    @Environment(\.scenePhase) private var phase
    @State private var outgoing: [CloudStatement]?
    @State private var incoming: [CloudStatement]?
    @State private var operation: Task<Void, Never>?
    @State private var email = ""
    @State private var address = ""
    @State private var invitation: CKShare.Metadata?
    @State private var feedback: String?
    @State private var confirmInvite = false
    @State private var remove: CloudStatement?

    private var chosen: CloudStatement? {
      outgoing?.first { $0.memberID == member?.sharingID }
    }

    var body: some View {
      VStack(alignment: .leading, spacing: 12) {
        Text("Private iCloud sharing").font(.editorial(23)).accessibilityAddTraits(.isHeader)
        if let invitation = invitation ?? sharing.pending {
          Text("Accept a read-only statement from \(identity(invitation.ownerIdentity))?")
          ButtonRow {
            Button("Accept invitation") {
              run {
                let entry = try await CloudStatement.accept(invitation)
                try Task.checkCancellation()
                if invitation == sharing.pending { sharing.pending = nil }
                self.invitation = nil
                incoming = [entry] + (incoming ?? []).filter { $0.id != entry.id }
              }
            }.buttonStyle(.primary)
            Button("Dismiss") {
              if invitation == sharing.pending { sharing.pending = nil }
              self.invitation = nil
            }
          }
        } else {
          DisclosureGroup {
            TextField("Paste iCloud link", text: $address)
              .textFieldStyle(.paper).autocorrectionDisabled()
              #if os(iOS)
                .textInputAutocapitalization(.never).keyboardType(.URL)
              #endif
            Button("Review invitation") {
              run {
                let metadata = try await CloudStatement.lookup(address)
                try Task.checkCancellation()
                invitation = metadata
                address = ""
              }
            }.disabled(address.isEmpty)
          } label: {
            Text("Have an invitation link?").oneLine().tappable(.leading)
          }.closeTargetGap()
        }
        Text(
          "Use separate Apple Accounts. Only the invited account can read a statement. Refresh here to see changes."
        )
        .font(.callout).foregroundStyle(Color.subtle)
        HStack {
          Button(
            incoming == nil ? "Check iCloud" : "Refresh iCloud", systemImage: "arrow.clockwise"
          ) {
            refresh()
          }
          if operation != nil { ProgressView().controlSize(.small) }
        }
        if let feedback { Text(feedback).font(.callout) }
        if let warning = sharing.warning {
          Text(warning).font(.callout).foregroundStyle(Color.coral)
        }
        if let member, sharing.automatic[member.sharingID] != nil, chosen?.authorization == nil {
          Button("Pause updates") { sharing.pause(member.sharingID) }
            .accessibilityLabel("Pause updates for \(member.name)")
        }
        if outgoing != nil, let member, let statement {
          Divider()
          if let chosen {
            manage(chosen, for: statement)
          } else {
            invitation(member, statement)
          }
        }
        if let outgoing, !outgoing.isEmpty { Text("Your invitations").font(.headline) }
        ForEach(outgoing ?? []) { entry in
          VStack(alignment: .leading, spacing: 8) {
            Text(entry.archive?.statement.member ?? "Unavailable statement").font(.headline)
            if let participant = entry.recipient {
              Text(
                "\(identity(participant.userIdentity)) · \(participant.acceptanceStatus == .accepted ? "Accepted" : "Pending")"
              )
              if let url = entry.share.url {
                ShareLink(item: url) {
                  Label("Send invitation link", systemImage: "square.and.arrow.up")
                }
              }
            } else {
              Text("No active read-only recipient. Stop sharing before inviting again.")
            }
            Button("Stop sharing", role: .destructive) { remove = entry }
            Divider()
          }.font(.callout)
        }
        if let incoming {
          Text("Shared with you").font(.headline)
          if incoming.isEmpty { Text("No statements received.").foregroundStyle(Color.subtle) }
          ForEach(incoming) { entry in
            Text("From \(identity(entry.share.owner.userIdentity))").font(.callout)
            if let archive = entry.archive, entry.recipient != nil {
              Text("Updated \(archive.created.formatted())").font(.footnote).foregroundStyle(
                Color.subtle)
              StatementPreview(statement: archive.statement)
            } else {
              Text("This statement is unavailable.")
            }
            Button("Leave statement", role: .destructive) { remove = entry }
            Divider()
          }
        }
      }.folio()
        .disabled(operation != nil)
        .onChange(of: member?.sharingID) { _, _ in
          email = ""
          confirmInvite = false
        }
        .onChange(of: phase) { _, phase in
          if phase == .background { clear() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .CKAccountChanged)) { _ in clear() }
        .onDisappear { clear() }
        .confirmationDialog(
          "End access to this statement?",
          isPresented: Binding(
            get: { remove != nil }, set: { if !$0 { remove = nil } }
          ), titleVisibility: .visible, presenting: remove
        ) { entry in
          let owner = entry.share.currentUserParticipant?.role == .owner
          Button(owner ? "Stop sharing" : "Leave statement", role: .destructive) {
            run {
              if owner {
                sharing.pause(entry.memberID)
                try await entry.revoke()
                outgoing?.removeAll { $0.id == entry.id }
              } else {
                try await entry.leave()
                incoming?.removeAll { $0.id == entry.id }
              }
            }
          }
          Button("Cancel", role: .cancel) {}
        } message: { entry in
          Text(
            "\(entry.archive?.statement.member ?? "Statement") · This ends iCloud access. Existing file copies stay readable."
          )
        }
    }

    private func invitation(_ member: Member, _ statement: MemberStatement) -> some View {
      let address = email.trimmingCharacters(in: .whitespacesAndNewlines)
      return VStack(alignment: .leading, spacing: 10) {
        Text("\(member.name) · Private").font(.headline)
        TextField("Recipient’s Apple Account email", text: $email)
          .textFieldStyle(.paper).autocorrectionDisabled()
          #if os(iOS)
            .textInputAutocapitalization(.never).keyboardType(.emailAddress)
          #endif
        Button("Create invitation") { confirmInvite = true }
          .disabled(!address.contains("@") || address.contains(where: \.isWhitespace))
          .confirmationDialog(
            "Share \(member.name)’s statement with \(address)?", isPresented: $confirmInvite,
            titleVisibility: .visible
          ) {
            Button("Create private invitation") {
              run {
                let entry = try await CloudStatement.invite(
                  address, member: member.sharingID, statement: statement)
                try Task.checkCancellation()
                outgoing?.insert(entry, at: 0)
                email = ""
                feedback = "Send the invitation link below to the recipient."
              }
            }
          } message: {
            Text(
              "This uploads the previewed statement to iCloud. Check the address carefully. You choose how to send the link."
            )
          }
      }
    }

    @ViewBuilder private func manage(_ entry: CloudStatement, for statement: MemberStatement)
      -> some View
    {
      if entry.archive?.statement.member != statement.member {
        Text("This name changed. Stop sharing the previous statement before inviting this member.")
      } else if let approval = entry.authorization, let recipient = entry.recipient {
        let automatic = approval.matchesRecipient(of: sharing.automatic[entry.memberID])
        Text("\(statement.member) · Shared with \(identity(recipient.userIdentity))").font(
          .headline)
        if entry.archive?.statement != statement {
          Button("Publish current statement") {
            run {
              let result = try await CloudStatement.publish(
                statement, member: entry.memberID, using: approval)
              try Task.checkCancellation()
              if automatic { sharing.enable(result) }
              outgoing?.removeAll { $0.id == entry.id }
              outgoing?.insert(result, at: 0)
              sharing.warning = nil
              feedback = "Statement updated."
            }
          }
        } else {
          Text("The published statement matches this preview.").font(.callout)
        }
        if recipient.acceptanceStatus == .accepted {
          Toggle(
            "Publish changes automatically",
            isOn: Binding(
              get: { automatic },
              set: { if $0 { sharing.enable(entry) } else { sharing.pause(entry.memberID) } }
            )
          ).disabled(!automatic && entry.archive?.statement != statement)
          Text(
            "While this app is open, this device can publish future purchases and payments for this member. Turn off updates to keep a fixed copy."
          )
          .font(.footnote).foregroundStyle(Color.subtle)
        } else {
          Text("Refresh after the invitation is accepted to enable automatic updates.")
            .font(.footnote).foregroundStyle(Color.subtle)
        }
      }
    }

    private func identity(_ identity: CKUserIdentity) -> String {
      if let email = identity.lookupInfo?.emailAddress { return email }
      if let name = identity.nameComponents?.formatted(), !name.isEmpty { return name }
      return "iCloud user"
    }

    private func refresh() {
      outgoing = nil
      incoming = nil
      run {
        do {
          let sent = try await CloudStatement.list(owned: true)
          try Task.checkCancellation()
          outgoing = sent
        } catch {
          try Task.checkCancellation()
          feedback = "Couldn’t check your invitations. Check iCloud and refresh."
        }
        let received = try await CloudStatement.list(owned: false)
        try Task.checkCancellation()
        incoming = received
      }
    }

    private func clear() {
      operation?.cancel()
      operation = nil
      incoming = nil
      outgoing = nil
      email = ""
      address = ""
      invitation = nil
      remove = nil
      confirmInvite = false
      feedback = nil
    }

    private func run(_ action: @escaping @MainActor () async throws -> Void) {
      guard operation == nil else { return }
      feedback = nil
      operation = Task {
        do { try await action() } catch {
          guard !Task.isCancelled else { return }
          if error is CloudStatement.Problem || error is StatementArchive.Problem {
            feedback = error.localizedDescription
          } else {
            feedback =
              "Couldn’t finish. Check your Apple Account and connection, then refresh iCloud."
          }
        }
        if !Task.isCancelled { operation = nil }
      }
    }
  }
#endif
