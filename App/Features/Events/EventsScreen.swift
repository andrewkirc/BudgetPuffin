import SwiftUI

// Trips, the wedding and family days. Each event keeps its own ledger, its own
// people and its own settle-up, apart from daily spending and the household tab.
struct EventsScreen: View {
  @Environment(AppModel.self) private var model
  @Environment(\.deck) private var deck
  var body: some View {
    Page(.shore) {
      PageHeader(
        eyebrow: "Group ledgers", title: "Events", narrative: narrative
      ) {
        if deck == .phone {
          IconButton("plus", label: "New ledger", tone: .beak) { EventsActions.create(model) }
            .accessibilityIdentifier("events.new")
        } else {
          Button {
            EventsActions.create(model)
          } label: {
            Label("New ledger", systemImage: "plus")
          }
          .buttonStyle(.puffin(.primary, compact: true)).accessibilityIdentifier("events.new")
        }
      }
      EventsBody()
    }
    .accessibilityIdentifier("screen.events")
  }
  private var narrative: [Narrative.Part] {
    if let ledger = model.eventsCurrent { return eventsNarrative(ledger) }
    return [.t("No group ledgers yet. Start one for a trip, a wedding or a family day.")]
  }
}

enum EventsActions {
  // A new ledger starts with the household. A solo household gets a guest.
  static func starter(_ model: AppModel) -> Ledger {
    var people = model.plan.members
    if people.count == 1 { people.append(Member(id: 1, name: "Guest")) }
    return Ledger(name: "", kind: .travel, people: people)
  }
  static func create(_ model: AppModel) { model.present(.ledger(starter(model))) }
  static func addEntry(_ model: AppModel, _ ledger: Ledger) {
    model.present(.entry(ledger.id, ledger.newEntry()))
  }
}

// MARK: Layout

private enum EventsLayout {
  case wide  // list, entries and settle up side by side
  case split  // list on the left, the event on the right
  case stack  // one column
}

private struct EventsBody: View {
  @Environment(AppModel.self) private var model
  @Environment(\.deck) private var deck
  @Environment(\.pageWidth) private var width
  private var layout: EventsLayout {
    if deck == .phone { return .stack }
    return width >= 1080 ? .wide : width >= 700 ? .split : .stack
  }
  var body: some View {
    if let ledger = model.eventsCurrent {
      Group {
        switch layout {
        case .wide:
          HStack(alignment: .top, spacing: Space.l) {
            EventsList(vertical: true).frame(width: 276)
            VStack(spacing: Space.l) {
              EventsSummaryCard(ledger: ledger)
              EventsEntriesCard(ledger: ledger)
            }
            .frame(maxWidth: .infinity)
            EventsSettleCard(ledger: ledger).frame(width: 340)
          }
        case .split:
          HStack(alignment: .top, spacing: Space.l) {
            EventsList(vertical: true).frame(width: 280)
            VStack(spacing: Space.l) {
              EventsSummaryCard(ledger: ledger)
              EventsEntriesCard(ledger: ledger)
              EventsSettleCard(ledger: ledger, sideBySide: true)
            }
            .frame(maxWidth: .infinity)
          }
        case .stack:
          VStack(spacing: Space.l) {
            EventsList(vertical: false)
            EventsSummaryCard(ledger: ledger)
            EventsEntriesCard(ledger: ledger)
            EventsSettleCard(ledger: ledger)
          }
        }
      }
      .animation(.snappy, value: ledger.id)
    } else {
      VStack {
        EmptyState(
          "No group ledgers yet",
          message: "Keep a trip, the wedding or a family day in its own ledger, with its own budget and people.",
          mood: .curious, actionTitle: "New ledger"
        ) { EventsActions.create(model) }
      }
      .card(.outline).accessibilityIdentifier("events.empty")
    }
  }
}

// MARK: Event list

