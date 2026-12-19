import SwiftUI

struct EventsScreen: View { var body: some View { ComingSoon(place: .events) } }
struct LedgerEditor: View { let ledger: Ledger; var body: some View { ComingSoonSheet(title: "Group ledger") } }
struct EntryEditor: View { let ledgerID: UUID; let entry: Entry; var body: some View { ComingSoonSheet(title: "Entry") } }
