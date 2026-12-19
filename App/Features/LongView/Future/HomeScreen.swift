import Charts
import SwiftUI

// Equity, the loan and the annual schedule, for the current home or a
// second-home scenario.
struct HomeScreen: View {
  @Environment(AppModel.self) private var model
  @Environment(\.deck) private var deck
  var body: some View {
    let home = model.futureHome.wrappedValue
    let rows = home.schedule
    Page(.dusk) {
      PageHeader(eyebrow: "Long view · Home", title: "Home", narrative: narrative(home, rows)) {
        if deck != .phone { HomeScopePicker().frame(width: 300) }
      }
      if deck == .phone { HomeScopePicker() }
      FutureSplit {
        HomeHeroCard()
        HomeExtraCard()
        HomeChartCard()
      } side: {
        HomeLoanCard()
        if !model.secondHome { HomeOwnerCard() }
      }
      HomeScheduleCard()
    }
    .accessibilityIdentifier("screen.home")
  }

  private func narrative(_ home: Home, _ rows: [Debt.Period]) -> [Narrative.Part] {
    let pct =
      home.value > 0
      ? String(format: "%.1f%%", 100 * Double(home.equity) / Double(home.value)) : "0%"
    var parts: [Narrative.Part]
    if model.secondHome {
      parts = [
        .t("If you bought the second home, equity would start at "),
        .f(home.equity.usd, home.equity < 0 ? .coral : .dusk), .t(" or "), .f(pct, .dusk), .t(". "),
      ]
    } else {
      parts = [
        .t("You own "), .f(home.equity.usd, home.equity < 0 ? .coral : .dusk), .t(" of this home, "),
        .f(pct, .dusk), .t(". "),
      ]
    }
    if home.loan.amount == 0 || rows.isEmpty {
      parts.append(.t("There is no loan left to pay."))
    } else {
      parts += [
        .t("At "), .f((home.payment + home.loan.extra).usd, .plum),
        .t(" a month it is paid off in "), .f(futureSpan(rows.count), .plum), .t("."),
      ]
    }
    return parts
  }
}

// MARK: Scope

private struct HomeScopePicker: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    @Bindable var model = model
    HStack(spacing: 4) {
      option("Current home", "house.fill", false)
      option("Second home", "building.2.fill", true)
    }
    .padding(4)
    .background(Capsule().fill(Palette.well))
    .overlay(Capsule().strokeBorder(Palette.line))
    .accessibilityElement(children: .contain).accessibilityLabel("Property")
    .accessibilityIdentifier("home.scope")
  }
  private func option(_ title: String, _ icon: String, _ second: Bool) -> some View {
    let on = model.secondHome == second
    return Button {
      withAnimation(.snappy) { model.secondHome = second }
    } label: {
      HStack(spacing: 6) {
        Image(systemName: icon).font(.caption.weight(.bold))
        Text(title).lineLimit(1).minimumScaleFactor(0.8)
      }
      .font(.system(.subheadline, design: .rounded).weight(.semibold))
      .foregroundStyle(on ? Tone.dusk.onFill : Palette.ink2)
      .frame(maxWidth: .infinity, minHeight: FieldMetrics.height - 4)
      .background(Capsule().fill(on ? Tone.dusk.fill : .clear))
      .contentShape(Capsule())
    }
    .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    .accessibilityIdentifier(second ? "home.second" : "home.current")
  }
}

// MARK: Hero

