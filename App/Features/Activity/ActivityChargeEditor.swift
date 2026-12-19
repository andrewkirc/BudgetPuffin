import SwiftUI

// Add or review one card charge: merchant, amount, card, hold, split and the
// planned expense it pays for, with a live exact-cent preview of who pays what.
struct ChargeEditor: View {
  let charge: Charge
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  @State private var draft: Charge
  init(charge: Charge) {
    self.charge = charge
    _draft = State(initialValue: charge)
  }

  private var plan: Plan { model.plan }
  private var saved: Charge? { plan.charges.first { $0.id == charge.id } }
  private var itemized: Bool { !draft.items.isEmpty }
  private var refundOf: Charge? { draft.refundOf.flatMap { id in plan.charges.first { $0.id == id } } }
  private var isRefund: Bool { draft.refundOf != nil || charge.amount < 0 || draft.amount < 0 }
  private var trimmedName: String { draft.name.trimmingCharacters(in: .whitespacesAndNewlines) }
  private var canSave: Bool { !trimmedName.isEmpty && draft.amount != 0 }
  // Exactly what Save will store, so the preview always matches the result.
  private var result: Charge {
    var c = draft
    c.name = trimmedName
    if !plan.supportsPending(c.card) { c.pending = false }
    return c
  }

  var body: some View {
    SheetScaffold(
      saved == nil ? "Add a card charge" : "Review charge",
      subtitle: saved == nil
        ? "It counts toward spending as soon as you save."
        : "\(charge.source.rawValue) · \(charge.date.monthDay)",
      icon: isRefund ? "arrow.uturn.backward" : "creditcard.fill",
      tone: isRefund ? .kelp : .plum, width: 560,
      primary: SheetAction(saved == nil ? "Add charge" : "Save", enabled: canSave) { model.save(result) },
      destructive: saved == nil ? nil : SheetAction("Remove") { model.remove(charge: charge.id) }
    ) {
      if isRefund { refundNote }
      TextEntry("Merchant", text: $draft.name, prompt: "Where was it spent?")
        .accessibilityIdentifier("charge.name")
      HStack(alignment: .top, spacing: Space.m) {
        AmountField(
          "Amount", cents: $draft.amount, allowNegative: isRefund,
          hint: itemized ? "Locked while itemized." : isRefund ? "A refund is negative." : nil
        )
        .disabled(itemized).accessibilityIdentifier("charge.amount")
        ChoiceField("Card", selection: cardBinding, options: Card.allCases.map { (value: $0, title: $0.rawValue) })
          .disabled(itemized).accessibilityIdentifier("charge.card")
      }
      if !isRefund { pendingRow }
      if saved?.pending == true { releaseBlock }
      if !plan.isSolo { splitSection }
      ChoiceField(
        "Planned expense", selection: $draft.match, options: matchOptions,
        hint: matchHint
      )
      .accessibilityIdentifier("charge.match")
      preview
      if saved != nil { extras }
    }
    .accessibilityIdentifier("sheet.charge")
  }

  // MARK: Parts

  private var cardBinding: Binding<Card> {
    Binding(
      get: { draft.card },
      set: { card in
        guard card != draft.card else { return }
        draft.card = card
        draft.cardShare = plan.cardSplits[card]
        draft.overrideShare = nil
      })
  }

  @ViewBuilder private var refundNote: some View {
    Callout(
      refundOf.map { "Refund of \($0.name)" } ?? "Refund",
      message: refundOf == nil
        ? "No matching purchase was found, so the card rule decides who gets money back."
        : "It reverses \(abs(draft.amount).usd) of the \(refundOf!.amount.usd) purchase and keeps its split, so each person gets their part back.",
      tone: .kelp, icon: "arrow.uturn.backward.circle.fill")
  }

