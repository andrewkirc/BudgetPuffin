import SwiftUI

struct PlanScreen: View { var body: some View { ComingSoon(place: .plan) } }
struct RuleEditor: View { let rule: Rule; var body: some View { ComingSoonSheet(title: "Planned expense") } }
