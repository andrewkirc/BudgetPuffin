import SwiftUI

// What one member would see on their own device: a calm personal statement of
// their share, and a plain list of what stays private.
struct MemberPreview: View {
  let member: Int
  @Environment(AppModel.self) private var model
  @Environment(\.deck) private var deck
  var body: some View {
    let plan = model.plan
    let view = plan.visible(to: member)
    let name = plan.name(of: member)
    SheetScaffold(
      view == nil ? "Member view" : "What \(name) sees",
      subtitle: view == nil
        ? "What another person would see on their own device."
        : "A preview of \(name)’s own device, signed in with their own Apple Account.",
      icon: "eye.fill", tone: .sea, width: 560
    ) {
      if let view {
        statement(view, plan: plan)
      } else {
        EmptyState(
          "No one to preview", message: "Add a person to the household to see what they would see.",
          mood: .curious, actionTitle: "Household"
        ) { model.present(.household) }
      }
    }
    .accessibilityIdentifier("sheet.memberView")
  }

  // The cardholder's display name, or a friendlier phrase while it is "You".
  private func holder(_ plan: Plan) -> String {
    let name = plan.members[0].name
    return name.lowercased() == "you" ? "the cardholder" : name
  }

  @ViewBuilder private func statement(_ view: MemberView, plan: Plan) -> some View {
    let seat = plan.sharing.seats[member]
    VStack(alignment: .leading, spacing: 0) {
      // Statement head
      VStack(alignment: .leading, spacing: Space.m) {
        HStack(alignment: .center, spacing: Space.m) {
          Avatar(view.member, size: 44)
          VStack(alignment: .leading, spacing: 1) {
            Text("Hi, \(view.member.name)").font(Typo.serif(.title3, .bold)).foregroundStyle(Palette.ink)
            Text(seat?.account ?? "Own Apple Account").font(Typo.small).foregroundStyle(Palette.ink2)
              .lineLimit(1).truncationMode(.middle)
          }
          Spacer(minLength: 4)
          SimBadge(text: "Preview")
        }
        VStack(alignment: .leading, spacing: 2) {
          Overline(view.balance > 0 ? "You owe \(holder(plan))" : "All settled", tone: .sea)
          Money(view.balance, size: .hero, tone: view.balance > 0 ? nil : .kelp)
            .accessibilityIdentifier("memberView.balance")
          if let next = view.buckets.first(where: { $0.left > 0 }) {
            Text("Next: \(next.left.usd) on \(next.date.sharedDay)")
              .font(.system(.body, design: .rounded).weight(.semibold)).foregroundStyle(Tone.beak.ink)
          } else {
            Text("Nothing is due. Thank you.").font(Typo.note).foregroundStyle(Palette.ink2)
          }
        }
      }
      .padding(Space.l)
      .background(Tone.sea.wash)

      Perforation().padding(.horizontal, Space.s)

      VStack(alignment: .leading, spacing: Space.l) {
        if !view.buckets.isEmpty {
          section("Your dates") {
            ForEach(view.buckets) { bucket in
              HStack(spacing: Space.s) {
                Text(bucket.date.monthDay).font(Typo.round(.subheadline, .bold)).monospacedDigit()
                  .foregroundStyle(Palette.ink).frame(width: 58, alignment: .leading)
                Text(bucket.left == 0 ? "Paid" : bucket.paid > 0 ? "Partly paid" : bucket.sharedTitle)
                  .font(Typo.note).foregroundStyle(bucket.left == 0 ? Tone.kelp.ink : Palette.ink2)
                  .frame(maxWidth: .infinity, alignment: .leading)
                Money(bucket.left, size: .body, tone: bucket.left == 0 ? .kelp : nil, weight: .semibold).fixedSize()
              }
              .accessibilityElement(children: .combine)
            }
          }
        }
        section(view.charges.isEmpty ? "Shared purchases" : "Shared purchases · your share") {
          if view.charges.isEmpty {
            Text("No shared purchases yet.").font(Typo.note).foregroundStyle(Palette.ink2)
          }
          ForEach(Array(view.charges.enumerated()), id: \.offset) { _, charge in
            HStack(alignment: .firstTextBaseline, spacing: Space.s) {
              VStack(alignment: .leading, spacing: 1) {
                Text(charge.name).font(.body).foregroundStyle(Palette.ink).lineLimit(2)
                Text(charge.pending ? "Pending · \(charge.total.usd) in all" : "\(charge.total.usd) in all")
                  .font(Typo.small).foregroundStyle(Palette.ink2)
              }
              Spacer(minLength: 4)
              Money(charge.share, size: .body, tone: charge.share < 0 ? .kelp : nil, weight: .semibold).fixedSize()
            }
            .accessibilityElement(children: .combine)
          }
        }
        let access = plan.sharing.access
        if view.allowance != nil || view.lowPoint != nil || access.cards || access.events {
          section("Shared with you by \(holder(plan))") {
            if access.cards { sharedItem("Card balances, without the purchases behind them") }
            if access.events { sharedItem("Group ledgers you take part in") }
            if let allowance = view.allowance {
              SharedLine("Their spending per weekday", allowance, tone: .beak)
            }
            if let low = view.lowPoint {
              SharedLine("Their checking low point", low, tone: low < 0 ? .coral : .kelp)
            }
          }
        }
        section("Stays private") {
          ForEach(view.hidden, id: \.self) { item in
            HStack(spacing: Space.s) {
              Image(systemName: "lock.fill").font(.caption).foregroundStyle(Palette.ink3).frame(width: 16)
                .accessibilityHidden(true)
              Text(privateLine(item, plan))
                .font(Typo.note).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
          }
          if !plan.sharing.access.events {
            HStack(spacing: Space.s) {
              Image(systemName: "lock.fill").font(.caption).foregroundStyle(Palette.ink3).frame(width: 16)
                .accessibilityHidden(true)
              Text("Group ledgers").font(Typo.note).foregroundStyle(Palette.ink2)
            }
            .accessibilityElement(children: .combine)
          }
          Text("Change this in Household.").font(Typo.small).foregroundStyle(Palette.ink3)
        }
      }
      .padding(Space.l)
    }
    .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(Palette.raised))
    .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
    .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(Palette.line))
    .shadow(color: Palette.shadow.opacity(0.10), radius: 14, y: 6)
    .frame(maxWidth: deck == .pad ? 560 : .infinity)
    .frame(maxWidth: .infinity)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("memberView.statement")
  }

  // Model text is written for the cardholder. Reword it for the member.
  private func privateLine(_ item: String, _ plan: Plan) -> String {
    let owner = holder(plan).capitalizedFirst + "’s"
    if item == "Purchases that are only yours" { return "\(owner) own purchases" }
    return item.replacingOccurrences(of: "Your ", with: "\(owner) ")
  }

  private func sharedItem(_ text: String) -> some View {
    HStack(spacing: Space.s) {
      Image(systemName: "eye").font(.caption).foregroundStyle(Tone.sea.ink).frame(width: 16)
        .accessibilityHidden(true)
      Text(text).font(Typo.note).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
    }
  }

  private func section<C: View>(_ title: String, @ViewBuilder content: () -> C) -> some View {
    VStack(alignment: .leading, spacing: Space.s) {
      Overline(title)
      content()
    }
  }
}

private extension String {
  var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
