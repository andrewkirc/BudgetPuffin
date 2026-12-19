# BudgetPuffin for Mac, iPhone and iPad

**Primary question**  How much can I spend, and will checking still cover the next bill? The two answers can disagree. Keep both visible.

## What replaces each spreadsheet task

| Manual task in Numbers | Prototype on Mac, iPhone and iPad | Production automation and review |
|---|---|---|
| Enter the card balance and track pending charges | Activity runs a scripted bank feed: a pending dinner, its posting with a tip, duplicates, a dropped hold, a refund, an uncertain match and a reconnect. Each account shows its source, freshness and whether pending charges are available. Onboarding, SimpleFIN and the Apple Card import are simulated. | Connect cards read-only. Show source, last update, posted amount, holds and coverage separately. Reconcile imported activity against a dated opening balance. |
| Count remaining weekdays and weekends | Today recomputes the allowance when the budget, the plan-through date or the weekday and weekend weighting change. | Recalculate at local midnight. Keep the option to exclude today as Numbers does. Track today’s actual spend separately from tomorrow’s allowance. |
| Copy recurring charges into the next period | Plan creates dated occurrences from amount, first date, frequency and optional end date. It suggests new plans and price changes from sample card history, and never creates a second plan for the same expense. | Suggest new rules from history. Confirm changes in price, end dates and irregular bills. Never silently duplicate an existing rule. |
| Replace a planned expense with a charge | A charge matches a reserve by merchant, date and amount. Simulated groceries replace the Dec 20 occurrence and free $13.50. An uncertain match waits in review with both sides still counted. | Match by merchant, account, date and amount. Support partial payments, refunds and dropped authorizations. Send ambiguous matches to review. |
| Allocate household purchases | Set a default percentage per card in Shared tab. Marriott AMEX Business starts at 50/50. Make one-time exceptions in the charge editor. | Match rules to stable account IDs, support merchant exceptions, handle any payer and allow a manual due-date override. |
| Carry the tab forward on the 21st | The Shared tab groups what is owed by due date. Record full or partial payments, oldest first. Change a due date or carry an amount to the next month. New shares go to January. | Group by actual due date, track partial payments, match transfers once and roll unpaid amounts forward. Keep personal spending limits separate. |
| Toggle anticipated checking entries and inspect the ending total | Cash flow draws checking as a tide chart with every entry and a running balance. It flags the first shortfall, names its causes and the smallest transfer that covers it. Toggle savings, change tab timing and model a dated transfer. | Give each entry an included, expected or cleared state. Replace forecasts as actuals arrive. Flag the first shortfall and its causes, even with a positive closing total. |
| Estimate regular bills, income and savings | Income and bills are editable schedules. Add, pause or end one, and skip a single date. | Support editable income and checking schedules, vital bills, reimbursements and the monthly 30/70 view independently of the multi-month plan. |

## Receipt import and household setup

In Household, choose Just me, Two of us or Family. Edit display names, add people, or remove unused members. Each person has a simulated Apple Account seat, and the cardholder chooses what stays private. Sample opening balances can be excluded. Marriott AMEX Business starts with an equal split between the first two members. Additions to the household do not change an existing card rule.

On the Mac choose Receipt (⌘R) to drop, paste (⇧⌘V) or open (⌘O) a receipt image. On iPhone and iPad use Photos, Files or paste. Try the sample with Simulate bank update twice, then select Receipt → Try a sample receipt and match the $96 dinner. Alternatively choose Itemize in Card activity. Scan results are a draft. Check the merchant, total and line prices, especially on cropped or complex screenshots. Use Share with to change individual lines. Assign all leaves proportional charges in place. Sales tax, tips and discounts default to proportional allocation. Saving requires a balanced total. Photos are processed locally and discarded when the editor closes. The prototype retains reviewed charges in memory until quit.

## Money rules to preserve

- Capture the card rule when a charge first arrives. Future rule changes leave that charge alone. If the user overrides a charge, keep the override through posting and tip changes, while subsequent purchases use the card rule. The demo allocates whole cents by largest remainder.

- A charge affects personal spending once. A card payment affects checking once. Never treat the card payment as another purchase.
- For a shared $96 charge at 50%, the bank owes no part of the split. The cardholder owes the issuer $96, consumes $48 of personal budget and expects a $48 reimbursement. Cash flow needs both dates.
- A $200 reserve matched to a $186.50 charge frees $13.50. If a pending hold disappears, restore the unmatched plan unless the user cancels it.
- A confirmed transaction and its former hold are one economic event. Preserve the split and match when the final amount changes.
- A forecasted reimbursement is not a deposit. The demo gives new shared amounts the same January card and settlement date. In production these dates must be independent.
- Keep raw balances, spending since the plan opened, and statement amounts due separate. Paying down a card must not recreate the spending allowance.

## Platform plans

The Harbor design runs on all three devices from one SwiftUI target. Every feature is available on each device. The layout changes with the space.

**Mac** uses the full window for planning, reconnecting accounts, matching exceptions, forecast scenarios and household settlement, with a sidebar, menus and tables. **iPhone** opens to the daily and weekend figures, the next checking warning, and anything that needs a decision, all within reach of one thumb. **iPad** shows two panes with large targets, suited to two people looking at the shared tab together. Member logins and shared records are simulated on one device. Real sync and permissions still need a separate decision.

## Planning and events

The long view includes Net worth, Savings goals, Debt payoff, Safety net, Home, Retirement and Group ledgers. The [planning guide](Planning%20guide.md) covers examples, assumptions, verification and remaining gaps. Inventory, donations, PTO, rewards and travel history are out of scope.

## Bank integration experiment

1. See [bank sync research](Bank%20sync%20research.md) for the proposed app-only SimpleFIN pilot. Keep the prototype disconnected until the pilot is authorized.
2. Process [transaction updates](https://plaid.com/docs/transactions/) by cursor, applying additions, modifications and removals together after all pages arrive. Use the provider's previous pending ID when available. Preserve manual edits. Review uncertain matches.
3. Validate coverage with one card and one checking account before expanding. Check posted balance, holds, statement obligations and actual refresh times against the issuer. Plaid documents institution-dependent updates and gaps in pending coverage, including Capital One. Offer manual holds with a match or release action.
4. Run beside Numbers for one complete settlement cycle. Reconcile the budget remainder, each person's share, the amount due on the 21st and the forecast low. Explain discrepancies before relying on an alert.

The demo fixes the clock at Dec 18, 2026. The branch uses sample balances, expenses and forecast entries. Edits live in memory.
