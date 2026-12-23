// SPDX-License-Identifier: MPL-2.0
import SwiftUI

// What you have, how it changed and where it's heading, on one timeline.
extension Workspace {
  @ViewBuilder var worthPage: some View {
    let s = statement
    let saved = s.accounts.filter { $0.kind.saved }
    let offers = finances.bankOffers(p.feed)
    if !offers.isEmpty { bankOffers(offers) }
    if saved.isEmpty {
      if !p.isSolo { scope() }
      PuffinEmptyState(
        title: "See where your savings are heading",
        message:
          "Add a savings or investment account. You’ll see how it changes and what it could grow to."
      ) {
        VStack(spacing: 10) {
          Button("Add account") { newAccount() }.buttonStyle(.borderedProminent)
          if !p.isDemo {
            Button(p.feed.linked ? "Choose bank accounts" : "Connect a bank") { manageBank() }
          }
        }
      }
    } else {
      SavingsOverview(finances: $finances, owner: $owner, plan: p).folio()
      transferPrompt
    }
    if !saved.isEmpty || s.accounts.contains(where: { !$0.kind.saved }) { accountList(s) }
    if s.assets != 0 || s.liabilities != 0 { netWorth(s) }
    related([.goals, .retire, .reserves])
  }

  func newAccount() { edit = .account(Account(name: "", owner: owner ?? 0, kind: .cash)) }

  // Short links between pages that answer the next question.
  func related(_ pages: [Page]) -> some View {
    let buttons = ForEach(pages) { item in
      Button {
        page = item
      } label: {
        Label(item.rawValue, systemImage: item.icon).tapHeight()
      }.buttonStyle(.bordered)
    }
    return ViewThatFits(in: .horizontal) {
      HStack(spacing: 10) { buttons }
      VStack(alignment: .leading, spacing: 10) { buttons }
    }.frame(maxWidth: .infinity, alignment: .leading)
      .accessibilityElement(children: .contain).accessibilityLabel("Related pages")
  }

