import SwiftUI

// Long-view pages can show the whole household or one member.
struct OwnerPicker: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    @Bindable var model = model
    Menu {
      Picker("Show", selection: $model.owner) {
        Text("Household").tag(Int?.none)
        ForEach(model.plan.members) { Text($0.name).tag(Optional($0.id)) }
      }.pickerStyle(.inline).labelsHidden()
    } label: {
      HStack(spacing: 6) {
        if let id = model.owner, let member = model.plan.members.first(where: { $0.id == id }) {
          Avatar(member, size: 22, ring: false)
          Text(member.name)
        } else {
          Image(systemName: "house.fill")
          Text("Household")
        }
        Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.bold))
      }
      .font(.system(.subheadline, design: .rounded).weight(.semibold)).foregroundStyle(Palette.ink)
      .padding(.horizontal, 12).frame(minHeight: 36)
      .background(Capsule().fill(Palette.raised)).overlay(Capsule().strokeBorder(Palette.line))
      .contentShape(Capsule())
    }
    .buttonStyle(.plain).accessibilityLabel("Show figures for")
    .accessibilityValue(model.owner.map { model.plan.name(of: $0) } ?? "Household")
    .accessibilityIdentifier("owner.picker")
  }
}

extension AppModel {
  var statement: Statement { finances.summary(plan, owner: owner) }
  var selectedPeople: [Member] { plan.members.filter { owner == nil || $0.id == owner } }
}
