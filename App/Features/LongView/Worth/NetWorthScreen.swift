import SwiftUI

struct LongViewHub: View { var body: some View { ComingSoon(place: .worth) } }
struct NetWorthScreen: View { var body: some View { ComingSoon(place: .worth) } }
struct GoalsScreen: View { var body: some View { ComingSoon(place: .goals) } }
struct DebtScreen: View { var body: some View { ComingSoon(place: .debt) } }
struct AccountEditor: View { let account: Account; var body: some View { ComingSoonSheet(title: "Account") } }
struct DebtEditor: View { let debt: Debt; var body: some View { ComingSoonSheet(title: "Debt") } }
