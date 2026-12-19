import SwiftUI

// Expenses the household is holding money for. Every plan turns into dated
// reserves that come out of spending money before the charge arrives, and a
// matching charge releases its reserve exactly once.
struct PlanScreen: View {
  @Environment(AppModel.self) private var model
  @Environment(\.deck) private var deck
  @Environment(\.pageWidth) private var width
  var body: some View {
    let plan = model.plan
    Page(.dawn) {
      PageHeader(
        eyebrow: "Reserved through \(plan.end.monthDay)", title: "Plan", narrative: narrative(plan)
      ) {
        if deck == .phone {
          IconButton("plus", label: "Plan an expense", tone: .beak) { model.present(.rule(planBlankRule())) }
            .accessibilityIdentifier("plan.add")
        } else {
          Button("Plan an expense", systemImage: "plus") { model.present(.rule(planBlankRule())) }
            .buttonStyle(.puffin(.primary, compact: true)).accessibilityIdentifier("plan.add")
        }
      }
      PlanBoard()
    }
    .accessibilityIdentifier("screen.plan")
  }
  private func narrative(_ plan: Plan) -> [Narrative.Part] {
    let count = plan.rules.filter(\.active).count
    var parts: [Narrative.Part] = [
      .f(plan.planned.usd, .sun),
      .t(" is reserved through \(plan.end.monthDay) across \(count) \(count == 1 ? "plan" : "plans"). "),
    ]
    if plan.remaining >= 0 {
      parts += [.f(plan.remaining.usd, .beak), .t(" is left to spend.")]
    } else {
      parts += [.t("You are "), .f((-plan.remaining).usd + " over", .coral), .t(" the budget.")]
    }
    return parts
  }
}

// Money in running text with a true minus sign.
func planSigned(_ cents: Int) -> String { cents < 0 ? "−" + (-cents).usd : cents.usd }

func planBlankRule() -> Rule { Rule(name: "", amount: 0, start: snapshot.plus(1), frequency: .monthly) }

// Card order and spans differ by device. Phone: suggestions first in one
// column. iPad: plans on the left, everything else on the right. Mac: plans
// two columns wide with suggestions and the timeline alongside.
private struct PlanBoard: View {
  @Environment(\.deck) private var deck
  @Environment(\.pageWidth) private var width
  var body: some View {
    let columns = Board().columns(for: width)
    Board {
      if deck == .phone || columns == 1 {
        PlanSuggestionsCard()
        PlanBudgetCard()
        PlanRulesCard()
        PlanComingCard()
        PlanMatchedCard()
      } else if columns == 2 {
        PlanBudgetCard().boardFull
        PlanRulesCard()
        PlanSuggestionsCard()
        PlanMatchedCard()
        PlanComingCard()
      } else {
        PlanBudgetCard().boardSpan(2)
        PlanSuggestionsCard()
        PlanRulesCard().boardSpan(2)
        PlanComingCard()
        PlanMatchedCard().boardSpan(2)
      }
    }
  }
}

// MARK: Budget

private struct PlanBudgetCard: View {
  @Environment(AppModel.self) private var model
  @Environment(\.pageWidth) private var width
  var body: some View {
    let plan = model.plan
    let over = plan.remaining < 0
    let narrow = width < 520
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader(
        "Budget", subtitle: "\(plan.cap.usd) through \(plan.end.monthDay)", icon: "chart.bar.fill",
        tone: .beak
      ) {
        LinkButton("Edit budget", icon: "slider.horizontal.3") { model.present(.budget) }
          .accessibilityIdentifier("plan.budget")
      }
      HStack(alignment: .top, spacing: Space.m) {
        StatTile("Your charges", cents: plan.spent, caption: "Card balances and your shares", size: narrow ? .title : .large)
        StatTile("Reserved", cents: plan.planned, caption: "\(plan.bookings.count) dates ahead", tone: .sun, size: narrow ? .title : .large)
          .accessibilityIdentifier("plan.reserved")
        StatTile(
          over ? "Over" : "Available", cents: abs(plan.remaining),
          caption: over ? "Trim a plan or raise the budget" : "\(plan.weekday.usd) per weekday",
          tone: over ? .coral : .beak, size: narrow ? .title : .large)
          .accessibilityIdentifier("plan.available")
      }
      MeterBar(
        parts: [
          .init("Your charges", plan.spent, .neutral),
          .init("Reserved", max(0, plan.planned), .sun),
          .init(over ? "Over" : "Available", abs(plan.remaining), over ? .coral : .beak),
        ], legend: false)
      Text("Reserved money leaves your daily number now, so the charge is no surprise when it arrives.")
        .font(Typo.small).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
    }
    .card()
  }
}

