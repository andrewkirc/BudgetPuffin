import Observation
import SwiftUI

// Every destination in the app. The Mac sidebar, the iPad tab bar and the
// iPhone tabs are all built from this list.
enum Place: String, CaseIterable, Identifiable, Hashable {
  case today, activity, plan, shared, cash, worth, goals, debt, safety, home, retire, events, guide
  enum Group: String, CaseIterable {
    case everyday = "Everyday"
    case longView = "The long view"
    case events = "Events"
    case help = "Help"
  }
  var id: String { rawValue }
  var title: String {
    switch self {
    case .today: "Today"
    case .activity: "Activity"
    case .plan: "Plan"
    case .shared: "Shared tab"
    case .cash: "Cash flow"
    case .worth: "Net worth"
    case .goals: "Savings goals"
    case .debt: "Debt payoff"
    case .safety: "Safety net"
    case .home: "Home"
    case .retire: "Retirement"
    case .events: "Group ledgers"
    case .guide: "Field guide"
    }
  }
  var icon: String {
    switch self {
    case .today: "sun.max.fill"
    case .activity: "creditcard.fill"
    case .plan: "calendar.badge.clock"
    case .shared: "person.2.fill"
    case .cash: "water.waves"
    case .worth: "chart.pie.fill"
    case .goals: "target"
    case .debt: "arrow.down.right.circle.fill"
    case .safety: "umbrella.fill"
    case .home: "house.fill"
    case .retire: "sun.horizon.fill"
    case .events: "person.3.fill"
    case .guide: "book.pages.fill"
    }
  }
  var blurb: String {
    switch self {
    case .today: "What you can spend, and whether checking holds"
    case .activity: "Cards, holds, the bank feed and anything to review"
    case .plan: "Expenses you are holding money for"
    case .shared: "Who owes what, and when it is due"
    case .cash: "Checking day by day, with income and bills"
    case .worth: "Everything you own and owe"
    case .goals: "What to set aside each month"
    case .debt: "When each balance reaches zero"
    case .safety: "How long cash lasts if income stops"
    case .home: "Equity and the mortgage schedule"
    case .retire: "Two futures, side by side"
    case .events: "Trips, the wedding and family costs"
    case .guide: "Every feature and where to try it"
    }
  }
  var group: Group {
    switch self {
    case .today, .activity, .plan, .shared, .cash: .everyday
    case .worth, .goals, .debt, .safety, .home, .retire: .longView
    case .events: .events
    case .guide: .help
    }
  }
  var mood: Mood {
    switch group {
    case .everyday: self == .cash ? .shore : .dawn
    case .longView: .dusk
    case .events: .shore
    case .help: .plain
    }
  }
  var tone: Tone {
    switch self {
    case .today: .beak
    case .activity: .plum
    case .plan: .sun
    case .shared: .sea
    case .cash: .sea
    case .events: .kelp
    case .guide: .neutral
    default: .dusk
    }
  }
  static func members(of group: Group) -> [Place] { allCases.filter { $0.group == group } }
}

// Every editor and flow that opens over the current page.
enum Sheet: Identifiable {
  case charge(Charge)
  case receipt(UUID?)
  case rule(Rule)
  case budget
  case schedule(Schedule)
  case cardRule(Card)
  case household
  case settle(Int)
  case memberView(Int)
  case connect
  case appleImport
  case account(Account)
  case debt(Debt)
  case ledger(Ledger)
  case entry(UUID, Entry)
  case welcome
  case reset
  var id: String {
    switch self {
    case .charge(let c): "charge-\(c.id)"
    case .receipt(let id): "receipt-\(id?.uuidString ?? "new")"
    case .rule(let r): "rule-\(r.id)"
    case .budget: "budget"
    case .schedule(let s): "schedule-\(s.id)"
    case .cardRule(let c): "card-\(c.rawValue)"
    case .household: "household"
    case .settle(let m): "settle-\(m)"
    case .memberView(let m): "member-\(m)"
    case .connect: "connect"
    case .appleImport: "apple"
    case .account(let a): "account-\(a.id)"
    case .debt(let d): "debt-\(d.id)"
    case .ledger(let l): "ledger-\(l.id)"
    case .entry(let id, let e): "entry-\(id)-\(e.id)"
    case .welcome: "welcome"
    case .reset: "reset"
    }
  }
}

