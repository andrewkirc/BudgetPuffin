import SwiftUI

struct ActivityScreen: View { var body: some View { ComingSoon(place: .activity) } }
struct ChargeEditor: View { let charge: Charge; var body: some View { ComingSoonSheet(title: "Charge") } }
struct ConnectFlow: View { var body: some View { ComingSoonSheet(title: "Connect accounts") } }
struct AppleImportSheet: View { var body: some View { ComingSoonSheet(title: "Apple Card import") } }
