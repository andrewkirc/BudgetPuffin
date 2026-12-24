// SPDX-License-Identifier: MPL-2.0
import SwiftUI

// Everything between you and one person, newest first, with the balance after each step.
extension Workspace {
  func backToTabs() -> some View {
    Button {
      tabFocus = nil
    } label: {
      Label("All tabs", systemImage: "chevron.left").font(.callout.weight(.semibold))
        .frame(minHeight: 44).contentShape(Rectangle())
    }.buttonStyle(.plain).foregroundStyle(Color.inkAccent)
      .keyboardShortcut("[", modifiers: .command)
  }

  @ViewBuilder func personPage(_ person: TabPerson, _ book: TabBook) -> some View {
    backToTabs().part(.first)
    if twoColumns {
      personHeader(person, book)
      HStack(alignment: .top, spacing: 20) {
        personHistory(person, book)
        personDue(person, book).frame(width: sideWidth)
      }
    } else {
      PageColumns {
        personHeader(person, book)
        personDue(person, book)
      } side: {
        personHistory(person, book)
      }
    }
  }

  private func personHistory(_ person: TabPerson, _ book: TabBook) -> some View {
    PersonHistory(person: person, book: book, rows: book.rows(person), filter: $historyScope) {
      openRow($0, person)
    } remove: {
      removeRow($0)
    }
  }

  private func personHeader(_ person: TabPerson, _ book: TabBook) -> some View {
    let balance = book.balance(person)
    return VStack(alignment: .leading, spacing: 16) {
      HStack(spacing: 14) {
        PersonBadge(name: person.name, id: person.tint, size: 56)
        VStack(alignment: .leading, spacing: 3) {
          Text(person.name).font(.title3.weight(.semibold))
          Text(person.standing(balance)).font(.editorial(compact ? 26 : 32)).monospacedDigit()
            .foregroundStyle(balance.tabColor).lineLimit(2).minimumScaleFactor(0.7)
        }
      }.accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
      ButtonRow {
        if balance != 0 {
          Button("Settle up", systemImage: "checkmark.circle") {
            edit = .settlement(person, nil, nil)
          }.buttonStyle(.primary)
        }
        Button("Add expense", systemImage: "plus") { splitExpense(with: person.id) }
        Button("Send summary", systemImage: "square.and.arrow.up") { edit = .message(person) }
      }.buttonStyle(.secondary).controlSize(.large)
      if book.offsets(person) {
        Divider()
        VStack(alignment: .leading, spacing: 8) {
          Text(
            "You’re even overall, because amounts in different places cancel out. Your Ledger forecast can still show some of them until you clear them."
          ).font(.callout).fixedSize(horizontal: false, vertical: true)
          Button("Clear them") {
            change("Cleared what cancels out with \(person.name).") {
              SettleTerms(p, ledgers, with: person).save(
                Settlement(date: p.today, toChecking: false, member: 0, amount: 0), to: &p)
              finances.reconcile(p.members.map(\.id))
            }
          }.buttonStyle(.secondary)
        }
      }
    }.folio()
  }

  @ViewBuilder private func personDue(_ person: TabPerson, _ book: TabBook) -> some View {
    let bills = p.receivables.filter { $0.member == person.member }
    let inEvents = book.balance(person) - (person.member.map(p.balance) ?? 0)
    if !bills.isEmpty || inEvents != 0 {
      let late = !p.isDemo && bills.contains { $0.date < p.today }
      VStack(alignment: .leading, spacing: 12) {
        Text("Coming up").font(.editorial(22)).accessibilityAddTraits(.isHeader)
        let days = Dictionary(grouping: bills, by: \.date)
        ForEach(days.keys.sorted().prefix(6), id: \.self) { date in
          let amount = days[date]!.reduce(0) { $0 + $1.amount }
          let past = !p.isDemo && date < p.today
          HStack(alignment: .firstTextBaseline) {
            Text(past ? "Late since \(date.brief)" : date.brief)
              .foregroundStyle(past ? Color.coral : Color.primary)
            Spacer()
            Text(amount > 0 ? "\(person.name) pays \(amount.usd)" : "You pay \((-amount).usd)")
              .monospacedDigit().multilineTextAlignment(.trailing)
          }
        }
        if days.count > 6 { hint("And \(plural(days.count - 6, "later date"))") }
        if late {
          Button("Move to next month") {
            change("Late shares moved to next month.") { p.carry(person.member!) }
          }.buttonStyle(.secondary)
            .accessibilityLabel("Move late shares to next month")
            .help("Moves each late bill, including what other people on it owe you.")
        }
        if !bills.isEmpty {
          Button("See it in your Ledger", systemImage: "chart.xyaxis.line") {
            cashMode = 0
            page = .cash
          }.buttonStyle(.quiet)
        }
        if inEvents != 0 {
          hint(
            "\(inEvents > 0 ? "\(person.name) also owes you" : "You also owe") \(abs(inEvents).usd) from entries kept in an event. They have no due date, so your Ledger forecast leaves them out."
          )
        }
      }.frame(maxWidth: .infinity, alignment: .leading).folio()
    }
  }

