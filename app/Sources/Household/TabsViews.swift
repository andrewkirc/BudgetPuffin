// SPDX-License-Identifier: MPL-2.0
import SwiftUI

enum TabFocus: Hashable {
  case person(UUID)
  case event(UUID)
}

// Who owes whom, in words, across the household and every event.
extension Workspace {
  var tabBook: TabBook { TabBook(p, ledgers) }

  func splitExpense(with person: UUID? = nil, in event: Ledger? = nil) {
    edit = .expense(ExpenseDraft(p, with: person, event: event))
  }

  @ViewBuilder var tabsPage: some View {
    let book = tabBook
    switch tabFocus {
    case .person(let id):
      if let person = book.person(id) { personPage(person, book) } else { tabsHome(book) }
    case .event(let id):
      if let ledger = ledgers.first(where: { $0.id == id }) {
        eventPage(ledger, book)
      } else {
        tabsHome(book)
      }
    case nil: tabsHome(book)
    }
  }

  @ViewBuilder private func tabsHome(_ book: TabBook) -> some View {
    let people = book.people
    if people.isEmpty && ledgers.isEmpty {
      PuffinEmptyState(
        title: "Share a bill, skip the math",
        message:
          "Add a partner, family member or roommate. BudgetPuffin keeps track of who paid and who owes whom."
      ) {
        VStack(spacing: 12) {
          ButtonRow {
            Button("Add someone", systemImage: "person.badge.plus") { edit = .person }
              .buttonStyle(.primary)
            Button("Split an expense") { splitExpense() }.buttonStyle(.secondary)
          }
          Button { newEvent() } label: { Text("Start a trip or event").tappable() }
            .buttonStyle(.quiet)
        }
      }.part(.first)
      if !p.isDemo || !p.isSolo { tabSetup.part(.rest) }
    } else {
      PageColumns {
        tabTotals(book)
        LazyVGrid(columns: cardColumns, alignment: .leading, spacing: 14) {
          ForEach(people) { personCard($0, book) }
        }
        if people.isEmpty {
          Button("Add someone", systemImage: "person.badge.plus") { edit = .person }
            .buttonStyle(.secondary).controlSize(.large)
        }
      } side: {
        eventCards(book)
        if !p.isDemo || !p.isSolo { tabSetup }
      }
    }
  }

  private var cardColumns: [GridItem] {
    Array(
      repeating: GridItem(.flexible(), spacing: 14, alignment: .top), count: twoColumns ? 2 : 1)
  }

  private func tabTotals(_ book: TabBook) -> some View {
    let totals = book.totals
    let figures =
      type.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
      : AnyLayout(EvenRow(spacing: 18))
    // Beside both buttons, the amounts need more room than the narrowest wide page has.
    let stacked = compact || width < 660
    let bar =
      stacked
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
      : AnyLayout(HStackLayout(alignment: .center, spacing: 20))
    // Both amounts shrink together, so one never looks more important than the other. The
    // longer one gets more of the line, or it would shrink alone.
    @ViewBuilder func amounts(_ size: CGFloat) -> some View {
      tabFigure("You’re owed", totals.owed, Color.inkAccent, size)
      tabFigure("You owe", totals.owing, Color.amber, size)
    }
    func pair(_ size: CGFloat) -> some View { figures { amounts(size) } }
    return bar {
      ViewThatFits(in: .horizontal) {
        if !compact { pair(35) }
        pair(27)
        pair(21)
        // Too long to share a line at any size, so each gets its own.
        VStack(alignment: .leading, spacing: 14) { amounts(27) }
      }.frame(maxWidth: .infinity, alignment: .leading)
      ButtonRow {
        Button("Split an expense", systemImage: "plus") { splitExpense() }.buttonStyle(.primary)
        Button("Add someone", systemImage: "person.badge.plus") { edit = .person }
          .buttonStyle(.secondary)
      }.controlSize(.large).fixedSize(horizontal: !stacked, vertical: false)
    }.folio()
  }

  private func tabFigure(_ title: String, _ amount: Int, _ color: Color, _ size: CGFloat)
    -> some View
  {
    VStack(alignment: .leading, spacing: 3) {
      Text(title).font(.subheadline.weight(.semibold))
      Text(amount.usd).font(.editorial(size)).monospacedDigit().lineLimit(1)
        .minimumScaleFactor(0.55).foregroundStyle(amount == 0 ? Color.subtle : color)
    }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
  }

