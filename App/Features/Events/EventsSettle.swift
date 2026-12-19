import SwiftUI

// Who is ahead, who is behind, and the shortest set of repayments that
// evens it out. Repayments are records only. No money moves.
struct EventsSettleCard: View {
  @Environment(AppModel.self) private var model
  let ledger: Ledger
  // Balances on the left and repayments on the right, for a wide card.
  var sideBySide = false
  var body: some View {
    let balances = ledger.balances
    let suggestions = ledger.suggestions
    let scale = balances.values.map { abs($0) }.max() ?? 0
    let settled = suggestions.isEmpty && !ledger.entries.isEmpty
    VStack(alignment: .leading, spacing: Space.l) {
      CardHeader(
        "Settle up", subtitle: "Balances after every shared entry.", icon: "arrow.left.arrow.right.circle.fill",
        tone: .sea
      ) {
        if settled {
          Stamp("Settled", tone: .kelp).transition(.scale(scale: 1.8).combined(with: .opacity))
        }
      }
      let people = VStack(spacing: Space.m + 2) {
        ForEach(ledger.people) { person in
          EventsBalanceRow(member: person, cents: balances[person.id, default: 0], scale: scale)
        }
      }
      .accessibilityIdentifier("events.balances")
      let repayments = VStack(alignment: .leading, spacing: Space.m) {
        if suggestions.isEmpty {
          Callout(
            "All balances settled",
            message: ledger.entries.isEmpty
              ? "Balances appear once someone pays for the group." : "Nobody owes anyone in this event.",
            tone: .kelp, icon: "checkmark.seal.fill"
          )
          .accessibilityIdentifier("events.settled")
        } else {
          Overline("Suggested repayments", tone: .sea)
          ForEach(Array(suggestions.enumerated()), id: \.element.id) { index, transfer in
            EventsRepayCard(ledger: ledger, transfer: transfer, index: index)
          }
          Text("Open a repayment to change the amount if someone pays back in parts.")
            .font(Typo.small).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
        }
      }
      if sideBySide {
        HStack(alignment: .top, spacing: Space.l) {
          people.frame(maxWidth: .infinity)
          repayments.frame(maxWidth: .infinity)
        }
      } else {
        people
        Hairline()
        repayments
      }
      Label {
        Text("Repayments are local records. No money moves.")
          .font(Typo.small).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
      } icon: {
        Image(systemName: "lock.fill").font(.footnote).foregroundStyle(Palette.ink3)
      }
    }
    .card()
    .animation(.snappy, value: suggestions.count)
  }
}

// One person's balance, in words and as a bar that grows left for "owes" and
// right for "gets back".
private struct EventsBalanceRow: View {
  let member: Member
  let cents: Int
  let scale: Int
  private var tone: Tone { cents > 0 ? .kelp : cents < 0 ? .coral : .neutral }
  private var words: String { cents > 0 ? "Gets back" : cents < 0 ? "Owes" : "Settled" }
  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      HStack(spacing: Space.s) {
        Avatar(member, size: 28)
        Text(member.name).font(.system(.body, design: .rounded).weight(.semibold))
          .foregroundStyle(Palette.ink).lineLimit(1)
        Spacer(minLength: Space.s)
        Text(words).font(Typo.small).foregroundStyle(tone.ink)
        if cents != 0 { Money(abs(cents), size: .body, tone: tone, weight: .bold) }
      }
      GeometryReader { geo in
        let half = geo.size.width / 2
        let length = scale > 0 ? half * CGFloat(abs(cents)) / CGFloat(scale) : 0
        ZStack(alignment: .leading) {
          Capsule().fill(Palette.well)
          if cents != 0 {
            Capsule().fill(tone.fill).frame(width: max(6, length))
              .offset(x: cents > 0 ? half : half - max(6, length))
          }
          Rectangle().fill(Palette.ink3.opacity(0.6)).frame(width: 1.5, height: 14)
            .offset(x: half - 0.75)
        }
      }
      .frame(height: 12).accessibilityHidden(true)
      .animation(.snappy, value: cents)
    }
    .accessibilityElement(children: .combine)
    .accessibilityLabel(
      "\(member.name), " + (cents == 0 ? "settled" : "\(words.lowercased()) \(abs(cents).usd)"))
  }
}

// "Member 2 pays You" drawn as two people and an arrow that carries the amount.
private struct EventsRepayCard: View {
  @Environment(AppModel.self) private var model
  @Environment(\.deck) private var deck
  let ledger: Ledger
  let transfer: Entry
  let index: Int
  var body: some View {
    let from = ledger.eventsMember(transfer.payer)
    let to = ledger.eventsMember(transfer.recipient)
    VStack(spacing: Space.m) {
      HStack(alignment: .center, spacing: Space.s) {
        person(from)
        VStack(spacing: 4) {
          Money(transfer.amount, size: .title, tone: .sea, weight: .bold)
          HStack(spacing: 0) {
            Capsule().fill(Tone.sea.fill.opacity(0.55)).frame(height: 3)
            Image(systemName: "arrowtriangle.right.fill").font(.caption)
              .foregroundStyle(Tone.sea.fill).offset(x: -2)
          }
        }
        .frame(maxWidth: .infinity)
        person(to)
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("\(from.name) \(eventsOwes(from.name)) \(to.name) \(transfer.amount.usd)")
      Button {
        model.present(.entry(ledger.id, transfer))
      } label: {
        Label("Record repayment", systemImage: "square.and.pencil")
      }
      .buttonStyle(.puffin(.secondary, compact: deck == .desk, wide: true, tone: .sea))
      .accessibilityHint("Opens the entry so you can change the amount")
      .accessibilityIdentifier("events.record.\(index)")
    }
    .well(.sea, padding: Space.m + 2)
  }
  private func person(_ member: Member) -> some View {
    VStack(spacing: 4) {
      Avatar(member, size: 42)
      Text(member.name).font(.system(.caption, design: .rounded).weight(.semibold))
        .foregroundStyle(Palette.ink).lineLimit(1).minimumScaleFactor(0.7)
    }
    .frame(width: 64)
  }
}