// MARK: Suggestions

private struct PlanSuggestionsCard: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    let plan = model.plan
    let items = plan.suggestions
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader(
        "Looks recurring",
        subtitle: items.isEmpty ? "Found in sample card history" : "\(items.count) found in sample card history",
        icon: "repeat.circle.fill", tone: .kelp)
      if items.isEmpty {
        EmptyState(
          "Nothing new repeats", message: "When a charge shows up on a steady rhythm, it appears here.",
          mood: .happy)
      } else {
        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
          if index > 0 { Hairline() }
          PlanSuggestionRow(item: item, impact: plan.impact(of: item), remaining: plan.remaining, end: plan.end)
            .transition(.opacity.combined(with: .move(edge: .leading)))
        }
      }
      Label(
        "Accepting never creates a second plan for the same expense. A new price updates the plan you have.",
        systemImage: "checkmark.shield.fill"
      )
      .font(Typo.small).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
      .labelStyle(PlanNoteLabel(tone: .kelp))
    }
    .card()
    .accessibilityIdentifier("plan.suggestions")
  }
}

private struct PlanSuggestionRow: View {
  let item: Suggestion
  let impact: Int
  let remaining: Int
  let end: Date
  @Environment(AppModel.self) private var model
  var body: some View {
    let from: Int? = {
      if case .priceChange(let old) = item.kind { return old }
      return nil
    }()
    HStack(alignment: .top, spacing: Space.m) {
      IconTile(from == nil ? "repeat" : "arrow.up.arrow.down", tone: from == nil ? .kelp : .sun, size: 36)
      VStack(alignment: .leading, spacing: 8) {
        if let from {
          Text("\(item.name) went from \(from.usd) to \(item.amount.usd). Update the plan?")
            .font(Typo.round(.body)).foregroundStyle(Palette.ink)
            .fixedSize(horizontal: false, vertical: true)
          Text("\(item.frequency.rawValue) · price change").font(Typo.small).foregroundStyle(Palette.ink2)
        } else {
          HStack(alignment: .firstTextBaseline) {
            Text(item.name).font(Typo.round(.body)).foregroundStyle(Palette.ink)
            Spacer(minLength: Space.s)
            Money(item.amount, size: .body, weight: .semibold).fixedSize()
          }
          Text(item.frequency.rawValue).font(Typo.small).foregroundStyle(Palette.ink2)
        }
        evidence
        Text(effect).font(Typo.small).foregroundStyle(Palette.ink2)
          .fixedSize(horizontal: false, vertical: true)
        FlowRow(spacing: 8) {
          Button(from == nil ? "Add to plan" : "Update the plan") { accept(from) }
            .buttonStyle(.puffin(.primary, compact: true))
            .accessibilityIdentifier("plan.suggestion.\(item.id).accept")
          Button("Not recurring") {
            withAnimation(.snappy) {
              model.act("\(item.name) is not recurring", "It will not be suggested again.", tone: .neutral, icon: "xmark.circle.fill") {
                $0.dismiss(item)
              }
            }
          }
          .buttonStyle(.puffin(.secondary, compact: true))
          .accessibilityIdentifier("plan.suggestion.\(item.id).dismiss")
        }
        .padding(.top, 2)
      }
    }
    .accessibilityElement(children: .contain)
  }
  // The dates it was seen, then the next one it should appear.
  private var evidence: some View {
    FlowRow(spacing: 5, lineSpacing: 5) {
      ForEach(item.seen, id: \.self) { date in
        Chip(date.monthDay, icon: "checkmark", tone: .neutral)
      }
      HStack(spacing: 5) {
        Image(systemName: "arrow.right").font(.caption2.weight(.bold)).foregroundStyle(Palette.ink3)
          .accessibilityHidden(true)
        Chip("Next \(item.next.monthDay)", icon: "calendar", tone: .sun, style: .dashed)
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(
      "Seen \(item.seen.map(\.monthDay).joined(separator: ", ")). Next expected \(item.next.monthDay).")
  }
  private var effect: String {
    if impact == 0 { return "Nothing more is reserved through \(end.monthDay)." }
    let after = remaining - impact
    let verb = impact > 0 ? "Reserves \(impact.usd) more" : "Frees \((-impact).usd)"
    return "\(verb) through \(end.monthDay). Spending money becomes \(after.usd)."
  }
  private func accept(_ from: Int?) {
    let after = remaining - impact
    withAnimation(.snappy) {
      model.act(
        from == nil ? "\(item.name) added to the plan" : "\(item.name) now plans \(item.amount.usd)",
        "Spending money is now \(after.usd).", tone: .kelp, icon: "repeat.circle.fill"
      ) { $0.accept(item) }
    }
  }
}

// MARK: The plans

private struct PlanRulesCard: View {
  @Environment(AppModel.self) private var model
  @Environment(\.deck) private var deck
  @Environment(\.pageWidth) private var width
  var body: some View {
    let plan = model.plan
    let rows = plan.planRuleFigures()
    let table = deck == .desk && width >= 900
    let repeating = rows.filter { $0.repeating && !$0.credit }
    let once = rows.filter { !$0.repeating && !$0.credit }
    let credits = rows.filter(\.credit)
    let paused = rows.filter { !$0.rule.active }.count
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader(
        "Your plans",
        subtitle: paused == 0
          ? "\(rows.count) plans. Switch one off to release what it still holds."
          : "\(rows.count - paused) on, \(paused) paused. Switch one off to release what it still holds.",
        icon: "calendar.badge.clock", tone: .sun
      ) {
        LinkButton("Add", icon: "plus", tone: .beak) { model.present(.rule(planBlankRule())) }
      }
      if table { PlanTableHeader() }
      group("Repeating", note: "Bills and routines on a rhythm", icon: "repeat", tone: .sun, rows: repeating, table: table)
      group("One-time", note: "Trips, gifts and one-off costs", icon: "airplane", tone: .beak, rows: once, table: table)
      group("Credits", note: "Money that comes back to the budget", icon: "arrow.uturn.backward", tone: .kelp, rows: credits, table: table)
      Hairline()
      HStack(alignment: .firstTextBaseline) {
        Text("Still reserved").font(.body.weight(.semibold)).foregroundStyle(Palette.ink)
        Spacer()
        Money(plan.planned, size: .title, tone: .sun, weight: .bold).fixedSize()
      }
      .accessibilityElement(children: .combine)
    }
    .card()
    .accessibilityIdentifier("plan.rules")
  }
  @ViewBuilder private func group(
    _ title: String, note: String, icon: String, tone: Tone, rows: [PlanRuleFigures], table: Bool
  ) -> some View {
    if !rows.isEmpty {
      VStack(alignment: .leading, spacing: 2) {
        HStack(spacing: 6) {
          Image(systemName: icon).font(.caption.weight(.bold)).foregroundStyle(tone.ink)
            .accessibilityHidden(true)
          Overline(title, tone: tone)
          Text("· \(note)").font(Typo.small).foregroundStyle(Palette.ink3).lineLimit(1)
          Spacer(minLength: 0)
          Money(rows.reduce(0) { $0 + $1.total }, size: .small, tone: tone == .kelp ? .kelp : nil, weight: .semibold)
            .fixedSize()
        }
        .padding(.top, Space.s).padding(.bottom, 4)
        ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
          if index > 0 { Hairline().opacity(0.6) }
          PlanRuleRow(row: row, table: table)
        }
      }
    }
  }
}

