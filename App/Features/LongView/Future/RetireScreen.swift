import Charts
import SwiftUI

// Two retirement futures side by side, with the home's equity beside them.
struct RetirementScreen: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    let finances = model.finances
    let main = finances.projection(owner: model.owner, rate: finances.rate)
    let last = main[finances.years]
    Page(.dusk) {
      PageHeader(
        eyebrow: "Long view · Retirement", title: "Retirement", narrative: narrative(last)
      ) {
        OwnerPicker()
      }
      FutureSplit {
        RetireHeroCard()
        RetireWarnings()
        RetireChartCard()
        RetireHomeCard()
        RetireAssumptions()
      } side: {
        RetireReturnsCard()
        RetirePeopleCard()
        RetireEventCard()
      }
      RetireTableCard()
    }
    .accessibilityIdentifier("screen.retire")
  }
  private func narrative(_ last: FuturePoint) -> [Narrative.Part] {
    [
      .t("By "), .f(String(futureYear(last.id)), .dusk), .t(" the portfolio could reach "),
      .f(last.portfolio.usd, .dusk), .t(", about "), .f(last.real.usd, .plum),
      .t(" in today’s dollars."),
    ]
  }
}

// MARK: Hero

private struct RetireHeroCard: View {
  @Environment(AppModel.self) private var model
  @Environment(\.deck) private var deck
  var body: some View {
    let f = model.finances
    let main = f.projection(owner: model.owner, rate: f.rate)
    let alt = f.projection(owner: model.owner, rate: f.alternative)
    let last = main[f.years]
    VStack(alignment: .leading, spacing: Space.l) {
      HStack(alignment: .top) {
        VStack(alignment: .leading, spacing: 2) {
          Overline("Portfolio in \(futureYear(last.id)) · base", tone: .dusk)
          Money(last.portfolio, size: .hero, tone: last.portfolio < 0 ? .coral : nil)
            .accessibilityIdentifier("retire.base")
          Text("At \(decimalText(f.rate))% a year, \(f.years) \(f.years == 1 ? "year" : "years") from now.")
            .font(Typo.note).foregroundStyle(Palette.ink2)
        }
        Spacer(minLength: Space.s)
        Puffin(mood: last.portfolio < 0 ? .alert : .proud, size: deck == .phone ? 64 : 88)
      }
      HStack(alignment: .top, spacing: 10) {
        RetireFigure(
          title: "In today’s dollars", cents: last.real, note: "After inflation", icon: "clock",
          tone: .plum, id: "retire.real")
        RetireFigure(
          title: "Alternative", cents: alt[last.id].portfolio,
          note: "At \(decimalText(f.alternative))%", icon: "arrow.triangle.branch", tone: .dusk,
          id: "retire.alt")
      }
    }
    .padding(Space.l + 2)
    .background {
      let shape = RoundedRectangle(cornerRadius: Radius.card + 4, style: .continuous)
      shape.fill(Palette.card)
        .overlay(
          shape.fill(
            LinearGradient(
              colors: [Tone.dusk.fill.opacity(0.26), Tone.plum.fill.opacity(0.12), .clear],
              startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .overlay(alignment: .topTrailing) {
          Circle().fill(Tone.plum.fill.opacity(0.18)).frame(width: 240, height: 240)
            .offset(x: 70, y: -110).blur(radius: 8)
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(Tone.dusk.fill.opacity(0.35)))
        .shadow(color: Palette.shadow.opacity(0.10), radius: 16, y: 8)
    }
    .accessibilityIdentifier("retire.hero")
  }
}

private struct RetireFigure: View {
  let title: String
  let cents: Int
  let note: String
  let icon: String
  let tone: Tone
  let id: String
  @Environment(\.pageWidth) private var width
  var body: some View {
    let narrow = width < 520
    let shape = RoundedRectangle(cornerRadius: Radius.inner + 2, style: .continuous)
    VStack(alignment: .leading, spacing: 2) {
      HStack(spacing: 5) {
        Image(systemName: icon).font(.caption.weight(.bold)).foregroundStyle(tone.ink)
          .accessibilityHidden(true)
        Text(title).font(.system(narrow ? .footnote : .subheadline, design: .rounded).weight(.semibold))
          .foregroundStyle(Palette.ink).lineLimit(1).minimumScaleFactor(0.75)
      }
      Money(cents, size: narrow ? .body : .title, tone: cents < 0 ? .coral : tone, weight: .bold)
      Text(note).font(narrow ? .caption : Typo.small).foregroundStyle(Palette.ink2).lineLimit(1)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, narrow ? 10 : 14).padding(.vertical, narrow ? 9 : 11)
    .background(shape.fill(Palette.raised.opacity(0.85)))
    .overlay(shape.strokeBorder(tone.fill.opacity(0.4)))
    .accessibilityElement(children: .combine)
    .accessibilityLabel("\(title), \(cents.usd), \(note)")
    .accessibilityIdentifier(id)
  }
}

// MARK: Warnings

private struct RetireWarnings: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    let f = model.finances
    let main = f.projection(owner: model.owner, rate: f.rate)
    let alt = f.projection(owner: model.owner, rate: f.alternative)
    let overflow = main[f.years].overflow || alt[f.years].overflow
    let negative = main.contains { $0.portfolio < 0 } || alt.contains { $0.portfolio < 0 }
    if overflow || negative {
      VStack(spacing: Space.m) {
        if overflow {
          Callout(
            "Projection is past the display limit",
            message:
              "It exceeds $10 quadrillion. Reduce the return or the number of years.",
            tone: .coral
          )
          .accessibilityIdentifier("retire.overflow")
        }
        if negative {
          Callout(
            "A planned cost is larger than the portfolio",
            message: "The shortfall carries forward without interest.", tone: .sun,
            icon: "exclamationmark.circle.fill"
          )
          .accessibilityIdentifier("retire.negative")
        }
      }
    }
  }
}

// MARK: Chart

private struct RetireChartCard: View {
  @Environment(AppModel.self) private var model
  @Environment(\.deck) private var deck
  @State private var picked: Int?
  var body: some View {
    let f = model.finances
    let main = f.projection(owner: model.owner, rate: f.rate)
    let alt = f.projection(owner: model.owner, rate: f.alternative)
    let chosen = picked.map { min(max($0, 0), f.years) }
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader(
        "Two futures", subtitle: "Years from today. Touch or hover to compare a year.",
        icon: "chart.xyaxis.line", tone: .dusk)
      Chart {
        ForEach(main) { point in
          LineMark(
            x: .value("Years from now", point.id),
            y: .value("Base", Double(point.portfolio) / 100), series: .value("Line", "base")
          )
          .foregroundStyle(Tone.dusk.fill)
          .lineStyle(StrokeStyle(lineWidth: 3.2, lineCap: .round, lineJoin: .round))
          LineMark(
            x: .value("Years from now", point.id),
            y: .value("Alternative", Double(alt[point.id].portfolio) / 100),
            series: .value("Line", "alt")
          )
          .foregroundStyle(Tone.plum.fill)
          .lineStyle(StrokeStyle(lineWidth: 2.4, lineCap: .round, dash: [7, 5]))
          LineMark(
            x: .value("Years from now", point.id),
            y: .value("Today’s dollars", Double(point.real) / 100),
            series: .value("Line", "real")
          )
          .foregroundStyle(Palette.ink3)
          .lineStyle(StrokeStyle(lineWidth: 1.6, lineCap: .round, dash: [1, 4]))
        }
        if let chosen {
          RuleMark(x: .value("Year", chosen)).foregroundStyle(Palette.ink2)
            .lineStyle(StrokeStyle(lineWidth: 1))
            .annotation(
              position: .top, alignment: .center, spacing: 4,
              overflowResolution: .init(x: .fit(to: .chart), y: .disabled)
            ) {
              FutureFlag(
                title: "\(futureYear(chosen)) · year \(chosen)",
                lines: [
                  ("Base", main[chosen].portfolio.compact, .dusk),
                  ("Alternative", alt[chosen].portfolio.compact, .plum),
                  ("Today’s dollars", main[chosen].real.compact, .neutral),
                ])
            }
          PointMark(
            x: .value("Year", chosen), y: .value("Base", Double(main[chosen].portfolio) / 100)
          )
          .symbolSize(60).foregroundStyle(Palette.ink)
        }
      }
      .chartLegend(.hidden)
      .chartXScale(domain: 0...f.years)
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
      .frame(height: deck == .phone ? 220 : 280)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("Retirement portfolio chart")
      .accessibilityValue(
        "After \(f.years) years the base case reaches \(main[f.years].portfolio.usd), the alternative \(alt[f.years].portfolio.usd), and the base case is worth \(main[f.years].real.usd) in today’s dollars."
      )
      .accessibilityIdentifier("retire.chart")
      FutureLegend(entries: [
        .init(label: "Base \(decimalText(f.rate))%", color: Tone.dusk.fill, width: 3.2),
        .init(
          label: "Alternative \(decimalText(f.alternative))%", color: Tone.plum.fill,
          dash: [7, 5], width: 2.4),
        .init(label: "Base in today’s dollars", color: Palette.ink3, dash: [1, 4], width: 1.6),
      ])
    }
    .card()
  }
}

