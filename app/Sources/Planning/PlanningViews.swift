// SPDX-License-Identifier: MPL-2.0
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
  @State private var selection: TextSelection?
  @State private var rejected = false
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
      VStack(alignment: .trailing, spacing: 4) {
        TextField(
          title,
          text: Binding(
            get: { draft ?? decimalText(n, places) },
            set: { s in
              let comma = Locale.current.decimalSeparator == "," && !s.contains(".")
              let clean = s.replacingOccurrences(of: ",", with: comma ? "." : "")
                .replacingOccurrences(of: "$", with: "")
              let parts = clean.split(separator: ".", omittingEmptySubsequences: false)
              guard clean.count <= 17, parts.count <= (places == 0 ? 1 : 2),
                parts.count < 2 || parts[1].count <= places,
                clean.enumerated().allSatisfy({ i, c in
                  (c.isASCII && c.isNumber) || c == "."
                    || (i == 0 && c == "-" && range.lowerBound < 0)
                })
              else {
                rejected = true
                return
              }
              let value = (Double(clean) ?? 0) * pow(10, Double(places))
              guard abs(value) <= 1e14 else {
                rejected = true
                return
              }
              let converted = Int(value.rounded())
              guard converted <= range.upperBound, converted >= min(0, range.lowerBound) else {
                rejected = true
                return
              }
              rejected = false
              n = max(range.lowerBound, converted)
              draft = clean
            }), selection: $selection
        ).focused($focused).multilineTextAlignment(.trailing).monospacedDigit()
          .textFieldStyle(.roundedBorder)
          #if os(iOS)
            .keyboardType(
              range.lowerBound < 0
                ? .numbersAndPunctuation : (places == 0 ? .numberPad : .decimalPad)
            )
          #endif
          .frame(width: places == 0 && range.upperBound < 10000 ? 74 : (places > 2 ? 145 : 120))
          .onChange(of: focused) { _, v in
            if v {
              let text = decimalText(n, places)
              selection = TextSelection(range: text.startIndex..<text.endIndex)
            } else {
              draft = nil
              selection = nil
              rejected = false
            }
          }
          .onSubmit { draft = nil }
          .help(
            "Range \(decimalText(range.lowerBound,places)) to \(decimalText(range.upperBound,places))"
          )
        if rejected {
          Text(
            "Use \(decimalText(range.lowerBound, places)) to \(decimalText(range.upperBound, places))"
          )
          .font(.caption).foregroundStyle(Color.coral)
          .multilineTextAlignment(.trailing)
          .frame(maxWidth: 128)
        }
      }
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
      }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(!valid)
    }
  }
}

struct AccountEditor: View {
  @Binding var f: Finances
  let people: [Member]
  @State var a: Account

  private var exists: Bool { f.accounts.contains { $0.id == a.id } }
  private var valid: Bool {
    !a.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && (a.kind != .cash || a.locked <= a.balance) && (a.holdings.isEmpty || a.kind.invested)
      && a.holdings.allSatisfy {
        !$0.symbol.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.units > 0
      }
  }

