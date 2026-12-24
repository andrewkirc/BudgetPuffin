// SPDX-License-Identifier: MPL-2.0
import SwiftUI
import UniformTypeIdentifiers

private struct BackupDocument: FileDocument {
  static let readableContentTypes: [UTType] = [.data]
  let bytes: Data

  init(_ bytes: Data) { self.bytes = bytes }
  init(configuration: ReadConfiguration) throws {
    guard let data = configuration.file.regularFileContents else {
      throw BudgetBackup.Problem.invalid
    }
    bytes = data
  }

  func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
    FileWrapper(regularFileWithContents: bytes)
  }
}

struct BackupExportView: View {
  let book: BudgetBook
  @Environment(\.dismiss) private var dismiss
  @Environment(\.scenePhase) private var phase
  @State private var backup: BudgetBackup?
  @State private var exporting = false
  @State private var confirmed = false
  @State private var copied = false
  @State private var problem: String?

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        HStack {
          Text("Encrypted backup").font(.editorial(28)).accessibilityAddTraits(.isHeader)
          Spacer()
          Button { dismiss() } label: { Text("Cancel").oneLine().tappable() }.keyboardShortcut(.cancelAction)
        }
        Text(
          "This copy includes balances, transactions, receipt items, people’s names, tabs and events. Bank access and sharing stay on this device."
        )
        if let backup {
          Divider()
          Label("Save this recovery code", systemImage: "key").font(.headline)
          Text(
            "It appears only here. Keep it separate from the file, for example in a password manager. Anyone with both can read the entire budget. A lost code can’t be recovered."
          )
          Text(verbatim: backup.code).font(.body.monospaced()).privacySensitive()
            .fixedSize(horizontal: false, vertical: true)
            .redacted(reason: phase == .active ? [] : .privacy)
          Button(copied ? "Copied" : "Copy recovery code", systemImage: "doc.on.doc") {
            #if os(iOS)
              UIPasteboard.general.setItems(
                [[UTType.utf8PlainText.identifier: backup.code]],
                options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(120)])
              copied = true
            #else
              let board = NSPasteboard.general
              board.clearContents()
              board.setData(Data(), forType: .init("org.nspasteboard.ConcealedType"))
              copied = board.setString(backup.code, forType: .string)
            #endif
          }.buttonStyle(.secondary)
          Text("Copying puts the code on your clipboard.").font(.callout).foregroundStyle(
            Color.subtle)
          Toggle("I saved the code separately", isOn: $confirmed)
          Button("Save encrypted file", systemImage: "square.and.arrow.up") {
            problem = nil
            exporting = true
          }.buttonStyle(.primary).disabled(!confirmed)
        } else if problem == nil {
          ProgressView("Encrypting budget…")
        }
        if let problem { Text(problem).foregroundStyle(Color.coral) }
      }.padding(24).frame(maxWidth: 520)
    }
    #if os(macOS)
      .frame(width: 510, height: 480)
    #endif
    .task {
      guard backup == nil else { return }
      do {
        let copy = book
        backup = try await Task.detached { try BudgetBackup(book: copy) }.value
      } catch {
        problem =
          (error as? BudgetBackup.Problem)?.localizedDescription ?? "Couldn’t prepare this backup."
      }
    }
    .fileExporter(
      isPresented: $exporting, document: backup.map { BackupDocument($0.file) },
      contentType: .data, defaultFilename: "BudgetPuffin.puffin"
    ) { result in
      switch result {
      case .success: dismiss()
      case .failure:
        problem = "Couldn’t save the file. Check your storage or choose another location."
      }
    }
  }
}

struct BackupImportButton: View {
  @ObservedObject var session: BudgetSession
  @State private var showing = false

  var body: some View {
    if session.screen == .start && !session.hasPersonalBook {
      Button { showing = true } label: {
        Label("Import encrypted backup", systemImage: "square.and.arrow.down").tappable()
      }
        .sheet(isPresented: $showing) { BackupImportView(session: session).foldSheet() }
    }
  }
}

