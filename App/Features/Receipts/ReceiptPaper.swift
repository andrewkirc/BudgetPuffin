import SwiftUI

// A strip of receipt paper with torn zigzag edges at the top and bottom.
struct ReceiptTornEdge: Shape {
  var tooth: CGFloat = 14
  var depth: CGFloat = 6
  func path(in r: CGRect) -> Path {
    var p = Path()
    let n = max(2, Int((r.width / tooth).rounded()))
    let w = r.width / CGFloat(n)
    p.move(to: CGPoint(x: r.minX, y: r.minY + depth))
    for i in 0..<n {
      p.addLine(to: CGPoint(x: r.minX + w * (CGFloat(i) + 0.5), y: r.minY))
      p.addLine(to: CGPoint(x: r.minX + w * CGFloat(i + 1), y: r.minY + depth))
    }
    p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - depth))
    for i in (0..<n).reversed() {
      p.addLine(to: CGPoint(x: r.minX + w * (CGFloat(i) + 0.5), y: r.maxY))
      p.addLine(to: CGPoint(x: r.minX + w * CGFloat(i), y: r.maxY - depth))
    }
    p.closeSubpath()
    return p
  }
}

enum ReceiptFocus: Hashable {
  case merchant
  case name(UUID)
  case price(UUID)
}

// The itemized receipt: merchant, every line with its owner, and the totals
// that must agree before the charge can be saved.
struct ReceiptPaper: View {
  @Bindable var session: ReceiptSession
  // Lines scroll inside the paper on the Mac, where the dialog has a fixed height.
  var scrolls = false
  var wide = true
  @FocusState private var focus: ReceiptFocus?
  @Environment(\.deck) private var deck
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  private var mono: Font { .system(.body, design: .monospaced) }
  var body: some View {
    let solo = session.members.count < 2
    VStack(spacing: 0) {
      header.padding(.top, scrolls ? 16 : 22).padding(.horizontal, 18)
      dashed.padding(.horizontal, 14).padding(.vertical, scrolls ? 7 : 10)
      if wide && !session.lines.isEmpty {
        columnLabels(solo).padding(.horizontal, 14).padding(.bottom, 4)
      }
      if scrolls {
        ScrollViewReader { proxy in
          ScrollView {
            lineStack(solo).padding(.horizontal, 10)
          }
          .scrollIndicators(.automatic)
          .onChange(of: session.lastAdded) { _, id in
            if let id { withAnimation(.snappy) { proxy.scrollTo(id, anchor: .bottom) } }
          }
        }
        .frame(maxHeight: .infinity)
      } else {
        lineStack(solo).padding(.horizontal, 10)
      }
      dashed.padding(.horizontal, 14).padding(.vertical, scrolls ? 7 : 10)
      ReceiptTotals(session: session).padding(.horizontal, 18).padding(.bottom, scrolls ? 18 : 24)
    }
    .background {
      ReceiptTornEdge().fill(Palette.raised)
        .shadow(color: Palette.shadow.opacity(0.16), radius: 10, y: 5)
      ReceiptTornEdge().stroke(Palette.line, lineWidth: 0.5)
    }
    .onChange(of: session.lastAdded) { _, id in
      if let id { focus = .name(id) }
    }
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Receipt")
  }