  var body: some View {
    let footer = EditFooter(
      exists: exists, valid: valid,
      remove: { f.accounts.removeAll { $0.id == a.id } },
      save: {
        if let i = f.accounts.firstIndex(where: { $0.id == a.id }) {
          f.accounts[i] = a
        } else {
          f.accounts.append(a)
        }
      })
    WealthSheet(
      title: exists ? "Edit account" : (a.target > 0 ? "Add savings goal" : "Add account"),
      footer: footer
    ) {
      TextField("Account or goal name", text: $a.name)
      LabeledContent("Owner") {
        Picker("Owner", selection: $a.owner) { ForEach(people) { Text($0.name).tag($0.id) } }
          .labelsHidden().pickerStyle(.menu)
      }
      LabeledContent("Type") {
        Picker("Type", selection: $a.kind) {
          ForEach(AssetKind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }.labelsHidden().pickerStyle(.menu)
      }
      Input(a.holdings.isEmpty ? "Balance ($)" : "Additional balance ($)", $a.balance)
      if a.kind == .cash {
        Input("Set aside from emergency use ($)", $a.locked)
        if a.locked > a.balance {
          Text("Set-asides exceed the balance.").foregroundStyle(Color.coral)
        }
      }
      Input("Savings target ($)", $a.target)
      Text("A target of zero keeps the account out of Savings goals.")
        .font(.callout).foregroundStyle(Color.subtle)
      if a.kind.invested || !a.holdings.isEmpty { holdings }
      Divider()
      LabeledContent("Account total", value: a.value.usd).font(.headline).monospacedDigit()
    }
  }

  private var holdings: some View {
    VStack(alignment: .leading, spacing: 12) {
      Divider()
      HStack {
        Text("Holdings").font(.headline)
        Spacer()
        Button("Add holding", systemImage: "plus") {
          a.holdings.append(Holding(symbol: "", units: 0, price: 0))
        }.disabled(!a.kind.invested)
      }
      Text(
        a.kind.invested
          ? "Enter a symbol and quantity for each holding. Prices are manual. Values add to the balance."
          : "Remove holdings before changing the account type."
      )
      .font(.callout).foregroundStyle(Color.subtle)
      ForEach($a.holdings) { $h in
        let id = h.id
        VStack(spacing: 10) {
          HStack {
            TextField("Symbol", text: $h.symbol)
            Text(h.value.usd).monospacedDigit()
            Button("Remove holding", systemImage: "minus.circle", role: .destructive) {
              a.holdings.removeAll { $0.id == id }
            }.labelStyle(.iconOnly)
          }
          Input("Units", $h.units, 6, 0...999_999_999_999)
          Input("Price ($)", $h.price, 2, 0...99_999_999)
        }.folio()
      }
    }
  }
}

struct DebtEditor: View {
  @Binding var f: Finances
  let people: [Member]
  @State var d: Debt

  var body: some View {
    let exists = d.card == nil && f.debts.contains { $0.id == d.id }
    let footer = EditFooter(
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
    WealthSheet(title: d.card != nil ? d.name : (exists ? "Edit debt" : "Add debt"), footer: footer)
    {
      if d.card != nil {
        Text("Card activity shows \(d.amount.usd) posted. Enter your APR and monthly payment.")
      } else {
        Text(
          "Use a loan or a separate revolving account. Card activity and the mortgage already count toward net worth."
        )
        .foregroundStyle(Color.subtle)
        TextField("Account name", text: $d.name)
        LabeledContent("Owner") {
          Picker("Owner", selection: $d.owner) { ForEach(people) { Text($0.name).tag($0.id) } }
            .labelsHidden().pickerStyle(.menu)
        }
        Input("Outstanding ($)", $d.amount)
      }
      Input("APR (%)", $d.apr, 2, 0...10000)
      Input("Monthly payment ($)", $d.payment)
      Input("Extra each month ($)", $d.extra)
      Input("Credit limit ($) · optional", $d.limit)
      Divider()
      if let result = d.payoff(d.payment + d.extra) {
        Text("\(result.months) months · \(result.interest.usd) in interest").font(.headline)
        if d.extra > 0, let base = d.payoff(d.payment) {
          Text(
            "Saves \(base.months - result.months) months and \((base.interest - result.interest).usd) in interest."
          )
          .foregroundStyle(Color.inkAccent)
        }
      } else {
        Text("Increase the payment to clear this balance within 100 years.").foregroundStyle(
          Color.coral)
      }
    }
  }
}

extension Workspace {
  var statement: Statement { finances.summary(p, owner: owner) }
  var selectedPeople: [Member] { p.members.filter { owner == nil || $0.id == owner } }
  func person(_ id: Int) -> String { p.members.first { $0.id == id }?.name ?? "Member" }

  private func scope(_ title: String) -> some View {
    HStack {
      Text(title).font(compact ? .headline : .editorial(21))
      Spacer()
      Picker("View", selection: $owner) {
        Text("Household").tag(nil as Int?)
        ForEach(p.members) { Text($0.name).tag(Optional($0.id)) }
      }.pickerStyle(.menu).labelsHidden().frame(maxWidth: compact ? 155 : 220, alignment: .trailing)
    }
  }

  func hint(_ text: String) -> some View {
    Text(text).font(.callout).foregroundStyle(Color.subtle).fixedSize(
      horizontal: false, vertical: true)
  }

