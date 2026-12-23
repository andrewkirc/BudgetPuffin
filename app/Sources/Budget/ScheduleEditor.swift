// SPDX-License-Identifier: MPL-2.0
import SwiftUI

// A form with its own footer. It says what's missing whenever Save is off.
private struct ScheduleSheet<Content: View>: View {
  let title: String
  var detail: String?
  var action = "Save"
  var problem: String?
  // Nil when there's nothing to edit, so the sheet only closes.
  let save: (() -> Void)?
  @ViewBuilder let content: () -> Content
  @Environment(\.dismiss) private var dismiss
  @Environment(\.dynamicTypeSize) private var type

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      VStack(alignment: .leading, spacing: 4) {
        Text(title).font(.editorial(27)).accessibilityAddTraits(.isHeader)
        if let detail { Text(detail).foregroundStyle(Color.subtle) }
      }.padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 12)
      Form {
        content()
        // Very large text needs the room, so the buttons scroll with the form.
        if type.isAccessibilitySize {
          Section {
            reason
            if let save { saveButton(save) }
            cancelButton
          }
        }
      }.formStyle(.grouped).scrollDismissesKeyboard(.interactively)
      if !type.isAccessibilitySize {
        VStack(alignment: .leading, spacing: 10) {
          reason
          HStack {
            if save == nil { Spacer() }
            cancelButton
            if let save {
              Spacer()
              saveButton(save)
            }
          }.controlSize(.large)
        }.padding(18)
      }
    }.interactiveDismissDisabled()  // A stray swipe never discards an edit.
      .tint(Color.inkAccent)
      #if os(macOS)
        .frame(width: 520, height: 640)
      #endif
  }

  @ViewBuilder private var reason: some View {
    if let problem {
      Label(problem, systemImage: "info.circle").font(.callout).foregroundStyle(Color.subtle)
        .fixedSize(horizontal: false, vertical: true)
    }
  }
  private var cancelButton: some View {
    Button(save == nil ? "Done" : "Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
  }
  private func saveButton(_ save: @escaping () -> Void) -> some View {
    Button(action, action: save).keyboardShortcut(.defaultAction)
      .buttonStyle(.borderedProminent).disabled(problem != nil)
  }
}

// MARK: - Bill or income

struct ScheduleEditor: View {
  @Binding var model: Plan
  @Binding var notice: String
  let original: CashSchedule
  let existing: Bool
  @Environment(\.dismiss) private var dismiss
  @State private var income: Bool
  @State private var name: String
  @State private var amount: String
  @State private var date: Date
  // The day of the month the series aims for. It can be later than a short month allows.
  @State private var day: Int
  @State private var otherDay: Int
  @State private var frequency: Frequency
  @State private var beforeWeekend: Bool
  @State private var ends: Bool
  @State private var last: Date
  @State private var paid: Bool?
  @State private var changing: Occurrence?
  // Carries the savings account this pays into.
  @State private var saving: CashSchedule?
  @State private var confirming = false
  @FocusState private var nameFocused: Bool
  // The payment this edit starts from. Nil once every payment is settled.
  private let next: Date?
  private let earliest: Date
  // This series is over, and saving starts it again.
  private let over: Bool
  // The part that takes over later, after an earlier "This and later".
  private let after: CashSchedule?

