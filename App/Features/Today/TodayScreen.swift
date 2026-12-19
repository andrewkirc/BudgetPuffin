import SwiftUI

// The first screen. It answers two questions at once: what can I spend, and
// will checking still cover what is coming?
struct TodayScreen: View {
  @Environment(AppModel.self) private var model
  @Environment(\.deck) private var deck
  var body: some View {
    let plan = model.plan
    Page(.dawn) {
      PageHeader(eyebrow: snapshot.long, title: "Today", narrative: narrative(plan)) {
        if deck != .desk {
          Button {
            model.present(.household)
          } label: {
            AvatarStack(members: plan.members, size: 34)
          }
          .buttonStyle(.plain).accessibilityLabel("Household")
          .accessibilityIdentifier("today.household")
        }
      }
      Board {
        if !model.welcomed { WelcomeCard().boardFull }
        AllowanceCard().boardSpan(2)
        TwoAnswersCard()
        AttentionCard()
        ForecastCard().boardSpan(2)
        RecentCard()
        ReservedCard()
        if !plan.isSolo { TabCard() }
        ZoomOutCard()
        ScenarioCard().boardSpan(2)
      }
    }
    .accessibilityIdentifier("screen.today")
  }
  private func narrative(_ plan: Plan) -> [Narrative.Part] {
    let view = plan.outlook
    var parts: [Narrative.Part]
    if plan.remaining < 0 {
      parts = [
        .t("You are "), .f((-plan.remaining).usd + " over", .coral),
        .t(" the budget through \(plan.end.monthDay). "),
      ]
    } else {
      parts = [
        .t("You can spend "), .f(plan.todayRate.usd, .beak), .t(" today and "),
        .f(plan.weekend.usd, .beak), .t(" over a weekend. "),
      ]
    }
    if let first = view.first {
      parts += [
        .t("Checking runs "), .f(view.needed.usd + " short", .coral), .t(" on "),
        .f(first.date.monthDay, .coral), .t("."),
      ]
    } else {
      parts += [
        .t("Checking covers every bill through "), .f(plan.end.monthDay, .kelp), .t("."),
      ]
    }
    return parts
  }
}

// MARK: Allowance

private struct AllowanceCard: View {
  @Environment(AppModel.self) private var model
  @Environment(\.deck) private var deck
  @Environment(\.pageWidth) private var width
  var body: some View {
    let plan = model.plan
    let over = plan.remaining < 0
    VStack(alignment: .leading, spacing: Space.l) {
      HStack(alignment: .top) {
        VStack(alignment: .leading, spacing: 2) {
          Overline("Spend today · \(snapshot.weekdayName)", tone: .beak)
          Money(plan.todayRate, size: .hero, tone: over ? .coral : nil)
            .accessibilityIdentifier("today.rate")
          Text(
            over
              ? "The budget is used up. Trim a plan or raise the budget to free some room."
              : deck == .phone
                ? "Your weekday rate, after holds, shared purchases and plans."
                : "Your weekday rate. It already leaves room for holds, shared purchases and planned expenses."
          )
          .font(Typo.note).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
          .frame(maxWidth: 420, alignment: .leading)
        }
        Spacer(minLength: Space.s)
        Puffin(mood: mood, size: deck == .phone ? 76 : 104)
      }
      rates(plan)
      VStack(alignment: .leading, spacing: 10) {
        MeterBar(parts: [
          .init("Your charges", plan.spent, .neutral),
          .init("Reserved", max(0, plan.planned), .sun),
          .init(over ? "Over" : "Available", abs(plan.remaining), over ? .coral : .beak),
        ])
        HStack(alignment: .firstTextBaseline) {
          Text("Budget \(plan.cap.usd) through \(plan.end.monthDay). Weekends get \(plan.weekendPercent)%.")
            .font(Typo.small).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
          Spacer(minLength: Space.s)
          LinkButton("Tune budget", icon: "slider.horizontal.3") { model.present(.budget) }
            .accessibilityIdentifier("today.budget")
        }
      }
    }
    .padding(Space.l + 2)
    .background {
      let shape = RoundedRectangle(cornerRadius: Radius.card + 4, style: .continuous)
      shape.fill(Palette.card)
        .overlay(
          shape.fill(
            LinearGradient(
              colors: [Tone.sun.fill.opacity(0.30), Tone.beak.fill.opacity(0.10), .clear],
              startPoint: .topLeading, endPoint: .bottomTrailing))
        )
        .overlay(alignment: .topTrailing) {
          Circle().fill(Tone.sun.fill.opacity(0.22)).frame(width: 260, height: 260)
            .offset(x: 70, y: -120).blur(radius: 8)
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(Tone.sun.fill.opacity(0.4)))
        .shadow(color: Palette.shadow.opacity(0.10), radius: 16, y: 8)
    }
  }
  private var mood: PuffinMood {
    let plan = model.plan
    if plan.remaining < 0 || !plan.outlook.covered { return .alert }
    if !plan.feed.review.isEmpty { return .curious }
    return .happy
  }
  @ViewBuilder private func rates(_ plan: Plan) -> some View {
    let narrow = width < 520
    let weekends =
      plan.weekends % 2 == 0
      ? "\(plan.weekends / 2) \(narrow ? "weekends" : "two-day weekends")"
      : "\(plan.weekends) weekend days"
    HStack(alignment: .top, spacing: narrow ? 8 : 10) {
      RateTile(
        title: "Per weekday", cents: plan.weekday,
        note: narrow ? "\(plan.weekdays) left" : "\(plan.weekdays) weekdays left",
        active: !snapshot.weekend, id: "today.weekday")
      RateTile(
        title: "Per weekend", cents: plan.weekend, note: weekends, active: snapshot.weekend,
        id: "today.weekend")
      RateTile(
        title: narrow ? "Daily avg" : "Daily average", cents: plan.average,
        note: narrow ? "\(plan.days.count) days" : "\(plan.days.count) days, no weighting",
        active: false, id: "today.average")
    }
  }
}

