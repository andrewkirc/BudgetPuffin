import SwiftUI

// The root of the iPhone "Long view" tab: the shift from this week's spending
// to the horizon, with every long-view page one tap away.
struct LongViewHub: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    Page(.dusk) {
      PageHeader(eyebrow: "Zoom out", title: "The long view") { OwnerPicker() }
      HorizonHero()
      VStack(alignment: .leading, spacing: Space.s) {
        Overline("Explore", tone: .dusk)
        Destinations()
      }
      SettingsCard()
    }
    .accessibilityIdentifier("screen.longview")
  }
}

// MARK: Hero

private struct HorizonHero: View {
  @Environment(AppModel.self) private var model
  @Environment(\.deck) private var deck
  var body: some View {
    let s = model.statement
    let height: CGFloat = deck == .phone ? 350 : 300
    let shape = RoundedRectangle(cornerRadius: Radius.card + 4, style: .continuous)
    ZStack(alignment: .topLeading) {
      HubHorizon(sea: deck == .phone ? 0.76 : 0.68)
      VStack(alignment: .leading, spacing: Space.s) {
        Overline(
          "Net worth · \(model.owner.map { model.plan.name(of: $0) } ?? "Household")", tone: .dusk)
        Money(s.worth, size: .hero, tone: s.worth < 0 ? .coral : nil)
        Narrative(sentence(s), font: Typo.serif(deck == .phone ? .body : .title3, .medium))
          .frame(maxWidth: deck == .phone ? 330 : 520, alignment: .leading)
      }
      .padding(Space.l + 2)
    }
    .frame(maxWidth: .infinity, minHeight: height)
    .clipShape(shape)
    .overlay(shape.strokeBorder(Tone.dusk.fill.opacity(0.35)))
    .shadow(color: Palette.shadow.opacity(0.12), radius: 16, y: 8)
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("hub.networth")
  }
  private func sentence(_ s: Statement) -> [Narrative.Part] {
    var parts: [Narrative.Part] = [.t("Past this week's spending, ")]
    let goals = s.goals.count
    if goals > 0 && !s.goals.allSatisfy({ $0.gap == 0 }) {
      parts += [
        .f(model.worthGoalPace.usd, .dusk), .t(" a month reaches "),
        .f(goals == 1 ? "1 goal" : "\(goals) goals", .plum), .t(" in \(model.finances.goalMonths) months"),
      ]
    } else if goals > 0 {
      parts += [.t("every goal is "), .f("funded", .kelp)]
    } else {
      parts += [.t("no savings goals are set yet")]
    }
    let debts = model.worthDebts
    let results = debts.map { $0.payoff($0.payment + $0.extra) }
    if debts.isEmpty {
      parts += [.t(" and nothing is left to pay off.")]
    } else if results.allSatisfy({ $0 != nil }) {
      let months = results.compactMap { $0?.months }.max() ?? 0
      parts += [.t(" and the loans clear in "), .f(worthDuration(months), .dusk), .t(".")]
    } else {
      parts += [.t(" and one balance "), .f("needs a bigger payment", .coral), .t(".")]
    }
    return parts
  }
}