private struct HomeHeroCard: View {
  @Environment(AppModel.self) private var model
  @Environment(\.deck) private var deck
  var body: some View {
    let home = model.futureHome.wrappedValue
    let rows = home.schedule
    let interest = rows.reduce(0) { $0 + $1.interest }
    let pct =
      home.value > 0
      ? String(format: "%.1f%% owned", 100 * Double(home.equity) / Double(home.value))
      : "No market value"
    VStack(alignment: .leading, spacing: Space.l) {
      HStack(alignment: .top) {
        VStack(alignment: .leading, spacing: 2) {
          Overline("Equity today · \(model.secondHome ? "second home" : "current home")", tone: .dusk)
          Money(home.equity, size: .hero, tone: home.equity < 0 ? .coral : nil)
            .accessibilityIdentifier("home.equity")
          Text(pct).font(Typo.round(.subheadline)).foregroundStyle(Tone.dusk.ink)
        }
        Spacer(minLength: Space.s)
        Image(systemName: model.secondHome ? "building.2.fill" : "house.fill")
          .font(.system(size: deck == .phone ? 40 : 54, weight: .semibold))
          .foregroundStyle(Tone.plum.fill.opacity(0.55)).accessibilityHidden(true)
      }
      MeterBar(
        parts: [
          .init("Equity", max(0, home.equity), .dusk),
          .init("Loan left", home.loan.amount, .plum, faint: true),
        ], height: 14)
      HStack(alignment: .top, spacing: 10) {
        HomeFigure(
          title: "Monthly payment", cents: home.payment + (home.loan.amount > 0 ? home.loan.extra : 0),
          note: home.loan.extra > 0 ? "Includes extra" : "Principal and interest",
          id: "home.payment")
        HomeFigure(
          title: "Total interest", cents: interest, note: "Over the loan", id: "home.interest")
        HomeFigure(
          title: "Payments left", count: rows.count, note: futureSpan(rows.count), id: "home.count")
      }
    }
    .padding(Space.l + 2)
    .background {
      let shape = RoundedRectangle(cornerRadius: Radius.card + 4, style: .continuous)
      shape.fill(Palette.card)
        .overlay(
          shape.fill(
            LinearGradient(
              colors: [Tone.dusk.fill.opacity(0.26), Tone.plum.fill.opacity(0.10), .clear],
              startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .clipShape(shape)
        .overlay(shape.strokeBorder(Tone.dusk.fill.opacity(0.35)))
        .shadow(color: Palette.shadow.opacity(0.10), radius: 16, y: 8)
    }
    .accessibilityIdentifier("home.hero")
  }
}

private struct HomeFigure: View {
  let title: String
  var cents: Int?
  var count: Int?
  let note: String
  let id: String
  @Environment(\.pageWidth) private var width
  var body: some View {
    let narrow = width < 520
    let shape = RoundedRectangle(cornerRadius: Radius.inner + 2, style: .continuous)
    VStack(alignment: .leading, spacing: 2) {
      Text(title).font(.system(narrow ? .footnote : .subheadline, design: .rounded).weight(.semibold))
        .foregroundStyle(Palette.ink).lineLimit(1).minimumScaleFactor(0.75)
      if let cents {
        Money(cents, size: narrow ? .small : .title, weight: .bold)
      } else if let count {
        Text("\(count)").font(Typo.round(narrow ? .footnote : .title3, .bold)).monospacedDigit()
          .foregroundStyle(Palette.ink)
      }
      Text(note).font(narrow ? .caption : Typo.small).foregroundStyle(Palette.ink2).lineLimit(2)
        .minimumScaleFactor(0.8)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, narrow ? 10 : 14).padding(.vertical, narrow ? 9 : 11)
    .background(shape.fill(Palette.raised.opacity(0.85)))
    .overlay(shape.strokeBorder(Palette.line))
    .accessibilityElement(children: .combine)
    .accessibilityLabel(
      "\(title), \(cents.map(\.usd) ?? "\(count ?? 0) payments"), \(note)")
    .accessibilityIdentifier(id)
  }
}

// MARK: Extra payment

private struct HomeExtraCard: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    let binding = model.futureHome
    let home = binding.wrappedValue
    let rows = home.schedule
    let base = home.loan.schedule(home.payment, term: home.months)
    let interest = rows.reduce(0) { $0 + $1.interest }
    let saved = base.reduce(0) { $0 + $1.interest } - interest
    let months = base.count - rows.count
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader(
        "What extra payments save", subtitle: "Try an amount on top of the regular payment.",
        icon: "arrow.down.right.circle.fill", tone: .kelp)
      FlowRow(spacing: 8, lineSpacing: 8) {
        ForEach([0, 10000, 25000, 50000], id: \.self) { amount in
          Button(amount == 0 ? "None" : "+" + amount.usd.replacingOccurrences(of: ".00", with: "")) {
            withAnimation(.snappy) { binding.wrappedValue.loan.extra = amount }
          }
          .buttonStyle(
            .puffin(home.loan.extra == amount ? .primary : .secondary, compact: true, tone: .dusk)
          )
          .accessibilityLabel(amount == 0 ? "No extra payment" : "Extra \(amount.usd) a month")
          .accessibilityAddTraits(home.loan.extra == amount ? .isSelected : [])
          .accessibilityIdentifier("home.extra.\(amount / 100)")
        }
      }
      if home.loan.extra > 0 && months >= 0 && home.loan.amount > 0 {
        HStack(spacing: Space.m) {
          IconTile("leaf.fill", tone: .kelp, size: 38)
          VStack(alignment: .leading, spacing: 2) {
            Text("Saves \(futureSpan(max(0, months))) and \(max(0, saved).usd) in interest.")
              .font(Typo.round(.body)).foregroundStyle(Palette.ink)
              .fixedSize(horizontal: false, vertical: true)
            Text("\(home.loan.extra.usd) extra each month, paid off \(rows.count) payments from now.")
              .font(Typo.small).foregroundStyle(Palette.ink2)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
        .well(.kelp)
        .accessibilityElement(children: .combine).accessibilityIdentifier("home.savings")
      } else {
        Text("No extra payment yet. Even a small amount shortens the loan and cuts interest.")
          .font(Typo.small).foregroundStyle(Palette.ink2)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .card()
  }
}

// MARK: Chart

private struct HomeChartCard: View {
  @Environment(AppModel.self) private var model
  @State private var picked: Int?
  private struct Point: Identifiable {
    let id: Int
    let equity: Int
    let loan: Int
    let value: Int
  }
  var body: some View {
    let home = model.futureHome.wrappedValue
    let rows = home.schedule
    let term = max(1, (home.months + 11) / 12)
    let points = (0...term).map { year -> Point in
      let equity = home.equity(at: year, schedule: rows)
      let value = home.projectedValue(year)
      return Point(id: year, equity: equity, loan: value - equity, value: value)
    }
    let chosen = picked.flatMap { year in points.first { $0.id == min(max(year, 0), term) } }
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader(
        "Equity over time", subtitle: "Years from today. Touch or hover to read a year.",
        icon: "chart.line.uptrend.xyaxis", tone: .dusk)
      Chart {
        ForEach(points) { point in
          AreaMark(
            x: .value("Year", point.id), yStart: .value("Zero", 0),
            yEnd: .value("Equity", Double(point.equity) / 100)
          )
          .foregroundStyle(
            LinearGradient(
              colors: [Tone.dusk.fill.opacity(0.4), Tone.dusk.fill.opacity(0.05)], startPoint: .top,
              endPoint: .bottom))
          LineMark(
            x: .value("Year", point.id), y: .value("Equity", Double(point.equity) / 100),
            series: .value("Line", "equity")
          )
          .foregroundStyle(Tone.dusk.fill)
          .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
          LineMark(
            x: .value("Year", point.id), y: .value("Loan left", Double(point.loan) / 100),
            series: .value("Line", "loan")
          )
          .foregroundStyle(Tone.plum.fill)
          .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, dash: [6, 4]))
          LineMark(
            x: .value("Year", point.id), y: .value("Home value", Double(point.value) / 100),
            series: .value("Line", "value")
          )
          .foregroundStyle(Palette.ink3)
          .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [1, 4]))
        }
        if let chosen {
          RuleMark(x: .value("Year", chosen.id)).foregroundStyle(Palette.ink2)
            .lineStyle(StrokeStyle(lineWidth: 1))
            .annotation(
              position: .top, alignment: .center, spacing: 4,
              overflowResolution: .init(x: .fit(to: .chart), y: .disabled)
            ) {
              FutureFlag(
                title: "Year \(chosen.id) · \(futureYear(chosen.id))",
                lines: [
                  ("Equity", chosen.equity.usd, .dusk), ("Loan left", chosen.loan.usd, .plum),
                  ("Value", chosen.value.usd, .neutral),
                ])
            }
          PointMark(x: .value("Year", chosen.id), y: .value("Equity", Double(chosen.equity) / 100))
            .symbolSize(60).foregroundStyle(Palette.ink)
        }
      }
      .chartLegend(.hidden)
      .chartXScale(domain: 0...term)
      .chartYAxis {
        AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
          AxisGridLine().foregroundStyle(Palette.line.opacity(0.7))
          AxisValueLabel {
            if let n = value.as(Double.self) {
              Text(Int(n * 100).compact).font(.system(.caption2, design: .rounded))
                .foregroundStyle(Palette.ink2)
            }
          }
        }
      }
      .chartXAxis {
        AxisMarks(values: .automatic(desiredCount: 6)) { _ in
          AxisGridLine().foregroundStyle(Palette.line.opacity(0.5))
          AxisValueLabel().font(.system(.caption2, design: .rounded)).foregroundStyle(Palette.ink2)
        }
      }
      .chartXSelection(value: $picked)
      .frame(height: 210)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("Equity over time chart")
      .accessibilityValue(summary(points, term))
      .accessibilityIdentifier("home.chart")
      FutureLegend(entries: [
        .init(label: "Equity", color: Tone.dusk.fill, width: 3),
        .init(label: "Loan left", color: Tone.plum.fill, dash: [6, 4], width: 2),
        .init(label: "Home value", color: Palette.ink3, dash: [1, 4], width: 1.5),
      ])
      Text(
        "Payment totals use the actual months left, including a short final year. Taxes and insurance are excluded."
      )
      .font(Typo.small).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
    }
    .card()
  }
  private func summary(_ points: [Point], _ term: Int) -> String {
    guard let first = points.first, let last = points.last else { return "" }
    return
      "Equity grows from \(first.equity.usd) today to \(last.equity.usd) in year \(term), when the loan is paid off."
  }
}