  @ViewBuilder private var pendingRow: some View {
    if plan.supportsPending(draft.card) {
      ToggleRow(
        "Pending hold",
        subtitle: "Counts now at this amount. When the final charge posts, the split carries over.",
        isOn: $draft.pending, tone: .sun
      )
      .accessibilityIdentifier("charge.pending")
    } else {
      HStack(spacing: Space.s) {
        Image(systemName: "eye.slash").foregroundStyle(Palette.ink2).accessibilityHidden(true)
        Text("\(draft.card.rawValue) does not report pending charges. This saves as posted.")
          .font(Typo.small).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
      }
      .well()
    }
  }

  @ViewBuilder private var splitSection: some View {
    let rule = plan.cardSplits[draft.card]
    VStack(alignment: .leading, spacing: Space.m) {
      HStack(alignment: .firstTextBaseline, spacing: Space.s) {
        Text("Split").font(.system(.footnote, design: .rounded).weight(.semibold)).foregroundStyle(Palette.ink2)
        if draft.autoSplit && !itemized {
          Chip("Auto-split", icon: "arrow.triangle.branch", tone: Palette.tone(for: draft.card))
        }
        Spacer(minLength: 0)
        if !itemized && draft.fixedWeights == nil && (draft.overrideShare != nil || draft.cardShare != rule) {
          LinkButton("Use the card default", icon: "arrow.uturn.backward", tone: .plum) {
            withAnimation(.snappy) {
              draft.cardShare = rule
              draft.overrideShare = nil
            }
          }
          .accessibilityIdentifier("charge.cardDefault")
        }
      }
      if itemized {
        VStack(alignment: .leading, spacing: Space.s) {
          Label("\(draft.items.count) receipt items, each with its own split", systemImage: "list.bullet.rectangle")
            .font(.system(.subheadline, design: .rounded).weight(.semibold)).foregroundStyle(Palette.ink)
          Text("Amount and card are locked while the charge is itemized.")
            .font(Typo.small).foregroundStyle(Palette.ink2)
          FlowRow(spacing: 8, lineSpacing: 8) {
            if saved != nil {
              Button("Edit items", systemImage: "doc.text.viewfinder") { handOffToReceipt() }
                .buttonStyle(.puffin(.secondary, compact: true))
            }
            Button("Remove itemization and use one split") { withAnimation(.snappy) { draft.items = [] } }
              .buttonStyle(.puffin(.quiet, compact: true)).accessibilityIdentifier("charge.unitemize")
          }
        }
        .well(.beak)
      } else if draft.fixedWeights != nil {
        Label(
          "Follows the split of \(refundOf?.name ?? "the original purchase"), so each person gets back their part.",
          systemImage: "arrow.uturn.backward"
        )
        .font(Typo.note).foregroundStyle(Tone.kelp.ink).fixedSize(horizontal: false, vertical: true)
        .well(.kelp)
      } else {
        SplitPicker(
          members: plan.members,
          split: Binding(get: { draft.defaultSplit }, set: { draft.overrideShare = $0 }))
        Text(
          rule.map { "\(draft.card.rawValue) rule · \($0.title(plan.members))" }
            ?? "\(draft.card.rawValue) has no card rule. Charges are yours unless you split them."
        )
        .font(Typo.small).foregroundStyle(Palette.ink3).fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  private var matchHint: String {
    guard let key = draft.match else { return "Unplanned charges come out of spending money." }
    guard let b = plan.activityBooking(for: key), draft.amount > 0 else {
      return "The plan's reserve is released, so this purchase is counted once."
    }
    let freed = b.amount - draft.amount
    let tail =
      freed > 0 ? " \(freed.usd) goes back to spending money."
      : freed < 0 ? " It runs \((-freed).usd) over the plan." : ""
    return "The \(b.amount.usd) plan is released, so this purchase counts once.\(tail)"
  }

  private var matchOptions: [(value: String?, title: String)] {
    var options: [(value: String?, title: String)] = [(nil, "Unplanned")]
    let originalKey = saved?.match
    if let key = originalKey {
      let b = plan.activityBooking(for: key)
      options.append((key, "Keep the original match" + (b.map { " · \($0.name) · \($0.date.brief)" } ?? "")))
    }
    for b in plan.bookings where b.amount > 0 {
      options.append((b.key, "\(b.name) · \(b.date.brief) · \(b.amount.usd)"))
    }
    if let current = draft.match, !options.contains(where: { $0.value == current }) {
      options.append((current, "Current match"))
    }
    return options
  }

  private var preview: some View {
    let c = result
    let amounts = c.allocations
    let total = amounts.values.reduce(0, +)
    return VStack(alignment: .leading, spacing: Space.s) {
      HStack {
        Overline("Who pays what")
        Spacer()
        if c.amount != 0 {
          let exact = total == c.amount
          Label(exact ? "Exact to the cent" : "Check the amounts", systemImage: exact ? "checkmark.seal" : "exclamationmark.triangle")
            .font(.caption.weight(.semibold)).foregroundStyle(exact ? Tone.kelp.ink : Tone.coral.ink)
        }
      }
      if c.amount == 0 {
        Text("Enter an amount to see each person's share.").font(Typo.note).foregroundStyle(Palette.ink2)
      } else if plan.isSolo || c.owed == 0 {
        HStack(alignment: .firstTextBaseline) {
          Text(c.amount < 0 ? "All back to you" : "All yours").font(Typo.note).foregroundStyle(Palette.ink2)
          Spacer()
          Money(c.amount, size: .title, tone: c.amount < 0 ? .kelp : nil)
        }
      } else {
        SplitBar(amounts: amounts, members: plan.members, height: 10)
      }
      if c.amount != 0 {
        Text(effect(c)).font(Typo.small).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
      }
    }
    .well(.sun, padding: Space.m + 2)
    .animation(.snappy, value: c.amount)
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("charge.preview")
  }

  private func effect(_ c: Charge) -> String {
    var text = c.amount < 0 ? "Your spending money gains \((-c.mine).usd)." : "\(c.mine.usd) counts toward your spending money."
    if c.owed > 0 { text += " \(c.owed.usd) goes on the shared tab." }
    if c.owed < 0 { text += " \((-c.owed).usd) comes off the shared tab." }
    if c.pending { text += " It counts now, while the hold is pending." }
    return text
  }

  @ViewBuilder private var extras: some View {
    if !itemized && draft.fixedWeights == nil && charge.amount > 0 {
      HStack(alignment: .top, spacing: Space.m) {
        IconTile("doc.text.viewfinder", tone: .beak, size: 32)
        VStack(alignment: .leading, spacing: 4) {
          Text("Itemize a receipt").font(.system(.subheadline, design: .rounded).weight(.semibold))
            .foregroundStyle(Palette.ink)
          Text("Split a mixed purchase line by line. Tax, tip and discounts are shared to the cent.")
            .font(Typo.small).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
          Button("Itemize", systemImage: "doc.text.viewfinder") { handOffToReceipt() }
            .buttonStyle(.puffin(.secondary, compact: true)).padding(.top, 2)
            .accessibilityIdentifier("charge.itemize")
        }
      }
      .well()
    }
  }

  private var releaseBlock: some View {
    HStack(alignment: .top, spacing: Space.m) {
      IconTile("hourglass.bottomhalf.filled", tone: .sun, size: 32)
      VStack(alignment: .leading, spacing: 4) {
        Text("Hold dropped off?").font(.system(.subheadline, design: .rounded).weight(.semibold))
          .foregroundStyle(Palette.ink)
        Text("Release it if it vanished without posting. Nothing stays counted, and a matched plan is reserved again.")
          .font(Typo.small).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
        Button("Release hold", systemImage: "arrow.uturn.left") {
          model.releaseHold(charge.id)
          dismiss()
        }
        .buttonStyle(.puffin(.secondary, compact: true, tone: .sun)).padding(.top, 2)
        .accessibilityIdentifier("charge.release")
      }
    }
    .well(.sun)
  }

  // Keep the edits, then open the receipt studio for this charge.
  private func handOffToReceipt() {
    if canSave { model.save(result) }
    model.present(.receipt(charge.id))
  }
}
