// SPDX-License-Identifier: MPL-2.0
import SwiftUI
import UniformTypeIdentifiers

struct BankPanel: View {
  @Binding var plan: Plan
  @Binding var notice: String
  @ObservedObject var connection: BankConnection
  let open: (Editor) -> Void
  @State private var filePicker = false
  @State private var reading = false
  @State private var statement: AppleStatement?
  @State private var problem: String?

  var body: some View {
    let feed = plan.feed
    VStack(alignment: .leading, spacing: 10) {
      Label("SimpleFIN · Read only", systemImage: "lock")
        .font(.headline).foregroundStyle(Color.inkAccent)
      if let error = feed.issue {
        Text(error).font(.callout).foregroundStyle(Color.coral).lineLimit(4)
      } else if feed.mapping.isEmpty {
        Text(
          feed.linked
            ? "Choose accounts to start importing."
            : "Connect checking and cards, or keep entering purchases by hand."
        )
        .foregroundStyle(Color.subtle)
      } else if let date = feed.lastSync {
        Text("Last refresh \(date.formatted(date: .abbreviated, time: .shortened))")
          .font(.callout).foregroundStyle(Color.subtle)
      }
      ButtonRow {
        if connection.busy {
          ProgressView().controlSize(.small)
          Text("Updating…")
        } else if feed.linked && !feed.mapping.isEmpty && !feed.needsToken {
          Button("Refresh", systemImage: "arrow.clockwise") {
            connection.refresh(plan: $plan, notice: $notice)
          }.buttonStyle(.primary)
          Button("Manage accounts") { open(.bridge) }.buttonStyle(.secondary)
        } else {
          Button(
            feed.needsToken ? "Manage access" : feed.linked ? "Choose accounts" : "Connect accounts"
          ) {
            open(feed.linked ? .bridge : .bankSetup)
          }.buttonStyle(.primary)
        }
      }
      ButtonColumn {
        Button(reading ? "Reading file…" : "Import Apple Card CSV", systemImage: "doc.badge.plus") {
          filePicker = true
        }.disabled(reading || connection.busy)
        Button("Card payments", systemImage: "creditcard") { open(.cardPayments()) }
      }.font(.callout).buttonStyle(.quiet)
    }
    .fileImporter(isPresented: $filePicker, allowedContentTypes: [.commaSeparatedText, .plainText])
    { result in
      let id = plan.feed.id
      reading = true
      Task { @MainActor in
        defer { reading = false }
        do {
          let preview = try await AppleStatement.read(result.get())
          if !plan.isDemo, plan.feed.id == id { statement = preview }
        } catch {
          problem =
            (error as? BankFailure)?.localizedDescription
            ?? "Couldn’t read the file. Choose a CSV from Apple Card."
        }
      }
    }
    .sheet(item: $statement) { file in
      BankStatementPreview(plan: $plan, file: file).foldSheet()
    }
    .alert(
      "Apple Card import",
      isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })
    ) {
      Button("OK") { problem = nil }
    } message: {
      Text(problem ?? "")
    }
  }
}

private struct BankStatementPreview: View {
  @Binding var plan: Plan
  let file: AppleStatement
  @State private var card: Card?
  @Environment(\.dismiss) private var dismiss
  @Environment(\.change) private var change

