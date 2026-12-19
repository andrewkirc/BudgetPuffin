import SwiftUI

// A one-minute setup in a single sheet. Every step can be skipped.
struct WelcomeFlow: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  @Environment(\.deck) private var deck
  @State private var step: Int
  @State private var names = [Int: String]()
  @State private var linking = WelcomeLink.sample
  @State private var cap = 0
  @State private var end = horizon
  @State private var percent = 75.0
  @State private var loaded = false

  // `step` lets a snapshot or test open the flow on any step.
  init(step: Int = 0) { _step = State(initialValue: min(3, max(0, step))) }

  private let titles = ["Who shares this budget?", "What stays private?", "Connect accounts", "Budget basics"]
  private let subtitles = [
    "Pick the household. You can change it later.",
    "Choose what the others can see. The shared tab is always shared.",
    "A simulation. No real bank is contacted.",
    "These set what you can spend each day.",
  ]
  private let icons = ["person.2.fill", "lock.fill", "link.badge.plus", "slider.horizontal.3"]

  private var members: [Member] { model.plan.members }
  private var namesValid: Bool {
    let cleaned = members.map { (names[$0.id] ?? $0.name).trimmingCharacters(in: .whitespaces) }
    return !cleaned.contains("") && Set(cleaned.map { $0.lowercased() }).count == cleaned.count
  }
  private var draft: Plan {
    var p = model.plan
    p.cap = cap
    p.end = end
    p.weekendPercent = Int(percent)
    return p
  }

  var body: some View {
    SheetScaffold(
      titles[step], subtitle: subtitles[step], icon: icons[step], tone: .beak, width: 560,
      primary: SheetAction(step == 3 ? "Start" : "Continue", enabled: step == 0 ? namesValid : step == 3 ? cap > 0 : true, closes: step == 3) {
        forward()
      },
      cancel: "Not now"
    ) {
      progress
      Group {
        switch step {
        case 0: whoStep
        case 1: privacyStep
        case 2: connectStep
        default: budgetStep
        }
      }
      .transition(.opacity)
      navigation
    }
    .onAppear { load() }
    .accessibilityIdentifier("sheet.welcome")
  }

  // MARK: Pieces

  private var progress: some View {
    HStack(spacing: Space.m) {
      Puffin(mood: step == 3 ? .proud : .happy, size: 44)
      VStack(alignment: .leading, spacing: 6) {
        HStack(spacing: 6) {
          ForEach(0..<4, id: \.self) { i in
            Capsule().fill(i <= step ? Tone.beak.fill : Palette.line)
              .frame(width: i == step ? 26 : 10, height: 8)
              .animation(.snappy, value: step)
          }
        }.accessibilityHidden(true)
        Text("Step \(step + 1) of 4").font(Typo.small).foregroundStyle(Palette.ink2)
      }
      Spacer(minLength: 0)
    }
    .accessibilityElement(children: .combine)
    .accessibilityLabel("Step \(step + 1) of 4")
    .accessibilityIdentifier("welcome.progress")
  }

  private var navigation: some View {
    VStack(spacing: Space.s) {
      HStack {
        if step > 0 {
          Button("Back") { back() }.buttonStyle(.puffin(.quiet, compact: true))
            .accessibilityIdentifier("welcome.back")
        }
        Spacer()
        Button(step == 3 ? "Skip and use defaults" : "Skip this step") { skip() }
          .buttonStyle(.puffin(.quiet, compact: true)).accessibilityIdentifier("welcome.skip")
      }
      Hairline()
      Button("Explore the sample instead") {
        model.welcomed = true
        dismiss()
      }
      .buttonStyle(.puffin(.secondary, compact: true, wide: true))
      .accessibilityIdentifier("welcome.explore")
    }
  }

  // MARK: Step 1 · household

  private var whoStep: some View {
    VStack(alignment: .leading, spacing: Space.m) {
      VStack(spacing: Space.s) {
        ForEach(HouseholdKind.allCases) { kind in
          WelcomeChoice(
            icon: icon(kind), tone: .sea, title: kind.rawValue, detail: detail(kind),
            selected: model.plan.kind == kind,
            preview: kind.size == 1 ? "1" : "\(kind.size)"
          ) { choose(kind) }
            .accessibilityIdentifier("welcome.kind.\(kind.size)")
        }
      }
      VStack(alignment: .leading, spacing: Space.s) {
        Overline("Names")
        ForEach(members) { m in
          HStack(spacing: Space.m) {
            Avatar(m, size: 34)
            TextEntry(
              m.id == Member.owner ? "Your name" : "Person \(m.id + 1)",
              text: Binding(get: { names[m.id] ?? m.name }, set: { names[m.id] = $0 }),
              prompt: "Display name")
          }
        }
        if !namesValid {
          Label("Each name must be different and not empty.", systemImage: "exclamationmark.circle.fill")
            .font(Typo.small).foregroundStyle(Tone.coral.ink)
        }
        Label(
          model.plan.isSolo
            ? "Just you. Shared splits stay out of the way."
            : "Each person will sign in with their own Apple Account. Simulated here.",
          systemImage: model.plan.isSolo ? "person.fill" : "person.badge.key.fill"
        )
        .font(Typo.small).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
        if !model.plan.isSolo { SimBadge() }
      }
      .well()
    }
  }
  private func icon(_ kind: HouseholdKind) -> String {
    switch kind {
    case .solo: "person.fill"
    case .couple: "person.2.fill"
    case .family: "figure.2.and.child.holdinghands"
    }
  }
  private func detail(_ kind: HouseholdKind) -> String {
    switch kind {
    case .solo: "Your own spending, no shared tab."
    case .couple: "Shared cards split between two."
    case .family: "Four people, one shared tab."
    }
  }
  private func choose(_ kind: HouseholdKind) {
    withAnimation(.snappy) {
      let blocked = !model.plan.blockers(for: kind).isEmpty
      model.plan.apply(kind)
      model.reconcileHousehold()
      names = Dictionary(uniqueKeysWithValues: model.plan.members.map { ($0.id, names[$0.id] ?? $0.name) })
      if blocked {
        model.say("Household kept", "Charges already involve the other members, so it cannot shrink.", tone: .sun, icon: "exclamationmark.circle.fill")
      }
    }
  }

  // MARK: Step 2 · privacy

  private var privacyStep: some View {
    @Bindable var model = model
    return VStack(alignment: .leading, spacing: Space.s) {
      HStack(spacing: Space.s) {
        IconTile("lock.fill", tone: .sea, size: 30)
        VStack(alignment: .leading, spacing: 1) {
          Text("The shared tab").font(.system(.subheadline, design: .rounded).weight(.semibold)).foregroundStyle(Palette.ink)
          Text("Always shared. It is how splits work.").font(Typo.small).foregroundStyle(Palette.ink2)
        }
        Spacer()
        Chip("Always", icon: "person.2.fill", tone: .sea)
      }
      .well(.sea).accessibilityElement(children: .combine)
      VStack(alignment: .leading, spacing: 0) {
        Text("Switch on what others can see. Off means only you.").font(Typo.small).foregroundStyle(Palette.ink2)
          .padding(.bottom, Space.s)
        ToggleRow("Daily allowance", subtitle: "What you can spend each day.", isOn: $model.plan.sharing.access.allowance, tone: .sea)
          .accessibilityIdentifier("welcome.access.allowance")
        Hairline()
        ToggleRow("Checking forecast", subtitle: "Your balance and bills ahead.", isOn: $model.plan.sharing.access.checking, tone: .sea)
          .accessibilityIdentifier("welcome.access.checking")
        Hairline()
        ToggleRow("Card balances", subtitle: "What is owed on each card.", isOn: $model.plan.sharing.access.cards, tone: .sea)
          .accessibilityIdentifier("welcome.access.cards")
        Hairline()
        ToggleRow("Long-view accounts", subtitle: "Net worth, goals and retirement.", isOn: $model.plan.sharing.access.longView, tone: .sea)
          .accessibilityIdentifier("welcome.access.longview")
        Hairline()
        ToggleRow("Events", subtitle: "Trip, wedding and family ledgers.", isOn: $model.plan.sharing.access.events, tone: .sea)
          .accessibilityIdentifier("welcome.access.events")
      }
      .well()
    }
  }

  // MARK: Step 3 · accounts

  private var connectStep: some View {
    VStack(alignment: .leading, spacing: Space.m) {
      VStack(spacing: Space.s) {
        ForEach(WelcomeLink.allCases) { option in
          WelcomeChoice(
            icon: option.icon, tone: .dusk, title: option.title, detail: option.detail,
            selected: linking == option, badge: option.simulated
          ) { withAnimation(.snappy) { linking = option } }
            .accessibilityIdentifier("welcome.link.\(option.rawValue)")
        }
      }
      VStack(alignment: .leading, spacing: 6) {
        Label("Read-only. The app never asks for a bank password.", systemImage: "eye.fill")
        Label("Nothing leaves this device.", systemImage: "iphone")
      }
      .font(Typo.note).foregroundStyle(Palette.ink)
      .well(.kelp)
    }
  }

  // MARK: Step 4 · budget

  private var budgetStep: some View {
    let plan = draft
    let view = plan.outlook
    return VStack(alignment: .leading, spacing: Space.m) {
      VStack(alignment: .leading, spacing: Space.s) {
        HStack(alignment: .top, spacing: Space.s) {
          StatTile("Per weekday", cents: plan.weekday, caption: "\(plan.weekdays) weekdays", tone: .beak)
          StatTile("Per weekend", cents: plan.weekend, caption: "two days")
        }
        Hairline()
        LedgerLine(
          view.covered ? "Checking stays above zero" : "Checking low point · \(view.low.date.monthDay)",
          view.low.balance, tone: view.covered ? .kelp : .coral)
      }
      .well(.sun, padding: Space.m + 2).accessibilityIdentifier("welcome.preview")
      AmountField("Total budget", cents: $cap, hint: "Covers your share of card charges and every planned expense.")
        .accessibilityIdentifier("welcome.cap")
      DateRow("Plan through", date: $end, range: day(1, 21)...horizon)
      VStack(alignment: .leading, spacing: 6) {
        HStack {
          Text("Weekends get \(Int(percent))%").font(.system(.body, design: .rounded).weight(.semibold))
            .foregroundStyle(Palette.ink)
          Spacer()
          Text("Weekdays \(100 - Int(percent))%").font(Typo.note).foregroundStyle(Palette.ink2)
        }.monospacedDigit()
        Slider(value: $percent, in: 0...100, step: 5).tint(Tone.beak.fill)
          .accessibilityLabel("Weekend share").accessibilityValue("\(Int(percent)) percent")
          .accessibilityIdentifier("welcome.weekend")
      }
      .well()
    }
  }

  // MARK: Flow

  private func load() {
    guard !loaded else { return }
    loaded = true
    names = Dictionary(uniqueKeysWithValues: members.map { ($0.id, $0.name) })
    linking = model.plan.feed.linked ? .sample : .manual
    cap = model.plan.cap
    end = model.plan.end
    percent = Double(model.plan.weekendPercent)
  }
  private func go(to next: Int) { withAnimation(.smooth(duration: 0.3)) { step = next } }
  private func forward() {
    switch step {
    case 0:
      let people = members.map { m in
        Member(id: m.id, name: (names[m.id] ?? m.name).trimmingCharacters(in: .whitespaces))
      }
      model.plan.setHousehold(people)
      model.reconcileHousehold()
      go(to: model.plan.isSolo ? 2 : 1)
    case 1: go(to: 2)
    case 2:
      model.plan.setLinked(linking == .sample)
      go(to: 3)
    default:
      model.plan.cap = cap
      model.plan.end = end
      model.plan.weekendPercent = Int(percent)
      model.welcomed = true
      model.say("You are set", "\(model.plan.weekday.usd) per weekday and \(model.plan.weekend.usd) per weekend.")
    }
  }
  private func back() { go(to: step == 2 && model.plan.isSolo ? 0 : step - 1) }
  private func skip() {
    switch step {
    case 0: go(to: model.plan.isSolo ? 2 : 1)
    case 3:
      model.welcomed = true
      dismiss()
    default: go(to: step + 1)
    }
  }
}

