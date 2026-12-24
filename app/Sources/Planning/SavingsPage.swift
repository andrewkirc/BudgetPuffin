// SPDX-License-Identifier: MPL-2.0
import SwiftUI

// What you have, how it changed and where it's heading, on one timeline.
extension Workspace {
  @ViewBuilder var worthPage: some View {
    let s = statement
    let saved = s.accounts.filter { $0.kind.saved }
    PageColumns {
      bankOffers()
      if saved.isEmpty {
        if !p.isSolo { scope() }
        PuffinEmptyState(
          title: "See where your savings are heading",
          message:
            "Add a savings or investment account. You’ll see how it changes and what it could grow to."
        ) {
          ButtonColumn(alignment: .center) {
            Button("Add account") { newAccount() }.buttonStyle(.primary)
            if !p.isDemo {
              Button(p.feed.linked ? "Choose bank accounts" : "Connect a bank") { manageBank() }.roomToTap()
            }
          }
        }
      } else {
        SavingsOverview(finances: $finances, owner: $owner, plan: p).folio()
        transferPrompt
      }
      if noHomeValue { homeValuePrompt }
    } side: {
      if !saved.isEmpty || s.accounts.contains(where: { !$0.kind.saved }) { accountList(s) }
      if s.assets != 0 || s.liabilities != 0 { netWorth(s) }
      related([.goals, .retire, .reserves])
    }
  }

  func newAccount() { edit = .account(Account(name: "", owner: owner ?? 0, kind: .cash)) }

  // Short links between pages that answer the next question.
  func related(_ pages: [Page]) -> some View {
    ToolRow {
      ForEach(pages) { item in
        Button {
          page = item
        } label: {
          Label(item.rawValue, systemImage: item.icon).tapHeight()
        }.buttonStyle(.secondary)
      }
    }.frame(maxWidth: .infinity, alignment: .leading).part(.rest)
      .accessibilityElement(children: .contain).accessibilityLabel("Related pages")
  }

  // One bank account waiting for an answer, whichever page it belongs on.
  private struct Offer: Identifiable {
    let bank: BankAccount
    let likely: Match?
    let others: [Match]
    let familiar: Bool
    let amount: Int
    // Nil adds it as something new.
    let add: (UUID?) -> Void
    var id: String { bank.id }
    var title: String { [bank.title, bank.origin].compactMap { $0 }.joined(separator: " · ") }
    struct Match: Identifiable {
      let id: UUID
      let name: String
      let cents: Int
    }
  }

  enum OfferPage { case savings, debts, mortgage }

  // Savings shows them all, because its net worth counts loans too.
  private func offers(_ page: OfferPage) -> [Offer] {
    let accounts = page == .savings ? finances.bankOffers(p.feed) : []
    let loans = finances.loanOffers(p.feed).filter { page != .mortgage || $0.bank.isMortgage }
    let homeID = finances.home.loan.id
    func place(_ id: UUID) -> LoanPlace { id == homeID ? .home : .debt(id) }
    func match(_ place: LoanPlace) -> Offer.Match? {
      finances[place].map {
        .init(id: $0.id, name: place == .home ? "home loan" : $0.name, cents: $0.amount)
      }
    }
    return accounts.map { offer in
      func match(_ a: Account) -> Offer.Match { .init(id: a.id, name: a.name, cents: a.value) }
      return Offer(
        bank: offer.bank, likely: offer.likely.map(match),
        others: offer.matches.filter { $0.id != offer.likely?.id }.map(match),
        familiar: offer.familiar, amount: offer.bank.balance
      ) { finances.track(offer.bank, as: offer.role, linking: $0, p.feed) }
    }
      + loans.map { offer in
        Offer(
          bank: offer.bank, likely: offer.likely.flatMap(match),
          others: offer.matches.filter { $0 != offer.likely }.compactMap(match),
          familiar: offer.familiar, amount: -offer.bank.owed
        ) { finances.trackLoan(offer.bank, linking: $0.map(place), p.feed) }
      }
  }

