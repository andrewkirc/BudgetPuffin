import SwiftUI

// MARK: Settlement calendar

// Every due date across the household as a row of jars. Paid money fills from
// the bottom in green, what is left sits above it in each person's color.
struct SharedCalendar: View {
  @Environment(AppModel.self) private var model
  @Environment(\.deck) private var deck
  private struct Slot: Identifiable {
    let date: Date
    var amount = 0
    var paid = 0
    var left: [(Member, Int)] = []
    var moved = false
    var id: Date { date }
    var owed: Int { amount - paid }
  }
  var body: some View {
    let plan = model.plan
    let slots = makeSlots(plan)
    let top = max(1, slots.map(\.amount).max() ?? 1)
    let barHeight: CGFloat = deck == .phone ? 92 : 118
    VStack(alignment: .leading, spacing: Space.s) {
      HStack {
        Overline("Settlement calendar", tone: .sea)
        Spacer()
        legend
      }
      if slots.isEmpty {
        Text("No dates yet. A shared charge creates the first one on January 21.")
          .font(Typo.note).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
          .padding(.vertical, Space.m)
      } else {
        HStack(alignment: .bottom, spacing: deck == .phone ? 6 : 10) {
          ForEach(slots) { slot in
            column(slot, top: top, barHeight: barHeight, next: slot.date == plan.nextDue?.date)
          }
        }
        .frame(maxWidth: .infinity)
        Text("Payments fill the oldest date first. Anything unpaid rolls forward to a later 21st. It never disappears.")
          .font(Typo.small).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
      }
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Settlement calendar")
    .accessibilityValue(
      slots.isEmpty
        ? "No dates yet"
        : slots.map { "\($0.date.monthDay), \($0.owed.usd) left of \($0.amount.usd)" }.joined(separator: ". "))
  }
  private var legend: some View {
    HStack(spacing: 10) {
      key(Tone.kelp.fill, "Paid")
      key(Tone.sea.fill, "Owed")
    }
    .font(.caption).foregroundStyle(Palette.ink2).accessibilityHidden(true)
  }
  private func key(_ color: Color, _ text: String) -> some View {
    HStack(spacing: 4) {
      RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 9, height: 9)
      Text(text)
    }
  }
  private func makeSlots(_ plan: Plan) -> [Slot] {
    var byDate = [Date: Slot]()
    for member in plan.members.dropFirst() {
      for bucket in plan.buckets(for: member.id) {
        var slot = byDate[bucket.date] ?? Slot(date: bucket.date)
        slot.amount += bucket.amount
        slot.paid += bucket.paid
        if bucket.left > 0 { slot.left.append((member, bucket.left)) }
        slot.moved = slot.moved || bucket.moved
        byDate[bucket.date] = slot
      }
    }
    return byDate.values.sorted { $0.date < $1.date }
  }
  private func column(_ slot: Slot, top: Int, barHeight: CGFloat, next: Bool) -> some View {
    let scale = (barHeight - 6) / CGFloat(top)
    let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
    return VStack(spacing: 5) {
      Text(slot.owed > 0 ? slot.owed.compact : "Paid")
        .font(.system(.caption, design: .rounded).weight(.bold)).monospacedDigit()
        .foregroundStyle(slot.owed > 0 ? (next ? Tone.beak.ink : Palette.ink) : Tone.kelp.ink)
        .lineLimit(1).minimumScaleFactor(0.6)
      ZStack(alignment: .bottom) {
        shape.fill(Palette.well).frame(height: barHeight)
        VStack(spacing: 1.5) {
          ForEach(Array(slot.left.enumerated()), id: \.offset) { _, part in
            Rectangle().fill(part.0.tone.fill.opacity(part.0.id == 1 ? 1 : 0.9))
              .frame(height: max(3, CGFloat(part.1) * scale))
          }
          if slot.paid > 0 {
            Rectangle().fill(Tone.kelp.fill).frame(height: max(4, CGFloat(slot.paid) * scale))
          }
        }
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        .padding(3)
      }
      .overlay(shape.strokeBorder(next ? Tone.beak.fill : Palette.line, lineWidth: next ? 1.5 : 1))
      HStack(spacing: 2) {
        if slot.moved {
          Image(systemName: "arrow.turn.down.right").font(.system(size: 8, weight: .bold))
            .foregroundStyle(Tone.sun.ink)
        }
        Text(slot.date.monthDay).font(.caption2.weight(next ? .bold : .medium))
          .foregroundStyle(next ? Tone.beak.ink : Palette.ink2).lineLimit(1).minimumScaleFactor(0.7)
      }
    }
    .frame(maxWidth: 96)
  }
}