private struct RateTile: View {
  let title: String
  let cents: Int
  let note: String
  let active: Bool
  let id: String
  @Environment(\.pageWidth) private var width
  var body: some View {
    let narrow = width < 520
    let shape = RoundedRectangle(cornerRadius: Radius.inner + 2, style: .continuous)
    VStack(alignment: .leading, spacing: 2) {
      Text(title).font(.system(narrow ? .footnote : .subheadline, design: .rounded).weight(.semibold))
        .foregroundStyle(Palette.ink).lineLimit(1).minimumScaleFactor(0.8)
      Money(cents, size: narrow ? .title : .large, tone: active ? .beak : nil, weight: .bold)
      Text(note).font(narrow ? .caption : Typo.small).foregroundStyle(Palette.ink2).lineLimit(1)
        .minimumScaleFactor(0.8)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, narrow ? 10 : 14).padding(.vertical, narrow ? 9 : 11)
    .background(shape.fill(Palette.raised.opacity(active ? 0.95 : 0.6)))
    .overlay(shape.strokeBorder(active ? Tone.beak.fill.opacity(0.6) : Palette.line))
    .accessibilityElement(children: .combine)
    .accessibilityLabel("\(title), \(cents.usd), \(note)\(active ? ", applies today" : "")")
    .accessibilityIdentifier(id)
  }
}

// MARK: The two answers

private struct TwoAnswersCard: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    let plan = model.plan
    let view = plan.outlook
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader("Two answers", subtitle: "They can disagree, so both stay in view.")
      Answer(
        ok: plan.remaining >= 0, question: "Can I keep spending?",
        headline: plan.remaining >= 0 ? "Yes" : "Not yet",
        cents: abs(plan.remaining),
        detail: plan.remaining >= 0
          ? "available through \(plan.end.monthDay)" : "over budget through \(plan.end.monthDay)",
        id: "answer.spend")
      Answer(
        ok: view.covered, question: "Will checking cover the bills?",
        headline: view.covered ? "Yes" : "Short",
        cents: view.covered ? view.low.balance : view.needed,
        detail: view.covered
          ? "lowest balance, on \(view.low.date.monthDay)"
          : "first on \((view.first ?? view.low).date.monthDay)",
        id: "answer.checking")
      if plan.remaining > 0 && !view.covered {
        Text("The budget has room, but the cash arrives after the bills are due.")
          .font(Typo.note).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
      }
      if plan.buffer > 0 {
        HStack {
          Chip("What-if: \(plan.buffer.usd) from savings", icon: "arrow.left.arrow.right", tone: .sea)
          Spacer()
          LinkButton("Remove", icon: nil, tone: .sea) {
            model.act("What-if transfer removed", tone: .neutral, icon: "arrow.uturn.backward.circle.fill") {
              $0.buffer = 0
            }
          }.accessibilityIdentifier("answer.removeBuffer")
        }
      }
    }
    .card()
  }
}

