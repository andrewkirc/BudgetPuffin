import Foundation

// MARK: - Bank Sync Simulation

enum BankSource: String, CaseIterable, Identifiable, Hashable {
  case simpleFIN = "SimpleFIN Bridge · Simulated"
  case appleCardImport = "Apple Card Import · Simulated"
  case manual = "Manual Entry"

  var id: Self { self }

  var shortTitle: String {
    switch self {
    case .simpleFIN: "SimpleFIN · Sim"
    case .appleCardImport: "Apple Card · Sim"
    case .manual: "Manual"
    }
  }

  var icon: String {
    switch self {
    case .simpleFIN: "building.columns"
    case .appleCardImport: "creditcard.and.123"
    case .manual: "square.and.pencil"
    }
  }
}

enum PendingCoverage: String, CaseIterable, Hashable {
  case supported = "Pending supported"
  case unavailable = "Pending unavailable"
  case importOnly = "Import only"
}

enum ConnectionHealth: String, CaseIterable, Hashable {
  case connected = "Connected"
  case needsReconnect = "Reconnect needed"
  case disconnected = "Disconnected"
}

struct BankConnection: Identifiable, Hashable {
  var id = UUID()
  var card: Card?
  var isChecking: Bool
  var accountName: String
  var institution: String
  var source: BankSource
  var pendingCoverage: PendingCoverage
  var health: ConnectionHealth
  var lastUpdatedMinutesAgo: Int
  var isSharedWithHousehold: Bool
  var isPrivateLimit: Bool

  var freshnessLabel: String {
    if lastUpdatedMinutesAgo <= 1 { return "Just now" }
    if lastUpdatedMinutesAgo < 60 { return "\(lastUpdatedMinutesAgo)m ago" }
    let hours = lastUpdatedMinutesAgo / 60
    if hours < 24 { return "\(hours)h ago" }
    let days = hours / 24
    return "\(days)d ago"
  }

  var statusSubtitle: String {
    switch health {
    case .connected:
      return "\(pendingCoverage.rawValue) · \(freshnessLabel)"
    case .needsReconnect:
      return "\(pendingCoverage.rawValue) · Reconnect needed"
    case .disconnected:
      return "\(pendingCoverage.rawValue) · Disconnected"
    }
  }

  static var defaults: [BankConnection] {
    [
      BankConnection(
        card: nil,
        isChecking: true,
        accountName: "Betterment Checking",
        institution: "Betterment",
        source: .simpleFIN,
        pendingCoverage: .supported,
        health: .connected,
        lastUpdatedMinutesAgo: 6,
        isSharedWithHousehold: false,
        isPrivateLimit: true
      ),
      BankConnection(
        card: .marriott,
        isChecking: false,
        accountName: Card.marriott.rawValue,
        institution: "American Express",
        source: .simpleFIN,
        pendingCoverage: .supported,
        health: .connected,
        lastUpdatedMinutesAgo: 4,
        isSharedWithHousehold: true,
        isPrivateLimit: true
      ),
      BankConnection(
        card: .chase,
        isChecking: false,
        accountName: Card.chase.rawValue,
        institution: "Chase",
        source: .simpleFIN,
        pendingCoverage: .supported,
        health: .connected,
        lastUpdatedMinutesAgo: 9,
        isSharedWithHousehold: false,
        isPrivateLimit: true
      ),
      BankConnection(
        card: .amex,
        isChecking: false,
        accountName: Card.amex.rawValue,
        institution: "American Express",
        source: .simpleFIN,
        pendingCoverage: .supported,
        health: .connected,
        lastUpdatedMinutesAgo: 14,
        isSharedWithHousehold: false,
        isPrivateLimit: true
      ),
      BankConnection(
        card: .apple,
        isChecking: false,
        accountName: Card.apple.rawValue,
        institution: "Apple / Goldman Sachs",
        source: .appleCardImport,
        pendingCoverage: .importOnly,
        health: .connected,
        lastUpdatedMinutesAgo: 180,
        isSharedWithHousehold: false,
        isPrivateLimit: true
      ),
      BankConnection(
        card: .capitalOne,
        isChecking: false,
        accountName: Card.capitalOne.rawValue,
        institution: "Capital One",
        source: .simpleFIN,
        pendingCoverage: .unavailable,
        health: .needsReconnect,
        lastUpdatedMinutesAgo: 1440,
        isSharedWithHousehold: false,
        isPrivateLimit: true
      ),
    ]
  }
}

struct SyncLogEntry: Identifiable, Hashable {
  var id = UUID()
  var timestamp: Date
  var source: BankSource
  var title: String
  var detail: String
  var isSimulated: Bool = true
}

// MARK: - Uncertain Match Review

