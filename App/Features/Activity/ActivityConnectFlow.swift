import SwiftUI

// Read-only bank onboarding, fully simulated. Four short steps in one sheet:
// choose a route, sign in to the Bridge, review the accounts found, done.
struct ConnectFlow: View {
  @Environment(AppModel.self) private var model
  @State private var step = 0
  @State private var route = ActivityRoute.bridge
  @State private var token = "DEMO-SETUP-TOKEN-0000-NOT-REAL"
  @State private var manual = Set<String>()
  private let titles = ["Choose a route", "Sign in to the Bridge", "Review accounts", "Connected"]
  // Previews and UI tests can open the flow at a later step.
  init(startAt: Int = 0) { _step = State(initialValue: min(max(0, startAt), 3)) }

  var body: some View {
    SheetScaffold(
      step == 3 ? "Accounts connected" : "Connect accounts",
      subtitle: "Step \(step + 1) of 4 · \(titles[step])",
      icon: step == 3 ? "checkmark.seal.fill" : "link", tone: step == 3 ? .kelp : .plum, width: 560,
      primary: primary, cancel: step == 3 ? "Close" : "Cancel"
    ) {
      progress
      Group {
        switch step {
        case 0: chooseRoute
        case 1: signIn
        case 2: reviewAccounts
        default: finished
        }
      }
      .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
      if step > 0 && step < 3 {
        Button("Back", systemImage: "chevron.left") { withAnimation(.snappy) { step -= 1 } }
          .buttonStyle(.puffin(.quiet, compact: true)).accessibilityIdentifier("connect.back")
      }
    }
    .animation(.snappy, value: step)
    .accessibilityIdentifier("sheet.connect")
  }

  private var primary: SheetAction {
    switch step {
    case 0:
      switch route {
      case .bridge: return SheetAction("Continue", closes: false) { step = 1 }
      // Hand off to another sheet without the scaffold dismissing it.
      case .apple: return SheetAction("Open Apple Card import", closes: false) { model.present(.appleImport) }
      case .hand: return SheetAction("Add a charge by hand", closes: false) { model.present(.charge(model.plan.newCharge())) }
      }
    case 1:
      return SheetAction("Claim token", enabled: !token.trimmingCharacters(in: .whitespaces).isEmpty, closes: false) {
        step = 2
      }
    case 2:
      let count = included.count
      return SheetAction(count == 1 ? "Connect 1 account" : "Connect \(count) accounts", enabled: count > 0, closes: false) {
        model.act(
          "Accounts connected", "Read-only and simulated. \(count) accounts will refresh on launch.",
          tone: .kelp, icon: "link.circle.fill"
        ) { $0.setLinked(true) }
        step = 3
      }
    default:
      return SheetAction("Done") {}
    }
  }

  private var feedAccounts: [Connection] { model.plan.feed.connections.filter { $0.source == .simplefin } }
  private var included: [Connection] { feedAccounts.filter { !manual.contains($0.id) } }

  // MARK: Progress