// MARK: Schedule

private struct HomeScheduleCard: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    let home = model.futureHome.wrappedValue
    let rows = home.schedule
    let term = max(1, (home.months + 11) / 12)
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader(
        "Year by year", subtitle: "Principal, interest, what is left on the loan and equity.",
        icon: "tablecells", tone: .dusk)
      FutureTable(
        headers: ["Year", "Months", "Principal", "Interest", "Loan left", "Equity"],
        rows: (1...term).map { year in
          let slice = rows.dropFirst((year - 1) * 12).prefix(12)
          return FutureTable.Row(
            id: year, title: "Year \(year)",
            values: [
              "\(slice.count)", slice.reduce(0) { $0 + $1.principal }.usd,
              slice.reduce(0) { $0 + $1.interest }.usd, (slice.last?.left ?? 0).usd,
              home.equity(at: year, schedule: rows).usd,
            ], keep: year <= 4 || year == term)
        }, headline: 4, unit: "years", identifier: "home.table")
    }
    .card()
  }
}

// MARK: Inputs

private struct HomeLoanCard: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    let binding = model.futureHome
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader(
        model.secondHome ? "Second-home scenario" : "Loan and value",
        subtitle: model.secondHome
          ? "A purchase scenario. It stays out of net worth and retirement."
          : "The current home feeds Net worth and Retirement.",
        icon: "slider.horizontal.3", tone: .dusk)
      VStack(alignment: .leading, spacing: Space.m) {
        FuturePair {
          NumberField(
            "Property value", value: binding.value, places: 2, prefix: "$")
            .accessibilityIdentifier("home.value")
        } _: {
          NumberField(
            "Loan remaining", value: binding.loan.amount, places: 2, prefix: "$")
            .accessibilityIdentifier("home.loan")
        }
        FutureDial(
          "Annual rate", value: binding.loan.apr, places: 2, range: 0...5000, slide: 0...1200,
          suffix: "%", id: "home.rate")
        NumberField("Term in months (1–600)", value: binding.months, places: 0, range: 1...600)
          .accessibilityIdentifier("home.term")
        FutureDial(
          "Extra per month", value: binding.loan.extra, places: 2, slide: 0...100_000,
          prefix: "$", id: "home.extra")
        FutureDial(
          "Appreciation per year", value: binding.appreciation, places: 2, range: -2000...2000,
          slide: -500...1000, suffix: "%", id: "home.appreciation")
      }
      .id(model.secondHome)
      Text(
        model.secondHome
          ? "This purchase scenario stays out of current net worth and retirement."
          : "The payment uses the current principal and the months left. Taxes and insurance are excluded."
      )
      .font(Typo.small).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
      .well(model.secondHome ? .plum : nil)
    }
    .card()
    .accessibilityIdentifier("home.inputs")
  }
}

