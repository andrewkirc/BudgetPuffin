import SwiftUI

// What to set aside each month so every savings target is met on time.
struct GoalsScreen: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    let s = model.statement
    Page(.dusk) {
      PageHeader(eyebrow: "The long view", title: "Savings goals", narrative: narrative(s)) {
        OwnerPicker()
      }
      Board {
        PaceCard().boardSpan(2)
        FundedCard()
        if s.goals.isEmpty {
          EmptyState(
            "No savings goals yet",
            message: "Add a goal here, or give any account a target in Net worth. A target of zero turns a goal off and keeps the account.",
            mood: .curious, actionTitle: "Add goal"
          ) { addGoal() }
          .card(.outline).boardFull
        } else {
          ForEach(s.goals) { goal in GoalTile(account: goal) }
          AddGoalTile { addGoal() }
        }
      }
    }
    .accessibilityIdentifier("screen.goals")
  }
  private func addGoal() {
    model.present(.account(Account(name: "", owner: model.owner ?? 0, kind: .cash, target: 100000)))
  }
  private func narrative(_ s: Statement) -> [Narrative.Part] {
    let f = model.finances
    let gap = s.gap(pooled: f.pooled)
    if s.goals.isEmpty {
      return [.t("No savings goals yet. Give an account a target to start one.")]
    }
    if s.goals.allSatisfy({ $0.gap == 0 }) {
      return [
        .t("All "), .f("\(s.goals.count) goals", .kelp),
        .t(" are funded. Nothing more to set aside."),
      ]
    }
    return [
      .t("Set aside "), .f(model.worthGoalPace.usd, .dusk), .t(" a month for "),
      .f("\(f.goalMonths) months", .dusk), .t(" to reach "),
      .f(s.goals.count == 1 ? "1 goal" : "\(s.goals.count) goals", .plum), .t(". "),
      .f(gap.dollars, .plum), .t(" is still needed."),
    ]
  }
}

// MARK: Pace

private struct PaceCard: View {
  @Environment(AppModel.self) private var model
  @Environment(\.pageWidth) private var width
  var body: some View {
    @Bindable var model = model
    let s = model.statement
    let f = model.finances
    let targets = s.goals.reduce(0) { $0 + $1.target }
    VStack(alignment: .leading, spacing: Space.l) {
      CardHeader(
        "Monthly pace", subtitle: "Rounded up to the cent for each goal.", icon: "calendar",
        tone: .dusk)
      HStack(alignment: .top, spacing: Space.m) {
        StatTile(
          "Save each month", cents: model.worthGoalPace, caption: "For \(f.goalMonths) months",
          tone: .dusk, size: width < 520 ? .title : .large
        )
        .accessibilityIdentifier("goals.pace")
        StatTile(
          "Still needed", cents: s.gap(pooled: f.pooled),
          caption: "Across \(s.goals.count) \(s.goals.count == 1 ? "goal" : "goals")",
          size: width < 520 ? .title : .large
        )
        .accessibilityIdentifier("goals.gap")
        StatTile("Targets", cents: targets, caption: "Before returns", size: width < 520 ? .title : .large)
          .accessibilityIdentifier("goals.targets")
      }
      VStack(alignment: .leading, spacing: Space.s) {
        Text("Reach them in").font(.system(.footnote, design: .rounded).weight(.semibold))
          .foregroundStyle(Palette.ink2)
        LongViewSegments(
          label: "Goal horizon", selection: $model.finances.goalMonths,
          options: [3, 6, 9, 12, 18].map { ($0, "\($0) mo") }
        )
        .accessibilityIdentifier("goals.horizon")
      }
      VStack(alignment: .leading, spacing: Space.s) {
        ToggleRow(
          "Pool goal surpluses",
          subtitle: f.pooled
            ? "Money above one target offsets the gaps in others, in the headline only. Each goal below still shows its own pace."
            : "Each target stands alone. Balances without a target never offset a goal.",
          isOn: $model.finances.pooled, tone: .dusk
        )
        .accessibilityIdentifier("goals.pool")
        Label {
          Text("These amounts are a guide. They do not schedule transfers or move money.")
            .fixedSize(horizontal: false, vertical: true)
        } icon: {
          Image(systemName: "info.circle")
        }
        .font(Typo.small).foregroundStyle(Palette.ink2)
      }
      .well()
    }
    .card()
  }
}

// MARK: Funded overall

