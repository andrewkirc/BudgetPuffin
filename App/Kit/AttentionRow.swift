import SwiftUI

// One thing that needs a decision, with its answer right beside it. Used on
// Today and anywhere else a review item appears.
struct AttentionRow: View {
  let item: Attention
  @Environment(AppModel.self) private var model
  var body: some View {
    HStack(alignment: .top, spacing: Space.m) {
      IconTile(item.icon, tone: item.tone, size: 36)
      VStack(alignment: .leading, spacing: 6) {
        Text(item.title).font(.system(.body, design: .rounded).weight(.semibold))
          .foregroundStyle(Palette.ink).fixedSize(horizontal: false, vertical: true)
        Text(item.message).font(Typo.note).foregroundStyle(Palette.ink2)
          .fixedSize(horizontal: false, vertical: true)
        FlowRow(spacing: 8) { actions }.padding(.top, 2)
      }
      Spacer(minLength: 0)
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("attention.\(item.id)")
  }
  @ViewBuilder private var actions: some View {
    switch item.kind {
    case .review(let review):
      if case .reserve = review.question {
        button("Yes, match it", primary: true, id: "review.accept") { model.resolve(review, accept: true) }
        button("Keep separate", id: "review.decline") { model.resolve(review, accept: false) }
      } else {
        button("Same purchase", primary: true, id: "review.accept") { model.resolve(review, accept: true) }
        button("Two purchases", id: "review.decline") { model.resolve(review, accept: false) }
      }
    case .proposal(let proposal):
      button("Accept", primary: true, id: "proposal.accept") {
        model.act("Due date moved to \(proposal.date.monthDay)", "Cash flow now expects it then.", tone: .sea, icon: "calendar.circle.fill") {
          $0.answer(proposal, accept: true)
        }
      }
      button("Decline", id: "proposal.decline") {
        model.act("Due date kept", tone: .neutral, icon: "calendar.circle.fill") {
          $0.answer(proposal, accept: false)
        }
      }
    case .reconnect(let connection):
      button("Reconnect", primary: true, id: "reconnect") {
        model.act("\(connection.name) reconnected", "Read-only access was renewed in the simulation.", tone: .kelp) {
          $0.reconnect(connection.id)
        }
      }
    case .shortfall:
      let needed = model.plan.outlook.needed
      button("Model a \(needed.usd) transfer", primary: true, id: "shortfall.cover") {
        model.act("Modeled a \(needed.usd) transfer from savings", "A what-if only. No money moves.", tone: .sea, icon: "arrow.left.arrow.right.circle.fill") {
          $0.buffer += needed
        }
      }
      button("See cash flow", id: "shortfall.cash") {
        model.focusLow = true
        model.go(.cash)
      }
    case .due(let bucket):
      button("Record a payment", primary: true, id: "due.settle") { model.present(.settle(bucket.member)) }
      button("Shared tab", id: "due.shared") { model.go(.shared) }
    case .suggestions:
      button("Review suggestions", primary: true, id: "ideas.review") { model.go(.plan) }
    case .notLinked:
      button("Connect accounts", primary: true, id: "link.connect") { model.present(.connect) }
    }
  }
  private func button(_ title: String, primary: Bool = false, id: String, action: @escaping () -> Void)
    -> some View
  {
    Button(title, action: action)
      .buttonStyle(.puffin(primary ? .primary : .secondary, compact: true))
      .accessibilityIdentifier(id)
  }
}