  init(model: Binding<Plan>, notice: Binding<String>, schedule: CashSchedule, income: Bool = false)
  {
    _model = model
    _notice = notice
    let plan = model.wrappedValue
    let current = plan.schedules.first { $0.id == schedule.id }
    let schedule = current ?? schedule
    original = schedule
    existing = current != nil
    let open = current.map { plan.open($0, plan.paymentStatus).map(\.original) } ?? []
    next = open.min()
    // A one-time payment keeps its date. A series that's over offers a fresh start.
    after = plan.follower(of: schedule.id)
    over = existing && open.isEmpty && schedule.rule.frequency != .once
    let start = next ?? (over ? plan.today.plus(1) : schedule.rule.start)
    let rule = existing && !over ? schedule.rule.starting(on: start) : schedule.rule
    let days = rule.landingDays
    let own = cal.component(.day, from: start)
    // On twice a month, `day` is the one the next date lands on.
    let day =
      over ? own : rule.frequency == .twice
        ? days.min { abs($0 - own) < abs($1 - own) } ?? own : days[0]
    _saving = State(initialValue: schedule)
    _income = State(initialValue: existing ? schedule.rule.amount > 0 : income)
    _name = State(initialValue: schedule.rule.name)
    _amount = State(initialValue: raw(abs(schedule.rule.amount)))
    _date = State(initialValue: start)
    _day = State(initialValue: day)
    _otherDay = State(
      initialValue: rule.frequency == .twice
        ? days.first { $0 != day } ?? Rule.partner(of: day) : Rule.partner(of: day))
    _frequency = State(
      initialValue: !existing && income ? .biweekly : schedule.rule.frequency)
    _beforeWeekend = State(initialValue: schedule.beforeWeekend ?? false)
    let end = over ? nil : schedule.rule.lastDate(today: plan.today, limit: plan.limit)
    _ends = State(initialValue: end != nil && schedule.rule.frequency != .once)
    _last = State(
      initialValue: end ?? min(plan.limit, cal.date(byAdding: .year, value: 1, to: start)!))
    // An overdue payment is expected to be unpaid. Ask about any other past date.
    _paid = State(initialValue: existing ? false : nil)
    // Earlier payments are settled. A new date can't land among them.
    let floor = min(plan.periodStart, start)
    let fixed = existing ? plan.lastFixed(schedule, before: over ? nil : start) : nil
    earliest = min(start, max(floor, fixed?.plus(1) ?? floor))
  }

  // MARK: Draft

  private var cents: Int? { parse(amount) }
  private var latest: Date { max(date, after?.rule.start.plus(-1) ?? model.limit) }
  private var cleanName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
  private var settledOnce: Bool { existing && next == nil && original.rule.frequency == .once }
  private var pastDue: Bool { date < cal.startOfDay(for: model.today) && !settledOnce }
  private var lands: Bool { frequency.months != nil || frequency == .twice }
  private var lastOfMonth: Bool { cal.component(.day, from: date.plus(1)) == 1 }

  private var draft: CashSchedule {
    // Take the saved copy, since a single payment can be changed from here.
    var schedule = model.schedules.first { $0.id == original.id } ?? original
    schedule.rule.name = cleanName
    schedule.rule.amount = (cents ?? 0) * (income ? 1 : -1)
    schedule.rule.start = date
    schedule.rule.frequency = frequency
    let own = cal.component(.day, from: date)
    schedule.rule.monthDays =
      frequency == .twice
      ? [day, otherDay].sorted() : frequency.months != nil && day != own ? [day] : nil
    let stops = ends && frequency != .once
    schedule.rule.until = stops ? last : Rule.never
    schedule.rule.ends = stops
    schedule.beforeWeekend = lands && beforeWeekend ? true : nil
    schedule.saveTo = income ? nil : saving?.saveTo
    if income || schedule.saveTo != nil { schedule.saveToBank = nil }
    return schedule
  }

  // The budget as it would be after Save, for an honest preview.
  private var preview: (plan: Plan, schedule: CashSchedule)? {
    var plan = model
    let id = plan.saveSchedule(draft)
    return plan.schedules.first { $0.id == id }.map { (plan, $0) }
  }

  private var duplicate: Bool {
    model.schedules.contains {
      $0.id != original.id && $0.rule.name.caseInsensitiveCompare(cleanName) == .orderedSame
        && $0.rule.start == date && $0.rule.frequency == frequency
        && ($0.rule.amount > 0) == income
    }
  }

  private var problem: String? {
    if cleanName.isEmpty { return "Add a name to save." }
    guard let cents else { return "Add an amount to save." }
    if cents <= 0 { return "Add an amount above zero to save." }
    if frequency == .twice && day == otherDay { return "Choose two different days." }
    if ends && frequency != .once && last < date {
      return "Choose a last date on or after \(date.brief)."
    }
    if duplicate { return "You already have \(cleanName) on this date." }
    if pastDue && paid == nil {
      return income ? "Tell us if you already received it." : "Tell us if it’s already paid."
    }
    return nil
  }