  var body: some View {
    let rows = file.newRows(in: plan, for: card)
    let payments = rows.filter(\.payment).count
    let credits = rows.filter { !$0.payment && $0.amount > 0 }.count
    VStack(alignment: .leading, spacing: 14) {
      Text("Apple Card statement").font(.editorial(26)).accessibilityAddTraits(.isHeader)
      Text(
        "\(plural(rows.count - payments - credits, "purchase")) · \(plural(credits, "credit")) · \(plural(payments, "payment"))".tied
      ).font(.headline)
      if rows.count != file.rows.count {
        Text("\(file.rows.count - rows.count) already imported or after today.").foregroundStyle(
          Color.subtle)
      }
      Text(
        "All dates shown will be saved. Only this period’s spending counts against your budget. Payments lower card debt. Checking stays unchanged."
      )
      .font(.callout)
      HStack {
        NamePicker("Import to", selection: $card, shows: card.map(plan.cardName) ?? "Choose a card") {
          Text("Choose a card").tag(Card?.none)
          ForEach(plan.cards) { id in Text(plan.cardName(id)).tag(Optional(id)) }
        }
        CardNameButton(plan: $plan) { card = $0 }
      }
      if let card, plan.feed.linkedCards.contains(card) {
        Label(
          "This card is linked. Check possible duplicates in Activity.",
          systemImage: "exclamationmark.triangle"
        )
        .foregroundStyle(Color.coral)
      }
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 10) {
          ForEach(rows) { row in
            Divider()
            LabeledContent(row.title, value: (-row.amount).usd).monospacedDigit()
            Text(
              "\(row.date.formatted(date: .abbreviated, time: .omitted)) · \(row.payment ? "Payment" : row.amount > 0 ? "Credit" : "Charge")"
            )
            .font(.caption).foregroundStyle(Color.subtle)
          }
        }.valuesAtEdge()
      }
      ButtonRow(.edges) {
        Button { dismiss() } label: { Text("Cancel").tappable() }.keyboardShortcut(.cancelAction)
        Button("Import \(rows.count)") {
          guard let card else { return }
          var next = plan
          let message = file.apply(to: &next, card: card)
          change(message) { plan = next }
          dismiss()
        }.buttonStyle(.primary).keyboardShortcut(.defaultAction).disabled(
          rows.isEmpty || card == nil)
      }.controlSize(.large)
    }.padding(20)
      .onAppear {
        guard card == nil else { return }
        card = plan.feed.statementCard
      }
      #if os(macOS)
        .frame(width: 490, height: 600)
      #endif
  }
}

// Everything waiting for an answer, with the reason and the likeliest answer first.
struct BankReviewList: View {
  @Binding var plan: Plan
  @State private var showsAll = false
  @Environment(\.change) private var change

  private static let few = 5

  var body: some View {
    let reviews = plan.feed.reviews
    let facts = ReviewFacts(plan)
    VStack(alignment: .leading, spacing: 14) {
      BankReviewHeader(plan: plan, accept: acceptSafe).equatable()
      LazyVStack(alignment: .leading, spacing: 14) {
        ForEach(showsAll ? reviews : Array(reviews.prefix(Self.few))) { record in
          Divider()
          BankReview(plan: $plan, record: record, facts: facts, alone: reviews.count == 1)
        }
      }
      if reviews.count > Self.few && !showsAll {
        Button("Show all \(reviews.count)") { showsAll = true }.buttonStyle(.quiet)
      }
    }.folio()
  }

  // One answer can settle or change the next, so count what was sorted.
  private func acceptSafe() {
    var next = plan
    let count = next.acceptSafeReviews()
    change("\(plural(count, "entry", "entries")) sorted.") { plan = next }
  }
}

// Counting the clear fits reads the whole list, so only do it again when the plan changes.
private struct BankReviewHeader: View, Equatable {
  let plan: Plan
  let accept: () -> Void

  static func == (a: Self, b: Self) -> Bool { a.plan == b.plan }

  var body: some View {
    let count = plan.feed.reviewCount
    let safe = count > 1 ? plan.safeReviews.count : 0
    VStack(alignment: .leading, spacing: 14) {
      Label("To review · \(count)", systemImage: "arrow.triangle.merge")
        .font(.headline).foregroundStyle(Color.coral).accessibilityAddTraits(.isHeader)
      if safe > 0 {
        VStack(alignment: .leading, spacing: 6) {
          Button(safe == 1 ? "Accept 1 suggestion" : "Accept \(safe) suggestions", action: accept)
            .buttonStyle(.primary)
          Text("Uses the first answer wherever it’s a clear fit.")
            .font(.callout).foregroundStyle(Color.subtle)
        }
      }
    }
  }
}