  private func bankOffers(_ offers: [BankOffer]) -> some View {
    VStack(alignment: .leading, spacing: 14) {
      Label("Match your bank accounts", systemImage: "building.columns").font(.headline)
      hint(
        "These may already be on this page. They aren’t counted until you choose, so nothing counts twice."
      )
      ForEach(offers) { offer in
        Divider()
        VStack(alignment: .leading, spacing: 10) {
          line(offer.bank.name, offer.bank.balance.usd, true)
          let actions = Group {
            if let match = offer.matches.first {
              Button("It’s my \(match.name)") { link(offer, to: match) }
                .buttonStyle(.borderedProminent)
            }
            if offer.matches.count > 1 {
              Menu("Another account") {
                ForEach(offer.matches.dropFirst()) { row in
                  Button("\(row.name) · \(row.value.usd)") { link(offer, to: row) }
                }
              }.fixedSize()
            }
            Button("Add as new") {
              change("\(offer.bank.shortName) added.") {
                finances.track(offer.bank, as: offer.role)
              }
            }
            Button("Leave out") {
              change("\(offer.bank.shortName) left out.") { finances.leaveOut(offer.id) }
            }
          }
          ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { actions }
            VStack(alignment: .leading, spacing: 10) { actions }
          }.buttonStyle(.bordered)
            #if os(iOS)
              .controlSize(.large)
            #endif
        }
      }
    }.folio()
  }

  private func link(_ offer: BankOffer, to account: Account) {
    change("\(account.name) now updates from your bank.") {
      finances.track(offer.bank, as: offer.role, linking: account.id)
    }
  }

  // A payment that sounds like saving but has nowhere to go would only lower net worth.
  @ViewBuilder private var transferPrompt: some View {
    let loose = p.unassignedSavings
    if let first = loose.first {
      VStack(alignment: .leading, spacing: 10) {
        Label("Where does \(first.rule.name) go?", systemImage: "arrow.turn.down.right")
          .font(.headline)
        hint(
          "It takes \((-first.rule.amount).usd) from checking, but no savings account receives it. Choose one under Save into."
        )
        Button {
          edit = .schedule(first)
        } label: {
          Text("Choose an account").tapHeight()
        }.buttonStyle(.bordered)
      }.folio()
    }
  }

  @ViewBuilder private func accountList(_ s: Statement) -> some View {
    heading("Accounts", "Add account") { newAccount() }
    LazyVGrid(columns: panels, spacing: 18) {
      ForEach(
        AssetKind.allCases.filter { kind in s.accounts.contains { $0.kind == kind } }, id: \.self
      ) {
        kind in
        let rows = s.accounts.filter { $0.kind == kind }
        VStack(alignment: .leading, spacing: 7) {
          line(kind.title, rows.reduce(0) { $0 + $1.value }.usd, true)
            .foregroundStyle(Color.inkAccent).padding(.bottom, 5)
            .accessibilityAddTraits(.isHeader)
          ForEach(rows) { accountRow($0) }
        }.folio()
      }
    }
    let rest = finances.unassignedDeposit(p, owner: owner)
    if rest > 0 {
      Button {
        page = .retire
      } label: {
        hint(
          "The forecast also includes \(rest.wholeUSD) a month from the Retirement page that isn’t tied to an account."
        ).multilineTextAlignment(.leading)
      }.buttonStyle(.plain).accessibilityHint("Opens Retirement")
    }
    let hidden = finances.hiddenBanks(p.feed)
    if !hidden.isEmpty {
      VStack(alignment: .leading, spacing: 8) {
        hint("Not shown from your bank")
        ForEach(hidden) { offer in
          HStack {
            Text(offer.bank.name)
            Spacer()
            Button("Show") {
              change("\(offer.bank.shortName) added.") {
                finances.track(offer.bank, as: offer.role)
              }
            }.accessibilityLabel("Show \(offer.bank.name)")
          }
        }
      }
    }
  }

  private func accountRow(_ a: Account) -> some View {
    let plan = finances.contributions(to: a, p)
    var notes = [String]()
    if a.kind.saved, let change = finances.change(a, today: p.today) { notes.append(change.label) }
    if plan.monthly > 0 { notes.append("Adds \(plan.monthly.wholeUSD) a month") }
    var details = [String]()
    if let bank = bankNote(a, p.feed) { details.append(bank) }
    details += a.holdings.map(\.symbol)
    if a.kind == .cash && a.locked > 0 { details.append("\(a.locked.usd) set aside") }
    return Group {
      Divider()
      Button {
        edit = .account(a)
      } label: {
        HStack(spacing: 11) {
          if !p.isSolo { PersonBadge(name: person(a.owner), id: a.owner, size: 30) }
          VStack(alignment: .leading, spacing: 3) {
            Text(a.name).fontWeight(.medium)
            if !notes.isEmpty { hint(notes.joined(separator: " · ")) }
            if !details.isEmpty { hint(details.joined(separator: " · ")) }
          }.multilineTextAlignment(.leading)
          Spacer(minLength: 0)
          Text(a.value.usd).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
          Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Color.subtle)
            .accessibilityHidden(true)
        }
        .frame(minHeight: 44).contentShape(Rectangle())
      }.buttonStyle(.plain)
        .accessibilityLabel(
          ([a.name] + (p.isSolo ? [] : [person(a.owner)]) + [a.value.usd] + notes + details)
            .joined(separator: ", ")
        )
        .accessibilityHint("Edit account").help("Edit \(a.name)")
    }
  }

  private func netWorth(_ s: Statement) -> some View {
    func total(_ kind: AssetKind) -> Int {
      s.accounts.filter { $0.kind == kind }.reduce(0) { $0 + $1.value }
    }
    let mine = owner == nil || owner == 0
    let own = [
      ("Savings and investments", s.saved),
      (p.isDemo ? "Opening checking" : "Checking", s.checking),
      ("Property", s.property), ("Vehicles", total(.vehicle)), ("Other assets", total(.other)),
    ].filter { $0.1 != 0 }
    let owe = [("Mortgage", s.mortgage), ("Loans", s.loans), ("Card balances", s.cards)]
      .filter { $0.1 != 0 }
    return VStack(alignment: .leading, spacing: 16) {
      line("Net worth", s.worth.usd, true).font(.title3)
      if s.assets > 0 && s.liabilities > 0 && s.worth > 0 {
        WealthTrack(part: s.worth, total: s.assets, reserved: s.liabilities, reservedColor: .sea)
      }
      WealthPair(alignment: .top) {
        VStack(spacing: 9) {
          line("What you own", s.assets.usd, true).foregroundStyle(Color.inkAccent)
          ForEach(own, id: \.0) { line($0.0, $0.1.usd) }
        }
        VStack(spacing: 9) {
          line("What you owe", s.liabilities.usd, true).foregroundStyle(Color.sea)
          ForEach(owe, id: \.0) { line($0.0, $0.1.usd) }
          if owe.isEmpty {
            hint("No debts entered.").frame(maxWidth: .infinity, alignment: .leading)
          }
        }
      }
      if mine && s.pending > 0 {
        hint("Pending purchases of \(s.pending.usd) aren’t counted until they post.")
      }
      if !p.isSolo || !ledgers.isEmpty { hint("Tabs and group ledgers aren’t included.") }
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 10) { debtLinks }
        VStack(alignment: .leading, spacing: 10) { debtLinks }
      }
    }.folio()
  }

  @ViewBuilder private var debtLinks: some View {
    Button {
      page = .mortgage
    } label: {
      Label("Home and mortgage", systemImage: "house").tapHeight()
    }.buttonStyle(.bordered)
    Button {
      page = .debt
    } label: {
      Label("Debt payoff", systemImage: "percent").tapHeight()
    }.buttonStyle(.bordered)
  }
}

