// SPDX-License-Identifier: MPL-2.0
import SwiftUI

extension DynamicTypeSize {
  // On a phone, a name and its amounts stop fitting side by side before the accessibility sizes.
  func stacksRows(_ compact: Bool, narrow: Bool) -> Bool {
    isAccessibilitySize || narrow || (compact && self > .xLarge)
  }
}

// One entry. The date, amount and balance keep the same place on every row.
struct RegisterRow: View {
  enum Action { case open, clear, skip, restore, undoClear, record, elsewhere, expand }
  let entry: LedgerEntry
  var showsDate = true
  var expanded = false
  var nested = false
  var marked = false
  var linked = false
  let act: (Action) -> Void
  @Environment(\.compactCanvas) private var compact
  @Environment(\.narrowCanvas) private var narrow
  @Environment(\.dynamicTypeSize) private var type

  static let dateWidth: CGFloat = 42
  static let menuWidth: CGFloat = 44
  static func amountWidth(_ compact: Bool) -> CGFloat { compact ? 104 : 124 }

  var body: some View {
    Group {
      if type.stacksRows(compact, narrow: narrow) { stacked } else { columns }
    }
    .monospacedDigit()
    .background(
      marked ? Color.tide : entry.balance < 0 && entry.counts ? Color.coral.opacity(0.07) : .clear)
  }

  // Read the whole row at once, with its actions on it.
  private func described(_ content: some View) -> some View {
    content.accessibilityLabel(spoken).accessibilityRemoveTraits(opens ? [] : .isButton)
      .accessibilityActions {
        ForEach(actions, id: \.title) { item in Button(item.title) { act(item.action) } }
      }
  }

  private var columns: some View {
    HStack(spacing: 0) {
      described(Button { if opens { act(.open) } } label: {
        HStack(spacing: compact ? 8 : 12) {
          date.frame(width: Self.dateWidth)
          title.frame(maxWidth: .infinity, alignment: .leading)
          if compact {
            VStack(alignment: .trailing, spacing: 3) {
              amount
              if entry.state != .skipped { balance.font(.callout) }
            }.frame(width: Self.amountWidth(true), alignment: .trailing)
          } else {
            amount.frame(width: Self.amountWidth(false), alignment: .trailing)
            Group { if entry.state != .skipped { balance } }
              .frame(width: Self.amountWidth(false), alignment: .trailing)
          }
        }.frame(minHeight: compact ? 56 : 46).contentShape(Rectangle())
      }.buttonStyle(.plain))
      // Hold the space on every row, so amounts and balances line up.
      ZStack { trailing }.frame(width: Self.menuWidth, height: 44)
    }.padding(.leading, nested ? 10 : 0)
  }

  // Very large text needs the full width for each part.
  private var stacked: some View {
    HStack(alignment: .top) {
      described(Button { if opens { act(.open) } } label: {
        VStack(alignment: .leading, spacing: 6) {
          Text(when).font(.callout).foregroundStyle(Color.subtle)
          title
          amount
          if entry.state != .skipped { balance }
        }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
      }.buttonStyle(.plain))
      trailing.frame(minWidth: Self.menuWidth)
    }.padding(.vertical, 10)
  }

  @ViewBuilder private var date: some View {
    if showsDate {
      VStack(spacing: 0) {
        Text(entry.date.formatted(.dateTime.weekday(.abbreviated))).font(.caption)
          .foregroundStyle(Color.subtle)
        Text(entry.date.formatted(.dateTime.day())).font(.headline)
      }
    } else {
      Color.clear.frame(height: 1)
    }
  }

  private var title: some View {
    VStack(alignment: .leading, spacing: 3) {
      // A phone's narrow column needs a third line for "Chase Credit Card ·1234 payment".
      Text(entry.name.tied).fontWeight(.medium).lineLimit(compact ? 3 : 2)
        .strikethrough(entry.state == .skipped)
        .foregroundStyle(entry.state == .skipped ? Color.subtle : Color.primary)
        .multilineTextAlignment(.leading)
      if let detail {
        HStack(spacing: 4) {
          if let icon { Image(systemName: icon).imageScale(.small).accessibilityHidden(true) }
          Text(detail.tied).lineLimit(2).multilineTextAlignment(.leading)
        }.font(.caption).foregroundStyle(entry.state == .overdue ? Color.coral : Color.subtle)
      }
    }.padding(.vertical, 6)
  }