private struct BankReview: View {
  @Binding var plan: Plan
  let record: BankRecord
  let facts: ReviewFacts
  let alone: Bool
  @State private var reason: String?
  @Environment(\.change) private var change

  var body: some View {
    let row = record.transaction
    let question = plan.question(for: record, facts)
    VStack(alignment: .leading, spacing: 8) {
      LabeledContent(row.title, value: (-row.amount).usd).font(.headline).monospacedDigit()
      Text(
        ("\(record.destination.name(in: plan)) · \(row.date.formatted(date: .abbreviated, time: .omitted))"
          + (row.pending ? " · Not final yet" : "")).tied
      ).font(.callout).foregroundStyle(Color.subtle)
      Text(question.why).fixedSize(horizontal: false, vertical: true)
      // Every answer in the list keeps the same shape, whatever its words.
      ToolRow { answers(question) }
      if let reason { Text(reason).foregroundStyle(Color.coral) }
    }.frame(maxWidth: .infinity, alignment: .leading)
  }

  @ViewBuilder private func answers(_ question: BankQuestion) -> some View {
    let main = Button(question.main.button) { resolve(question.main) }
      .accessibilityLabel("\(question.main.button), \(record.transaction.title)")
    if alone { main.buttonStyle(.primary) } else { main.buttonStyle(.secondary) }
    Menu {
      ForEach(question.others) { choice in Button(choice.title) { resolve(choice) } }
      Divider()
      Button("Skip this entry") { resolve(.init(id: -1, title: "", decision: .ignore)) }
    } label: {
      Text("Something else").buttonWords().tappable()
    }.accessibilityLabel("Something else for \(record.transaction.title)")
  }

  private func resolve(_ choice: BankQuestion.Choice) {
    var next = plan
    guard next.resolveBank(record.id, as: choice.decision, reserve: choice.reserve) else {
      reason = "This entry changed. Check the choices and try again."
      return
    }
    change("\(record.transaction.title) sorted.") { plan = next }
  }
}

// What was recorded without asking, so nothing happens out of sight.
struct BankDecided: View {
  @Binding var plan: Plan
  @Environment(\.change) private var change
  @State private var confirming: String?

  private func reopen(_ record: BankRecord) {
    change("\(record.transaction.title) is back in the review list.") { plan.reopenBank(record.id) }
  }

  var body: some View {
    let entries = plan.decidedEntries
    if !entries.isEmpty {
      DisclosureGroup {
        LazyVStack(alignment: .leading, spacing: 12) {
          Text("The bank’s entries made these clear. Change any that look wrong.")
            .font(.callout).foregroundStyle(Color.subtle)
          ForEach(entries) { record in
            let row = record.transaction
            Divider()
            LabeledContent(row.title, value: (-row.amount).usd).font(.headline).monospacedDigit()
            Text(plan.decision(for: record)).fixedSize(horizontal: false, vertical: true)
            Text("\(record.destination.name(in: plan)) · \(row.date.brief)".tied)
              .font(.callout).foregroundStyle(Color.subtle)
            Button("Change") {
              if plan.reopeningLosesDetails(record) { confirming = record.id } else { reopen(record) }
            }.accessibilityLabel("Change \(row.title), \(abs(row.amount).usd)")
              .disabled(!plan.canReopen(record))
              .confirmationDialog(
                "Change \(row.title)?",
                isPresented: Binding(
                  get: { confirming == record.id }, set: { if !$0 { confirming = nil } }),
                titleVisibility: .visible
              ) {
                Button("Remove and review again", role: .destructive) { reopen(record) }
              } message: {
                Text("This also removes the items, split, event or note you added to it.")
              }
          }
        }.padding(.top, 12)
      } label: {
        Text("Sorted for you (\(entries.count))").font(.headline).oneLine().tappable(.leading)
      }.closeTargetGap().folio()
    }
  }
}