struct UncertainMatch: Identifiable, Hashable {
  var id = UUID()
  var merchant: String
  var amount: Int
  var card: Card
  var date: Date
  var candidateRuleName: String
  var candidateDate: Date
  var candidateAmount: Int
  var confidenceNote: String
  var resolved: Bool = false
  var resolutionNote: String? = nil

  var amountDelta: Int { amount - candidateAmount }

  static var defaults: [UncertainMatch] {
    [
      UncertainMatch(
        merchant: "Fresh Market #104",
        amount: 19240,
        card: .chase,
        date: day(12, 19),
        candidateRuleName: "Groceries",
        candidateDate: day(12, 20),
        candidateAmount: 20000,
        confidenceNote: "$7.60 below planned Groceries · 1 day early"
      ),
      UncertainMatch(
        merchant: "Wireless AutoPay",
        amount: 6750,
        card: .chase,
        date: day(1, 1),
        candidateRuleName: "Phone",
        candidateDate: day(1, 1),
        candidateAmount: 6500,
        confidenceNote: "$2.50 above planned Phone · same due date"
      ),
    ]
  }
}

// MARK: - Recurring Expense Suggestions

struct RecurringSuggestion: Identifiable, Hashable {
  var id = UUID()
  var name: String
  var amount: Int
  var start: Date
  var frequency: Frequency
  var reason: String
  var existingRuleName: String? = nil
  var dismissed: Bool = false
  var accepted: Bool = false

  var isPending: Bool { !dismissed && !accepted }
  var isUpdate: Bool { existingRuleName != nil }

  static var defaults: [RecurringSuggestion] {
    [
      RecurringSuggestion(
        name: "Cloud & Streaming Bundle",
        amount: 2299,
        start: day(1, 4),
        frequency: .monthly,
        reason: "Detected on the 4th across the last 3 simulated statements."
      ),
      RecurringSuggestion(
        name: "Neighborhood Fitness",
        amount: 4900,
        start: day(1, 10),
        frequency: .monthly,
        reason: "Monthly membership pattern detected on Chase (simulated)."
      ),
      RecurringSuggestion(
        name: "Phone rate change",
        amount: 6800,
        start: day(1, 1),
        frequency: .monthly,
        reason: "Recent wireless bill rose from $65.00 to $68.00 — updates Phone without duplicating.",
        existingRuleName: "Phone"
      ),
    ]
  }
}

// MARK: - Checking Schedule Customization & Shortfall Diagnostics

enum CashCategory: String, CaseIterable, Identifiable, Hashable {
  case income = "Income"
  case bill = "Bills & Loans"
  case cardPayment = "Card Payments"
  case savings = "Transfers & Savings"
  case household = "Household"

  var id: Self { self }

  var icon: String {
    switch self {
    case .income: "arrow.down.circle"
    case .bill: "doc.text"
    case .cardPayment: "creditcard"
    case .savings: "banknote"
    case .household: "person.2"
    }
  }
}

enum CashEntryState: String, CaseIterable, Identifiable, Hashable {
  case included = "Included"
  case expected = "Expected"
  case cleared = "Cleared"

  var id: Self { self }

  func next() -> CashEntryState {
    switch self {
    case .included: .expected
    case .expected: .cleared
    case .cleared: .included
    }
  }
}

struct CashScheduleItem: Identifiable, Hashable {
  var id = UUID()
  var name: String
  var amount: Int
  var date: Date
  var frequency: Frequency = .once
  var category: CashCategory = .bill
  var vital: Bool = false
  var state: CashEntryState = .included
  var active: Bool = true
  var isCustom: Bool = true

  func occurrences(through end: Date) -> [Date] {
    guard active else { return [] }
    var d = date
    var n = 0
    var result = [Date]()
    while d <= end {
      result.append(d)
      n += 1
      switch frequency {
      case .once: return result
      case .monthly: d = cal.date(byAdding: .month, value: n, to: date)!
      case .weekly: d = d.plus(7)
      case .biweekly: d = d.plus(14)
      case .five: d = d.plus(35)
      }
    }
    return result
  }
}

struct EnhancedFlow: Identifiable, Hashable {
  var id: String
  var flowKey: String
  var date: Date
  var name: String
  var amount: Int
  var effectiveAmount: Int
  var balance: Int
  var category: CashCategory
  var state: CashEntryState
  var included: Bool
  var vital: Bool
  var isCustom: Bool
  var customItemID: UUID?
  var baseAmount: Int
}

struct CashScheduleOverrides: Equatable {
  var clearedKeys: Set<String> = []
  var excludedKeys: Set<String> = []
  var stateOverrides: [String: CashEntryState] = [:]
  var amountOverrides: [String: Int] = [:]
  var customItems: [CashScheduleItem] = []

