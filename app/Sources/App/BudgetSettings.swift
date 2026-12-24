// SPDX-License-Identifier: MPL-2.0
import SwiftUI

enum Appearance: String {
  case system, light, dark

  var scheme: ColorScheme? {
    switch self {
    case .system: nil
    case .light: .light
    case .dark: .dark
    }
  }
}

struct BudgetSettings: View {
  @ObservedObject var session: BudgetSession
  @ObservedObject var connection: BankConnection
  let select: (Editor) -> Void
  @AppStorage("appearance") private var appearance = Appearance.system
  @Environment(\.dismiss) private var dismiss
  #if os(macOS)
    @State private var showingChangelog = false
    @Environment(\.openWindow) private var openWindow
  #endif

  private var plan: Plan { session.book.plan }

  var body: some View {
    Group {
      #if os(macOS)
        form.frame(width: 460, height: 550)
      #else
        NavigationStack {
          form.navigationTitle("Settings")
            .toolbar {
              ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
              }
            }
        }
      #endif
    }
    .tint(Color.inkAccent)
    .preferredColorScheme(appearance.scheme)
  }

  private var form: some View {
    PaperForm {
      Section {
        Picker("Appearance", selection: $appearance) {
          Text("System").tag(Appearance.system)
          Text("Light").tag(Appearance.light)
          Text("Dark").tag(Appearance.dark)
        }.wholeChoice()
      }
      if session.screen == .book {
        Group {
          Section(plan.isDemo ? "Sample household" : "My budget") {
            action("Edit budget", "slider.horizontal.3", .budget)
            action("People you share with", "person.2", .household)
            if !plan.isDemo {
              action("Card payments", "creditcard", .cardPayments())
              action(
                plan.feed.linked ? "Manage accounts" : "Connect accounts",
                "building.columns", plan.feed.linked ? .bridge : .bankSetup
              ).disabled(connection.busy)
            }
          }
          if plan.isDemo {
            Section("Demo") {
              action("Try a scenario", "play.circle", .examples)
              action("Reset demo", "arrow.counterclockwise", .reset)
              Button(
                session.hasPersonalBook ? "Back to my budget" : "Start my budget",
                systemImage: "person.crop.circle"
              ) {
                returnToApp()
                session.leaveDemo()
              }.rowWords()
            }
          } else {
            Section {
              Button("Explore a sample", systemImage: "play.circle") {
                returnToApp()
                session.demo()
              }.rowWords().disabled(session.failure != nil || connection.busy)
            }
            Section {
              action("Export a backup", "square.and.arrow.up", .backup)
              Button("Erase and start over…", systemImage: "trash", role: .destructive) {
                open(.erase)
              }.rowWords().disabled(connection.busy)
            } header: {
              Text("Data on this device")
            } footer: {
              Text(
                connection.busy
                  ? "Wait for the bank update to finish before erasing."
                  : "Export a backup first if you want to restore this budget later.")
            }
          }
        }.disabled(session.editor != nil || session.erasing)
      }
      Section("About BudgetPuffin") {
        #if os(macOS)
          Button("Changelog", systemImage: "list.bullet.rectangle") {
            showingChangelog = true
          }.sheet(isPresented: $showingChangelog) { Changelog() }
        #else
          NavigationLink {
            Changelog()
          } label: {
            Label("Changelog", systemImage: "list.bullet.rectangle").rowWords()
          }
        #endif
        if let source = Bundle.main.object(forInfoDictionaryKey: "BudgetPuffinSource") as? String,
          let url = URL(string: source)
        {
          Link(destination: url) {
            LabeledContent {
              Text("MPL 2.0")
            } label: {
              // Mac links stay blue beside the other rows unless told otherwise.
              Label("Source code", systemImage: "chevron.left.forwardslash.chevron.right")
                .foregroundStyle(Color.inkAccent).rowWords()
            }
          }
        }
      }
    }
  }

  private func action(_ title: String, _ icon: String, _ editor: Editor) -> some View {
    Button(title, systemImage: icon) { open(editor) }.rowWords()
  }

  private func open(_ editor: Editor) {
    select(editor)
    returnToApp()
  }

  private func returnToApp() {
    #if os(macOS)
      openWindow(id: "budgetpuffin")
    #endif
    dismiss()
  }
}

struct EraseBudget: View {
  @ObservedObject var session: BudgetSession
  @Environment(\.dismiss) private var dismiss
  @State private var problem: String?

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
        Text("Erase this budget?").font(.editorial(28)).accessibilityAddTraits(.isHeader)
        Text(
          "This permanently deletes your budget, transactions, tabs, events and recovery copies from this device. It also removes bank credentials, stops automatic sharing and restores default settings."
        )
        Text(
          "You’ll return to the welcome screen. Exported backups, statements shared in iCloud and access granted in SimpleFIN Bridge stay in place."
        ).foregroundStyle(Color.subtle)
        if let problem {
          Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(Color.coral)
        }
        if session.erasing {
          ProgressView("Erasing data…")
        } else {
          Button("Erase all local data", role: .destructive) {
            problem = nil
            Task {
              do {
                try await session.erase()
              } catch StoreError.changedElsewhere {
                problem =
                  "Another copy is using or has changed this budget. Reopen it and try again."
              } catch {
                problem =
                  "Couldn’t finish erasing. Some data may already be removed. Check storage and Keychain access, then retry."
              }
            }
          }.buttonStyle(.secondary).controlSize(.large)
          Button("Cancel") { dismiss() }.roomToTap().keyboardShortcut(.cancelAction).controlSize(.large)
        }
      }.padding(24).frame(maxWidth: 480)
    }
    .defaultScrollAnchor(.center, for: .alignment)
    .interactiveDismissDisabled(session.erasing)
    #if os(macOS)
      .frame(width: 470, height: 380)
    #endif
  }
}