// The lead figures, the chart and one sentence. It keeps its own range and filter.
private struct SavingsOverview: View {
  @Binding var finances: Finances
  @Binding var owner: Int?
  let plan: Plan
  @AppStorage("savings.years") private var years = 5
  @AppStorage("savings.scope") private var scope = SavingsScope.everything
  @AppStorage("savings.compare") private var comparing = false
  @Environment(\.compactCanvas) private var compact
  @Environment(\.dynamicTypeSize) private var type

  // Zero stands for "until everyone stops saving".
  private var retires: Int? { finances.monthsToRetirement(owner: owner) }
  private var range: Int { years == 0 && retires == nil ? 20 : years }
  private var months: Int { range == 0 ? retires ?? 240 : range * 12 }
  private var ranges: [(value: Int, name: String)] {
    [(1, "1Y"), (5, "5Y"), (10, "10Y"), (20, "20Y")] + (retires == nil ? [] : [(0, "Retire")])
  }
  private var when: String {
    switch range {
    case 0:
      "By retirement in \(String(cal.component(.year, from: cal.date(byAdding: .month, value: months, to: plan.today)!)))"
    case 1: "In 1 year"
    default: "In \(range) years"
    }
  }
  private var who: String {
    guard let owner else { return plan.isSolo ? "you add" : "together you add" }
    return owner == Member.owner
      ? "you add" : "\(plan.members.first { $0.id == owner }?.name ?? "They") adds"
  }