  var body: some View {
    ScheduleSheet(
      title: existing ? (income ? "Edit income" : "Edit bill") : income ? "Add income" : "Add a bill",
      action: existing ? "Save" : income ? "Add income" : "Add bill", problem: problem, save: save
    ) {
      details
      timing
      if pastDue { alreadyPaid }
      if existing {
        if let preview, frequency != .once, next != nil { upcoming(preview.plan, preview.schedule) }
        removal
      }
    }
    .onAppear { if !existing { nameFocused = true } }
    // Skipping or paying the next one from here moves the series on to the one after.
    .onChange(of: next) { _, date in if let date { follow(date) } }
    .sheet(item: $changing) { item in
      // Changing later payments replaces what this form is showing.
      OccurrenceEditor(
        model: $model, notice: $notice, id: item.schedule, original: item.original,
        onSeriesChange: { dismiss() })
    }
  }

  private var details: some View {
    Section {
      Picker("Type", selection: $income) {
        Text("Bill").tag(false)
        Text("Income").tag(true)
      }.pickerStyle(.segmented).labelsHidden()
      LabeledContent("Name") {
        TextField("Name", text: $name, prompt: Text(income ? "Paycheck" : "Rent"))
          .labelsHidden().multilineTextAlignment(.trailing).focused($nameFocused)
      }
      MoneyField(income ? "Take-home pay" : "Amount", text: $amount, allowsZero: false)
      SaveIntoPicker(schedule: $saving, plan: model, income: income)
    } footer: {
      if existing && model.schedules.first(where: { $0.id == original.id })?.rule.active == false {
        Text("This is paused, so it isn’t in your forecast. Turn it on in Schedules.")
      } else if !existing {
        Text(income ? "Money that arrives in checking." : "Paid from checking.")
      }
    }
  }

  private var timing: some View {
    Section {
      DatePicker(
        frequency == .once ? (income ? "Arrives" : "Due") : income ? "Next payday" : "Next due",
        selection: Binding(get: { date }, set: choose), in: earliest...latest,
        displayedComponents: .date)
      Picker("Repeats", selection: $frequency) {
        ForEach(Frequency.allCases, id: \.self) { Text($0.title).tag($0) }
      }.pickerStyle(.menu)
      if frequency == .twice {
        Picker("Also on the", selection: $otherDay) {
          ForEach(1...31, id: \.self) { Text(ordinalDay($0)).tag($0) }
        }.pickerStyle(.menu)
      }
      // Jan 31 clamps by itself. Feb 28 can't say whether it means the 28th.
      if lands && lastOfMonth && cal.component(.day, from: date) < 31 {
        Toggle(
          "Always the last day of the month",
          isOn: Binding(
            get: { day == 31 }, set: { day = $0 ? 31 : cal.component(.day, from: date) })
        ).toggleStyle(.row)
      }
      if lands {
        Toggle("Move weekend dates to Friday", isOn: $beforeWeekend).toggleStyle(.row)
      }
      if frequency != .once && after == nil {
        Picker("Ends", selection: $ends) {
          Text("Never").tag(false)
          Text("On a date").tag(true)
        }.pickerStyle(.menu)
        if ends {
          DatePicker(
            "Last date", selection: $last, in: min(date, last)...max(model.limit, last),
            displayedComponents: .date)
        }
      }
    } footer: {
      VStack(alignment: .leading, spacing: 6) {
        Text(draft.sentence).foregroundStyle(Color.primary)
          .accessibilityLabel("Schedule. " + draft.sentence)
        if let after {
          Text(
            "From \(after.rule.start.brief) it’s \(abs(after.rule.amount).usd). Edit that one separately in Schedules."
          )
        } else if over {
          Text("This has ended. Saving starts it again from the date above.")
        } else if let next, next > original.rule.start, frequency != .once {
          Text("Changes start with this payment. Earlier ones stay as they are.")
        }
        if settledOnce {
          Text(
            "Already \(income ? "received" : "paid"). Changing it here corrects the record and never counts it twice."
          )
        }
      }.font(.callout).fixedSize(horizontal: false, vertical: true)
    }
  }