// The events as selectable cards. A column on wide screens, a row on a phone.
private struct EventsList: View {
  @Environment(AppModel.self) private var model
  let vertical: Bool
  var body: some View {
    let current = model.eventsCurrent?.id
    if vertical {
      VStack(alignment: .leading, spacing: Space.m) {
        Overline("Your events")
        ForEach(Array(model.ledgers.enumerated()), id: \.element.id) { index, ledger in
          EventTile(ledger: ledger, selected: ledger.id == current, index: index)
        }
        NewLedgerTile()
      }
    } else {
      ScrollViewReader { proxy in
        ScrollView(.horizontal) {
          HStack(alignment: .top, spacing: Space.m) {
            ForEach(Array(model.ledgers.enumerated()), id: \.element.id) { index, ledger in
              EventTile(ledger: ledger, selected: ledger.id == current, index: index)
                .frame(width: 268).id(ledger.id)
            }
          }
        }
        .scrollIndicators(.hidden).scrollClipDisabled()
        .onChange(of: current) { _, id in
          if let id { withAnimation(.snappy) { proxy.scrollTo(id, anchor: .center) } }
        }
      }
      .accessibilityElement(children: .contain).accessibilityLabel("Events")
    }
  }
}

// An empty slot at the end of the list, drawn with a dashed edge.
private struct NewLedgerTile: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    Button {
      EventsActions.create(model)
    } label: {
      HStack(spacing: Space.m) {
        IconTile("plus", tone: .beak, size: 40)
        VStack(alignment: .leading, spacing: 1) {
          Text("New ledger").font(Typo.cardTitle).foregroundStyle(Palette.ink)
          Text("A trip, the wedding or a family day").font(Typo.small).foregroundStyle(Palette.ink2)
            .multilineTextAlignment(.leading)
        }
        Spacer(minLength: 0)
      }
      .padding(Space.m + 2).frame(maxWidth: .infinity, alignment: .leading)
      .overlay(
        RoundedRectangle(cornerRadius: Radius.card - 4, style: .continuous)
          .strokeBorder(Palette.ink3.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
      )
      .contentShape(RoundedRectangle(cornerRadius: Radius.card - 4, style: .continuous))
    }
    .buttonStyle(.plain).accessibilityLabel("New ledger").accessibilityIdentifier("events.newTile")
  }
}

private struct EventTile: View {
  @Environment(AppModel.self) private var model
  let ledger: Ledger
  let selected: Bool
  let index: Int
  var body: some View {
    let tone = ledger.kind.eventsTone
    let shape = RoundedRectangle(cornerRadius: Radius.card - 4, style: .continuous)
    Button {
      model.eventsSelect(ledger.id)
    } label: {
      VStack(alignment: .leading, spacing: Space.m) {
        HStack(alignment: .top, spacing: Space.m) {
          IconTile(ledger.kind.icon, tone: tone, size: 40)
          VStack(alignment: .leading, spacing: 2) {
            Text(ledger.name.isEmpty ? "Untitled event" : ledger.name)
              .font(Typo.cardTitle).foregroundStyle(Palette.ink).lineLimit(2)
              .multilineTextAlignment(.leading)
            Text(ledger.eventsSubtitle).font(Typo.small).foregroundStyle(Palette.ink2)
          }
          Spacer(minLength: 4)
          Image(systemName: selected ? "checkmark.circle.fill" : "circle")
            .font(.title3).foregroundStyle(selected ? tone.ink : Palette.ink3)
            .accessibilityHidden(true)
        }
        HStack(alignment: .bottom) {
          VStack(alignment: .leading, spacing: 1) {
            Money(ledger.spent, size: .title, tone: ledger.eventsOver ? .coral : nil)
            Text(ledger.budget > 0 ? "of \(ledger.budget.usd)" : "no budget set")
              .font(Typo.small).foregroundStyle(Palette.ink2)
          }
          Spacer(minLength: 4)
          AvatarStack(members: ledger.people, size: 28)
        }
        if ledger.budget > 0 { EventsMeter(ledger: ledger, legend: false, height: 7) }
      }
      .padding(Space.m + 2).frame(maxWidth: .infinity, alignment: .leading)
      .background(shape.fill(selected ? Palette.card : Palette.card.opacity(0.7)))
      .overlay(shape.fill(selected ? tone.wash : .clear))
      .overlay(
        shape.strokeBorder(selected ? tone.fill : Palette.line, lineWidth: selected ? 2 : 1)
      )
      .shadow(color: Palette.shadow.opacity(selected ? 0.12 : 0.04), radius: selected ? 14 : 6, y: 5)
      .contentShape(shape)
    }
    .buttonStyle(.plain)
    .scaleEffect(selected ? 1 : 0.985)
    .accessibilityElement(children: .combine)
    .accessibilityLabel(
      "\(ledger.name), \(ledger.eventsSubtitle), spent \(ledger.spent.usd)"
        + (ledger.budget > 0 ? " of \(ledger.budget.usd)" : ""))
    .accessibilityAddTraits(selected ? .isSelected : [])
    .accessibilityHint("Shows this event")
    .accessibilityIdentifier("events.card.\(index)")
  }
}