  // The balance and Settle up fit side by side until the text gets large.
  private func personCard(_ person: TabPerson, _ book: TabBook) -> some View {
    let balance = book.balance(person)
    return SideAction(leaving: 170) {
      Button {
        tabFocus = .person(person.id)
      } label: {
        HStack(spacing: 12) {
          PersonBadge(name: person.name, id: person.tint, size: 44)
          VStack(alignment: .leading, spacing: 3) {
            Text(person.name).font(.headline).lineLimit(2)
            // A slightly smaller size beats a second line, but only when that's enough.
            let standing = Text(person.standing(balance)).fontWeight(.semibold).monospacedDigit()
            ViewThatFits(in: .horizontal) {
              standing.lineLimit(1)
              standing.font(.callout).lineLimit(1)
              standing.fixedSize(horizontal: false, vertical: true)
            }.foregroundStyle(balance.tabColor)
            // Side by side, an empty line keeps the cards one height.
            if let line = dueLine(person, book) {
              Text(line.text).font(.callout)
                .foregroundStyle(line.late ? Color.coral : Color.subtle)
            } else if twoColumns {
              Text(" ").font(.callout).accessibilityHidden(true)
            }
          }.frame(maxWidth: .infinity, alignment: .leading)
        }.frame(minHeight: 48).contentShape(Rectangle())
      }.buttonStyle(.plain).accessibilityElement(children: .combine)
        .accessibilityHint("Shows your history with \(person.name)")
    } action: {
      if balance != 0 {
        Button("Settle up") { edit = .settlement(person, nil, nil) }
          // On a phone, the smaller size leaves the amount its line.
          .buttonStyle(.primary).controlSize(compact ? .regular : .large)
          .accessibilityLabel("Settle up with \(person.name)")
      } else {
        Image(systemName: "chevron.right").foregroundStyle(Color.subtle).accessibilityHidden(true)
      }
    }.folio()
  }

  func dueLine(_ person: TabPerson, _ book: TabBook) -> (text: String, late: Bool)? {
    guard book.balance(person) != 0, let due = book.nextDue(person) else {
      return book.offsets(person) ? ("Different amounts cancel out", false) : nil
    }
    let late = !p.isDemo && due.date < p.today
    return (late ? "Late since \(due.date.brief)" : "Next due \(due.date.brief)", late)
  }

  @ViewBuilder private func eventCards(_ book: TabBook) -> some View {
    VStack(alignment: .leading, spacing: 14) {
      HeadingRow {
        Text("Events").font(.editorial(compact ? 22 : 25)).accessibilityAddTraits(.isHeader)
      } action: {
        Button("New event", systemImage: "plus") { newEvent() }.buttonStyle(.secondary)
          .help("New event")
      }
      if ledgers.isEmpty {
        hint("Keep the costs of a trip, a wedding or a shared project in one place, with a budget.")
      } else {
        LazyVGrid(columns: cardColumns, alignment: .leading, spacing: 14) {
          ForEach(ledgers) { eventCard($0, book) }
        }
      }
    }
  }