private enum PlanColumn {
  static let repeats: CGFloat = 116
  static let next: CGFloat = 58
  static let count: CGFloat = 118
  static let total: CGFloat = 112
  static let toggle: CGFloat = 44
}

private struct PlanTableHeader: View {
  var body: some View {
    HStack(spacing: Space.m) {
      Text("Plan").frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 34 + Space.m)
      Text("Repeats").frame(width: PlanColumn.repeats, alignment: .leading)
      Text("Next").frame(width: PlanColumn.next, alignment: .leading)
      Text("Dates × amount").frame(width: PlanColumn.count, alignment: .trailing)
      Text("Reserved").frame(width: PlanColumn.total, alignment: .trailing)
      Text("On").frame(width: PlanColumn.toggle, alignment: .center)
    }
    .font(.system(.caption, design: .rounded).weight(.bold)).foregroundStyle(Palette.ink3)
    .textCase(.uppercase)
    .padding(.horizontal, 8).padding(.vertical, 6)
    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.well))
    .accessibilityHidden(true)
  }
}

private struct PlanRuleRow: View {
  let row: PlanRuleFigures
  let table: Bool
  @Environment(AppModel.self) private var model
  @Environment(\.deck) private var deck
  private var rule: Rule { row.rule }
  private var tone: Tone { row.credit ? .kelp : row.repeating ? .sun : .beak }
  private var icon: String {
    if row.credit { return "arrow.uturn.backward.circle.fill" }
    if row.repeating { return "repeat" }
    return "star.fill"
  }
  var body: some View {
    HStack(spacing: Space.m) {
      Button {
        model.present(.rule(rule))
      } label: {
        if table { wide } else { compact }
      }
      .buttonStyle(.plain)
      .accessibilityElement(children: .combine)
      .accessibilityLabel(label)
      .accessibilityHint("Opens the plan")
      .accessibilityIdentifier("plan.rule.\(rule.name)")
      Toggle("Include \(rule.name)", isOn: active)
        .labelsHidden().toggleStyle(.switch).tint(Tone.sun.fill)
        #if os(macOS)
          .controlSize(.small)
        #endif
        .frame(width: table ? PlanColumn.toggle : nil)
        .accessibilityIdentifier("plan.rule.\(rule.name).toggle")
    }
    .padding(.horizontal, table ? 8 : 0)
    .padding(.vertical, table ? 7 : 9)
    .animation(.snappy, value: rule.active)
  }
  private var wide: some View {
    HStack(spacing: Space.m) {
      IconTile(icon, tone: rule.active ? tone : .neutral, size: 34)
      VStack(alignment: .leading, spacing: 2) {
        Text(rule.name).font(.body.weight(.medium)).foregroundStyle(Palette.ink).lineLimit(2)
          .fixedSize(horizontal: false, vertical: true)
        if let extra { Text(extra).font(Typo.small).foregroundStyle(Palette.ink2).lineLimit(1) }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      Text(rule.frequency.rawValue).font(Typo.note).foregroundStyle(Palette.ink2)
        .frame(width: PlanColumn.repeats, alignment: .leading)
      Text(row.next?.monthDay ?? "").font(Typo.note).foregroundStyle(Palette.ink2)
        .frame(width: PlanColumn.next, alignment: .leading)
      Text(rule.active ? "\(row.count) × \(planSigned(rule.amount))" : "Paused")
        .font(Typo.round(.subheadline, .medium)).monospacedDigit().foregroundStyle(Palette.ink2)
        .frame(width: PlanColumn.count, alignment: .trailing)
      Money(row.total, size: .body, tone: row.credit ? .kelp : nil, weight: .semibold).fixedSize()
        .frame(width: PlanColumn.total, alignment: .trailing)
    }
    .opacity(rule.active ? 1 : 0.6)
    .contentShape(Rectangle())
  }
  private var compact: some View {
    HStack(alignment: .center, spacing: Space.m) {
      IconTile(icon, tone: rule.active ? tone : .neutral, size: deck == .desk ? 32 : 38)
      VStack(alignment: .leading, spacing: 2) {
        Text(rule.name).font(.body.weight(.medium)).foregroundStyle(Palette.ink)
          .lineLimit(2).fixedSize(horizontal: false, vertical: true)
        Text(detail).font(Typo.small).foregroundStyle(Palette.ink2)
          .fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 4)
      VStack(alignment: .trailing, spacing: 1) {
        Money(row.total, size: .body, tone: row.credit ? .kelp : nil, weight: .semibold).fixedSize()
        if rule.active && row.count > 1 {
          Text("\(row.count) × \(planSigned(rule.amount))").font(.caption).monospacedDigit()
            .foregroundStyle(Palette.ink3).lineLimit(1)
        }
      }
    }
    .opacity(rule.active ? 1 : 0.6)
    .contentShape(Rectangle())
  }
  private var extra: String? {
    if !rule.active { return pausedText }
    if row.credit { return "Credit" }
    if rule.frequency != .once && rule.until < horizon { return "Until \(rule.until.monthDay)" }
    if row.count == 0 { return "Nothing left in this window" }
    return nil
  }
  private var detail: String {
    if !rule.active { return pausedText }
    var parts = [String]()
    parts.append(row.credit ? "Credit" : rule.frequency == .once ? "One time" : rule.frequency.rawValue)
    if let next = row.next { parts.append(row.repeating ? "next \(next.monthDay)" : next.monthDay) }
    if row.repeating && rule.until < horizon { parts.append("until \(rule.until.monthDay)") }
    if row.count == 0 { parts.append("nothing left") }
    return parts.joined(separator: " · ")
  }
  // A paused cost gives its money back. A paused credit stops adding to it.
  private var pausedText: String {
    row.credit ? "Paused · \(abs(row.released).usd) credit not counted" : "Paused · \(row.released.usd) released"
  }
  private var label: String {
    if !rule.active { return "\(rule.name), \(pausedText)" }
    let kind = row.credit ? "credit" : rule.frequency.rawValue
    return "\(rule.name), \(kind), \(row.count) times \(rule.amount.usd), \(row.total.usd) reserved"
      + (row.next.map { ", next \($0.monthDay)" } ?? "")
  }
  private var active: Binding<Bool> {
    let id = rule.id
    let name = rule.name
    let released = row.total
    let returning = row.released
    return Binding(
      get: { model.plan.rules.first { $0.id == id }?.active ?? false },
      set: { on in
        guard let i = model.plan.rules.firstIndex(where: { $0.id == id }) else { return }
        let detail =
          on
          ? (returning >= 0 ? "\(returning.usd) is reserved again." : "Its \((-returning).usd) credit counts again.")
          : (released >= 0 ? "\(released.usd) is back in your spending money." : "Its \((-released).usd) credit no longer counts.")
        model.act(on ? "\(name) is back on" : "\(name) paused", detail, tone: on ? .sun : .neutral, icon: on ? "play.circle.fill" : "pause.circle.fill") {
          $0.rules[i].active = on
        }
      })
  }
}

// MARK: What is coming

private struct PlanComingCard: View {
  @Environment(AppModel.self) private var model
  @State private var all = false
  var body: some View {
    let plan = model.plan
    let bookings = plan.bookings
    let months = planMonths(bookings)
    let shown = all ? months : Array(months.prefix(2))
    let hidden = months.dropFirst(shown.count).reduce(0) { $0 + $1.items.count }
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader(
        "What is coming", subtitle: "\(bookings.count) reserved dates through \(plan.end.monthDay)",
        icon: "calendar", tone: .sun)
      if months.isEmpty {
        EmptyState("Nothing reserved", message: "Plan an expense to hold money for it.", mood: .sleepy)
      }
      ForEach(shown, id: \.start) { month in
        VStack(alignment: .leading, spacing: 8) {
          HStack(alignment: .firstTextBaseline) {
            Overline(month.start.formatted(.dateTime.month(.wide).year()), tone: .sun)
            Spacer()
            Money(month.items.reduce(0) { $0 + $1.amount }, size: .small, weight: .semibold).fixedSize()
          }
          .accessibilityElement(children: .combine)
          ForEach(month.items, id: \.key) { booking in
            Button {
              if let rule = plan.rules.first(where: { $0.id == booking.id }) { model.present(.rule(rule)) }
            } label: {
              PlanBookingRow(booking: booking).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
          }
        }
      }
      if months.count > 2 {
        LinkButton(all ? "Show the next two months" : "Show \(hidden) more dates", icon: all ? "chevron.up" : "chevron.down", tone: .sun) {
          withAnimation(.snappy) { all.toggle() }
        }
        .accessibilityIdentifier("plan.coming.more")
      }
    }
    .card()
    .accessibilityIdentifier("plan.coming")
  }
}

// A reserved date, as a torn-off calendar page with the amount beside it.
private struct PlanBookingRow: View {
  let booking: Booking
  var body: some View {
    let credit = booking.amount < 0
    HStack(spacing: Space.m) {
      VStack(spacing: 0) {
        Text(booking.date.formatted(.dateTime.month(.abbreviated)).uppercased())
          .font(.system(.caption2, design: .rounded).weight(.heavy))
          .foregroundStyle(credit ? Tone.kelp.onFill : Tone.beak.onFill)
          .frame(maxWidth: .infinity).padding(.vertical, 1)
          .background(credit ? Tone.kelp.fill : Tone.beak.fill)
        Text(booking.date.formatted(.dateTime.day()))
          .font(.system(.callout, design: .rounded).weight(.bold)).foregroundStyle(Palette.ink)
          .frame(maxWidth: .infinity).padding(.vertical, 2)
      }
      .frame(width: 40).background(Palette.raised)
      .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
      .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Palette.line))
      .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 1) {
        Text(booking.name).font(.body).foregroundStyle(Palette.ink).lineLimit(1)
        Text(credit ? "Credit · \(booking.date.away)" : booking.date.away).font(Typo.small)
          .foregroundStyle(Palette.ink2)
      }
      Spacer(minLength: 4)
      Money(booking.amount, size: .body, tone: credit ? .kelp : nil).fixedSize()
    }
    .accessibilityElement(children: .combine)
    .accessibilityLabel("\(booking.name), \(credit ? "credit " : "")\(abs(booking.amount).usd), \(booking.date.long)")
    .accessibilityHint("Opens the plan")
  }
}