  private var dashed: some View {
    Line().stroke(Palette.ink3.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
      .frame(height: 1).accessibilityHidden(true)
  }

  private var header: some View {
    VStack(spacing: 4) {
      TextField(
        "Merchant", text: $session.draft.name,
        prompt: Text("Merchant").foregroundStyle(Palette.ink3)
      )
      .textFieldStyle(.plain).multilineTextAlignment(.center)
      .font(.system(.title3, design: .monospaced).weight(.bold)).foregroundStyle(Palette.ink)
      .focused($focus, equals: .merchant)
      .padding(.vertical, 4)
      .background(alignment: .bottom) {
        if session.nameMissing && !session.lines.isEmpty {
          Rectangle().fill(Tone.coral.fill).frame(height: 1.5)
        }
      }
      .accessibilityLabel("Merchant")
      .accessibilityIdentifier("receipt.merchant")
      Text("\(session.draft.card.rawValue.uppercased()) · \(session.draft.date.monthDay.uppercased())")
        .font(.system(.caption, design: .monospaced)).foregroundStyle(Palette.ink2)
        .lineLimit(1).minimumScaleFactor(0.7)
    }
  }

  private func columnLabels(_ solo: Bool) -> some View {
    HStack(spacing: 8) {
      Text("ITEM").frame(maxWidth: .infinity, alignment: .leading).padding(.leading, dragOn ? 40 : 18)
      Text("AMOUNT").frame(width: priceWidth, alignment: .trailing)
      if !solo { Text("SHARED WITH").frame(width: assignWidth, alignment: .leading) }
      Spacer().frame(width: removeWidth)
    }
    .font(.system(.caption2, design: .monospaced).weight(.semibold)).foregroundStyle(Palette.ink3)
    .accessibilityHidden(true)
  }

  private var dragOn: Bool { deck != .phone && session.members.count > 1 }
  private var priceWidth: CGFloat { deck == .desk ? 80 : 104 }
  private var assignWidth: CGFloat { deck == .desk ? 156 : 196 }
  private var removeWidth: CGFloat { deck == .desk ? 26 : 44 }

  @ViewBuilder private func lineStack(_ solo: Bool) -> some View {
    VStack(spacing: wide ? 2 : 6) {
      ForEach(Array(session.lines.enumerated()), id: \.element.id) { index, line in
        lineRow(index, session.binding(line), solo).id(line.id)
          .transition(
            reduceMotion ? .opacity : .asymmetric(
              insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
      }
      if session.lines.isEmpty {
        VStack(spacing: 6) {
          Image(systemName: "list.bullet.rectangle").font(.title2).foregroundStyle(Palette.ink3)
          Text("No lines yet").font(.system(.callout, design: .monospaced).weight(.semibold))
            .foregroundStyle(Palette.ink2)
          Text("Scan a receipt, or add the lines by hand.").font(Typo.small)
            .foregroundStyle(Palette.ink2).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 26)
      }
    }
    .animation(reduceMotion ? nil : .snappy, value: session.lines.map(\.id))
  }

  @ViewBuilder private func lineRow(_ index: Int, _ line: Binding<ReceiptLine>, _ solo: Bool)
    -> some View
  {
    let value = line.wrappedValue
    let number = index + 1
    let bad = !value.isValid
    let nameField = TextField(
      "Item \(number)", text: line.name,
      prompt: Text("Item").foregroundStyle(Palette.ink3)
    )
    .textFieldStyle(.plain).font(mono).foregroundStyle(Palette.ink)
    .focused($focus, equals: .name(value.id))
    .accessibilityLabel("Line \(number) description")
    .accessibilityIdentifier("receipt.item.\(index).name")
    let priceField = TextField(
      "Line \(number) amount", text: line.price,
      prompt: Text("0.00").foregroundStyle(Palette.ink3)
    )
    .textFieldStyle(.plain).font(mono).monospacedDigit().multilineTextAlignment(.trailing)
    .foregroundStyle((value.cents ?? 0) < 0 ? Tone.kelp.ink : Palette.ink)
    .focused($focus, equals: .price(value.id))
    #if os(iOS)
      .keyboardType(.numbersAndPunctuation)
    #endif
    .accessibilityLabel("Line \(number) amount")
    .accessibilityIdentifier("receipt.item.\(index).price")
    let assign = ReceiptAssignMenu(
      label: "Line \(number)", members: session.members, original: session.draft.defaultSplit,
      split: value.split, compact: !wide
    ) { session.assign(value.id, $0) }
    .accessibilityIdentifier("receipt.item.\(index).assign")
    let remove = Button {
      withAnimation(reduceMotion ? nil : .snappy) { session.remove(value.id) }
    } label: {
      Image(systemName: "minus.circle").font(.body.weight(.semibold)).foregroundStyle(Palette.ink3)
        .frame(width: removeWidth, height: deck == .desk ? 26 : 44).contentShape(Rectangle())
    }
    .buttonStyle(.plain).accessibilityLabel("Remove line \(number)")
    .accessibilityIdentifier("receipt.item.\(index).remove")
    #if os(macOS)
      .help("Remove line")
    #endif

    Group {
      if wide {
        HStack(spacing: 8) {
          if dragOn { grip(value) }
          ownerBar(value.split)
          nameField.frame(maxWidth: .infinity)
          if bad { flag }
          priceField.frame(width: priceWidth)
          if !solo { assign.frame(width: assignWidth) }
          remove
        }
        .frame(minHeight: deck == .desk ? 34 : 52)
      } else if solo {
        HStack(spacing: 8) {
          ownerBar(value.split)
          nameField.frame(maxWidth: .infinity)
          if bad { flag }
          priceField.frame(width: 96)
          remove
        }
        .frame(minHeight: 48)
      } else {
        VStack(alignment: .leading, spacing: 6) {
          HStack(spacing: 8) {
            ownerBar(value.split)
            nameField.frame(maxWidth: .infinity)
            if bad { flag }
            priceField.frame(width: 96)
          }
          .frame(minHeight: 44)
          HStack(spacing: 8) {
            if dragOn { grip(value) }
            if !solo { assign }
            Spacer(minLength: 0)
            remove
          }
          .padding(.leading, dragOn ? 0 : 12)
        }
        .padding(.vertical, 6)
      }
    }
    .padding(.horizontal, 6)
    .background(
      RoundedRectangle(cornerRadius: 8, style: .continuous)
        .fill(bad ? Tone.coral.wash : focusedLine(value.id) ? Tone.sun.wash : .clear)
    )
    .overlay(alignment: .bottom) {
      if !wide { Hairline().opacity(0.6) }
    }
  }

  private func focusedLine(_ id: UUID) -> Bool {
    focus == .name(id) || focus == .price(id)
  }

  private var flag: some View {
    Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Tone.coral.ink)
      .accessibilityLabel("Needs a description and a non-zero amount")
  }

  // A thin ribbon in the owner's colors, so the receipt reads at a glance.
  private func ownerBar(_ split: ItemSplit) -> some View {
    let people = split.receiptPeople(session.draft.defaultSplit, session.members)
    return VStack(spacing: 1) {
      if split == .proportional {
        Capsule().strokeBorder(Tone.sun.fill, style: StrokeStyle(lineWidth: 1.5, dash: [2, 2]))
      } else {
        ForEach(people) { Capsule().fill($0.tone.fill) }
      }
    }
    .frame(width: 4).frame(minHeight: 22).padding(.vertical, 4)
    .accessibilityHidden(true)
  }

  private func grip(_ line: ReceiptLine) -> some View {
    Image(systemName: "line.3.horizontal").font(.callout.weight(.semibold))
      .foregroundStyle(Palette.ink3)
      .frame(width: 24, height: deck == .desk ? 26 : 44).contentShape(Rectangle())
      .draggable(line.id.uuidString) {
        HStack(spacing: 8) {
          Image(systemName: "doc.plaintext")
          Text(line.name.isEmpty ? "Line" : line.name).lineLimit(1)
          Text((line.cents ?? 0).usd).monospacedDigit()
        }
        .font(.system(.callout, design: .monospaced).weight(.semibold))
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(Capsule().fill(Palette.raised))
        .overlay(Capsule().strokeBorder(Tone.beak.fill.opacity(0.5)))
      }
      .accessibilityHidden(true)
      #if os(macOS)
        .help("Drag onto a person")
      #endif
  }

  private struct Line: Shape {
    func path(in rect: CGRect) -> Path {
      var p = Path()
      p.move(to: CGPoint(x: rect.minX, y: rect.midY))
      p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
      return p
    }
  }
}

// Items against the charge, the result and the stamp.
struct ReceiptTotals: View {
  @Bindable var session: ReceiptSession
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  var body: some View {
    let state = session.balance
    let balanced = state == .balanced
    VStack(alignment: .leading, spacing: 8) {
      row("ITEMS", session.sum)
      row("CHARGE", session.charge.amount, strong: true)
      status(state)
    }
    .overlay(alignment: .top) {
      if balanced {
        ReceiptStamp().offset(x: -6, y: 0)
          .transition(
            reduceMotion ? .opacity : .scale(scale: 2.2).combined(with: .opacity))
      }
    }
    .animation(reduceMotion ? nil : .spring(duration: 0.4, bounce: 0.45), value: balanced)
    .sensoryFeedback(.success, trigger: balanced) { _, now in now }
  }
  private func row(_ label: String, _ cents: Int, strong: Bool = false) -> some View {
    HStack(alignment: .firstTextBaseline) {
      Text(label).font(.system(.callout, design: .monospaced).weight(strong ? .bold : .regular))
        .foregroundStyle(strong ? Palette.ink : Palette.ink2)
      Spacer(minLength: 8)
      Text((cents < 0 ? "−" : "") + abs(cents).usd)
        .font(.system(strong ? .title3 : .callout, design: .monospaced).weight(strong ? .bold : .regular))
        .monospacedDigit().foregroundStyle(strong ? Palette.ink : Palette.ink2)
        .contentTransition(.numericText(value: Double(cents)))
        .animation(.snappy, value: cents)
    }
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier(strong ? "receipt.chargeTotal" : "receipt.itemsTotal")
  }
  @ViewBuilder private func status(_ state: ReceiptBalance) -> some View {
    switch state {
    case .empty:
      if session.charge.amount > 0 {
        note(
          "text.viewfinder", .neutral,
          "Scan the receipt or add lines that come to \(session.charge.amount.usd).")
      }
    case .invalid:
      note(
        "exclamationmark.circle.fill", .coral,
        "Each line needs a description and an amount. Enter discounts as negative amounts.")
    case .off(let diff):
      VStack(alignment: .leading, spacing: 8) {
        note(
          "exclamationmark.triangle.fill", .coral,
          diff > 0
            ? "\(diff.usd) of the charge is not on a line yet."
            : "The lines come to \((-diff).usd) more than the charge.")
        if session.target == nil && session.sum > 0 {
          Button("Use item total · \(session.sum.usd)") { session.useItemTotal() }
            .buttonStyle(.puffin(.secondary, compact: true))
            .accessibilityIdentifier("receipt.useItemTotal")
        }
      }
    case .negative:
      note(
        "exclamationmark.triangle.fill", .coral,
        "A discount is larger than someone’s share. Move it to a person with more items.")
    case .balanced:
      note(
        "checkmark.seal.fill", .kelp,
        session.members.count > 1
          ? "Every cent has an owner. Tax and tip follow each person’s items."
          : "Every cent is accounted for.")
    }
  }
  private func note(_ icon: String, _ tone: Tone, _ text: String) -> some View {
    Label {
      Text(text).fixedSize(horizontal: false, vertical: true)
    } icon: {
      Image(systemName: icon).foregroundStyle(tone.ink)
    }
    .font(Typo.small.weight(.medium)).foregroundStyle(tone == .neutral ? Palette.ink2 : tone.ink)
    .accessibilityIdentifier("receipt.status")
  }
}

// The rubber stamp that lands when the receipt adds up.
private struct ReceiptStamp: View {
  var body: some View {
    VStack(spacing: 0) {
      Text("BALANCED").font(.system(.callout, design: .rounded).weight(.heavy)).tracking(1.6)
      Text("TO THE CENT").font(.system(.caption2, design: .rounded).weight(.bold)).tracking(1)
    }
    .foregroundStyle(Tone.kelp.ink)
    .padding(.horizontal, 10).padding(.vertical, 6)
    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Tone.kelp.ink.opacity(0.85), lineWidth: 2))
    .padding(3)
    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Tone.kelp.ink.opacity(0.35), lineWidth: 1))
    .background(RoundedRectangle(cornerRadius: 8).fill(Tone.kelp.wash))
    .rotationEffect(.degrees(-9))
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Balanced to the cent")
    .accessibilityIdentifier("receipt.stamp")
  }
}
