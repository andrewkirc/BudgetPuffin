import SwiftUI

// Snapshot helper for Scripts/snap.sh. It picks the selected event, or opens an
// editor on real model data, because ledger ids are created fresh on each run.
// Nothing in the app itself uses it.
//   EventsPreview(.screen(1))                   the page with the second event selected
//   EventsPreview(.ledger(0))                   the event editor
//   EventsPreview(.entry(ledger: 0, entry: 0))  the entry editor on an existing entry
//   EventsPreview(.repayment(ledger: 0))        the editor prefilled with the first suggestion
struct EventsPreview: View {
  enum Mode {
    case screen(Int)
    case empty
    case ledger(Int)
    case newLedger
    case entry(ledger: Int, entry: Int)
    case newEntry(ledger: Int)
    case repayment(ledger: Int)
  }
  @Environment(AppModel.self) private var model
  let mode: Mode
  init(_ mode: Mode) { self.mode = mode }
  var body: some View {
    switch mode {
    case .screen(let index):
      EventsScreen().onAppear { model.ledgerID = model.ledgers[index].id }
    case .empty:
      EventsScreen().onAppear { model.ledgers = [] }
    case .ledger(let index):
      LedgerEditor(ledger: model.ledgers[index])
    case .newLedger:
      LedgerEditor(ledger: EventsActions.starter(model))
    case .entry(let l, let e):
      EntryEditor(ledgerID: model.ledgers[l].id, entry: model.ledgers[l].entries[e])
    case .newEntry(let l):
      EntryEditor(ledgerID: model.ledgers[l].id, entry: model.ledgers[l].newEntry())
    case .repayment(let l):
      EntryEditor(ledgerID: model.ledgers[l].id, entry: model.ledgers[l].suggestions[0])
    }
  }
}