  private var progress: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 6) {
        ForEach(0..<4, id: \.self) { i in
          Capsule().fill(i <= step ? (step == 3 ? Tone.kelp.fill : Tone.plum.fill) : Palette.line)
            .frame(height: 6)
        }
      }
      .accessibilityHidden(true)
      HStack {
        Text(titles[step]).font(.system(.subheadline, design: .rounded).weight(.semibold))
          .foregroundStyle(Palette.ink)
        Spacer()
        SimBadge()
      }
    }
    .accessibilityElement(children: .combine)
    .accessibilityLabel("Step \(step + 1) of 4, \(titles[step]). Simulated.")
  }

  private var promise: some View {
    HStack(alignment: .top, spacing: Space.m) {
      Image(systemName: "lock.shield.fill").font(.title2).foregroundStyle(Tone.kelp.ink).accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 3) {
        Text("Read-only, and no bank password").font(.system(.subheadline, design: .rounded).weight(.semibold))
          .foregroundStyle(Palette.ink)
        Text("The app can see balances and transactions, never move money. It never asks for a bank password. In this prototype nothing leaves this device.")
          .font(Typo.small).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
      }
    }
    .well(.kelp)
  }

  // MARK: Step 1

  private var chooseRoute: some View {
    VStack(alignment: .leading, spacing: Space.m) {
      ForEach(ActivityRoute.allCases) { option in
        ActivityRouteTile(route: option, selected: route == option) {
          withAnimation(.snappy) { route = option }
        }
      }
      promise
    }
  }

  // MARK: Step 2

  private var signIn: some View {
    VStack(alignment: .leading, spacing: Space.m) {
      VStack(alignment: .leading, spacing: 0) {
        HStack(spacing: 6) {
          Circle().fill(Tone.coral.fill.opacity(0.7)).frame(width: 9, height: 9)
          Circle().fill(Tone.sun.fill.opacity(0.8)).frame(width: 9, height: 9)
          Circle().fill(Tone.kelp.fill.opacity(0.7)).frame(width: 9, height: 9)
          Text("SimpleFIN Bridge · in your browser").font(.caption.weight(.semibold))
            .foregroundStyle(Palette.ink2).padding(.leading, 6)
          Spacer()
          Chip("Sample", tone: .dusk, style: .outline)
        }
        .padding(10).background(Palette.well)
        Hairline()
        VStack(alignment: .leading, spacing: 10) {
          stepLine(1, "Sign in to the Bridge in a browser.")
          stepLine(2, "Pick your banks and finish their own sign-in prompts there.")
          stepLine(3, "Create a one-time setup token and paste it below.")
        }
        .padding(Space.m)
      }
      .background(RoundedRectangle(cornerRadius: Radius.inner, style: .continuous).fill(Palette.raised))
      .clipShape(RoundedRectangle(cornerRadius: Radius.inner, style: .continuous))
      .overlay(RoundedRectangle(cornerRadius: Radius.inner, style: .continuous).strokeBorder(Palette.line))
      .accessibilityElement(children: .combine)
      TextEntry(
        "Setup token", text: $token, prompt: "Paste the token",
        hint: "A demo token is filled in. It is not real and is never sent anywhere."
      )
      .accessibilityIdentifier("connect.token")
      HStack(alignment: .top, spacing: Space.s) {
        Image(systemName: "key.fill").foregroundStyle(Tone.dusk.ink).accessibilityHidden(true)
        Text("A real build would trade this token once for a read-only access link and keep it in the Keychain. Here, Claim token simply moves on.")
          .font(Typo.small).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
      }
      .well(.dusk)
    }
  }

  private func stepLine(_ n: Int, _ text: String) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 10) {
      Text("\(n)").font(Typo.round(.footnote, .bold)).foregroundStyle(Tone.plum.onFill)
        .frame(width: 22, height: 22).background(Circle().fill(Tone.plum.fill))
      Text(text).font(Typo.note).foregroundStyle(Palette.ink).fixedSize(horizontal: false, vertical: true)
    }
  }

  // MARK: Step 3

  private var reviewAccounts: some View {
    VStack(alignment: .leading, spacing: Space.m) {
      Text("The Bridge found these accounts. Include each one, or keep it manual. Opening balances are from \(snapshot.monthDay), so nothing before then is counted again.")
        .font(Typo.note).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
      VStack(spacing: 0) {
        ForEach(Array(model.plan.feed.connections.enumerated()), id: \.element.id) { index, connection in
          if index > 0 { Hairline().padding(.vertical, 10) }
          ActivityAccountRow(
            connection: connection,
            included: !manual.contains(connection.id),
            rule: connection.card.flatMap { model.plan.cardSplits[$0] }.map { $0.title(model.plan.members) }
          ) {
            if manual.contains(connection.id) { manual.remove(connection.id) } else { manual.insert(connection.id) }
          }
        }
      }
      .padding(Space.m)
      .background(RoundedRectangle(cornerRadius: Radius.inner, style: .continuous).fill(Palette.raised))
      .overlay(RoundedRectangle(cornerRadius: Radius.inner, style: .continuous).strokeBorder(Palette.line))
      Text("Choices here are kept for this sheet only in the prototype.")
        .font(.caption).foregroundStyle(Palette.ink3)
    }
  }

  // MARK: Step 4

  private var finished: some View {
    VStack(alignment: .leading, spacing: Space.m) {
      HStack(alignment: .center, spacing: Space.m) {
        Puffin(mood: .happy, size: 64)
        VStack(alignment: .leading, spacing: 4) {
          Text("\(included.count) accounts are connected, read-only.").font(Typo.serif(.title3, .semibold))
            .foregroundStyle(Palette.ink).fixedSize(horizontal: false, vertical: true)
          Text("Checking updated \(model.plan.activityCheckingConnection?.freshness.lowercased() ?? "just now").")
            .font(Typo.note).foregroundStyle(Palette.ink2)
        }
      }
      VStack(alignment: .leading, spacing: 10) {
        Overline("What happens next")
        nextLine("arrow.clockwise", "It refreshes on launch, and again when you come back after a while.")
        nextLine("bell.badge", "You only get a prompt when a bank asks to reconnect or a match is uncertain.")
        nextLine("equal.circle", "A charge the bank sends twice is never counted twice.")
        nextLine("minus.circle", "Disconnect any time from Activity. Your charges stay.")
      }
      .well()
      Button("Simulate the first update", systemImage: "arrow.triangle.2.circlepath") { model.syncBank() }
        .buttonStyle(.puffin(.secondary, compact: true)).accessibilityIdentifier("connect.sync")
    }
  }

  private func nextLine(_ icon: String, _ text: String) -> some View {
    HStack(alignment: .top, spacing: 10) {
      Image(systemName: icon).foregroundStyle(Tone.kelp.ink).frame(width: 20).accessibilityHidden(true)
      Text(text).font(Typo.note).foregroundStyle(Palette.ink).fixedSize(horizontal: false, vertical: true)
    }
  }
}