private struct FundedCard: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    let goals = model.statement.goals
    let target = goals.reduce(0) { $0 + $1.target }
    let funded = goals.reduce(0) { $0 + min($1.value, $1.target) }
    let done = goals.filter { $0.gap == 0 }.count
    let fraction = target > 0 ? Double(funded) / Double(target) : 0
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader("How far along", icon: "flag.checkered", tone: .plum)
      HStack(spacing: Space.l) {
        ZStack {
          Circle().stroke(Palette.well, lineWidth: 14)
          Circle().trim(from: 0, to: fraction)
            .stroke(
              AngularGradient(
                colors: [Tone.dusk.fill, Tone.plum.fill, Tone.dusk.fill], center: .center),
              style: StrokeStyle(lineWidth: 14, lineCap: .round)
            )
            .rotationEffect(.degrees(-90))
            .animation(.smooth(duration: 0.6), value: fraction)
          VStack(spacing: 0) {
            Text("\(Int((fraction * 100).rounded(.down)))%")
              .font(.system(.title, design: .rounded).weight(.bold)).monospacedDigit()
              .foregroundStyle(Palette.ink)
            Text("funded").font(Typo.small).foregroundStyle(Palette.ink2)
          }
        }
        .frame(width: 112, height: 112)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Goals funded")
        .accessibilityValue("\(Int((fraction * 100).rounded(.down))) percent of all targets")
        VStack(alignment: .leading, spacing: Space.s) {
          figure("Saved toward targets", funded)
          figure("Across all targets", target)
          if !goals.isEmpty {
            Chip(
              "\(done) of \(goals.count) funded", icon: done == goals.count ? "checkmark.seal.fill" : "target",
              tone: .kelp)
          }
        }
      }
      Text("Only money up to each target counts here, so a surplus in one goal never hides a gap in another.")
        .font(Typo.small).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
    }
    .card(.tinted(.plum))
  }
  private func figure(_ label: String, _ cents: Int) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(label).font(Typo.small).foregroundStyle(Palette.ink2)
      Money(cents, size: .title).fixedSize()
    }
    .accessibilityElement(children: .combine)
  }
}

// MARK: One goal

private struct GoalTile: View {
  let account: Account
  @Environment(AppModel.self) private var model
  var body: some View {
    let months = model.finances.goalMonths
    let funded = account.gap == 0
    let over = account.value - account.target
    let percent = account.target > 0 ? min(999, account.value * 100 / account.target) : 0
    Button {
      model.present(.account(account))
    } label: {
      VStack(alignment: .leading, spacing: Space.m) {
        HStack(alignment: .top, spacing: Space.s) {
          IconTile(account.kind.worthIcon, tone: account.kind.worthTone, size: 36)
          VStack(alignment: .leading, spacing: 3) {
            Text(account.name).font(Typo.cardTitle).foregroundStyle(Palette.ink)
              .lineLimit(2).multilineTextAlignment(.leading)
            WorthOwnerTag(owner: account.owner)
          }
          Spacer(minLength: Space.s)
          if funded {
            Stamp("Funded", tone: .kelp)
          } else {
            VStack(alignment: .trailing, spacing: 0) {
              Money(account.pace(months), size: .title, tone: .dusk).fixedSize()
              Text("a month").font(Typo.small).foregroundStyle(Palette.ink2)
            }
          }
        }
        WorthProgress(value: account.value, target: account.target, tone: funded ? .kelp : .dusk, height: 12)
        HStack(alignment: .firstTextBaseline) {
          (Text(account.value.usd).foregroundStyle(Palette.ink)
            + Text(" of \(account.target.usd)").foregroundStyle(Palette.ink2))
            .font(Typo.round(.footnote, .semibold)).monospacedDigit()
            .lineLimit(1).minimumScaleFactor(0.8)
          Spacer(minLength: Space.s)
          Text(over > 0 ? "\(over.usd) over target" : funded ? "On target" : "\(account.gap.usd) to go")
            .font(Typo.small.weight(.semibold))
            .foregroundStyle(over > 0 || funded ? Tone.kelp.ink : Palette.ink2)
            .lineLimit(1).minimumScaleFactor(0.8)
        }
      }
      .card()
      .contentShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .combine)
    .accessibilityLabel(
      "\(account.name), \(model.plan.name(of: account.owner)), \(account.value.usd) of \(account.target.usd), \(percent) percent. "
        + (funded ? "Funded." : "\(account.pace(months).usd) a month for \(months) months."))
    .accessibilityHint("Edit the account")
    .accessibilityIdentifier("goals.goal.\(account.owner).\(account.name)")
  }
}

private struct AddGoalTile: View {
  let action: () -> Void
  var body: some View {
    Button(action: action) {
      HStack(spacing: Space.m) {
        IconTile("plus", tone: .dusk, size: 36)
        VStack(alignment: .leading, spacing: 2) {
          Text("Add goal").font(Typo.cardTitle).foregroundStyle(Palette.ink)
          Text("Creates an account with a $1,000.00 target to start.").font(Typo.small)
            .foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
        }
        Spacer(minLength: 0)
      }
      .card(.outline)
      .contentShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier("goals.add")
  }
}
