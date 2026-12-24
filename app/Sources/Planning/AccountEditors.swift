// SPDX-License-Identifier: MPL-2.0
import SwiftUI

// How fresh a bank balance is, in words. With the bank's name, that says where it's from.
private func bankNote(_ updated: Date, live: Bool, from bank: String?, now: Date) -> String {
  guard live else {
    return "Last from bank \(updated.formatted(date: .abbreviated, time: .omitted))"
  }
  let ago =
    now.timeIntervalSince(updated) < 60
    ? "just now"
    : updated.formatted(.relative(presentation: .numeric).locale(Locale(identifier: "en_US")))
  return (bank ?? "From bank") + ", updated " + ago
}
func bankNote(_ account: Account, _ feed: BankFeed, from bank: String? = nil, now: Date = .now)
  -> String?
{
  guard account.bankAccount != nil, let updated = account.bankUpdated else { return nil }
  return bankNote(updated, live: feed.updates(account), from: bank, now: now)
}
func bankNote(_ debt: Debt, _ feed: BankFeed, from bank: String? = nil, now: Date = .now)
  -> String?
{
  guard debt.bankAccount != nil, let updated = debt.bankUpdated else { return nil }
  return bankNote(updated, live: feed.updates(debt), from: bank, now: now)
}

// The percent editor writes nil for the default, so later changes to it still apply.
private func percent(_ value: Binding<Int?>, default standard: Int) -> Binding<Int> {
  Binding(
    get: { value.wrappedValue ?? standard },
    set: { value.wrappedValue = $0 == standard ? nil : $0 })
}

struct AccountEditor: View {
  @Binding var f: Finances
  let plan: Plan
  @State var a: Account
  private let opened: Account
  @State private var balance: String
  @State private var monthly: String
  @State private var locked: String
  @State private var more: Bool
  @State private var listed: Bool

  init(f: Binding<Finances>, plan: Plan, a: Account) {
    _f = f
    self.plan = plan
    _a = State(initialValue: a)
    opened = a
    _balance = State(initialValue: raw(a.balance))
    _monthly = State(initialValue: raw(a.contribution ?? 0))
    _locked = State(initialValue: raw(a.locked))
    _more = State(
      initialValue: a.locked > 0 || !a.holdings.isEmpty || a.contribution != nil
        || a.yearlyReturn != nil)
    _listed = State(initialValue: a.bankHoldings.map { $0.count <= 10 } ?? false)
  }

  private var exists: Bool { f.accounts.contains { $0.id == a.id } }
  private var fromBank: Bool { plan.feed.supplies(a) }
  private var scheduled: Contributions { f.contributions(to: a, plan) }

  // The account as it would be saved, or nil while something can't be used.
  private var draft: Account? {
    var result = a
    result.name = a.name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !result.name.isEmpty, let held = centsOrZero(locked), held >= 0,
      let saved = centsOrZero(monthly), saved >= 0
    else { return nil }
    if !fromBank {
      guard let amount = centsOrZero(balance), amount >= 0 || a.balance < 0 else { return nil }
      result.balance = amount
    }
    result.locked = a.kind == .cash ? held : 0
    if !scheduled.scheduled { result.contribution = saved > 0 && a.kind.saved ? saved : nil }
    guard result.locked <= max(0, result.balance), a.holdings.isEmpty || a.kind.invested,
      a.holdings.allSatisfy({
        !$0.symbol.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.units > 0
      })
    else { return nil }
    return result
  }

  var body: some View {
    let footer = EditFooter(
      exists: exists, valid: draft != nil,
      remove: { f.accounts.removeAll { $0.id == a.id } },
      save: {
        guard let draft else { return }
        f.save(draft, opened: opened)
      },
      question: "Delete \(a.name.isEmpty ? "this account" : a.name)?",
      explanation: removal)
    WealthSheet(title: exists ? "Edit account" : "Add account", footer: footer) {
      TextField("Name", text: $a.name, prompt: Text("Such as Rainy day fund"))
        .accessibilityLabel("Account name")
      LabeledContent("Type") {
        NamePicker("Type", selection: $a.kind, shows: a.kind.title) {
          ForEach(AssetKind.allCases, id: \.self) { Text($0.title).tag($0) }
        }.labelsHidden()
      }
      if fromBank {
        LabeledContent("Balance", value: a.balance.usd).monospacedDigit().font(.headline)
        if let note = bankNote(a, plan.feed, from: plan.feed.origin(of: a.bankAccount)) {
          small(note)
        }
        Button("Stop updating from the bank") {
          // Only the draft changes here. Saving it also stops the bank adding it again.
          a.stopBankUpdates()
          balance = raw(a.balance)
        }.buttonStyle(.quiet)
      } else {
        MoneyField(
          a.holdings.isEmpty || a.bankAccount != nil ? "Balance" : "Cash besides holdings",
          text: $balance,
          note: a.bankAccount == nil ? nil : "You can edit this while the bank isn’t updating it.",
          allowsNegative: a.balance < 0)
        if let note = bankNote(a, plan.feed) { small(note) }
      }
      if !a.holdingLines.isEmpty { bankHoldings }
      Divider()
      DisclosureGroup(isExpanded: $more) {
        VStack(alignment: .leading, spacing: 15) { options }.padding(.top, 14)
      } label: {
        Text("More options").font(.headline).oneLine().tappable(.leading)
          .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
      }.closeTargetGap()
    }
  }

