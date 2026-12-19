import SwiftUI

// How long cash would last if paychecks stopped, and what that depends on.
struct SafetyNetScreen: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    let safety = model.futureSafety
    Page(.dusk) {
      PageHeader(
        eyebrow: "Long view · Safety net", title: "If income stops", narrative: narrative(safety)
      ) {
        OwnerPicker()
      }
      FutureSplit {
        SafetyHeroCard()
        SafetyWarnings()
        SafetyRunwayCard()
        SafetyLedgerCard()
        SafetyMonthlyCard()
      } side: {
        SafetyAssumptionsCard()
      }
    }
    .accessibilityIdentifier("screen.safety")
  }

  private func narrative(_ safety: Safety) -> [Narrative.Part] {
    let none = safety.runway(benefits: false)
    let with = safety.runway(benefits: true)
    if safety.cash < 0 {
      return [
        .t("Reserves are larger than cash by "), .f((-safety.cash).usd, .coral),
        .t(", so there is no runway yet."),
      ]
    }
    guard let none, let with else {
      return [
        .t("Add monthly essentials to see how long "), .f(safety.cash.usd, .dusk),
        .t(" of cash would last."),
      ]
    }
    return [
      .t("If income stopped today, cash would last "), .f(futureMonths(none), .dusk),
      .t(", or "), .f(futureMonths(with), .plum), .t(" with benefits."),
    ]
  }
}

// MARK: Hero

private struct SafetyHeroCard: View {
  @Environment(AppModel.self) private var model
  @Environment(\.deck) private var deck
  var body: some View {
    let safety = model.futureSafety
    let none = safety.runway(benefits: false)
    let with = safety.runway(benefits: true)
    VStack(alignment: .leading, spacing: Space.l) {
      HStack(alignment: .top) {
        VStack(alignment: .leading, spacing: 2) {
          Overline("Cash left after reserves", tone: .dusk)
          Money(safety.cash, size: .hero, tone: safety.cash < 0 ? .coral : nil)
            .accessibilityIdentifier("safety.cash")
          Text("Checking and cash accounts, less set-asides and the card reserve.")
            .font(Typo.note).foregroundStyle(Palette.ink2)
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 380, alignment: .leading)
        }
        Spacer(minLength: Space.s)
        Puffin(mood: mood(safety, none), size: deck == .phone ? 72 : 96)
      }
      HStack(alignment: .top, spacing: 10) {
        SafetyFigure(
          title: "Runway", months: none, note: "No benefits", tone: .dusk, icon: "drop.halffull",
          id: "safety.runway")
        SafetyFigure(
          title: "With benefits", months: with, note: "Limited by weeks", tone: .plum,
          icon: "umbrella.fill", id: "safety.runwayBenefits")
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
        .overlay(alignment: .topTrailing) {
          Circle().fill(Tone.plum.fill.opacity(0.18)).frame(width: 240, height: 240)
            .offset(x: 70, y: -110).blur(radius: 8)
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(Tone.dusk.fill.opacity(0.35)))
        .shadow(color: Palette.shadow.opacity(0.10), radius: 16, y: 8)
    }
  }
  private func mood(_ safety: Safety, _ none: Double?) -> PuffinMood {
    if safety.cash < 0 { return .alert }
    guard let none else { return .curious }
    if none < 3 { return .alert }
    return none >= 6 ? .proud : .content
  }
}

private struct SafetyFigure: View {
  let title: String
  let months: Double?
  let note: String
  let tone: Tone
  let icon: String
  let id: String
  var body: some View {
    let shape = RoundedRectangle(cornerRadius: Radius.inner + 2, style: .continuous)
    VStack(alignment: .leading, spacing: 3) {
      HStack(spacing: 5) {
        Image(systemName: icon).font(.caption.weight(.bold)).foregroundStyle(tone.ink)
          .accessibilityHidden(true)
        Text(title).font(.system(.subheadline, design: .rounded).weight(.semibold))
          .foregroundStyle(Palette.ink).lineLimit(1).minimumScaleFactor(0.8)
      }
      Text(futureLength(months)).font(.system(.title, design: .rounded).weight(.bold))
        .monospacedDigit().foregroundStyle(months == nil ? Palette.ink2 : tone.ink).lineLimit(1)
        .minimumScaleFactor(0.6).contentTransition(.numericText(value: months ?? 0))
        .animation(.snappy(duration: 0.45), value: months)
      Text(months == nil ? "Needs essentials" : note).font(Typo.small).foregroundStyle(Palette.ink2)
        .lineLimit(1).minimumScaleFactor(0.8)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, 12).padding(.vertical, 10)
    .background(shape.fill(Palette.raised.opacity(0.85)))
    .overlay(shape.strokeBorder(tone.fill.opacity(0.4)))
    .accessibilityElement(children: .combine)
    .accessibilityLabel("\(title), \(months == nil ? "needs monthly essentials" : futureMonths(months)), \(note)")
    .accessibilityIdentifier(id)
  }
}