  var hasModifications: Bool {
    !clearedKeys.isEmpty || !excludedKeys.isEmpty || !stateOverrides.isEmpty
      || !amountOverrides.isEmpty || !customItems.isEmpty
  }

  static func flowKey(date: Date, name: String, occurrenceIndex: Int) -> String {
    "\(Int(date.timeIntervalSince1970))|\(name)|\(occurrenceIndex)"
  }

  static func categorize(flowName: String) -> (category: CashCategory, vital: Bool) {
    let lower = flowName.lowercased()
    if lower == "opening checking" { return (.savings, true) }
    if lower.contains("savings") || lower.contains("investment") { return (.savings, false) }
    if lower.contains("paycheck") || lower.contains("reimbursement") { return (.income, true) }
    if lower.contains("household") || lower.contains("shared card") { return (.household, false) }
    if lower.contains("payment") { return (.cardPayment, true) }
    if lower.contains("mortgage") || lower.contains("electric") || lower.contains("gas and water")
      || lower.contains("hoa") || lower.contains("auto loan") || lower.contains("student loan")
    {
      return (.bill, true)
    }
    return (.bill, false)
  }

  func buildFlows(from plan: Plan) -> [EnhancedFlow] {
    let base = plan.flows
    var seenCounts = [String: Int]()
    var staged = [(sortOrder: Int, flow: EnhancedFlow)]()

    for (idx, row) in base.enumerated() {
      let stem = "\(Int(row.date.timeIntervalSince1970))|\(row.name)"
      let occ = seenCounts[stem, default: 0]
      seenCounts[stem] = occ + 1
      let key = Self.flowKey(date: row.date, name: row.name, occurrenceIndex: occ)
      let meta = Self.categorize(flowName: row.name)
      let isOpening = row.name == "Opening checking"
      let included = isOpening ? true : !excludedKeys.contains(key)
      let defaultState: CashEntryState = isOpening ? .cleared : .included
      let resolvedState: CashEntryState =
        stateOverrides[key] ?? (clearedKeys.contains(key) ? .cleared : defaultState)
      let configuredAmount = amountOverrides[key] ?? row.amount
      let effectiveAmount = included ? configuredAmount : 0

      staged.append((
        sortOrder: idx,
        flow: EnhancedFlow(
          id: key,
          flowKey: key,
          date: row.date,
          name: row.name,
          amount: configuredAmount,
          effectiveAmount: effectiveAmount,
          balance: 0,
          category: meta.category,
          state: resolvedState,
          included: included,
          vital: meta.vital,
          isCustom: false,
          customItemID: nil,
          baseAmount: row.amount
        )
      ))
    }

    var customOrder = base.count
    for item in customItems {
      let dates = item.occurrences(through: plan.end)
      for (occ, date) in dates.enumerated() {
        let key = "custom|\(item.id.uuidString)|\(occ)"
        let included = item.active && !excludedKeys.contains(key)
        let resolvedState =
          stateOverrides[key] ?? (clearedKeys.contains(key) ? .cleared : item.state)
        let configuredAmount = amountOverrides[key] ?? item.amount
        let effectiveAmount = included ? configuredAmount : 0
        staged.append((
          sortOrder: customOrder,
          flow: EnhancedFlow(
            id: key,
            flowKey: key,
            date: date,
            name: item.name,
            amount: configuredAmount,
            effectiveAmount: effectiveAmount,
            balance: 0,
            category: item.category,
            state: resolvedState,
            included: included,
            vital: item.vital,
            isCustom: true,
            customItemID: item.id,
            baseAmount: item.amount
          )
        ))
        customOrder += 1
      }
    }

    staged.sort {
      if $0.flow.date == $1.flow.date { return $0.sortOrder < $1.sortOrder }
      return $0.flow.date < $1.flow.date
    }

    var running = 0
    return staged.map { entry in
      var row = entry.flow
      running += row.effectiveAmount
      row.balance = running
      return row
    }
  }

  func buildDaily(from flows: [EnhancedFlow]) -> [EnhancedFlow] {
    flows.enumerated().compactMap { index, row in
      index + 1 == flows.count || flows[index + 1].date != row.date ? row : nil
    }
  }
}

struct ShortfallDiagnostic: Equatable {
  var firstNegative: EnhancedFlow?
  var lowestPoint: EnhancedFlow
  var endingBalance: Int
  var causingEntry: EnhancedFlow?
  var positiveSpendingDespiteShortfall: Bool

  var hasShortfall: Bool { lowestPoint.balance < 0 }
  var shortfallAmount: Int { max(0, -lowestPoint.balance) }
}

// MARK: - Household & Settlement Extensions

enum HouseholdPreset: String, CaseIterable, Identifiable, Hashable {
  case solo = "Solo"
  case couple = "Couple"
  case family = "Family"

