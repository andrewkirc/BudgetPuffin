import SwiftUI

// Every movement in checking with the balance after it. On the Mac it is a
// full-width table. On a phone each entry is a compact two-line row.
struct CashEntriesCard: View {
  let plan: Plan
  let flows: [Flow]
  let view: Outlook
  @Environment(AppModel.self) private var model
  @Environment(\.deck) private var deck
  @Environment(\.pageWidth) private var width
  var body: some View {
    @Bindable var model = model
    let focus = model.focusLow
    let near = { (date: Date) in !focus || cashDays(date, view.low.date) <= 10 }
    let entries = cashEntries(plan, flows).filter { near($0.date) }
    let months = Dictionary(grouping: entries) { cal.date(from: cal.dateComponents([.year, .month], from: $0.date))! }
    let shownFlows = entries.filter { if case .flow = $0 { return true } else { return false } }.count
    let table = deck != .phone && width >= 760
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader(
        "Every entry",
        subtitle: focus
          ? "\(shownFlows) of \(flows.count) entries, within 10 days of the low point on \(view.low.date.monthDay)"
          : "\(flows.count) entries through \(plan.end.monthDay), with the balance after each",
        icon: "list.bullet.rectangle.fill", tone: .sea
      ) {
        if deck != .phone { picker($model.focusLow) }
      }
      if deck == .phone { picker($model.focusLow) }
      CashExplainer(plan: plan)
      if table { CashTableHeader() }
      ForEach(months.keys.sorted(), id: \.self) { month in
        VStack(alignment: .leading, spacing: 0) {
          Text(month.formatted(.dateTime.month(.wide).year()))
            .font(Typo.serif(.headline, .semibold)).foregroundStyle(Palette.ink)
            .padding(.top, Space.s).padding(.bottom, 4).padding(.horizontal, table ? 8 : 0)
            .accessibilityAddTraits(.isHeader)
          ForEach(months[month]!) { entry in
            Hairline().opacity(0.5)
            CashEntryRow(entry: entry, view: view, table: table)
          }
        }
      }
      if entries.isEmpty {
        EmptyState("No entries", message: "Nothing moves in checking in this window.", mood: .sleepy)
      }
    }
    .card()
    .accessibilityIdentifier("cash.entries")
  }
  private func picker(_ binding: Binding<Bool>) -> some View {
    Picker("Show", selection: binding.animation(.snappy)) {
      Text("All entries").tag(false)
      Text("Around the low point").tag(true)
    }
    .pickerStyle(.segmented).labelsHidden().fixedSize()
    .accessibilityIdentifier("cash.entries.mode")
  }
}

// A real entry, or a date the household chose to skip.
enum CashEntry: Identifiable {
  case flow(Flow)
  case skipped(Schedule, Date)
  var id: String {
    switch self {
    case .flow(let f): "flow-\(f.id)"
    case .skipped(let s, let d): "skip-\(s.id)-\(Int(d.timeIntervalSince1970))"
    }
  }
  var date: Date {
    switch self {
    case .flow(let f): f.date
    case .skipped(_, let d): d
    }
  }
}

func cashEntries(_ plan: Plan, _ flows: [Flow]) -> [CashEntry] {
  var rows = flows.map(CashEntry.flow)
  for item in plan.schedules where item.active {
    for date in item.allDates where item.skipped.contains(date) && date <= plan.end && date >= snapshot {
      rows.append(.skipped(item, date))
    }
  }
  // Stable: real entries keep their order, a skipped date sits after its day's entries.
  return rows.enumerated().sorted {
    $0.element.date == $1.element.date ? $0.offset < $1.offset : $0.element.date < $1.element.date
  }.map(\.element)
}

private enum CashColumn {
  static let date: CGFloat = 62
  static let kind: CGFloat = 132
  static let change: CGFloat = 120
  static let balance: CGFloat = 140
  static let action: CGFloat = 92
}

private struct CashTableHeader: View {
  var body: some View {
    HStack(spacing: Space.m) {
      Text("Date").frame(width: CashColumn.date, alignment: .leading)
      Text("Activity").frame(maxWidth: .infinity, alignment: .leading)
      Text("Kind").frame(width: CashColumn.kind, alignment: .leading)
      Text("Change").frame(width: CashColumn.change, alignment: .trailing)
      Text("Balance").frame(width: CashColumn.balance, alignment: .trailing)
      Text("").frame(width: CashColumn.action)
    }
    .font(.system(.caption, design: .rounded).weight(.bold)).foregroundStyle(Palette.ink3)
    .textCase(.uppercase)
    .padding(.horizontal, 8).padding(.vertical, 6)
    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.well))
    .accessibilityHidden(true)
  }
}

private struct CashEntryRow: View {
  let entry: CashEntry
  let view: Outlook
  let table: Bool
  @Environment(AppModel.self) private var model
  var body: some View {
    switch entry {
    case .flow(let flow): flowRow(flow)
    case .skipped(let item, let date): skippedRow(item, date)
    }
  }

