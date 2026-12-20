# BudgetPuffin screenshot gallery

Explore every destination with the same fictional household across three native layouts. Choose a device in any row to open the full-size PNG.

| Screen | macOS | iOS | iPadOS |
| --- | --- | --- | --- |
| Today | [Mac](../site/public/screens/mac/today.png) | [iPhone](../site/public/screens/iphone/today.png) | [iPad](../site/public/screens/ipad/today.png) |
| Activity | [Mac](../site/public/screens/mac/activity.png) | [iPhone](../site/public/screens/iphone/activity.png) | [iPad](../site/public/screens/ipad/activity.png) |
| Cash flow | [Mac](../site/public/screens/mac/cash-flow.png) | [iPhone](../site/public/screens/iphone/cash-flow.png) | [iPad](../site/public/screens/ipad/cash-flow.png) |
| Spending plan | [Mac](../site/public/screens/mac/spending-plan.png) | [iPhone](../site/public/screens/iphone/spending-plan.png) | [iPad](../site/public/screens/ipad/spending-plan.png) |
| Household | [Mac](../site/public/screens/mac/household.png) | [iPhone](../site/public/screens/iphone/household.png) | [iPad](../site/public/screens/ipad/household.png) |
| Group ledgers | [Mac](../site/public/screens/mac/group-ledgers.png) | [iPhone](../site/public/screens/iphone/group-ledgers.png) | [iPad](../site/public/screens/ipad/group-ledgers.png) |
| Net worth | [Mac](../site/public/screens/mac/net-worth.png) | [iPhone](../site/public/screens/iphone/net-worth.png) | [iPad](../site/public/screens/ipad/net-worth.png) |
| Savings goals | [Mac](../site/public/screens/mac/savings-goals.png) | [iPhone](../site/public/screens/iphone/savings-goals.png) | [iPad](../site/public/screens/ipad/savings-goals.png) |
| Debt payoff | [Mac](../site/public/screens/mac/debt-payoff.png) | [iPhone](../site/public/screens/iphone/debt-payoff.png) | [iPad](../site/public/screens/ipad/debt-payoff.png) |
| Emergency fund | [Mac](../site/public/screens/mac/emergency-fund.png) | [iPhone](../site/public/screens/iphone/emergency-fund.png) | [iPad](../site/public/screens/ipad/emergency-fund.png) |
| Mortgage | [Mac](../site/public/screens/mac/mortgage.png) | [iPhone](../site/public/screens/iphone/mortgage.png) | [iPad](../site/public/screens/ipad/mortgage.png) |
| Retirement | [Mac](../site/public/screens/mac/retirement.png) | [iPhone](../site/public/screens/iphone/retirement.png) | [iPad](../site/public/screens/ipad/retirement.png) |
| Welcome | [Mac](../site/public/screens/mac/welcome.png) | [iPhone](../site/public/screens/iphone/welcome.png) | [iPad](../site/public/screens/ipad/welcome.png) |
| Today in dark mode | [Mac](../site/public/screens/mac/today-dark.png) | [iPhone](../site/public/screens/iphone/today-dark.png) | [iPad](../site/public/screens/ipad/today-dark.png) |

## From a receipt to a shared purchase

<p>
  <a href="../site/public/screens/iphone/receipt-preview.png"><img width="31%" src="../site/public/screens/iphone/receipt-preview.png" alt="Preview of the $96 sample receipt"></a>
  <a href="../site/public/screens/iphone/receipt.png"><img width="31%" src="../site/public/screens/iphone/receipt.png" alt="Editable receipt items and split controls"></a>
  <a href="../site/public/screens/iphone/activity-posted.png"><img width="31%" src="../site/public/screens/iphone/activity-posted.png" alt="A single $96 dinner and a matched $186.50 grocery purchase"></a>
</p>

The sample dinner posts at $96 after a tip. An even split gives each person a $48 share. Matching the grocery purchase frees $13.50 from the $200 reserve.

[View the SimpleFIN connection form on iPad](../site/public/screens/ipad/simplefin.png). The sample runs offline. The personal budget can connect through a one-time setup token.

## Capture notes

All amounts and names are fictional. The Mac captures use the app’s SwiftUI root in a temporary AppKit window at 1310 × 845. The iPhone 17 and iPad Air 11-inch (M4) captures are from the iOS 27 simulator at 1206 × 2622 and 1640 × 2360. These are the initial views of scrollable pages. The collection also covers the welcome screen and dark Today on each platform, plus four detail views.

The native [review harness](../app/Tests/Review.swift) opens the sample in isolation. Use `REVIEW=1` with the [build commands](../README.md#run) and pass a page name such as `"Cash flow"` on launch. Use `welcome`, `dark Today` or `post Activity` for the additional states. For receipt views, choose **Receipt → Try a sample receipt** and review the scanned items. Use `live-check bridge` to show the connection form with an empty token field. Always review the entire image before adding it to the public site.

[Back to the project](../README.md) · [Website and publishing](website.md)