  // A new date decides its own day of the month.
  private func choose(_ value: Date) {
    let value = cal.startOfDay(for: value)
    guard value != date else { return }
    date = value
    day = cal.component(.day, from: value)
    if frequency == .twice && otherDay == day { otherDay = Rule.partner(of: day) }
    last = max(last, value)
    paid = nil
  }

  // The series moved on by itself, so the 31st still means the 31st in a short month.
  private func follow(_ next: Date) {
    let own = cal.component(.day, from: next)
    let length = cal.range(of: .day, in: .month, for: next)!.count
    if frequency == .twice && min(otherDay, length) == own {
      swap(&day, &otherDay)
    } else if min(day, length) != own {
      day = own
    }
    date = next
    last = max(last, next)
  }

  private var alreadyPaid: some View {
    let rows = preview.map { plan, schedule in
      schedule.occurrences(through: model.today.plus(-1)).filter {
        !plan.cleared.contains($0.key) && !plan.skipped.contains($0.key)
      }
    } ?? []
    let dates = rows.map(\.date.brief).joined(separator: ", ")
    return Section {
      let question = income ? "Already received?" : "Already paid?"
      LabeledContent(question) {
        Picker(question, selection: $paid) {
          Text("Yes").tag(Bool?.some(true))
          Text("No").tag(Bool?.some(false))
        }.pickerStyle(.segmented).labelsHidden().fixedSize()
      }
    } header: {
      Text(rows.count > 1 ? "\(dates) have passed" : "\(date.brief) has passed")
    } footer: {
      if let paid {
        Text(
          paid
            ? !model.feed.checkingLinked && rows.contains { $0.date >= model.checkingDate }
              ? "It comes \(income ? "into" : "out of") the balance you entered for \(model.checkingDate.brief)."
              : "It counts in this month’s totals. Your balance stays the same."
            : income
              ? "It stays out of your balance until you mark it received."
              : "We’ll set the money aside until you mark it paid.")
      }
    }
  }

  private func upcoming(_ plan: Plan, _ schedule: CashSchedule) -> some View {
    let first = plan.open(schedule, plan.paymentStatus).map(\.original).min() ?? date
    let rows = schedule.occurrences(through: model.limit).filter { $0.original >= first }.prefix(6)
    // Only a payment that's already saved can be changed on its own.
    let saved = model.schedules.first { $0.id == original.id }
    let known = saved?.occurrences(through: model.limit) ?? []
    let unchanged = rows.allSatisfy(known.contains)
    return Section {
      ForEach(rows) { row in
        let item = unchanged ? row : nil
        Button {
          changing = item
        } label: {
          HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
              Text(row.date.brief)
              if let detail = plan.changeDetail(schedule, row) {
                Text(detail).font(.callout).foregroundStyle(Color.subtle)
              }
            }
            Spacer(minLength: 8)
            Text(abs(row.amount).usd).monospacedDigit()
              .strikethrough(plan.skipped.contains(row.key))
            if item != nil {
              Image(systemName: "chevron.right").font(.caption.bold())
                .foregroundStyle(Color.subtle).accessibilityHidden(true)
            }
          }.multilineTextAlignment(.leading).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(item == nil)
          .accessibilityHint(item == nil ? "" : "Change only this payment")
      }
    } header: {
      Text(income ? "Upcoming paydays" : "Upcoming payments")
    } footer: {
      Text(
        unchanged
          ? "Choose one to change its date or amount, or to skip it."
          : "This is how they’ll look after you save.")
    }
  }

  private var removal: some View {
    let schedule = model.schedules.first { $0.id == original.id } ?? original
    let kept = model.keptPayments(removing: schedule).count
    let marked = model.cashHistory.filter { $0.id.hasPrefix(schedule.id.uuidString) }.count
    let count = max(kept, marked)
    let done = schedule.rule.amount > 0 ? "received" : "paid"
    let leaves =
      next == nil
      ? "" : (schedule.rule.frequency == .once ? "It leaves" : "Upcoming ones leave")
        + " your forecast. "
    return Section {
      Button("Remove \(schedule.rule.name)", role: .destructive) { confirming = true }
        .confirmationDialog(
          "Remove \(schedule.rule.name)?", isPresented: $confirming, titleVisibility: .visible
        ) {
          Button("Remove", role: .destructive) {
            model.removeSchedule(schedule.id)
            notice = "\(schedule.rule.name) removed."
            dismiss()
          }
        } message: {
          Text(
            count > 0
              ? "\(leaves)\(count == 1 ? "The one" : "The \(count)") already \(done) \(count == 1 ? "stays" : "stay") in your totals."
              : "\(leaves)Nothing is marked \(done), so your totals don’t lose a past payment."
          )
        }
    }
  }

  private func save() {
    guard problem == nil else { return }
    let saved = draft
    var plan = model
    let id = plan.saveSchedule(saved)
    if pastDue && paid == true { plan.settlePast(id) }
    model = plan
    let upcoming = plan.schedules.first { $0.id == id }.flatMap {
      plan.open($0, plan.paymentStatus).min { $0.date < $1.date }
    }
    notice = "\(saved.rule.name) saved."
      + (upcoming.map { " Next \(income ? "payday" : "due") \($0.date.brief)." } ?? "")
    dismiss()
  }
}

