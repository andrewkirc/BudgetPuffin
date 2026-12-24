# BudgetPuffin

**Coming soon to Mac, iPhone and iPad.** BudgetPuffin shows what you can spend today alongside the bills your checking account needs to cover.

[Explore the website](https://budgetpuffin.com/) · [Mozilla Public License 2.0](LICENSE) · [Redistribution and contributions](LICENSING.md)

[Browse all 43 screenshots](docs/screenshots.md) · [Run the apps](#run) · [Try the sample](#three-quick-checks-in-the-sample) · [Feature checklist](#feature-checklist)

[![Today on Mac shows a $13.29 Friday allowance, $198 per weekend and a $510 checking shortfall on June 21](site/public/screens/mac/today.png)](site/public/screens/mac/today.png)

In this fictional household, **$7,392 remains in the spending plan**. A card payment still takes checking **$510 below zero** on June 21. Try a transfer in the forecast to see how much would close the gap.

<p>
  <a href="site/public/screens/iphone/today-dark.png"><img width="27%" src="site/public/screens/iphone/today-dark.png" alt="iPhone in dark mode with weekday and weekend allowances"></a>
  <a href="site/public/screens/iphone/receipt.png"><img width="27%" src="site/public/screens/iphone/receipt.png" alt="iPhone itemizing a $96 dinner with one split per line"></a>
  <a href="site/public/screens/ipad/retirement.png"><img width="41%" src="site/public/screens/ipad/retirement.png" alt="iPad comparing retirement projections and monthly contributions"></a>
</p>

On **iPhone**, check today's allowance or split a dinner receipt by item. On **iPad**, change contributions and compare two retirement projections. Select any screenshot to see it at full size.

[Banking](docs/guides/banking.md) · [Household statements](docs/guides/sharing.md) · [Encrypted backups](docs/guides/backup.md) · [Builds and releases](docs/distribution.md) · [Documentation index](docs/README.md)

## First launch

- **Connect my banks** opens SimpleFIN Bridge in your browser. Link your institutions and copy a single setup token. Choose **Paste & Connect** in BudgetPuffin. It suggests what each USD account is for and asks about the ones it can’t tell. A Bridge subscription and supported institution are required.
- **Set up manually** starts with the opening checking balance. Enter your income and bills in the same review screen. You can connect banks later in **Activity**.
- **Review payments** before your first estimate. Items under **Not included yet** don’t count until you include them. Edit payment amounts, dates and repeats, leave out a suggestion or add anything missing. **Today** shows what you can spend today, per weekday, per two-day weekend and per day on average.
- Use **Card payments** to rename cards, add cards and set opening balances and payment dates. Purchases are personal by default. Add people and choose any automatic splits in **Tabs**.
- **Explore a sample household** opens the offline December 18, 2026 scenario. The demonstration never uses your bank connection. Choose **Back to my budget** in **Settings**, the sidebar or **More** to leave it. Only sample edits reset on quit.
- **Import encrypted backup** opens a separate copy on a device without an existing budget.

[Welcome screen](site/public/screens/iphone/welcome.png) · [SimpleFIN setup](site/public/screens/ipad/simplefin.png) · [Posted charges](site/public/screens/iphone/activity-posted.png) · [Tabs](site/public/screens/mac/tabs.png)

## Settings and starting over

Open **Settings** from the sidebar on Mac or iPad, or **More → Settings** in a compact layout. On Mac, you can also press **⌘,**. Settings brings together appearance, budget dates and balances, household, cards, bank accounts, backups and the sample household. Choose **About BudgetPuffin → Changelog** to read what changed in each version, even offline.

To test onboarding again, open your personal budget and choose **Settings → Erase and start over… → Erase all local data**. [Export an encrypted backup](docs/guides/backup.md) first if you want to keep a copy. Erasing removes the budget and local recovery copies, Keychain credentials and sharing preferences on this device. It restores System appearance and immediately opens the welcome screen. Exported files, other devices, existing iCloud shares and SimpleFIN Bridge authorizations stay in place.

## Run

Use Apple Silicon, Xcode with macOS and iPhone Simulator SDKs, and the installed iOS 27.0 runtime for the assigned devices. Run from this checkout.

```sh
sh app/Tests/run.sh
./app/scripts/build.sh mac
./app/scripts/launch.sh mac
./app/scripts/build.sh sim
./app/scripts/launch.sh phone
./app/scripts/launch.sh tablet
```

Root `Makefile` shortcuts are also available: `make test`, `make mac`, `make sim`, `make launch-mac` and `make test-site`.

The script uses Swift 5 language mode and ad hoc signs local apps. The minimum targets are macOS 15 and iOS/iPadOS 18. Products and caches live under `.build/budgetpuffin/`. The iPhone Duo layout needs Xcode 27.1 or later to build and iOS 27.1 to run. No Xcode project, external packages or Apple Developer account are needed to run locally. `./app/scripts/build.sh device` cross-compiles the universal device app. A physical device requires provisioning. The [app workflow](.github/workflows/budgetpuffin.yml) builds app changes and produces a GitHub Release when a new version is merged to `main` or tagged. The [website workflow](.github/workflows/website.yml) publishes validated changes to `site/public/` on `main`. See [installation, signing and notarization](docs/distribution.md).

| Target | Bundle ID | Assigned simulator |
| --- | --- | --- |
| Mac | local.budgetpuffin.mac | Native |
| iPhone 17 | local.budgetpuffin.mobile | 2E54381E-7DE2-48B1-A440-D5AC808EA89E |
| iPad Air 11-inch (M4) | local.budgetpuffin.mobile | 519F7058-8788-4C81-A548-9E078206CF07 |

The launch helper installs on the specified simulator only. On Xcode 27, select that device in Device Hub to view its screen. Use **Switch to compact window** for a separate window. To run on another machine, replace the two UDIDs in your local `app/scripts/launch.sh` with your own simulator IDs.

## Three quick checks in the sample

1. **Today** shows $13.29 for Friday and $198 for a two-day weekend. The budget has $7,392 left. Checking still falls to −$510 on June 21 before closing at $1,415. Open **Ledger** and select **Try $510.00, all of it** to bring the low to zero. **Undo** in the What-if banner restores the warning.
2. Select **Simulate update** twice. The $80 hold on the shared card becomes one $96 dinner, including tip. Each person’s share changes from $40 to $48. Open **Receipt → Try a sample**, choose **Match** beside Dinner and then **Update purchase** to attach the six lines.
3. Simulate one more update. Groceries replace $200 planned with $186.50, freeing $13.50. Replay to check for duplicates. After dinner and groceries the personal remainder is $7,357.50.

On Mac, ⌘U opens or refreshes the bank connection in a personal budget and simulates an update in the sample, ⌘N adds a purchase, ⌘B adds a bill or income, ⌘R opens a receipt, ⌘P plans a purchase, ⌘Z takes back your last change while its message is showing and ⌘1–9 switches pages in sidebar order. The **File** menu lists the shortcuts for adding and refreshing. On iPhone, use the bottom tabs, **More**, and the plus menu. On an open iPhone Duo, a page shows its summary on one side of the fold and the rest on the other. Open **Settings** in the sample for **Try a scenario**, **Reset demo** and appearance options. A scenario restarts the spending and bank sample while keeping members, card rules, planning and group events. **Reset demo** discards sample edits and keeps your appearance and personal budget.

## Feature checklist

| Where | Try it |
| --- | --- |
| Today → date range | Adjust the amount to always keep in checking, the checking balance, allowance start, cutoff or weekend weight. Today is included by default. Turn it off to count from tomorrow. The daily average is a separate equal-weight alternative. |
| Ledger | Read past, today and upcoming entries in one list with a running balance. In a personal budget, look ahead 1, 3 or 6 months, or 1 or 2 years, and set your everyday spending for later months. Touch a day on the chart, or point at one and click to keep it on Mac, then select **Show in list**. Search by name, amount, date or the bank’s own words, filter, or select **Go to date**. **What if?** tries a transfer from savings. The row menu edits an entry, marks it paid or skips it. Select a bank entry to see its details, make it a bill or match it to one. **Monthly** shows money in, money out, the lowest day and the ending balance. **Schedules** groups income and bills with an average month for each. Change one payment’s date or amount, or that one and every later one. Paid ones stay as they were. |
| Activity | Link SimpleFIN, inspect source timestamps and pending coverage, match checking entries or import a Wallet CSV. Pull down on iPhone or iPad to refresh, and search by name, amount, date or the bank’s own words. **To review** asks about the few entries the bank leaves unclear. **Sorted for you** lists the ones the app settled, each with **Change**. In the sample, expire access and reconnect or try the sample statement. |
| Activity → purchases | Tap a purchase to edit it, settle one that isn’t final yet, or change its split and due date. Use its menu to itemize or record a refund, and swipe to delete. For uncertain matching, manually add a dinner on the shared card before the first feed update and review the suggested match. |
| Spending plan | Review suggestions from posted charges. Edit a repeat, pause a rule or record an occurrence from **By date**. A matched hold releases one reserve and dropping it restores that occurrence. |
| Tabs | See what each person owes you and what you owe them. Use **Split an expense** for a bill anyone paid, or pick a recent bank purchase, and split it equally or by amounts, percentages or shares. Open a person for their history, then settle all or part or send a summary by message. |
| Tabs → Set up | Rename or remove people, choose cards you always split and open **Statement files and iCloud** to export a read-only copy or invite one Apple Account in a provisioned CloudKit build. |
| Receipt or Activity → Itemize | Take a photo on a camera-equipped phone or tablet, or choose an existing photo or email screenshot. On Mac, choose a file, drop it or paste with ⇧⌘V. Correct detected lines and assign individuals or groups. Tax, tips and discounts can follow each person’s subtotal. Saving requires balanced cents. |
| Savings and Goals | See what you have, how it changed and where it’s heading on one chart. Pick 1 to 20 years or until you retire, show only savings or investments, or compare another return. Change a holding’s units or price, or see what a linked investment account holds. Give a goal an amount and a date and see whether you’re on track. |
| Debt payoff and Emergency fund | Try extra payments and see the months and interest saved. Loans from your bank keep what you owe up to date. See how long your cash would last without income, after card balances, with bills paid ahead or with benefits. Start from your recurring bills. |
| Mortgage and Retirement | Compare the second home, change ownership or extra payments and inspect annual amortization and equity. Compare returns, contributions, stop ages, inflation and one-off changes. |
| Tabs → Events | Reuse the travel, wedding and family examples. Edit guests, estimates, budgets, exchange rates, treats and split weights. Post a refund or record all or part of a suggested repayment. In **Details**, choose **This is…** beside a guest you already share a tab with. |

## How the numbers work

A personal budget starts with take-home income for this period, then deducts bills, savings, other spending and planned purchases. The estimate also accounts for when payments leave checking. If spending the full remainder would take checking below the amount you always keep there, the app reduces the allowance. Setup asks for that amount and suggests $500. **Today → Adjust** previews changes to it and the weekend share. Tap today’s amount to see how it was worked out. Only the offline sample uses a fixed spending target.

- Purchases and credits in the selected period count once against personal spending. Unmatched planned expenses reserve money. A matched occurrence is fully replaced by the actual share. Releasing a hold restores the occurrence. A card payment reduces debt separately from spending. The weekend figure covers two days.
- Monthly budgets renew on the first. Turn off automatic renewal in **Edit budget** to choose a custom purchase start and cutoff. A separate date controls which remaining days divide the allowance. The app refreshes the day when active and on return. A past custom cutoff requires a new period.
- The allowance checks through the cutoff or at least 31 days ahead. **Ledger** can show up to two years, and looking further ahead never changes the allowance. After this period, everyday spending is an estimate, drawn with a dashed line. It’s what your repeating income leaves each month after bills and planned purchases. If they leave nothing, it’s the pace of this period’s spending, and the page says so. Select **Everyday** in **Ledger** to set your own amount.
- The forecast plans a payment for each card on the day you choose, initially the 21st. In shorter months, it moves to the last day when necessary. A linked card with enough history plans for its last statement, less what you’ve paid. Newer purchases wait a month. Two equal payments in a row count as a monthly installment. Without that history, it plans for the full balance, including purchases that aren’t final. Banks don’t send the statement date, so the app assumes about 25 days before the payment day. The amount can be well off. **Activity → Card payments → Plan to pay** lets you choose the full balance, a fixed amount or your own schedule instead.
- A payment to a linked card moves money and isn’t spending. If the bank doesn’t say where a payment went, it counts as money out until the card shows it. When the card shows a payment before checking does, the app holds that amount as **On its way** until checking shows it, or for seven days. A simulated transfer changes the forecast only.
- A manual opening checking amount precedes activity on its opening date. Cleared schedules, recorded checking payments and settlements change it once. Late manual bills stay reserved. Overdue income and overdue household receipts are excluded until recorded or rescheduled. Linked checking uses the bank’s balance. Check for already-posted amounts before keeping a forecast occurrence. Select the available balance in **Ledger** when the bank supplies it and it better represents your checking holds.
- An edit to a bill or income starts with its next open payment. Paid, skipped and bank-matched payments keep their place and count once, even after the date or amount changes. Pausing or removing a series keeps payments already made in the totals.
- Receipt lines are allocated to the cent. Vision runs locally. Review the merchant, amount, line prices, tax, discounts and assignments. Only saved itemization is retained. Receipt images are discarded. Full refunds reverse the original shares.
- A tab is one balance per person across shared purchases, bills they paid, events and payments. When someone else pays, only your share counts as your spending and nothing leaves a card or checking until you pay them back. A payment settles the oldest shares first. Paying too much leaves a credit. Paying someone back is never counted as spending again.
- Mark a repeating payment **Save into** an account and its balance rises when the payment clears. Undo takes the same amount back out. Savings and investment accounts linked to a bank use the bank’s balance instead, so a transfer never counts twice. In the sample, clearing a payment changes no balances.
- Savings keeps one balance per account per day to draw its history. The forecast adds each account’s monthly amount at the start of the month and grows it at that account’s yearly return. A return of 8.5% means exactly 8.5% after a full year. One-time money on the Retirement page arrives after the number of full years you enter. Taxes and withdrawals are left out.
- Payments can go around a group until everyone in an event is even. Costs kept inside the event then stop counting on their own. Purchases and bills that also count in your budget stay open on every page and in the forecast until you choose **Even these out** in the event. That adds a line to each person’s history and never changes checking.
- Costs kept inside an event appear in your tabs but have no due date, so they stay out of the checking forecast and daily allowance. A linked investment account’s balance and list of holdings come from the bank. Prices you enter yourself, exchange rates and return assumptions don’t. No payment, purchase, trade, reimbursement or savings transfer moves money. A what-if transfer disappears on relaunch. Inventory, donation tracking, PTO, rewards and travel history are outside scope.

## Storage and sharing

Each device stores one personal budget. CryptoKit encrypts it with AES-GCM using a local Keychain key. Atomic saves preserve one previous encrypted revision. If opening fails, the app offers retry and recovery where possible. It will not silently replace a budget. Export an [encrypted backup](docs/guides/backup.md) before changing builds or devices. A signed sandboxed Mac build and the local development build can use different storage locations.

Read-only household statements are private by default. A manually exported statement file is readable by anyone with a copy. [CloudKit invitations](docs/guides/sharing.md) require signed builds and a configured container. Each participant sees only the statement for which they were invited. The full personal budget and bank connection are local to each device.

## Verification

For [optional live SimpleFIN testing](docs/simplefin-testing.md), start with `sh app/Tests/feed.sh --live status`. Each developer can reuse one test connection across worktrees on their Mac. The default `--live check` shows full institution and account names with classifications. Use `--live counts` for a summary without names.

`sh app/Tests/run.sh` runs the offline Swift suites covering planning, allocations, receipt parsing, sample banking, forecasts, personal persistence, member privacy, encrypted backups, SimpleFIN and CSV import. `sh app/Tests/feed.sh --demo` additionally exercises the [public Bridge demo](https://beta-bridge.simplefin.org/info/developers) without a personal token. It requires network access and is excluded from CI.

Native QA included Mac and simulator launches, encrypted save and reopen, and the synthetic $96 dinner and $186.50 grocery match. Compare the [current screenshot gallery](docs/screenshots.md) with the [original prototype captures](docs/archive/prototype-renders). The optional `REVIEW=1` builds use isolated temporary budget data. Launch with `storage-check` to verify Keychain storage, `live-check Activity` to review groceries, `live-check resolve` to match them or `live-check bridge` to see the connection form. Review hooks are excluded from normal builds.

Personal bank coverage, physical-device camera capture, signed distribution, notarization and delivery between two Apple Accounts need separate verification with the relevant accounts and hardware. The [release guide](docs/distribution.md) lists the required configuration.

[Website and publishing](docs/website.md) · [Historical calculation background](docs/archive/planning-guide.md) · [Feature history](docs/archive/feature-map.md) · [Bank research](docs/archive/bank-sync-research.md) · [Delivery plan](docs/archive/implementation-plan.md) · [Product](docs/product.md) · [Design](docs/design.md)
