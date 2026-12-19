import Charts
import SwiftUI

// When each balance reaches zero, and what an extra payment saves.
struct DebtScreen: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    let debts = model.worthDebts
    Page(.dusk) {
      PageHeader(eyebrow: "The long view", title: "Debt payoff", narrative: narrative(debts)) {
        OwnerPicker()
      }
      Board {
        OverviewCard().boardSpan(2)
        AssumptionsCard()
        ForEach(debts) { debt in DebtCard(debt: debt) }
        AddDebtTile()
      }
    }
    .accessibilityIdentifier("screen.debt")
  }
  private func narrative(_ debts: [Debt]) -> [Narrative.Part] {
    if debts.isEmpty { return [.t("Nothing to pay off outside the mortgage.")] }
    let results = debts.map { $0.payoff($0.payment + $0.extra) }
    guard results.allSatisfy({ $0 != nil }) else {
      let stuck = zip(debts, results).filter { $0.1 == nil }.map(\.0.name)
      return [
        .f(stuck.first ?? "A balance", .coral),
        .t(" never clears at its current payment. Raise it to see a payoff date."),
      ]
    }
    let months = results.compactMap { $0?.months }.max() ?? 0
    let interest = results.reduce(0) { $0 + ($1?.interest ?? 0) }
    return [
      .f(model.worthDebtTotal.dollars, .plum), .t(" in balances clears in "),
      .f(worthDuration(months), .dusk), .t(", with "), .f(interest.dollars, .coral),
      .t(" in interest along the way."),
    ]
  }
}

// MARK: Overview