  @ViewBuilder func bankOffers(_ page: OfferPage = .savings) -> some View {
    let offers = offers(page)
    if !offers.isEmpty {
      // Adding one that looks like something already here would count it twice.
      let fresh = offers.filter { !$0.familiar }
      let left = offers.count - fresh.count
      VStack(alignment: .leading, spacing: 14) {
        Label("Match your bank accounts", systemImage: "building.columns").font(.headline)
        hint(
          "They may already be in your budget. They aren’t counted until you choose, so nothing counts twice."
        )
        if fresh.count > 1 {
          Button(
            left == 0
              ? "Add all \(fresh.count) as new" : "Add the other \(fresh.count) as new"
          ) {
            change(
              "\(fresh.count) accounts added."
                + (left == 0 ? "" : " \(left) may already be here, so choose below.")
            ) { fresh.forEach { $0.add(nil) } }
          }.buttonStyle(.secondary)
            #if os(iOS)
              .controlSize(.large)
            #endif
        }
        ForEach(offers) { offer in
          Divider()
          VStack(alignment: .leading, spacing: 10) {
            line(offer.title, offer.amount.usd, true)
            ButtonRow { offerActions(offer) }.buttonStyle(.secondary)
              #if os(iOS)
                .controlSize(.large)
              #endif
          }
        }
      }.folio().part(.first)
    }
  }

  @ViewBuilder private func offerActions(_ offer: Offer) -> some View {
    if let match = offer.likely {
      Button {
        link(offer, to: match)
      } label: {
        ShortName(match.name, before: "It’s my ")
      }.buttonStyle(.primary)
    }
    if !offer.others.isEmpty {
      MenuButton(offer.likely == nil ? "It’s one I have" : "Another one") {
        ForEach(offer.others) { row in
          Button("\(row.name) · \(row.cents.usd)") { link(offer, to: row) }
        }
      }.accessibilityLabel(
        (offer.likely == nil ? "It’s one I have, " : "Another one, ") + offer.title)
    }
    // Every account has these two, so VoiceOver says whose they are.
    Button("Add as new") { change("\(offer.bank.title) added.") { offer.add(nil) } }
      .accessibilityLabel("Add as new, \(offer.title)")
    Button("Leave out") {
      change("\(offer.bank.title) left out.") { finances.leaveOut(offer.id) }
    }.accessibilityLabel("Leave out \(offer.title)")
  }

  private func link(_ offer: Offer, to match: Offer.Match) {
    change("\(match.name.prefix(1).uppercased() + match.name.dropFirst()) now updates from your bank.") {
      offer.add(match.id)
    }
  }

  // The mortgage counts, but nobody has said what the home is worth.
  private var noHomeValue: Bool { statement.mortgage > 0 && finances.home.value == 0 }