  @ViewBuilder var worthPage: some View {
    let s = statement
    VStack(alignment: .leading, spacing: 16) {
      scope("Balance sheet")
      Divider()
      WealthMetrics(
        (s.worth.usd, "Net worth", "After posted balances"),
        (s.assets.usd, "Assets", "Includes property"),
        (s.liabilities.usd, "Liabilities", "Includes mortgage"), warning: s.worth < 0)
      if s.assets > 0 && s.liabilities >= 0 {
        WealthTrack(
          part: s.worth, total: s.assets, reserved: s.liabilities, reservedColor: .sea)
        HStack {
          Label("Net worth", systemImage: "circle.fill").foregroundStyle(Color.inkAccent)
          Spacer()
          Label(
            "Debt · \(String(format: "%.1f", Double(s.liabilities) * 100 / Double(s.assets)))% of assets",
            systemImage: "circle.fill"
          )
          .foregroundStyle(Color.coral)
        }.font(.callout)
      }
      Divider()
      WealthPair {
        VStack(spacing: 9) {
          line("Invested", s.invested.usd, true)
          line("Home equity", (s.property - s.mortgage).usd)
        }
        VStack(spacing: 9) {
          line("Loans and other debt", s.loans.usd)
          line("Posted cards", s.cards.usd)
        }
      }
      hint(
        "The cardholder carries posted debt. Excludes \(s.pending.usd) pending, household tabs and event IOUs."
      )
    }.folio()

    heading("Accounts", "Add account") {
      edit = .account(Account(name: "", owner: owner ?? 0, kind: .cash))
    }
    let visible = AssetKind.allCases.filter { kind in
      (kind == .cash && (owner == nil || owner == 0)) || s.accounts.contains { $0.kind == kind }
    }
    LazyVGrid(columns: panels, spacing: 18) {
      ForEach(visible, id: \.self) { kind in
        let rows = s.accounts.filter { $0.kind == kind }
        let checking = kind == .cash && (owner == nil || owner == 0)
        VStack(alignment: .leading, spacing: 7) {
          line(kind.rawValue, (rows.reduce(checking ? s.checking : 0) { $0 + $1.value }).usd, true)
            .foregroundStyle(Color.inkAccent).padding(.bottom, 5)
          if checking {
            accountRow(p.isDemo ? "Opening checking" : "Checking", person(0), s.checking, .budget)
          }
          ForEach(rows) { a in
            let detail = ([person(a.owner)] + a.holdings.map(\.symbol)).joined(separator: " · ")
            accountRow(
              a.name,
              detail + (a.kind == .cash && a.locked > 0 ? " · \(a.locked.usd) set aside" : ""),
              a.value, .account(a))
          }
        }.folio()
      }
      VStack(alignment: .leading, spacing: 12) {
        line("Property value", s.property.usd, true)
        line("Mortgage outstanding", s.mortgage.usd)
        Button("Review mortgage and ownership", systemImage: "house") { page = .mortgage }
      }.folio()
    }
  }

  @ViewBuilder private func accountRow(
    _ name: String, _ detail: String, _ amount: Int, _ editor: Editor
  ) -> some View {
    Divider()
    Button {
      edit = editor
    } label: {
      HStack(spacing: 10) {
        VStack(alignment: .leading, spacing: 3) {
          Text(name).fontWeight(.medium)
          hint(detail)
        }
        Spacer(minLength: 0)
        Text(amount.usd).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
        Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Color.subtle)
      }
      .frame(minHeight: 44).contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityHint("Edit account").help("Edit \(name)")
  }