private struct Answer: View {
  let ok: Bool
  let question: String
  let headline: String
  let cents: Int
  let detail: String
  let id: String
  var body: some View {
    let tone: Tone = ok ? .kelp : .coral
    HStack(alignment: .center, spacing: Space.m) {
      Image(systemName: ok ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
        .font(.title2).foregroundStyle(tone.ink).frame(width: 30).accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 1) {
        Text(question).font(Typo.small.weight(.semibold)).foregroundStyle(Palette.ink2)
        HStack(alignment: .firstTextBaseline, spacing: 6) {
          Text(headline).font(.system(.title3, design: .rounded).weight(.bold))
            .foregroundStyle(tone.ink)
          Money(cents, size: .title, tone: tone)
        }
        Text(detail).font(Typo.small).foregroundStyle(Palette.ink2)
      }
      Spacer(minLength: 0)
    }
    .well(tone)
    .accessibilityElement(children: .combine)
    .accessibilityLabel("\(question) \(headline), \(cents.usd) \(detail)")
    .accessibilityIdentifier(id)
  }
}

// MARK: Forecast

private struct ForecastCard: View {
  @Environment(AppModel.self) private var model
  @Environment(\.deck) private var deck
  var body: some View {
    let plan = model.plan
    let view = plan.outlook
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader(
        "Checking, as a tide",
        subtitle: view.covered
          ? "The water never drops below the line through \(plan.end.monthDay)."
          : "Coral marks the days the balance sits below zero.",
        icon: "water.waves", tone: .sea
      ) {
        LinkButton("Cash flow", tone: .sea) {
          model.focusLow = !view.covered
          model.go(.cash)
        }.accessibilityIdentifier("today.cash")
      }
      TideChart(plan: plan, height: deck == .phone ? 170 : 210)
      FlowRow(spacing: 14) {
        fact("Today", plan.checking + (plan.transfer ? BudgetSeed.savingsTransfer : 0) + plan.buffer)
        fact("Lowest · \(view.low.date.monthDay)", view.low.balance)
        fact("Ends · \(plan.end.monthDay)", view.end)
      }
    }
    .card()
  }
  private func fact(_ label: String, _ cents: Int) -> some View {
    HStack(spacing: 5) {
      Text(label).font(Typo.small).foregroundStyle(Palette.ink2)
      Money(cents, size: .small, tone: cents < 0 ? .coral : nil, weight: .semibold)
    }.accessibilityElement(children: .combine)
  }
}

// MARK: Needs a look

private struct AttentionCard: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    let items = model.attention
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader(
        "Needs a look", subtitle: items.isEmpty ? nil : "\(items.count) to decide, newest first",
        icon: "bell.badge.fill", tone: items.isEmpty ? .neutral : .sun)
      if items.isEmpty {
        EmptyState(
          "All clear", message: "Nothing is waiting on you. The puffin is keeping watch.",
          mood: .happy)
      } else {
        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
          if index > 0 { Hairline() }
          AttentionRow(item: item)
        }
      }
    }
    .card()
    .accessibilityIdentifier("today.attention")
  }
}

// MARK: Card activity

private struct RecentCard: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    let plan = model.plan
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader(
        "Card activity",
        subtitle: plan.holds.isEmpty
          ? "No holds pending" : "\(plan.holds.count) pending · \(plan.pendingTotal.usd) held",
        icon: "creditcard.fill", tone: .plum
      ) {
        LinkButton("All activity", tone: .plum) { model.go(.activity) }
      }
      if plan.charges.isEmpty {
        Text("No new charges since the plan opened on \(snapshot.monthDay).")
          .font(Typo.note).foregroundStyle(Palette.ink2)
      }
      ForEach(plan.charges.prefix(3)) { charge in
        ChargeTicket(charge: charge, members: plan.members) { model.present(.charge(charge)) }
      }
      VStack(alignment: .leading, spacing: 8) {
        HStack(spacing: 8) {
          Button {
            model.syncBank()
          } label: {
            Label("Simulate bank update", systemImage: "arrow.triangle.2.circlepath")
          }
          .buttonStyle(.puffin(.secondary, compact: true)).accessibilityIdentifier("today.sync")
          SimBadge()
        }
        Text(plan.feed.linked ? plan.feed.preview : "Accounts are not connected. Add charges by hand.")
          .font(Typo.small).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
      }
    }
    .card()
  }
}