// MARK: One member's tab

struct SharedMemberCard: View {
  let member: Member
  @Environment(AppModel.self) private var model
  @Environment(\.deck) private var deck
  @State private var editing: String?
  @State private var draftDate = snapshot
  var body: some View {
    let plan = model.plan
    let buckets = plan.buckets(for: member.id)
    let balance = plan.balance(for: member.id)
    let seat = plan.sharing.seats[member.id]
    let next = buckets.first { $0.left > 0 }?.id
    VStack(alignment: .leading, spacing: Space.m) {
      HStack(alignment: .center, spacing: Space.m) {
        Avatar(member, size: deck == .phone ? 44 : 48)
        VStack(alignment: .leading, spacing: 2) {
          Text("\(member.name)’s tab").font(Typo.serif(.title3, .bold)).foregroundStyle(Palette.ink)
            .lineLimit(2)
          if let seat {
            HStack(spacing: 4) {
              Image(systemName: seat.joined ? "checkmark.icloud" : "icloud.slash")
                .font(.caption2.weight(.bold)).foregroundStyle(seat.joined ? Tone.kelp.ink : Palette.ink3)
              Text(seat.account).lineLimit(1).truncationMode(.middle)
            }
            .font(Typo.small).foregroundStyle(Palette.ink2)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(seat.account), \(seat.joined ? "joined" : "not joined yet")")
          }
        }
        Spacer(minLength: Space.s)
        VStack(alignment: .trailing, spacing: 1) {
          Overline(balance > 0 ? "Owes you" : buckets.isEmpty ? "Nothing yet" : "Settled", tone: balance > 0 ? .sea : .kelp)
          Money(balance, size: .title, tone: balance > 0 ? nil : .kelp, weight: .bold)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("shared.balance.\(member.id)")
      }
      if buckets.isEmpty {
        HStack(alignment: .top, spacing: Space.s) {
          Image(systemName: "leaf").foregroundStyle(Tone.kelp.ink).accessibilityHidden(true)
          Text("Nothing owed yet. When a charge includes \(member.name), their share lands on the January 21 settlement.")
            .font(Typo.note).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
        }
        .well()
      } else {
        VStack(spacing: 0) {
          ForEach(Array(buckets.enumerated()), id: \.element.id) { index, bucket in
            if index > 0 { Perforation().padding(.vertical, 2) }
            SharedBucketRow(
              bucket: bucket, member: member, isNext: bucket.id == next, editing: $editing,
              draftDate: $draftDate)
          }
        }
      }
      FlowRow(spacing: 8, lineSpacing: 8) {
        if balance > 0 {
          Button("Record a payment", systemImage: "tray.and.arrow.down.fill") {
            model.present(.settle(member.id))
          }
          .buttonStyle(.puffin(.primary, compact: true))
          .accessibilityIdentifier("shared.settle.\(member.id)")
        }
        Button("See what \(member.name) sees", systemImage: "eye") {
          model.present(.memberView(member.id))
        }
        .buttonStyle(.puffin(.secondary, compact: true))
        .accessibilityIdentifier("shared.memberView.\(member.id)")
      }
    }
    .card()
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("shared.member.\(member.id)")
  }
}

// One dated part of a tab: what was owed, what came in, what is left.
private struct SharedBucketRow: View {
  let bucket: Bucket
  let member: Member
  let isNext: Bool
  @Binding var editing: String?
  @Binding var draftDate: Date
  @Environment(AppModel.self) private var model
  @Environment(\.deck) private var deck
  var body: some View {
    let plan = model.plan
    let carried = carryTarget(plan)
    VStack(alignment: .leading, spacing: Space.s) {
      HStack(alignment: .top, spacing: Space.s) {
        HStack(alignment: .top, spacing: Space.m) {
        dateTile
        VStack(alignment: .leading, spacing: 4) {
          Text(bucket.sharedTitle).font(.system(.body, design: .rounded).weight(.semibold))
            .foregroundStyle(Palette.ink).fixedSize(horizontal: false, vertical: true)
          Text(composition).font(Typo.small).foregroundStyle(Palette.ink2)
            .fixedSize(horizontal: false, vertical: true)
          if isNext || bucket.moved || (bucket.paid > 0 && bucket.left > 0) {
            FlowRow(spacing: 5, lineSpacing: 5) {
              if isNext { Chip("Next due · \(bucket.date.away)", icon: "bell.fill", tone: .beak) }
              if bucket.moved {
                Chip(
                  bucket.date > bucket.due ? "Carried from \(bucket.due.monthDay)" : "Moved from \(bucket.due.monthDay)",
                  icon: "arrow.turn.down.right", tone: .sun, style: .dashed)
              }
              if bucket.paid > 0 && bucket.left > 0 {
                Chip("Paid \(bucket.paid.usd)", icon: "circle.lefthalf.filled", tone: .kelp)
              }
            }
          }
          if bucket.paid > 0 { progress }
        }
        Spacer(minLength: 4)
        VStack(alignment: .trailing, spacing: 4) {
          if bucket.left == 0 {
            Stamp("Paid", tone: .kelp)
          } else {
            Money(bucket.left, size: .title, tone: isNext ? .beak : nil, weight: .bold).fixedSize()
            if bucket.paid > 0 {
              Text("of \(bucket.amount.usd)").font(Typo.small).foregroundStyle(Palette.ink2).fixedSize()
            }
          }
        }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
        menu(carried: carried)
      }
      if editing == bucket.id { dateEditor }
    }
    .padding(.vertical, Space.s)
    .animation(.snappy, value: editing)
    .accessibilityIdentifier("shared.bucket.\(bucket.id)")
  }

  private var composition: String {
    var parts = [String]()
    if bucket.opening != 0 { parts.append("Sample opening \(bucket.opening.usd)") }
    if bucket.added != 0 { parts.append("new shares \(bucket.added.usd)") }
    if parts.isEmpty { return "Due \(bucket.date.sharedDay)" }
    let first = parts.joined(separator: " + ")
    return first.prefix(1).uppercased() + first.dropFirst()
  }

  private var accessibilityText: String {
    var text = "\(bucket.sharedTitle), due \(bucket.date.long). \(composition)."
    if bucket.paid > 0 { text += " Paid \(bucket.paid.usd)." }
    text += bucket.left > 0 ? " \(bucket.left.usd) left." : " Paid in full."
    if bucket.moved { text += " Moved from \(bucket.due.monthDay)." }
    return text
  }

  private var dateTile: some View {
    let tone: Tone = bucket.left == 0 ? .kelp : bucket.moved ? .sun : isNext ? .beak : .sea
    return VStack(spacing: 0) {
      Text(bucket.date.formatted(.dateTime.month(.abbreviated)).uppercased())
        .font(.system(size: 9, weight: .heavy, design: .rounded)).foregroundStyle(tone.onFill)
        .frame(maxWidth: .infinity).padding(.vertical, 2).background(tone.fill)
      Text(bucket.date.formatted(.dateTime.day()))
        .font(.system(.title3, design: .rounded).weight(.bold)).foregroundStyle(Palette.ink)
        .frame(maxWidth: .infinity).padding(.vertical, 3)
    }
    .frame(width: 44).background(Palette.raised)
    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Palette.line))
    .accessibilityHidden(true)
  }