private struct BackupImportView: View {
  @ObservedObject var session: BudgetSession
  @Environment(\.dismiss) private var dismiss
  @State private var choosing = false
  @State private var file: Data?
  @State private var name = ""
  @State private var code = ""
  @State private var busy = false
  @State private var preview: BudgetBook?
  @State private var confirmDiscard = false
  @State private var problem: String?

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        HStack {
          Text("Import backup").font(.editorial(28)).accessibilityAddTraits(.isHeader)
          Spacer()
          Button { dismiss() } label: { Text("Cancel").oneLine().tappable() }.keyboardShortcut(.cancelAction).disabled(busy)
        }
        Text(
          "Only open your own BudgetPuffin files. This creates an independent budget on this device. Reconnect banks and set up sharing separately."
        )
        if let preview {
          Divider()
          LabeledContent("Cardholder", value: preview.plan.members.first?.name ?? "")
          LabeledContent("Minimum checking", value: preview.plan.minimumChecking.usd)
          LabeledContent("Purchases", value: String(preview.plan.charges.count))
          LabeledContent("Events", value: String(preview.ledgers.count))
          Button("Import this budget") {
            if session.pendingSetup.exists { confirmDiscard = true } else { install(preview) }
          }.buttonStyle(.primary).disabled(busy)
          .confirmationDialog(
            "Discard unfinished bank setup?", isPresented: $confirmDiscard, titleVisibility: .visible
          ) {
            Button("Discard and import", role: .destructive) {
              busy = true
              Task {
                defer { busy = false }
                do {
                  try await session.pendingSetup.discard(for: nil, vault: BankKeychain())
                  install(preview)
                } catch {
                  problem = "Couldn’t discard bank setup. Unlock this device and retry."
                }
              }
            }
            Button("Keep setup", role: .cancel) {}
          } message: {
            Text("Importing replaces the unfinished setup. You’ll need a new token. Revoke the unused connection in SimpleFIN Bridge.")
          }
        } else {
          Button("Choose encrypted file", systemImage: "folder") { choosing = true }
            .buttonStyle(.secondary).disabled(busy)
          if let file {
            Text(verbatim: name).font(.callout).lineLimit(2)
            SecureField("Recovery code", text: $code)
              .accessibilityLabel("Recovery code").textFieldStyle(.paper)
              .autocorrectionDisabled()
              #if os(iOS)
                .textInputAutocapitalization(.never)
              #endif
            Button("Preview budget") {
              problem = nil
              busy = true
              let key = code
              Task {
                defer { busy = false }
                do {
                  preview = try await Task.detached { try BudgetBackup.open(file, code: key) }.value
                  code = ""
                } catch {
                  problem =
                    (error as? BudgetBackup.Problem)?.localizedDescription
                    ?? "Couldn’t open this backup."
                }
              }
            }.buttonStyle(.primary).disabled(code.isEmpty || busy)
          }
          if busy { ProgressView() }
        }
        if let problem { Text(problem).foregroundStyle(Color.coral) }
      }.valuesAtEdge().padding(24).frame(maxWidth: 520)
    }
    #if os(macOS)
      .frame(width: 480, height: 380)
    #endif
    .interactiveDismissDisabled(busy)
    .fileImporter(isPresented: $choosing, allowedContentTypes: [.data]) { result in
      problem = nil
      busy = true
      file = nil
      Task {
        defer { busy = false }
        do {
          let url = try result.get()
          file = try await Self.read(url)
          name = url.lastPathComponent
        } catch {
          problem =
            (error as? BudgetBackup.Problem)?.localizedDescription
            ?? "Couldn’t read the selected file."
        }
      }
    }
  }

  private func install(_ preview: BudgetBook) {
    guard session.screen == .start, !session.hasPersonalBook else {
      problem = "A budget already exists on this device."
      return
    }
    var book = preview
    book.plan.advance(to: .now)
    HouseholdSharing.pauseUpdates()
    session.start(book)
  }

  nonisolated private static func read(_ url: URL) async throws -> Data {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    let data = try handle.read(upToCount: BudgetBackup.limit + 1) ?? Data()
    guard data.count <= BudgetBackup.limit else { throw BudgetBackup.Problem.tooLarge }
    return data
  }
}
