# BudgetPuffin for Mac, iPhone and iPad

> **Historical reference.** This guide describes the original Mac prototype. For Editorial’s implemented Mac, iPhone and iPad workflows, sample totals, simulations and limits, see the [current checklist](README.md).

**Primary question**  How much can I spend, and will checking still cover the next bill? The two answers can disagree. Keep both visible.

## What replaces each spreadsheet task

| Manual task in Numbers | Mac prototype | Production automation and review |
|---|---|---|
| Enter the card balance and track pending charges | Card activity simulates a pending dinner and a final charge with a tip. The bank allocation is illustrative. | Connect cards read-only. Show source, last update, posted amount, holds and coverage separately. Reconcile imported activity against a dated opening balance. |
| Count remaining weekdays and weekends | Daily spending recomputes the allowance when amounts, split or cutoff change. | Recalculate at local midnight. Keep the option to exclude today as Numbers does. Track today’s actual spend separately from tomorrow’s allowance. |
| Copy recurring charges into the next period | Planned expenses creates dated occurrences from amount, first date, frequency and optional end date. | Suggest new rules from history. Confirm changes in price, end dates and irregular bills. Never silently duplicate an existing rule. |
| Replace a planned expense with a charge | Match a charge to a reserve. Simulated groceries replace the Dec 20 occurrence. | Match by merchant, account, date and amount. Support partial payments, refunds and dropped authorizations. Send ambiguous matches to review. |
| Allocate household purchases | Set a default percentage per card in Shared tab. Marriott AMEX Business starts at 50/50. Make one-time exceptions in the charge editor. | Match rules to stable account IDs, support merchant exceptions, handle any payer and allow a manual due-date override. |
| Carry the tab forward on the 21st | Opening amounts are grouped. A December payment can be recorded as received. New shares go to January. | Group by actual due date, track partial payments, match transfers once and roll unpaid amounts forward. Keep personal spending limits separate. |
| Toggle anticipated checking entries and inspect the ending total | Cash flow shows date-by-date movements and the lowest projected closing balance. Toggle savings, change tab timing and model a transfer. | Give each entry an included, expected or cleared state. Replace forecasts as actuals arrive. Flag the first shortfall and its causes, even with a positive closing total. |
| Estimate regular bills, income and savings | The checking forecast includes paychecks, bills and investment transfers from the snapshot. | Support editable income and checking schedules, vital bills, reimbursements and the monthly 30/70 view independently of the multi-month plan. |

## Receipt import and household setup

In Household, edit the cardholder’s display name, add people, or remove unused members to work solo. Sample opening balances can be excluded. Marriott AMEX Business starts with an equal split between the first two members. Additions to the household do not change an existing card rule.

Choose Receipt (⌘R) to drop, paste (⇧⌘V) or open a receipt image. Try the sample with Simulate bank update twice, then select Receipt → Try a sample receipt and match the $96 dinner. Alternatively choose Itemize in Card activity. Scan results are a draft. Check the merchant, total and line prices, especially on cropped or complex screenshots. Use Share with to change individual lines. Assign all leaves proportional charges in place. Sales tax, tips and discounts default to proportional allocation. Saving requires a balanced total. Photos are processed locally and discarded when the editor closes. The prototype retains reviewed charges in memory until quit.

## Money rules to preserve

- Capture the card rule when a charge first arrives. Future rule changes leave that charge alone. If the user overrides a charge, keep the override through posting and tip changes, while subsequent purchases use the card rule. The demo allocates whole cents by largest remainder.

- A charge affects personal spending once. A card payment affects checking once. Never treat the card payment as another purchase.
- For a shared $96 charge at 50%, the bank owes no part of the split. The cardholder owes the issuer $96, consumes $48 of personal budget and expects a $48 reimbursement. Cash flow needs both dates.
- A $200 reserve matched to a $186.50 charge frees $13.50. If a pending hold disappears, restore the unmatched plan unless the user cancels it.
- A confirmed transaction and its former hold are one economic event. Preserve the split and match when the final amount changes.
- A forecasted reimbursement is not a deposit. The demo gives new shared amounts the same January card and settlement date. In production these dates must be independent.
- Keep raw balances, spending since the plan opened, and statement amounts due separate. Paying down a card must not recreate the spending allowance.

## Platform plans

The macOS prototype is the first app in this repository. The iOS and iPadOS apps are planned. The iPad layout and feature priorities are still open.

**Mac** owns planning, reconnecting accounts, matching exceptions, forecast scenarios and household settlement. **iPhone** should open to the daily and weekend figures, the next checking warning, and any charge needing a split. Start with a single private user across devices. Additional member logins, shared records and permissions need a separate decision.

## Planning and events in the Mac prototype

The sidebar now includes Net worth, Savings goals, Debt payoff, Emergency fund, Mortgage, Retirement and Group ledgers. The [planning guide](Planning%20guide.md) covers examples, assumptions, verification and remaining gaps. Inventory, donations, PTO, rewards and travel history stay in Numbers.

## Bank integration experiment

1. See [bank sync research](Bank%20sync%20research.md) for the proposed app-only SimpleFIN pilot. Keep the prototype disconnected until the pilot is authorized.
2. Process [transaction updates](https://plaid.com/docs/transactions/) by cursor, applying additions, modifications and removals together after all pages arrive. Use the provider's previous pending ID when available. Preserve manual edits. Review uncertain matches.
3. Validate coverage with one card and one checking account before expanding. Check posted balance, holds, statement obligations and actual refresh times against the issuer. Plaid documents institution-dependent updates and gaps in pending coverage, including Capital One. Offer manual holds with a match or release action.
4. Run beside Numbers for one complete settlement cycle. Reconcile the budget remainder, each person's share, the amount due on the 21st and the forecast low. Explain discrepancies before relying on an alert.

The demo fixes the clock at Dec 18, 2026. The branch uses sample balances, expenses and forecast entries. Edits live in memory.
