// SPDX-License-Identifier: MPL-2.0
import SwiftUI

extension Plan {
  // What is different about one payment, in words. Nil when it follows its series.
  func changeDetail(_ schedule: CashSchedule, _ item: Occurrence, note: Bool = true) -> String? {
    var parts = [String]()
    if skipped.contains(item.key) || schedule.exceptions.contains(item.original) {
      parts.append("Skipped")
    }
    let usual = schedule.usualDate(item.original)
    if item.date != usual { parts.append("Moved from \(usual.brief)") }
    if item.amount != schedule.rule.amount {
      parts.append("\(abs(item.amount).usd) instead of \(abs(schedule.rule.amount).usd)")
    }
    if note, let text = item.note { parts.append(text) }
    return parts.isEmpty ? nil : parts.joined(separator: " · ")
  }
}

// One line of the list, worked out once for the whole page.
private struct ScheduleRow {
  let schedule: CashSchedule
  let next: Occurrence?
  let changes: [(schedule: CashSchedule, item: Occurrence, skipped: Bool)]
  var skip: Occurrence? { changes.first { $0.skipped }?.item }
  var date: Date { next?.date ?? skip?.date ?? .distantFuture }
}

extension Workspace {
  @ViewBuilder var schedules: some View {
    let status = p.paymentStatus
    // Once the earlier part of a series is over, it shows with the part that took over.
    let shown = p.schedules.map { (schedule: $0, next: p.nextOpen($0, status)) }.filter {
      $0.next != nil || ($0.schedule.alone != true && p.follower(of: $0.schedule.id) == nil)
    }
    let listed = Set(shown.map(\.schedule.id))
    let rows = shown.map {
      ScheduleRow(
        schedule: $0.schedule, next: $0.next,
        changes: p.changes(in: $0.schedule, listed: listed, status))
    }.sorted { $0.date < $1.date }
    // A skipped payment keeps its row here, so there's always a way to bring it back.
    let current = rows.filter { $0.next != nil || $0.skip != nil }
    let finished = rows.filter { $0.next == nil && $0.skip == nil }
    scheduleGroup(true, current.filter { $0.schedule.rule.amount > 0 }, listed)
    scheduleGroup(false, current.filter { $0.schedule.rule.amount <= 0 }, listed)
    if !finished.isEmpty || !p.cashHistory.isEmpty {
      // Each row gives up half of this space, so their touch areas meet.
      VStack(alignment: .leading, spacing: 14) {
        if !p.cashHistory.isEmpty { paidHistory }
        if !finished.isEmpty {
          DisclosureGroup {
            VStack(alignment: .leading, spacing: 12) {
              ForEach(finished, id: \.schedule.id) { row in
                Divider()
                scheduleLink(row)
              }
            }.padding(.top, 10)
          } label: {
            Text("Finished (\(finished.count))").oneLine().tappable(.leading)
          }.closeTargetGap(7)
        }
      }.folio()
    }
  }

  private func scheduleGroup(_ income: Bool, _ rows: [ScheduleRow], _ listed: Set<UUID>)
    -> some View
  {
    let total = p.averageMonth(
      income: income, of: rows.filter { $0.next != nil }.map(\.schedule))
    let paused = rows.contains { !$0.schedule.rule.active }
    return VStack(alignment: .leading, spacing: 12) {
      heading(income ? "Income" : "Bills", income ? "Add income" : "Add bill") {
        newSchedule(income: income)
      }
      if rows.isEmpty {
        Text(
          income
            ? "Add your paycheck to see how far your money goes."
            : "Add rent, utilities and other bills you pay from checking."
        ).foregroundStyle(Color.subtle)
      } else {
        VStack(alignment: .leading, spacing: 3) {
          line("Average month", total.usd, true)
          Text(
            "Repeating \(income ? "income" : "bills") only\(paused ? ", without paused ones" : "")."
          ).font(.callout).foregroundStyle(Color.subtle)
        }
      }
      ForEach(rows, id: \.schedule.id) { row in
        Divider()
        scheduleRow(row, listed)
      }
    }.folio()
  }