// MARK: Summary

private struct EventsSummaryCard: View {
  @Environment(AppModel.self) private var model
  @Environment(\.pageWidth) private var width
  let ledger: Ledger
  // Details and Reuse. Side by side and full width when the card is narrow.
  private var actions: some View {
    let narrow = width < 520
    return HStack(spacing: Space.s) {
      Button {
        model.present(.ledger(ledger))
      } label: {
        Label("Details", systemImage: "slider.horizontal.3")
      }
      .buttonStyle(.puffin(.secondary, compact: true, wide: narrow))
      .accessibilityIdentifier("events.details")
      Button {
        model.present(.ledger(ledger.reuse()))
      } label: {
        Label("Reuse", systemImage: "doc.on.doc")
      }
      .buttonStyle(.puffin(.secondary, compact: true, wide: narrow))
      .accessibilityHint("Copies the people, budget and guest count with a clean history")
      .accessibilityIdentifier("events.reuse")
    }
  }
  var body: some View {
    let tone = ledger.kind.eventsTone
    let over = ledger.eventsOver
    let narrow = width < 520
    VStack(alignment: .leading, spacing: Space.l) {
      CardHeader(
        ledger.name.isEmpty ? "Untitled event" : ledger.name, subtitle: ledger.eventsSubtitle,
        icon: ledger.kind.icon, tone: tone
      ) {
        if !narrow { actions }
      }
      if narrow { actions }
      HStack(alignment: .top, spacing: narrow ? 10 : Space.l) {
        StatTile("Spent", cents: ledger.spent, caption: "After refunds", tone: over ? .coral : .beak, size: narrow ? .title : .large)
          .accessibilityIdentifier("events.spent")
        StatTile("Planned", cents: ledger.planned, caption: "Unpaid estimates", tone: ledger.planned > 0 ? .sun : nil, size: narrow ? .title : .large)
          .accessibilityIdentifier("events.planned")
        if ledger.budget > 0 {
          StatTile(
            over ? "Over budget" : "Remaining", cents: abs(ledger.eventsRemaining),
            caption: "Of \(ledger.budget.usd)", tone: over ? .coral : .kelp, size: narrow ? .title : .large
          )
          .accessibilityIdentifier("events.remaining")
        } else {
          StatTile("Remaining", text: "—", caption: "Set a budget in Details")
            .accessibilityIdentifier("events.remaining")
        }
      }
      VStack(alignment: .leading, spacing: Space.s) {
        EventsMeter(ledger: ledger)
        if over {
          Chip("Over by \((-ledger.eventsRemaining).usd) with plans counted", icon: "exclamationmark.triangle.fill", tone: .coral)
        }
      }
      if let guest = ledger.eventsPerGuest {
        LedgerLine("Expected cost per guest · \(ledger.guests) guests", guest, strong: true, tone: .plum)
          .well(.plum).accessibilityIdentifier("events.perGuest")
      }
      if ledger.entries.contains(where: { $0.included && ($0.kind == .charge || $0.kind == .refund) }) {
        VStack(alignment: .leading, spacing: Space.s) {
          Overline("Each person's share of the cost")
          SplitBar(amounts: ledger.eventsShares, members: ledger.people)
        }
      }
      Label {
        Text("Event entries stay separate from daily spending, household tabs and bank balances. Repayments are local records only.")
          .font(Typo.small).foregroundStyle(Palette.ink2).fixedSize(horizontal: false, vertical: true)
      } icon: {
        Image(systemName: "lock.fill").font(.footnote).foregroundStyle(Palette.ink3)
      }
      .accessibilityIdentifier("events.separateNote")
    }
    .card(.tinted(tone))
  }
}

// MARK: Entries