  func openRow(_ row: TabRow, _ person: TabPerson) {
    switch row.source {
    case .charge(let id): openCharge(id)
    case .expense(let id):
      if let bill = p.expenses.first(where: { $0.id == id }) {
        edit = .expense(ExpenseDraft(p, editing: bill))
      }
    case .entry(let ledger, let id): openEntry(id, in: ledger)
    case .payment(let id): openPayment(id)
    case .opening, .evened: break
    }
  }

  func openCharge(_ id: UUID) {
    guard let charge = p.charges.first(where: { $0.id == id }) else { return }
    edit =
      p.canEditAsSplit(charge) ? .expense(ExpenseDraft(p, editing: charge)) : .charge(charge)
  }

  func openPerson(_ member: Int) {
    if let person = p.members.first(where: { $0.id == member }) {
      tabFocus = .person(person.sharingID)
    }
    page = .shared
  }

  func openPayment(_ id: UUID) {
    guard let payment = p.settlements.first(where: { $0.id == id }) else { return }
    if payment.method == .group, let event = ledgers.first(where: { payment.places.contains($0.id) })
    {
      tabFocus = .event(event.id)
    } else if payment.amount == 0 {
      change("Those amounts are open again.") { p.removeSettlement(id) }
    } else if let member = p.members.first(where: { $0.id == payment.member }),
      let person = tabBook.person(member.sharingID)
    {
      edit = .settlement(person, nil, payment)
    }
  }

  // An event lists items from the plan beside its own. Open each where it's stored.
  func openEntry(_ id: UUID, in ledger: UUID) {
    if p.charges.contains(where: { $0.id == id }) {
      openCharge(id)
    } else if let bill = p.expenses.first(where: { $0.id == id }) {
      edit = .expense(ExpenseDraft(p, editing: bill))
    } else if p.settlements.contains(where: { $0.id == id }) {
      openPayment(id)
    } else if let entry = ledgers.first(where: { $0.id == ledger })?.entries
      .first(where: { $0.id == id })
    {
      edit = .entry(ledger, entry)
    }
  }

  private func removeRow(_ row: TabRow) {
    guard case .payment(let id) = row.source else { return }
    change(row.kind == .payment ? "Payment removed." : "Those amounts are open again.") {
      p.removeSettlement(id)
    }
  }
}

struct PersonHistory: View {
  let person: TabPerson
  let book: TabBook
  let rows: [TabRow]
  // The page keeps it, since folding or resizing makes a new list.
  @Binding var filter: TabScope?
  let open: (TabRow) -> Void
  let remove: (TabRow) -> Void

  private var events: [(id: UUID, name: String)] {
    book.ledgers.filter { ledger in rows.contains { $0.scope == .event(ledger.id) } }
      .map { ($0.id, $0.name) }
  }

  var body: some View {
    let shown = filter.map { book.rows(person, in: $0) } ?? rows
    VStack(alignment: .leading, spacing: 14) {
      Text("History").font(.editorial(23)).accessibilityAddTraits(.isHeader)
      if !events.isEmpty {
        Wrap {
          Chip(title: "All", selected: filter == nil) { filter = nil }
          Chip(title: "Home", selected: filter == .home) { filter = .home }
          ForEach(events, id: \.id) { event in
            Chip(title: event.name, selected: filter == .event(event.id)) {
              filter = .event(event.id)
            }
          }
        }
      }
      if shown.isEmpty {
        Text(
          rows.isEmpty
            ? "Nothing yet. Add an expense to start a tab with \(person.name)."
            : "Nothing here yet.")
          .foregroundStyle(Color.subtle)
      }
      LazyVStack(alignment: .leading, spacing: 12) {
        ForEach(shown.reversed()) { row in
          if row.id != shown.last?.id { Divider() }
          line(row)
        }
      }
    }.frame(maxWidth: .infinity, alignment: .leading).folio()
      .onChange(of: events.map(\.id)) { _, ids in
        if case .event(let id)? = filter, !ids.contains(id) { filter = nil }
      }
  }