private enum WelcomeLink: String, CaseIterable, Identifiable {
  case sample, apple, manual
  var id: String { rawValue }
  var icon: String {
    switch self {
    case .sample: "building.columns.fill"
    case .apple: "applelogo"
    case .manual: "pencil.and.list.clipboard"
    }
  }
  var title: String {
    switch self {
    case .sample: "Use the sample SimpleFIN accounts"
    case .apple: "Import an Apple Card file later"
    case .manual: "Enter charges by hand"
    }
  }
  var detail: String {
    switch self {
    case .sample: "Holds, postings and refunds arrive on their own."
    case .apple: "Bank sync stays off. Import a statement in Activity."
    case .manual: "Nothing arrives by itself. You add each charge."
    }
  }
  var simulated: Bool { self != .manual }
}

private struct WelcomeChoice: View {
  let icon: String
  let tone: Tone
  let title: String
  let detail: String
  let selected: Bool
  var preview: String?
  var badge = false
  let action: () -> Void
  var body: some View {
    Button(action: action) {
      HStack(spacing: Space.m) {
        IconTile(icon, tone: tone, size: 44)
        VStack(alignment: .leading, spacing: 3) {
          Text(title).font(Typo.cardTitle).foregroundStyle(Palette.ink)
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
          Text(detail).font(Typo.small).foregroundStyle(Palette.ink2)
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
          if badge { SimBadge().padding(.top, 2) }
        }
        Spacer(minLength: Space.s)
        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
          .font(.title3).foregroundStyle(selected ? tone.fill : Palette.line)
          .accessibilityHidden(true)
      }
      .padding(Space.m).frame(maxWidth: .infinity, alignment: .leading)
      .background(
        RoundedRectangle(cornerRadius: Radius.inner, style: .continuous)
          .fill(selected ? tone.wash : Palette.well)
      )
      .overlay(
        RoundedRectangle(cornerRadius: Radius.inner, style: .continuous)
          .strokeBorder(selected ? tone.fill : Color.clear, lineWidth: 2)
      )
      .contentShape(RoundedRectangle(cornerRadius: Radius.inner, style: .continuous))
    }
    .buttonStyle(.plain)
    .accessibilityLabel(title)
    .accessibilityValue(selected ? "Selected" : "")
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}