enum Appearance: String, CaseIterable, Identifiable {
  case system = "Match system"
  case light = "Light"
  case dark = "Dark"
  var id: Self { self }
  var scheme: ColorScheme? {
    switch self {
    case .system: nil
    case .light: .light
    case .dark: .dark
    }
  }
}

enum PhoneTab: String, Hashable { case today, activity, plan, shared, more }
enum PlanPane: String, CaseIterable, Identifiable {
  case reserved = "Reserved"
  case cash = "Cash flow"
  var id: Self { self }
}

// The three guided demonstrations on the Today page.
enum Scenario: Int, CaseIterable, Identifiable {
  case dinner, groceries, shortfall
  var id: Int { rawValue }
  var title: String { ["Shared dinner", "Planned groceries", "Cash shortfall"][rawValue] }
  var icon: String { ["fork.knife", "cart.fill", "water.waves"][rawValue] }
  var tone: Tone { [.plum, .kelp, .sea][rawValue] }
  var summary: String {
    [
      "An $80.00 hold on the shared card posts at $96.00 with the tip. The 50/50 split carries over.",
      "A $200.00 grocery plan meets a $186.50 charge. The plan is released once, and a replay changes nothing.",
      "Spending money stays positive while checking dips below zero. Move the due dates, then cover the low point.",
    ][rawValue]
  }
  var steps: [String] {
    [
      ["Add the $80 hold", "Post with the tip"],
      ["Post the groceries", "Replay the feed"],
      ["Use real due months", "Cover the low point"],
    ][rawValue]
  }
}

// Something that deserves a look, gathered from every part of the model.
struct Attention: Identifiable {
  enum Kind {
    case review(ReviewItem)
    case proposal(Proposal)
    case reconnect(Connection)
    case shortfall
    case due(Bucket)
    case suggestions(Int)
    case notLinked
  }
  var id: String
  var kind: Kind
  var title: String
  var message: String
  var tone: Tone
  var icon: String
}

@Observable final class AppModel {
  var plan = Plan()
  var finances = Finances()
  var ledgers = Ledger.samples()

  var place = Place.today
  var sheet: Sheet?
  var toast: Toast?
  var appearance = Appearance.system
  // Long-view pages show the household or one member.
  var owner: Int?
  var ledgerID: UUID?
  var secondHome = false
  var selectedCharge: UUID?
  var focusLow = false
  var phoneTab = PhoneTab.today
  var planPane = PlanPane.reserved
  var morePath = [Place]()
  var scenario: Scenario?
  var stage = 0
  var welcomed = false
  private var history = [(Plan, Finances, [Ledger])]()

  // MARK: Navigation

  func go(_ target: Place) {
    place = target
    switch target {
    case .today:
      phoneTab = .today
    case .activity:
      phoneTab = .activity
    case .shared:
      phoneTab = .shared
    case .plan:
      phoneTab = .plan
      planPane = .reserved
    case .cash:
      phoneTab = .plan
      planPane = .cash
    default:
      phoneTab = .more
      morePath = [target]
    }
  }
  func present(_ sheet: Sheet) { self.sheet = sheet }

  // MARK: Feedback and undo

  func say(
    _ title: String, _ detail: String = "", tone: Tone = .kelp,
    icon: String = "checkmark.circle.fill", undo: Bool = false
  ) {
    toast = Toast(title: title, detail: detail, tone: tone, icon: icon, undo: undo && canUndo)
  }
  var canUndo: Bool { !history.isEmpty }
  // Call before a change the person may want to take back.
  func checkpoint() {
    history.append((plan, finances, ledgers))
    if history.count > 40 { history.removeFirst() }
  }
  func undo() {
    guard let last = history.popLast() else { return }
    (plan, finances, ledgers) = last
    toast = Toast(title: "Undone", tone: .neutral, icon: "arrow.uturn.backward.circle.fill")
  }
  // Change the plan, keep an undo step and confirm in one call.
  func act(
    _ title: String, _ detail: String = "", tone: Tone = .kelp,
    icon: String = "checkmark.circle.fill", _ change: (inout Plan) -> Void
  ) {
    checkpoint()
    change(&plan)
    say(title, detail, tone: tone, icon: icon, undo: true)
  }
  // Keep the long-view accounts in step when the household changes.
  func reconcileHousehold() {
    let ids = plan.members.map(\.id)
    finances.reconcile(ids)
    plan.seatEveryone()
    if let owner, !ids.contains(owner) { self.owner = nil }
  }