// Sky, a low sun and the sea line, drawn in shapes so it follows the theme.
private struct HubHorizon: View {
  var sea: CGFloat
  @Environment(\.colorScheme) private var scheme
  var body: some View {
    GeometryReader { geo in
      let w = geo.size.width
      let h = geo.size.height
      let line = h * sea
      let sun = min(150, h * (w < 520 ? 0.34 : 0.46))
      let sunX = w * (w < 520 ? 0.78 : 0.74)
      ZStack(alignment: .topLeading) {
        Palette.card
        LinearGradient(
          colors: [
            Tone.dusk.fill.opacity(scheme == .dark ? 0.30 : 0.16),
            Tone.plum.fill.opacity(scheme == .dark ? 0.26 : 0.18),
            Tone.sun.fill.opacity(scheme == .dark ? 0.30 : 0.42),
          ], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: sea))
        // The sun sits half below the sea line.
        Circle()
          .fill(
            RadialGradient(
              colors: [Tone.sun.fill, Tone.beak.fill.opacity(0.9)], center: .center,
              startRadius: 2, endRadius: sun * 0.6)
          )
          .frame(width: sun, height: sun)
          .shadow(color: Tone.sun.fill.opacity(0.5), radius: 24)
          .position(x: sunX, y: line)
        // A few clouds, soft and flat.
        Capsule().fill(scheme == .dark ? Tone.plum.fill.opacity(0.22) : Palette.card.opacity(0.55))
          .frame(width: w * 0.16, height: 10).position(x: sunX - sun * 0.55, y: line - sun * 0.22)
        Capsule().fill(scheme == .dark ? Tone.plum.fill.opacity(0.18) : Palette.card.opacity(0.45))
          .frame(width: w * 0.10, height: 8).position(x: sunX + sun * 0.5, y: line - sun * 0.36)
        // The sea.
        LinearGradient(
          colors: scheme == .dark
            ? [Tone.sea.fill.opacity(0.42), Tone.dusk.fill.opacity(0.30)]
            : [Tone.sea.fill.opacity(0.92), Tone.dusk.fill.opacity(0.95)], startPoint: .top,
          endPoint: .bottom
        )
        .background(Palette.card)
        .frame(width: w, height: h - line).offset(y: line)
        // The sun's reflection, broken by the swell.
        ForEach(0..<5) { i in
          let y = line + 10 + CGFloat(i) * 11
          Capsule().fill(Tone.sun.fill.opacity(0.75 - Double(i) * 0.13))
            .frame(width: sun * (0.8 - CGFloat(i) * 0.13), height: 3.5)
            .position(x: sunX + (i.isMultiple(of: 2) ? 4 : -4), y: y)
        }
        ForEach(0..<3) { i in
          WorthWave(amplitude: 2.5, waves: Double(w / 60) + Double(i))
            .stroke(Tone.sea.onFill.opacity(0.30 - Double(i) * 0.07), lineWidth: 1.4)
            .frame(width: w, height: 8)
            .offset(y: line + 18 + CGFloat(i) * 22)
        }
        // A puffin keeps watch from a rock on the horizon.
        Capsule().fill(scheme == .dark ? Palette.paperDeep : Tone.dusk.ink.opacity(0.85))
          .frame(width: 64, height: 18).position(x: w * 0.14 + 4, y: line + 4)
        Puffin(mood: .content, size: 44).position(x: w * 0.14, y: line - 18)
      }
    }
    .accessibilityHidden(true)
  }
}

// MARK: Destinations

private struct HubItem: Identifiable {
  let place: Place
  let tone: Tone
  let cents: Int?
  let text: String?
  let caption: String
  var id: Place { place }
}

private struct Destinations: View {
  @Environment(AppModel.self) private var model
  @Environment(\.deck) private var deck
  @Environment(\.pageWidth) private var width
  var body: some View {
    let items = self.items
    let columns = deck == .phone ? 2 : width > 1100 ? 4 : width > 640 ? 4 : 2
    let rows = stride(from: 0, to: items.count, by: columns).map {
      Array(items[$0..<min($0 + columns, items.count)])
    }
    Grid(horizontalSpacing: 12, verticalSpacing: 12) {
      ForEach(rows.indices, id: \.self) { r in
        GridRow {
          ForEach(rows[r]) { item in HubTile(item: item) }
        }
      }
    }
  }
  private var items: [HubItem] {
    let s = model.statement
    let f = model.finances
    let runway = f.safety(s, owner: model.owner).runway(benefits: false)
    let future = f.projection(owner: model.owner, rate: f.rate).last
    return [
      HubItem(place: .worth, tone: .dusk, cents: s.worth, text: nil, caption: "net worth"),
      s.goals.isEmpty
        ? HubItem(place: .goals, tone: .plum, cents: nil, text: "None yet", caption: "add a target")
        : s.goals.allSatisfy({ $0.gap == 0 })
          ? HubItem(place: .goals, tone: .kelp, cents: nil, text: "Funded", caption: "every goal")
          : HubItem(
            place: .goals, tone: .plum, cents: model.worthGoalPace, text: nil,
            caption: "a month for \(f.goalMonths) mo"),
      HubItem(place: .debt, tone: .dusk, cents: model.worthDebtTotal, text: nil, caption: "to pay off"),
      HubItem(
        place: .safety, tone: .plum, cents: nil, text: runwayText(runway),
        caption: runway == nil ? "add monthly bills" : "if income stops"),
      HubItem(place: .home, tone: .dusk, cents: s.property - s.mortgage, text: nil, caption: "home equity"),
      HubItem(
        place: .retire, tone: .plum, cents: nil, text: (future?.portfolio ?? 0).compact,
        caption: "projected by \(String(2026 + (future?.id ?? f.years)))"),
      HubItem(
        place: .events, tone: Place.events.tone, cents: nil,
        text: model.ledgers.count == 1 ? "1 ledger" : "\(model.ledgers.count) ledgers",
        caption: "trips and family"),
      HubItem(place: .guide, tone: .neutral, cents: nil, text: "Start here", caption: "every feature"),
    ]
  }
  private func runwayText(_ months: Double?) -> String {
    guard let months else { return "No bills" }
    if months >= 1200 { return "100+ yr" }
    return String(format: "%.1f mo", months)
  }
}