private struct PlanMonth {
  let start: Date
  let items: [Booking]
}
private func planMonths(_ bookings: [Booking]) -> [PlanMonth] {
  let grouped = Dictionary(grouping: bookings) {
    cal.date(from: cal.dateComponents([.year, .month], from: $0.date))!
  }
  return grouped.keys.sorted().map { PlanMonth(start: $0, items: grouped[$0]!) }
}

// MARK: Matched

private struct PlanMatchedCard: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    let plan = model.plan
    let matches = plan.planMatches()
    let reviews = model.attention.filter {
      if case .review(let item) = $0.kind, case .reserve = item.question { return true }
      return false
    }
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader(
        "Matched to plans",
        subtitle: "A charge that pays for a plan takes its place, so it is never counted twice.",
        icon: "link", tone: .kelp)
      if matches.isEmpty && reviews.isEmpty {
        HStack(alignment: .top, spacing: Space.m) {
          Puffin(mood: .curious, size: 48)
          VStack(alignment: .leading, spacing: 6) {
            Text("No charge has paid for a plan yet.").font(Typo.round(.body)).foregroundStyle(Palette.ink)
            Text("When one does, the planned amount is released once and any difference goes back to spending money.")
              .font(Typo.small).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
            LinkButton("Try the planned groceries scenario", tone: .kelp) { model.go(.today) }
          }
        }
        .well()
      }
      ForEach(matches) { match in PlanMatchRow(match: match) }
      if !reviews.isEmpty {
        Overline("Could be a match", tone: .sun).padding(.top, 2)
        ForEach(reviews) { item in AttentionRow(item: item) }
      }
    }
    .card()
    .accessibilityIdentifier("plan.matched")
  }
}