  private var amount: some View {
    Text(entry.amount.signedUSD).fontWeight(.semibold)
      .strikethrough(entry.state == .skipped)
      .foregroundStyle(
        entry.state == .skipped
          ? Color.subtle : entry.amount > 0 ? Color.inkAccent : Color.primary
      ).lineLimit(1).minimumScaleFactor(0.7)
  }

  private var balance: some View {
    Group {
      if entry.counts {
        Text(entry.balance.usd).foregroundStyle(entry.balance < 0 ? Color.coral : Color.subtle)
      } else {
        Text("Not counted").foregroundStyle(Color.subtle)
      }
    }.lineLimit(1).minimumScaleFactor(0.7)
  }

  @ViewBuilder private var trailing: some View {
    if !nested && !entry.parts.isEmpty {
      let parts = entry.parts.contains { !$0.parts.isEmpty } ? "weeks" : "days"
      Button(expanded ? "Hide \(parts)" : "Show \(parts)", systemImage: "chevron.down") { act(.expand) }
        .labelStyle(.iconOnly).buttonStyle(.plain).rotationEffect(.degrees(expanded ? 180 : 0))
        .foregroundStyle(Color.inkAccent)
        .frame(width: Self.menuWidth, height: 44).contentShape(Rectangle())
        .help(expanded ? "Hide \(parts)" : "Show \(parts)")
    } else if entry.state == .skipped {
      Button("Restore \(entry.name)", systemImage: "arrow.uturn.backward") { act(.restore) }
        .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(Color.inkAccent)
        .frame(width: Self.menuWidth, height: 44).contentShape(Rectangle()).help("Restore")
    } else if !actions.isEmpty {
      Menu {
        if opens { Button(openTitle) { act(.open) } }
        ForEach(actions, id: \.title) { item in Button(item.title) { act(item.action) } }
      } label: {
        Image(systemName: "ellipsis").foregroundStyle(Color.subtle)
          .frame(width: Self.menuWidth, height: 44).contentShape(Rectangle())
      }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .accessibilityLabel("Options for \(entry.name)").help("Options")
    }
  }

  private var opens: Bool { entry.source != .none && !nested }

  private var openTitle: String {
    switch entry.source {
    case .planned: "Edit planned purchase"
    case .transfer: "Change what-if"
    case .person: "Open tab"
    case .payback: "Edit payment"
    case .paying: "See why it’s held"
    case .cards: "Card payments"
    case .bank: "Details"
    default: entry.amount > 0 ? "Edit income" : "Edit bill"
    }
  }

  private var actions: [(title: String, action: Action)] {
    switch (entry.source, entry.state) {
    case (.schedule, .skipped): [("Restore", .restore)]
    case (.schedule, .cleared): [("Mark as not cleared", .undoClear), ("Skip this one", .skip)]
    case (.schedule, .expected), (.schedule, .overdue):
      // A linked balance won't change, so say what this does there.
      [
        (
          linked
            ? "Already in my bank" : entry.amount > 0 ? "Mark as received" : "Mark as paid",
          .clear
        ), ("Skip this one", .skip),
      ]
    case (.cleared, _): [("Mark as not cleared", .undoClear)]
    case (.planned, _) where entry.amount < 0: [("Record purchase", .record)]
    case (.transfer, .simulated): [("Undo what-if", .undoClear)]
    case (.paying, _): [("Paid from somewhere else", .elsewhere)]
    default: []
    }
  }

  private var icon: String? {
    switch entry.state {
    case .posted, .cleared: "checkmark"
    case .overdue: "exclamationmark.circle"
    case .skipped: "arrow.right.to.line"
    case .simulated: "wand.and.stars"
    default: nil
    }
  }