  private var removal: String {
    var text = "This removes \(a.value.usd)"
    text +=
      a.target > 0 ? ", its goal and its history from Savings." : " and its history from Savings."
    if plan.schedules.contains(where: { $0.saveTo == a.id }) {
      text += " Payments that save into it stay in your schedule."
    }
    return text + " Your real account doesn’t change."
  }

  private func small(_ text: String) -> some View {
    Text(text).font(.callout).foregroundStyle(Color.subtle)
      .fixedSize(horizontal: false, vertical: true)
  }

  @ViewBuilder private var options: some View {
    if !plan.isSolo {
      LabeledContent("Owner") {
        NamePicker("Owner", selection: $a.owner, shows: plan.members.first { $0.id == a.owner }?.name ?? "") {
          ForEach(plan.members) { Text($0.name).tag($0.id) }
        }.labelsHidden()
      }
    }
    if a.kind.saved {
      if scheduled.scheduled {
        LabeledContent("Added each month", value: scheduled.monthly.usd).monospacedDigit()
        small(scheduled.note)
      } else {
        MoneyField(
          "Added each month", text: $monthly,
          note:
            "Used for the forecast. A repeating payment that saves into this account replaces it while it runs."
        )
      }
      Input(
        a.kind == .cash ? "Yearly interest (%)" : "Yearly return (%)",
        percent($a.yearlyReturn, default: a.kind.invested ? f.rate : 0), 2, -2000...2000)
      small(
        a.kind == .cash
          ? "Your bank calls this APY."
          : a.yearlyReturn == nil
            ? "Follows the return on the Retirement page."
            : "Replaces the \(rateText(f.rate)) on the Retirement page for this account.")
    }
    if a.kind == .cash {
      MoneyField(
        "Keep out of the emergency fund", text: $locked,
        note: "Money here that you’ve promised to something else.")
      if let held = centsOrZero(locked), let total = fromBank ? a.balance : centsOrZero(balance),
        held > max(0, total)
      {
        Label("This is more than the balance.", systemImage: "exclamationmark.circle")
          .font(.callout).foregroundStyle(Color.coral)
      }
    }
    // The bank's own list takes the place of one typed by hand, which is kept. That one still
    // has to go before the type can change, so then it shows either way.
    if a.kind.invested ? a.bankHoldings == nil : !a.holdings.isEmpty { holdings }
  }