  // MARK: Real entries

  @ViewBuilder private func flowRow(_ flow: Flow) -> some View {
    let low = flow.id == view.low.id
    let first = flow.id == view.first?.id
    let tint: Tone? = first ? .coral : low ? (flow.balance < 0 ? .coral : .kelp) : flow.kind == .whatIf ? .sea : nil
    Group {
      if table {
        HStack(spacing: Space.m) {
          Text(flow.date.monthDay).font(Typo.round(.subheadline, .medium)).monospacedDigit()
            .foregroundStyle(Palette.ink2).frame(width: CashColumn.date, alignment: .leading)
          HStack(spacing: Space.s) {
            IconTile(flow.kind.cashIcon, tone: flow.kind.cashTone, size: 28)
            Text(flow.name).foregroundStyle(Palette.ink).lineLimit(1)
            marks(first: first, low: low, flow: flow)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          Text(flow.kind.cashLabel).font(Typo.note).foregroundStyle(Palette.ink2).lineLimit(1)
            .frame(width: CashColumn.kind, alignment: .leading)
          Money(flow.amount, size: .body, tone: flow.amount > 0 ? .kelp : nil, sign: .always).fixedSize()
            .frame(width: CashColumn.change, alignment: .trailing)
          balance(flow.balance).frame(width: CashColumn.balance, alignment: .trailing)
          Group {
            if let id = flow.schedule {
              Button("Skip", systemImage: "calendar.badge.minus") { skip(id, flow.name, flow.date) }
                .buttonStyle(.puffin(.quiet, compact: true, tone: .sun))
                .help("Skip this date")
                .accessibilityLabel("Skip \(flow.name) on \(flow.date.monthDay)")
                .accessibilityIdentifier("cash.skip.\(flow.name).\(flow.date.monthDay)")
            } else {
              Color.clear.frame(height: 1)
            }
          }
          .frame(width: CashColumn.action, alignment: .trailing)
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
      } else {
        HStack(alignment: .center, spacing: Space.m) {
          IconTile(flow.kind.cashIcon, tone: flow.kind.cashTone, size: 34)
          VStack(alignment: .leading, spacing: 2) {
            Text(flow.name).font(.body).foregroundStyle(Palette.ink).lineLimit(2)
              .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 5) {
              Text("\(flow.date.monthDay) · \(flow.kind.cashLabel)").font(Typo.small)
                .foregroundStyle(Palette.ink2).lineLimit(1)
            }
            if first || low || flow.kind == .whatIf { marks(first: first, low: low, flow: flow) }
          }
          Spacer(minLength: 4)
          VStack(alignment: .trailing, spacing: 2) {
            Money(flow.amount, size: .body, tone: flow.amount > 0 ? .kelp : nil, sign: .always, weight: .semibold)
              .fixedSize()
            balance(flow.balance, small: true)
          }
          if let id = flow.schedule {
            Menu {
              Button("Skip this date", systemImage: "calendar.badge.minus") { skip(id, flow.name, flow.date) }
              Button("Edit \(flow.name)", systemImage: "pencil") {
                if let item = model.plan.schedules.first(where: { $0.id == id }) { model.present(.schedule(item)) }
              }
            } label: {
              Image(systemName: "ellipsis.circle").font(.title3).foregroundStyle(Palette.ink2)
                .frame(width: 36, height: 44).contentShape(Rectangle())
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            .accessibilityLabel("Options for \(flow.name) on \(flow.date.monthDay)")
            .accessibilityIdentifier("cash.entry.menu.\(flow.name).\(flow.date.monthDay)")
          } else {
            Color.clear.frame(width: 36, height: 1)
          }
        }
        .padding(.vertical, 8)
      }
    }
    .background {
      if let tint {
        RoundedRectangle(cornerRadius: 10, style: .continuous).fill(tint.wash)
          .padding(.horizontal, table ? 0 : -6)
      }
    }
    .accessibilityElement(children: .combine)
    .accessibilityLabel(label(flow, first: first, low: low))
  }
  @ViewBuilder private func marks(first: Bool, low: Bool, flow: Flow) -> some View {
    HStack(spacing: 4) {
      if first { Chip("First short", icon: "exclamationmark.triangle.fill", tone: .coral, style: .solid) }
      if low && !first { Chip("Low point", icon: "arrow.down.to.line", tone: flow.balance < 0 ? .coral : .kelp) }
      if flow.kind == .whatIf { Chip("Simulated", icon: "wand.and.stars", tone: .sea, style: .outline) }
    }
  }
  private func balance(_ cents: Int, small: Bool = false) -> some View {
    HStack(spacing: 4) {
      if cents < 0 {
        Image(systemName: "exclamationmark.triangle.fill").font(.caption2).foregroundStyle(Tone.coral.ink)
          .accessibilityHidden(true)
      }
      Money(cents, size: small ? .small : .body, tone: cents < 0 ? .coral : nil, weight: .bold).fixedSize()
    }
  }
  private func label(_ flow: Flow, first: Bool, low: Bool) -> String {
    var text = "\(flow.date.monthDay), \(flow.name), \(flow.kind.cashLabel), "
    text += flow.amount < 0 ? "minus \((-flow.amount).usd)" : "plus \(flow.amount.usd)"
    text += ", balance \(flow.balance < 0 ? "minus " : "")\(abs(flow.balance).usd)"
    if first { text += ", first day checking is short" }
    if low && !first { text += ", lowest balance" }
    return text
  }
  private func skip(_ id: UUID, _ name: String, _ date: Date) {
    withAnimation(.snappy) {
      model.act(
        "\(name) · \(date.monthDay) skipped", "Checking no longer expects it on that date. Restore it from the row below or the editor.",
        tone: .sun, icon: "calendar.badge.minus"
      ) { $0.toggleSkip(id, on: date) }
    }
  }

  // MARK: Skipped dates

  private func skippedRow(_ item: Schedule, _ date: Date) -> some View {
    HStack(spacing: Space.m) {
      if table {
        Text(date.monthDay).font(Typo.round(.subheadline, .medium)).monospacedDigit()
          .foregroundStyle(Palette.ink3).frame(width: CashColumn.date, alignment: .leading)
      }
      HStack(spacing: Space.s) {
        IconTile("calendar.badge.minus", tone: .sun, size: table ? 28 : 34)
        VStack(alignment: .leading, spacing: 1) {
          Text(item.name).foregroundStyle(Palette.ink2).strikethrough(color: Palette.ink3).lineLimit(1)
          Text(table ? "Skipped · not counted" : "\(date.monthDay) · skipped, not counted").font(Typo.small)
            .foregroundStyle(Palette.ink3)
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      Money(item.amount, size: table ? .body : .small, sign: .always).fixedSize().foregroundStyle(Palette.ink3)
        .strikethrough().opacity(0.6)
      Button("Restore", systemImage: "arrow.uturn.backward") {
        withAnimation(.snappy) {
          model.act("\(item.name) · \(date.monthDay) restored", "Checking expects it again.", tone: .sea, icon: "calendar.badge.plus") {
            $0.toggleSkip(item.id, on: date)
          }
        }
      }
      .buttonStyle(.puffin(.quiet, compact: true, tone: .sea))
      .frame(width: table ? CashColumn.action + CashColumn.balance + Space.m : nil, alignment: .trailing)
      .accessibilityLabel("Restore \(item.name) on \(date.monthDay)")
      .accessibilityIdentifier("cash.restore.\(item.name).\(date.monthDay)")
    }
    .padding(.horizontal, table ? 8 : 0).padding(.vertical, 6)
    .background(
      RoundedRectangle(cornerRadius: 10, style: .continuous)
        .strokeBorder(Tone.sun.fill.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
    )
    .padding(.vertical, 3)
  }
}

// How the computed rows come about, so the totals can be trusted.
private struct CashExplainer: View {
  let plan: Plan
  @Environment(\.pageWidth) private var width
  var body: some View {
    let (count, total) = plan.cashCardPayments
    let each = count > 0 ? total / count : 0
    let items: [(String, String, String, Tone)] = [
      (
        "creditcard.fill", "Card payment",
        count > 0
          ? "Your \(total.usd) budget is paid across the \(count) 21sts in range, about \(each.usd) each. That way checking feels card spending when the bill is due, not on the day you swipe."
          : "No 21st falls inside the window, so no card payment is drawn.",
        .plum
      ),
      (
        "arrow.triangle.branch", "Shared spending",
        "When a new shared charge comes in, the others' share arrives with their settlement and the same amount leaves on Jan 21 as a card payment. It never creates free cash.",
        .plum
      ),
      (
        "person.2.fill", "Household",
        "What the household owes you arrives on its due date. Partial payments count first, and the rest carries forward.",
        .sea
      ),
    ]
    let columns = width >= 900 ? 3 : 1
    VStack(alignment: .leading, spacing: Space.s) {
      Overline("How the computed rows work")
      LazyVGrid(
        columns: Array(repeating: GridItem(.flexible(), spacing: Space.l, alignment: .top), count: columns),
        alignment: .leading, spacing: Space.m
      ) {
        ForEach(items, id: \.1) { icon, title, text, tone in
          HStack(alignment: .top, spacing: Space.s) {
            Image(systemName: icon).foregroundStyle(tone.ink).frame(width: 20).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
              Text(title).font(Typo.round(.subheadline)).foregroundStyle(Palette.ink)
              Text(text).font(Typo.small).foregroundStyle(Palette.ink2)
                .fixedSize(horizontal: false, vertical: true)
            }
          }
          .accessibilityElement(children: .combine)
        }
      }
    }
    .well()
  }
}