  private var progress: some View {
    GeometryReader { geo in
      HStack(spacing: 2) {
        Capsule().fill(Tone.kelp.fill)
          .frame(width: max(4, geo.size.width * CGFloat(bucket.paid) / CGFloat(max(1, bucket.amount))))
        if bucket.left > 0 { Capsule().fill(member.tone.fill.opacity(0.35)) }
      }
    }
    .frame(height: 6).frame(maxWidth: 220).accessibilityHidden(true)
  }

  // Where "Carry to next month" would move this date, if anywhere.
  private func carryTarget(_ plan: Plan) -> Date? {
    guard bucket.left > 0 else { return nil }
    var copy = plan
    copy.carry(bucket)
    let moved = copy.buckets(for: bucket.member).first { $0.id == bucket.id }?.date
    return moved == bucket.date ? nil : moved
  }

  private func menu(carried: Date?) -> some View {
    Menu {
      if bucket.left > 0 {
        Button("Record a payment", systemImage: "tray.and.arrow.down") {
          model.present(.settle(bucket.member))
        }
      }
      if let carried {
        Button("Carry to \(carried.monthDay)", systemImage: "arrow.turn.down.right") {
          model.act(
            "Carried to \(carried.monthDay)",
            "\(bucket.left.usd) rolls forward. It is still owed, and cash flow now expects it then.",
            tone: .sea, icon: "arrow.turn.down.right"
          ) { $0.carry(bucket) }
        }
      }
      Button("Change due date…", systemImage: "calendar") {
        draftDate = bucket.date
        editing = bucket.id
      }
      if bucket.moved {
        Button("Reset to \(bucket.due.monthDay)", systemImage: "arrow.uturn.backward") {
          model.act(
            "Due date reset to \(bucket.due.monthDay)", "Cash flow expects \(bucket.left.usd) on the original date.",
            tone: .neutral, icon: "calendar.circle.fill"
          ) { $0.setDue(bucket, to: nil) }
        }
      }
    } label: {
      let side: CGFloat = deck == .desk ? 28 : 44
      Image(systemName: "ellipsis").font(.system(.subheadline, weight: .bold))
        .foregroundStyle(Palette.ink2).frame(width: side, height: side)
        .background(Circle().fill(Palette.raised))
        .overlay(Circle().strokeBorder(Palette.line))
        .contentShape(Circle())
    }
    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
    .accessibilityLabel("Options for \(bucket.sharedTitle)")
    .accessibilityIdentifier("shared.bucket.\(bucket.id).menu")
  }

  private var dateEditor: some View {
    VStack(alignment: .leading, spacing: Space.s) {
      DateRow("New due date", date: $draftDate)
      Text("Cash flow will expect \(bucket.left.usd) on the new date. The amount stays owed.")
        .font(Typo.small).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
      HStack(spacing: 8) {
        Button("Save date") {
          let date = draftDate
          editing = nil
          model.act(
            "Due date moved to \(date.monthDay)", "Cash flow now expects \(bucket.left.usd) then.",
            tone: .sea, icon: "calendar.circle.fill"
          ) { $0.setDue(bucket, to: date) }
        }
        .buttonStyle(.puffin(.primary, compact: true)).disabled(cal.isDate(draftDate, inSameDayAs: bucket.date))
        .accessibilityIdentifier("shared.bucket.saveDate")
        Button("Cancel") { editing = nil }.buttonStyle(.puffin(.quiet, compact: true))
      }
    }
    .well(.sun)
    .transition(.opacity.combined(with: .move(edge: .top)))
  }
}