  // MARK: Bank feed (simulated)

  private func announce(_ notes: [FeedNote]) {
    guard let lead = notes.first(where: { $0.kind != .duplicate }) ?? notes.first else { return }
    let extra = notes.count - 1
    let detail = extra > 0 && lead.kind != .info ? lead.detail + " Plus \(extra) more in Activity." : lead.detail
    switch lead.kind {
    case .review:
      say(lead.title, detail, tone: .sun, icon: "questionmark.circle.fill", undo: true)
    case .reconnect:
      say(lead.title, detail, tone: .coral, icon: "bolt.horizontal.circle.fill", undo: true)
    case .duplicate:
      say(lead.title, detail, tone: .neutral, icon: "equal.circle.fill", undo: true)
    case .released, .refund:
      say(lead.title, detail, tone: .kelp, icon: "arrow.uturn.backward.circle.fill", undo: true)
    case .hold:
      say(lead.title, detail, tone: .sun, icon: "hourglass.circle.fill", undo: true)
    default:
      say(lead.title, detail, undo: true)
    }
  }
  func syncBank() {
    checkpoint()
    announce(plan.syncNext())
  }
  func importAppleCard() {
    checkpoint()
    announce(plan.importAppleCard())
  }
  func resolve(_ item: ReviewItem, accept: Bool) {
    checkpoint()
    announce([plan.resolve(item, accept: accept)])
  }

  // MARK: Charges

  func save(_ charge: Charge) {
    checkpoint()
    if let i = plan.charges.firstIndex(where: { $0.id == charge.id }) {
      plan.charges[i] = charge
    } else {
      plan.charges.insert(charge, at: 0)
    }
    say(
      charge.name,
      plan.isSolo || charge.owed == 0
        ? "\(charge.amount.usd) counts toward your spending."
        : "Your share \(charge.mine.usd), others \(charge.owed.usd).", undo: true)
  }
  func remove(charge id: UUID) {
    guard let c = plan.charges.first(where: { $0.id == id }) else { return }
    act("Removed \(c.name)", "It will not come back from a bank replay.", tone: .neutral, icon: "trash.circle.fill") {
      $0.charges.removeAll { $0.id == id }
      $0.feed.review.removeAll {
        if case .reserve(let charge, _, _, _, _) = $0.question { return charge == id }
        if case .posting(_, let hold) = $0.question { return hold == id }
        return false
      }
    }
    if selectedCharge == id { selectedCharge = nil }
  }
  func releaseHold(_ id: UUID) {
    checkpoint()
    if let note = plan.releaseHold(id) { announce([note]) }
  }

  // MARK: Reset and scenarios

  func reset() {
    history.removeAll()
    plan = Plan()
    finances = Finances()
    ledgers = Ledger.samples()
    owner = nil
    ledgerID = nil
    secondHome = false
    selectedCharge = nil
    focusLow = false
    scenario = nil
    stage = 0
    go(.today)
    say("Back to December 18", "Every edit and simulated event was cleared.", tone: .neutral, icon: "arrow.counterclockwise.circle.fill")
  }
  // Scenarios restart spending and checking. Household, card rules, long-view
  // plans and events stay as they are.
  func start(_ s: Scenario) {
    checkpoint()
    plan = plan.restarted()
    scenario = s
    stage = 1
    if s == .groceries { plan.feed.cursor = 2 }
    say("\(s.title) is ready", "Spending and checking were reset to the saved totals.", tone: .neutral, icon: "play.circle.fill")
  }
  func advanceScenario() {
    guard let s = scenario, stage >= 1, stage <= 2 else { return }
    checkpoint()
    switch (s, stage) {
    case (.dinner, _), (.groceries, 1):
      announce(plan.syncNext())
    case (.groceries, _):
      let note = plan.ingest(BankFeed.groceries)
      plan.feed.log.insert(note, at: 0)
      say("The bank sent the groceries again", "Nothing was counted twice. Spending money is still \(plan.remaining.usd).", tone: .neutral, icon: "equal.circle.fill", undo: true)
    case (.shortfall, 1):
      plan.early = false
      let view = plan.outlook
      say(
        "Future payments now arrive in March, April and May",
        "Checking first runs short on \(view.first?.date.monthDay ?? "no date"), reaching \(view.low.balance.usd).",
        tone: .coral, icon: "water.waves", undo: true)
    case (.shortfall, _):
      let needed = plan.outlook.needed
      plan.buffer += needed
      say(
        "Modeled a \(needed.usd) transfer from savings",
        "Checking now stays at or above zero. Spending money did not change.", tone: .sea,
        icon: "arrow.left.arrow.right.circle.fill", undo: true)
    }
    stage += 1
  }