// MARK: Warnings

private struct SafetyWarnings: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    @Bindable var model = model
    let s = model.statement
    let safety = model.futureSafety
    let missing = model.selectedPeople.filter { model.futureProfile($0.id).wrappedValue.bills == 0 }
    if safety.cash < 0 || !missing.isEmpty {
      VStack(spacing: Space.m) {
        if safety.cash < 0 {
          Callout(
            "Cash falls short by \((-safety.cash).usd)",
            message: model.finances.holdCards && s.cards + s.pending > 0
              ? "Posted cards and holds are reserved first. Turn the reserve off to see the runway without it."
              : "Add cash or lower the set-asides on Net worth to open a runway.",
            tone: .coral, icon: "exclamationmark.triangle.fill"
          ) {
            if model.finances.holdCards && s.cards + s.pending > 0 {
              Button("Stop reserving cards") {
                model.finances.holdCards = false
              }
              .buttonStyle(.puffin(.secondary, compact: true, tone: .coral))
              .accessibilityIdentifier("safety.unreserve")
            }
          }
          .accessibilityIdentifier("safety.shortfall")
        }
        if !missing.isEmpty {
          Callout(
            "Add essentials for \(names(missing))",
            message:
              "Enter monthly essentials for each person to estimate full coverage. Include loan payments.",
            tone: .sun, icon: "pencil.line"
          )
          .accessibilityIdentifier("safety.missing")
        }
      }
    }
  }
  private func names(_ people: [Member]) -> String {
    people.map(\.name).formatted(.list(type: .and))
  }
}

// MARK: Runway picture

private struct SafetyRunwayCard: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    let safety = model.futureSafety
    let none = safety.runway(benefits: false)
    let with = safety.runway(benefits: true)
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader(
        "How far cash reaches", subtitle: "Each box is one month. A box empties as cash is spent.",
        icon: "hourglass.bottomhalf.filled", tone: .dusk)
      SafetyLane(title: "No benefits", months: none, tone: .dusk, icon: "drop.halffull")
      SafetyLane(title: "With benefits", months: with, tone: .plum, icon: "umbrella.fill")
      HStack(spacing: 3) {
        ForEach(1...12, id: \.self) { month in
          Text("\(month)").font(.system(.caption2, design: .rounded).weight(.medium))
            .foregroundStyle(Palette.ink3).frame(maxWidth: .infinity).lineLimit(1)
            .minimumScaleFactor(0.7)
        }
      }
      .accessibilityHidden(true)
      Text("Months from today. Weekly benefits are spread over the year and stop at the week limit.")
        .font(Typo.small).foregroundStyle(Palette.ink2)
        .fixedSize(horizontal: false, vertical: true)
    }
    .card()
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Runway picture")
    .accessibilityValue(summary(none, with))
    .accessibilityIdentifier("safety.runwayPicture")
  }
  private func summary(_ none: Double?, _ with: Double?) -> String {
    guard let none, let with else { return "Add monthly essentials to draw the runway." }
    return "Cash lasts \(futureMonths(none)) without benefits and \(futureMonths(with)) with benefits."
  }
}

private struct SafetyLane: View {
  let title: String
  let months: Double?
  let tone: Tone
  let icon: String
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 6) {
        Image(systemName: icon).font(.caption.weight(.bold)).foregroundStyle(tone.ink)
        Text(title).font(Typo.round(.subheadline)).foregroundStyle(Palette.ink)
        Spacer(minLength: Space.s)
        Text(months.map { $0 >= 12 ? "12+ months" : futureLength($0) } ?? "—")
          .font(Typo.round(.subheadline, .bold)).monospacedDigit().foregroundStyle(tone.ink)
      }
      .accessibilityHidden(true)
      HStack(spacing: 3) {
        ForEach(1...12, id: \.self) { month in
          let covered = months.map { max(0, min(1, $0 - Double(month - 1))) } ?? 0
          RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Palette.well)
            .frame(height: 36)
            .overlay(alignment: .leading) {
              GeometryReader { geo in
                RoundedRectangle(cornerRadius: 6, style: .continuous).fill(tone.fill)
                  .frame(width: geo.size.width * covered)
              }
            }
            .overlay(
              RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(
                covered > 0 ? tone.fill.opacity(0.5) : Palette.line)
            )
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .animation(.smooth(duration: 0.5), value: covered)
        }
      }
      .accessibilityHidden(true)
    }
  }
}

// MARK: What counts as cash