// MARK: Home equity

private struct RetireHomeCard: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    let f = model.finances
    let last = f.projection(owner: model.owner, rate: f.rate)[f.years]
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader(
        "Base portfolio plus current home equity", icon: "house.and.flag.fill", tone: .plum
      ) {
        LinkButton("Home") { model.go(.home) }.accessibilityIdentifier("retire.home")
      }
      Money(last.portfolio + last.equity, size: .large, weight: .bold)
        .accessibilityIdentifier("retire.total")
      MeterBar(parts: [
        .init("Portfolio", max(0, last.portfolio), .dusk),
        .init("Home equity", max(0, last.equity), .plum),
      ])
      Text(
        "Nominal projection including the home’s future equity. Excludes cash, vehicles, other debts and the second home."
      )
      .font(Typo.small).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
    }
    .card(.tinted(.plum))
  }
}

// MARK: Table

private struct RetireTableCard: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    let f = model.finances
    let main = f.projection(owner: model.owner, rate: f.rate)
    let alt = f.projection(owner: model.owner, rate: f.alternative)
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader(
        "Year by year", subtitle: "Nominal dollars. Home equity follows the loan schedule.",
        icon: "tablecells", tone: .dusk)
      FutureTable(
        headers: ["Year", "Base", "Alternative", "Home equity", "Base + home"],
        rows: main.map { point in
          FutureTable.Row(
            id: point.id, title: String(futureYear(point.id)),
            values: [
              point.portfolio.usd, alt[point.id].portfolio.usd, point.equity.usd,
              (point.portfolio + point.equity).usd,
            ], keep: point.id % 5 == 0 || point.id == f.years)
        }, headline: 0, unit: "years", identifier: "retire.table")
    }
    .card()
  }
}

