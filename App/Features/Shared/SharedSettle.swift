import SwiftUI

// Record money a member paid back. It fills their oldest date first and only
// changes local records. No money moves.
struct SettleSheet: View {
  let member: Int
  @Environment(AppModel.self) private var model
  @State private var amount = 0
  @State private var note = ""
  @State private var loaded = false
  var body: some View {
    let plan = model.plan
    let name = plan.name(of: member)
    let owed = plan.balance(for: member)
    let before = plan.buckets(for: member)
    let after = preview(plan)
    let valid = amount > 0 && amount <= owed
    SheetScaffold(
      "Record a payment",
      subtitle: "From \(name). This only records a payment. No money moves.",
      icon: "tray.and.arrow.down.fill", tone: .kelp, width: 560,
      primary: owed > 0
        ? SheetAction("Record \(valid ? amount.usd : "payment")", enabled: valid) { record(name) } : nil
    ) {
      if owed <= 0 {
        EmptyState(
          "\(name) is all settled", message: "There is nothing to record. New shared charges join the January 21 settlement.",
          mood: .proud)
      } else {
        owedSummary(name: name, owed: owed, buckets: before)
        entry(owed: owed, next: before.first { $0.left > 0 }?.left ?? owed)
        if valid { effect(plan: plan, before: before, after: after) }
      }
    }
    .onAppear {
      guard !loaded else { return }
      loaded = true
      amount = model.plan.buckets(for: member).first { $0.left > 0 }?.left ?? 0
    }
    .accessibilityIdentifier("sheet.settle")
  }

  // The same plan with this payment recorded, so every figure comes from the model.
  private func preview(_ plan: Plan) -> Plan {
    var copy = plan
    copy.receive(amount, from: member, note: note)
    return copy
  }

  private func record(_ name: String) {
    let value = amount
    let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
    var copy = model.plan
    copy.receive(value, from: member, note: text)
    let left = copy.balance(for: member)
    model.act(
      "Payment recorded",
      left > 0 ? "\(name) paid \(value.usd). \(left.usd) is still owed." : "\(name) paid \(value.usd) and is all settled.",
      tone: .kelp, icon: "tray.and.arrow.down.fill"
    ) { $0.receive(value, from: member, note: text) }
  }

  private func owedSummary(name: String, owed: Int, buckets: [Bucket]) -> some View {
    VStack(alignment: .leading, spacing: Space.s) {
      HStack(alignment: .firstTextBaseline) {
        Overline("\(name) owes", tone: .sea)
        Spacer()
        Money(owed, size: .title, weight: .bold).fixedSize()
      }
      ForEach(buckets) { bucket in
        HStack(spacing: Space.s) {
          Image(systemName: bucket.left == 0 ? "checkmark.circle.fill" : "calendar")
            .font(.caption.weight(.semibold))
            .foregroundStyle(bucket.left == 0 ? Tone.kelp.ink : Palette.ink3).frame(width: 16)
            .accessibilityHidden(true)
          Text("\(bucket.date.monthDay) · \(bucket.sharedTitle)").font(Typo.note)
            .foregroundStyle(Palette.ink2).frame(maxWidth: .infinity, alignment: .leading)
          Money(bucket.left, size: .small, tone: bucket.left == 0 ? .kelp : nil, weight: .semibold).fixedSize()
        }
        .accessibilityElement(children: .combine)
      }
    }
    .well(.sea, padding: Space.m + 2)
    .accessibilityIdentifier("settle.owed")
  }

  private func entry(owed: Int, next: Int) -> some View {
    VStack(alignment: .leading, spacing: Space.m) {
      NumberField(
        "Amount received", value: $amount, places: 2, range: 0...max(0, owed), prefix: "$",
        hint: "Up to \(owed.usd), the full amount owed.")
      .accessibilityIdentifier("settle.amount")
      FlowRow(spacing: 8, lineSpacing: 8) {
        quick("Next due · \(next.usd)", next, id: "settle.next")
        if next / 2 > 0 { quick("Half of it · \((next / 2).usd)", next / 2, id: "settle.half") }
        if owed != next { quick("Everything · \(owed.usd)", owed, id: "settle.all") }
      }
      TextEntry("Note", text: $note, prompt: "Optional, such as “Bank transfer”")
        .accessibilityIdentifier("settle.note")
    }
  }

  private func quick(_ title: String, _ value: Int, id: String) -> some View {
    let on = amount == value
    return Button {
      withAnimation(.snappy) { amount = value }
    } label: {
      Text(title).font(.system(.footnote, design: .rounded).weight(.semibold)).monospacedDigit()
        .foregroundStyle(on ? Tone.kelp.ink : Palette.ink2)
        .padding(.horizontal, 11).frame(minHeight: 32)
        .background(Capsule().fill(on ? Tone.kelp.wash : .clear))
        .overlay(Capsule().strokeBorder(on ? Tone.kelp.fill.opacity(0.6) : Palette.line))
        .contentShape(Capsule())
    }
    .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier(id)
  }

  // Which dates the payment fills, what is left, and what it does to checking.
  private func effect(plan: Plan, before: [Bucket], after: Plan) -> some View {
    let filled: [(Bucket, Int)] = after.buckets(for: member).compactMap { bucket in
      let old = before.first { $0.id == bucket.id }?.paid ?? 0
      return bucket.paid > old ? (bucket, bucket.paid - old) : nil
    }
    let left = after.balance(for: member)
    let low0 = plan.outlook.low
    let low1 = after.outlook.low
    return VStack(alignment: .leading, spacing: Space.m) {
      Overline("What this changes", tone: .kelp)
      VStack(alignment: .leading, spacing: 6) {
        ForEach(filled, id: \.0.id) { bucket, part in
          HStack(spacing: Space.s) {
            Image(systemName: bucket.left == 0 ? "checkmark.circle.fill" : "circle.lefthalf.filled")
              .foregroundStyle(Tone.kelp.ink).accessibilityHidden(true)
            Text(bucket.left == 0 ? "Clears \(bucket.date.monthDay)" : "\(part.usd) toward \(bucket.date.monthDay)")
              .font(Typo.note).foregroundStyle(Palette.ink).frame(maxWidth: .infinity, alignment: .leading)
            Money(part, size: .small, tone: .kelp, weight: .semibold).fixedSize()
          }
          .accessibilityElement(children: .combine)
        }
      }
      Hairline()
      SharedLine("Still owed after this", left, strong: true, tone: left == 0 ? .kelp : nil)
      HStack(alignment: .top, spacing: Space.s) {
        Image(systemName: "water.waves").foregroundStyle(Tone.sea.ink).accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 3) {
          Text(
            "Checking counts \(amount.usd) today instead of on \(filled.map { $0.0.date.monthDay }.joined(separator: " and "))."
          )
          .font(Typo.note).foregroundStyle(Palette.ink).fixedSize(horizontal: false, vertical: true)
          Text(
            low1.balance == low0.balance
              ? "The lowest checking balance stays at \(low0.balance.usd)."
              : "The lowest checking balance moves from \(low0.balance.usd) to \(low1.balance.usd)."
          )
          .font(Typo.small).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
        }
      }
      .well(.sea)
    }
    .well(.kelp, padding: Space.m + 2)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("settle.preview")
  }
}
