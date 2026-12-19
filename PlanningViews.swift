import Charts
import SwiftUI

func decimalText(_ n: Int, _ places: Int = 2) -> String {
  String(format: "%.*f", places, Double(n) / pow(10, Double(places)))
}
struct Input: View {
  let title: String
  @Binding var n: Int
  var places = 2
  var range = 0...999_999_999
  @State private var draft: String?
  @FocusState private var focused: Bool
  init(
    _ title: String, _ n: Binding<Int>, _ places: Int = 2,
    _ range: ClosedRange<Int> = 0...999_999_999
  ) {
    self.title = title
    _n = n
    self.places = places
    self.range = range
  }
  var body: some View {
    HStack {
      if !title.isEmpty {
        Text(title)
        Spacer(minLength: 6)
      }
      TextField(
        title,
        text: Binding(
          get: { draft ?? decimalText(n, places) },
          set: { s in
            let clean = s.replacingOccurrences(of: ",", with: "").replacingOccurrences(
              of: "$", with: "")
            let parts = clean.split(separator: ".", omittingEmptySubsequences: false)
            guard clean.count <= 17, parts.count <= (places == 0 ? 1 : 2),
              parts.count < 2 || parts[1].count <= places,
              clean.enumerated().allSatisfy({ i, c in
                c.isNumber || c == "." || (i == 0 && c == "-" && range.lowerBound < 0)
              })
            else { return }
            let value = (Double(clean) ?? 0) * pow(10, Double(places))
            guard abs(value) <= 1e14 else { return }
            let converted = Int(value.rounded())
            guard converted <= range.upperBound, converted >= min(0, range.lowerBound) else {
              return
            }
            n = max(range.lowerBound, converted)
            draft = clean
          })
      ).focused($focused).multilineTextAlignment(.trailing).monospacedDigit()
        .frame(width: places == 0 && range.upperBound < 10000 ? 64 : 108)
        .onChange(of: focused) { _, v in if !v { draft = nil } }
        .onSubmit { draft = nil }
        .help(
          "Range \(decimalText(range.lowerBound,places)) to \(decimalText(range.upperBound,places))"
        )
    }
  }
}
struct EditFooter: View {
  var exists: Bool
  var valid: Bool
  var remove: () -> Void
  var save: () -> Void
  @Environment(\.dismiss) var dismiss
  @State var confirm = false
  var body: some View {
    HStack {
      if exists {
        Button("Delete…", role: .destructive) { confirm = true }
          .confirmationDialog("Delete this record and its contents?", isPresented: $confirm) {
            Button("Delete", role: .destructive) {
              remove()
              dismiss()
            }
          }
      }
      Spacer()
      Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
      Button("Save") {
        save()
        dismiss()
      }.keyboardShortcut(.defaultAction).disabled(!valid)
    }
  }
}
struct AccountEditor: View {
  @Binding var f: Finances
  let people: [Member]
  @State var a: Account
  var body: some View {
    let exists = f.accounts.contains { $0.id == a.id }
    VStack(alignment: .leading, spacing: 14) {
      Text(exists ? "Edit account" : "Add account").font(.title2.bold())
      TextField("Account or goal name", text: $a.name)
      Picker("Owner", selection: $a.owner) { ForEach(people) { Text($0.name).tag($0.id) } }
      Picker("Type", selection: $a.kind) {
        ForEach(AssetKind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
      }
      Input(a.holdings.isEmpty ? "Balance ($)" : "Additional balance ($)", $a.balance)
      if a.kind == .cash {
        Input("Set aside from emergency use ($)", $a.locked)
        if a.locked > a.balance { Text("Set-asides exceed the balance.").foregroundStyle(.orange) }
      }
      Input("Savings target ($) · 0 turns off goal", $a.target)
      if a.kind.invested || !a.holdings.isEmpty {
        HStack {
          Text("Holdings").bold()
          Spacer()
          Button("Add holding") { a.holdings.append(Holding(symbol: "", units: 0, price: 0)) }
            .disabled(!a.kind.invested)
        }
        if !a.holdings.isEmpty {
          HStack {
            Text("Symbol")
            Spacer()
            Text("Units").frame(width: 108, alignment: .trailing)
            Text("Price ($)").frame(width: 108, alignment: .trailing)
            Text("Value").frame(width: 114, alignment: .trailing)
            Spacer().frame(width: 26)
          }.foregroundStyle(.secondary)
          ScrollView {
            ForEach($a.holdings) { $h in
              HStack {
                TextField("Symbol", text: $h.symbol)
                Input("", $h.units, 6, 0...999_999_999_999).accessibilityLabel("Units")
                Input("", $h.price, 2, 0...99_999_999).accessibilityLabel("Unit price")
                Text(h.value.usd).frame(width: 114, alignment: .trailing).minimumScaleFactor(0.6)
                  .lineLimit(1)
                Button("Remove", systemImage: "minus.circle") {
                  a.holdings.removeAll { $0.id == h.id }
                }.labelStyle(.iconOnly)
              }
            }
          }.frame(height: 84)
          Text(
            a.kind.invested
              ? "Enter prices manually. Holdings are added to the balance."
              : "Remove holdings before changing the type."
          ).foregroundStyle(.secondary)
        }
      }
      HStack {
        Text("Account total").bold()
        Spacer()
        Text(a.value.usd).bold()
      }
      EditFooter(
        exists: exists,
        valid: !a.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
          && (a.kind != .cash || a.locked <= a.balance) && (a.holdings.isEmpty || a.kind.invested)
          && a.holdings.allSatisfy { !$0.symbol.isEmpty && $0.units > 0 },
        remove: { f.accounts.removeAll { $0.id == a.id } },
        save: {
          if let i = f.accounts.firstIndex(where: { $0.id == a.id }) {
            f.accounts[i] = a
          } else {
            f.accounts.append(a)
          }
        })
    }.padding(24).frame(width: 540)
  }
}
struct DebtEditor: View {
  @Binding var f: Finances
  let people: [Member]
  @State var d: Debt
  var body: some View {
    let exists = d.card == nil && f.debts.contains { $0.id == d.id }
    VStack(alignment: .leading, spacing: 14) {
      Text(d.card != nil ? d.name : (exists ? "Edit debt" : "Add debt")).font(.title2.bold())
      if d.card != nil {
        Text(
          "Posted balance of \(d.amount.usd) from Card activity. Enter your own APR and monthly payment."
        ).fixedSize(horizontal: false, vertical: true)
      } else {
        Text(
          "Use a loan or a separate revolving account. Card activity and the mortgage already count toward net worth."
        ).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        TextField("Account name", text: $d.name)
        Picker("Owner", selection: $d.owner) { ForEach(people) { Text($0.name).tag($0.id) } }
        Input("Outstanding ($)", $d.amount)
      }
      Input("APR (%)", $d.apr, 2, 0...10000)
      Input("Regular monthly payment ($)", $d.payment)
      Input("Extra each month ($)", $d.extra)
      Input("Credit limit ($) · optional", $d.limit)
      if let result = d.payoff(d.payment + d.extra) {
        Text("\(result.months) months · \(result.interest.usd) in interest").bold()
      } else {
        Text("Doesn’t pay off within 100 years. Increase the payment.").foregroundStyle(.orange)
      }
      EditFooter(
        exists: exists, valid: !d.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
        remove: { f.debts.removeAll { $0.id == d.id } },
        save: {
          if let card = d.card {
            f.cardPlans[card] = d
          } else if let i = f.debts.firstIndex(where: { $0.id == d.id }) {
            f.debts[i] = d
          } else {
            f.debts.append(d)
          }
        })
    }.padding(24).frame(width: 440)
  }
}

extension Workspace {
  var statement: Statement { finances.summary(p, owner: owner) }
  var selectedPeople: [Member] { p.members.filter { owner == nil || $0.id == owner } }
  func person(_ id: Int) -> String { p.members.first { $0.id == id }?.name ?? "Member" }
  func planningTitle(_ title: String) -> some View {
    HStack {
      Text(title).font(.title2.bold())
      Spacer()
      Picker("View", selection: $owner) {
        Text("Household").tag(nil as Int?)
        ForEach(p.members) { Text($0.name).tag(Optional($0.id)) }
      }.frame(maxWidth: 225)
    }
  }
  func hint(_ text: String) -> some View {
    Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(
      horizontal: false, vertical: true)
  }
  func trio(
    _ a: (String, String, String), _ b: (String, String, String), _ c: (String, String, String)
  ) -> some View {
    HStack(alignment: .top, spacing: 16) {
      metric(a.0, a.1, a.2, true)
      Divider()
      metric(b.0, b.1, b.2)
      Divider()
      metric(c.0, c.1, c.2)
    }.fixedSize(horizontal: false, vertical: true)
  }
  @ViewBuilder var worthPage: some View {
    let s = statement
    planningTitle("What you own and owe")
    trio(
      (s.worth.usd, "Net worth", "After posted balances"),
      (s.assets.usd, "Assets", "Includes property"),
      (s.liabilities.usd, "Liabilities", "Includes home loan"))
    VStack(alignment: .leading, spacing: 9) {
      line("Invested across brokerage and retirement", s.invested.usd, true)
      line("Home equity", (s.property - s.mortgage).usd)
      line("Loans and other debt", s.loans.usd)
      line("Posted cards", s.cards.usd)
      hint(
        "\(s.pending.usd) pending is excluded. Card debt belongs to the cardholder. Household tabs and event IOUs are excluded."
      )
    }
    Divider()
    heading("Accounts", "Add account…") {
      edit = .account(Account(name: "", owner: owner ?? 0, kind: .cash))
    }
    ForEach(AssetKind.allCases, id: \.self) { kind in
      let rows = s.accounts.filter { $0.kind == kind }
      if !rows.isEmpty || (kind == .cash && (owner == nil || owner == 0)) {
        VStack(alignment: .leading, spacing: 10) {
          line(
            kind.rawValue, (rows.reduce(kind == .cash ? s.checking : 0) { $0 + $1.value }).usd, true
          )
          if kind == .cash && (owner == nil || owner == 0) {
            HStack {
              Text("Opening checking")
              hint(person(0))
              Spacer()
              Text(p.checking.usd)
              Button("Edit…") { edit = .budget }
            }
          }
          ForEach(rows) { a in
            HStack {
              Text(a.name)
              hint(person(a.owner))
              if !a.holdings.isEmpty { hint(a.holdings.map(\.symbol).joined(separator: " · ")) }
              Spacer()
              Text(a.value.usd).monospacedDigit()
              Button("Edit…") { edit = .account(a) }
            }
          }
        }
        Divider()
      }
    }
    line("Property value", s.property.usd, true)
    line("Mortgage outstanding", s.mortgage.usd)
    Button("Review mortgage and ownership") { page = .mortgage }
  }