private struct RetireAssumptions: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    HStack(alignment: .top, spacing: Space.m) {
      Image(systemName: "info.circle").foregroundStyle(Palette.ink2).accessibilityHidden(true)
      Text(
        "Starts with \(model.statement.invested.usd) invested. Deposits occur at the start of each month until the stop age. Returns compound monthly. No withdrawals or taxes are modeled."
      )
      .font(Typo.small).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
    }
    .card(.sunk)
    .accessibilityElement(children: .combine).accessibilityIdentifier("retire.assumptions")
  }
}

// MARK: Inputs

private struct RetireReturnsCard: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    @Bindable var model = model
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader(
        "Returns and time", subtitle: "Drag a slider or type. The chart follows.",
        icon: "slider.horizontal.3", tone: .dusk)
      FutureDial(
        "Base return", value: $model.finances.rate, places: 2, range: -2000...2000,
        slide: -500...1500, suffix: "%", id: "retire.rate")
      FutureDial(
        "Alternative return", value: $model.finances.alternative, places: 2, range: -2000...2000,
        slide: -500...1500, suffix: "%", tone: .plum, id: "retire.alternative")
      FutureDial(
        "Inflation", value: $model.finances.inflation, places: 2, range: 0...2000, slide: 0...1000,
        suffix: "%", id: "retire.inflation")
      FutureDial(
        "Years ahead (1–60)", value: $model.finances.years, places: 0, range: 1...60,
        slide: 1...60, id: "retire.years")
    }
    .card()
  }
}

private struct RetirePeopleCard: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader(
        "Saving by person", subtitle: "Deposits start each month until the stop age.",
        icon: "person.2.fill", tone: .plum)
      ForEach(Array(model.selectedPeople.enumerated()), id: \.element.id) { index, member in
        let profile = model.futureProfile(member.id)
        if index > 0 { Hairline() }
        VStack(alignment: .leading, spacing: Space.s + 2) {
          FutureWho(member: member)
          FuturePair {
            NumberField("Age now", value: profile.age, places: 0, range: 0...110)
              .accessibilityIdentifier("retire.age.\(member.id)")
          } _: {
            NumberField("Stop saving at", value: profile.stop, places: 0, range: 0...110)
              .accessibilityIdentifier("retire.stop.\(member.id)")
          }
          FuturePair {
            NumberField(
              "Monthly deposit", value: profile.monthly, places: 2, range: 0...9_999_999,
              prefix: "$"
            )
            .accessibilityIdentifier("retire.deposit.\(member.id)")
          } _: {
            NumberField(
              "Annual change", value: profile.raise, places: 2, range: -10000...1000, suffix: "%")
          }
        }
      }
    }
    .card()
  }
}

private struct RetireEventCard: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    @Bindable var model = model
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader(
        "One-time household adjustment", subtitle: "A cost or a windfall in one chosen year.",
        icon: "calendar.badge.plus", tone: .sun)
      FuturePair {
        NumberField("Cost", value: $model.finances.cost, places: 2, prefix: "$")
          .accessibilityIdentifier("retire.cost")
      } _: {
        NumberField("Windfall", value: $model.finances.windfall, places: 2, prefix: "$")
          .accessibilityIdentifier("retire.windfall")
      }
      NumberField("In year", value: $model.finances.eventYear, places: 0, range: 1...60)
        .accessibilityIdentifier("retire.eventYear")
      Text(
        model.finances.eventYear > model.finances.years
          ? "This adjustment falls outside the projection."
          : "Split equally among household members at the start of \(futureYear(model.finances.eventYear))."
            + (model.owner == nil ? "" : " This view shows one member’s share.")
      )
      .font(Typo.small).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
    }
    .card()
  }
}