  private var detail: String? {
    guard entry.isEveryday else { return entry.state == .posted ? "Posted" : entry.note }
    if nested { return entry.from.map { "From \($0.brief)" } }
    let dates = entry.from.map { "\($0.brief)–\(entry.date.formatted(.dateTime.day()))" }
    return (entry.source == .rate ? "Estimate" : "Your daily amount") + (dates.map { " · \($0)" } ?? "")
  }

  private var when: String { entry.date.formatted(.dateTime.weekday(.wide).month().day()) }

  private var spoken: String {
    let balance = entry.counts ? "Balance \(entry.balance.usd)" : "Not counted"
    return [when, entry.name, entry.amount.signedUSD, detail, balance].compactMap { $0 }
      .joined(separator: ", ")
  }
}

// The list, grouped by month with the balance at the end of each.
struct RegisterList: View {
  let register: Register
  let months: [Register.Month]
  let filtered: Bool
  let earlier: Bool
  let marked: String?
  let linked: Bool
  // When the bank's balance is from, once it's old.
  var stale: Date?
  @Binding var expanded: Set<String>
  let showEarlier: () -> Void
  let act: (RegisterRow.Action, LedgerEntry) -> Void
  @Environment(\.compactCanvas) private var compact
  @Environment(\.narrowCanvas) private var narrow
  @Environment(\.dynamicTypeSize) private var type

  // Very large text stacks what normally sits side by side.
  private func across(_ alignment: VerticalAlignment) -> AnyLayout {
    type.stacksRows(compact, narrow: narrow)
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
      : AnyLayout(HStackLayout(alignment: alignment, spacing: 8))
  }
  private var edge: CGFloat { type.stacksRows(compact, narrow: narrow) ? 0 : RegisterRow.menuWidth }

  var body: some View {
    LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
      if !filtered && !earlier && register.hiddenPast > 0 {
        Button(action: showEarlier) {
          Label(
            "Show earlier · \(plural(register.hiddenPast, "entry", "entries"))",
            systemImage: "chevron.up"
          ).font(.callout.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(Color.inkAccent)
      }
      ForEach(months) { month in
        Section {
          rows(month)
        } header: {
          header(month)
        }
      }
    }.scrollTargetLayout()
  }

  private func header(_ month: Register.Month) -> some View {
    let whole = cal.dateInterval(of: .month, for: month.id)!.end.plus(-1) == month.closing.date
    let line = across(.firstTextBaseline)
    return line {
      Text(month.id.formatted(.dateTime.month(.wide).year())).font(.editorial(20))
      if !type.stacksRows(compact, narrow: narrow) { Spacer(minLength: 0) }
      HStack(spacing: 8) {
        Text(whole ? "Ends at" : "On \(month.closing.date.brief)").foregroundStyle(Color.subtle)
        Text(month.closing.balance.usd).fontWeight(.semibold).monospacedDigit()
          .foregroundStyle(month.closing.balance < 0 ? Color.coral : Color.primary)
      }.font(.callout)
    }.lineLimit(1).minimumScaleFactor(0.75).padding(.vertical, 10).padding(.trailing, edge)
      .frame(maxWidth: .infinity, alignment: .leading).background(Color.panel)
      .overlay(alignment: .bottom) { Divider() }
      .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
  }

  @ViewBuilder private func rows(_ month: Register.Month) -> some View {
    let dates = month.rows.map { row -> Date? in
      if case .entry(let entry) = row { return entry.date }
      return nil
    }
    ForEach(Array(month.rows.enumerated()), id: \.element.id) { index, row in
      switch row {
      case .opening: opening
      case .today: today
      case .entry(let entry):
        VStack(spacing: 0) {
          RegisterRow(
            entry: entry, showsDate: index == 0 || dates[index - 1] != entry.date,
            expanded: expanded.contains(entry.id), marked: marked == entry.id, linked: linked
          ) { act($0, entry) }
          if expanded.contains(entry.id) {
            ForEach(entry.parts) { part in
              RegisterRow(entry: part, nested: true) { _ in }.background(Color.rail.opacity(0.55))
            }
          }
          Divider()
        }
      }
    }
  }

  // Where the past meets the forecast.
  private var today: some View {
    let line = across(.center)
    return line {
      HStack(spacing: 8) {
        Image(systemName: "sun.max.fill").accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 1) {
          HStack(spacing: 8) {
            Text("Today").fontWeight(.bold)
            Text(register.today.brief)
          }
          // A phone has no room for this beside the date and the amount.
          if compact, let stale {
            Text("Balance as of \(stale.brief)").font(.caption).foregroundStyle(Color.subtle)
          }
        }
      }
      if !type.stacksRows(compact, narrow: narrow) { Spacer(minLength: 0) }
      if !compact {
        Text(stale.map { "In checking as of \($0.brief)" } ?? "In checking now")
          .foregroundStyle(Color.subtle)
      }
      Text(register.current.usd).fontWeight(.bold).monospacedDigit()
        .foregroundStyle(register.current < 0 ? Color.coral : Color.deep)
    }.lineLimit(1).minimumScaleFactor(0.75).padding(.leading, 12).padding(.trailing, edge)
      .padding(.vertical, type.stacksRows(compact, narrow: narrow) ? 8 : 0)
      .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
      .foregroundStyle(Color.deep).background(Color.tide, in: RoundedRectangle(cornerRadius: 10))
      .overlay {
        RoundedRectangle(cornerRadius: 10)
          .strokeBorder(Color.inkAccent, lineWidth: marked == "today" ? 2 : 0)
      }
      .padding(.vertical, 6)
      .accessibilityElement(children: .combine)
      .accessibilityLabel(
        "Today, \(register.today.brief). In checking \(stale.map { "as of \($0.brief)" } ?? "now"), \(register.current.usd)")
  }

