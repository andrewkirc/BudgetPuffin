import SwiftUI

// Add or change a paycheck, a bill or a transfer that moves checking. The
// amount is typed as a positive number and stored with its direction.
struct ScheduleEditor: View {
  let schedule: Schedule
  @Environment(AppModel.self) private var model
  @State private var draft: Schedule
  @State private var income: Bool
  @State private var cents: Int
  init(schedule: Schedule) {
    self.schedule = schedule
    _draft = State(initialValue: schedule)
    _income = State(initialValue: schedule.amount > 0)
    // A new item arrives with a one-cent amount that only carries its direction.
    let blank = schedule.name.isEmpty && abs(schedule.amount) <= 1
    _cents = State(initialValue: blank ? 0 : abs(schedule.amount))
  }
  private var existing: Bool { model.plan.schedules.contains { $0.id == schedule.id } }
  private var named: Bool { !draft.name.trimmingCharacters(in: .whitespaces).isEmpty }
  private var ordered: Bool { draft.frequency == .once || draft.start <= draft.until }
  private var saved: Schedule {
    var s = draft
    s.name = s.name.trimmingCharacters(in: .whitespaces)
    s.amount = income ? cents : -cents
    if s.frequency == .once { s.until = horizon }
    return s
  }
  var body: some View {
    let plan = model.plan
    let item = saved
    let total = plan.total(item)
    let count = item.dates(through: plan.end).count
    let tone: Tone = income ? .kelp : .beak
    let skipped = draft.skipped.sorted()
    SheetScaffold(
      existing ? (income ? "Edit income" : "Edit bill") : (income ? "Add income" : "Add a bill"),
      subtitle: "Checking expects it on each date. Cash flow and the forecast update when you save.",
      icon: income ? "arrow.down.circle.fill" : "arrow.up.circle.fill", tone: tone, width: 540,
      primary: SheetAction("Save", enabled: named && cents > 0 && ordered) {
        model.act(
          item.name,
          item.active
            ? "\(count) \(count == 1 ? "date" : "dates") through \(plan.end.monthDay), \(total.usd) in all."
            : "Saved and switched off. Checking does not expect it.",
          tone: .sea, icon: "calendar.badge.checkmark"
        ) { $0.save(item) }
      },
      destructive: existing
        ? SheetAction("Remove") {
          let id = schedule.id
          model.act("Removed \(schedule.name)", "Checking no longer expects it.", tone: .neutral, icon: "trash.circle.fill") {
            $0.schedules.removeAll { $0.id == id }
          }
        } : nil
    ) {
      VStack(alignment: .leading, spacing: 4) {
        HStack(alignment: .firstTextBaseline) {
          VStack(alignment: .leading, spacing: 2) {
            Overline("Through \(plan.end.monthDay)", tone: tone)
            Text(draft.active ? "\(count) \(count == 1 ? "date" : "dates") × \(cents.usd)" : "Switched off")
              .font(Typo.round(.body, .semibold)).monospacedDigit().foregroundStyle(Palette.ink)
          }
          Spacer()
          Money(total, size: .large, tone: income ? .kelp : nil, sign: .always)
            .accessibilityIdentifier("schedule.total")
        }
        Text(income ? "Arrives in checking." : "Leaves checking.").font(Typo.small)
          .foregroundStyle(Palette.ink2)
      }
      .well(tone, padding: Space.m + 2)
      .accessibilityElement(children: .combine)

      TextEntry("Name", text: $draft.name, prompt: income ? "Paycheck" : "Rent, a loan, a utility")
        .accessibilityIdentifier("schedule.name")
      Field("Direction") {
        HStack(spacing: 6) {
          direction("Income", icon: "arrow.down", on: income, tone: .kelp) { income = true }
          direction("Bill", icon: "arrow.up", on: !income, tone: .beak) { income = false }
        }
        .padding(.vertical, 5)
      }
      AmountField("Amount", cents: $cents, hint: "Type a positive amount. The direction sets the sign.")
        .accessibilityIdentifier("schedule.amount")
      ChoiceField(
        "Repeat", selection: $draft.frequency,
        options: Frequency.allCases.map { (value: $0, title: $0.rawValue) })
      DateRow(draft.frequency == .once ? "Date" : "First date", date: $draft.start)
      if draft.frequency != .once {
        DateRow("Last date", date: $draft.until)
        if !ordered {
          Text("The first date must come before the last date.").font(Typo.small)
            .foregroundStyle(Tone.coral.ink)
        }
      }
      ToggleRow(
        "Active", subtitle: draft.active ? "Included in the forecast." : "Left out of the forecast until you switch it on.",
        isOn: $draft.active, tone: .sea)
      if !skipped.isEmpty {
        VStack(alignment: .leading, spacing: Space.s) {
          Overline("Skipped dates", tone: .sun)
          ForEach(skipped, id: \.self) { date in
            HStack {
              Image(systemName: "calendar.badge.minus").foregroundStyle(Tone.sun.ink)
                .accessibilityHidden(true)
              Text(date.long).foregroundStyle(Palette.ink)
              Spacer()
              Button("Restore") {
                withAnimation(.snappy) { _ = draft.skipped.remove(date) }
              }
              .buttonStyle(.puffin(.secondary, compact: true, tone: .sea))
              .accessibilityLabel("Restore \(date.long)")
            }
          }
          Text("A skipped date stays out of checking, such as a month that was prepaid.")
            .font(Typo.small).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
        }
        .well()
      }
    }
    .onChange(of: draft.start) { _, start in
      if draft.until < start { draft.until = start }
    }
    .accessibilityIdentifier("sheet.schedule")
  }

  private func direction(
    _ title: String, icon: String, on: Bool, tone: Tone, action: @escaping () -> Void
  ) -> some View {
    Button(action: { withAnimation(.snappy) { action() } }) {
      HStack(spacing: 5) {
        Image(systemName: icon).font(.caption.weight(.bold))
        Text(title)
      }
      .font(Typo.round(.subheadline))
      .foregroundStyle(on ? tone.onFill : Palette.ink2)
      .frame(maxWidth: .infinity, minHeight: FieldMetrics.height - 12)
      .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(on ? tone.fill : .clear))
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(on ? .isSelected : [])
    .accessibilityIdentifier("schedule.\(title.lowercased())")
  }
}