private struct OverviewCard: View {
  @Environment(AppModel.self) private var model
  @Environment(\.pageWidth) private var width
  @Environment(\.deck) private var deck
  var body: some View {
    @Bindable var model = model
    let debts = model.worthDebts
    let results = debts.map { $0.payoff($0.payment + $0.extra) }
    let valid = results.allSatisfy { $0 != nil }
    let months = results.compactMap { $0?.months }.max() ?? 0
    let interest = results.reduce(0) { $0 + ($1?.interest ?? 0) }
    let small = width < 520
    VStack(alignment: .leading, spacing: Space.l) {
      CardHeader(
        "All balances", subtitle: "Every debt is paid in parallel. One payment never rolls into the next.",
        icon: "chart.line.downtrend.xyaxis", tone: .dusk)
      HStack(alignment: .top, spacing: Space.m) {
        StatTile(
          "Balances", cents: model.worthDebtTotal, caption: "Mortgage excluded", tone: .plum,
          size: small ? .title : .large
        )
        .accessibilityIdentifier("debt.total")
        VStack(alignment: .leading, spacing: 3) {
          Overline("Time to clear", tone: valid ? .neutral : .coral)
          Text(valid ? worthDuration(months) : "Review")
            .font(Typo.round(small ? .title3 : .title, .bold)).monospacedDigit()
            .foregroundStyle(valid ? Palette.ink : Tone.coral.ink).lineLimit(1).minimumScaleFactor(0.7)
            .padding(.top, small ? 0 : 4)
          Text(debts.isEmpty ? "Nothing owed" : valid ? (months == 1 ? "1 payment" : "\(months) payments") : "A payment is too low").font(Typo.small)
            .foregroundStyle(Palette.ink2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("debt.months")
        if valid {
          StatTile(
            "Interest", cents: interest, caption: "With extra payments", tone: .coral,
            size: small ? .title : .large
          )
          .accessibilityIdentifier("debt.interest")
        } else {
          StatTile("Interest", text: "Not yet", caption: "Needs a payoff date")
        }
      }
      if !debts.isEmpty { PayoffStack(debts: debts).frame(height: deck == .phone ? 170 : 210) }
      if model.worthIncludesPrimary {
        let cards = model.statement.cards
        ToggleRow(
          "Model payoff of posted cards (\(cards.usd))",
          subtitle: "Uses each card's own terms. Card balances already count in net worth, so they are never added twice.",
          isOn: $model.finances.modelCards, tone: .dusk
        )
        .well()
        .accessibilityIdentifier("debt.cards")
      }
    }
    .card()
  }
}

// Every balance as a layer that thins out month by month.
private struct PayoffStack: View {
  let debts: [Debt]
  private struct Point: Identifiable {
    let id: String
    let name: String
    let month: Int
    let left: Int
  }
  private var points: [Point] {
    let horizon = min(
      600,
      debts.compactMap { $0.payoff($0.payment + $0.extra)?.months }.max() ?? 120)
    var list = [Point]()
    for (index, debt) in debts.enumerated() {
      let rows = debt.schedule(debt.payment + debt.extra)
      let name = "\(index + 1). \(debt.name)"
      for month in stride(from: 0, through: horizon, by: max(1, horizon / 60)) {
        let left = month == 0 ? debt.amount : month <= rows.count ? rows[month - 1].left : (rows.last?.left ?? debt.amount)
        list.append(Point(id: "\(debt.id)-\(month)", name: name, month: month, left: left))
      }
    }
    return list
  }
  var body: some View {
    let tones: [Tone] = [.plum, .dusk, .coral, .sun, .sea, .beak, .kelp, .neutral]
    let names = debts.enumerated().map { "\($0.offset + 1). \($0.element.name)" }
    Chart(points) { point in
      AreaMark(
        x: .value("Month", point.month), y: .value("Left", Double(point.left) / 100),
        stacking: .standard
      )
      .foregroundStyle(by: .value("Debt", point.name))
      .interpolationMethod(.monotone)
    }
    .chartForegroundStyleScale(
      domain: names, range: names.indices.map { tones[$0 % tones.count].fill.opacity(0.75) }
    )
    .chartXAxis {
      AxisMarks(values: .automatic(desiredCount: 6)) { value in
        AxisGridLine().foregroundStyle(Palette.line)
        AxisValueLabel {
          if let m = value.as(Int.self) { Text(m == 0 ? "Now" : worthDuration(m)) }
        }
        .foregroundStyle(Palette.ink2)
      }
    }
    .chartYAxis {
      AxisMarks(position: .leading) { value in
        AxisGridLine().foregroundStyle(Palette.line)
        AxisValueLabel {
          if let d = value.as(Double.self) { Text(Int(d * 100).compact) }
        }
        .foregroundStyle(Palette.ink2)
      }
    }
    .chartLegend(position: .bottom, alignment: .leading, spacing: 8)
    .accessibilityLabel("Combined payoff chart")
    .accessibilityValue(summary)
  }
  private var summary: String {
    let total = debts.reduce(0) { $0 + $1.amount }
    let months = debts.compactMap { $0.payoff($0.payment + $0.extra)?.months }.max() ?? 0
    return "\(debts.count) balances totaling \(total.usd) fall to zero over \(worthDuration(months))."
  }
}

// MARK: Assumptions

private struct AssumptionsCard: View {
  var body: some View {
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader("How this is figured", icon: "function", tone: .neutral)
      VStack(alignment: .leading, spacing: Space.s) {
        point("percent", "Fixed APR, with interest charged monthly and rounded to the cent.")
        point("nosign", "No new borrowing. The last payment is trimmed to what is left.")
        point("creditcard", "Sample card terms start at 0% and $200 a month. Edit them on each card.")
        point("water.waves", "Projected payments leave Cash flow unchanged.")
        point("hourglass", "The search stops at 100 years.")
      }
    }
    .card(.sunk)
  }
  private func point(_ icon: String, _ text: String) -> some View {
    Label {
      Text(text).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
    } icon: {
      Image(systemName: icon).foregroundStyle(Tone.dusk.ink)
    }
    .font(Typo.note)
  }
}

// MARK: One debt

private struct DebtCard: View {
  let debt: Debt
  @Environment(AppModel.self) private var model
  @Environment(\.deck) private var deck
  var body: some View {
    let monthly = debt.payment + debt.extra
    let result = debt.payoff(monthly)
    let tone: Tone = debt.card.map { Palette.tone(for: $0) } ?? .plum
    VStack(alignment: .leading, spacing: Space.m) {
      HStack(alignment: .top, spacing: Space.s) {
        IconTile(debt.card == nil ? "doc.text.fill" : "creditcard.fill", tone: tone, size: 36)
        VStack(alignment: .leading, spacing: 4) {
          Text(debt.name).font(Typo.cardTitle).foregroundStyle(Palette.ink)
          FlowRow(spacing: 6, lineSpacing: 4) {
            WorthOwnerTag(owner: debt.owner)
            Chip("\(decimalText(debt.apr))% APR", tone: .neutral)
            if debt.card != nil { Chip("Posted card", icon: "creditcard", tone: tone) }
          }
        }
        Spacer(minLength: Space.s)
        VStack(alignment: .trailing, spacing: 2) {
          Money(debt.amount, size: .title, weight: .bold).fixedSize()
          LinkButton("Edit", icon: "pencil", tone: .dusk) { model.present(.debt(debt)) }
            .accessibilityIdentifier("debt.edit.\(debt.owner).\(debt.name)")
        }
      }
      if debt.limit > 0 {
        VStack(alignment: .leading, spacing: 4) {
          WorthProgress(value: debt.amount, target: debt.limit, tone: debtUtilization(debt) > 3000 ? .coral : .sea, height: 8)
          Text("\(decimalText(debtUtilization(debt)))% of the \(debt.limit.usd) limit used")
            .font(Typo.small).foregroundStyle(Palette.ink2)
        }
        .accessibilityElement(children: .combine)
      }
      if let result {
        VStack(alignment: .leading, spacing: 6) {
          HStack(alignment: .firstTextBaseline) {
            Text(
              debt.extra > 0
                ? "\(debt.payment.usd) + \(debt.extra.usd) extra a month"
                : "\(debt.payment.usd) a month"
            )
            .font(Typo.small).foregroundStyle(Palette.ink2)
            Spacer(minLength: Space.s)
          }
          HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Text(result.months == 0 ? "Clear" : "Clears in \(worthDuration(result.months))")
              .font(.system(.headline, design: .rounded).weight(.bold)).foregroundStyle(Palette.ink)
            Spacer(minLength: Space.s)
            Money(result.interest, size: .body, tone: .coral, weight: .semibold).fixedSize()
            Text("interest").font(Typo.small).foregroundStyle(Palette.ink2)
          }
          if debt.extra > 0, let base = debt.payoff(debt.payment) {
            Label(
              "The extra saves \(base.months - result.months) months and \((base.interest - result.interest).usd) in interest.",
              systemImage: "leaf.fill"
            )
            .font(Typo.small).foregroundStyle(Tone.kelp.ink).fixedSize(horizontal: false, vertical: true)
          } else if debt.extra == 0 && result.months > 0 {
            Text("Add an extra payment in Edit to see what it saves.")
              .font(Typo.small).foregroundStyle(Palette.ink2)
          }
        }
        .well(.kelp)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("debt.result.\(debt.owner).\(debt.name)")
        if result.months > 0 { DebtCurve(debt: debt).frame(height: deck == .phone ? 90 : 100) }
      } else {
        Callout(
          "This payment never clears it",
          message: "Increase the payment to clear this balance within 100 years.", tone: .coral)
      }
      VStack(alignment: .leading, spacing: 6) {
        Text("To clear it in").font(.system(.footnote, design: .rounded).weight(.semibold))
          .foregroundStyle(Palette.ink2)
        HStack(spacing: 6) {
          ForEach([12, 24, 36, 48], id: \.self) { months in
            VStack(spacing: 1) {
              Text("\(months) mo").font(Typo.small).foregroundStyle(Palette.ink2)
              Money(debt.payment(for: months), size: .small, weight: .semibold)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 7)
            .background(
              RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Palette.well))
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(months) months, \(debt.payment(for: months).usd) a month")
          }
        }
      }
    }
    .card()
  }
}

