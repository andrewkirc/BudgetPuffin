# BudgetPuffin · Harbor feature checklist

Every feature runs on the sample household in this repository. The clock is fixed at December 18, 2026. Nothing contacts a bank, a card issuer, iCloud or a payment service, and no money moves.

The same list lives inside the app under **Field guide**, where each row has a **Show me** button.

## Getting around

| Device | Navigation | Quick actions |
|---|---|---|
| Mac | Sidebar with every page. **Go** menu, ⌘1 to ⌘9. | Toolbar: Sync, Receipt, Add charge, Appearance. **File** and **Demo** menus. ⌘N charge, ⌘R receipt, ⇧⌘N plan, ⌘U bank update, ⌘B budget, ⌘Z undo. |
| iPad | Tab bar across the top. The sidebar button shows every page. | Floating **Sync**, **Receipt** and **+** in the lower right. |
| iPhone | Five tabs: Today, Activity, Plan, Shared, Long view. Plan switches between Reserved and Cash flow. Long view opens the planning pages, Group ledgers and the Field guide. | Floating **+** above the tab bar. |

**Status** means: *Works* is real logic on sample data. *Simulated* behaves like the real thing, with nothing contacted.

## The three demonstrations

Start each one from **Today → Try a scenario**, or from **Field guide**. Each takes two taps.

| Demonstration | What to watch | Where the result shows |
|---|---|---|
| Shared dinner | An $80.00 hold arrives on Marriott AMEX Business and splits 50/50. It then posts at $96.00 with the tip. It stays one charge: $48.00 each. | Activity (ticket with the POSTED stamp and "was $80.00"), Shared (the tab grows by $48.00), Today. |
| Grocery plan | A $186.50 charge meets the $200.00 plan for Dec 20. The plan is used once and $13.50 returns to spending money. | Plan → Matched to plans ("Counted once"), Activity. |
| Checking shortfall | Spending money is $7,392.00, yet checking reaches −$510.00 on Jun 21. Step one moves the future household payments to their real months, which deepens the gap. Step two models the smallest transfer that covers it. | Today → Two answers, Cash flow. |

**Reset demo** is in the Mac sidebar and Demo menu, at the bottom of Today, in the Field guide and in Long view on iPhone.

## Daily spending

| Feature | Where to try | Status |
|---|---|---|
| Spend today, per weekday, per weekend and the daily average | Today | Works |
| Spending money and checking coverage side by side | Today → Two answers | Works |
| Budget, plan-through date and weekday or weekend weighting, with a live preview | Today → Tune budget. Mac: ⌘B | Works |
| Pending holds, reserves, recurring suggestions and uncertain matches in one queue | Today → Needs a look | Works |
| Undo for every change | The toast after a change. Mac: ⌘Z | Works |

## Checking and cash flow

| Feature | Where to try | Status |
|---|---|---|
| Tide chart with the first shortfall flagged. Touch or point at a day to read it | Cash flow. iPhone: Plan → Cash flow | Works |
| First shortfall, what causes it and the smallest transfer that covers it | Cash flow → First shortfall | Works |
| What-if: sample savings transfer, timing of the household balance, an extra transfer with a date | Cash flow → What if | Works. No money moves |
| Income and bill schedules: add, edit, pause, end date | Cash flow → Income and bills | Works |
| Skip or restore a single date (the sample HOA skips Apr 5) | Cash flow → Every entry → Skip this date | Works |
| Every entry with a running balance, or only the days around the low point | Cash flow → Every entry | Works |

## Bank feed

| Feature | Where to try | Status |
|---|---|---|
| Read-only onboarding in four steps, with no bank password | Activity → Card balances → Review accounts (Connect accounts after a disconnect). Mac: Demo → Connect Accounts | Simulated SimpleFIN |
| Freshness per account, "Pending unavailable", stale and reconnect states | Activity → Card balances. Run a few updates to reach the reconnect | Simulated |
| Holds that post, change amount or drop. Refunds. Duplicates ignored | Activity → Simulate bank update, eight steps | Simulated |
| Review of uncertain matches. Both sides stay counted until you decide | Activity → Needs a look, or Today | Simulated |
| Apple Card file import, with refunds linked and payments left out | Activity → Import Apple Card | Simulated with a sample file |
| Add, edit, re-split, release or remove a charge | Activity → a charge. Mac and iPad show the detail beside the list | Works |
| Work without a connection | Activity → Disconnect | Works |