  var body: some View {
    let outlook = finances.outlook(plan, owner: owner, scope: scope, months: months)
    // Another return only means something when there is something to invest.
    let invests =
      scope != .savings
      && (finances.accounts.contains {
        $0.kind.invested && (owner == nil || $0.owner == owner)
      } || finances.unassignedDeposit(plan, owner: owner) > 0)
    let compares = comparing && invests
    let other =
      compares
      ? finances.outlook(
        plan, owner: owner, scope: scope, months: months, rate: finances.alternative) : nil
    let past = finances.timeline(owner: owner, scope: scope, today: plan.today)
    let name = "At \(rateText(finances.alternative))"
    VStack(alignment: .leading, spacing: 16) {
      figures(outlook.start)
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 14) {
          filter.frame(minWidth: 330, maxWidth: 420)
          Spacer(minLength: 0)
          people
        }
        VStack(alignment: .leading, spacing: 10) {
          people
          filter
        }
      }
      SavingsChart(
        past: past, outlook: outlook, alternative: other, today: cal.startOfDay(for: plan.today),
        alternativeName: name
      ).id("\(months)-\(scope.rawValue)")
      ChoiceStrip(
        title: "Forecast length", choices: ranges,
        selection: Binding(
          get: { range }, set: { years = $0 })
      ).frame(maxWidth: 480)
      VStack(alignment: .leading, spacing: 6) {
        Text(outlook.sentence(at: months, when: when, who: who))
          .font(.title3.weight(.medium)).fixedSize(horizontal: false, vertical: true)
        if let other {
          Text("\(name): about \(other.balances[months].about.wholeUSD).")
            .foregroundStyle(Color.sea)
        }
        if outlook.overflow != nil || other?.overflow != nil {
          Text("These amounts are too large to show. Lower the return or the range.")
            .foregroundStyle(Color.coral)
        }
        Text(assumption).font(.callout).foregroundStyle(Color.subtle)
          .fixedSize(horizontal: false, vertical: true)
      }
      if invests {
        VStack(alignment: .leading, spacing: 10) {
          Toggle("Compare another investment return", isOn: $comparing).toggleStyle(.row)
          if comparing { Input("Other return (%)", $finances.alternative, 2, -2000...2000) }
        }
      }
    }
  }

  private var filter: some View {
    ChoiceStrip(
      title: "Show", choices: SavingsScope.allCases.map { ($0, $0.rawValue) }, selection: $scope)
  }

  // A picker with one person in it is only noise.
  @ViewBuilder private var people: some View {
    if !plan.isSolo {
      Picker("Whose accounts", selection: $owner) {
        Text("Everyone").tag(nil as Int?)
        ForEach(plan.members) { Text($0.name).tag(Optional($0.id)) }
      }.pickerStyle(.menu).labelsHidden().fixedSize()
    }
  }

  // Name only the assumptions behind the accounts on screen.
  private var assumption: String {
    let mine = finances.accounts.filter { owner == nil || $0.owner == owner }
    let funds = mine.filter { $0.kind.invested && scope.includes($0.kind) }
    let cash = mine.filter { $0.kind == .cash && scope.includes($0.kind) }
    var parts = [String]()
    if !funds.isEmpty {
      parts.append(
        funds.allSatisfy { $0.yearlyReturn == nil }
          ? "Assumes investments return \(rateText(finances.rate)) a year."
          : "Uses the return you set for each investment, or \(rateText(finances.rate)) a year.")
    }
    if !cash.isEmpty {
      parts.append(
        cash.contains { ($0.yearlyReturn ?? 0) != 0 }
          ? "Savings earn the interest you set." : "Savings earn no interest until you set a rate.")
    }
    return (parts + ["This is an estimate, not a promise."]).joined(separator: " ")
  }

  @ViewBuilder private func figures(_ total: Int) -> some View {
    let s = finances.summary(plan, owner: owner)
    let change = finances.change(owner: owner, scope: scope, today: plan.today)
    let title =
      switch scope {
      case .everything: "Savings and investments"
      case .savings: "Savings"
      case .investments: "Investments"
      }
    let lead = VStack(alignment: .leading, spacing: 3) {
      Text(title).font(.subheadline.weight(.semibold))
      Text(total.usd).font(.editorial(compact ? 38 : 44)).monospacedDigit()
        .lineLimit(1).minimumScaleFactor(0.55).foregroundStyle(Color.inkAccent)
      if let change { Text(change.label).font(.callout).foregroundStyle(Color.subtle) }
    }.accessibilityElement(children: .combine)
    let worth = VStack(alignment: .leading, spacing: 3) {
      Text("Net worth").font(.subheadline.weight(.semibold))
      Text(s.worth.usd).font(.editorial(compact ? 24 : 29)).monospacedDigit()
        .lineLimit(1).minimumScaleFactor(0.55)
        .foregroundStyle(s.worth < 0 ? Color.coral : Color.primary)
      Text("Everything you own minus debts").font(.callout).foregroundStyle(Color.subtle)
    }.accessibilityElement(children: .combine)
    if compact || type.isAccessibilitySize {
      VStack(alignment: .leading, spacing: 14) {
        lead
        worth
      }
    } else {
      HStack(alignment: .firstTextBaseline, spacing: 24) {
        lead.frame(maxWidth: .infinity, alignment: .leading)
        worth.frame(maxWidth: .infinity, alignment: .leading)
      }
    }
  }
}