  private func eventCard(_ ledger: Ledger, _ book: TabBook) -> some View {
    let view = book.view(ledger)
    let position = book.position(ledger)
    return Button {
      tabFocus = .event(ledger.id)
    } label: {
      HStack(spacing: 12) {
        Image(systemName: ledger.kind.icon).font(.title3).foregroundStyle(Color.inkAccent)
          .frame(width: 44, height: 44).background(Color.tide, in: Circle())
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 3) {
          Text(ledger.name).font(.headline).lineLimit(2)
          Text(eventStanding(position)).fontWeight(.semibold).monospacedDigit()
            .foregroundStyle((position ?? 0).tabColor)
          Text("\(view.spent.usd) spent · \(plural(view.people.count, "person", "people"))".tied)
            .font(.callout).foregroundStyle(Color.subtle)
        }
        Spacer(minLength: 0)
        Image(systemName: "chevron.right").foregroundStyle(Color.subtle).accessibilityHidden(true)
      }.multilineTextAlignment(.leading).contentShape(Rectangle())
    }.buttonStyle(.plain).folio().accessibilityElement(children: .combine)
      .accessibilityAddTraits(.isButton)
  }

  func eventStanding(_ position: Int?) -> String {
    guard let position else { return "Choose which person is you" }
    return position == 0
      ? "You’re even" : position > 0 ? "You’re owed \(position.usd)" : "You owe \((-position).usd)"
  }

  func newEvent() {
    edit = .ledger(Ledger(name: "", kind: .travel, people: p.members))
  }

  private var tabSetup: some View {
    let split = p.cards.filter { p.cardSplits[$0] != nil }.count
    return VStack(alignment: .leading, spacing: 14) {
      Text("Set up").font(.editorial(compact ? 22 : 25)).accessibilityAddTraits(.isHeader)
      VStack(alignment: .leading, spacing: 12) {
        if !p.isSolo {
          setupRow("People", "Rename or remove someone", "person.2") { edit = .household }
        }
        if !p.isDemo {
          if !p.isSolo { Divider() }
          setupRow(
            "Statement files and iCloud",
            p.isSolo ? "Open one you received" : "Send a read-only copy, or open one you received",
            "doc.text"
          ) { edit = .statements }
        }
        if !p.isSolo {
          Divider()
          DisclosureGroup {
            VStack(alignment: .leading, spacing: 12) {
              hint("New purchases on a card use its split. Earlier purchases keep theirs.")
              ForEach(p.cards) { card in
                Divider()
                setupRow(
                  p.shortCardName(card), p.cardSplits[card]?.title(p.members) ?? "Only yours",
                  "creditcard"
                ) { edit = .split(card) }
              }
              if !p.isDemo {
                CardNameButton(
                  plan: Binding(get: { p }, set: { plan in change("Card added.") { p = plan } }))
              }
            }.padding(.top, 10)
          } label: {
            SetupLabel(
              title: "Cards you always split",
              detail: split == 0 ? "None yet" : plural(split, "card"), icon: "creditcard")
          }
        }
        if p.isDemo && p.includeOpening {
          Divider()
          DisclosureGroup {
            VStack(alignment: .leading, spacing: 12) {
              Toggle("Carry December into January", isOn: $p.carryDecember).disabled(p.received)
              if !p.settlements.contains(where: { $0.member == 1 }) {
                Toggle("Received \(BudgetSeed.december.usd) for December", isOn: $p.received)
              }
              Toggle("Collect future shares in February", isOn: $p.early)
            }.toggleStyle(.row).padding(.top, 10)
          } label: {
            SetupLabel(title: "Sample balances", icon: "slider.horizontal.3")
          }
        }
      }.disclosureGroupStyle(SetupDisclosure()).folio()
    }
  }

  private func setupRow(
    _ title: String, _ detail: String, _ icon: String, _ action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      SetupRow { SetupLabel(title: title, detail: detail, icon: icon) }
    }.buttonStyle(.plain)
  }
}

// Every row in the Set up card looks the same, whether it opens a sheet or unfolds in place.
private struct SetupLabel: View {
  let title: String
  var detail: String?
  let icon: String
  var body: some View {
    HStack(spacing: 12) {
      Image(systemName: icon).foregroundStyle(Color.inkAccent).frame(minWidth: 28)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1).accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 3) {
        if detail == nil { Text(title).font(.headline).oneLine() } else { Text(title).font(.headline) }
        if let detail { Text(detail.tied).font(.callout).foregroundStyle(Color.subtle) }
      }
    }
  }
}

private struct SetupRow<Label: View>: View {
  var open = false
  @ViewBuilder let label: () -> Label
  var body: some View {
    HStack(spacing: 12) {
      label()
      Spacer(minLength: 0)
      Image(systemName: "chevron.right").foregroundStyle(Color.subtle)
        .rotationEffect(.degrees(open ? 90 : 0)).accessibilityHidden(true)
    }.multilineTextAlignment(.leading).frame(minHeight: 44).contentShape(Rectangle())
  }
}

private struct SetupDisclosure: DisclosureGroupStyle {
  func makeBody(configuration: Configuration) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      Button {
        configuration.isExpanded.toggle()
      } label: {
        SetupRow(open: configuration.isExpanded) { configuration.label }
      }.buttonStyle(.plain)
        .accessibilityValue(configuration.isExpanded ? "Expanded" : "Collapsed")
      if configuration.isExpanded { configuration.content }
    }
  }
}