  private var bankHoldings: some View {
    let lines = a.holdingLines
    return DisclosureGroup(isExpanded: $listed) {
      VStack(alignment: .leading, spacing: 10) {
        ForEach(lines.indices, id: \.self) { i in
          HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
              Text(lines[i].title)
              if let detail = lines[i].detail { small(detail) }
            }
            Spacer(minLength: 12)
            if let cents = lines[i].cents { Text(cents.usd).monospacedDigit() }
          }.accessibilityElement(children: .combine)
        }
        if lines.allSatisfy({ $0.cents == nil }) {
          small("The bank’s prices don’t add up to this balance right now, so they’re left out.")
        } else if let date = a.holdingsDate {
          small(
            "Prices as of \(date.formatted(date: .abbreviated, time: .omitted)). The balance is newer."
          )
        }
        if !fromBank {
          small("This is the bank’s last list. A new balance removes it.")
          Button("Remove this list") { a.bankHoldings = nil }.buttonStyle(.quiet)
        }
      }.padding(.vertical, 12)
    } label: {
      Text(plural(a.bankHoldings?.count ?? 0, "holding")).font(.headline).oneLine().tappable(.leading)
        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
    }.closeTargetGap(3)  // Any more, and it reaches the button above.
  }

  private var holdings: some View {
    VStack(alignment: .leading, spacing: 12) {
      Divider()
      HeadingRow {
        Text("Holdings").font(.headline)
      } action: {
        Button("Add holding", systemImage: "plus") {
          a.holdings.append(Holding(symbol: "", units: 0, price: 0))
        }.disabled(!a.kind.invested).help("Add holding")
      }
      small(
        !a.kind.invested
          ? "Remove holdings before changing the account type."
          : a.bankAccount != nil
            ? "For your reference. The bank balance already includes these."
            : "Enter a symbol, units and price for each one. Update prices yourself. Their value adds to the balance."
      )
      ForEach($a.holdings) { $h in
        let id = h.id
        let name = h.symbol.isEmpty ? "holding" : h.symbol
        VStack(spacing: 10) {
          HStack {
            TextField("Symbol", text: $h.symbol).accessibilityLabel("Symbol")
            Text(h.value.usd).monospacedDigit()
            Button(role: .destructive) {
              a.holdings.removeAll { $0.id == id }
            } label: {
              Label("Remove \(name)", systemImage: "minus.circle").labelStyle(.iconOnly).tappable()
            }.help("Remove holding")
          }
          Input("Units", $h.units, 6, 0...999_999_999_999)
          Input("Price ($)", $h.price, 2, 0...99_999_999)
        }.folio()
          // Every holding has the same fields, so say which one they belong to.
          .accessibilityElement(children: .contain).accessibilityLabel(name)
      }
      if !a.holdings.isEmpty && a.bankAccount == nil {
        LabeledContent("Account total", value: ((centsOrZero(balance) ?? 0) + a.holdingsValue).usd)
          .font(.headline).monospacedDigit()
      }
    }
  }
}

// A goal is an amount, and maybe a date, for one account.
struct GoalEditor: View {
  @Binding var f: Finances
  let plan: Plan
  @State private var a: Account
  @State private var target: String
  @State private var monthly: String
  private let isNew: Bool

  init(f: Binding<Finances>, plan: Plan, a: Account) {
    _f = f
    self.plan = plan
    _a = State(initialValue: a)
    _target = State(initialValue: raw(a.target))
    _monthly = State(initialValue: raw(a.contribution ?? 0))
    isNew = a.target == 0
  }

  private var known: Bool { f.accounts.contains { $0.id == a.id } }
  private var free: [Account] {
    f.accounts.filter { $0.kind.saved && $0.target == 0 && $0.owner == a.owner }
  }

  private var draft: Account? {
    var result = a
    result.name = a.name.trimmingCharacters(in: .whitespacesAndNewlines)
    let saved = centsOrZero(monthly)
    guard !result.name.isEmpty, let goal = parse(target), goal > 0, let saved, saved >= 0 else {
      return nil
    }
    result.target = goal
    if !f.contributions(to: a, plan).scheduled { result.contribution = saved > 0 ? saved : nil }
    return result
  }

  var body: some View {
    let footer = EditFooter(
      exists: known && !isNew, valid: draft != nil,
      remove: {
        guard let i = f.accounts.firstIndex(where: { $0.id == a.id }) else { return }
        f.accounts[i].target = 0
        f.accounts[i].targetDate = nil
      },
      save: {
        guard let draft else { return }
        f.save(draft, opened: a)
      },
      action: "Remove goal", question: "Remove the goal for \(a.name)?",
      explanation: "The account and its \(a.value.usd) stay on your Savings page.")
    WealthSheet(title: isNew ? "Add goal" : a.name, footer: footer) {
      if isNew && !plan.isSolo {
        LabeledContent("Whose goal") {
          NamePicker(
            "Whose goal", selection: Binding(get: { a.owner }, set: give),
            shows: plan.members.first { $0.id == a.owner }?.name ?? ""
          ) {
            ForEach(plan.members) { Text($0.name).tag($0.id) }
          }.labelsHidden()
        }
      }
      if isNew && !free.isEmpty {
        LabeledContent("Save it in") {
          NamePicker(
            "Save it in", selection: Binding(get: { a.id }, set: choose),
            shows: free.first { $0.id == a.id }?.name ?? "A new account"
          ) {
            Text("A new account").tag(known ? UUID.none : a.id)
            ForEach(free) { Text("\($0.name) · \($0.value.wholeUSD)").tag($0.id) }
          }.labelsHidden()
        }
      }
      if !known {
        TextField("Name", text: $a.name, prompt: Text("What are you saving for?"))
          .accessibilityLabel("Goal name")
      }
      MoneyField("Goal amount", text: $target, allowsZero: false)
      if known { note("\(a.value.usd) saved so far.") }
      Toggle(
        "Set a date",
        isOn: Binding(
          get: { a.targetDate != nil },
          set: { a.targetDate = $0 ? cal.date(byAdding: .year, value: 1, to: plan.today) : nil })
      ).toggleStyle(.row)
      if let date = a.targetDate {
        DatePicker(
          "Reach it by",
          selection: Binding(get: { date }, set: { a.targetDate = cal.startOfDay(for: $0) }),
          in: min(plan.today, date)..., displayedComponents: .date)
      }
      let pace = f.contributions(to: a, plan)
      if pace.scheduled {
        LabeledContent("Added each month", value: pace.monthly.usd).monospacedDigit()
        note(pace.note)
      } else {
        MoneyField("Added each month", text: $monthly)
      }
      if let draft { result(draft) }
    }
  }