  private var homeValuePrompt: some View {
    HomeValuePrompt { value in
      change("Home value added.") { finances.home.value = value }
    }.folio()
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
        }.buttonStyle(.secondary)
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
        let all = s.accounts.filter { $0.kind == kind }.sorted { $0.value > $1.value }
        // Bank accounts with nothing in them and nothing on the way. One alone is no clutter.
        let idle = all.filter {
          $0.bankAccount != nil && $0.value == 0 && $0.target == 0
            && finances.contributions(to: $0, p).monthly == 0
        }
        let folded = idle.count > 1 ? Set(idle.map(\.id)) : []
        VStack(alignment: .leading, spacing: 7) {
          line(kind.title, all.reduce(0) { $0 + $1.value }.usd, true)
            .foregroundStyle(Color.inkAccent).padding(.bottom, 5)
            .accessibilityAddTraits(.isHeader)
          ForEach(all.filter { !folded.contains($0.id) }) { accountRow($0) }
          if !folded.isEmpty {
            Divider()
            DisclosureGroup {
              ForEach(idle) { accountRow($0) }
            } label: {
              Text("Empty (\(idle.count))").foregroundStyle(Color.subtle)
                .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                .contentShape(Rectangle())
            }
          }
        }.folio()
      }
    }
    let rest = finances.unassignedDeposit(p, owner: owner)
    if rest > 0 {
      Button {
        page = .retire
      } label: {
        HStack(spacing: 10) {
          hint(
            "The forecast also includes \(rest.wholeUSD) a month from the Retirement page that isn’t tied to an account."
          ).multilineTextAlignment(.leading)
          Spacer(minLength: 0)
          Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Color.subtle)
            .accessibilityHidden(true)
        }.contentShape(Rectangle())
      }.buttonStyle(.plain).roomToTap().accessibilityHint("Opens Retirement")
    }
    let hidden = finances.hiddenBanks(p.feed)
    if !hidden.isEmpty { hiddenRows(hidden.map(\.bank)) }
  }

  func hiddenRows(_ hidden: [BankAccount]) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      hint("Not shown from your bank")
      ForEach(hidden) { bank in
        HStack {
          Text(bank.name)
          Spacer()
          Button("Show") {
            change("\(bank.title) is back.") { finances.bringBack(bank.id) }
          }.accessibilityLabel("Show \(bank.name)")
        }
      }
    }
  }

  private func accountRow(_ a: Account) -> some View {
    let plan = finances.contributions(to: a, p)
    var notes = [String]()
    if a.kind.saved, let change = finances.change(a, today: p.today) { notes.append(change.label) }
    if plan.monthly > 0 { notes.append("Adds \(plan.monthly.wholeUSD) a month") }
    if a.kind.saved, let rate = a.yearlyReturn, rate != 0 {
      notes.append("\(a.kind == .cash ? "Earns" : "Grows") \(rateText(rate)) a year")
    }
    var details = [String]()
    if let bank = bankNote(a, p.feed, from: p.feed.origin(of: a.bankAccount)) {
      details.append(bank)
    }
    if let held = a.bankHoldings {
      details.append(plural(held.count, "holding"))
    } else {
      details += a.holdings.map(\.symbol)
    }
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
            if !details.isEmpty { hint(details.joined(separator: " · ")) }
            if !notes.isEmpty { hint(notes.joined(separator: " · ")) }
          }.multilineTextAlignment(.leading)
          Spacer(minLength: 0)
          Text(a.value.usd).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
          Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Color.subtle)
            .accessibilityHidden(true)
        }
        .frame(minHeight: 44).contentShape(Rectangle())
      }.buttonStyle(.plain)
        .accessibilityLabel(
          ([a.name] + (p.isSolo ? [] : [person(a.owner)]) + [a.value.usd] + details + notes)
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
    let owe = [
      ("Mortgage", s.mortgage), ("Loans", s.loans), ("Card balances", s.cards),
      (Statement.movingTitle(s.moving()), s.moving()),
    ].filter { $0.1 != 0 }
    return VStack(alignment: .leading, spacing: 16) {
      line("Net worth", s.worth.usd, true).font(.title3)
      if s.assets > 0 && s.liabilities > 0 && s.worth > 0 {
        WealthTrack(part: s.worth, total: s.assets, reserved: s.liabilities, reservedColor: .sea)
      }
      WealthPair(alignment: .top) {
        VStack(spacing: 9) {
          line("What you own", s.assets.usd, true).foregroundStyle(Color.inkAccent)
          ForEach(own, id: \.0) { line($0.0, $0.1.usd) }
        }.accessibilityElement(children: .contain)
        VStack(spacing: 9) {
          line("What you owe", s.liabilities.usd, true).foregroundStyle(Color.sea)
          ForEach(owe, id: \.0) { line($0.0, $0.1.usd) }
          if owe.isEmpty {
            hint("No debts entered.").frame(maxWidth: .infinity, alignment: .leading)
          }
        }.accessibilityElement(children: .contain)
      }
      if noHomeValue {
        hint("Leaves out your home until you add what it’s worth.")
      }
      if mine && s.pending > 0 {
        hint("Pending purchases of \(s.pending.usd) aren’t counted until they post.")
      }
      if !p.isSolo || !ledgers.isEmpty { hint("Tabs and events aren’t included.") }
      ToolRow { debtLinks }
    }.folio()
  }

  @ViewBuilder private var debtLinks: some View {
    Button {
      page = .mortgage
    } label: {
      Label("Home and mortgage", systemImage: "house").tapHeight()
    }.buttonStyle(.secondary)
    Button {
      page = .debt
    } label: {
      Label("Debt payoff", systemImage: "percent").tapHeight()
    }.buttonStyle(.secondary)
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
  @Environment(\.compactCanvas) private var narrow
  @Environment(\.paneHeight) private var pane
  @Environment(\.dynamicTypeSize) private var type

  private var compact: Bool { narrow || pane != nil }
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
    let invests = finances.invests(plan, owner: owner, scope: scope)
    let compares = comparing && invests
    let other =
      compares
      ? finances.outlook(
        plan, owner: owner, scope: scope, months: months, rate: finances.alternative) : nil
    let past = finances.timeline(owner: owner, scope: scope, today: plan.today)
    let name = "At \(rateText(finances.alternative))"
    VStack(alignment: .leading, spacing: 16) {
      ChartStack {
        figures(outlook.start)
        people.whenStacked(true)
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
        }.whenStacked(false)
      } chart: {
        filter.whenStacked(true)
        SavingsChart(
          past: past, outlook: outlook, alternative: other, today: cal.startOfDay(for: plan.today),
          alternativeName: name
        ).id("\(months)-\(scope.rawValue)")
      }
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
        Text(finances.assumption(plan, owner: owner, scope: scope)).font(.callout).foregroundStyle(
          Color.subtle
        )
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
      NamePicker(
        "Whose accounts", selection: $owner,
        shows: plan.members.first { $0.id == owner }?.name ?? "Everyone"
      ) {
        Text("Everyone").tag(nil as Int?)
        ForEach(plan.members) { Text($0.name).tag(Optional($0.id)) }
      }
      #if os(macOS)
        .labelsHidden().fixedSize()
      #endif
    }
  }

  @ViewBuilder private func figures(_ total: Int) -> some View {
    let s = finances.summary(plan, owner: owner)
    let change = finances.change(owner: owner, scope: scope, today: plan.today)
    let homeless = s.mortgage > 0 && finances.home.value == 0
    let title = scope == .everything ? "Savings and investments" : scope.rawValue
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
        // A mortgage without its home looks like trouble that may not be there.
        .foregroundStyle(s.worth < 0 && !homeless ? Color.coral : Color.primary)
      Text(homeless ? "Leaves out what your home is worth" : "Everything you own minus debts")
        .font(.callout).foregroundStyle(Color.subtle)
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

// Keeps its own text, so it stays in place while someone types.
private struct HomeValuePrompt: View {
  let save: (Int) -> Void
  @State private var text = ""

  private var value: Int? {
    parse(text).flatMap { (1...999_999_999).contains($0) ? $0 : nil }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Label("What is your home worth?", systemImage: "house").font(.headline)
      Text(
        "Net worth counts your mortgage, but not your home yet. A rough value is fine, and you can change it on the Mortgage page."
      )
      .font(.callout).foregroundStyle(Color.subtle).fixedSize(horizontal: false, vertical: true)
      WealthPair {
        MoneyField("Home value", text: $text, allowsZero: false)
          #if os(macOS)
            .fixedSize()
          #endif
        Button {
          if let value { save(value) }
        } label: {
          Text("Add home value").tapHeight()
        }.buttonStyle(.secondary).disabled(value == nil)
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
      if !p.isSolo { scope().part(.first) }
      PuffinEmptyState(
        title: "What are you saving for?",
        message: "Set an amount, and a date if you have one. You’ll see when you’ll get there."
      ) {
        VStack(spacing: 10) {
          Button("Add goal") { newGoal() }.buttonStyle(.primary)
          // Money already set aside often has a purpose. Offer those, largest first.
          let ready = s.accounts.filter { $0.kind == .cash && $0.value >= 10_000 }
            .sorted { $0.value > $1.value }.prefix(3)
          ForEach(ready) { a in
            PickButton("Make a goal", a.name, detail: a.value.wholeUSD) { edit = .goal(a) }
          }
        }
      }.part(.first)
    } else {
      let target = s.goals.reduce(0) { $0 + $1.target }
      let gap = s.gap(pooled: finances.pooled)
      let behind = rows.filter { $0.1.status == .behind }.count
      let open = rows.filter { $0.1.status != .funded }
      PageColumns {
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
      } side: {
        heading("Your goals", "Add goal") { newGoal() }
        VStack(alignment: .leading, spacing: 13) {
          ForEach(rows, id: \.0.id) { a, outlook in
            if a.id != rows.first?.0.id { Divider() }
            goalRow(a, outlook)
          }
        }.folio()
      }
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
          // Very large text needs the whole line for each.
          let line =
            type.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: 11))
          line {
            Text(a.name).font(.headline)
            if !type.isAccessibilitySize { Spacer() }
            GoalStatus(outlook: outlook)
          }.frame(maxWidth: .infinity, alignment: .leading)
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
        if !lines.isEmpty { Text(lines.joined(separator: " · ").tied).font(.callout) }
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