  @ViewBuilder var goalsPage: some View {
    let s = statement
    let n = finances.goalMonths
    planningTitle("Funding your goals")
    trio(
      (s.pace(n, pooled: finances.pooled).usd, "Save each month", "For \(n) months"),
      (s.gap(pooled: finances.pooled).usd, "Still needed", "Across \(s.goals.count) goals"),
      (s.goals.reduce(0) { $0 + $1.target }.usd, "Targets", "Before returns"))
    HStack {
      Picker("Horizon", selection: $finances.goalMonths) {
        ForEach([3, 6, 9, 12, 18], id: \.self) { Text("\($0) mo").tag($0) }
      }.pickerStyle(.segmented)
      Toggle("Pool goal surpluses", isOn: $finances.pooled)
    }
    hint(
      finances.pooled
        ? "Excess above one target offsets other gaps in the headline only. Each row still shows the standalone pace."
        : "Each target stands alone. Untargeted balances stay out of the calculation. These amounts don’t schedule transfers."
    )
    Divider()
    heading("Account targets", "Add goal…") {
      edit = .account(Account(name: "", owner: owner ?? 0, kind: .cash, target: 100000))
    }
    if s.goals.isEmpty { hint("Add a goal or set a target on an account in Net worth.") }
    ForEach(s.goals) { a in
      VStack(spacing: 6) {
        HStack {
          Text(a.name).bold()
          hint(person(a.owner))
          Spacer()
          Text(a.gap == 0 ? "Funded" : "\(a.pace(n).usd) / month").foregroundStyle(
            a.gap == 0 ? Color.teal : Color.primary)
          Button("Edit…") { edit = .account(a) }
        }
        ProgressView(value: min(1, Double(a.value) / Double(a.target)))
        HStack {
          hint("\(a.value.usd) of \(a.target.usd)")
          Spacer()
          hint(a.value > a.target ? "\((a.value-a.target).usd) over target" : "\(a.gap.usd) to go")
        }
      }
    }
  }
  @ViewBuilder var debtPage: some View {
    let s = statement
    planningTitle("Payoff plan")
    let debts = finances.payoffDebts(p, owner: owner)
    let results = debts.map { $0.payoff($0.payment + $0.extra) }
    let valid = results.allSatisfy { $0 != nil }
    trio(
      (debts.reduce(0) { $0 + $1.amount }.usd, "Balances", "Excludes mortgage"),
      (
        valid ? "\(results.compactMap{$0?.months}.max() ?? 0) mo" : "Review", "Time to clear",
        "Parallel payments"
      ),
      (
        valid ? results.reduce(0) { $0 + ($1?.interest ?? 0) }.usd : "—", "Interest",
        "With extra payments"
      ))
    if owner == nil || owner == 0 {
      Toggle("Model payoff of posted cards (\(s.cards.usd))", isOn: $finances.modelCards)
    }
    hint(
      "Fixed APR, monthly interest and no new borrowing. Sample card terms start at 0% and $200 a month. Projected payments leave Cash flow unchanged."
    )
    Divider()
    heading("Loans and revolving debt", "Add debt…") {
      edit = .loan(Debt(name: "", owner: owner ?? 0, amount: 0, apr: 0, payment: 0))
    }
    ForEach(debts) { d in
      VStack(alignment: .leading, spacing: 9) {
        HStack {
          Text(d.name).bold()
          hint("\(person(d.owner)) · \(decimalText(d.apr))% APR")
          Spacer()
          Text(d.amount.usd).bold()
          Button("Edit…") { edit = .loan(d) }
        }
        if d.limit > 0 {
          hint(
            "\(decimalText(Int((Double(d.amount)*10000/Double(d.limit)).rounded())))% of \(d.limit.usd) credit used"
          )
        }
        if let result = d.payoff(d.payment + d.extra) {
          line(
            "\(d.payment.usd) + \(d.extra.usd) extra per month",
            "\(result.months) mo · \(result.interest.usd) interest")
          if d.extra > 0, let base = d.payoff(d.payment) {
            hint(
              "Saves \(base.months-result.months) months and \((base.interest-result.interest).usd) in interest."
            )
          }
        } else {
          Text("Increase payment to clear this balance within 100 years.").foregroundStyle(.orange)
        }
        HStack {
          Text("Monthly options").font(.callout)
          Spacer()
          ForEach([12, 24, 36, 48], id: \.self) { n in
            hint("\(n) mo  \(d.payment(for:n).usd)")
            Spacer()
          }
        }
      }
      Divider()
    }
  }
}

extension Workspace {
  func profile(_ id: Int) -> Binding<Profile> {
    Binding(get: { finances.profiles[id] ?? Profile() }, set: { finances.profiles[id] = $0 })
  }
  func length(_ months: Double?) -> String {
    guard let months else { return "—" }
    return months >= 1200 ? "100+ yr" : String(format: "%.2f mo", months)
  }
  @ViewBuilder var reservePage: some View {
    let s = statement
    let safety = finances.safety(s, owner: owner)
    planningTitle("If income stops")
    trio(
      (safety.cash.usd, "Cash left", "After reserves"),
      (length(safety.runway(benefits: false)), "Runway", "No benefits"),
      (length(safety.runway(benefits: true)), "With benefits", "Limited by weeks"))
    VStack(alignment: .leading, spacing: 10) {
      line("Checking and cash accounts", s.cash.usd)
      line("Set aside in Net worth", (s.cash - s.available).usd)
      HStack {
        Toggle("Reserve posted cards and pending holds", isOn: $finances.holdCards)
        Spacer()
        Text((s.cards + s.pending).usd)
      }
      line("Monthly essentials", safety.bills.usd, true)
      if safety.cash < 0 {
        Text("Cash falls short by \((-safety.cash).usd).").foregroundStyle(.orange)
      }
      if selectedPeople.contains(where: { profile($0.id).wrappedValue.bills == 0 }) {
        Text("Add monthly essentials for each person to estimate full coverage.").foregroundStyle(
          .orange)
      }
      hint(
        "Cash excludes investments, retirement, vehicles, home equity and money owed to you. Savings goals only restrict cash when you enter a set-aside."
      )
      Button("Review cash accounts") { page = .worth }
    }
    Divider()
    Text("Monthly cash available without income").font(.title3.bold())
    HStack {
      ForEach([3, 6, 9, 12], id: \.self) { n in
        VStack(alignment: .leading, spacing: 5) {
          hint("\(n) months")
          Text((max(0, safety.cash) / n).usd).font(.title3).monospacedDigit()
        }.frame(maxWidth: .infinity, alignment: .leading)
      }
    }
    Divider()
    Text("Runway assumptions").font(.title3.bold())
    hint(
      "Include loan payments in essentials. Prepaid months temporarily reduce those bills. Weekly benefits are spread over the year and stop at the week limit."
    )
    HStack(spacing: 24) {
      Input("Home payment prepaid ($)", $finances.mortgagePrepaid)
      Input("Months covered", $finances.mortgageMonths, 0, 0...120)
    }
    hint("The home payment is shared by ownership. Other prepayments below apply individually.")
    ForEach(selectedPeople) { m in
      let b = profile(m.id)
      VStack(alignment: .leading, spacing: 10) {
        Text(m.name).bold()
        Input("Monthly essentials ($)", b.bills)
        HStack(spacing: 24) {
          Input("Weekly benefit ($)", b.weekly)
          Input("Weeks", b.weeks, 0, 0...104)
        }
        HStack(spacing: 24) {
          Input("Other prepaid bill ($)", b.prepaid)
          Input("Months covered", b.prepaidMonths, 0, 0...120)
        }
      }
    }
  }
  @ViewBuilder var mortgagePage: some View {
    let binding = secondHome ? $finances.second : $finances.home
    let h = binding.wrappedValue
    let rows = h.schedule
    let total = rows.reduce(0) { $0 + $1.interest }
    let base = h.loan.schedule(h.payment, term: h.months)
    HStack {
      Text("Property equity").font(.title2.bold())
      Spacer()
      Picker("Property", selection: $secondHome) {
        Text("Current home").tag(false)
        Text("Second home").tag(true)
      }.pickerStyle(.segmented).labelsHidden().frame(width: 310)
    }
    trio(
      (
        h.equity.usd, "Equity today",
        h.value > 0
          ? "\(String(format:"%.1f",100*Double(h.equity)/Double(h.value)))% owned"
          : "No market value"
      ),
      (
        (h.payment + (h.loan.amount > 0 ? h.loan.extra : 0)).usd, "Monthly payment",
        "Principal and interest"
      ), (total.usd, "Total interest", "\(rows.count) payments left"))
    hint(
      secondHome
        ? "This purchase scenario stays out of current net worth and retirement."
        : "Current home feeds Net worth and Retirement. The payment uses current principal and the remaining term. Taxes and insurance are excluded."
    )
    VStack(spacing: 12) {
      HStack(spacing: 28) {
        Input("Property value ($)", binding.value)
        Input("Loan remaining ($)", binding.loan.amount)
      }
      HStack(spacing: 28) {
        Input("Annual rate (%)", binding.loan.apr, 2, 0...5000)
        Input("Term in months (1–600)", binding.months, 0, 1...600)
      }
      HStack(spacing: 28) {
        Input("Extra per month ($)", binding.loan.extra)
        Input("Appreciation (%)", binding.appreciation, 2, -2000...2000)
      }
      if !secondHome, let partner = finances.coOwner {
        HStack(spacing: 28) {
          Input("Share for \(person(0)) (%)", $finances.ownership, 0, 0...100)
          Picker(
            "Other \(100-finances.ownership)%",
            selection: Binding(get: { partner }, set: { finances.coOwner = $0 })
          ) {
            ForEach(p.members.filter { $0.id != 0 }) { Text($0.name).tag($0.id) }
          }
        }
      }
    }.id(secondHome)
    if h.loan.extra > 0 {
      Text(
        "Extra payments save \(base.count-rows.count) months and \((base.reduce(0){$0+$1.interest}-total).usd) in interest."
      ).foregroundStyle(.teal)
    }
    Divider()
    Text("Equity over time").font(.title3.bold())
    let term = max(1, (h.months + 11) / 12)
    Chart(0...term, id: \.self) { year in
      LineMark(
        x: .value("Year", year),
        y: .value("Equity ($)", Double(h.equity(at: year, schedule: rows)) / 100)
      ).foregroundStyle(.teal)
    }.frame(height: 132)
    hint(
      "Years from today · payment totals use the actual months left, including a short final year.")
    Grid(alignment: .trailing, horizontalSpacing: 14, verticalSpacing: 8) {
      GridRow {
        Text("Year")
        Text("Months")
        Text("Principal")
        Text("Interest")
        Text("Loan left")
        Text("Equity")
      }.bold()
      ForEach(1...term, id: \.self) { y in
        let slice = rows.dropFirst((y - 1) * 12).prefix(12)
        GridRow {
          Text("\(y)")
          Text("\(slice.count)")
          Text(slice.reduce(0) { $0 + $1.principal }.usd)
          Text(slice.reduce(0) { $0 + $1.interest }.usd)
          Text((slice.last?.left ?? 0).usd)
          Text(h.equity(at: y, schedule: rows).usd)
        }
      }
    }.monospacedDigit().frame(maxWidth: .infinity, alignment: .leading)
  }
  @ViewBuilder var retirementPage: some View {
    let main = finances.projection(owner: owner, rate: finances.rate)
    let alt = finances.projection(owner: owner, rate: finances.alternative)
    let last = main[finances.years]
    planningTitle("Retirement scenarios")
    trio(
      (
        last.portfolio.usd, "Portfolio in \(String(2026+last.id))",
        "At \(decimalText(finances.rate))%"
      ), (last.real.usd, "In today’s dollars", "After inflation"),
      (alt[last.id].portfolio.usd, "Alternative", "At \(decimalText(finances.alternative))%"))
    Chart {
      ForEach(main) { point in
        LineMark(
          x: .value("Years from now", point.id),
          y: .value("Balance ($)", Double(point.portfolio) / 100)
        ).foregroundStyle(by: .value("Scenario", "Base"))
      }
      ForEach(alt) { point in
        LineMark(
          x: .value("Years from now", point.id),
          y: .value("Balance ($)", Double(point.portfolio) / 100)
        ).foregroundStyle(by: .value("Scenario", "Alternative"))
      }
    }.chartForegroundStyleScale(["Base": Color.teal, "Alternative": Color.indigo]).frame(
      height: 175)
    hint(
      "Years from today · starts with \(statement.invested.usd) invested. Deposits occur at the start of each month until the stop age. Returns compound monthly. No withdrawals or taxes are modeled."
    )
    if last.overflow || alt[last.id].overflow {
      Text(
        "Projection exceeds the display limit of $10 quadrillion. Reduce the return or time horizon."
      ).foregroundStyle(.orange)
    }
    if main.contains(where: { $0.portfolio < 0 }) || alt.contains(where: { $0.portfolio < 0 }) {
      Text("A planned cost exceeds the portfolio. The shortfall carries forward without interest.")
        .foregroundStyle(.orange)
    }
    VStack(spacing: 10) {
      HStack(spacing: 28) {
        Input("Base return (%)", $finances.rate, 2, -2000...2000)
        Input("Alternative (%)", $finances.alternative, 2, -2000...2000)
      }
      HStack(spacing: 28) {
        Input("Inflation (%)", $finances.inflation, 2, 0...2000)
        Input("Years ahead (1–60)", $finances.years, 0, 1...60)
      }
    }
    Divider()
    ForEach(selectedPeople) { m in
      let b = profile(m.id)
      VStack(alignment: .leading, spacing: 10) {
        Text(m.name).bold()
        HStack(spacing: 28) {
          Input("Age now", b.age, 0, 0...110)
          Input("Stop saving at", b.stop, 0, 0...110)
        }
        HStack(spacing: 28) {
          Input("Monthly deposit ($)", b.monthly, 2, 0...9_999_999)
          Input("Annual change (%)", b.raise, 2, -10000...1000)
        }
      }
    }
    Divider()
    Text("One-time household adjustment").font(.title3.bold())
    HStack(spacing: 20) {
      Input("Cost ($)", $finances.cost)
      Input("Windfall ($)", $finances.windfall)
      Input("In year", $finances.eventYear, 0, 1...60)
    }
    hint(
      finances.eventYear > finances.years
        ? "This adjustment falls outside the projection."
        : "Split equally among household members at the start of \(String(2026+finances.eventYear))."
    )
    Divider()
    line("Base portfolio plus current home equity", (last.portfolio + last.equity).usd, true)
    hint(
      "Nominal projection including the home’s future equity. Excludes cash, vehicles, other debts and the second home."
    )
    Grid(alignment: .trailing, horizontalSpacing: 20, verticalSpacing: 9) {
      GridRow {
        Text("Year")
        Text("Base")
        Text("Alternative")
        Text("Home equity")
        Text("Base + home")
      }.bold()
      ForEach(main) { pt in
        GridRow {
          Text(String(2026 + pt.id))
          Text(pt.portfolio.usd)
          Text(alt[pt.id].portfolio.usd)
          Text(pt.equity.usd)
          Text((pt.portfolio + pt.equity).usd)
        }
      }
    }.monospacedDigit()
  }
}