  // MARK: What needs a look

  var attention: [Attention] {
    var items = [Attention]()
    if !plan.feed.linked {
      items.append(
        Attention(
          id: "link", kind: .notLinked, title: "Accounts are not connected",
          message: "Add charges by hand, or connect the sample accounts.", tone: .dusk,
          icon: "link.badge.plus"))
    }
    for item in plan.feed.review {
      switch item.question {
      case .reserve(let id, _, let name, let date, _):
        let c = plan.charges.first { $0.id == id }
        items.append(
          Attention(
            id: item.id.uuidString, kind: .review(item), title: "Is this your \(name) plan?",
            message: "\(c?.name ?? "A charge") \((c?.amount ?? 0).usd) looks like the plan for \(date.monthDay).",
            tone: .sun, icon: "questionmark.circle.fill"))
      case .posting(let txn, let hold):
        let c = plan.charges.first { $0.id == hold }
        items.append(
          Attention(
            id: item.id.uuidString, kind: .review(item), title: "One purchase or two?",
            message: "\(txn.merchant) \(txn.amount.usd) may be the final amount for your \((c?.amount ?? 0).usd) hold.",
            tone: .sun, icon: "questionmark.circle.fill"))
      }
    }
    if let proposal = plan.sharing.proposal {
      items.append(
        Attention(
          id: proposal.id.uuidString, kind: .proposal(proposal), title: "A new due date was requested",
          message: proposal.text, tone: .sea, icon: "calendar.badge.exclamationmark"))
    }
    for connection in plan.needsReconnect {
      items.append(
        Attention(
          id: "reconnect-" + connection.id, kind: .reconnect(connection),
          title: "\(connection.name) needs to be reconnected",
          message: "Its last balance is kept. A missing feed does not mean zero spending.",
          tone: .coral, icon: "bolt.horizontal.circle.fill"))
    }
    let view = plan.outlook
    if let first = view.first {
      items.append(
        Attention(
          id: "shortfall", kind: .shortfall,
          title: "Checking runs short on \(first.date.monthDay)",
          message: "It reaches \(view.low.balance.usd). A \(view.needed.usd) transfer would cover it.",
          tone: .coral, icon: "water.waves"))
    }
    if let due = plan.nextDue, due.date <= snapshot.plus(7) {
      items.append(
        Attention(
          id: "due-" + due.id, kind: .due(due),
          title: "\(plan.name(of: due.member)) owes \(due.left.usd) \(due.date.away)",
          message: "Due \(due.date.long). Record a full or partial payment when it arrives.",
          tone: .sea, icon: "person.2.fill"))
    }
    let ideas = plan.suggestions.count
    if ideas > 0 {
      items.append(
        Attention(
          id: "ideas", kind: .suggestions(ideas),
          title: ideas == 1 ? "1 charge looks recurring" : "\(ideas) charges look recurring",
          message: "Review them once and the plan keeps itself up to date.", tone: .kelp,
          icon: "repeat.circle.fill"))
    }
    return items
  }

  // MARK: Sample states for previews, screenshots and UI tests

  static func preview(_ state: String) -> AppModel {
    let model = AppModel()
    func sync(_ times: Int) { for _ in 0..<times { model.plan.syncNext() } }
    switch state {
    case "hold": sync(1)
    case "posted": sync(2)
    case "matched": sync(3)
    case "review": sync(6)
    case "busy":
      sync(6)
      model.plan.importAppleCard()
      model.plan.syncHousehold()
      model.plan.syncHousehold()
    case "late":
      sync(8)
      model.plan.importAppleCard()
    case "covered": model.plan.buffer = model.plan.outlook.needed
    case "solo": model.plan.apply(.solo)
    case "family": model.plan.apply(.family)
    case "unlinked": model.plan.setLinked(false)
    default: break
    }
    model.reconcileHousehold()
    model.toast = nil
    return model
  }
}