  private var opening: some View {
    let line = across(.center)
    return line {
      VStack(alignment: .leading, spacing: 3) {
        Text(register.fromBank ? "Your bank’s history starts here" : "Starting balance")
          .fontWeight(.medium)
        Text(register.start.formatted(date: .long, time: .omitted)).font(.caption)
          .foregroundStyle(Color.subtle)
      }
      if !type.stacksRows(compact, narrow: narrow) { Spacer(minLength: 0) }
      Text(register.opening.usd).monospacedDigit().foregroundStyle(Color.subtle)
    }.padding(.vertical, 8).padding(.trailing, edge)
      .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
      .background(marked == "opening" ? Color.tide : .clear)
      .overlay(alignment: .bottom) { Divider() }.accessibilityElement(children: .combine)
  }
}

// Round choices with a full-size target, for the look-ahead and the filters.
struct ChoiceRow<Value: Hashable>: View {
  let choices: [(value: Value, title: String, spoken: String)]
  @Binding var selection: Value
  var fills = false
  @Environment(\.dynamicTypeSize) private var type
  // Room for a choice such as Day by day, which grows with the text.
  @ScaledMetric(relativeTo: .callout) private var words = 84

  var body: some View {
    if type.isAccessibilitySize {
      // Wrap instead of shortening the words. The look-ahead choices are short.
      let least = choices.allSatisfy { $0.title.count < 4 } ? 88 : max(136, words)
      LazyVGrid(columns: [GridItem(.adaptive(minimum: least), spacing: 8)], spacing: 8) {
        choice(wide: true, padding: 8)
      }
    } else {
      ViewThatFits(in: .horizontal) {
        if fills {
          EvenRow(spacing: 6) { choice(wide: true, padding: 4) }
        } else {
          HStack(spacing: 8) { choice(wide: false, padding: 14) }
        }
        Wrap { choice(wide: false, padding: 14) }
      }
    }
  }