struct CheckingActivity: View {
  @Binding var plan: Plan
  let show: (String) -> Void
  @Environment(\.change) private var change
  @State private var expanded = false

  var body: some View {
    let rows = plan.feed.checkingTransactions
    if !rows.isEmpty {
      DisclosureGroup(isExpanded: $expanded) {
        LazyVStack(alignment: .leading, spacing: 12) {
          Text(
            "The posted balance already includes these transactions. Match a bill or deposit to clear the scheduled amount once."
          )
          .font(.callout).foregroundStyle(Color.subtle)
          ForEach(rows) { row in
            Divider()
            Button {
              show(row.id)
            } label: {
              LabeledContent(row.title, value: row.amount.usd).font(.headline).monospacedDigit()
                .frame(minHeight: 44).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityHint("Opens this entry")
            Text(
              "\(row.date.formatted(date: .abbreviated, time: .omitted)) · \(row.pending ? "Not final yet" : "Final")"
            )
            .font(.callout).foregroundStyle(Color.subtle)
            if plan.feed.checkingMatches[row.id] != nil {
              Button("Undo schedule match") {
                change("Match removed.") { plan.matchChecking(row.id, occurrence: nil) }
              }
            } else if !row.pending {
              let options = plan.bankOccurrences(for: row)
              if !options.isEmpty {
                Menu {
                  ForEach(options, id: \.key) { item in
                    Button("\(item.name) · \(item.date.unbroken) · \(abs(item.amount).usd)") {
                      change("Matched to \(item.name).") {
                        plan.matchChecking(row.id, occurrence: item)
                      }
                    }
                  }
                } label: {
                  Text("Match to schedule").tappable().accessibilityLabel("Match \(row.title) to schedule")
                }.fixedSize()
              }
            }
          }
        }.padding(.top, 12)
      } label: {
        Text("Checking activity (\(rows.count))").font(.headline).oneLine().tappable(.leading)
      }.closeTargetGap().folio()
    }
  }
}

func bankSource(_ plan: Plan, target: BankDestination) -> String {
  // An empty account nobody uses adds nothing to the balance, so it isn't counted here either.
  let used = plan.feed.linkedChecking.filter { account in
    account.balance != 0
      || plan.feed.records.values.contains { $0.transaction.account == account.id }
  }
  let checking = used.isEmpty ? plan.feed.linkedChecking : used
  if target == .checking && checking.count > 1 {
    // The checking balance adds up every linked checking account.
    let oldest = checking.map(\.updated).min() ?? plan.checkingDate
    let time = oldest.formatted(date: .abbreviated, time: .shortened)
    let available = plan.feed.checkingAvailable.map { " · Available \($0.usd)" } ?? ""
    let issue = checking.compactMap(\.issue).first.map { " · \($0)" } ?? ""
    let count = "\(checking.count) checking accounts combined"
    return "\(count) · Oldest update \(time)\(available)\(issue)"
  }
  let only = target == .checking ? checking.first : nil
  guard let account = only ?? plan.feed.account(for: target) else {
    if let card = plan.feed.statementCard, target == .card(card), let last = plan.feed.statementDate
    {
      return "CSV imported \(last.formatted(date: .abbreviated, time: .shortened)) · Other purchases entered by hand"
    }
    if target == .checking {
      return "Manual · \(plan.checkingDate.formatted(date: .abbreviated, time: .omitted))"
    }
    return "Entered by hand"
  }
  let time = account.updated.formatted(date: .abbreviated, time: .shortened)
  let pending = account.observedPending ? "Includes purchases that aren’t final" : "May not show purchases that aren’t final"
  let available =
    target == .checking ? account.available.map { " · Available \($0.usd)" } ?? "" : ""
  // A card's own name is already above this.
  var name = "\(account.bankLabel) · \(account.label)"
  if case .card(let card) = target, plan.cardName(card).hasSuffix(account.label) {
    name = account.bankLabel
  }
  return "\(name) · \(time)\(available) · \(account.issue ?? pending)"
}