// MARK: Pieces

enum ActivityRoute: String, CaseIterable, Identifiable {
  case bridge, apple, hand
  var id: Self { self }
  var title: String {
    switch self {
    case .bridge: "SimpleFIN Bridge"
    case .apple: "Apple Card file"
    case .hand: "By hand"
    }
  }
  var detail: String {
    switch self {
    case .bridge: "Checking and most cards, with pending holds where the bank shares them. Refreshes by itself."
    case .apple: "Import the transaction file Apple Card exports. No pending holds, and you import it when you like."
    case .hand: "Type charges in as they happen. Always available, even beside a connection."
    }
  }
  var icon: String {
    switch self {
    case .bridge: "point.3.connected.trianglepath.dotted"
    case .apple: "doc.text.fill"
    case .hand: "square.and.pencil"
    }
  }
  var tone: Tone {
    switch self {
    case .bridge: .plum
    case .apple: .neutral
    case .hand: .beak
    }
  }
}

private struct ActivityRouteTile: View {
  let route: ActivityRoute
  let selected: Bool
  let action: () -> Void
  var body: some View {
    let shape = RoundedRectangle(cornerRadius: Radius.inner + 2, style: .continuous)
    Button(action: action) {
      HStack(alignment: .top, spacing: Space.m) {
        IconTile(route.icon, tone: route.tone, size: 38)
        VStack(alignment: .leading, spacing: 4) {
          HStack(spacing: 6) {
            Text(route.title).font(.system(.body, design: .rounded).weight(.semibold)).foregroundStyle(Palette.ink)
            if route == .bridge { Chip("Recommended", icon: "star.fill", tone: .kelp) }
          }
          Text(route.detail).font(Typo.small).foregroundStyle(Palette.ink2)
            .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
        }
        Spacer(minLength: 0)
        Image(systemName: selected ? "largecircle.fill.circle" : "circle")
          .font(.title3).foregroundStyle(selected ? Tone.plum.ink : Palette.ink3).accessibilityHidden(true)
      }
      .padding(Space.m)
      .background(shape.fill(selected ? Tone.plum.wash : Palette.raised))
      .overlay(shape.strokeBorder(selected ? Tone.plum.fill.opacity(0.6) : Palette.line, lineWidth: selected ? 1.5 : 1))
      .contentShape(shape)
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(selected ? .isSelected : [])
    .accessibilityIdentifier("connect.route.\(route.rawValue)")
  }
}

private struct ActivityAccountRow: View {
  let connection: Connection
  let included: Bool
  let rule: String?
  let toggle: () -> Void
  var body: some View {
    let file = connection.source == .appleCard
    HStack(alignment: .top, spacing: Space.m) {
      IconTile(
        connection.card == nil ? "building.columns.fill" : "creditcard.fill",
        tone: connection.card.map { Palette.tone(for: $0) } ?? .sea, size: 34)
      VStack(alignment: .leading, spacing: 4) {
        Text(connection.name).font(.system(.subheadline, design: .rounded).weight(.semibold))
          .foregroundStyle(Palette.ink)
        Text("\(connection.card == nil ? "Checking" : "Credit card") · opening balance \(snapshot.monthDay)")
          .font(Typo.small).foregroundStyle(Palette.ink2)
        FlowRow(spacing: 6, lineSpacing: 5) {
          if connection.pendingSupported {
            Chip("Pending available", icon: "hourglass", tone: .sun)
          } else {
            Chip("Pending unavailable", icon: "eye.slash", tone: .neutral, style: .outline)
          }
          if let rule, connection.card != nil {
            Chip("Uses your \(rule) rule", icon: "arrow.triangle.branch", tone: .plum)
          }
          if file { Chip("File import only", icon: "doc.text", tone: .neutral) }
        }
      }
      Spacer(minLength: 4)
      if file {
        Text("Import").font(.caption.weight(.semibold)).foregroundStyle(Palette.ink3).padding(.top, 6)
      } else {
        Toggle(isOn: Binding(get: { included }, set: { _ in toggle() })) {
          Text(included ? "Include" : "Manual").font(.caption.weight(.semibold)).foregroundStyle(Palette.ink2)
        }
        .toggleStyle(.switch).tint(Tone.plum.fill).fixedSize()
        .accessibilityLabel("Include \(connection.name)")
        .accessibilityValue(included ? "Included" : "Kept manual")
      }
    }
    .accessibilityElement(children: .contain)
  }
}
