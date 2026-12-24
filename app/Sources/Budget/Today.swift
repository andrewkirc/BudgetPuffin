// SPDX-License-Identifier: MPL-2.0
import SwiftUI

extension Workspace {
  var twoColumns: Bool { width >= 874 && !compact }
  var sideWidth: CGFloat { min(440, max(300, width * 0.333)) }

  @ViewBuilder var today: some View {
    let estimate = register.budget
    if !p.isDemo {
      if p.end < p.today {
        SideAction {
          Text("This budget ended on \(p.end.brief).").font(.headline)
        } action: {
          Button("Set a new period") { edit = .budget }.buttonStyle(.primary)
        }.part(.first)
      } else if session.justSetUp && !p.isBlank && p.feed.issue == nil {
        // Right after setup this takes the place of the reminder below.
        SetupSummary(
          p: p, nothingToSpend: estimate?.available == 0,
          matchAccounts: !finances.bankOffers(p.feed).isEmpty
            || !finances.loanOffers(p.feed).isEmpty,
          go: { page = $0 }, dismiss: { session.justSetUp = false }
        ).part(.first)
      } else if p.feed.reviewCount > 0 || p.feed.issue != nil {
        Button {
          page = .bank
        } label: {
          HStack(spacing: 10) {
            Image(systemName: "exclamationmark.circle").accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
              if p.feed.reviewCount > 0 {
                Text("Review \(plural(p.feed.reviewCount, "bank entry", "bank entries"))")
                  .fontWeight(.semibold)
                Text("Do this before relying on this budget.").font(.callout)
              } else {
                Text("Check your bank connection").fontWeight(.semibold)
                Text("Open Activity to fix it.").font(.callout)
              }
            }.multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption.bold()).accessibilityHidden(true)
          }.foregroundStyle(Color.coral).tappable()
        }.buttonStyle(.plain).part(.first)
      }
    }
    if p.isBlank {
      setupCard.frame(maxWidth: 560).part(.first)
      if !p.charges.isEmpty {
        activityPreview.frame(maxWidth: 560).part(.rest)
      }
    } else {
      if !p.isDemo && !(p.hasBalance && p.hasPay) { setupCard.part(.first) }
      estimateCards(estimate)
    }
  }

  private func estimateCards(_ estimate: AutomaticBudget?) -> some View {
    // Two columns, or two panes that meet at a fold.
    let pair = twoColumns || split != nil
    let single = compact && !pair
    return PageColumns(aside: twoColumns ? sideWidth : nil) {
      allowance(estimate)
      if single && !p.isDemo {
        nextBills
        planSummary(estimate)
      }
      forecast.whenStacked(false)
      if pair { activityPreview }
    } side: {
      // Below today's amount there's no room left for a chart. The other half shows it whole.
      forecast.whenStacked(true)
      if pair {
        nextBills
        planSummary(estimate)
        if !p.isSolo { sharedPreview }
      } else if single {
        activityPreview
        if p.isDemo {
          planSummary(estimate)
          nextBills
        }
        if !p.isSolo { sharedPreview }
      } else {
        HStack(alignment: .top, spacing: 20) {
          VStack(spacing: 20) {
            planSummary(estimate)
            if !p.isSolo { sharedPreview }
          }
          VStack(spacing: 20) {
            nextBills
            activityPreview
          }
        }
      }
    }
  }

  var setupCard: some View {
    SetupCard(
      p: p,
      saveBalance: { cents in
        change("Checking balance saved.") {
          var plan = p
          guard !plan.feed.checkingLinked else { return }
          plan.setChecking(cents, on: plan.today)
          plan.balanceEntered = true
          p = plan
        }
      },
      savePay: { pay, earlier in
        change("\(pay.rule.name) added.") { p.addSchedule(pay, countingEarlier: earlier) }
      },
      editPay: { edit = .schedule($0) }, addBill: { newSchedule() })
  }

  func open(_ link: EstimateLink) {
    switch link {
    case .schedules:
      cashMode = 1
      page = .cash
    case .forecast:
      cashMode = 0
      page = .cash
    case .plan: page = .plan
    case .activity: page = .bank
    case .budget: edit = .budget
    case .items(let part): edit = .period(part)
    }
  }

  func allowance(_ estimate: AutomaticBudget?, brief: Bool = false) -> some View {
    let short = register.short.flatMap { $0.date > p.end ? register.name($0.date) : nil }
    return Allowance(
      p: p, estimate: estimate, small: compact, brief: brief,
      later: short.map { "Checking runs short on \($0), after this period." },
      open: { edit = .budget }, go: open)
  }

  @ViewBuilder func planSummary(_ estimate: AutomaticBudget?) -> some View {
    if let estimate {
      VStack(alignment: .leading, spacing: 12) {
        heading("This period", "Adjust") { edit = .budget }
        Text("\(p.periodStart.brief) – \(p.end.brief)").font(.callout).foregroundStyle(Color.subtle)
        ForEach(estimate.parts, id: \.self) { part in
          Button { edit = .period(part) } label: {
            HStack(spacing: 8) {
              line(part.title, estimate.amount(part).usd, part == .income)
              Image(systemName: "chevron.right").font(.caption.bold())
                .foregroundStyle(Color.subtle).accessibilityHidden(true)
            }.tappable()
          }.buttonStyle(.plain).accessibilityHint("Shows the entries")
        }
        Divider()
        line("Income left", estimate.remaining.usd, true)
          .foregroundStyle(estimate.remaining < 0 ? Color.coral : Color.primary)
        line("Always keep in checking", p.minimumChecking.usd)
        HStack(alignment: .firstTextBaseline) {
          Text(estimate.available.usd).font(.editorial(32)).lineLimit(1).minimumScaleFactor(0.6)
            .foregroundStyle(Color.inkAccent)
          Text("to spend").foregroundStyle(Color.subtle)
        }.accessibilityElement(children: .combine)
        Group {
          if estimate.lowestBalance < p.minimumChecking {
            Text(
              "Checking could fall to \(estimate.lowestBalance.usd) even with no extra spending."
            )
            .foregroundStyle(Color.coral)
          } else if estimate.income == 0 {
            Text("No payday lands in this period yet. Check your pay dates in Ledger.")
          } else if estimate.remaining < 0 {
            Text("Your bills and spending are more than this period’s income.")
              .foregroundStyle(Color.coral)
          } else if let date = estimate.limitingDate {
            Text("Kept lower so checking doesn’t drop too far on \(date.brief).")
          } else {
            Text("The weekend amount covers Saturday and Sunday together.")
          }
        }.font(.callout).foregroundStyle(Color.subtle).fixedSize(horizontal: false, vertical: true)
        Divider()
        Group {
          Button {
            cashMode = 1
            page = .cash
          } label: {
            Label("Review income and bills", systemImage: "calendar").tappable()
          }
          if current != .plan {
            Button { page = .plan } label: {
              Label("Planned purchases", systemImage: "list.bullet").tappable()
            }
          }
          if p.feed.linked && !p.feed.needsToken {
            Button { edit = .bankSetup } label: {
              Label("Add another bank", systemImage: "building.columns").tappable()
            }.disabled(connection.busy)
          }
        }.closeTargetGap(6)
      }.buttonStyle(.quiet).folio()
    } else {
      sampleSummary
    }
  }

  private var sampleSummary: some View {
    let holds = p.periodCharges.filter(\.pending).reduce(0) { $0 + $1.mine }
    let spent = p.spent - holds
    let reserve = p.planned
    let available = p.cap - spent - holds - reserve
    let scale = CGFloat(max(1, max(0, spent) + holds + max(0, reserve) + max(0, available)))
    return VStack(alignment: .leading, spacing: twoColumns ? 10 : 13) {
      if current == .plan {
        Text("This period").font(.editorial(23)).accessibilityAddTraits(.isHeader)
      } else {
        jump("This period", .plan)
      }
      HStack(alignment: .firstTextBaseline) {
        Text(available.usd).font(.editorial(32)).lineLimit(1).minimumScaleFactor(0.6)
          .foregroundStyle(available < 0 ? Color.coral : Color.inkAccent)
        Text(available < 0 ? "over budget" : "left").foregroundStyle(Color.subtle)
      }.accessibilityElement(children: .combine)
      GeometryReader { proxy in
        HStack(spacing: 2) {
          Color.inkAccent.frame(width: max(0, proxy.size.width - 6) * CGFloat(max(0, available)) / scale)
          Color.amber.frame(width: max(0, proxy.size.width - 6) * CGFloat(max(0, reserve)) / scale)
          Color.sea.frame(width: max(0, proxy.size.width - 6) * CGFloat(max(0, holds)) / scale)
          Color.secondary.opacity(0.46)
        }.clipShape(Capsule())
      }.frame(height: 11).accessibilityHidden(true)
      summaryRow("Left", max(0, available), .inkAccent)
      summaryRow("Planned", reserve, .amber)
      summaryRow("Not final yet", holds, .sea)
      summaryRow("Spent", spent, .secondary.opacity(0.46))
      Divider()
      HStack {
        Button("Edit budget") { edit = .budget }.oneLine().buttonStyle(.plain).roomToTap()
          .foregroundStyle(Color.inkAccent)
        Spacer()
        Text(p.cap.usd).fontWeight(.semibold).monospacedDigit()
      }
    }.folio()
  }

  func jump(_ title: String, _ destination: Page) -> some View {
    Button {
      if destination == .cash { cashMode = 0 }
      page = destination
    } label: {
      HStack {
        Text(title).font(.editorial(23)).tracking(-0.45)
        Spacer()
        Image(systemName: "arrow.up.right").font(.body.weight(.medium)).foregroundStyle(
          Color.inkAccent)
      }.tappable()
    }.buttonStyle(.plain)
  }
  func summaryRow(_ label: String, _ amount: Int, _ color: Color) -> some View {
    HStack(spacing: 9) {
      Circle().fill(color).frame(width: 9, height: 9)
      line(label, amount.usd)
    }
  }
  var nextBills: some View {
    let flows = register.flows
    let rows = p.upcoming(compact ? 4 : 5, in: flows)
    let soon = p.billJustAfterPeriod(in: flows)
    return VStack(alignment: .leading, spacing: twoColumns ? 13 : 15) {
      jump("Up next", .cash)
      if let soon {
        Label(
          "\(soon.name) (\((-soon.amount).usd)) is due \(soon.date.brief), just after this period ends. It isn’t in this period’s bills.",
          systemImage: "calendar.badge.exclamationmark"
        ).font(.callout).foregroundStyle(Color.amber).fixedSize(horizontal: false, vertical: true)
      }
      ForEach(rows) { r in
        let layout =
          type.isAccessibilitySize
          ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
          : AnyLayout(HStackLayout(spacing: 12))
        Button {
          open(r)
        } label: {
          layout {
            VStack(spacing: 0) {
              Text(r.date.formatted(.dateTime.month(.abbreviated))).font(.caption)
              Text(r.date.formatted(.dateTime.day())).font(.headline)
            }.padding(.horizontal, 4).frame(minWidth: 38, minHeight: 42).background(
              Color.rail, in: RoundedRectangle(cornerRadius: 9))
            Text(upcomingName(r).tied).fontWeight(.medium)
              .fixedSize(horizontal: false, vertical: true)
            if !type.isAccessibilitySize { Spacer(minLength: 0) }
            Text(r.amount.signedUSD).fontWeight(.medium).monospacedDigit()
              .foregroundStyle(r.amount > 0 ? Color.inkAccent : Color.primary).fixedSize()
          }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }.buttonStyle(.plain).roomToTap().accessibilityElement(children: .combine)
      }
      if rows.isEmpty {
        Text("No bills or pay coming up.").foregroundStyle(Color.subtle)
        Button("Add a bill or income", systemImage: "plus") { newSchedule() }
          .buttonStyle(.secondary)
      }
    }.folio()
  }
  private func upcomingName(_ flow: Flow) -> String {
    if case .card(let card) = flow.origin { return p.shortCardName(card) + " payment" }
    return flow.name
  }

  // Open what a coming payment is made from.
  func open(_ flow: Flow) {
    switch flow.origin {
    case .schedule(let id, let date), .overdue(let id, let date): edit = .occurrence(id, date)
    case .purchase(let id): openCharge(id)
    case .share(let member): openPerson(member)
    case .payback(let id): openPayment(id)
    case .planned(let id, _):
      if let rule = p.rules.first(where: { $0.id == id }) { edit = .rule(rule) }
    case .card(let card), .paying(let card, nil): edit = p.isDemo ? .budget : .cardPayments(card)
    case .cards: edit = p.isDemo ? .budget : .cardPayments()
    case .paying(_, let id?): edit = .paying(id)
    case .bank(let id), .pending(let id): edit = .bankEntry(id)
    default:
      cashMode = 0
      page = .cash
    }
  }

  var sharedPreview: some View {
    VStack(alignment: .leading, spacing: 12) {
      jump("Tabs", .shared)
      let totals = tabBook.totals
      line("You’re owed", totals.owed.usd, true)
      line("You owe", totals.owing.usd, true)
      if let due = p.receivables.first {
        line("\(due.date.brief) · \(due.name)", due.amount.signedUSD)
      }
      Button(p.isSolo ? "Add someone" : "Split an expense") {
        if p.isSolo { edit = .person } else { splitExpense() }
      }.oneLine().roomToTap()
    }.folio()
  }

  var activityPreview: some View {
    VStack(alignment: .leading, spacing: 14) {
      jump("Activity", .bank)
      if let c = p.newestPurchase {
        Button {
          openCharge(c.id)
        } label: {
          VStack(alignment: .leading, spacing: 6) {
            line(c.name, c.amount.usd, true)
            Text(
              [
                c.purchaseDate.brief, p.shortCardName(c.card), c.pending ? "Not final yet" : nil,
                p.isSolo ? nil : "Your share \(c.mine.usd)",
              ].compactMap { $0 }.joined(separator: " · ").tied
            ).font(.callout).foregroundStyle(Color.subtle)
          }.contentShape(Rectangle())
        }.buttonStyle(.plain)
        Divider()
      }
      SideAction { updateHint } action: { runUpdate }
    }.folio()
  }
  @ViewBuilder var updateHint: some View {
    if !p.isDemo {
      Label(
        p.feed.lastSync.map { "Updated " + $0.formatted(.relative(presentation: .named)) }
          ?? (p.feed.linked ? "Review linked accounts" : "Manual entry · Bank optional".tied),
        systemImage: "creditcard"
      )
      .foregroundStyle(Color.subtle)
    } else {
      Label(
        [
          "$80 dinner, not final yet · split 50/50", "$96 dinner with tip", "$186.50 grocery match",
          "Check for duplicates",
        ][p.phase].tied, systemImage: "creditcard"
      )
      .foregroundStyle(Color.subtle)
    }
  }
  @ViewBuilder var runUpdate: some View {
    if !p.isDemo {
      if !p.feed.linked && !phone {
        Button("Add a purchase") { newPurchase() }.buttonStyle(.secondary)
      } else {
        Button(p.feed.reviewCount > 0 ? "Review entries" : updateTitle) {
          if p.feed.reviewCount > 0 { page = .bank } else { sync() }
        }.buttonStyle(.secondary).disabled(connection.busy)
      }
    } else {
      Button(bank.review == nil ? "Simulate update" : "Review match") {
        if bank.review != nil { page = .bank } else { sync() }
      }.buttonStyle(.secondary)
    }
  }

  var examples: some View {
    VStack(alignment: .leading, spacing: 20) {
      Text("Try a scenario").font(.editorial(30)).accessibilityAddTraits(.isHeader)
      Text(
        "Start fresh with your current household and card rules. This resets spending and checking. Planning and events stay as they are."
      ).foregroundStyle(Color.subtle)
      ForEach(0..<3, id: \.self) { i in
        Button {
          var demo = Plan.demo
          demo.members = p.members
          demo.sharedMembers = p.sharedMembers
          demo.householdSync = p.householdSync
          demo.includeOpening = p.includeOpening
          demo.cardSplits = p.cardSplits
          bank = BankDemo()
          if i == 1 { demo.phase = 2 }
          if i == 2 { demo.early = false }
          p = demo
          edit = nil
          cashMode = 0
          focusLow = i == 2
          page = i == 2 ? .cash : .today
          showMore = false
          if i != 2 { sync() }
        } label: {
          HStack {
            VStack(alignment: .leading, spacing: 5) {
              Text(["Shared dinner", "Grocery match", "Checking shortfall"][i]).font(.headline)
              Text(
                [
                  "Add an $80 dinner. Simulate another update to make it $96.",
                  "Replace $200 planned with $186.50. Replay to check for duplicates.",
                  "Collect on actual due dates, then model a transfer.",
                ][i]
              )
              .foregroundStyle(Color.subtle).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Image(systemName: "arrow.right")
          }.contentShape(Rectangle())
        }.buttonStyle(.plain)
        Divider()
      }
      Button("Cancel") { edit = nil }.roomToTap().keyboardShortcut(.cancelAction)
    }.padding(24)
      #if os(macOS)
        .frame(width: 470)
      #endif
  }
}