// MARK: - One payment

struct OccurrenceEditor: View {
  @Binding var model: Plan
  @Binding var notice: String
  let id: UUID
  let original: Date
  let onSeriesChange: () -> Void
  @Environment(\.dismiss) private var dismiss
  @State private var amount: String
  @State private var date: Date
  @State private var note: String
  @State private var choosing = false

  init(
    model: Binding<Plan>, notice: Binding<String>, id: UUID, original: Date,
    onSeriesChange: @escaping () -> Void = {}
  ) {
    _model = model
    _notice = notice
    self.id = id
    self.original = original
    self.onSeriesChange = onSeriesChange
    let item = model.wrappedValue.schedules.first { $0.id == id }?.occurrence(on: original)
    _amount = State(initialValue: raw(abs(item?.amount ?? 0)))
    _date = State(initialValue: item?.date ?? original)
    _note = State(initialValue: item?.note ?? "")
  }

  private var schedule: CashSchedule? { model.schedules.first { $0.id == id } }

  var body: some View {
    if let schedule {
      let item = schedule.occurrence(on: original)
      let paid = model.cleared.contains(item.key)
      let skipped = model.skipped.contains(item.key) || schedule.exceptions.contains(original)
      ScheduleSheet(
        title: item.name,
        detail: "\(item.amount > 0 ? "Payday" : "Due") \(item.date.brief) · \(schedule.summary)",
        problem: paid || skipped ? nil : problem(item),
        save: paid || skipped
          ? nil : { if hasLater(schedule) && moves(item) { choosing = true } else { saveOne(item) } }
      ) {
        if paid || skipped {
          settled(schedule, item, paid: paid)
        } else {
          fields(item)
          actions(schedule, item)
        }
      }
      .confirmationDialog(
        "Change which \(item.amount > 0 ? "paydays" : "payments")?", isPresented: $choosing,
        titleVisibility: .visible
      ) {
        Button("Only this one") { saveOne(item) }
        Button("This and later") { saveLater(item) }
      } message: {
        Text("Earlier ones stay as they are.")
      }
    }
  }

  // MARK: Pieces

  private func fields(_ item: Occurrence) -> some View {
    Section {
      MoneyField("Amount", text: $amount, allowsZero: false)
      DatePicker(
        item.amount > 0 ? "Arrives" : "Due",
        selection: Binding(get: { date }, set: { date = cal.startOfDay(for: $0) }),
        in: min(model.today, item.date)...max(model.limit, item.date), displayedComponents: .date)
      TextField("Note", text: $note, prompt: Text("Note (optional)"), axis: .vertical)
        .lineLimit(1...4)
    } footer: {
      if let schedule, let detail = model.changeDetail(schedule, item, note: false) {
        Text(detail + ".")
      }
    }
  }

