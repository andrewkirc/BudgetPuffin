// SPDX-License-Identifier: MPL-2.0
import SwiftUI

extension Workspace {
  var low: Flow { p.daily.min { $0.balance < $1.balance }! }
  var twoColumns: Bool { width >= 874 && !compact }
  var sideWidth: CGFloat { min(440, max(300, width * 0.333)) }

  @ViewBuilder var today: some View {
    if !p.isDemo {
      if p.end < p.today {
        Button("This budget ended on \(p.end.brief). Set a new period.") { edit = .budget }
          .buttonStyle(.borderedProminent)
      } else if p.feed.reviewCount > 0 || p.feed.issue != nil {
        Button {
          page = .bank
        } label: {
          Label(
            p.feed.reviewCount > 0
              ? "Review \(p.feed.reviewCount) bank entries before relying on this budget"
              : "Check your bank connection in Activity", systemImage: "exclamationmark.circle")
        }.foregroundStyle(Color.coral)
      }
    }
    if twoColumns {
      HStack(alignment: .top, spacing: 22) {
        VStack(alignment: .leading, spacing: 22) {
          allowance
          forecast
          activityPreview
        }
        VStack(alignment: .leading, spacing: 22) {
          planSummary
          nextBills
          sharedPreview
        }.frame(width: sideWidth)
      }
    } else {
      allowance
      forecast
      if compact {
        activityPreview
        planSummary
        nextBills
        sharedPreview
      } else {
        HStack(alignment: .top, spacing: 20) {
          VStack(spacing: 20) {
            planSummary
            sharedPreview
          }
          VStack(spacing: 20) {
            nextBills
            activityPreview
          }
        }
      }
    }
  }

  var allowance: some View {
    Allowance(p: p, small: compact, open: { edit = .budget })
  }

  var planSummary: some View {
    let holds = p.periodCharges.filter(\.pending).reduce(0) { $0 + $1.mine }
    let spent = p.spent - holds
    let reserve = p.planned
    let available = p.cap - spent - holds - reserve
    let scale = CGFloat(max(1, max(0, spent) + holds + max(0, reserve) + max(0, available)))
    return VStack(alignment: .leading, spacing: twoColumns ? 10 : 13) {
      jump("Spending plan", .plan)
      HStack(alignment: .firstTextBaseline) {
        Text(available.usd).font(.editorial(32)).lineLimit(1).minimumScaleFactor(0.6)
          .foregroundStyle(available < 0 ? Color.coral : Color.inkAccent)
        Text(available < 0 ? "over budget" : "left").foregroundStyle(Color.subtle)
      }.accessibilityElement(children: .combine)
      GeometryReader { proxy in
        HStack(spacing: 0) {
          Color.inkAccent.frame(width: proxy.size.width * CGFloat(max(0, available)) / scale)
          Color.amber.frame(width: proxy.size.width * CGFloat(max(0, reserve)) / scale)
          Color.coral.frame(width: proxy.size.width * CGFloat(max(0, holds)) / scale)
          Color.secondary.opacity(0.46)
        }.clipShape(Capsule())
      }.frame(height: 11).accessibilityHidden(true)
      summaryRow("Posted", spent, .secondary.opacity(0.65))
      summaryRow("Pending", holds, .coral)
      summaryRow("Reserved", reserve, .amber)
      Divider()
      HStack {
        Button("Edit budget") { edit = .budget }.buttonStyle(.plain).foregroundStyle(
          Color.inkAccent)
        Spacer()
        Text(p.cap.usd).fontWeight(.semibold).monospacedDigit()
      }
    }.folio()
  }

  func jump(_ title: String, _ destination: Page) -> some View {
    Button {
      page = destination
    } label: {
      HStack {
        Text(title).font(.editorial(23)).tracking(-0.45)
        Spacer()
        Image(systemName: "arrow.up.right").font(.body.weight(.medium)).foregroundStyle(
          Color.inkAccent)
      }.contentShape(Rectangle())
    }.buttonStyle(.plain)
  }
  func summaryRow(_ label: String, _ amount: Int, _ color: Color) -> some View {
    HStack(spacing: 9) {
      Circle().fill(color).frame(width: 9, height: 9)
      line(label, amount.usd)
    }
  }
  var nextBills: some View {
    let rows = p.flows.filter {
      ($0.date > p.today || (!p.isDemo && $0.date == p.today)) && !$0.cleared
    }.prefix(compact ? 4 : 5)
    return VStack(alignment: .leading, spacing: twoColumns ? 13 : 15) {
      jump("Up next", .cash)
      ForEach(rows) { r in
        HStack(spacing: 12) {
          VStack(spacing: 0) {
            Text(r.date.formatted(.dateTime.month(.abbreviated))).font(.caption)
            Text(r.date.formatted(.dateTime.day())).font(.headline)
          }.frame(width: 38, height: 42).background(
            Color.rail, in: RoundedRectangle(cornerRadius: 9))
          Text(r.name).fontWeight(.medium).fixedSize(horizontal: false, vertical: true)
          Spacer(minLength: 0)
          Text((r.amount > 0 ? "+" : "") + r.amount.usd).fontWeight(.medium).monospacedDigit()
            .foregroundStyle(r.amount > 0 ? Color.inkAccent : Color.primary).fixedSize()
        }.accessibilityElement(children: .combine)
      }
      if rows.isEmpty { Text("No more payments in this window.").foregroundStyle(Color.subtle) }
    }.folio()
  }
  var sharedPreview: some View {
    VStack(alignment: .leading, spacing: 12) {
      jump("Household", .shared)
      line("Outstanding", p.tab.usd, true)
      if let due = p.receivables.first {
        line(due.date.brief, due.amount.usd)
      }
      Button(p.isSolo ? "Add a member" : "Manage sharing") { edit = .household }
    }.folio()
  }

