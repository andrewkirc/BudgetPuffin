import Foundation

enum SheetDestination: Identifiable {
  case budget
  case charge(Charge)
  case split(Card)
  case rule(Rule)
  case receipt(UUID?)
  case household
  case simpleFINOnboarding
  case appleCardImport
  case householdSync
  case partialSettlement(Int?, SettlementCycle)
  case cashItem(CashScheduleItem?)
  case manualHold(Card)
  case adjustHold(Charge)
  case simulateRefund(Card)
  case account(Account)
  case loan(Debt)
  case ledger(Ledger)
  case entry(UUID, Entry)
  case reset

  var id: String {
    switch self {
    case .budget: "budget"
    case .charge(let c): "charge-\(c.id.uuidString)"
    case .split(let card): "split-\(card.rawValue)"
    case .rule(let r): "rule-\(r.id.uuidString)"
    case .receipt(let id): "receipt-\(id?.uuidString ?? "new")"
    case .household: "household"
    case .simpleFINOnboarding: "simplefin"
    case .appleCardImport: "applecard"
    case .householdSync: "householdsync"
    case .partialSettlement(let member, let cycle):
      "settlement-\(member ?? -1)-\(cycle.rawValue)"
    case .cashItem(let item): "cashitem-\(item?.id.uuidString ?? "new")"
    case .manualHold(let card): "manualhold-\(card.rawValue)"
    case .adjustHold(let c): "adjusthold-\(c.id.uuidString)"
    case .simulateRefund(let card): "refund-\(card.rawValue)"
    case .account(let a): "account-\(a.id.uuidString)"
    case .loan(let d): "loan-\(d.id.uuidString)"
    case .ledger(let l): "ledger-\(l.id.uuidString)"
    case .entry(let lid, let e): "entry-\(lid.uuidString)-\(e.id.uuidString)"
    case .reset: "reset"
    }
  }
}