// MARK: Reserved

private struct ReservedCard: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    let plan = model.plan
    let next = plan.bookings.prefix(4)
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader(
        "Reserved next", subtitle: "\(plan.planned.usd) held back through \(plan.end.monthDay)",
        icon: "calendar.badge.clock", tone: .sun
      ) {
        LinkButton("Plan", tone: .sun) { model.go(.plan) }
      }
      if next.isEmpty {
        Text("Nothing is reserved. Planned expenses keep surprises out of your daily number.")
          .font(Typo.note).foregroundStyle(Palette.ink2)
      }
      ForEach(Array(next.enumerated()), id: \.element.key) { _, booking in
        BookingRow(booking: booking)
      }
    }
    .card()
  }
}

// MARK: Shared tab

private struct TabCard: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    let plan = model.plan
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader("Shared tab", subtitle: "Owed to you by the household", icon: "person.2.fill", tone: .sea) {
        LinkButton("Open", tone: .sea) { model.go(.shared) }
      }
      Money(plan.tab, size: .large, tone: .sea).accessibilityIdentifier("today.tab")
      ForEach(plan.members.dropFirst()) { member in
        HStack(spacing: Space.s) {
          Avatar(member, size: 28)
          Text(member.name).foregroundStyle(Palette.ink)
          Spacer()
          Money(plan.balance(for: member.id), size: .body, weight: .semibold)
        }.accessibilityElement(children: .combine)
      }
      if let due = plan.nextDue {
        HStack {
          Chip("\(due.left.usd) due \(due.date.monthDay)", icon: "calendar", tone: .sea)
          Spacer()
          Button("Record payment") { model.present(.settle(due.member)) }
            .buttonStyle(.puffin(.secondary, compact: true)).accessibilityIdentifier("today.settle")
        }
      }
    }
    .card()
  }
}

// MARK: Scenarios

private struct ScenarioCard: View {
  @Environment(AppModel.self) private var model
  @Environment(\.pageWidth) private var width
  var body: some View {
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader(
        "Try a scenario",
        subtitle: "Each one restarts spending and checking, then takes two steps. Household, long-view plans and events stay.",
        icon: "play.circle.fill", tone: .beak
      ) { SimBadge() }
      if width < 620 {
        VStack(spacing: 8) { tiles }
      } else {
        HStack(alignment: .top, spacing: 10) { tiles }
      }
      Hairline()
      HStack {
        Text("Want a clean slate?").font(Typo.note).foregroundStyle(Palette.ink2)
        Spacer()
        Button("Reset demo…", systemImage: "arrow.counterclockwise") { model.present(.reset) }
          .buttonStyle(.puffin(.quiet, compact: true)).accessibilityIdentifier("today.reset")
      }
    }
    .card()
  }
  private var tiles: some View {
    ForEach(Scenario.allCases) { scenario in ScenarioTile(scenario: scenario) }
  }
}

private struct ScenarioTile: View {
  let scenario: Scenario
  @Environment(AppModel.self) private var model
  var body: some View {
    let active = model.scenario == scenario
    let stage = active ? model.stage : 0
    let shape = RoundedRectangle(cornerRadius: Radius.inner + 4, style: .continuous)
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 8) {
        IconTile(scenario.icon, tone: scenario.tone, size: 32)
        Text(scenario.title).font(Typo.cardTitle).foregroundStyle(Palette.ink)
        Spacer(minLength: 0)
        if stage == 3 { Stamp("Done", tone: .kelp) }
      }
      Text(scenario.summary).font(Typo.small).foregroundStyle(Palette.ink2)
        .fixedSize(horizontal: false, vertical: true)
      if active {
        HStack(spacing: 6) {
          ForEach(1...2, id: \.self) { step in
            Capsule().fill(step < stage ? scenario.tone.fill : Palette.line).frame(height: 5)
          }
        }.accessibilityHidden(true)
      }
      Spacer(minLength: 0)
      if active && stage <= 2 {
        Button("Step \(stage) · \(scenario.steps[stage - 1])") { model.advanceScenario() }
          .buttonStyle(.puffin(.primary, compact: true, wide: true))
          .accessibilityIdentifier("scenario.\(scenario.rawValue).step")
      } else {
        Button(stage == 3 ? "Run again" : "Start") { model.start(scenario) }
          .buttonStyle(.puffin(.secondary, compact: true, wide: true))
          .accessibilityIdentifier("scenario.\(scenario.rawValue).start")
      }
    }
    .padding(14).frame(maxWidth: .infinity, alignment: .leading)
    .background(shape.fill(active ? scenario.tone.wash : Palette.well))
    .overlay(shape.strokeBorder(active ? scenario.tone.fill.opacity(0.5) : Palette.line))
    .animation(.snappy, value: stage)
  }
}