  @ViewBuilder var goalsPage: some View {
    let s = statement
    let n = finances.goalMonths
    let target = s.goals.reduce(0) { $0 + $1.target }
    let gap = s.gap(pooled: finances.pooled)
    VStack(alignment: .leading, spacing: 16) {
      scope("Savings pace")
      Divider()
      WealthMetrics(
        (s.pace(n, pooled: finances.pooled).usd, "Save each month", "For \(n) months"),
        (gap.usd, "Still needed", "Across \(s.goals.count) goals"),
        (target.usd, "Targets", "Before returns"))
      if target > 0 {
        WealthTrack(part: target - gap, total: target)
        line("Funded toward targets", (target - gap).usd)
      }
      Divider()
      WealthPair {
        Picker("Horizon in months", selection: $finances.goalMonths) {
          ForEach([3, 6, 9, 12, 18], id: \.self) { Text("\($0) mo").tag($0) }
        }.pickerStyle(.segmented).labelsHidden()
        Toggle("Pool goal surpluses", isOn: $finances.pooled)
      }
      hint(
        finances.pooled
          ? "Excess above one target offsets other gaps here. Each account below still shows its own pace."
          : "Each target stands alone. Accounts without targets stay out of the calculation. No transfers are scheduled."
      )
    }.folio()
    heading("Account targets", "Add goal") {
      edit = .account(Account(name: "", owner: owner ?? 0, kind: .cash, target: 100000))
    }
    VStack(alignment: .leading, spacing: 13) {
      if s.goals.isEmpty { hint("Add a goal or set a target on an account in Net worth.") }
      ForEach(s.goals) { a in
        if a.id != s.goals.first?.id { Divider() }
        Button {
          edit = .account(a)
        } label: {
          VStack(alignment: .leading, spacing: 8) {
            HStack {
              VStack(alignment: .leading, spacing: 2) {
                Text(a.name).font(.headline)
                hint(person(a.owner))
              }
              Spacer()
              if a.gap == 0 {
                Label("Funded", systemImage: "checkmark.circle.fill").foregroundStyle(
                  Color.inkAccent)
              } else {
                Text("\(a.pace(n).usd) / mo").fontWeight(.semibold)
              }
              Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Color.subtle)
            }
            WealthTrack(part: a.value, total: a.target)
            HStack {
              hint("\(a.value.usd) of \(a.target.usd)")
              Spacer()
              hint(a.value > a.target ? "\((a.value - a.target).usd) over" : "\(a.gap.usd) to go")
                .multilineTextAlignment(.trailing)
            }
          }.monospacedDigit().contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityHint("Edit goal").help("Edit \(a.name)")
      }
    }.folio()
  }
}

extension Workspace {
  @ViewBuilder var debtPage: some View {
    let s = statement
    let debts = finances.payoffDebts(p, owner: owner)
    let results = debts.map { $0.payoff($0.payment + $0.extra) }
    let valid = results.allSatisfy { $0 != nil }
    let term = results.compactMap { $0?.months }.max() ?? 0
    let total = debts.reduce(0) { $0 + $1.amount }
    VStack(alignment: .leading, spacing: 16) {
      scope("Payoff plan")
      Divider()
      WealthMetrics(
        (total.usd, "Balances", "Excludes mortgage"),
        (valid ? "\(term) mo" : "Review", "Time to clear", "Parallel payments"),
        (
          valid ? results.reduce(0) { $0 + ($1?.interest ?? 0) }.usd : "—", "Interest",
          "With extra payments"
        ))
      if valid && term > 0 {
        let schedules = debts.map { $0.schedule($0.payment + $0.extra) }
        let balances = (0..<term).map { i in
          schedules.reduce(0) { $0 + ($1.indices.contains(i) ? $1[i].left : 0) }
        }
        Text("Outstanding principal").font(.headline)
        WealthChart(values: [total] + balances, monthly: true)
      }
      if owner == nil || owner == 0 {
        Toggle("Include posted cards (\(s.cards.usd))", isOn: $finances.modelCards)
      }
      hint(
        "Assumes fixed APR, monthly interest and no new borrowing. Sample cards start at 0% and $200 a month. Projections leave Cash flow unchanged."
      )
    }.folio()
    heading("Loans and cards", "Add debt") {
      edit = .loan(Debt(name: "", owner: owner ?? 0, amount: 0, apr: 0, payment: 0))
    }
    if debts.isEmpty { hint("Add a loan or a revolving account to compare payment options.") }
    LazyVGrid(columns: panels, spacing: 18) {
      ForEach(debts) { d in debtPanel(d) }
    }
  }

  private var panels: [GridItem] {
    Array(
      repeating: GridItem(.flexible(), spacing: 18, alignment: .topLeading),
      count: twoColumns ? 2 : 1)
  }

