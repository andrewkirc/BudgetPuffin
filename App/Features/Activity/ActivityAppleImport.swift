import SwiftUI

// The sample Apple Card export, row by row, with what each row will do before
// anything is imported.
struct AppleImportSheet: View {
  @Environment(AppModel.self) private var model
  private let rows = AppleCard.parse(AppleCard.sample)

  var body: some View {
    let plan = model.plan
    let outcomes = rows.map { outcome(for: $0, plan: plan) }
    let again = plan.feed.imports > 0
    let newCount = outcomes.filter { $0.kind == .new }.count
    let refunds = outcomes.filter { $0.kind == .refund }.count
    let left = outcomes.filter { $0.kind == .payment || $0.kind == .early }.count
    SheetScaffold(
      "Import Apple Card",
      subtitle: "A sample export file, checked row by row before anything counts.",
      icon: "doc.badge.plus", tone: .plum, width: 560,
      primary: SheetAction(again ? "Import again" : "Import \(newCount + refunds) rows") { model.importAppleCard() }
    ) {
      HStack(alignment: .top, spacing: Space.s) {
        SimBadge(text: "Sample file")
        Spacer(minLength: 0)
      }
      Text("Apple Card lets the cardholder export a month of transactions as a file from Wallet. Apple Card has no live feed here, so the file is read on demand and every row arrives posted.")
        .font(Typo.note).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
      if again {
        Callout(
          "Already imported once", message: "Each row keeps a stable ID, so importing the same file again adds nothing.",
          tone: .sea, icon: "equal.circle.fill")
      }
      FlowRow(spacing: 8, lineSpacing: 8) {
        if newCount > 0 { Chip(newCount == 1 ? "1 new charge" : "\(newCount) new charges", icon: "plus", tone: .beak) }
        if refunds > 0 { Chip(refunds == 1 ? "1 refund" : "\(refunds) refunds", icon: "arrow.uturn.backward", tone: .kelp) }
        let repeated = outcomes.filter { $0.kind == .repeated }.count
        if repeated > 0 { Chip("\(repeated) already imported", icon: "equal", tone: .sea, style: .dashed) }
        Chip("\(left) left out", icon: "minus", tone: .neutral, style: .outline)
      }
      VStack(spacing: 0) {
        ForEach(Array(zip(rows.indices, rows)), id: \.0) { index, row in
          if index > 0 { Hairline().padding(.vertical, 10) }
          ActivityImportRow(row: row, outcome: outcomes[index])
        }
      }
      .padding(Space.m)
      .background(RoundedRectangle(cornerRadius: Radius.inner, style: .continuous).fill(Palette.raised))
      .overlay(RoundedRectangle(cornerRadius: Radius.inner, style: .continuous).strokeBorder(Palette.line))
      Text("Rows are applied with the same rules as the bank feed. The card payment moves checking once on the 21st, so it is never a second purchase.")
        .font(Typo.small).foregroundStyle(Palette.ink3).fixedSize(horizontal: false, vertical: true)
    }
    .accessibilityIdentifier("sheet.appleImport")
  }

  // Mirrors the order Core applies: payments, then the opening date, then refunds.
  private func outcome(for row: AppleCard.Row, plan: Plan) -> ActivityImportOutcome {
    if row.type.lowercased() == "payment" {
      return ActivityImportOutcome(kind: .payment, text: "Left out · a payment is not a purchase")
    }
    if row.date < snapshot {
      return ActivityImportOutcome(kind: .early, text: "Left out · before the \(snapshot.monthDay) opening balance")
    }
    if plan.feed.seen.contains(row.id) {
      return ActivityImportOutcome(kind: .repeated, text: "Already imported · adds nothing")
    }
    if row.amount < 0 {
      let purchase = rows.first {
        $0.amount >= -row.amount && $0.type.lowercased() != "payment" && similar($0.merchant, row.merchant)
      }
      return ActivityImportOutcome(
        kind: .refund, text: purchase.map { "Refund linked to \($0.merchant)" } ?? "Refund · card rule applies")
    }
    return ActivityImportOutcome(kind: .new, text: "New charge on Apple Card")
  }
}

private struct ActivityImportOutcome {
  enum Kind { case new, refund, payment, early, repeated }
  let kind: Kind
  let text: String
  var tone: Tone {
    switch kind {
    case .new: .beak
    case .refund: .kelp
    case .payment, .early: .neutral
    case .repeated: .sea
    }
  }
  var icon: String {
    switch kind {
    case .new: "plus.circle.fill"
    case .refund: "arrow.uturn.backward.circle.fill"
    case .payment, .early: "minus.circle.fill"
    case .repeated: "equal.circle.fill"
    }
  }
}

private struct ActivityImportRow: View {
  let row: AppleCard.Row
  let outcome: ActivityImportOutcome
  var body: some View {
    let out = outcome.kind == .payment || outcome.kind == .early || outcome.kind == .repeated
    HStack(alignment: .top, spacing: Space.m) {
      VStack(spacing: 0) {
        Text(row.date.formatted(.dateTime.month(.abbreviated)).uppercased())
          .font(.system(.caption2, design: .rounded).weight(.heavy)).foregroundStyle(Palette.ink2)
        Text(row.date.formatted(.dateTime.day())).font(Typo.round(.callout, .bold)).foregroundStyle(Palette.ink)
      }
      .frame(width: 38).padding(.vertical, 4)
      .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.well))
      .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 3) {
        HStack(spacing: 6) {
          Text(row.merchant).font(.system(.subheadline, design: .rounded).weight(.semibold))
            .foregroundStyle(out ? Palette.ink2 : Palette.ink)
          Chip(row.type, tone: .neutral, style: .outline)
        }
        Text(row.description).font(.caption).foregroundStyle(Palette.ink3).lineLimit(1)
        Label(outcome.text, systemImage: outcome.icon)
          .font(Typo.small.weight(.semibold))
          .foregroundStyle(outcome.tone == .neutral ? Palette.ink2 : outcome.tone.ink)
          .fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 4)
      Text(row.amount.usd).font(Typo.round(.body, .semibold)).monospacedDigit()
        .foregroundStyle(out ? Palette.ink3 : row.amount < 0 ? Tone.kelp.ink : Palette.ink)
        .strikethrough(out && outcome.kind != .repeated)
        .fixedSize()
    }
    .accessibilityElement(children: .combine)
    .accessibilityLabel("\(row.date.monthDay), \(row.merchant), \(row.amount.usd). \(outcome.text)")
  }
}