// MARK: The long view

private struct ZoomOutCard: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    let statement = model.finances.summary(model.plan, owner: nil)
    let runway = model.finances.safety(statement, owner: nil).runway(benefits: false)
    let target = statement.goals.reduce(0) { $0 + $1.target }
    let funded = statement.goals.reduce(0) { $0 + min($1.value, $1.target) }
    Button {
      model.go(.worth)
    } label: {
      VStack(alignment: .leading, spacing: Space.m) {
        HStack {
          Overline("Zoom out", tone: .dusk)
          Spacer()
          Image(systemName: "binoculars.fill").foregroundStyle(Tone.dusk.ink).accessibilityHidden(true)
        }
        Text("The long view").font(Typo.serif(.title2, .bold)).foregroundStyle(Palette.ink)
        HStack(alignment: .top, spacing: Space.m) {
          mini("Net worth", statement.worth.compact)
          mini("Runway", runway.map { String(format: "%.1f mo", min($0, 99)) } ?? "—")
          mini("Goals", target > 0 ? "\(funded * 100 / target)%" : "—")
        }
        HStack(spacing: 4) {
          Text("Net worth, goals, debt and retirement")
          Image(systemName: "arrow.right")
        }.font(.system(.subheadline, design: .rounded).weight(.semibold)).foregroundStyle(Tone.dusk.ink)
      }
      .padding(Space.l).frame(maxWidth: .infinity, alignment: .leading)
      .background {
        let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        shape.fill(Palette.card)
          .overlay(
            shape.fill(
              LinearGradient(
                colors: [Tone.dusk.fill.opacity(0.28), Tone.plum.fill.opacity(0.14), .clear],
                startPoint: .top, endPoint: .bottom))
          )
          .overlay(shape.strokeBorder(Tone.dusk.fill.opacity(0.35)))
          .shadow(color: Palette.shadow.opacity(0.09), radius: 14, y: 6)
      }
      .contentShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .combine).accessibilityHint("Opens net worth")
    .accessibilityIdentifier("today.zoomOut")
  }
  private func mini(_ label: String, _ value: String) -> some View {
    VStack(alignment: .leading, spacing: 1) {
      Text(label).font(Typo.small).foregroundStyle(Palette.ink2)
      Text(value).font(.system(.title3, design: .rounded).weight(.bold)).monospacedDigit()
        .foregroundStyle(Palette.ink).lineLimit(1).minimumScaleFactor(0.7)
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}

// MARK: Welcome

private struct WelcomeCard: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    HStack(alignment: .top, spacing: Space.m) {
      Puffin(mood: .happy, size: 56)
      VStack(alignment: .leading, spacing: 6) {
        Text("Welcome. This is a sample household.").font(Typo.serif(.title3, .semibold))
          .foregroundStyle(Palette.ink).fixedSize(horizontal: false, vertical: true)
        Text("Every number is fictional and stays on this device. Set it up your way in a minute, or look around and reset any time.")
          .font(Typo.note).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
        FlowRow(spacing: 8) {
          Button("Quick setup") { model.present(.welcome) }
            .buttonStyle(.puffin(.primary, compact: true)).accessibilityIdentifier("welcome.setup")
          Button("Field guide") {
            model.welcomed = true
            model.go(.guide)
          }.buttonStyle(.puffin(.secondary, compact: true)).accessibilityIdentifier("welcome.guide")
        }.padding(.top, 2)
      }
      Spacer(minLength: 0)
      IconButton("xmark", label: "Dismiss welcome", filled: false) {
        withAnimation(.snappy) { model.welcomed = true }
      }.accessibilityIdentifier("welcome.dismiss")
    }
    .card(.tinted(.sun))
  }
}
