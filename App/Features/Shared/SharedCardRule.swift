import SwiftUI

// The default split for new charges on one card.
struct CardRuleEditor: View {
  let card: Card
  @Environment(AppModel.self) private var model
  @State private var split = Split.personal
  @State private var loaded = false
  var body: some View {
    let plan = model.plan
    let existing = plan.cardSplits[card]
    let shares = !split.people.subtracting([Member.owner]).isEmpty
    SheetScaffold(
      existing == nil ? "Add an auto-split" : "Auto-split new charges",
      subtitle: "Choose who shares each new charge on this card.",
      icon: "arrow.triangle.branch", tone: .plum, width: 540,
      primary: SheetAction("Save", enabled: shares && !plan.isSolo) { save() },
      destructive: existing == nil
        ? nil
        : SheetAction("Turn off auto-split") {
          model.act(
            "Auto-split off for \(card.rawValue)", "New charges on this card count as yours. Existing charges keep their split.",
            tone: .neutral, icon: "arrow.triangle.branch"
          ) { $0.cardSplits[card] = nil }
        }
    ) {
      HStack(spacing: Space.m) {
        IconTile("creditcard.fill", tone: Palette.tone(for: card), size: 40)
        VStack(alignment: .leading, spacing: 2) {
          Text(card.rawValue).font(Typo.cardTitle).foregroundStyle(Palette.ink)
          Text(existing.map { "Now \($0.title(plan.members))" } ?? "No rule yet. Charges count as yours.")
            .font(Typo.small).foregroundStyle(Palette.ink2)
        }
      }
      .accessibilityElement(children: .combine)
      if plan.isSolo {
        Callout(
          "Add a person first", message: "A split needs at least two people in the household.", tone: .sea,
          icon: "person.badge.plus")
      }
      SplitPicker(members: plan.members, split: $split)
        .accessibilityIdentifier("cardRule.split")
      VStack(alignment: .leading, spacing: Space.s) {
        HStack {
          Overline("A sample $100.00 charge", tone: .plum)
          Spacer()
          Text(split.title(plan.members)).font(Typo.round(.footnote, .semibold)).foregroundStyle(Tone.plum.ink)
            .lineLimit(1)
        }
        SplitBar(amounts: apportion(10000, weights: split.weights), members: plan.members)
      }
      .well(.plum, padding: Space.m + 2)
      .accessibilityIdentifier("cardRule.preview")
      HStack(alignment: .top, spacing: Space.s) {
        Image(systemName: "info.circle").foregroundStyle(Palette.ink3).accessibilityHidden(true)
        Text("Existing charges keep their split, including holds that post later. To change one charge, open it.")
          .font(Typo.small).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
      }
      if !shares && !plan.isSolo {
        Text("Pick at least one other person to save a rule.").font(Typo.small).foregroundStyle(Tone.coral.ink)
      }
    }
    .onAppear {
      guard !loaded else { return }
      loaded = true
      split = model.plan.cardSplits[card] ?? model.plan.everyone
    }
    .accessibilityIdentifier("sheet.cardRule")
  }
  private func save() {
    let value = split
    let title = value.title(model.plan.members)
    model.act(
      "\(card.rawValue) splits \(title)", "New charges on this card split this way. Existing charges stay as they are.",
      tone: .plum, icon: "arrow.triangle.branch"
    ) { $0.cardSplits[card] = value }
  }
}