private struct HomeOwnerCard: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    @Bindable var model = model
    let first = model.plan.members.first { $0.id == Member.owner }
    let others = model.plan.members.filter { $0.id != Member.owner }
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader(
        "Who owns it", subtitle: "Ownership also divides the prepaid home bill.",
        icon: "person.2.fill", tone: .plum)
      if let partner = model.finances.coOwner {
        FutureDial(
          "Share for \(first?.name ?? "You")", value: $model.finances.ownership, places: 0,
          range: 0...100, slide: 0...100, suffix: "%", tone: .plum, id: "home.ownership")
        ChoiceField(
          "Other \(100 - model.finances.ownership)%",
          selection: Binding(get: { partner }, set: { model.finances.coOwner = $0 }),
          options: others.map { (value: $0.id, title: $0.name) }
        )
        .accessibilityIdentifier("home.coOwner")
        SplitBar(
          amounts: [
            Member.owner: model.finances.ownership, partner: 100 - model.finances.ownership,
          ], members: model.plan.members, legend: false
        )
        .accessibilityHidden(true)
        Text(
          "\(first?.name ?? "You") \(model.finances.ownership)% · \(model.plan.name(of: partner)) \(100 - model.finances.ownership)%"
        )
        .font(Typo.small).foregroundStyle(Palette.ink2).monospacedDigit()
      } else {
        HStack(spacing: Space.m) {
          if let first { Avatar(first, size: 32) }
          Text("\(first?.name ?? "You") own the whole home. Add a household member to share it.")
            .font(Typo.note).foregroundStyle(Palette.ink2)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
    }
    .card()
    .accessibilityIdentifier("home.owners")
  }
}