  private func debtPanel(_ d: Debt) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        VStack(alignment: .leading, spacing: 3) {
          Text(d.name).font(.headline)
          hint("\(person(d.owner)) · \(decimalText(d.apr))% APR")
        }
        Spacer()
        Text(d.amount.usd).font(.headline).monospacedDigit()
        Button("Edit") { edit = .loan(d) }.accessibilityLabel("Edit \(d.name)")
      }
      if d.limit > 0 {
        WealthTrack(part: d.amount, total: d.limit, color: d.amount > d.limit ? .coral : .inkAccent)
        hint(
          "\(decimalText(Int((Double(d.amount) * 10000 / Double(d.limit)).rounded())))% of \(d.limit.usd) credit used"
        )
      }
      Divider()
      line("Monthly payment", "\(d.payment.usd) + \(d.extra.usd) extra")
      if let result = d.payoff(d.payment + d.extra) {
        line("Payoff", "\(result.months) mo · \(result.interest.usd) interest")
        if d.extra > 0, let base = d.payoff(d.payment) {
          Text(
            "Saves \(base.months - result.months) months and \((base.interest - result.interest).usd) in interest."
          )
          .foregroundStyle(Color.inkAccent)
        }
      } else {
        Text("Increase the payment to clear this balance within 100 years.").foregroundStyle(
          Color.coral)
      }
      Divider()
      Text("Monthly payments by term").font(.subheadline.weight(.semibold))
      monthlyOptions([12, 24, 36, 48], narrow: twoColumns) { d.payment(for: $0) }
    }.folio()
  }

  private func monthlyOptions(_ months: [Int], narrow: Bool = false, amount: (Int) -> Int)
    -> some View
  {
    let values = months.map(amount)
    return LazyVGrid(
      columns: Array(
        repeating: GridItem(.flexible(), spacing: 14, alignment: .leading),
        count: compact || narrow ? 2 : 4), spacing: 12
    ) {
      ForEach(months.indices, id: \.self) { i in
        VStack(alignment: .leading, spacing: 4) {
          hint("\(months[i]) months")
          Text(values[i].usd).font(.headline).monospacedDigit()
            .lineLimit(1).minimumScaleFactor(0.65)
        }
      }
    }
  }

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
    let basic = safety.runway(benefits: false)
    let full = safety.runway(benefits: true)
    wealthColumns {
      VStack(alignment: .leading, spacing: 16) {
        scope("If income stops")
        Divider()
        WealthMetrics(
          (safety.cash.usd, "Cash left", "After reserves"),
          (length(basic), "Runway", "No benefits"),
          (length(full), "With benefits", "Limited by weeks"),
          warning: safety.cash < 0)
        if let basic, let full, full > 0 {
          VStack(alignment: .leading, spacing: 8) {
            let scale = max(6, Int(ceil(full)))
            let core = Int((basic * 100).rounded())
            WealthTrack(
              part: core, total: scale * 100, reserved: Int((full * 100).rounded()) - core,
              reservedColor: .sea)
            HStack {
              Label("Cash", systemImage: "circle.fill").foregroundStyle(Color.inkAccent)
              Label("Benefits", systemImage: "circle.fill").foregroundStyle(Color.sea)
              Spacer()
              hint("\(scale) months")
            }.font(.callout)
          }
        }
        Divider()
        line("Checking and cash accounts", s.cash.usd)
        line("Set aside in Net worth", (s.cash - s.available).usd)
        Toggle(
          "Reserve posted cards and holds (\((s.cards + s.pending).usd))", isOn: $finances.holdCards
        )
        line("Monthly essentials", safety.bills.usd, true)
        if safety.cash < 0 {
          Text("Cash falls short by \((-safety.cash).usd).").foregroundStyle(Color.coral)
        }
        if selectedPeople.contains(where: { profile($0.id).wrappedValue.bills == 0 }) {
          Text("Add essentials for each person to estimate full coverage.").foregroundStyle(
            Color.coral)
        }
        hint(
          "Cash excludes investments, retirement, vehicles, home equity and reimbursements. A savings goal only restricts cash when you enter a set-aside."
        )
        Button("Review cash accounts") { page = .worth }
      }.folio()

      VStack(alignment: .leading, spacing: 14) {
        Text("Monthly cash without income").font(.editorial(21))
        monthlyOptions([3, 6, 9, 12]) { max(0, safety.cash) / $0 }
      }.folio()

    } aside: {
      VStack(alignment: .leading, spacing: 14) {
        Text("Runway assumptions").font(.editorial(21))
        hint(
          "Include loan payments in essentials. Prepayments reduce bills for the months covered. Benefits are spread across months until the week limit."
        )
        WealthPair {
          Input("Prepaid home bill ($)", $finances.mortgagePrepaid)
          Input("Months covered", $finances.mortgageMonths, 0, 0...120)
        }
        hint("Home prepayments follow ownership. Other prepaid amounts apply individually.")
        ForEach(selectedPeople) { m in
          let b = profile(m.id)
          Divider()
          Text(m.name).font(.headline)
          Input("Monthly essentials ($)", b.bills)
          WealthPair {
            Input("Weekly benefit ($)", b.weekly)
            Input("Weeks", b.weeks, 0, 0...104)
          }
          WealthPair {
            Input("Other prepaid bill ($)", b.prepaid)
            Input("Months covered", b.prepaidMonths, 0, 0...120)
          }
        }
      }.folio()
    }
  }
}