private struct SafetyLedgerCard: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    @Bindable var model = model
    let s = model.statement
    let safety = model.futureSafety
    let reserve = s.cards + s.pending
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader(
        "What counts as cash", subtitle: "Where the figure above comes from.", icon: "banknote",
        tone: .dusk
      ) {
        LinkButton("Net worth") { model.go(.worth) }.accessibilityIdentifier("safety.worth")
      }
      LedgerLine("Checking and cash accounts", s.cash)
      LedgerLine("Set aside in Net worth", -(s.cash - s.available))
      HStack(alignment: .center, spacing: Space.m) {
        VStack(alignment: .leading, spacing: 2) {
          Text("Reserve posted cards and pending holds").font(.body).foregroundStyle(Palette.ink)
            .fixedSize(horizontal: false, vertical: true)
          Text("Cards \(s.cards.usd) · holds \(s.pending.usd)").font(Typo.small)
            .foregroundStyle(Palette.ink2)
        }
        Spacer(minLength: Space.s)
        Money(-(model.finances.holdCards ? reserve : 0), size: .body)
        Toggle("Reserve posted cards and pending holds", isOn: $model.finances.holdCards)
          .labelsHidden().toggleStyle(.switch).tint(Tone.dusk.fill)
          .accessibilityIdentifier("safety.holdCards")
      }
      .frame(minHeight: FieldMetrics.height - 8)
      Hairline()
      LedgerLine("Cash left after reserves", safety.cash, strong: true, tone: safety.cash < 0 ? .coral : nil)
      LedgerLine("Monthly essentials", safety.bills, strong: true)
      Text(
        "Cash excludes investments, retirement, vehicles, home equity and money owed to you. Savings goals only restrict cash when you enter a set-aside."
      )
      .font(Typo.small).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
      .well()
    }
    .card()
  }
}

// MARK: Monthly cash

private struct SafetyMonthlyCard: View {
  @Environment(AppModel.self) private var model
  @ViewBuilder private func tiles(_ spans: [Int]) -> some View {
    let safety = model.futureSafety
    ForEach(spans, id: \.self) { months in
      VStack(alignment: .leading, spacing: 3) {
        Text("\(months) months").font(Typo.round(.footnote)).foregroundStyle(Palette.ink2)
        Money(max(0, safety.cash) / months, size: .title, weight: .bold)
        Text("each month").font(Typo.small).foregroundStyle(Palette.ink3)
      }
      .frame(minWidth: 120, maxWidth: .infinity, alignment: .leading)
      .well()
      .accessibilityElement(children: .combine)
      .accessibilityLabel("Over \(months) months, \((max(0, safety.cash) / months).usd) each month")
      .accessibilityIdentifier("safety.monthly.\(months)")
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader(
        "Monthly cash without income", subtitle: "Cash left, spread evenly over a span.",
        icon: "calendar", tone: .dusk)
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 10) { tiles(Array([3, 6, 9, 12])) }
        VStack(spacing: 10) {
          HStack(spacing: 10) { tiles([3, 6]) }
          HStack(spacing: 10) { tiles([9, 12]) }
        }
      }
    }
    .card()
  }
}

// MARK: Assumptions

private struct SafetyAssumptionsCard: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    @Bindable var model = model
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader(
        "Runway assumptions",
        subtitle:
          "Include loan payments in essentials. Prepaid months temporarily reduce those bills.",
        icon: "slider.horizontal.3", tone: .dusk)
      VStack(alignment: .leading, spacing: Space.s) {
        Text("Home payment").font(Typo.round(.subheadline)).foregroundStyle(Palette.ink)
        FuturePair {
          NumberField(
            "Prepaid per month", value: $model.finances.mortgagePrepaid, places: 2, prefix: "$")
            .accessibilityIdentifier("safety.homePrepaid")
        } _: {
          NumberField(
            "Months covered", value: $model.finances.mortgageMonths, places: 0, range: 0...120)
            .accessibilityIdentifier("safety.homeMonths")
        }
        Text("The home payment is shared by ownership. Other prepayments below apply individually.")
          .font(Typo.small).foregroundStyle(Palette.ink2)
          .fixedSize(horizontal: false, vertical: true)
      }
      ForEach(model.selectedPeople) { member in
        let profile = model.futureProfile(member.id)
        Hairline()
        VStack(alignment: .leading, spacing: Space.s + 2) {
          FutureWho(member: member)
          NumberField(
            "Monthly essentials", value: profile.bills, places: 2, range: 0...9_999_999,
            prefix: "$"
          )
          .accessibilityIdentifier("safety.essentials.\(member.id)")
          FuturePair {
            NumberField(
              "Weekly benefit", value: profile.weekly, places: 2, range: 0...9_999_999, prefix: "$")
          } _: {
            NumberField("Weeks", value: profile.weeks, places: 0, range: 0...104)
          }
          FuturePair {
            NumberField(
              "Other prepaid bill", value: profile.prepaid, places: 2, range: 0...9_999_999,
              prefix: "$")
          } _: {
            NumberField("Months covered", value: profile.prepaidMonths, places: 0, range: 0...120)
          }
        }
      }
    }
    .card()
    .accessibilityIdentifier("safety.assumptions")
  }
}