  private func line(_ row: TabRow) -> some View {
    let fixed = row.source == .opening || { if case .evened = row.source { true } else { false } }()
    return Button {
      open(row)
    } label: {
      VStack(alignment: .leading, spacing: 4) {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
          Text(row.name.tied).font(.headline).fixedSize(horizontal: false, vertical: true)
          Spacer(minLength: 6)
          Text(row.effect == 0 ? "—" : row.effect.signedUSD).font(.headline).monospacedDigit()
            .foregroundStyle(row.effect > 0 ? Color.inkAccent : Color.primary).fixedSize()
        }
        ViewThatFits(in: .horizontal) {
          HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(detail(row)).lineLimit(1)
            Spacer(minLength: 6)
            Text(after(row)).monospacedDigit().lineLimit(1)
          }
          VStack(alignment: .leading, spacing: 3) {
            Text(detail(row).tied)
            Text("Then: " + after(row).lowercasedFirst).monospacedDigit()
          }
        }.font(.callout).foregroundStyle(Color.subtle)
        if let note = row.note, !note.isEmpty {
          Text(note).font(.callout).italic().foregroundStyle(Color.subtle)
        }
      }.multilineTextAlignment(.leading).frame(minHeight: 44).contentShape(Rectangle())
    }.buttonStyle(.plain).disabled(fixed)
      .accessibilityLabel(spoken(row))
      .contextMenu {
        if !fixed { Button("Open", systemImage: "pencil") { open(row) } }
        if case .payment = row.source {
          Button(
            row.kind == .payment ? "Remove payment" : "Open these amounts again",
            systemImage: "trash", role: .destructive
          ) { remove(row) }
        }
      }
  }

  private func detail(_ row: TabRow) -> String {
    let paid: String? =
      switch (row.source, row.paid) {
      case (.payment, _), (.opening, _), (.evened, _): nil
      case (_, .you): row.total < 0 ? "Refund to you" : "You paid \(row.total.usd)"
      case (_, .them):
        row.total < 0 ? "Refund to \(person.name)" : "\(person.name) paid \(row.total.usd)"
      case (_, .none): nil
      }
    return [row.date.brief, paid, row.pending ? "Pending" : nil, filter == nil ? row.event : nil]
      .compactMap { $0 }.joined(separator: " · ")
  }

  private func after(_ row: TabRow) -> String {
    row.running == 0
      ? "Even" : row.running > 0 ? "Owes you \(row.running.usd)" : "You owe \((-row.running).usd)"
  }

  private func spoken(_ row: TabRow) -> String {
    let change =
      row.effect == 0
      ? "No change"
      : row.effect > 0
        ? "Adds \(row.effect.usd) to what \(person.name) owes you"
        : "Takes off \((-row.effect).usd)"
    return "\(row.name). \(detail(row)). \(change). Then \(person.standing(row.running).lowercasedFirst)."
  }
}

extension String {
  fileprivate var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}

// Read it, change it if you like, then send it any way you want.
struct MessageForm: View {
  let person: TabPerson
  @State var message: String
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("Message to \(person.name)").font(.editorial(27)).accessibilityAddTraits(.isHeader)
      TextEditor(text: $message).font(.body).scrollContentBackground(.hidden)
        .padding(10).background(Color.panel, in: RoundedRectangle(cornerRadius: 14))
        .overlay(
          RoundedRectangle(cornerRadius: 14).strokeBorder(.primary.opacity(0.14), lineWidth: 1)
        )
        .accessibilityLabel("Message")
      Text(
        "Check the purchase names before you send it. It leaves out your cards, your notes and what anyone else owes."
      ).font(.callout).foregroundStyle(Color.subtle).fixedSize(horizontal: false, vertical: true)
      ButtonRow(.edges) {
        Button("Done") { dismiss() }.roomToTap().keyboardShortcut(.cancelAction)
        ShareLink(item: message) { Label("Send", systemImage: "square.and.arrow.up") }
          .buttonStyle(.primary)
          .disabled(message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }.controlSize(.large)
    }.padding(20).background(Color.paper)
      #if os(macOS)
        .frame(width: 480, height: 460)
      #endif
  }
}