  // Another person's goal can't go in this person's account.
  private func give(_ owner: Int) {
    if known { choose(.none) }
    a.owner = owner
  }

  private func choose(_ id: UUID) {
    if let account = f.accounts.first(where: { $0.id == id }) {
      a = account
    } else {
      a = Account(name: "", owner: a.owner, kind: .cash)
    }
    monthly = raw(a.contribution ?? 0)
  }

  private func note(_ text: String) -> some View {
    Text(text).font(.callout).foregroundStyle(Color.subtle)
      .fixedSize(horizontal: false, vertical: true)
  }

  // The answer updates as the amounts change.
  private func result(_ draft: Account) -> some View {
    let outlook = f.goal(draft, plan)
    return VStack(alignment: .leading, spacing: 8) {
      GoalStatus(outlook: outlook)
      ForEach(outlook.lines(from: plan.today, date: draft.targetDate), id: \.self) { Text($0) }
      if let needed = outlook.needed, outlook.status == .behind, outlook.due ?? 0 >= 1,
        !f.contributions(to: draft, plan).scheduled
      {
        let amount = (needed + 99) / 100 * 100
        Button {
          monthly = raw(amount)
        } label: {
          Text("Use \(amount.wholeUSD) a month").tapHeight()
        }.buttonStyle(.secondary)
      }
      if draft.kind.invested && draft.gap > 0 {
        note("Assumes a \(rateText(f.yearlyReturn(draft))) yearly return.")
      }
    }.folio()
  }
}

extension UUID {
  // A tag that never matches an account, for "A new account" once another is chosen.
  fileprivate static let none = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!
}

extension GoalOutlook {
  // "At $400 a month: Jan 2028" and "Needs $417 a month for Dec 2027".
  func lines(from today: Date, date: Date?) -> [String] {
    func label(_ date: Date) -> String { date.formatted(.dateTime.month(.abbreviated).year()) }
    guard status != .funded else { return [] }
    var result = [String]()
    let pace = monthly.wholeUSD
    if let arrival, let day = cal.date(byAdding: .month, value: arrival, to: today) {
      result.append(
        monthly > 0 ? "At \(pace) a month: \(label(day))" : "With growth alone: \(label(day))")
    } else if monthly > 0 {
      result.append(
        "At \(pace) a month: "
          + (stops == nil && !ends ? "more than 100 years" : "short of this goal"))
    } else {
      result.append("Add a monthly amount to see when you’ll reach it.")
    }
    if let needed, let date, let due {
      let amount = ((needed + 99) / 100 * 100).wholeUSD
      result.append(
        due < 1
          ? "\(amount) short for \(label(date))"
          : status == .onTrack
            ? "Your date: \(label(date))" : "Needs \(amount) a month for \(label(date))")
    }
    if let stops, let day = cal.date(byAdding: .month, value: stops, to: today) {
      result.append("Saving stops in \(label(day)), at the age in Retirement")
    }
    return result
  }
}

struct GoalStatus: View {
  let outlook: GoalOutlook
  @Environment(\.dynamicTypeSize) private var type
  var body: some View {
    switch outlook.status {
    case .funded: label("Reached", "checkmark.circle.fill", .inkAccent)
    case .onTrack: label("On track", "checkmark.circle", .inkAccent)
    case .behind: label("Behind", "exclamationmark.circle", .coral)
    case .going: label("Saving", "arrow.up.right.circle", .subtle)
    case .short: label("Falls short", "exclamationmark.circle", .coral)
    case .noPace: label("No monthly amount", "pause.circle", .subtle)
    }
  }
  private func label(_ text: String, _ icon: String, _ color: Color) -> some View {
    Label(text, systemImage: icon).font(.callout.weight(.semibold)).foregroundStyle(color)
      // A single word never breaks in the middle, even beside a long name. Very large text
      // needs that room.
      .fixedSize(horizontal: !text.contains(" ") && !type.isAccessibilitySize, vertical: false)
  }
}