private struct HubTile: View {
  let item: HubItem
  @Environment(\.deck) private var deck
  var body: some View {
    let shape = RoundedRectangle(cornerRadius: Radius.card - 4, style: .continuous)
    NavigationLink(value: item.place) {
      VStack(alignment: .leading, spacing: Space.s) {
        HStack(alignment: .top) {
          IconTile(item.place.icon, tone: item.tone, size: deck == .phone ? 38 : 42)
          Spacer(minLength: 4)
          Image(systemName: "chevron.right").font(.caption.weight(.bold))
            .foregroundStyle(Palette.ink3).accessibilityHidden(true)
        }
        Text(item.place.title).font(Typo.cardTitle).foregroundStyle(Palette.ink)
          .lineLimit(1).minimumScaleFactor(0.85)
        VStack(alignment: .leading, spacing: 0) {
          Group {
            if let cents = item.cents {
              Money(cents, size: .title, tone: cents < 0 ? .coral : item.tone == .neutral ? nil : item.tone, weight: .bold)
            } else if let text = item.text {
              Text(text).font(Typo.round(.title3, .bold)).monospacedDigit()
                .foregroundStyle(item.tone == .neutral ? Palette.ink : item.tone.ink)
                .lineLimit(1).minimumScaleFactor(0.7)
            }
          }
          Text(item.caption).font(Typo.small).foregroundStyle(Palette.ink2).lineLimit(1)
            .minimumScaleFactor(0.85)
        }
        Text(item.place.blurb).font(Typo.small).foregroundStyle(Palette.ink3)
          .fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 0)
      }
      .padding(deck == .phone ? Space.m + 2 : Space.l)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .background(shape.fill(Palette.card))
      .overlay(alignment: .top) {
        shape.fill(
          LinearGradient(
            colors: [item.tone.fill.opacity(0.14), .clear], startPoint: .top, endPoint: .center)
        )
        .allowsHitTesting(false)
      }
      .overlay(shape.strokeBorder(Palette.line))
      .shadow(color: Palette.shadow.opacity(0.07), radius: 10, y: 4)
      .contentShape(shape)
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .combine)
    .accessibilityLabel(
      "\(item.place.title), \(item.cents?.usd ?? item.text ?? "") \(item.caption)")
    .accessibilityHint(item.place.blurb)
    .accessibilityIdentifier("hub.place.\(item.place.rawValue)")
  }
}

// MARK: Settings

private struct SettingsCard: View {
  @Environment(AppModel.self) private var model
  @Environment(\.pageWidth) private var width
  var body: some View {
    @Bindable var model = model
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader("Settings", subtitle: "This prototype keeps everything on this device.", icon: "gearshape.fill", tone: .neutral)
      VStack(alignment: .leading, spacing: Space.s) {
        Text("Appearance").font(.system(.footnote, design: .rounded).weight(.semibold))
          .foregroundStyle(Palette.ink2)
        LongViewSegments(
          label: "Appearance", selection: $model.appearance,
          options: Appearance.allCases.map { ($0, $0.rawValue) }, tone: .dusk
        )
        .accessibilityIdentifier("hub.appearance")
      }
      VStack(spacing: 0) {
        row(
          "Household", detail: model.plan.members.map(\.name).joined(separator: ", "),
          icon: "person.2.fill", tone: .sea, id: "hub.household"
        ) { model.present(.household) }
        Hairline()
        row(
          "Connect accounts",
          detail: model.plan.feed.linked ? "Sample accounts are connected" : "Not connected",
          icon: "link", tone: .dusk, id: "hub.connect", sim: true
        ) { model.present(.connect) }
        Hairline()
        row(
          "Reset demo", detail: "Back to December 18 with the sample household",
          icon: "arrow.counterclockwise", tone: .coral, id: "hub.reset"
        ) { model.present(.reset) }
      }
      .padding(.horizontal, Space.m)
      .background(RoundedRectangle(cornerRadius: Radius.inner + 2, style: .continuous).fill(Palette.well))
      HStack(alignment: .top, spacing: Space.s) {
        SimBadge(text: "Sample data")
        Text("Every name and amount is fictional. No bank, card or account is contacted.")
          .font(Typo.small).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
      }
    }
    .card()
  }
  private func row(
    _ title: String, detail: String, icon: String, tone: Tone, id: String, sim: Bool = false,
    action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      HStack(spacing: Space.m) {
        IconTile(icon, tone: tone, size: 34)
        VStack(alignment: .leading, spacing: 1) {
          Text(title).font(.system(.body, design: .rounded).weight(.semibold))
            .foregroundStyle(tone == .coral ? Tone.coral.ink : Palette.ink)
          Text(detail).font(Typo.small).foregroundStyle(Palette.ink2).lineLimit(2)
        }
        Spacer(minLength: 4)
        if sim { SimBadge() }
        Image(systemName: "chevron.right").font(.caption.weight(.bold))
          .foregroundStyle(Palette.ink3).accessibilityHidden(true)
      }
      .padding(.vertical, 10).frame(minHeight: 52).contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier(id)
  }
}
