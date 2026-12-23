// SPDX-License-Identifier: MPL-2.0
import SwiftUI

func decimalText(_ n: Int, _ places: Int = 2) -> String {
  String(format: "%.*f", places, Double(n) / pow(10, Double(places)))
}
// 8.5%, 8.25% or 4%, without padding zeros.
func rateText(_ points: Int) -> String {
  (Double(points) / 100).formatted(
    .number.precision(.fractionLength(0...2)).locale(Locale(identifier: "en_US"))) + "%"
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
  var action = "Delete"
  var question = "Delete this record?"
  var explanation = "Its contents are deleted too."
  @Environment(\.dismiss) var dismiss
  @State var confirm = false
  var body: some View {
    HStack {
      if exists {
        // iPad shows the question and explanation only when both are asked for.
        Button("\(action)…", role: .destructive) { confirm = true }
          .confirmationDialog(question, isPresented: $confirm, titleVisibility: .visible) {
            Button(action, role: .destructive) {
              remove()
              dismiss()
            }
          } message: {
            Text(explanation)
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
      },
      question: "Delete \(d.name)?",
      explanation:
        "This removes \(d.amount.usd) from what you owe here. Your real loan doesn’t change.")
    WealthSheet(title: d.card != nil ? d.name : (exists ? "Edit debt" : "Add debt"), footer: footer)
    {
      if d.card != nil {
        Text("Activity shows \(d.amount.usd) posted. Enter your APR and monthly payment.")
      } else {
        Text(
          "Use a loan or a separate revolving account. Activity and the mortgage already count toward net worth."
        )
        .foregroundStyle(Color.subtle)
        TextField("Account name", text: $d.name)
        if people.count > 1 {
          LabeledContent("Owner") {
            Picker("Owner", selection: $d.owner) { ForEach(people) { Text($0.name).tag($0.id) } }
              .labelsHidden().pickerStyle(.menu)
          }
        }
        Input("Outstanding ($)", $d.amount)
      }
      Input("APR (%)", $d.apr, 2, 0...10000)
      Input("Monthly payment ($)", $d.payment)
      Input("Extra each month ($)", $d.extra)
      Input("Credit limit ($) · optional", $d.limit)
      Divider()
      if let result = d.payoff(d.payment + d.extra) {
        Text("\(plural(result.months, "month")) · \(result.interest.usd) in interest").font(
          .headline)
        if d.extra > 0, let base = d.payoff(d.payment) {
          Text(
            "Saves \(plural(base.months - result.months, "month")) and \((base.interest - result.interest).usd) in interest."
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

  // A picker with one person in it is only noise.
  // Without a title it is only the picker, for pages whose name already says it.
  func scope(_ title: String? = nil) -> some View {
    HStack {
      if let title {
        Text(title).font(compact ? .headline : .editorial(21)).accessibilityAddTraits(.isHeader)
      }
      Spacer()
      if !p.isSolo {
        Picker("View", selection: $owner) {
          Text("Household").tag(nil as Int?)
          ForEach(p.members) { Text($0.name).tag(Optional($0.id)) }
        }.pickerStyle(.menu).labelsHidden()
          .frame(maxWidth: compact ? 155 : 220, alignment: .trailing)
      }
    }
  }

  func hint(_ text: String) -> some View {
    Text(text).font(.callout).foregroundStyle(Color.subtle).fixedSize(
      horizontal: false, vertical: true)
  }
}

extension Workspace {
  @ViewBuilder var debtPage: some View {
    let s = statement
    let debts = finances.payoffDebts(p, owner: owner)
    let mine = owner == nil || owner == 0
    if debts.isEmpty {
      if !p.isSolo { scope() }
      PuffinEmptyState(
        title: "No debts to pay off",
        message:
          "Add a loan or card balance to see when it will be paid off and what a little extra each month saves."
      ) {
        VStack(spacing: 10) {
          Button("Add debt") { newDebt() }.buttonStyle(.borderedProminent)
          if mine && s.cards > 0 {
            Button("Use my card balances · \(s.cards.usd)") { finances.modelCards = true }
          }
        }
      }
    } else {
      debtPlan(debts, cards: mine ? s.cards : 0)
    }
    related([.mortgage, .worth])
  }

  private func newDebt() {
    edit = .loan(Debt(name: "", owner: owner ?? 0, amount: 0, apr: 0, payment: 0))
  }

  @ViewBuilder private func debtPlan(_ debts: [Debt], cards: Int) -> some View {
    let results = debts.map { $0.payoff($0.payment + $0.extra) }
    let valid = results.allSatisfy { $0 != nil }
    let term = results.compactMap { $0?.months }.max() ?? 0
    let total = debts.reduce(0) { $0 + $1.amount }
    VStack(alignment: .leading, spacing: 16) {
      scope("Payoff plan")
      Divider()
      WealthMetrics(
        (total.usd, "You owe", "Without the mortgage"),
        (
          valid ? plural(term, "month") : "Not yet", "Paid off in",
          valid ? "Paying all of them at once" : "Raise a payment below"
        ),
        (
          valid ? results.reduce(0) { $0 + ($1?.interest ?? 0) }.usd : "—", "Interest",
          "With extra payments"
        ))
      if valid && term > 0 {
        let schedules = debts.map { $0.schedule($0.payment + $0.extra) }
        let balances = (0..<term).map { i in
          schedules.reduce(0) { $0 + ($1.indices.contains(i) ? $1[i].left : 0) }
        }
        Text("What’s left to pay").font(.headline)
        WealthChart(values: [total] + balances, monthly: true)
      }
      if cards > 0 || (finances.modelCards && debts.contains { $0.card != nil }) {
        Toggle("Include card balances (\(cards.usd))", isOn: $finances.modelCards)
          .toggleStyle(.row)
      }
      hint(
        "Assumes the rate stays the same and you borrow nothing new."
          + (p.isDemo ? " Sample cards start at 0% and $200 a month." : "")
          + " This doesn’t change your Ledger.")
    }.folio()
    heading("Loans and cards", "Add debt") { newDebt() }
    LazyVGrid(columns: panels, spacing: 18) {
      ForEach(debts) { d in debtPanel(d) }
    }
  }

  var panels: [GridItem] {
    Array(
      repeating: GridItem(.flexible(), spacing: 18, alignment: .topLeading),
      count: twoColumns ? 2 : 1)
  }

  private func debtPanel(_ d: Debt) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        VStack(alignment: .leading, spacing: 3) {
          Text(d.name).font(.headline)
          hint((p.isSolo ? "" : "\(person(d.owner)) · ") + "\(rateText(d.apr)) APR")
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
        line("Paid off in", "\(plural(result.months, "month")) · \(result.interest.usd) interest")
        if d.extra > 0, let base = d.payoff(d.payment) {
          Text(
            "Saves \(plural(base.months - result.months, "month")) and \((base.interest - result.interest).usd) in interest."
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
    return months >= 1200 ? "100+ years" : String(format: "%.1f months", months)
  }

  @ViewBuilder var reservePage: some View {
    let s = statement
    let safety = finances.safety(s, owner: owner)
    let basic = safety.runway(benefits: false)
    let full = safety.runway(benefits: true)
    wealthColumns {
      if safety.bills == 0 {
        if !p.isSolo { scope() }
        PuffinEmptyState(
          title: "How long would your savings last?",
          message: "Enter what you have to pay each month. You’ll see how many months "
            + (safety.cash > 0 ? "\(safety.cash.usd) would cover" : "you could cover")
            + " without income."
        ) {
          if owner ?? 0 == 0 && p.monthlyBills > 0 {
            Button("Use my recurring bills · \(p.monthlyBills.wholeUSD) a month") { useBills() }
              .buttonStyle(.borderedProminent)
          }
        }
      } else {
        VStack(alignment: .leading, spacing: 16) {
          scope("If income stops")
          Divider()
          WealthMetrics(
            (safety.cash.usd, "Cash you could use", "After card balances"),
            (length(basic), "Would last", "Without benefits"),
            (length(full), "With benefits", "While they last"),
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
          line("Kept out of the emergency fund", (s.cash - s.available).usd)
          Toggle(
            "Pay off cards first (\((s.cards + s.pending).usd))", isOn: $finances.holdCards
          ).toggleStyle(.row)
          line("Monthly essentials", safety.bills.usd, true)
          if safety.cash < 0 {
            Text("Cash falls short by \((-safety.cash).usd).").foregroundStyle(Color.coral)
          }
          if selectedPeople.contains(where: { profile($0.id).wrappedValue.bills == 0 }) {
            hint("Someone here has no essentials entered, so this may be too hopeful.")
          }
          hint(
            "Counts checking and savings only. A goal’s money counts too, unless you keep it out in the account’s options."
          )
        }.folio()

        VStack(alignment: .leading, spacing: 14) {
          Text("Monthly cash without income").font(.editorial(21))
          monthlyOptions([3, 6, 9, 12]) { max(0, safety.cash) / $0 }
        }.folio()
      }
    } aside: {
      VStack(alignment: .leading, spacing: 14) {
        Text("What you’d have to pay").font(.editorial(21))
        hint("Rent or mortgage, food, utilities, insurance and loan payments.")
        ForEach(selectedPeople) { m in
          let b = profile(m.id)
          Divider()
          if !p.isSolo { Text(m.name).font(.headline) }
          Input("Monthly essentials ($)", b.bills)
          if m.id == 0 && p.monthlyBills > 0 && b.wrappedValue.bills != p.monthlyBills
            && safety.bills > 0
          {
            Button("Use my recurring bills · \(p.monthlyBills.wholeUSD)") { useBills() }
              .buttonStyle(.borderless)
          }
          WealthPair {
            Input("Weekly benefit ($)", b.weekly)
            Input("Weeks", b.weeks, 0, 0...104)
          }
          WealthPair {
            Input("Bill paid ahead ($)", b.prepaid)
            Input("Months covered", b.prepaidMonths, 0, 0...120)
          }
        }
        Divider()
        WealthPair {
          Input("Home payment paid ahead ($)", $finances.mortgagePrepaid)
          Input("Months covered", $finances.mortgageMonths, 0, 0...120)
        }
        hint(
          "Bills paid ahead lower your costs for those months. Benefits, such as unemployment, are spread evenly until the weeks run out."
            + (p.isSolo ? "" : " The home payment is split by ownership."))
      }.folio()
    }
    related([.worth, .goals])
  }

  private func useBills() {
    change("Essentials filled in from your recurring bills.") {
      profile(0).wrappedValue.bills = p.monthlyBills
    }
  }
}

extension Workspace {
  private var homePicker: some View {
    Picker("Property", selection: $secondHome) {
      Text("Current home").tag(false)
      Text("Second home").tag(true)
    }.pickerStyle(.segmented).labelsHidden()
  }

  @ViewBuilder var mortgagePage: some View {
    let binding = secondHome ? $finances.second : $finances.home
    let h = binding.wrappedValue
    let rows = h.schedule
    let total = rows.reduce(0) { $0 + $1.interest }
    let base = h.loan.schedule(h.payment, term: h.months)
    let term = max(1, (h.months + 11) / 12)
    let equity = (0...term).map { h.equity(at: $0, schedule: rows) }
    let empty = h.value == 0 && h.loan.amount == 0
    wealthColumns {
      if empty {
        homePicker
        PuffinEmptyState(
          title: secondHome ? "Thinking about another home?" : "How much of your home is yours?",
          message: secondHome
            ? "Enter its price and loan to compare payments and equity. It stays out of your net worth."
            : "Enter what your home is worth and what you owe. You’ll see your equity grow and what extra payments save."
        ) {}
      } else {
        VStack(alignment: .leading, spacing: 16) {
          WealthPair {
            Text("Property equity").font(.editorial(21)).frame(
              maxWidth: .infinity, alignment: .leading)
            homePicker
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
              "Extra payments save \(plural(base.count - rows.count, "month")) and \((base.reduce(0) { $0 + $1.interest } - total).usd) in interest."
            )
            .foregroundStyle(Color.inkAccent)
          }
          hint(
            secondHome
              ? "Only a comparison. This home stays out of your net worth."
              : "This home counts toward your net worth. The payment leaves out taxes and insurance."
          )
        }.folio()
      }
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
    if !empty {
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
              (slice.last?.left ?? 0).usd, equity[y].wholeUSD,
            ]
          })
      }.folio()
    }
    related([.debt, .worth])
  }

  // A placeholder age isn't an answer. Remember that someone entered one.
  private func age(_ id: Int, _ value: WritableKeyPath<Profile, Int>) -> Binding<Int> {
    let b = profile(id)
    return Binding(
      get: { b.wrappedValue[keyPath: value] },
      set: {
        var next = b.wrappedValue
        next[keyPath: value] = $0
        next.ageConfirmed = true
        b.wrappedValue = next
      })
  }

  @ViewBuilder var retirementPage: some View {
    let empty =
      statement.invested == 0 && finances.windfall == 0
      && selectedPeople.allSatisfy { profile($0.id).wrappedValue.monthly == 0 }
      && finances.unassignedDeposit(p, owner: owner) == 0
      && finances.outlook(p, owner: owner, scope: .investments, months: 12).added[12] == 0
    wealthColumns {
      if empty {
        if !p.isSolo { scope() }
        PuffinEmptyState(
          title: "What could retirement look like?",
          message:
            "Enter your age and what you put away each month below, or add an investment account."
        ) {
          Button("Add investment account") {
            edit = .account(Account(name: "", owner: owner ?? 0, kind: .retirement))
          }.buttonStyle(.borderedProminent)
        }
      } else {
        retirementOutlook
      }
      retirementDeposits
    } aside: {
      retirementAssumptions
    }
    if !empty { retirementTable }
    related([.worth, .goals, .reserves])
  }

  @ViewBuilder private var retirementOutlook: some View {
    let months = finances.years * 12
    let base = finances.outlook(p, owner: owner, scope: .investments, months: months)
    let other = finances.outlook(
      p, owner: owner, scope: .investments, months: months, rate: finances.alternative)
    let last = finances.projection(p, owner: owner)[finances.years]
    let own = finances.accounts.contains {
      $0.kind.invested && $0.yearlyReturn != nil && (owner == nil || $0.owner == owner)
    }
    VStack(alignment: .leading, spacing: 16) {
      scope("Retirement savings")
      Divider()
      WealthMetrics(
        (
          last.portfolio.wholeUSD, "In \(String(p.year + last.id))",
          own ? "At each account’s return" : "At \(rateText(finances.rate)) a year"
        ),
        (last.real.wholeUSD, "In today’s dollars", "After inflation"),
        (
          other.balances[months].wholeUSD, "Comparison",
          "At \(rateText(finances.alternative)) a year"
        ),
        warning: last.portfolio < 0)
      SavingsChart(
        past: finances.timeline(owner: owner, scope: .investments, today: p.today),
        outlook: base, alternative: other, today: cal.startOfDay(for: p.today),
        alternativeName: "At \(rateText(finances.alternative))"
      ).id("\(months)-\(owner ?? -1)")
      Text(
        base.sentence(
          at: months, when: "In \(plural(finances.years, "year"))",
          who: p.isSolo || owner == 0
            ? "you add" : owner == nil ? "together you add" : "\(person(owner!)) adds")
      ).font(.title3.weight(.medium)).fixedSize(horizontal: false, vertical: true)
      hint(
        "Deposits go in at the start of each month until the age you chose. A return of \(rateText(finances.rate)) means exactly that after a full year. Leaves out withdrawals and taxes."
      )
      if base.overflow != nil || other.overflow != nil {
        Text("These amounts are too large to show. Lower the return or the number of years.")
          .foregroundStyle(Color.coral)
      }
      if (base.balances + other.balances).contains(where: { $0 < 0 }) {
        Text("The one-time cost is more than you’ll have by then.").foregroundStyle(Color.coral)
      }
    }.folio()
  }

  private var retirementDeposits: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("Monthly deposits").font(.editorial(21)).accessibilityAddTraits(.isHeader)
      ForEach(selectedPeople) { m in
        let b = profile(m.id)
        let known = finances.accounts.filter { $0.owner == m.id && $0.kind.invested }
          .reduce(0) { $0 + finances.contributions(to: $1, p).regular(in: 1) }
        if !p.isSolo {
          Divider()
          Text(m.name).font(.headline)
        }
        WealthPair {
          Input("Age now", age(m.id, \.age), 0, 0...110)
          Input("Stop saving at", age(m.id, \.stop), 0, 0...110)
        }
        WealthPair {
          Input("Into investments each month ($)", b.monthly, 2, 0...9_999_999)
          Input("Raise it each year (%)", b.raise, 2, -10000...1000)
        }
        if known > 0 {
          hint(
            b.wrappedValue.monthly > known
              ? "\(known.wholeUSD) of this already goes into accounts on your Savings page. It counts once."
              : "The forecast uses the \(known.wholeUSD) a month going into accounts on your Savings page."
          )
        }
      }
    }.folio()
  }

  private var retirementAssumptions: some View {
    let arrives = cal.date(byAdding: .year, value: finances.eventYear, to: p.today) ?? p.today
    return VStack(alignment: .leading, spacing: 14) {
      Text("Assumptions").font(.editorial(21)).accessibilityAddTraits(.isHeader)
      WealthPair {
        Input("Yearly return (%)", $finances.rate, 2, -2000...2000)
        Input("Compare with (%)", $finances.alternative, 2, -2000...2000)
      }
      WealthPair {
        Input("Inflation (%)", $finances.inflation, 2, 0...2000)
        Input("Years ahead (1–60)", $finances.years, 0, 1...60)
      }
      Divider()
      Text("One-time money").font(.headline)
      WealthPair {
        Input("Cost ($)", $finances.cost)
        Input("Windfall ($)", $finances.windfall)
      }
      Input("Years from now", $finances.eventYear, 0, 1...60)
      hint(
        finances.eventYear > finances.years
          ? "This is after the last year shown."
          : "Counted in \(arrives.formatted(.dateTime.month(.wide).year())), after \(plural(finances.eventYear, "full year"))."
            + (p.isSolo ? "" : " Split equally between everyone."))
    }.folio()
  }

  @ViewBuilder private var retirementTable: some View {
    let main = finances.projection(p, owner: owner)
    let alt = finances.projection(p, owner: owner, rate: finances.alternative)
    let last = main[finances.years]
    let home = main.contains { $0.equity != 0 }
    VStack(alignment: .leading, spacing: 14) {
      Text("Year by year").font(.editorial(21)).accessibilityAddTraits(.isHeader)
      if home {
        line(
          "With your home in \(String(p.year + last.id))", (last.portfolio + last.equity).wholeUSD,
          true)
        hint("Adds the equity in your current home. Leaves out cash, vehicles and debts.")
      }
      AnnualTable(
        headings: ["Year", "Investments", "At \(rateText(finances.alternative))"]
          + (home ? ["Home equity", "With home"] : ["In today’s dollars"]),
        rows: main.map { pt in
          [String(p.year + pt.id), pt.portfolio.wholeUSD, alt[pt.id].portfolio.wholeUSD]
            + (home
              ? [pt.equity.wholeUSD, (pt.portfolio + pt.equity).wholeUSD] : [pt.real.wholeUSD])
        })
    }.folio()
  }
}
