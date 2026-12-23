// SPDX-License-Identifier: MPL-2.0
import SwiftUI

#if BUDGETPUFFIN_CLOUD
  import CloudKit

  #if os(macOS)
    final class HouseholdAppDelegate: NSObject, NSApplicationDelegate {
      func application(
        _ application: NSApplication, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata
      ) {
        HouseholdSharing.shared.pending = metadata
      }
    }
  #else
    final class HouseholdAppDelegate: NSObject, UIApplicationDelegate {
      func application(
        _ application: UIApplication, configurationForConnecting session: UISceneSession,
        options: UIScene.ConnectionOptions
      ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = HouseholdSceneDelegate.self
        return configuration
      }
    }

    final class HouseholdSceneDelegate: NSObject, UIWindowSceneDelegate {
      func scene(
        _ scene: UIScene, willConnectTo session: UISceneSession,
        options: UIScene.ConnectionOptions
      ) {
        if let metadata = options.cloudKitShareMetadata {
          HouseholdSharing.shared.pending = metadata
        }
      }
      func windowScene(
        _ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata
      ) {
        HouseholdSharing.shared.pending = metadata
      }
    }
  #endif
#endif

@MainActor final class HouseholdSharing: ObservableObject {
  static let shared = HouseholdSharing()

  static func pauseUpdates() {
    #if BUDGETPUFFIN_CLOUD
      shared.automatic.removeAll()
      shared.warning = nil
    #endif
  }

  static func resetDevice() {
    #if BUDGETPUFFIN_CLOUD
      pauseUpdates()
      shared.pending = nil
      UserDefaults.standard.removeObject(forKey: key)
    #endif
  }

  func pause(_ id: UUID) {
    #if BUDGETPUFFIN_CLOUD
      automatic[id] = nil
    #endif
  }

  #if BUDGETPUFFIN_CLOUD
    @Published var pending: CKShare.Metadata?
    @Published var warning: String?
    // This device remembers only opaque participant IDs and revision tags.
    // Consent is separate from the book and never imported with a statement.
    private static let key = "HouseholdPublishPermissions"
    typealias Permissions = [UUID: StatementApproval]
    private static func savedPermissions() -> Permissions {
      guard let data = UserDefaults.standard.data(forKey: HouseholdSharing.key),
        let saved = try? JSONDecoder().decode(Permissions.self, from: data)
      else { return [:] }
      return saved
    }

    @Published private(set) var automatic: Permissions = HouseholdSharing.savedPermissions() {
      didSet { UserDefaults.standard.set(try? JSONEncoder().encode(automatic), forKey: Self.key) }
    }

    func enable(_ entry: CloudStatement) {
      automatic[entry.memberID] = entry.authorization
    }

    func changes(_ plan: Plan?) -> [UUID: MemberStatement] {
      guard let plan, !plan.isDemo, !automatic.isEmpty else { return [:] }
      var statements = [UUID: MemberStatement]()
      for member in plan.members where automatic[member.sharingID] != nil {
        statements[member.sharingID] = MemberStatement.make(from: plan, for: member)
      }
      return statements
    }

    func update(_ changes: [UUID: MemberStatement]) async {
      guard !changes.isEmpty else { return }
      do { try await Task.sleep(for: .seconds(2)) } catch { return }
      warning = nil
      for (id, statement) in changes {
        guard !Task.isCancelled, let approval = automatic[id] else { continue }
        do {
          let updated = try await CloudStatement.publish(
            statement, member: id, using: approval, automatically: true)
          guard automatic[id] == approval else { continue }
          enable(updated)
        } catch {
          guard !Task.isCancelled, automatic[id] == approval else { continue }
          let revoked =
            (error as? CKError).map {
              [.zoneNotFound, .unknownItem, .userDeletedZone, .permissionFailure].contains($0.code)
            } ?? false
          if error is CloudStatement.Problem || revoked {
            pause(id)
            warning = "Automatic sharing paused. Refresh iCloud and check the recipient."
          } else {
            warning = "Statement update failed. Check iCloud and publish the latest balance."
          }
        }
      }
    }
  #endif
}

extension View {
  @ViewBuilder func householdInvitations(plan: Plan?) -> some View {
    #if BUDGETPUFFIN_CLOUD
      modifier(HouseholdInvitations(plan: plan))
    #else
      self
    #endif
  }
}

#if BUDGETPUFFIN_CLOUD
  private struct HouseholdInvitations: ViewModifier {
    let plan: Plan?
    @ObservedObject private var sharing = HouseholdSharing.shared
    @Environment(\.scenePhase) private var phase
    @State private var showInbox = false

    func body(content: Content) -> some View {
      let changes = phase == .active ? sharing.changes(plan) : [:]
      content
        .task(id: changes) { await sharing.update(changes) }
        .onReceive(NotificationCenter.default.publisher(for: .CKAccountChanged)) { _ in
          HouseholdSharing.pauseUpdates()
          sharing.pending = nil
          showInbox = false
        }
        .onChange(of: sharing.pending, initial: true) { _, invitation in
          if invitation != nil && plan?.isDemo != true { showInbox = true }
        }
        .sheet(isPresented: $showInbox) {
          StatementCenter(plan: nil).tint(Color.inkAccent).foldSheet()
        }
    }
  }
#endif