private struct PlanMatchRow: View {
  let match: PlanMatchFigures
  @Environment(AppModel.self) private var model
  var body: some View {
    let charge = match.charge
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .top, spacing: Space.m) {
        IconTile("link", tone: .kelp, size: 36)
        VStack(alignment: .leading, spacing: 2) {
          Text(charge.name).font(Typo.round(.body)).foregroundStyle(Palette.ink)
            .fixedSize(horizontal: false, vertical: true)
          Text(planLine).font(Typo.small).foregroundStyle(Palette.ink2)
        }
        Spacer(minLength: 4)
        Stamp("Counted once", tone: .kelp)
      }
      if let planned = match.planned, let freed = match.freed {
        HStack(spacing: 0) {
          figure("Planned", planned, nil, struck: true)
          Image(systemName: "arrow.right").font(.caption.weight(.bold)).foregroundStyle(Palette.ink3)
            .padding(.horizontal, 6).accessibilityHidden(true)
          figure("Charged", charge.amount, nil, struck: false)
          Image(systemName: "equal").font(.caption.weight(.bold)).foregroundStyle(Palette.ink3)
            .padding(.horizontal, 6).accessibilityHidden(true)
          figure(freed >= 0 ? "Freed" : "Over plan", abs(freed), freed >= 0 ? .kelp : .coral, struck: false)
        }
        .well(.kelp, padding: 10)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(sentence(planned, freed))
        .accessibilityIdentifier("plan.match.\(charge.name)")
      } else {
        Text("The plan it paid for was since removed. The charge counts once as spending.")
          .font(Typo.small).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
      }
    }
    .contentShape(Rectangle())
    .onTapGesture { model.present(.charge(charge)) }
    .accessibilityAddTraits(.isButton)
    .accessibilityHint("Opens the charge")
  }
  private var planLine: String {
    let name = match.rule?.name ?? "A removed plan"
    guard let date = match.date else { return name }
    return "\(name) · planned for \(date.monthDay)"
  }
  private func sentence(_ planned: Int, _ freed: Int) -> String {
    freed >= 0
      ? "Planned \(planned.usd), charged \(match.charge.amount.usd), \(freed.usd) freed"
      : "Planned \(planned.usd), charged \(match.charge.amount.usd), \((-freed).usd) over the plan"
  }
  private func figure(_ label: String, _ cents: Int, _ tone: Tone?, struck: Bool) -> some View {
    VStack(alignment: .leading, spacing: 1) {
      Text(label).font(.caption).foregroundStyle(Palette.ink2).lineLimit(1)
      Money(cents, size: .body, tone: tone, weight: .bold).fixedSize()
        .overlay { if struck { Rectangle().fill(Palette.ink3).frame(height: 1.5) } }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

// A note with a tinted icon.
struct PlanNoteLabel: LabelStyle {
  var tone = Tone.neutral
  func makeBody(configuration: Configuration) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 6) {
      configuration.icon.foregroundStyle(tone.ink)
      configuration.title
    }
  }
}
