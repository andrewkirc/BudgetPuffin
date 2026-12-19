import SwiftUI

struct SharedScreen: View { var body: some View { ComingSoon(place: .shared) } }
struct HouseholdEditor: View { var body: some View { ComingSoonSheet(title: "Household") } }
struct CardRuleEditor: View { let card: Card; var body: some View { ComingSoonSheet(title: "Card rule") } }
struct SettleSheet: View { let member: Int; var body: some View { ComingSoonSheet(title: "Record a payment") } }
struct MemberPreview: View { let member: Int; var body: some View { ComingSoonSheet(title: "Member view") } }
