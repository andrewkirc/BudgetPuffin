# BudgetPuffin · Editorial

A local, native SwiftUI prototype for Mac, iPhone and iPad. It starts on Friday, December 18, 2026 with the repository’s fictional household. Every launch starts fresh. Nothing is sent to a bank or another person.

[Mac](Editorial%20renders/Mac.png) · [iPhone](Editorial%20renders/iPhone.png) · [iPad](Editorial%20renders/iPad.png) · [Dark mode](Editorial%20renders/iPhone-dark.png)

## Run

Use Apple Silicon, Xcode with macOS and iPhone Simulator SDKs, and the installed iOS 27.0 runtime for the assigned devices. Run from this checkout.

```sh
sh Tests/run.sh
./build.sh mac
./launch.sh mac
./build.sh sim
./launch.sh phone
./launch.sh tablet
```

The script compiles with Swift 5 language mode and ad hoc signs the local apps. Deployment targets are macOS 15 and iOS 18. Build products and module caches live in `.build/editorial/` inside this worktree. The build always uses the tracked sample seed. No Xcode project, DerivedData, external packages, network or developer account is required.

| Target | Bundle ID | Assigned simulator |
| --- | --- | --- |
| Mac | local.budgetpuffin.editorial.mac | Native |
| iPhone 17 | local.budgetpuffin.editorial.mobile | 2E54381E-7DE2-48B1-A440-D5AC808EA89E |
| iPad Air 11-inch (M4) | local.budgetpuffin.editorial.mobile | 519F7058-8788-4C81-A548-9E078206CF07 |

The launch helper installs on the specified simulator only. On Xcode 27, select that device in Device Hub to view its screen. Use **Switch to compact window** for a separate window. To run on another machine, replace the two UDIDs in your local launch script with your own simulator IDs.

## Three quick checks

1. **Today** shows $13.29 for Friday and $198 for a two-day weekend. The budget has $7,392 left. Checking still falls to −$510 on June 21 before closing at $1,415. Select **Try $510.00 transfer** to bring the low to zero. Undo restores the warning.
2. Select **Simulate update** twice. The $80 Marriott AMEX Business hold becomes one $96 dinner, including tip. Each person’s share changes from $40 to $48. Open **Receipt → Try a sample receipt → Match Dinner → Update charge** to attach the six lines.
3. Simulate one more update. Groceries replace a $200 reserve with $186.50, freeing $13.50. Replay to check for duplicates. After dinner and groceries the personal remainder is $7,357.50.

On Mac, ⌘U simulates an update, ⌘N adds a charge, ⌘R opens a receipt, ⌘P plans an expense and ⌘1–9 switches pages in sidebar order. On iPhone, use the bottom tabs, **More**, and the plus menu. The profile menu on Mac and iPad or **More** on iPhone offers **Try a scenario**, **Reset demo** and appearance options. A scenario restarts the spending and bank sample while keeping members, card rules, planning and group events. Reset clears everything except the current appearance.

## Feature checklist

| Where | Try it |
| --- | --- |
| Today → date range | Change the budget, opening checking, allowance start, cutoff or weekend weight. Today is included by default. Turn it off to count from tomorrow. The daily average is a separate equal-weight alternative. |
| Cash flow | Scrub the chart or hover on Mac. See daily closes, first shortfall, causes and running balances. Filter around the low, change transfers and settlement timing. **Schedules** edits repeating income or bills. The row menu marks an occurrence cleared or skipped. **Monthly** compares the 30/70 allocation. |
| Activity | **Connect accounts** previews read-only SimpleFIN mappings. Simulate an update, review card freshness and pending coverage, expire access in Manage, then reconnect. Import the sample Apple Card statement and choose whether to use the gift reserve. |
| Activity → transactions | Adjust, post or release a hold. Override shares, change a due date, apply a reserve or record a full refund. For uncertain matching, manually add a Marriott dinner before the first feed update and review the suggested match. |
| Spending plan | Review suggestions from posted charges. Edit a repeat, pause a rule or record an occurrence from **By date**. A matched hold releases one reserve and dropping it restores that occurrence. |
| Household → Set up | Choose solo, couple or family and edit names. Select shared or private access for each member and preview simulated sync across separate Apple Accounts. Configure default splits, carry December into January or record a partial settlement. |
| Receipt or Activity → Itemize | Use a photo or email screenshot. On Mac, choose a file, drop it or paste with ⇧⌘V. Correct detected lines and assign individuals or groups. Tax, tips and discounts can follow each person’s subtotal. Saving requires balanced cents. |
| Net worth and Savings goals | Switch ownership, change a holding’s units or price, lock cash, set targets and compare pooled versus separate funding over different horizons. |
| Debt payoff and Emergency fund | Try extra payments, utilization, posted card debt, liquid card reserves, prepaid bills, benefits and runway. |
| Mortgage and Retirement | Compare the second home, change ownership or extra payments and inspect annual amortization and equity. Compare returns, contributions, stop ages, inflation and one-off changes. |
| Group ledgers | Reuse the travel, wedding and family examples. Edit guests, estimates, budgets, exchange rates, treats and split weights. Post a refund or record all or part of a suggested repayment. |

## Boundaries and evidence

- All bank events, balance refresh times, statement imports, account permissions, household sharing, deposits and transfers are simulations. There is no live sync, persistent store, sign-in, payment, purchase, quote source, file-based statement import or workbook access. The sample clock does not roll at midnight.
- The start date sets the first day sharing the remaining allowance. Opening balances, recorded purchases and reserves are anchored to the sample. The cutoff runs through June 30, 2027. The checking estimate spreads the greater of the budget and commitments over included January–June 21sts. A window ending before January 21 omits those payments. Other members’ shares are billed in January and reimbursed on their own dates. Partial payments apply oldest first. A forecast receipt is an assumption.
- Repeats suggest the most recent personal share, using the gap between recent purchases on the same card where possible. Confirm dates and amounts. Matching consumes a whole reserve. Card refunds reverse a full charge. Group ledger refunds are manual. Group debts and long-term projections stay separate from daily spending.
- Apple Vision runs locally. For the built-in receipt, reviewed sample lines are available if recognition fails. Real scans need review. No receipt image is persisted. Inventory, donations, PTO, rewards and travel history are excluded.
- Four command-line suites cover the spending, planning, receipt, event, bank and forecast models. They include 500 weighted currency settlement cases. Mac UI checks exercised transfer and undo, the three feed events, six-line Vision receipt matching and a partial household settlement. Simulator checks covered transfer and undo on both devices, light and dark layouts, larger phone type, activity, and tablet projections and ledgers. No physical-device, exhaustive VoiceOver or real photo library tests were run.
- The sample-only [render set](Editorial%20renders) uses native AppKit and simulator captures. For development, `REVIEW=1 ./build.sh mac` adds an opt-in snapshot harness in a separate build directory. Launch the review copy with `mkdir -p .build/review && open -n --env EDITORIAL_SNAPSHOTS="$PWD/.build/review" .build/editorial/mac-review/*.app --args dark`. It captures only its own content views and quits after the last one. Standard builds exclude this harness.

[Calculation background](Planning%20guide.md) · [Feature history](Feature%20map.md) · [Bank research](Bank%20sync%20research.md) · [Product](PRODUCT.md) · [Design](DESIGN.md)