  private func choice(wide: Bool, padding: CGFloat) -> some View {
    ForEach(choices, id: \.value) { choice in
      let on = selection == choice.value
      Button { selection = choice.value } label: {
        Text(choice.title).font(.callout.weight(on ? .semibold : .medium)).lineLimit(1)
          .minimumScaleFactor(0.9).foregroundStyle(on ? Color.paper : Color.primary)
          .padding(.horizontal, padding).padding(.vertical, 4)
          .frame(minWidth: 40, maxWidth: wide ? .infinity : nil, minHeight: 32)
          .background(on ? Color.inkAccent : Color.rail, in: Capsule())
          #if os(iOS)
            .frame(minHeight: 44)
          #endif
          .contentShape(Rectangle())
      }.buttonStyle(.plain).accessibilityLabel(choice.spoken)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
  }
}

// Money in and out, month by month.
struct RegisterMonths: View {
  let register: Register
  @Environment(\.compactCanvas) private var compact

  var body: some View {
    let rows = register.summaries
    let whole = rows.filter(\.whole)
    VStack(alignment: .leading, spacing: 14) {
      Text("Month by month").font(.editorial(25)).accessibilityAddTraits(.isHeader)
      if !whole.isEmpty {
        let average = whole.reduce(0) { $0 + $1.net } / whole.count
        Label(
          average < 0
            ? "In a full month, checking drops by about \((-average).wholeUSD)."
            : "In a full month, checking grows by about \(average.wholeUSD).",
          systemImage: average < 0 ? "arrow.down.right" : "arrow.up.right"
        ).foregroundStyle(average < 0 ? Color.coral : Color.inkAccent).font(.headline)
          .fixedSize(horizontal: false, vertical: true)
      }
      if compact {
        ForEach(rows) { month in
          Divider()
          VStack(alignment: .leading, spacing: 8) {
            title(month)
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
              GridRow {
                figure("In", month.income)
                figure("Out", -month.spent)
              }
              GridRow {
                figure("Net", month.net, signed: true)
                figure("Lowest", month.lowest)
              }
            }
            HStack {
              Text("Ends at")
              Spacer()
              amount(month.end).fontWeight(.semibold)
            }
          }.accessibilityElement(children: .combine)
        }
      } else {
        Grid(alignment: .trailing, horizontalSpacing: 18, verticalSpacing: 11) {
          GridRow {
            Text("Month").gridColumnAlignment(.leading)
            Text("In")
            Text("Out")
            Text("Net")
            Text("Lowest")
            Text("Ends at")
          }.font(.callout).foregroundStyle(Color.subtle)
          ForEach(rows) { month in
            Divider()
            GridRow {
              title(month).frame(maxWidth: .infinity, alignment: .leading)
              amount(month.income)
              amount(-month.spent)
              amount(month.net, signed: true)
              amount(month.lowest)
              amount(month.end).fontWeight(.semibold)
            }.accessibilityElement(children: .combine)
          }
        }
      }
      Text(
        "Card payments, transfers and money from other people are included. Lowest is the smallest balance at the end of any day."
          + (register.laterFrom.map { " Everyday spending is an estimate from \($0.brief)." } ?? "")
      ).font(.callout).foregroundStyle(Color.subtle)
    }.monospacedDigit().folio()
  }

  private func title(_ month: Register.Summary) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(month.id.formatted(.dateTime.month(.wide).year())).font(.headline)
      if !month.whole {
        Text("\(month.from.brief) – \(month.through.brief)").font(.caption)
          .foregroundStyle(Color.subtle)
      }
    }
  }
  private func amount(_ cents: Int, signed: Bool = false) -> some View {
    Text(signed ? cents.signedUSD : cents.usd).foregroundStyle(cents < 0 && signed ? Color.coral : .primary)
      .lineLimit(1).minimumScaleFactor(0.7)
  }
  private func figure(_ name: String, _ cents: Int, signed: Bool = false) -> some View {
    VStack(alignment: .leading, spacing: 1) {
      Text(name).font(.caption).foregroundStyle(Color.subtle)
      amount(cents, signed: signed)
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}