// The balance falling to zero, with the base payment dashed behind it.
private struct DebtCurve: View {
  let debt: Debt
  private struct Point: Identifiable {
    let id: String
    let series: String
    let month: Int
    let left: Int
  }
  private var points: [Point] {
    func series(_ name: String, _ monthly: Int) -> [Point] {
      let rows = debt.schedule(monthly)
      guard rows.last?.left == 0 else { return [] }
      let step = max(1, rows.count / 48)
      var list = [Point(id: "\(name)-0", series: name, month: 0, left: debt.amount)]
      for m in stride(from: step, through: rows.count, by: step) {
        list.append(Point(id: "\(name)-\(m)", series: name, month: m, left: rows[m - 1].left))
      }
      if list.last?.month != rows.count {
        list.append(Point(id: "\(name)-\(rows.count)", series: name, month: rows.count, left: 0))
      }
      return list
    }
    var all = series("With extra", debt.payment + debt.extra)
    if debt.extra > 0 { all += series("Base payment", debt.payment) }
    return all
  }
  var body: some View {
    Chart(points) { point in
      LineMark(x: .value("Month", point.month), y: .value("Left", Double(point.left) / 100))
        .foregroundStyle(by: .value("Plan", point.series))
        .lineStyle(StrokeStyle(lineWidth: 2, dash: point.series == "Base payment" ? [4, 3] : []))
        .interpolationMethod(.monotone)
      if point.series == "With extra" {
        AreaMark(x: .value("Month", point.month), y: .value("Left", Double(point.left) / 100))
          .foregroundStyle(Tone.dusk.fill.opacity(0.14))
          .interpolationMethod(.monotone)
      }
    }
    .chartForegroundStyleScale(["With extra": Tone.dusk.fill, "Base payment": Palette.ink3])
    .chartLegend(debt.extra > 0 ? .visible : .hidden)
    .chartLegend(position: .top, alignment: .trailing)
    .chartXAxis {
      AxisMarks(values: .automatic(desiredCount: 4)) { value in
        AxisValueLabel {
          if let m = value.as(Int.self) { Text(m == 0 ? "Now" : worthDuration(m)) }
        }
        .foregroundStyle(Palette.ink2)
      }
    }
    .chartYAxis(.hidden)
    .accessibilityLabel("Payoff curve for \(debt.name)")
    .accessibilityValue(
      debt.payoff(debt.payment + debt.extra).map {
        "\(debt.amount.usd) falls to zero over \(worthDuration($0.months))."
      } ?? "The balance does not fall to zero.")
  }
}

// MARK: Add

private struct AddDebtTile: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    Button {
      model.present(.debt(Debt(name: "", owner: model.owner ?? 0, amount: 0, apr: 0, payment: 0)))
    } label: {
      HStack(spacing: Space.m) {
        IconTile("plus", tone: .dusk, size: 36)
        VStack(alignment: .leading, spacing: 2) {
          Text("Add debt").font(Typo.cardTitle).foregroundStyle(Palette.ink)
          Text("A loan or a separate revolving account.").font(Typo.small)
            .foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
        }
        Spacer(minLength: 0)
      }
      .card(.outline)
      .contentShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("debt.add")
  }
}
