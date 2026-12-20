# Banking in BudgetPuffin

The personal budget supports read-only SimpleFIN Bridge connections and local Apple Card CSV imports. The sample household stays offline. Nothing in Activity initiates a payment or transfer.

## Set up your cards

A new budget starts with **Card 1**. Open **Activity → Card payments** to rename it or add more cards. Use a distinct nickname for each card. Renaming a card keeps its transactions, payment settings, bank connection and split rules together.

Adding household members leaves purchases personal. To share future purchases, choose a card in **Household → Card defaults** before importing. To stop sharing new charges, select the card and choose **Turn off auto-split**.

## Connect checking and cards

1. Choose **Connect my banks** at startup or **Connect accounts** in Activity. Select **Continue with SimpleFIN**. Sign in at [SimpleFIN Bridge](https://bridge.simplefin.org/simplefin/create), check coverage and subscription terms, and choose your institutions. Authenticate in your browser.
2. Copy one setup token for this device, return to BudgetPuffin and choose the **Paste** button, or type the token into **Setup token** and choose **Connect**. Never paste a bank password. The app exchanges the token for read-only access and shows the accounts grouped by institution. A token can only be claimed once. The saved access key stays in Keychain.
3. Check the suggested assignments. Choose at least one USD checking account and one destination per card. Several checking accounts add up to one checking balance. Matched transfers between checking accounts don’t count as income or spending. If something needs fixing, check the message above **Find income and bills**. If a **Show** button appears, choose it to go to the account. Use **Savings** or **Investment** to help recognize transfers. Use **Loan** for an auto, student, personal or mortgage loan you repay from checking. Repeating checking payments that land in the loan are suggested as one bill each, and money drawn from the loan isn't suggested as income. The loan's balance and activity aren't imported, and BudgetPuffin remembers the choice the next time you update accounts. Enter the loan balance yourself in **Debt payoff**, or in **Mortgage** for a home loan. Leave unrelated accounts on **Skip**. When a bank has at least two open accounts without a saved mapping or prior imports, **Set all** appears next to its name. It changes only those eligible accounts. Only **Skip all** clears their Checking, Investment and Loan choices. You can still change each account individually. Check the balance, date and debt sign with the issuer. A negative card balance represents debt.
4. **Find income and bills** checks up to 89 days of history for patterns in two requests. The amount of history varies by institution. Only activity in the current budget period is imported during setup. The reported checking balance replaces the manual balance.
5. Check the suggested income, bills, savings, card payoff dates and planned purchases. Select a row for history and edits. Confirm uncertain pay dates or add income manually. Leave out incorrect suggestions. Confirm to see your estimate. Later, use **Cash flow → Schedules**, **Spending plan** and **Card payments** to adjust your plan.

### Investment and retirement accounts

Choose **Investment** for brokerage, robo-advisor, IRA, 401(k) and similar accounts, such as Betterment or Robinhood. The app doesn't pick this for you. Choose it for each account you want to use.

- A repeating transfer from checking into an investment account is suggested as savings. That means money set aside, not a bill. You can still edit or leave it out on the review screen.
- Confirmed transfers from an investment account into checking are excluded from income.
- An account set to **Investment** isn't counted as checking, card debt or money to spend. You still need at least one checking account.
- Activity inside the account, such as trades, dividends, fees and employer contributions, never becomes its own suggestion. The app doesn't track holdings, performance or the investment balance.

Limits:

- For savings and investment accounts, the app looks for equal amounts within five days. Delayed transfers, split deposits and slightly different amounts may be flagged for review. Check possible transfers under **Income**, **Checking bills** and **Savings** before confirming.
- The app also considers the wording of checking transactions. A trade or dividend that happens to equal an unrelated checking payment within five days can be mistaken for a transfer. Check each suggestion before you confirm it.
- The choice applies only to this setup. It isn't saved. When you reopen account setup, choose **Investment** again for those accounts, as you would for **Savings**.
- After setup, only the confirmed savings schedule knows about the transfer. A one-off contribution from checking with no matching schedule counts as checking spending, as a one-off savings transfer does. Add a schedule or match it in **Checking activity**.
- Like any account in the list, the account's name and latest balance are kept with the connection details. They aren't added to any total.

To link another institution, choose **Add another bank** in the account list and link it in Bridge. Return to BudgetPuffin, refresh if needed and review the new accounts. The same connection covers multiple banks. You can reopen this flow from **Activity → Add a bank or find payments**. If you disconnect or revoke access, reconnect with a fresh token.

**Refresh** or ⌘U checks for updates. With automatic refresh enabled, the app checks on launch, on return and while active when the previous attempt was at least six hours ago. It catches up after being closed. An issuer might update only daily. The requested windows overlap by at least five days, stay below 45 days and use up to four requests per refresh. The app limits this budget to 24 account requests per rolling day. Refresh again if older activity remains. See the [Bridge developer guide](https://beta-bridge.simplefin.org/info/developers).

## Review activity

- **Accounts** shows each issuer's balance timestamp, available balance if supplied and whether pending activity has ever been observed. Only known holds are included. Check how each issuer treats holds before relying on the totals. Missing data or an issuer error keeps the previous balance.
- **Review** appears for possible duplicates, matching reserves, payments and credits. Link an earlier purchase to keep its receipt and split. A changed amount posts as an adjustment. A matching reserve returns to the plan when a hold is removed. A full refund reverses the original allocations. Payments reduce debt without increasing the spending allowance.
- If the bank changes a hold's ID, check possible matches manually. The [SimpleFIN protocol](https://www.simplefin.org/protocol.html) does not promise a link between the two IDs. After seven days of confirmed absence from a fresh feed, a simple unmatched hold expires. Check edited or itemized holds manually. Use **Skipped imports** to review a skipped or removed purchase again.
- **Checking activity** lets you match a posted transaction to an uncleared bill or deposit with the same sign within two weeks. The posted amount replaces the estimate for that payment. If you pause or remove the schedule, the budget still counts the payment you matched. Choose **Undo schedule match** to correct a mistaken match.

## Import Apple Card

Export transactions as CSV from Wallet or [card.apple.com](https://card.apple.com/) using [Apple's instructions](https://support.apple.com/en-us/102284). Choose **Activity → Import Apple Card CSV**. Choose the destination card and review dates, merchants and amounts before importing. The app accepts UTF-8 exports with US transaction dates, description, merchant, type and Amount (USD). Purchases are positive in the file. Payments and refunds are negative.

The statement adds historical activity, including earlier months. The current budget counts only purchases and credits in its date range. CSV payments lower manual card debt and leave checking unchanged. When setting a manual opening balance, use the amount owed before the first imported entry. An export has no live balance or pending feed. Repeated rows are identified by transaction date, type, description, amount, purchaser and occurrence count. Changes to exported descriptions can require manual review.

## Privacy and recovery

The app accepts HTTPS claims and access URLs from Bridge and its beta host only. It stores the access URL in this device's Keychain, separately from the budget. Account metadata, imported activity and match decisions persist in the local budget. Each device needs its own connection. Bridge processes bank information under its own [security practices](https://beta-bridge.simplefin.org/info/security).

**Activity → Manage → Disconnect this device** removes the local key and retains recorded balances and transactions. To revoke authorization, also sign in at [Bridge](https://bridge.simplefin.org/) and disable this app's token. If a claim fails, disable the token and generate a fresh one. For a single bank's authentication error, renew that institution's access in Bridge and refresh.

Run `sh app/Tests/feed.sh` for offline fixtures. The optional `sh app/Tests/feed.sh --demo` checks a freshly generated public Bridge demo token in memory. It uses no personal accounts or Keychain entries.
