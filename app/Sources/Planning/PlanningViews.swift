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
  // Shows "Not set" when there's no answer yet, and lets someone take theirs back.
  private var blank = false
  private var clear: (() -> Void)?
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
  init(
    _ title: String, optional: Binding<Int?>, _ places: Int = 2,
    _ range: ClosedRange<Int> = 0...999_999_999
  ) {
    self.init(
      title,
      Binding(get: { optional.wrappedValue ?? 0 }, set: { optional.wrappedValue = $0 }),
      places, range)
    blank = optional.wrappedValue == nil
    clear = { optional.wrappedValue = nil }
  }
  var body: some View {
    HStack {
      if !title.isEmpty {
        // Take a second line rather than cut the words in a tight card.
        Text(title).fixedSize(horizontal: false, vertical: true)
        Spacer(minLength: 6)
      }
      VStack(alignment: .trailing, spacing: 4) {
        TextField(
          title,
          text: Binding(
            get: { draft ?? (blank ? "" : decimalText(n, places)) },
            set: { s in
              if let clear, s.trimmingCharacters(in: .whitespaces).isEmpty {
                clear()
                draft = ""
                rejected = false
                return
              }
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
            }), selection: $selection, prompt: clear == nil ? nil : Text("Not set")
        ).focused($focused).multilineTextAlignment(.trailing).monospacedDigit()
          .textFieldStyle(.paper)
          // Mac reads the prompt, which goes away once there's a number.
          .accessibilityLabel(title)
          #if os(iOS)
            .keyboardType(
              range.lowerBound < 0
                ? .numbersAndPunctuation : (places == 0 ? .numberPad : .decimalPad)
            )
            // On Mac, this would keep Return from reaching Save.
            .onSubmit { draft = nil }
          #endif
          // "Not set" needs more room than a short number.
          .frame(
            width: places == 0 && range.upperBound < 10000
              ? (clear == nil ? 74 : 92) : (places > 2 ? 145 : 120))
          .onChange(of: focused) { _, v in
            if v && !blank {
              let text = decimalText(n, places)
              selection = TextSelection(range: text.startIndex..<text.endIndex)
            } else {
              draft = nil
              selection = nil
              rejected = false
            }
          }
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
    ButtonRow(exists ? .edges : .trailing) {
      if exists {
        // iPad shows the question and explanation only when both are asked for.
        Button(role: .destructive) { confirm = true } label: { Text("\(action)…").tappable() }
          .confirmationDialog(question, isPresented: $confirm, titleVisibility: .visible) {
            Button(action, role: .destructive) {
              remove()
              dismiss()
            }
          } message: {
            Text(explanation)
          }
          // In a stack, Save and Cancel come before it.
          .layoutPriority(-1)
      }
      Button { dismiss() } label: { Text("Cancel").tappable() }.keyboardShortcut(.cancelAction)
      Button("Save") {
        save()
        dismiss()
      }.buttonStyle(.primary).keyboardShortcut(.defaultAction).disabled(!valid)
    }
  }
}

struct DebtEditor: View {
  @Binding var f: Finances
  @Binding var notice: String
  let plan: Plan
  @State private var d: Debt
  private let opened: Debt

  init(f: Binding<Finances>, notice: Binding<String>, plan: Plan, d: Debt) {
    _f = f
    _notice = notice
    self.plan = plan
    _d = State(initialValue: d)
    opened = d
  }

  private var people: [Member] { plan.members }
  private var fromBank: Bool { d.card == nil && plan.feed.supplies(d) }
  // Leaving a card out only makes sense when someone added it here.
  private var added: Bool {
    !f.modelCards && d.card.map { f.carriedCards?.contains($0) == true } == true
  }

  private func save() { f.save(d, opened: opened) }

  var body: some View {
    let exists = d.card == nil && f.debts.contains { $0.id == d.id }
    let footer = EditFooter(
      exists: exists || added,
      valid: !d.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      remove: {
        if let card = d.card {
          f.carriedCards?.remove(card)
          notice = "\(d.name) left out."
        } else {
          f.debts.removeAll { $0.id == d.id }
        }
      },
      save: save, action: added ? "Leave out" : "Delete",
      question: added ? "Leave out \(d.name)?" : "Delete \(d.name)?",
      explanation: added
        ? "Do this when you pay it in full each month. It still counts toward net worth."
        : "This removes \(d.amount.usd) from what you owe here. Your real loan doesn’t change.")
    WealthSheet(title: d.card != nil ? d.name : (exists ? "Edit debt" : "Add debt"), footer: footer)
    {
      if d.card != nil {
        Text("Activity shows \(d.amount.usd) posted. Enter your APR and monthly payment.")
      } else {
        if !exists {
          Text(
            "Use a loan or a separate revolving account. Activity and the mortgage already count toward net worth."
          )
          .foregroundStyle(Color.subtle)
        }
        TextField("Account name", text: $d.name).accessibilityLabel("Account name")
        if people.count > 1 {
          LabeledContent("Owner") {
            NamePicker(
              "Owner", selection: $d.owner, shows: people.first { $0.id == d.owner }?.name ?? ""
            ) {
              ForEach(people) { Text($0.name).tag($0.id) }
            }.labelsHidden()
          }
        }
        if fromBank {
          LabeledContent("You owe", value: d.amount.usd).monospacedDigit().font(.headline)
          if let note = bankNote(d, plan.feed, from: plan.feed.origin(of: d.bankAccount)) {
            small(note)
          }
          Button("Stop updating from the bank") { d.stopBankUpdates() }.buttonStyle(.quiet)
        } else {
          Input("Outstanding ($)", $d.amount)
          if let note = bankNote(d, plan.feed) { small(note) }
        }
      }
      Input("Interest rate, APR (%)", optional: $d.rate, 2, 0...10000)
      if d.rate == nil { small("It’s on your statement. Banks don’t send it.") }
      LoanPayment(debt: $d, bills: d.card == nil ? plan.loanBills : [])
      Input("Extra each month ($)", $d.extra)
      if !fromBank { Input("Credit limit ($) · optional", $d.limit) }
      // An empty form isn't a debt that's paid off.
      if exists || d.card != nil || d.amount != 0 {
        Divider()
        DebtOutlook(debt: d)
      }
      if fromBank && exists && f.home.loan.amount == 0 {
        Button("This is my home’s mortgage") {
          save()
          f.makeHomeLoan(d.id)
          notice = "Moved to Mortgage."
          dismiss()
        }.buttonStyle(.quiet)
      }
    }
  }

  private func small(_ text: String) -> some View {
    Text(text).font(.callout).foregroundStyle(Color.subtle)
      .fixedSize(horizontal: false, vertical: true)
  }

  @Environment(\.dismiss) private var dismiss
}

// A bill that pays the loan keeps the payment right by itself.
struct LoanPayment: View {
  @Binding var debt: Debt
  let bills: [CashSchedule]

  var body: some View {
    let bill = bills.first { $0.id == debt.bill }
    if !bills.isEmpty {
      LabeledContent("Paid by") {
        NamePicker(
          "Paid by", selection: Binding(get: { bill?.id }, set: choose),
          shows: bill?.rule.name ?? "An amount I enter"
        ) {
          Text("An amount I enter").tag(nil as UUID?)
          ForEach(bills) {
            Text("\($0.rule.name) · \((-$0.rule.monthlyAmount).usd)").tag(Optional($0.id))
          }
        }.labelsHidden()
      }
    }
    if bill != nil {
      LabeledContent("Monthly payment", value: debt.payment.usd).monospacedDigit()
    } else {
      Input("Monthly payment ($)", optional: $debt.payment.zeroIsUnset)
    }
  }

  private func choose(_ id: UUID?) {
    var next = debt
    next.bill = id
    if let bill = bills.first(where: { $0.id == id }) { next.payment = -bill.rule.monthlyAmount }
    debt = next
  }
}

extension Binding where Value == Int {
  // For amounts where zero only means nobody has entered one.
  var zeroIsUnset: Binding<Int?> {
    Binding<Int?>(
      get: { wrappedValue == 0 ? nil : wrappedValue }, set: { wrappedValue = $0 ?? 0 })
  }
}

// When a debt will be gone, or the one thing needed to work that out.
struct DebtOutlook: View {
  let debt: Debt
  var body: some View {
    switch debt.outlook {
    case .paidOff:
      Label("Paid off", systemImage: "checkmark.circle.fill").font(.headline)
        .foregroundStyle(Color.inkAccent)
    case .needsRate:
      ask(
        debt.payment + debt.extra == 0
          ? "Add the interest rate and monthly payment to see when this is paid off."
          : "Add the interest rate to see when this is paid off.")
    case .needsPayment: ask("Add the monthly payment to see when this is paid off.")
    case .never:
      Text("Increase the payment to clear this balance within 100 years.").foregroundStyle(
        Color.coral)
    case .done(let months, let interest):
      VStack(alignment: .leading, spacing: 6) {
        Text("Paid off in \(plural(months, "month")) · \(interest.usd) interest").font(.headline)
        if debt.extra > 0, let base = debt.payoff(debt.payment) {
          Text(
            "Extra payments save \(plural(base.months - months, "month")) and \((base.interest - interest).usd) in interest."
          )
          .foregroundStyle(Color.inkAccent)
        }
      }.fixedSize(horizontal: false, vertical: true)
    }
  }
  private func ask(_ text: String) -> some View {
    Text(text).foregroundStyle(Color.subtle).fixedSize(horizontal: false, vertical: true)
  }
}

extension Workspace {
  var statement: Statement { finances.summary(p, owner: owner) }
  var selectedPeople: [Member] { p.members.filter { owner == nil || $0.id == owner } }
  func person(_ id: Int) -> String { p.members.first { $0.id == id }?.name ?? "Member" }

  // A picker with one person in it is only noise.
  // Without a title it is only the picker, for pages whose name already says it.
  func scope(_ title: String? = nil) -> some View {
    // Very large text puts the name on a line of its own, where it fits.
    let large = type.isAccessibilitySize
    let line = large ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
    return line {
      if let title {
        Text(title).font(compact ? .headline : .editorial(21)).accessibilityAddTraits(.isHeader)
      }
      if !large { Spacer() }
      if !p.isSolo {
        NamePicker("View", selection: $owner, shows: owner.map(person) ?? "Everyone") {
          Text("Everyone").tag(nil as Int?)
          ForEach(p.members) { Text($0.name).tag(Optional($0.id)) }
        }
        #if os(macOS)
          .labelsHidden()
        #endif
        .frame(maxWidth: large ? nil : compact ? 155 : 220, alignment: .trailing)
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
    let shown = Set(debts.compactMap(\.card))
    let others = mine ? p.cards.filter { !shown.contains($0) } : []
    let paid = others.filter { p.posted($0) > 0 }
    // Activity counts purchases that aren't final. Say how much, so both totals add up.
    let held = others.reduce(0) { $0 + p.pending($1) }
    let carried = shown.reduce(0) { $0 + p.pending($1) }
    bankOffers(.debts)
    if debts.isEmpty {
      if !p.isSolo { scope().part(.first) }
      PuffinEmptyState(
        title: "No debts to pay off",
        message:
          "Add a loan or card balance to see when it will be paid off and what a little extra each month saves."
      ) {
        Button("Add debt") { newDebt() }.buttonStyle(.primary)
      }.part(.first)
      if !paid.isEmpty { paidCards(paid, held: held).folio().part(.rest) }
    } else {
      debtPlan(debts, cards: mine ? s.cards : 0, paid: paid, held: held, carried: carried)
    }
    let hidden = finances.hiddenLoans(p.feed)
    if !hidden.isEmpty {
      hiddenRows(hidden).part(.rest)
    }
    related([.mortgage, .worth])
  }

  private func newDebt() {
    edit = .loan(
      Debt(name: "", owner: owner ?? 0, amount: 0, apr: 0, payment: 0, rateUnknown: true))
  }

  // Cards planned to be paid in full aren't a debt to work off. One that carries a balance is.
  private func paidCards(_ cards: [Card], held: Int) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      hint(
        "Cards you pay in full aren’t included. You have \(plural(cards.count, "card")) with \(cards.reduce(0) { $0 + p.posted($1) }.usd)"
          + (held == 0 ? "." : ", \(held > 0 ? "plus" : "less") \(abs(held).usd) that isn’t final yet.")
      )
      Menu {
        ForEach(cards) { card in
          Button("\(p.cardName(card)) · \(p.posted(card).usd)") {
            edit = .loan(finances.cardDebt(card, p))
          }
        }
        if cards.count > 1 {
          Divider()
          Button("All of them") {
            change("Card balances included.") { finances.modelCards = true }
          }
        }
      } label: {
        Text("Include a card balance").tappable().multilineTextAlignment(.leading)
      }
      // On one line, very large text would push the page past both edges of a phone.
      .fixedSize(horizontal: !type.isAccessibilitySize, vertical: true).closeTargetGap()
    }.frame(maxWidth: .infinity, alignment: .leading)
  }

  @ViewBuilder private func debtPlan(_ debts: [Debt], cards: Int, paid: [Card], held: Int, carried: Int)
    -> some View
  {
    let results = debts.map { debt -> (months: Int, interest: Int)? in
      switch debt.outlook {
      case .paidOff: (0, 0)
      case .done(let months, let interest): (months, interest)
      default: nil
      }
    }
    let valid = results.allSatisfy { $0 != nil }
    let open = debts.filter { [.needsRate, .needsPayment].contains($0.outlook) }.count
    let term = results.compactMap { $0?.months }.max() ?? 0
    let total = debts.reduce(0) { $0 + $1.amount }
    PageColumns {
      VStack(alignment: .leading, spacing: 16) {
        scope("Payoff plan")
        Divider()
        ChartStack {
          WealthMetrics(
            (total.usd, "You owe", "Without the mortgage"),
            (
              valid ? plural(term, "month") : open > 0 ? "—" : "Not yet", "Paid off in",
              valid
                ? "Paying all of them at once"
                : open > 0
                  ? "\(plural(open, "debt")) \(open == 1 ? "needs" : "need") details below"
                  : "Raise a payment below"
            ),
            (
              valid ? results.reduce(0) { $0 + ($1?.interest ?? 0) }.usd : "—", "Interest",
              valid ? "With extra payments" : "Once every debt is complete"
            ))
        } chart: {
          if valid && term > 0 {
            let schedules = debts.map { $0.schedule($0.payment + $0.extra) }
            let balances = (0..<term).map { i in
              schedules.reduce(0) { $0 + ($1.indices.contains(i) ? $1[i].left : 0) }
            }
            Text("What’s left to pay").font(.headline)
            WealthChart(values: [total] + balances, monthly: true)
          }
        }
        if finances.modelCards && (cards > 0 || debts.contains { $0.card != nil }) {
          Toggle("Include card balances (\(cards.usd))", isOn: $finances.modelCards)
            .toggleStyle(.row)
        } else if !paid.isEmpty {
          paidCards(paid, held: held)
        }
        if carried > 0 {
          hint("Card balances here leave out \(carried.usd) in purchases that aren’t final yet.")
        }
        hint(
          "Assumes the rate stays the same and you borrow nothing new."
            + (p.isDemo ? " Sample cards start at 0% and $200 a month." : "")
            + " This doesn’t change your Ledger.")
      }.folio()
    } side: {
      heading("Loans and cards", "Add debt") { newDebt() }
      // One debt gets the whole width, not half of an empty row.
      let columns = twoColumns && debts.count > 1
      LazyVGrid(columns: columns ? panels : [GridItem(.flexible())], spacing: 18) {
        ForEach(debts) { d in debtPanel(d, narrow: columns) }
      }
    }
  }

  var panels: [GridItem] {
    Array(
      repeating: GridItem(.flexible(), spacing: 18, alignment: .topLeading),
      count: twoColumns ? 2 : 1)
  }

  private func debtPanel(_ d: Debt, narrow: Bool) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        VStack(alignment: .leading, spacing: 3) {
          Text(d.name).font(.headline)
          hint(
            (p.isSolo ? "" : "\(person(d.owner)) · ")
              + (d.rate.map { "\(rateText($0)) APR" } ?? "Rate not set"))
          if let note = bankNote(d, p.feed, from: p.feed.origin(of: d.bankAccount)) { hint(note) }
        }
        Spacer()
        Text(d.amount.usd).font(.headline).monospacedDigit()
        Button { edit = .loan(d) } label: { Text("Edit").tappable() }
          .accessibilityLabel("Edit \(d.name)")
      }
      if d.limit > 0 {
        WealthTrack(part: d.amount, total: d.limit, color: d.amount > d.limit ? .coral : .inkAccent)
        hint(
          "\(decimalText(Int((Double(d.amount) * 10000 / Double(d.limit)).rounded())))% of \(d.limit.usd) credit used"
        )
      }
      Divider()
      if d.amount > 0 {
        line(
          "Monthly payment",
          (d.payment == 0 ? "Not set" : d.payment.usd)
            + (d.extra > 0 ? " + \(d.extra.usd) extra" : ""))
        if let bill = p.loanBills.first(where: { $0.id == d.bill }) {
          hint("Paid by \(bill.rule.name).")
        }
      }
      DebtOutlook(debt: d)
      // Payments by term need a rate too.
      if d.rate != nil && d.amount > 0 {
        Divider()
        Text("Monthly payments by term").font(.subheadline.weight(.semibold))
        monthlyOptions([12, 24, 36, 48], narrow: narrow) { d.payment(for: $0) }
      }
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
    let moving = s.moving(afterCards: finances.holdCards)
    let basic = safety.runway(benefits: false)
    let full = safety.runway(benefits: true)
    let bills = finances.essentials(p)
    let monthly = bills.reduce(0) { $0 + $1.cents }
    wealthColumns {
      if safety.bills == 0 {
        if !p.isSolo { scope() }
        PuffinEmptyState(
          fills: twoColumns, title: "How long would your savings last?",
          message: "Enter what you have to pay each month. You’ll see how many months "
            + (safety.cash > 0 ? "\(safety.cash.usd) would cover" : "you could cover")
            + " without income."
        ) {
          if owner ?? 0 == 0 && monthly > 0 {
            Button {
              useBills(monthly)
            } label: {
              ShortName("Use my bills · \(monthly.wholeUSD)")
            }.buttonStyle(.primary)
          }
        }
      } else {
        VStack(alignment: .leading, spacing: 16) {
          scope("If income stops")
          Divider()
          WealthMetrics(
            (
              safety.cash.usd, "Cash you could use",
              finances.holdCards ? "After card balances" : "Before card balances"
            ),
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
          if moving != 0 { line(Statement.movingTitle(moving), moving.usd) }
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
          Text("Monthly cash without income").font(.editorial(21)).accessibilityAddTraits(.isHeader)
          monthlyOptions([3, 6, 9, 12]) { max(0, safety.cash) / $0 }
        }.folio()
      }
    } aside: {
      VStack(alignment: .leading, spacing: 14) {
        Text("What you’d have to pay").font(.editorial(21)).accessibilityAddTraits(.isHeader)
        hint("Rent or mortgage, food, utilities, insurance and loan payments.")
        ForEach(selectedPeople) { m in
          let b = profile(m.id)
          Divider()
          if !p.isSolo { Text(m.name).font(.headline).accessibilityAddTraits(.isHeader) }
          Input("Monthly essentials ($)", b.bills)
          if m.id == 0 && monthly > 0 {
            if b.wrappedValue.bills != monthly && safety.bills > 0 {
              Button {
                useBills(monthly)
              } label: {
                ShortName("Use my bills · \(monthly.wholeUSD)")
              }.buttonStyle(.quiet)
            }
            mortgageChoice
            billList(bills)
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

  private func useBills(_ cents: Int) {
    change("Essentials filled in from your recurring bills.") {
      profile(0).wrappedValue.bills = cents
    }
  }

  // The mortgage isn't counted while one of the bills could already be it.
  @ViewBuilder private var mortgageChoice: some View {
    let payment = finances.monthlyPayment(.home)
    if case .unsure(let bills) = finances.mortgageBill(p), payment > 0,
      finances.home.loan.amount > 0
    {
      hint(
        "Your mortgage, \(payment.usd) a month, isn’t counted yet. One of your bills may already pay it."
      )
      Menu("Choose the bill") {
        ForEach(bills) { bill in
          Button("\(bill.rule.name) · \((-bill.rule.monthlyAmount).usd)") {
            change("\(bill.rule.name) pays your mortgage.") { finances.home.loan.bill = bill.id }
          }
        }
        Divider()
        Button("None of these. Count it too") {
          change("Your mortgage counts too.") {
            finances.home.loan.otherBills = (finances.home.loan.otherBills ?? []).union(
              bills.map(\.id))
          }
        }
      }.fixedSize()
    }
  }

  // Exactly what the recurring bills figure counts, so a missing one is easy to spot.
  private func billList(_ bills: [Essential]) -> some View {
    let missing = finances.loansWithoutPayment
    let home = missing.contains("your mortgage")
    let place = !home ? "Debt payoff" : missing.count == 1 ? "Mortgage" : "Mortgage or Debt payoff"
    return DisclosureGroup {
      VStack(alignment: .leading, spacing: 8) {
        ForEach(bills.indices, id: \.self) { i in
          line(bills[i].name, bills[i].cents.usd)
          if let note = bills[i].note { hint(note) }
        }
        if !missing.isEmpty {
          hint(
            "The payment on \(ListFormatter.localizedString(byJoining: missing)) isn’t known yet. If it isn’t listed, add it on \(place)."
          )
        }
        hint("Leaves out food and anything you pay by card. Add those yourself.")
      }.padding(.top, 8)
    } label: {
      Text("What recurring bills include").font(.callout).foregroundStyle(Color.subtle)
        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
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
    if !secondHome { bankOffers(.mortgage) }
    wealthColumns {
      if !empty && !h.ready {
        unfinishedHome(h)
      } else if empty {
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
            Text("Property equity").font(.editorial(21)).accessibilityAddTraits(.isHeader)
              .frame(maxWidth: .infinity, alignment: .leading)
            homePicker
          }
          Divider()
          ChartStack {
            WealthMetrics(
              (
                h.value > 0 ? h.equity.usd : "—", "Equity today",
                h.value > 0
                  ? "\(String(format:"%.1f",100 * Double(h.equity) / Double(h.value)))% owned"
                  : "Add the property value"
              ),
              (
                (h.payment + (h.loan.amount > 0 ? h.loan.extra : 0)).usd, "Principal and interest",
                "Each month"
              ),
              (total.usd, "Total interest", "\(rows.count) payments left"),
              warning: h.value > 0 && h.equity < 0)
          } chart: {
            // Without a value, the loan is all there is to draw.
            Text(h.value > 0 ? "Projected equity" : "What’s left to pay").font(.headline)
            WealthChart(
              values: h.value > 0
                ? equity
                : [h.loan.amount]
                  + (1...term).map { rows.isEmpty ? 0 : rows[min($0 * 12, rows.count) - 1].left },
              year: p.year)
          }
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
        Text("Loan terms").font(.editorial(21)).accessibilityAddTraits(.isHeader)
        WealthPair {
          Input("Property value ($)", optional: binding.value.zeroIsUnset)
          if !secondHome && p.feed.supplies(h.loan) {
            LabeledContent("Loan remaining", value: h.loan.amount.usd).monospacedDigit()
          } else {
            Input("Loan remaining ($)", binding.loan.amount)
          }
        }
        if !secondHome { homeBank(h) }
        WealthPair {
          Input("Annual rate (%)", optional: binding.loan.rate, 2, 0...5000)
          Input("Months left (1–600)", optional: binding.term, 0, 1...600)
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
              NamePicker(
                "Co-owner", selection: Binding(get: { partner }, set: { finances.coOwner = $0 }),
                shows: person(partner)
              ) {
                ForEach(p.members.filter { $0.id != 0 }) { Text($0.name).tag($0.id) }
              }.labelsHidden()
            }
          }
        }
      }.id(secondHome).folio()
    }
    if !empty && h.ready {
      VStack(alignment: .leading, spacing: 14) {
        Text(h.value > 0 ? "Annual payments and equity" : "Annual payments").font(.editorial(21))
          .accessibilityAddTraits(.isHeader)
        hint(
          (h.value > 0 ? "Equity at each anniversary. " : "")
            + "Payment totals use the actual months left, including a short final year."
        )
        AnnualTable(
          headings: ["Year", "Months", "Principal", "Interest", "Loan left"]
            + (h.value > 0 ? ["Equity"] : []),
          rows: (1...term).map { y in
            let slice = rows.dropFirst((y - 1) * 12).prefix(12)
            let principal = slice.reduce(0) { $0 + $1.principal }
            let interest = slice.reduce(0) { $0 + $1.interest }
            return [
              String(p.year + y), String(slice.count), principal.usd, interest.usd,
              (slice.last?.left ?? 0).usd,
            ] + (h.value > 0 ? [equity[y].wholeUSD] : [])
          })
      }.folio().part(.rest)
    }
    related([.debt, .worth])
  }

  // What's known about a home whose loan terms nobody has entered yet.
  private func unfinishedHome(_ h: Home) -> some View {
    VStack(alignment: .leading, spacing: 16) {
      WealthPair {
        Text("Property equity").font(.editorial(21)).accessibilityAddTraits(.isHeader)
          .frame(maxWidth: .infinity, alignment: .leading)
        homePicker
      }
      Divider()
      WealthMetrics(
        (h.loan.amount.usd, "You owe", "On this home"),
        (
          h.loan.payment > 0 ? h.loan.payment.usd : "—", "Paid each month",
          h.loan.payment > 0 ? "May include taxes and insurance" : "Not known yet"
        ),
        (
          h.value > 0 ? h.equity.usd : "—", "Equity today",
          h.value > 0 ? "Value minus the loan" : "Add the property value"
        ))
      Text(
        "Add the \([h.loan.rate == nil ? "interest rate" : nil, h.term == nil ? "months left" : nil].compactMap { $0 }.joined(separator: " and ")) to see your payments, interest and equity in the years ahead. Your loan statement has both."
      ).fixedSize(horizontal: false, vertical: true)
      hint(
        secondHome
          ? "Only a comparison. This home stays out of your net worth."
          : "This home counts toward your net worth.")
    }
    // As tall as the loan terms beside it.
    .frame(maxHeight: twoColumns ? .infinity : nil, alignment: .top).folio()
  }

  // Where the balance comes from, what pays it, and a way out if the bank's loan isn't for
  // this home.
  @ViewBuilder private func homeBank(_ h: Home) -> some View {
    if let note = bankNote(h.loan, p.feed, from: p.feed.origin(of: h.loan.bankAccount)) {
      hint(note)
    }
    if h.loan.amount > 0 {
      LoanPayment(debt: $finances.home.loan, bills: p.loanBills)
      hint(paymentNote(h))
    }
    if p.feed.supplies(h.loan) {
      Menu {
        Button("Stop updating from the bank") {
          change("Your mortgage stops updating from the bank.") {
            finances.home.loan.stopBankUpdates()
          }
        }
        Button("Not for this home. Move it to Debt payoff") {
          let bank = p.feed.accounts.first { $0.id == h.loan.bankAccount }
          change("Moved to Debt payoff.") {
            finances.moveHomeLoan(named: bank?.title ?? "Loan")
          }
        }
      } label: {
        Text("Change this loan").tappable()
      }.fixedSize().closeTargetGap()
    }
  }

  // How Emergency fund counts the payment.
  private func paymentNote(_ h: Home) -> String {
    switch finances.mortgageBill(p) {
    case .paid:
      "One of your bills pays this, so Emergency fund counts it once."
        + (h.ready && h.loan.payment > h.payment ? " It can include taxes and insurance." : "")
    case .unsure where h.loan.payment > 0 || h.ready:
      "One of your bills may already pay this. Choose it here or on Emergency fund."
    default:
      h.loan.payment > 0
        ? "Emergency fund uses this. It can include taxes and insurance."
        : h.ready
          ? "Until you add it, Emergency fund uses \(h.payment.usd), your principal and interest."
          : "Emergency fund uses this once you add it."
    }
  }

  // The age and stop age stay "Not set" until someone enters an age.
  private func age(_ id: Int, _ value: WritableKeyPath<Profile, Int>) -> Binding<Int?> {
    let b = profile(id)
    return Binding(
      get: { b.wrappedValue.hasAge ? b.wrappedValue[keyPath: value] : nil },
      set: {
        var next = b.wrappedValue
        next[keyPath: value] = $0 ?? Profile()[keyPath: value]
        next.ageConfirmed = $0 != nil || (value != \.age && next.hasAge)
        b.wrappedValue = next
      })
  }

  @ViewBuilder var retirementPage: some View {
    let months = finances.years * 12
    let scope = finances.retirementScope
    let base = finances.outlook(p, owner: owner, scope: scope, months: months)
    let other = finances.outlook(
      p, owner: owner, scope: scope, months: months, rate: finances.alternative)
    let yearly = finances.projection(from: base, owner: owner)
    let empty =
      base.start == 0 && base.added[12] == 0 && finances.windfall == 0
      && selectedPeople.allSatisfy { profile($0.id).wrappedValue.monthly == 0 }
    wealthColumns {
      if empty {
        if !p.isSolo { self.scope() }
        PuffinEmptyState(
          title: "What could retirement look like?",
          message:
            "Enter your age and what you put away each month below, or add a retirement account."
        ) {
          VStack(spacing: 10) {
            Button("Add retirement account") {
              edit = .account(Account(name: "", owner: owner ?? 0, kind: .retirement))
            }.buttonStyle(.primary)
            if scope == .retirement && otherInvestments > 0 {
              Button {
                change("Other investments included.") { finances.otherInvestments = true }
              } label: {
                ShortName("Use my investments · \(otherInvestments.wholeUSD)")
              }
            }
          }
        }
      } else {
        retirementOutlook(base, other, yearly[finances.years])
      }
      retirementDeposits
    } aside: {
      retirementAssumptions
    }
    if !empty { retirementTable(yearly, other).part(.rest) }
    related([.worth, .goals, .reserves])
  }

  // Investments that aren't retirement accounts, for whoever is shown.
  private var otherInvestments: Int {
    statement.accounts.filter { $0.kind == .market }.reduce(0) { $0 + $1.value }
  }

  @ViewBuilder private func retirementOutlook(
    _ base: SavingsOutlook, _ other: SavingsOutlook, _ last: FuturePoint
  ) -> some View {
    let months = finances.years * 12
    let own = finances.accounts.contains {
      finances.retirementScope.includes($0.kind) && $0.yearlyReturn != nil
        && (owner == nil || $0.owner == owner)
    }
    let ages = selectedPeople.map { profile($0.id).wrappedValue }
    VStack(alignment: .leading, spacing: 16) {
      scope("Retirement savings")
      Divider()
      ChartStack {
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
      } chart: {
        SavingsChart(
          past: finances.timeline(owner: owner, scope: finances.retirementScope, today: p.today),
          outlook: base, alternative: other, today: cal.startOfDay(for: p.today),
          alternativeName: "At \(rateText(finances.alternative))"
        ).id("\(months)-\(owner ?? -1)")
      }
      Text(
        base.sentence(
          at: months, when: "In \(plural(finances.years, "year"))",
          who: p.isSolo || owner == 0
            ? "you add" : owner == nil ? "together you add" : "\(person(owner!)) adds")
      ).font(.title3.weight(.medium)).fixedSize(horizontal: false, vertical: true)
      if statement.accounts.contains(where: { $0.kind == .market }) {
        Toggle(
          "Include other investments (\(otherInvestments.wholeUSD))",
          isOn: Binding(
            get: { finances.otherInvestments != false }, set: { finances.otherInvestments = $0 })
        ).toggleStyle(.row)
      }
      hint(
        (ages.allSatisfy(\.hasAge)
          ? "Deposits go in at the start of each month until the age you chose."
          : "Deposits go in at the start of each month for the whole time. Add an age below so they stop when you do.")
          + " A return of \(rateText(finances.rate)) means exactly that after a full year. Leaves out withdrawals and taxes."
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
        let known = finances.accounts.filter {
          $0.owner == m.id && finances.retirementScope.includes($0.kind)
        }.reduce(0) { $0 + finances.contributions(to: $1, p).regular(in: 1) }
        if !p.isSolo {
          Divider()
          Text(m.name).font(.headline).accessibilityAddTraits(.isHeader)
        }
        WealthPair {
          Input("Age now", optional: age(m.id, \.age), 0, 0...110)
          Input("Stop saving at", optional: age(m.id, \.stop), 0, 0...110)
            .disabled(!b.wrappedValue.hasAge)
        }
        WealthPair {
          Input(
            finances.retirementScope == .retirement
              ? "Into retirement each month ($)" : "Into investments each month ($)", b.monthly, 2,
            0...9_999_999)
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

  @ViewBuilder private func retirementTable(_ main: [FuturePoint], _ other: SavingsOutlook)
    -> some View
  {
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
        headings: [
          "Year", finances.retirementScope == .retirement ? "Retirement" : "Investments",
          "At \(rateText(finances.alternative))",
        ]
          + (home ? ["Home equity", "With home"] : ["In today’s dollars"]),
        rows: main.map { pt in
          [String(p.year + pt.id), pt.portfolio.wholeUSD, other.balances[pt.id * 12].wholeUSD]
            + (home
              ? [pt.equity.wholeUSD, (pt.portfolio + pt.equity).wholeUSD] : [pt.real.wholeUSD])
        })
    }.folio()
  }
}