extension Workspace {
  @ViewBuilder var mortgagePage: some View {
    let binding = secondHome ? $finances.second : $finances.home
    let h = binding.wrappedValue
    let rows = h.schedule
    let total = rows.reduce(0) { $0 + $1.interest }
    let base = h.loan.schedule(h.payment, term: h.months)
    let term = max(1, (h.months + 11) / 12)
    let equity = (0...term).map { h.equity(at: $0, schedule: rows) }
    wealthColumns {
      VStack(alignment: .leading, spacing: 16) {
        WealthPair {
          Text("Property equity").font(.editorial(21)).frame(
            maxWidth: .infinity, alignment: .leading)
          Picker("Property", selection: $secondHome) {
            Text("Current home").tag(false)
            Text("Second home").tag(true)
          }.pickerStyle(.segmented).labelsHidden()
        }
        Divider()
        WealthMetrics(
          (
            h.equity.usd, "Equity today",
            h.value > 0
              ? "\(String(format:"%.1f",100 * Double(h.equity) / Double(h.value)))% owned"
              : "No market value"
          ),
          (
            (h.payment + (h.loan.amount > 0 ? h.loan.extra : 0)).usd, "Monthly payment",
            "Principal and interest"
          ),
          (total.usd, "Total interest", "\(rows.count) payments left"), warning: h.equity < 0)
        Text("Projected equity").font(.headline)
        WealthChart(values: equity, year: p.year)
        if h.loan.extra > 0 {
          Text(
            "Extra payments save \(base.count - rows.count) months and \((base.reduce(0) { $0 + $1.interest } - total).usd) in interest."
          )
          .foregroundStyle(Color.inkAccent)
        }
        hint(
          secondHome
            ? "This purchase scenario stays out of Net worth and Retirement."
            : "This home counts toward Net worth and Retirement. Payments use current principal and remaining term, excluding taxes and insurance."
        )
      }.folio()
    } aside: {
      VStack(alignment: .leading, spacing: 14) {
        Text("Loan terms").font(.editorial(21))
        WealthPair {
          Input("Property value ($)", binding.value)
          Input("Loan remaining ($)", binding.loan.amount)
        }
        WealthPair {
          Input("Annual rate (%)", binding.loan.apr, 2, 0...5000)
          Input("Term in months (1–600)", binding.months, 0, 1...600)
        }
        WealthPair {
          Input("Extra per month ($)", binding.loan.extra)
          Input("Appreciation (%)", binding.appreciation, 2, -2000...2000)
        }
        if !secondHome, let partner = finances.coOwner {
          Divider()
          Text("Ownership").font(.headline)
          WealthPair {
            Input("Share for \(person(0)) (%)", $finances.ownership, 0, 0...100)
            LabeledContent("Other \(100 - finances.ownership)%") {
              Picker(
                "Co-owner", selection: Binding(get: { partner }, set: { finances.coOwner = $0 })
              ) {
                ForEach(p.members.filter { $0.id != 0 }) { Text($0.name).tag($0.id) }
              }.labelsHidden().pickerStyle(.menu)
            }
          }
        }
      }.id(secondHome).folio()
    }
    VStack(alignment: .leading, spacing: 14) {
      Text("Annual payments and equity").font(.editorial(21))
      hint(
        "Equity at each anniversary. Payment totals use the actual months left, including a short final year."
      )
      AnnualTable(
        headings: ["Year", "Months", "Principal", "Interest", "Loan left", "Equity"],
        rows: (1...term).map { y in
          let slice = rows.dropFirst((y - 1) * 12).prefix(12)
          let principal = slice.reduce(0) { $0 + $1.principal }
          let interest = slice.reduce(0) { $0 + $1.interest }
          return [
            String(p.year + y), String(slice.count), principal.usd, interest.usd,
            (slice.last?.left ?? 0).usd, equity[y].usd,
          ]
        })
    }.folio()
  }