## Recurring expenses

| Feature | Where to try | Status |
|---|---|---|
| Suggestions found in card history, with the evidence and the effect on the budget | Plan → Looks recurring | Works on sample history |
| Price change on an existing plan (Phone, $65.00 to $68.00) | Plan → Looks recurring | Works |
| Repeats: weekly to yearly, first and last date, pause and resume, credits | Plan → Your plans, Plan an expense | Works |
| Planned amount matched to the real charge, counted once | Plan → Matched to plans | Works |

## Household and shared tab

| Feature | Where to try | Status |
|---|---|---|
| Just me, two of us or family, with editable names | Household. Mac: sidebar footer. iPhone: Shared → Household | Works |
| Separate Apple Accounts and invites | Household | Simulated |
| What stays private and what is shared | Household | Works on this device |
| See what another member would see | Shared → See what Member 2 sees | Works |
| Default split per card. Marriott AMEX Business starts 50/50 | Shared → Auto-split by card | Works |
| Change the split of one charge | Activity → a charge → Edit | Works |
| Due dates, carry to next month, reset a date | Shared → a settlement row → ••• | Works |
| Full and partial payments, oldest balance first | Shared → Record a payment | Works. Local record only |
| Household sync and a due-date request from another device | Shared → Household sync | Simulated |

## Receipts

| Feature | Where to try | Status |
|---|---|---|
| Read a receipt photo or an email screenshot on the device | Receipt → Try the sample receipt | Works with Apple Vision. Sample lines are shown, with a notice, if recognition is unavailable |
| Mac: choose a file (⌘O), drop an image, paste (⇧⌘V) | Receipt (⌘R) | Works |
| iPhone and iPad: Photos, Files, paste, and the camera where the device has one | Receipt | Works. Taking a real photo was not tried |
| Correct the merchant, total and every line. Add and remove lines | Receipt | Works |
| Give each line to one person, some people, everyone or the card default | Receipt → tap a line. Mac and iPad can also drag a line onto a person | Works |
| Discounts, tax and tips shared in proportion, exact to the cent | Receipt | Works |
| Match the receipt to a charge that already posted | Post the dinner, then open Receipt and try the sample | Works |

## The long view

| Feature | Where to try | Status |
|---|---|---|
| Net worth as a waterline, by household or member | Net worth | Works |
| Accounts, holdings with units and prices, set-asides | Net worth → an account | Works. Prices are typed in |
| Savings goals over 3 to 18 months, pooled or separate | Savings goals | Works |
| Debt payoff, extra payments, card payoff without double counting | Debt payoff | Works |
| Liquid reserves and emergency runway, with and without benefits | Safety net | Works |
| Home equity, amortization, extra payments, a second-home example | Home | Works |
| Retirement: two returns, inflation, stop ages, one-time cost or windfall | Retirement | Works |

## Events

| Feature | Where to try | Status |
|---|---|---|
| Travel, wedding and family ledgers with budgets and reuse | Group ledgers. iPhone: Long view → Group ledgers | Works |
| Estimates, guests and cost per guest | Group ledgers → Wedding | Works |
| Weighted shares, treats, currency conversion, refunds | Group ledgers → an entry | Works. Rates are typed in |
| Who owes whom, with full or partial repayments | Group ledgers → Settle up | Works. Local record only |

## What is simulated

- **SimpleFIN.** Sign-in, the setup token and the accounts are stand-ins. The eight bank updates are scripted.
- **Apple Card import.** The file is a sample bundled with the app.
- **Household sync and Apple Accounts.** Changes "from another device" are scripted. Addresses end in example.com.
- **Transfers and payments.** A what-if or a recorded payment changes the forecast only.
- **The clock.** It stays on December 18, 2026.

## Known gaps

- Nothing is saved. Quitting or Reset returns to the sample.
- There are no real connections, quotes or exchange rates.
- One cardholder pays every shared charge. New shared charges all settle on the January date.
- The camera opens safely in Simulator, but taking a real photo was not tried.
- UI tests run on iPhone and iPad. The Mac was checked by building, launching and rendering every page, not by automated clicks.
- iPad landscape and larger text sizes were not reviewed.
- Inventory, donations, PTO, rewards and travel history are out of scope.