  var id: Self { self }

  var subtitle: String {
    switch self {
    case .solo: "Personal budget only"
    case .couple: "You + 1 household member"
    case .family: "You + 2 household members"
    }
  }

  var members: [Member] {
    switch self {
    case .solo:
      [Member(id: 0, name: "You")]
    case .couple:
      [Member(id: 0, name: "You"), Member(id: 1, name: "Member 2")]
    case .family:
      [
        Member(id: 0, name: "You"),
        Member(id: 1, name: "Member 2"),
        Member(id: 2, name: "Member 3"),
      ]
    }
  }
}

struct MemberProfileMeta: Hashable {
  var appleAccount: String
  var syncEnabled: Bool = true
  var sharePersonalLimits: Bool = false
  var accentIndex: Int = 0

  static func defaultMeta(for memberID: Int) -> MemberProfileMeta {
    switch memberID {
    case 0:
      MemberProfileMeta(
        appleAccount: "alex@icloud.example",
        syncEnabled: true,
        sharePersonalLimits: false,
        accentIndex: 0
      )
    case 1:
      MemberProfileMeta(
        appleAccount: "jordan@icloud.example",
        syncEnabled: true,
        sharePersonalLimits: false,
        accentIndex: 1
      )
    default:
      MemberProfileMeta(
        appleAccount: "member\(memberID + 1)@icloud.example",
        syncEnabled: true,
        sharePersonalLimits: false,
        accentIndex: memberID % 4
      )
    }
  }
}

enum SettlementCycle: String, CaseIterable, Identifiable, Hashable {
  case december = "Dec 21"
  case january = "Jan 21"
  case future = "Future"

  var id: Self { self }

  var dueDate: Date {
    switch self {
    case .december: day(12, 21)
    case .january: day(1, 21)
    case .future: day(2, 21)
    }
  }
}

struct SettlementRecord: Identifiable, Hashable {
  var id = UUID()
  var date: Date
  var fromMemberId: Int
  var amount: Int
  var cycle: SettlementCycle
  var note: String
}

struct ChargeDueOverride: Identifiable, Hashable {
  var id: UUID
  var settlementDueDate: Date
  var note: String = ""
}

// MARK: - Puffin Mood, Notice & Appearance

enum PuffinMood: String, Equatable, Hashable {
  case calmWaters
  case watchfulTide
  case jugglingHold
  case underBudgetCatch
  case needsReview
  case overBudget
  case settled
}

enum NoticeKind: Equatable, Hashable {
  case info
  case success
  case warning
}

enum AppearanceChoice: String, CaseIterable, Identifiable, Hashable {
  case system = "Auto"
  case light = "Light"
  case dark = "Dark"

  var id: Self { self }

  var icon: String {
    switch self {
    case .system: "circle.lefthalf.filled"
    case .light: "sun.max"
    case .dark: "moon.stars"
    }
  }
}

// MARK: - Navigation

enum AppSection: String, CaseIterable, Identifiable, Hashable {
  case today = "Today"
  case activity = "Card Activity"
  case cashFlow = "Cash Flow"
  case shared = "Shared Tab"
  case planned = "Planned"
  case worth = "Net Worth"
  case goals = "Savings Goals"
  case debt = "Debt Payoff"
  case reserves = "Emergency Fund"
  case mortgage = "Mortgage"
  case retire = "Retirement"
  case groups = "Group Ledgers"

  var id: Self { self }

  static let everyday: [AppSection] = [.today, .activity, .cashFlow, .shared, .planned]
  static let planning: [AppSection] = [.worth, .goals, .debt, .reserves, .mortgage, .retire]
  static let events: [AppSection] = [.groups]

  var isEveryday: Bool { Self.everyday.contains(self) }
  var isPlanning: Bool { Self.planning.contains(self) }
  var isEvents: Bool { Self.events.contains(self) }

  var icon: String {
    switch self {
    case .today: "calendar"
    case .activity: "creditcard"
    case .cashFlow: "chart.xyaxis.line"
    case .shared: "person.2"
    case .planned: "repeat"
    case .worth: "chart.pie"
    case .goals: "target"
    case .debt: "percent"
    case .reserves: "umbrella"
    case .mortgage: "house"
    case .retire: "sun.horizon"
    case .groups: "person.3"
    }
  }

  var shortTitle: String {
    switch self {
    case .today: "Today"
    case .activity: "Cards"
    case .cashFlow: "Cash"
    case .shared: "Shared"
    case .planned: "Planned"
    case .worth: "Worth"
    case .goals: "Goals"
    case .debt: "Debt"
    case .reserves: "Reserves"
    case .mortgage: "Home"
    case .retire: "Retire"
    case .groups: "Groups"
    }
  }
}
