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

  // Skipped or changed payments that still matter: this period's and later ones. Includes
  // earlier parts of the series, unless they have a row of their own in `listed`.
  func changes(in schedule: CashSchedule, listed: Set<UUID>) -> [(
    schedule: CashSchedule, item: Occurrence
  )] {
    var result = [(schedule: CashSchedule, item: Occurrence)]()
    for part in lineage(of: schedule) where part.id == schedule.id || !listed.contains(part.id) {
      let skips = skipped.contains { $0.hasPrefix(part.id.uuidString) }
      guard part.overrides != nil || !part.exceptions.isEmpty || skips else { continue }
      var whole = part.rule
      whole.active = true
      for original in whole.dates(through: limit) {
        let item = part.occurrence(on: original)
        let left = skipped.contains(item.key) || part.exceptions.contains(original)
        guard item.date >= periodStart, !cleared.contains(item.key),
          left || part.edit(on: original) != nil
        else { continue }
        result.append((part, item))
      }
    }
    return result.sorted { $0.item.date < $1.item.date }
  }
}

extension Workspace {
  @ViewBuilder var schedules: some View {
    let status = p.paymentStatus
    // Once the earlier part of a series is over, it shows with the part that took over.
    let earlier = Set(p.schedules.compactMap(\.continues))
    let rows = p.schedules.map {
      (schedule: $0, next: p.open($0, status).min { $0.date < $1.date })
    }.filter { $0.next != nil || !earlier.contains($0.schedule.id) }
      .sorted { ($0.next?.date ?? .distantFuture) < ($1.next?.date ?? .distantFuture) }
    let listed = Set(rows.map(\.schedule.id))
    let current = rows.filter { $0.next != nil }
    let finished = rows.filter { $0.next == nil }
    scheduleGroup(true, current.filter { $0.schedule.rule.amount > 0 }, listed)
    scheduleGroup(false, current.filter { $0.schedule.rule.amount <= 0 }, listed)
    if !finished.isEmpty || !p.cashHistory.isEmpty {
      VStack(alignment: .leading, spacing: 14) {
        if !p.cashHistory.isEmpty { paidHistory }
        if !finished.isEmpty {
          DisclosureGroup("Finished (\(finished.count))") {
            VStack(alignment: .leading, spacing: 12) {
              ForEach(finished, id: \.schedule.id) { row in
                Divider()
                scheduleLink(row.schedule, nil)
              }
            }.padding(.top, 10)
          }
        }
      }.folio()
    }
  }

  private func scheduleGroup(
    _ income: Bool, _ rows: [(schedule: CashSchedule, next: Occurrence?)], _ listed: Set<UUID>
  ) -> some View {
    // A raise or a new rent replaces the old amount. Count only the one in effect now.
    let counted = rows.map(\.schedule).filter { row in
      row.rule.active && !(row.continues.map(listed.contains) ?? false)
    }
    let total = counted.reduce(0) { $0 + $1.rule.frequency.perMonth(abs($1.rule.amount)) }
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
        scheduleRow(row.schedule, row.next, listed)
      }
    }.folio()
  }

  private func scheduleRow(
    _ schedule: CashSchedule, _ next: Occurrence?, _ listed: Set<UUID>
  ) -> some View {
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
                if let i = p.schedules.firstIndex(where: { $0.id == schedule.id }) {
                  p.schedules[i].rule.active = on
                }
              }
            })
        ).labelsHidden().toggleStyle(.switch)
        scheduleLink(
          schedule, next, starting: schedule.continues.map(listed.contains) ?? false)
      }
      ForEach(p.changes(in: schedule, listed: listed), id: \.item.key) { part, item in
        HStack(alignment: .firstTextBaseline, spacing: 10) {
          Image(
            systemName: p.changeDetail(part, item)?.hasPrefix("Skipped") == true
              ? "forward.end" : "pencil"
          ).font(.caption).accessibilityHidden(true)
          Text("\(item.date.brief) · \(p.changeDetail(part, item) ?? "")")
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
  private func scheduleLink(
    _ schedule: CashSchedule, _ next: Occurrence?, starting: Bool = false
  ) -> some View {
    let rule = schedule.rule
    let last = rule.lastDate(today: p.today, limit: p.limit)
    let lead =
      starting ? "Starts "
      : rule.amount > 0 ? "Next " : rule.frequency == .once ? "Due " : "Next due "
    let when = !rule.active && next != nil ? "Paused" : next.map { lead + $0.date.brief }
    let over = next == nil
      ? (rule.frequency == .once ? rule.start : last).map { "Ended \($0.brief)" } : nil
    let ending = next != nil && rule.frequency != .once ? last.map { "Until \($0.brief)" } : nil
    let detail = [
      rule.frequency == .once ? "One time" : schedule.summary, when ?? over ?? "Finished", ending,
    ].compactMap { $0 }.joined(separator: " · ")
    return Button {
      edit = .schedule(schedule)
    } label: {
      HStack(spacing: 10) {
        VStack(alignment: .leading, spacing: 4) {
          line(rule.name, abs(rule.amount).usd, true)
          Text(detail).font(.callout).foregroundStyle(Color.subtle)
            .fixedSize(horizontal: false, vertical: true)
        }
        Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Color.subtle)
          .accessibilityHidden(true)
      }.multilineTextAlignment(.leading).frame(minHeight: 44).contentShape(Rectangle())
    }.buttonStyle(.plain).opacity(rule.active ? 1 : 0.65)
      .accessibilityHint("Edit \(rule.name)")
  }

  private var paidHistory: some View {
    DisclosureGroup("Marked paid or received (\(p.cashHistory.count))") {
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
    }
  }

  private var touchHeight: CGFloat {
    #if os(iOS)
      44
    #else
      28
    #endif
  }
}