// MARK: - Goals

extension Workspace {
  private func newGoal() { edit = .goal(Account(name: "", owner: owner ?? 0, kind: .cash)) }

  @ViewBuilder var goalsPage: some View {
    let s = statement
    let rows = s.goals.map { ($0, finances.goal($0, p)) }
    if rows.isEmpty {
      if !p.isSolo { scope() }
      PuffinEmptyState(
        title: "What are you saving for?",
        message: "Set an amount, and a date if you have one. You’ll see when you’ll get there."
      ) {
        Button("Add goal") { newGoal() }.buttonStyle(.borderedProminent)
      }
    } else {
      let target = s.goals.reduce(0) { $0 + $1.target }
      let gap = s.gap(pooled: finances.pooled)
      let behind = rows.filter { $0.1.status == .behind }.count
      let open = rows.filter { $0.1.status != .funded }
      VStack(alignment: .leading, spacing: 16) {
        scope(plural(rows.count, "goal"))
        Divider()
        WealthMetrics(
          ((target - gap).usd, "Saved so far", "Toward \(target.usd)"),
          (
            gap.usd, "Still to go",
            open.isEmpty ? "Every goal reached" : "Across \(plural(open.count, "goal"))"
          ),
          (
            open.reduce(0) { $0 + $1.1.monthly }.wholeUSD, "Added each month",
            behind == 0 ? "Into these accounts" : "\(plural(behind, "goal")) behind"
          ))
        WealthTrack(part: target - gap, total: target)
        if gap > 0 && s.goals.contains(where: { $0.value > $0.target }) || finances.pooled {
          Toggle("Count extra in one goal toward the others", isOn: $finances.pooled)
            .toggleStyle(.row)
        }
      }.folio()
      heading("Your goals", "Add goal") { newGoal() }
      VStack(alignment: .leading, spacing: 13) {
        ForEach(rows, id: \.0.id) { a, outlook in
          if a.id != rows.first?.0.id { Divider() }
          goalRow(a, outlook)
        }
      }.folio()
    }
    related([.worth, .reserves, .retire])
  }

  private func goalRow(_ a: Account, _ outlook: GoalOutlook) -> some View {
    Button {
      edit = .goal(a)
    } label: {
      VStack(alignment: .leading, spacing: 8) {
        HStack(spacing: 11) {
          if !p.isSolo { PersonBadge(name: person(a.owner), id: a.owner, size: 30) }
          Text(a.name).font(.headline)
          Spacer()
          GoalStatus(outlook: outlook)
          Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Color.subtle)
            .accessibilityHidden(true)
        }
        WealthTrack(part: a.value, total: a.target)
        HStack(alignment: .firstTextBaseline) {
          hint("\(a.value.usd) of \(a.target.usd)")
          Spacer()
          hint(
            a.value > a.target
              ? "\((a.value - a.target).usd) extra" : a.gap == 0 ? "" : "\(a.gap.usd) to go"
          )
          .multilineTextAlignment(.trailing)
        }
        let lines = outlook.lines(from: p.today, date: a.targetDate)
        if !lines.isEmpty { Text(lines.joined(separator: " · ")).font(.callout) }
      }.monospacedDigit().frame(minHeight: 44).contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityElement(children: .combine)
      .accessibilityLabel(p.isSolo ? a.name : "\(a.name), \(person(a.owner))")
      .accessibilityValue(
        "\(a.value.usd) of \(a.target.usd). "
          + outlook.lines(from: p.today, date: a.targetDate).joined(separator: ". ")
      )
      .accessibilityHint("Edit goal").help("Edit the goal for \(a.name)")
  }
}