  @ViewBuilder var retirementPage: some View {
    let main = finances.projection(owner: owner, rate: finances.rate)
    let alt = finances.projection(owner: owner, rate: finances.alternative)
    let last = main[finances.years]
    wealthColumns {
      VStack(alignment: .leading, spacing: 16) {
        scope("Portfolio outlook")
        Divider()
        WealthMetrics(
          (
            last.portfolio.usd, "Portfolio in \(String(p.year + last.id))",
            "At \(decimalText(finances.rate))%"
          ),
          (last.real.usd, "Today’s dollars", "After inflation"),
          (alt[last.id].portfolio.usd, "Alternative", "At \(decimalText(finances.alternative))%"),
          warning: last.portfolio < 0)
        WealthChart(values: main.map(\.portfolio), comparison: alt.map(\.portfolio), year: p.year)
        hint(
          "Starts with \(statement.invested.usd) invested. Deposits occur at the start of each month until the stop age. Returns compound monthly. Excludes withdrawals and taxes."
        )
        if last.overflow || alt[last.id].overflow {
          Text(
            "Projection exceeds the $10 quadrillion display limit. Reduce the return or time horizon."
          )
          .foregroundStyle(Color.coral)
        }
        if main.contains(where: { $0.portfolio < 0 }) || alt.contains(where: { $0.portfolio < 0 }) {
          Text(
            "A planned cost exceeds the portfolio. The shortfall carries forward without interest."
          )
          .foregroundStyle(Color.coral)
        }
      }.folio()
    } aside: {
      VStack(alignment: .leading, spacing: 14) {
        Text("Assumptions").font(.editorial(21))
        WealthPair {
          Input("Base return (%)", $finances.rate, 2, -2000...2000)
          Input("Alternative (%)", $finances.alternative, 2, -2000...2000)
        }
        WealthPair {
          Input("Inflation (%)", $finances.inflation, 2, 0...2000)
          Input("Years ahead (1–60)", $finances.years, 0, 1...60)
        }
        Divider()
        Text("One-time household adjustment").font(.headline)
        WealthPair {
          Input("Cost ($)", $finances.cost)
          Input("Windfall ($)", $finances.windfall)
        }
        Input("Years from now", $finances.eventYear, 0, 1...60)
        hint(
          finances.eventYear > finances.years
            ? "This adjustment falls outside the projection."
            : "Split equally at the start of \(String(p.year + finances.eventYear)).")
      }.folio()
    }
    VStack(alignment: .leading, spacing: 14) {
      Text("Monthly contributions").font(.editorial(21))
      ForEach(selectedPeople) { m in
        let b = profile(m.id)
        Divider()
        Text(m.name).font(.headline)
        WealthPair {
          Input("Age now", b.age, 0, 0...110)
          Input("Stop saving at", b.stop, 0, 0...110)
        }
        WealthPair {
          Input("Monthly deposit ($)", b.monthly, 2, 0...9_999_999)
          Input("Annual change (%)", b.raise, 2, -10000...1000)
        }
      }
    }.folio()
    VStack(alignment: .leading, spacing: 14) {
      Text("Portfolio and home equity").font(.editorial(21))
      line(
        "Base plus home in \(String(p.year + last.id))", (last.portfolio + last.equity).usd, true)
      hint(
        "Nominal value including future equity in the current home. Excludes cash, vehicles, other debts and the second home."
      )
      AnnualTable(
        headings: ["Year", "Base", "Alternative", "Home equity", "Base + home"],
        rows: main.map { pt in
          [
            String(p.year + pt.id), pt.portfolio.usd, alt[pt.id].portfolio.usd,
            pt.equity.usd, (pt.portfolio + pt.equity).usd,
          ]
        })
    }.folio()
  }
}