  private func scheduleRow(_ row: ScheduleRow, _ listed: Set<UUID>) -> some View {
    let schedule = row.schedule
    let starts = p.lineage(of: schedule).dropFirst().contains { listed.contains($0.id) }
    let name = schedule.rule.name
    let stack =
      type.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
    return VStack(alignment: .leading, spacing: 8) {
      stack {
        Toggle(
          "Include \(name)",
          isOn: Binding(
            get: { schedule.rule.active },
            set: { on in
              change("\(name) \(on ? "is back in your forecast" : "paused").") {
                p.setActive(schedule.id, on)
              }
            })
        ).labelsHidden().toggleStyle(.switch)
        scheduleLink(row, starting: starts)
      }
      ForEach(row.changes, id: \.item.key) { part, item, skipped in
        HStack(alignment: .firstTextBaseline, spacing: 10) {
          Image(systemName: skipped ? "forward.end" : "pencil").font(.caption)
            .accessibilityHidden(true)
          Text("\(item.date.brief) · \(p.changeDetail(part, item) ?? "")".tied)
            .fixedSize(horizontal: false, vertical: true)
          Spacer(minLength: 6)
          Button("Restore") {
            change("\(name) restored on \(part.usualDate(item.original).brief).") {
              p.restoreOccurrence(part.id, on: item.original)
            }
          }.buttonStyle(.plain).foregroundStyle(Color.inkAccent).fontWeight(.semibold)
            .frame(minWidth: 44, minHeight: touchHeight).contentShape(Rectangle())
            .accessibilityLabel("Restore \(name) on \(item.date.brief)")
        }.font(.callout).foregroundStyle(Color.subtle)
          .padding(.leading, 12)
      }
    }
  }

  // `starting` means the earlier part of this series still has payments to come.
  private func scheduleLink(_ row: ScheduleRow, starting: Bool = false) -> some View {
    let (schedule, next) = (row.schedule, row.next)
    let rule = schedule.rule
    let last = rule.lastDate(today: p.today, limit: p.limit)
    let lead =
      starting ? "Starts "
      : rule.amount > 0 ? "Next " : rule.frequency == .once ? "Due " : "Next due "
    let when = !rule.active && next != nil ? "Paused" : next.map { lead + $0.date.brief }
    let once = rule.frequency == .once
    let left = once && p.skipped.contains(schedule.key(rule.start))
    let over = next == nil
      ? left || row.skip != nil
        ? "Skipped" : (once ? rule.start : last).map { "Ended \($0.brief)" } : nil
    let ending = next != nil && rule.frequency != .once ? last.map { "Until \($0.brief)" } : nil
    let detail = [
      once ? "One time" : schedule.summary, when ?? over ?? "Finished", ending,
    ].compactMap { $0 }.joined(separator: " · ")
    return Button {
      edit = .schedule(schedule)
    } label: {
      HStack(spacing: 10) {
        VStack(alignment: .leading, spacing: 4) {
          line(rule.name, abs(rule.amount).usd, true)
          Text(detail.tied).font(.callout).foregroundStyle(Color.subtle)
            .fixedSize(horizontal: false, vertical: true)
        }
        Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Color.subtle)
          .accessibilityHidden(true)
      }.multilineTextAlignment(.leading).frame(minHeight: 44).contentShape(Rectangle())
    }.buttonStyle(.plain).opacity(rule.active ? 1 : 0.65)
      .accessibilityHint("Edit \(rule.name)")
  }

  private var paidHistory: some View {
    DisclosureGroup {
      VStack(alignment: .leading, spacing: 10) {
        ForEach(p.cashHistory.reversed()) { entry in
          HStack {
            line(entry.date.brief + " · " + entry.name, entry.amount.signedUSD)
            // The bank reported this one, so its match has to be undone first.
            if !p.feed.checkingMatches.values.contains(where: { $0.key == entry.id }) {
              Button("Undo") { change("\(entry.name) is expected again.") { p.undoCash(entry.id) } }
                .frame(minHeight: touchHeight)
                .accessibilityLabel("Undo \(entry.name) on \(entry.date.brief)")
            }
          }
        }
      }.padding(.top, 10)
    } label: {
      Text("Marked paid or received (\(p.cashHistory.count))").oneLine().tappable(.leading)
    }.closeTargetGap(7)
  }

  private var touchHeight: CGFloat {
    #if os(iOS)
      44
    #else
      28
    #endif
  }
}