private struct EventsEntriesCard: View {
  @Environment(AppModel.self) private var model
  let ledger: Ledger
  var body: some View {
    let left = ledger.entries.filter { !$0.included }.count
    VStack(alignment: .leading, spacing: Space.m) {
      CardHeader(
        "Entries",
        subtitle: ledger.entries.isEmpty
          ? nil
          : "\(ledger.entries.count) \(ledger.entries.count == 1 ? "entry" : "entries")"
            + (left > 0 ? " · \(left) left out" : ""),
        icon: "list.bullet.rectangle", tone: .beak
      ) {
        Button {
          EventsActions.addEntry(model, ledger)
        } label: {
          Label("Add entry", systemImage: "plus")
        }
        .buttonStyle(.puffin(.primary, compact: true)).accessibilityIdentifier("events.add")
      }
      if ledger.entries.isEmpty {
        EmptyState(
          "Nothing here yet",
          message: "Add a purchase, estimate, refund or repayment to begin.", mood: .curious)
      } else {
        VStack(spacing: 0) {
          ForEach(Array(ledger.entries.enumerated()), id: \.element.id) { index, entry in
            if index > 0 { Hairline().padding(.vertical, Space.m) }
            EventsEntryRow(ledger: ledger, entry: entry, index: index)
          }
        }
        .animation(.snappy, value: ledger.entries.map(\.included))
      }
    }
    .card()
  }
}

private struct EventsEntryRow: View {
  @Environment(AppModel.self) private var model
  let ledger: Ledger
  let entry: Entry
  let index: Int
  private var tone: Tone { entry.kind.eventsTone }
  private var foreign: Bool { entry.currency.uppercased() != "USD" }
  var body: some View {
    HStack(alignment: .top, spacing: Space.m) {
      Toggle(
        "Include \(entry.name) in ledger",
        isOn: Binding(
          get: { entry.included },
          set: { flag in
            model.eventsEdit(ledger.id) { l in
              if let i = l.entries.firstIndex(where: { $0.id == entry.id }) {
                l.entries[i].included = flag
              }
            }
          })
      )
      .labelsHidden().toggleStyle(.switch).tint(tone.fill)
      .frame(minHeight: 44).accessibilityIdentifier("events.include.\(index)")
      Button {
        model.present(.entry(ledger.id, entry))
      } label: {
        HStack(alignment: .top, spacing: Space.m) {
          IconTile(entry.kind.eventsIcon, tone: tone, size: 36)
          VStack(alignment: .leading, spacing: 5) {
            Text(entry.name.isEmpty ? "Untitled entry" : entry.name)
              .font(.system(.body, design: .rounded).weight(.semibold))
              .foregroundStyle(Palette.ink).strikethrough(!entry.included)
              .multilineTextAlignment(.leading).lineLimit(2)
            Text(meta).font(Typo.small).foregroundStyle(Palette.ink2)
              .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            FlowRow(spacing: 5, lineSpacing: 5) {
              Chip(entry.kind.rawValue, icon: entry.kind.eventsIcon, tone: tone)
              if foreign {
                Chip(
                  "\(decimalText(entry.amount)) \(entry.currency.uppercased()) × \(decimalText(entry.exchange, 4))",
                  icon: "globe", tone: .dusk)
              }
              if entry.treat > 0 && entry.kind != .refund && entry.kind != .transfer {
                Chip("Treat \(entry.usd(entry.treat).usd)", icon: "gift", tone: .plum)
              }
              if !entry.included { Chip("Left out", icon: "eye.slash", tone: .neutral, style: .dashed) }
            }
            .padding(.top, 1)
          }
          Spacer(minLength: 4)
          Money(
            entry.total, size: .body,
            tone: entry.kind == .refund ? .kelp : entry.kind == .transfer ? .sea : nil
          )
          .strikethrough(!entry.included)
        }
        .opacity(entry.included ? 1 : 0.55)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityElement(children: .combine)
      .accessibilityLabel(
        "\(entry.name), \(entry.kind.rawValue), \(entry.total.usd), \(meta)"
          + (entry.included ? "" : ", left out"))
      .accessibilityHint("Edit this entry")
      .accessibilityIdentifier("events.entry.\(index)")
    }
  }
  private var meta: String {
    let who: String
    switch entry.kind {
    case .transfer: who = "\(ledger.person(entry.payer)) paid \(ledger.person(entry.recipient))"
    case .refund: who = "Received by \(ledger.person(entry.payer))"
    default: who = "Paid by \(ledger.person(entry.payer))"
    }
    return "\(entry.date.monthDay) · \(who)"
  }
}