struct Allowance: View {
  let p: Plan
  let estimate: AutomaticBudget?
  let small: Bool
  // The Spending plan page only needs the figure and rates.
  var brief = false
  // Said in "How we got this" when checking runs short after this period.
  var later: String?
  let open: () -> Void
  let go: (EstimateLink) -> Void
  @Environment(\.accessibilityReduceMotion) private var reduced
  @Environment(\.dynamicTypeSize) private var type
  @Environment(\.paneHeight) private var pane
  @ScaledMetric(relativeTo: .title3) private var rateScale = 1.0
  @State private var blink = false
  @State private var explaining = false
  @State private var destination: EstimateLink?

  // Only a live figure for today can say what's left of it.
  private var liveToday: AutomaticBudget? {
    p.allowanceStart <= p.today && p.days.first == p.today ? estimate : nil
  }

  // Half a screen is as wide, but not as tall.
  private var low: Bool { small || pane != nil }

  var body: some View {
    VStack(alignment: .leading, spacing: small ? 13 : 15) {
      HStack(spacing: 0) {
        VStack(alignment: .leading, spacing: 3) {
          if p.days.isEmpty {
            Text("No days left").font(.headline)
          } else if liveToday == nil {
            Text(p.allowanceStart == p.today ? "To spend today" : "From \(p.allowanceStart.brief)")
              .font(.headline)
          }
          let rate =
            liveToday?.today
            ?? (p.allowanceStart.weekend
              ? ((estimate?.weekend ?? p.weekend) + 1) / 2 : estimate?.weekday ?? p.weekday)
          let size: CGFloat = brief || pane != nil ? (small ? 40 : 48) : (small ? 55 : 74)
          Button {
            explaining = true
          } label: {
            VStack(alignment: .leading, spacing: 3) {
              Text(rate.usd).font(.editorial(size)).tracking(-1.75)
                .lineLimit(1).minimumScaleFactor(0.32)
                .contentTransition(.numericText(value: Double(rate)))
                .animation(reduced ? nil : .easeOut(duration: 0.28), value: rate)
              if let live = liveToday {
                Text("left today").font(.headline)
                if live.spentToday > 0 {
                  Text("of \(live.todayLimit.usd), you’ve spent \(live.spentToday.usd)")
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
                }
              }
              Label("How we got this", systemImage: "info.circle").rowWords()
                .font(.callout.weight(.semibold)).foregroundStyle(Color.inkAccent)
                .frame(minHeight: small ? 44 : 30)
            }.multilineTextAlignment(.leading)
              .frame(maxWidth: type.isAccessibilitySize ? .infinity : small ? 190 : 300, alignment: .leading)
              .contentShape(Rectangle())
          }.buttonStyle(.plain).accessibilityHint("Shows how this amount was worked out")
          Button(action: open) {
            HStack(spacing: 6) {
              Text("\(p.allowanceStart.brief) – \(p.end.brief)").font(.callout).oneLine()
              Image(systemName: "slider.horizontal.3").font(.callout)
            }.tappable().frame(
              maxWidth: type.isAccessibilitySize ? .infinity : small ? 190 : 280,
              minHeight: small ? 44 : 30, alignment: .leading)
          }.buttonStyle(.plain).accessibilityLabel(
            "Edit budget and dates, \(p.allowanceStart.brief) to \(p.end.brief)")
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.leading, small ? 18 : 24)
          .padding(.top, low ? 12 : 20)
        Spacer(minLength: 0)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .background {
        GeometryReader { geo in
          if !type.isAccessibilitySize {
            Coast(blink: blink)
              .frame(width: geo.size.width * (small ? 0.5 : 0.58), height: geo.size.height)
              .mask(
                LinearGradient(
                  stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.23)],
                  startPoint: .leading, endPoint: .trailing)
              )
              .clipped().frame(maxWidth: .infinity, alignment: .trailing)
              .contentShape(Rectangle()).onTapGesture {
                guard !reduced else { return }
                blink = true
                Task {
                  try? await Task.sleep(for: .milliseconds(180))
                  blink = false
                }
              }
          }
        }
      }
      .clipped()
      .padding(.bottom, small ? -13 : -15)
      VStack(alignment: .leading, spacing: 0) {
        Divider()
        rates.padding(.vertical, low ? 13 : 18).padding(.horizontal, small ? 18 : 24)
        if !brief {
          Divider()
          checking.padding(.vertical, 12).padding(.horizontal, small ? 18 : 24)
        }
      }.background(Color.panel.opacity(0.32))
    }.foregroundStyle(Color.deep)
      .background(Color.tide).clipShape(RoundedRectangle(cornerRadius: 20))
      .sheet(isPresented: $explaining, onDismiss: {
        // Move on only after this sheet closes, so the next one can open.
        if let destination { go(destination) }
        destination = nil
      }) {
        HowWeGotThis(p: p, estimate: estimate, later: later) { destination = $0 }.foldSheet()
      }
  }

  private var rates: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: small ? 9 : 20) {
        rate("Weekday", estimate?.weekday ?? p.weekday)
        Divider()
        rate("Weekend", estimate?.weekend ?? p.weekend)
        Divider()
        rate("Daily avg.", estimate?.average ?? p.average)
      }.fixedSize(horizontal: false, vertical: true)
      VStack(alignment: .leading, spacing: 10) {
        rate("Weekday", estimate?.weekday ?? p.weekday)
        rate("Weekend", estimate?.weekend ?? p.weekend)
        rate("Daily avg.", estimate?.average ?? p.average)
      }
    }
  }

  // The amount stays on the right. A long note wraps under the label instead.
  private var checking: some View {
    let layout =
      type.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
      : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
    return layout {
      checkingLabel.frame(maxWidth: .infinity, alignment: .leading)
      checkingAmount.fixedSize()
    }.accessibilityElement(children: .combine)
  }

  private var checkingLabel: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text("In checking now").font(.headline)
      Text(p.checkingNote).font(.caption).fixedSize(horizontal: false, vertical: true)
      if p.checkingStale != nil {
        Label("More than two days old", systemImage: "exclamationmark.circle")
          .font(.caption.weight(.semibold)).foregroundStyle(Color.coral)
      }
    }
  }

  private var checkingAmount: some View {
    Text(p.shownChecking.usd).font(.title3.weight(.semibold)).monospacedDigit()
      .foregroundStyle(p.shownChecking < 0 ? Color.coral : Color.deep)
  }

  func rate(_ label: String, _ amount: Int) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(label).font(.callout).lineLimit(1)
      Text(amount.usd).font(.system(size: (small ? 20 : 26) * rateScale, weight: .medium))
        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
    }.frame(maxWidth: .infinity, alignment: .leading)
      .accessibilityElement(children: .combine)
      .accessibilityLabel("\(label == "Weekend" ? "Two-day weekend" : label) \(amount.usd)")
  }
}