  var activityPreview: some View {
    VStack(alignment: .leading, spacing: 14) {
      jump("Card activity", .bank)
      if let c = p.charges.first {
        Button {
          edit = .charge(c)
        } label: {
          VStack(alignment: .leading, spacing: 6) {
            line(c.name, c.amount.usd, true)
            Text(
              "\(c.pending ? "Pending" : "Posted") · Your share \(c.mine.usd) · Others \(c.owed.usd)"
            ).font(.callout).foregroundStyle(Color.subtle)
          }.contentShape(Rectangle())
        }.buttonStyle(.plain)
        Divider()
      }
      ViewThatFits(in: .horizontal) {
        HStack {
          updateHint.fixedSize()
          Spacer()
          runUpdate.fixedSize()
        }
        VStack(alignment: .leading, spacing: 14) {
          updateHint
          runUpdate
        }
      }
    }.folio()
  }
  @ViewBuilder var updateHint: some View {
    if !p.isDemo {
      Label(
        p.feed.lastSync.map { "Updated " + $0.formatted(.relative(presentation: .named)) }
          ?? (p.feed.linked ? "Review linked accounts" : "Manual entry · Bank optional"),
        systemImage: "creditcard"
      )
      .foregroundStyle(Color.subtle)
    } else {
      Label(
        [
          "$80 dinner hold · 50/50 by default", "$96 dinner with tip", "$186.50 grocery match",
          "Check for duplicates",
        ][p.phase], systemImage: "creditcard"
      )
      .foregroundStyle(Color.subtle)
    }
  }
  @ViewBuilder var runUpdate: some View {
    if !p.isDemo {
      Button(p.feed.reviewCount > 0 ? "Review entries" : updateTitle) {
        if p.feed.reviewCount > 0 { page = .bank } else { sync() }
      }.buttonStyle(.bordered).disabled(connection.busy)
    } else {
      Button(bank.review == nil ? "Simulate update" : "Review match") {
        if bank.review != nil { page = .bank } else { sync() }
      }.buttonStyle(.bordered)
    }
  }

  var examples: some View {
    VStack(alignment: .leading, spacing: 20) {
      Text("Try a scenario").font(.editorial(30))
      Text(
        "Start fresh with your current household and card rules. This resets spending and checking. Planning and group ledgers stay as they are."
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
                  "Add an $80 hold. Simulate another update to post $96.",
                  "Replace $200 reserved with $186.50. Replay to check for duplicates.",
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
      Button("Cancel") { edit = nil }.keyboardShortcut(.cancelAction)
    }.padding(24)
      #if os(macOS)
        .frame(width: 470)
      #endif
  }
}

struct Allowance: View {
  let p: Plan
  let small: Bool
  let open: () -> Void
  @Environment(\.accessibilityReduceMotion) private var reduced
  @Environment(\.dynamicTypeSize) private var type
  @State private var blink = false
  var body: some View {
    VStack(alignment: .leading, spacing: small ? 13 : 15) {
      HStack(spacing: 0) {
        VStack(alignment: .leading, spacing: 3) {
          Text(
            p.days.isEmpty
              ? "No days left"
              : p.allowanceStart == p.today ? "To spend today" : "From \(p.allowanceStart.brief)"
          )
          .font(.headline)
          let rate = p.allowanceStart.weekend ? (p.weekend + 1) / 2 : p.weekday
          Text(rate.usd).font(.editorial(small ? 55 : 74)).tracking(-1.75)
            .lineLimit(1).minimumScaleFactor(0.32).frame(
              maxWidth: small ? 175 : 280, alignment: .leading
            ).contentTransition(.numericText(value: Double(rate)))
            .animation(reduced ? nil : .easeOut(duration: 0.28), value: rate)
          Button(action: open) {
            HStack(spacing: 6) {
              Text("\(p.allowanceStart.brief) – \(p.end.brief)").font(.callout).lineLimit(1)
                .minimumScaleFactor(0.7)
              Image(systemName: "slider.horizontal.3").font(.callout)
            }.frame(maxWidth: small ? 157 : 260, minHeight: small ? 44 : 30, alignment: .leading)
          }.buttonStyle(.plain).accessibilityLabel("Edit budget and dates")
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.leading, small ? 18 : 24)
          .padding(.top, small ? 12 : 20)
        Spacer(minLength: 0)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .background {
        GeometryReader { geo in
          if !type.isAccessibilitySize {
            Coast(blink: blink)
              .frame(width: geo.size.width * (small ? 0.55 : 0.58), height: geo.size.height)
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
      VStack(spacing: 0) {
        Divider()
        HStack(spacing: small ? 9 : 20) {
          rate("Weekday", p.weekday)
          Divider()
          rate("Weekend", p.weekend)
          Divider()
          rate("Daily avg.", p.average)
        }.fixedSize(horizontal: false, vertical: true).padding(.vertical, small ? 13 : 18)
          .padding(.horizontal, small ? 18 : 24)
      }.background(Color.panel.opacity(0.32))
    }.foregroundStyle(Color.deep)
      .background(Color.tide).clipShape(RoundedRectangle(cornerRadius: 20))
  }
  func rate(_ label: String, _ amount: Int) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(label).font(.callout).lineLimit(1).minimumScaleFactor(0.72)
      Text(amount.usd).font(.system(size: small ? 20 : 26, weight: .medium)).monospacedDigit()
        .lineLimit(1).minimumScaleFactor(0.55)
    }.frame(maxWidth: .infinity, alignment: .leading)
      .accessibilityElement(children: .combine)
      .accessibilityLabel("\(label == "Weekend" ? "Two-day weekend" : label) \(amount.usd)")
  }
}
