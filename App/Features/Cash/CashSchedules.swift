import SwiftUI

// Paychecks, bills and transfers that move checking, each with its total in
// the window and any dates the household chose to skip.
struct CashSchedulesCard: View {
  var wide = false
  @Environment(AppModel.self) private var model
  var body: some View {
    let plan = model.plan
    let income = plan.income
    let bills = plan.bills
    let inTotal = income.reduce(0) { $0 + plan.total($1) }
    let outTotal = bills.reduce(0) { $0 + plan.total($1) }
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader(
        "Income and bills",
        subtitle: "What checking expects through \(plan.end.monthDay). Tap one to change it.",
        icon: "calendar", tone: .sea)
      section("Income", total: inTotal, tone: .kelp, items: income)
      section("Bills and transfers out", total: outTotal, tone: .beak, items: bills)
      FlowRow(spacing: 8) {
        Button("Add income", systemImage: "plus") {
          model.present(.schedule(Schedule(name: "", amount: 1, start: snapshot.plus(1))))
        }
        .buttonStyle(.puffin(.secondary, compact: true, tone: .kelp))
        .accessibilityIdentifier("cash.addIncome")
        Button("Add a bill", systemImage: "plus") {
          model.present(.schedule(Schedule(name: "", amount: -1, start: snapshot.plus(1))))
        }
        .buttonStyle(.puffin(.secondary, compact: true))
        .accessibilityIdentifier("cash.addBill")
      }
    }
    .card()
    .accessibilityIdentifier("cash.schedules")
  }
  @ViewBuilder private func section(_ title: String, total: Int, tone: Tone, items: [Schedule]) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack(alignment: .firstTextBaseline) {
        Overline(title, tone: tone)
        Spacer()
        Money(total, size: .small, tone: tone == .kelp ? .kelp : nil, sign: .always, weight: .semibold)
          .fixedSize()
      }
      .accessibilityElement(children: .combine)
      if items.isEmpty {
        Text("None yet.").font(Typo.note).foregroundStyle(Palette.ink2).padding(.vertical, 6)
      } else if wide {
        LazyVGrid(
          columns: [GridItem(.flexible(), spacing: Space.l), GridItem(.flexible(), spacing: Space.l)],
          alignment: .leading, spacing: 0
        ) {
          ForEach(items) { item in
            CashScheduleRow(item: item).overlay(alignment: .top) { Hairline().opacity(0.6) }
          }
        }
      } else {
        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
          if index > 0 { Hairline().opacity(0.6) }
          CashScheduleRow(item: item)
        }
      }
    }
  }
}

private struct CashScheduleRow: View {
  let item: Schedule
  @Environment(AppModel.self) private var model
  @Environment(\.deck) private var deck
  var body: some View {
    let plan = model.plan
    let total = plan.total(item)
    let next = plan.next(item)
    let skipped = item.skipped.filter { $0 <= plan.end }.sorted()
    let tone: Tone = item.isIncome ? .kelp : .beak
    HStack(alignment: .center, spacing: Space.m) {
      Button {
        model.present(.schedule(item))
      } label: {
        HStack(alignment: .center, spacing: Space.m) {
          IconTile(item.isIncome ? "arrow.down" : "arrow.up", tone: item.active ? tone : .neutral, size: deck == .desk ? 32 : 38)
          VStack(alignment: .leading, spacing: 3) {
            Text(item.name).font(.body.weight(.medium)).foregroundStyle(Palette.ink)
              .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            Text(detail(next)).font(Typo.small).foregroundStyle(Palette.ink2)
              .fixedSize(horizontal: false, vertical: true)
            if !skipped.isEmpty {
              FlowRow(spacing: 4, lineSpacing: 4) {
                ForEach(skipped, id: \.self) { date in
                  Chip("\(date.monthDay) skipped", icon: "calendar.badge.minus", tone: .sun, style: .dashed)
                }
              }
            }
          }
          Spacer(minLength: 4)
          Money(total, size: .body, tone: item.isIncome ? .kelp : nil, sign: .always, weight: .semibold)
            .fixedSize()
        }
        .opacity(item.active ? 1 : 0.55)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityElement(children: .combine)
      .accessibilityLabel(label(total, next, skipped))
      .accessibilityHint("Opens the schedule")
      .accessibilityIdentifier("cash.schedule.\(item.name)")
      Toggle("Include \(item.name)", isOn: active)
        .labelsHidden().toggleStyle(.switch).tint(Tone.sea.fill)
        #if os(macOS)
          .controlSize(.small)
        #endif
        .accessibilityIdentifier("cash.schedule.\(item.name).toggle")
    }
    .padding(.vertical, 8)
  }
  private func detail(_ next: Date?) -> String {
    if !item.active { return "Off · not in the forecast" }
    var parts = [item.frequency == .once ? "Once" : item.frequency.rawValue]
    if let next { parts.append(item.frequency == .once ? next.monthDay : "next \(next.monthDay)") } else { parts.append("nothing left in the window") }
    return parts.joined(separator: " · ")
  }
  private func label(_ total: Int, _ next: Date?, _ skipped: [Date]) -> String {
    var text = "\(item.name), \(item.isIncome ? "income" : "bill"), \(item.frequency.rawValue)"
    if !item.active { text += ", off" }
    if let next { text += ", next \(next.monthDay)" }
    text += ", \(abs(total).usd) \(item.isIncome ? "in" : "out") through the window"
    if !skipped.isEmpty { text += ", skipped " + skipped.map(\.monthDay).joined(separator: ", ") }
    return text
  }
  private var active: Binding<Bool> {
    let id = item.id
    let name = item.name
    return Binding(
      get: { model.plan.schedules.first { $0.id == id }?.active ?? false },
      set: { on in
        model.act(
          on ? "\(name) is back on" : "\(name) switched off",
          on ? "Checking expects it again." : "It stays out of the forecast until you switch it back on.",
          tone: on ? .sea : .neutral, icon: on ? "play.circle.fill" : "pause.circle.fill"
        ) {
          if let i = $0.schedules.firstIndex(where: { $0.id == id }) { $0.schedules[i].active = on }
        }
      })
  }
}
