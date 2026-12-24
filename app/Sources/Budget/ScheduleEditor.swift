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
      PaperForm {
        content()
        // Very large text needs the room, so the buttons scroll with the form.
        if type.isAccessibilitySize {
          Section {
            reason
            if let save { saveButton(save) }
            cancelButton
          }
        }
      }.scrollDismissesKeyboard(.interactively)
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
    Button(save == nil ? "Done" : "Cancel") { dismiss() }.roomToTap().keyboardShortcut(.cancelAction)
  }
  private func saveButton(_ save: @escaping () -> Void) -> some View {
    Button(action, action: save).keyboardShortcut(.defaultAction)
      .buttonStyle(.primary).disabled(problem != nil)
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
  // New bills and income can already have come around this period.
  @State private var countsEarlier = true
  @State private var changing: Occurrence?
  // Carries the savings account this pays into.
  @State private var saving: CashSchedule?
  @State private var replaced = false
  @State private var cache = PreviewCache()
  @State private var confirming = false
  @FocusState private var nameFocused: Bool
  // The payment this edit starts from. Nil once every payment is settled.
  private let next: Date?
  private let status: PaymentStatus
  // The first dates that don't land on another part of this series.
  private let limits: (earliest: Date?, latest: Date?)
  private let floor: Date
  // This series is over, and saving starts it again.
  private let over: Bool
  // A one-time payment someone left out of the forecast.
  private let skippedOnce: Bool
  // The part that takes over later, after an earlier "This and later".
  private let after: CashSchedule?
  // How many payments stay in the totals if this is removed.
  private let kept: Int

  init(model: Binding<Plan>, notice: Binding<String>, schedule: CashSchedule, income: Bool = false)
  {
    _model = model
    _notice = notice
    let plan = model.wrappedValue
    let current = plan.schedules.first { $0.id == schedule.id }
    let schedule = current ?? schedule
    original = schedule
    existing = current != nil
    let once = schedule.rule.frequency == .once
    let status = current == nil ? PaymentStatus() : plan.paymentStatus
    self.status = status
    let next = current.flatMap { plan.open($0, status).map(\.original).min() }
    self.next = next
    after = plan.follower(of: schedule.id)
    kept = existing ? plan.keptPayments(removing: schedule, status).count : 0
    over = existing && next == nil && !once
    skippedOnce = existing && once
      && (plan.skipped.contains(schedule.key(schedule.rule.start))
        || schedule.exceptions.contains(schedule.rule.start))
    let split = next ?? (once ? schedule.rule.start : nil)
    let limits =
      existing ? plan.startLimits(for: schedule, from: split, status) : (earliest: nil, latest: nil)
    self.limits = limits
    // A one-time payment keeps its date. A series that's over offers a fresh start.
    let tomorrow = plan.today.plus(1)
    let start = next ?? (over ? max(tomorrow, limits.earliest ?? tomorrow) : schedule.rule.start)
    floor = min(plan.periodStart, start)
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
  }

  // MARK: Draft

  private var cents: Int? { parse(amount) }
  private var earliest: Date { max(floor, limits.earliest ?? floor) }
  private var latest: Date { limits.latest ?? max(date, model.limit) }
  private var cleanName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
  // Someone marked this one-time payment, or the bank shows it.
  private var settledOnce: Bool {
    let key = original.key(original.rule.start)
    return existing && original.rule.frequency == .once && !skippedOnce
      && (model.cleared.contains(key) || status.settled.contains(key))
  }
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
    // Once a year, only Feb 29 needs a day of its own.
    let aims = frequency == .yearly ? day == 29 : frequency.months != nil
    schedule.rule.monthDays =
      frequency == .twice ? [day, otherDay].sorted() : aims && day != own ? [day] : nil
    let stops = ends && frequency != .once
    schedule.rule.until = stops ? last : Rule.never
    schedule.rule.ends = stops
    schedule.beforeWeekend = lands && beforeWeekend ? true : nil
    schedule.saveTo = income ? nil : saving?.saveTo
    if income || schedule.saveTo != nil { schedule.saveToBank = nil }
    return schedule
  }

  // The budget as it would be after Save, for an honest preview.
  private struct Preview {
    let plan: Plan
    let schedule: CashSchedule
    let status: PaymentStatus
    let open: [Occurrence]
    // Payments this edit puts before today that nobody has accounted for.
    let past: [Occurrence]
  }
  private final class PreviewCache {
    var key: PreviewKey?
    var value: Preview?
  }
  private func preview(_ draft: CashSchedule) -> Preview? {
    let key = PreviewKey(draft, in: model, status)
    if cache.key != key {
      cache.value = makePreview(draft)
      cache.key = key
    }
    return cache.value
  }
  private func makePreview(_ draft: CashSchedule) -> Preview? {
    var plan = model
    guard let id = plan.saveSchedule(draft, status: status),
      let schedule = plan.schedules.first(where: { $0.id == id })
    else { return nil }
    let status = plan.paymentStatus
    return Preview(
      plan: plan, schedule: schedule, status: status, open: plan.open(schedule, status),
      past: plan.unsettledPast(schedule, since: draft.rule.start, status))
  }

  // The dates that will really be left to pay after Save.
  private func sentence(_ draft: CashSchedule, _ preview: Preview?) -> String {
    guard let preview, frequency != .once else { return (preview?.schedule ?? draft).sentence }
    let settled = paid == true ? preview.past : []
    return preview.schedule.sentence(
      next: preview.open.filter { !settled.contains($0) }.map(\.date))
  }

  private var duplicate: Bool {
    model.schedules.contains {
      $0.id != original.id && $0.alone != true
        && $0.rule.name.caseInsensitiveCompare(cleanName) == .orderedSame
        && $0.rule.start == date && $0.rule.frequency == frequency
        && ($0.rule.amount > 0) == income
    }
  }

  private func problem(_ preview: Preview?) -> String? {
    if let after, earliest > latest {
      return "\(after.rule.name) already goes on from \(after.rule.start.brief). Edit that one."
    }
    if cleanName.isEmpty { return "Add a name to save." }
    guard let cents else { return "Add an amount to save." }
    if cents <= 0 { return "Add an amount above zero to save." }
    if frequency == .twice && day == otherDay { return "Choose two different days." }
    if ends && frequency != .once && last < date {
      return "Choose a last date on or after \(date.brief)."
    }
    if duplicate { return "You already have \(cleanName) on this date." }
    guard let preview else {
      let split = next ?? (original.rule.frequency == .once ? original.rule.start : nil)
      return model.conflict(for: original, from: split, on: date, status)
        ?? "\(cleanName) is already \(income ? "received" : "paid") on one of these dates. Choose another."
    }
    if !preview.past.isEmpty && paid == nil {
      return income ? "Tell us if you already received it." : "Tell us if it’s already paid."
    }
    return nil
  }

  var body: some View {
    let draft = draft
    let preview = preview(draft)
    let problem = problem(preview)
    return ScheduleSheet(
      title: existing ? (income ? "Edit income" : "Edit bill") : income ? "Add income" : "Add a bill",
      action: existing ? "Save" : income ? "Add income" : "Add bill", problem: problem,
      save: { if problem == nil { save(draft) } }
    ) {
      details
      timing(draft, preview)
      if let preview, !preview.past.isEmpty { alreadyPaid(preview.past) }
      if !existing && !model.earlierDates(draft.rule).isEmpty {
        Section { EarlierPayments(p: model, rule: draft.rule, income: income, counts: $countsEarlier) }
      }
      if existing {
        if let preview, frequency != .once, !preview.open.isEmpty { upcoming(preview) }
        removal
      }
    }
    .onAppear { if !existing { nameFocused = true } }
    // Skipping or paying the next one from here moves the series on to the one after.
    .onChange(of: next) { _, date in if let date { follow(date) } }
    // Changing later payments replaces what this form is showing. Close it only once the
    // sheet above has gone, or the system can drop this one's dismissal.
    .sheet(item: $changing, onDismiss: { if replaced { dismiss() } }) { item in
      OccurrenceEditor(
        model: $model, notice: $notice, id: item.schedule, original: item.original,
        onSeriesChange: { replaced = true }).foldSheet()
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

  private func timing(_ draft: CashSchedule, _ preview: Preview?) -> some View {
    Section {
      DatePicker(
        frequency == .once ? (income ? "Arrives" : "Due") : income ? "Next payday" : "Next due",
        selection: Binding(get: { date }, set: choose),
        in: min(earliest, latest)...max(earliest, latest),
        displayedComponents: .date)
      Picker("Repeats", selection: $frequency) {
        ForEach(Frequency.allCases, id: \.self) { Text($0.title).tag($0) }
      }.pickerStyle(.menu).wholeChoice()
      if frequency == .twice {
        Picker("Also on the", selection: $otherDay) {
          ForEach(1...31, id: \.self) { Text(ordinalDay($0)).tag($0) }
        }.pickerStyle(.menu).wholeChoice()
      }
      // Jan 31 clamps by itself. Feb 28 can't say whether it means the 28th.
      if lands && frequency != .yearly && lastOfMonth && cal.component(.day, from: date) < 31 {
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
        }.pickerStyle(.menu).wholeChoice()
        if ends {
          DatePicker(
            "Last date", selection: $last, in: min(date, last)...max(model.limit, last),
            displayedComponents: .date)
        }
      }
    } footer: {
      VStack(alignment: .leading, spacing: 6) {
        let sentence = sentence(draft, preview)
        Text(sentence).foregroundStyle(Color.primary).accessibilityLabel("Schedule. " + sentence)
        if let after {
          Text(
            "From \(after.rule.start.brief) it’s \(abs(after.rule.amount).usd). Edit that one separately in Schedules."
          )
        } else if over {
          Text("This has ended. Saving starts it again from the date above.")
        } else if let next, next > original.rule.start, frequency != .once {
          Text("Changes start with this payment. Earlier ones stay as they are.")
        }
        if frequency != .once, let preview,
          preview.plan.cleared.union(preview.status.settled)
            .contains(preview.schedule.key(draft.rule.start))
        {
          Text("The one on \(date.brief) is already \(income ? "received" : "paid").")
        }
        if skippedOnce {
          Text("This is skipped. Saving brings it back.")
        } else if settledOnce && frequency == .once {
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

  private func alreadyPaid(_ rows: [Occurrence]) -> some View {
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
      Text("\(dates) \(rows.count > 1 ? "have" : "has") passed")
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

  private func upcoming(_ preview: Preview) -> some View {
    let (plan, schedule) = (preview.plan, preview.schedule)
    let first = preview.open.map(\.original).min() ?? date
    let rows = schedule.occurrences(through: model.limit).filter { $0.original >= first }.prefix(6)
    // Only a payment that's already saved can be changed on its own.
    let saved = model.schedules.first { $0.id == original.id }
    let known = saved?.occurrences(through: model.limit) ?? []
    let unchanged = rows.allSatisfy(known.contains)
    return Section {
      ForEach(rows) { row in
        let item = unchanged ? row : nil
        let done = plan.cleared.contains(row.key) || preview.status.settled.contains(row.key)
        let detail = [
          done ? (income ? "Received" : "Paid") : nil, plan.changeDetail(schedule, row),
        ].compactMap { $0 }.joined(separator: " · ")
        Button {
          changing = item
        } label: {
          HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
              Text(row.date.brief)
              if !detail.isEmpty {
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
    let leaves =
      next == nil
      ? nil : (schedule.rule.frequency == .once ? "It leaves" : "Upcoming ones leave")
        + " your forecast."
    let stays =
      kept == 0
      ? nil : kept == 1
        ? "The one already counted stays in your totals."
        : "The \(kept) already counted stay in your totals."
    let effect = [leaves, stays].compactMap { $0 }
    return Section {
      Button("Remove this \(income ? "income" : "bill")", role: .destructive) { confirming = true }
        .oneLine().confirmationDialog(
          "Remove \(schedule.rule.name)?", isPresented: $confirming, titleVisibility: .visible
        ) {
          Button("Remove", role: .destructive) {
            model.removeSchedule(schedule.id)
            notice = "\(schedule.rule.name) removed."
            dismiss()
          }
        } message: {
          Text(effect.isEmpty ? "Your totals don’t change." : effect.joined(separator: " "))
        }
    }
  }

  private func save(_ saved: CashSchedule) {
    var plan = model
    let id: UUID?
    if !existing && countsEarlier && !plan.earlierDates(saved.rule).isEmpty {
      plan.addSchedule(saved, countingEarlier: true)
      id = saved.id
    } else {
      id = plan.saveSchedule(saved)
    }
    guard let id else { return }
    if paid == true { plan.settlePast(id, since: saved.rule.start) }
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
  private let status: PaymentStatus
  @Environment(\.dismiss) private var dismiss
  @State private var amount: String
  @State private var date: Date
  @State private var note: String
  @State private var choosing = false
  @State private var refused = false

  init(
    model: Binding<Plan>, notice: Binding<String>, id: UUID, original: Date,
    onSeriesChange: @escaping () -> Void = {}
  ) {
    _model = model
    _notice = notice
    self.id = id
    self.original = original
    self.onSeriesChange = onSeriesChange
    status = model.wrappedValue.paymentStatus
    let item = model.wrappedValue.schedules.first { $0.id == id }?.occurrence(on: original)
    _amount = State(initialValue: raw(abs(item?.amount ?? 0)))
    _date = State(initialValue: item?.date ?? original)
    _note = State(initialValue: item?.note ?? "")
  }

  private var schedule: CashSchedule? { model.schedules.first { $0.id == id } }

  var body: some View {
    if let schedule {
      let item = schedule.occurrence(on: original)
      let paid = model.cleared.contains(item.key) || status.settled.contains(item.key)
      let skipped = model.skipped.contains(item.key) || schedule.exceptions.contains(original)
      ScheduleSheet(
        title: item.name,
        detail: "\(item.amount > 0 ? "Payday" : "Due") \(item.date.brief) · \(schedule.summary)",
        problem: paid || skipped ? nil : problem(schedule, item),
        save: paid || skipped
          ? nil : { if offersLater(schedule, item) { choosing = true } else { saveOne(item) } }
      ) {
        if paid || skipped {
          settled(schedule, item, paid: paid)
        } else {
          fields(schedule, item)
          actions(schedule, item)
        }
      }
      .confirmationDialog(
        "Change which \(item.amount > 0 ? "paydays" : "payments")?", isPresented: $choosing,
        titleVisibility: .visible
      ) {
        Button("Only this one") { saveOne(item) }
        Button("This and later") { saveLater(schedule, item) }
      } message: {
        Text("Earlier ones stay as they are.")
      }
    }
  }

  // MARK: Pieces

  private func fields(_ schedule: CashSchedule, _ item: Occurrence) -> some View {
    Section {
      MoneyField("Amount", text: $amount, allowsZero: false)
      DatePicker(
        item.amount > 0 ? "Arrives" : "Due",
        selection: Binding(get: { date }, set: { date = cal.startOfDay(for: $0) }),
        in: range(schedule, item), displayedComponents: .date)
      TextField("Note", text: $note, prompt: Text("Note (optional)"), axis: .vertical)
        .lineLimit(1...4)
    } footer: {
      VStack(alignment: .leading, spacing: 6) {
        if let detail = model.changeDetail(schedule, item, note: false) { Text(detail + ".") }
        if moves(item), hasLater(schedule) {
          if weekend(schedule) {
            Text("Only this one will change. Later ones still move from weekends to Friday.")
          } else if !fits(schedule) {
            Text("Only this one will change, because the new date passes another \(item.name) payment.")
          }
        }
      }
    }
  }

  private func actions(_ schedule: CashSchedule, _ item: Occurrence) -> some View {
    let income = item.amount > 0
    let ready = (parse(amount) ?? 0) > 0 && blocked(schedule) == nil
    return Section {
      Button(income ? "Mark as received" : "Mark as paid", systemImage: "checkmark.circle") {
        // Keep an amount typed just before this. A one-time payment takes its new date along.
        guard let target = changed(item) ? apply(item) : item,
          let latest = model.schedules.first(where: { $0.id == target.schedule })
        else { return refused = true }
        model.clearCash(latest, date: target.original)
        finish("\(item.name) marked \(income ? "received" : "paid").")
      }.rowWords().disabled(!ready)
      Button("Skip this one", systemImage: "forward.end") {
        model.skipCash(schedule, date: original)
        finish("\(item.name) skipped on \(item.date.brief).")
      }.rowWords()
      if let edit = schedule.edit(on: original), edit.date != nil || edit.amount != nil {
        Button {
          model.restoreOccurrence(id, on: original)
          finish("\(item.name) put back.")
        } label: {
          LabeledContent {
            Text("\(abs(schedule.rule.amount).usd) on \(schedule.usualDate(original).brief)")
          } label: {
            Label("Put it back", systemImage: "arrow.uturn.backward")
          }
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
    let matched = model.feed.checkingMatches.first { $0.value.key == item.key }?.key
    let found = status.matches.first { $0.schedule == id && $0.date == original }?.row
    let done = item.amount > 0 ? "received" : "paid"
    Section {
      let entry = model.cashHistory.first { $0.id == item.key }
      let row = (matched ?? found).flatMap { model.feed.records[$0]?.transaction }
      LabeledContent("Amount", value: abs(row?.amount ?? entry?.amount ?? item.amount).usd)
        .monospacedDigit()
      if let row { LabeledContent("Bank entry", value: "\(row.title) · \(row.date.brief)") }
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
      } else if matched == nil && model.cleared.contains(item.key) {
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
      if matched != nil {
        Text("Matched to a bank entry. To change it, undo the match in Activity.")
      } else if paid && !model.cleared.contains(item.key) {
        Text("Your bank shows this as \(done), so it can’t be changed.")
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
  // A one-time payment is a whole series, so its date can't land on another part. Any
  // other payment can move freely.
  private func blocked(_ schedule: CashSchedule) -> String? {
    guard schedule.rule.frequency == .once, date != original else { return nil }
    return model.conflict(for: schedule, from: original, on: date, status)
  }
  private func range(_ schedule: CashSchedule, _ item: Occurrence) -> ClosedRange<Date> {
    let open = min(model.today, item.date)...max(model.limit, item.date)
    guard schedule.rule.frequency == .once else { return open }
    let limits = model.startLimits(for: schedule, from: original, status)
    let first = min(item.date, max(open.lowerBound, limits.earliest ?? open.lowerBound))
    return first...max(item.date, min(open.upperBound, limits.latest ?? open.upperBound))
  }
  private func problem(_ schedule: CashSchedule, _ item: Occurrence) -> String? {
    if refused { return "This payment changed in the meantime. Close this and open it again." }
    guard let cents = parse(amount) else { return "Add an amount to save." }
    if cents <= 0 { return "Add an amount above zero, or skip this one." }
    if let blocked = blocked(schedule) { return blocked }
    return changed(item) ? nil : "Change the amount, date or note to save."
  }
  private func hasLater(_ schedule: CashSchedule) -> Bool {
    schedule.rule.frequency != .once
      && schedule.rule.first(after: original).map { $0 <= schedule.rule.until } == true
  }
  // Later payments can only start again after the one before this and ahead of the part
  // that follows.
  private func fits(_ schedule: CashSchedule) -> Bool {
    let limits = model.startLimits(for: schedule, from: original, status)
    return date == schedule.usualDate(original)
      || (date >= limits.earliest ?? date && date <= limits.latest ?? date)
  }
  // The series would move this date straight back to Friday.
  private func weekend(_ schedule: CashSchedule) -> Bool {
    schedule.beforeWeekend == true && date.weekend
  }
  // Going back to what the series says only concerns this one.
  private func offersLater(_ schedule: CashSchedule, _ item: Occurrence) -> Bool {
    let differs = signed(item) != schedule.rule.amount || date != schedule.usualDate(original)
    return moves(item) && differs && hasLater(schedule) && fits(schedule) && !weekend(schedule)
  }
  private func apply(_ item: Occurrence) -> Occurrence? {
    model.changeOccurrence(id, on: original, date: date, amount: signed(item), note: note)
  }
  private func saveOne(_ item: Occurrence) {
    guard apply(item) != nil else { return refused = true }
    finish("\(item.name) changed for \(date.brief) only.")
  }
  // What the form shows becomes the series, even where it only differed this once.
  private func saveLater(_ schedule: CashSchedule, _ item: Occurrence) {
    let saved = model.changeLater(
      id, from: original, date: date == schedule.usualDate(original) ? nil : date,
      amount: signed(item) == schedule.rule.amount ? nil : signed(item), note: note)
    guard saved != nil else { return refused = true }
    onSeriesChange()
    finish("\(item.name) changed from \(date.brief) on.")
  }
  private func finish(_ message: String) {
    notice = message
    dismiss()
  }
}