  private func actions(_ schedule: CashSchedule, _ item: Occurrence) -> some View {
    let income = item.amount > 0
    let ready = (parse(amount) ?? 0) > 0
    return Section {
      Button(income ? "Mark as received" : "Mark as paid", systemImage: "checkmark.circle") {
        // Keep an amount typed just before this.
        if changed(item) { apply(item) }
        guard let latest = model.schedules.first(where: { $0.id == id }) else { return }
        // A one-time payment takes its new date with it.
        let due = latest.rule.frequency == .once ? latest.rule.start : original
        model.clearCash(latest, date: due)
        finish("\(item.name) marked \(income ? "received" : "paid").")
      }.disabled(!ready)
      Button("Skip this one", systemImage: "forward.end") {
        model.skipCash(schedule, date: original)
        finish("\(item.name) skipped on \(item.date.brief).")
      }
      if schedule.edit(on: original) != nil {
        Button("Put back to \(abs(schedule.rule.amount).usd) on \(schedule.usualDate(original).brief)",
          systemImage: "arrow.uturn.backward"
        ) {
          model.restoreOccurrence(id, on: original)
          finish("\(item.name) put back.")
        }
      }
    } footer: {
      Text(
        model.feed.checkingLinked
          ? "Your bank usually marks this for you. Skipping leaves it out of your forecast."
          : income
            ? "Marking it received adds it to checking today. Skipping leaves it out of your forecast."
            : "Marking it paid takes it from checking today. Skipping leaves it out of your forecast.")
    }
  }

  @ViewBuilder
  private func settled(_ schedule: CashSchedule, _ item: Occurrence, paid: Bool) -> some View {
    let matched = model.feed.checkingMatches.values.contains { $0.key == item.key }
    let done = item.amount > 0 ? "received" : "paid"
    Section {
      let entry = model.cashHistory.first { $0.id == item.key }
      LabeledContent("Amount", value: abs(entry?.amount ?? item.amount).usd).monospacedDigit()
      if let entry { LabeledContent("Marked \(done)", value: entry.date.brief) }
      if let note = item.note { LabeledContent("Note", value: note) }
      if !paid {
        Button("Bring it back", systemImage: "arrow.uturn.backward") {
          model.skipped.remove(item.key)
          if let i = model.schedules.firstIndex(where: { $0.id == id }) {
            model.schedules[i].exceptions.remove(original)
          }
          finish("\(item.name) is back on \(item.date.brief).")
        }
      } else if !matched {
        Button("Mark as not \(done)", systemImage: "arrow.uturn.backward") {
          model.undoCash(item.key)
          finish("\(item.name) is expected again.")
        }
      }
    } header: {
      Label(
        paid ? done.capitalized : "Skipped",
        systemImage: paid ? "checkmark.circle.fill" : "forward.end.circle"
      ).foregroundStyle(paid ? Color.inkAccent : Color.subtle)
    } footer: {
      if matched {
        Text("Matched to a bank entry. To change it, undo the match in Activity.")
      } else {
        Text(paid ? "Undo this first if you need to change it." : "It isn’t in your forecast.")
      }
    }
  }

  // MARK: Saving

  private func signed(_ item: Occurrence) -> Int {
    abs(parse(amount) ?? 0) * (item.amount < 0 ? -1 : 1)
  }
  private func moves(_ item: Occurrence) -> Bool {
    signed(item) != item.amount || date != item.date
  }
  private func changed(_ item: Occurrence) -> Bool {
    moves(item) || note.trimmingCharacters(in: .whitespacesAndNewlines) != (item.note ?? "")
  }
  private func problem(_ item: Occurrence) -> String? {
    guard let cents = parse(amount) else { return "Add an amount to save." }
    if cents <= 0 { return "Add an amount above zero, or skip this one." }
    return changed(item) ? nil : "Change the amount, date or note to save."
  }
  private func hasLater(_ schedule: CashSchedule) -> Bool {
    schedule.rule.frequency != .once
      && schedule.rule.first(after: original).map { $0 <= schedule.rule.until } == true
  }
  private func apply(_ item: Occurrence) {
    model.changeOccurrence(id, on: original, date: date, amount: signed(item), note: note)
  }
  private func saveOne(_ item: Occurrence) {
    apply(item)
    finish("\(item.name) changed for \(date.brief) only.")
  }
  private func saveLater(_ item: Occurrence) {
    model.changeLater(
      id, from: original, date: date == item.date ? nil : date,
      amount: signed(item) == item.amount ? nil : signed(item), note: note)
    finish("\(item.name) changed from \(date.brief) on.")
    onSeriesChange()
  }
  private func finish(_ message: String) {
    notice = message
    dismiss()
  }
}
