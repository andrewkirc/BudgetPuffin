// SPDX-License-Identifier: MPL-2.0
import SwiftUI

extension PeriodItem.Part {
  var title: String {
    switch self {
    case .income: "Take-home income"
    case .otherIncome: "Other money in"
    case .bills: "Bills & savings"
    case .spending: "Other spending"
    case .transfers: "Loans and transfers"
    case .planned: "Planned purchases"
    case .leftOut: "Not counted"
    }
  }

  fileprivate var explanation: String {
    switch self {
    case .income: "Pay and other income on your schedule for this period."
    case .otherIncome:
      "Deposits that posted and aren’t on your schedule. They count toward what’s left."
    case .bills: "Bills, loans and savings on your schedule for this period."
    case .spending:
      "Purchases on your cards, from checking and with cash. Card payments aren’t here, because the purchases already are."
    case .transfers:
      "Loan payments, savings and investments that left checking and aren’t on your schedule. Add them to Schedules to plan for the next ones."
    case .planned: "Purchases you planned that haven’t happened yet."
    case .leftOut: "Money you moved between your own accounts isn’t new. Deposits count once they post."
    }
  }
}

// The entries behind one figure in "This period". They add up to it.
struct PeriodItems: View {
  let plan: Plan
  let part: PeriodItem.Part
  @Environment(\.dismiss) private var dismiss
  @Environment(\.dynamicTypeSize) private var type

  var body: some View {
    let all = AutomaticBudget.items(for: plan)
    VStack(alignment: .leading, spacing: 0) {
      VStack(alignment: .leading, spacing: 6) {
        Text(part.title).font(.editorial(27)).accessibilityAddTraits(.isHeader)
        Text("\(plan.periodStart.brief) – \(plan.end.brief)").foregroundStyle(Color.subtle)
      }.padding(20)
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          list(part, all)
          if part == .otherIncome, all.contains(where: { $0.part == .leftOut }) { list(.leftOut, all) }
        }.padding(.horizontal, 20).padding(.bottom, 20)
      }
      Divider()
      HStack {
        Spacer()
        Button("Done") { dismiss() }.buttonStyle(.primary).keyboardShortcut(.defaultAction)
      }.controlSize(.large).padding(18)
    }.background(Color.paper)
      #if os(macOS)
        .frame(width: 470, height: 600)
      #endif
  }

  private func list(_ part: PeriodItem.Part, _ all: [PeriodItem]) -> some View {
    let items = all.filter { $0.part == part }.sorted { ($0.date, $0.id) > ($1.date, $1.id) }
    // Money out reads as a plain amount here, the way the figure does.
    let sign = [.income, .otherIncome, .leftOut].contains(part) ? 1 : -1
    return VStack(alignment: .leading, spacing: 10) {
      if part == .leftOut { Text(part.title).font(.headline).accessibilityAddTraits(.isHeader) }
      Text(part.explanation).font(.callout).foregroundStyle(Color.subtle)
        .fixedSize(horizontal: false, vertical: true)
      if items.isEmpty { Text("Nothing in this period.").padding(.vertical, 8) }
      ForEach(items) { item in
        Divider()
        row(item.name, [item.date.brief, item.note].compactMap { $0 }.joined(separator: " · "),
          item.amount * sign)
      }
      Divider()
      row("Total", nil, items.reduce(0) { $0 + $1.amount } * sign).fontWeight(.semibold)
    }.folio()
  }

  private func row(_ name: String, _ detail: String?, _ cents: Int) -> some View {
    let layout =
      type.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
      : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
    return layout {
      VStack(alignment: .leading, spacing: 2) {
        Text(name.tied).fixedSize(horizontal: false, vertical: true)
        if let detail {
          Text(detail.tied).font(.callout).foregroundStyle(Color.subtle)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      if !type.isAccessibilitySize { Spacer(minLength: 0) }
      Text(cents.usd).monospacedDigit().fixedSize()
    }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
  }
}
