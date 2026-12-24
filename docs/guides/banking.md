# Banking in BudgetPuffin

The personal budget supports read-only SimpleFIN Bridge connections and local Apple Card CSV imports. The sample household stays offline. Nothing in Activity initiates a payment or transfer.

## Set up your cards

A new manual budget starts with **Card 1**. During first-time bank setup, the first new credit card takes the place of that empty starter card. Open **Activity → Card payments** to rename it or add more cards. Use a distinct nickname for each card. Renaming a card keeps its transactions, payment settings, bank connection and split rules together.

Adding household members leaves purchases personal. To share future purchases, choose a card under **Tabs → Set up → Cards you always split** before importing. To stop sharing new charges, open the card there and choose **Stop splitting this card**.

## Purchases from checking or cash

Choose **Checking** or **Cash** under **Paid with** when a purchase didn’t go on a card. Without a connected bank, a checking purchase lowers your balance on its date. With linked checking, the bank’s balance is used. The purchase shows as **Waiting for bank** for up to five days and is held back from your forecast until the bank reports it.

BudgetPuffin matches the bank’s entry when the amount is the same and the date or name fits. If a tip changed the total or it posted late, open the purchase and choose the entry under **In your bank as**. Both count once.

Payments you record under **Tabs → Settle up** are matched the same way, so paying someone back or being paid back is never counted as spending or income. Money you’re waiting to receive isn’t counted until the bank reports it. Choose **Cash** when the money didn’t go through checking. A bank entry that names the person or the store comes first, then the closest day. A transfer between your own accounts never counts as paying someone back unless it names them. If you change a payment’s amount or how it was paid, its old bank entry is free to match something else.

## Connect checking and cards

1. Choose **Connect my banks** at startup or **Connect accounts** in Activity. Select **Continue with SimpleFIN**. Sign in at [SimpleFIN Bridge](https://bridge.simplefin.org/simplefin/create), check coverage and subscription terms, and choose your institutions. Authenticate in your browser.
2. Copy one setup token for this device, return to BudgetPuffin and choose **Paste & Connect** (**Paste** on iPhone and iPad), or type the token into **Setup token** and choose **Connect**. Never paste a bank password. The app exchanges the token for read-only access, reads your balances and up to 89 days of history in three requests, and shows the accounts grouped by institution. A token can only be claimed once. The saved access key stays in Keychain.
3. Answer the accounts under **What are these?** Every other account already has a type. Select one to see why, or to change it. Choose at least one USD checking account. Accounts with no money and no recent activity fold into one line. They keep their types.
4. **Find income and bills** looks for patterns in the history that was already read. The amount of history varies by institution. Setup imports activity in the current budget period, and purchases from before it that aren’t final yet. The reported checking balance replaces the manual balance.
5. Start with **Not included yet**. These items don’t count until you choose **Include**. Then check the income, bills, savings, card payments and planned purchases. Select a row for history and edits. Add income manually if it’s missing. If your pay lands in an account you skipped, the review says so and can use it as checking. Confirm to see your estimate. If you typed in your pay or bills before connecting, they aren’t counted twice. A clear match says **Already planned**. Your payment keeps its name and history, and follows the bank’s amount and dates. If it only might be the same one, it waits under **Not included yet**. Choose **Use bank version** or **Keep mine**. If it’s really a different payment, select it and turn off **Same as my …**. Later, use **Ledger → Schedules**, **Spending plan** and **Card payments** to adjust your plan.

### Reviewing accounts

BudgetPuffin checks account type information when available, then recognizable product names and institutions, then recent activity. Pay that lands in an account more than once means checking. Listed holdings or trades mean an investment. Card payments with purchases mean a credit card. Another account’s entry can also say what an account is, such as “Payment to card ending in 1234”. If the history can’t be read, the types come from the names alone and the review tries again.

A weaker clue is only offered. For example, an account with a personal name under Apple Card can show **Use Credit card**, and Betterment Cash Reserve can show **Use Savings**. These stay outside the totals until you confirm them. If the clues conflict, choose the type yourself. A refresh never changes a type you chose.

- **Checking** adds the selected accounts to one spendable balance. Matched transfers between them count as neither income nor spending. Additional checking accounts discovered after setup need your approval.
- **Credit card** adds a card with a short name and its last four digits. If you already track the card, choose it under **Same card as** to keep its history. Each card can link to only one account. Check the balance and date with the issuer. Negative card balances represent debt and positive balances represent credit.
- **Savings** and **Investment** show the bank’s balance on the **Savings** page and help identify transfers. They never add to spending money.
- **Loan** helps detect recurring repayments from checking as bills and keeps loan draws out of income. What you owe shows on **Debt payoff** or **Mortgage** and never counts as spending.
- **Skip** excludes an account. The app remembers confirmed roles, including Skip, for the same connection. Previously imported activity stays tied to its original destination.
- The bar at the bottom counts the accounts that still need an answer. **Show** takes you to the next one. When several are left, **Skip all** or **Skip the other** leaves them out.

### Changing accounts later

**Manage accounts** in Settings or Activity opens the same list for a connected budget. Change a type, refresh, turn automatic refresh on or off, or disconnect. **Save and check for payments** also looks for new income and bills, and shows a review only when it finds some. If the bank can’t be reached, **Save without checking** keeps your changes, and the next refresh brings the activity.

## Leaving and resuming

If SimpleFIN times out or returns a temporary server error while finding accounts, BudgetPuffin retries up to twice using the same connection. Each account request counts toward the daily limit. The app never automatically resubmits a one-time setup token. If discovery still fails after the token was accepted, use **Refresh accounts** to try again.

After you connect, **Back** keeps your bank setup. Choose **Continue bank setup** from Welcome, or reopen account setup from Activity for an existing manual budget. You can also explore manual setup and switch back. The app keeps the access credential in Keychain and saves account decisions and request times in a separate encrypted draft. After a relaunch it fetches fresh balances. If the app warns that saving failed, refresh before closing it.

**Discard bank setup** removes the unfinished connection from this device. It cannot make the original setup token reusable. To revoke the unused authorization, also disable it in [SimpleFIN Bridge](https://bridge.simplefin.org/). Finishing a manual setup with a pending connection asks before discarding it.

## Investment and retirement accounts

Choose **Investment** for brokerage, robo-advisor, IRA, 401(k) and similar accounts, such as Betterment or Robinhood. Check the suggested role for each account, especially accounts with generic names.

- A repeating transfer from checking into an investment account is suggested as savings. That means money set aside, not a bill. You can still edit or leave it out on the review screen.
- Confirmed transfers from an investment account into checking are excluded from income.
- An account set to **Investment** isn't counted as checking, card debt or money to spend. You still need at least one checking account.
- Activity inside the account, such as trades, dividends, fees and employer contributions, never becomes its own suggestion. If the bank lists what the account holds, open the account on **Savings** to see it. The list only explains the balance and never adds to it. Performance isn’t imported.

Limits:

- For savings and investment accounts, the app looks for equal amounts within five days. Delayed transfers, split deposits and slightly different amounts may be flagged for review. Check possible transfers under **Income**, **Checking bills** and **Savings** before confirming.
- The app also considers the wording of checking transactions. A trade or dividend that happens to equal an unrelated checking payment within five days can be mistaken for a transfer. Check each suggestion before you confirm it.
- After setup, only the confirmed savings schedule knows which account the transfer goes into. A one-off contribution from checking with no matching schedule counts as checking spending, as a one-off savings transfer does. Add a schedule or match it in **Checking activity**.

## Loans and mortgages

- A loan appears on **Debt payoff**. The first mortgage fills in the **Mortgage** page. Both count once in net worth, and each refresh updates what you owe.
- If a loan you typed in could be the same one, the page asks before adding it. Until you choose, the bank’s balance isn’t counted.
- Banks don’t send the interest rate. Add it from your statement to see when the loan will be paid off. For a mortgage, add the months left and what your home is worth too.
- If a repeating bill pays the loan, choose it under **Paid by**, in the loan or on **Mortgage**. The loan’s monthly payment then follows that bill, and **Emergency fund** counts it once.
- **Emergency fund** counts your mortgage even if you typed it in or stopped its bank updates. Until its payment is known, it uses the principal and interest from the rate and months left. If one of your bills could already be the payment, it asks before counting both. Mortgage insurance on its own isn’t the payment.
- A loan’s payment follows the one your bank shows, even after you reconnect. A payment you type or clear stays as you left it, even if a bill pays the loan. To follow the bill again, choose it under **Paid by**.
- If a loan is on the wrong page, open it and choose **This is my home’s mortgage**, or on **Mortgage** choose **Change this loan → Not for this home. Move it to Debt payoff**.
- In a new budget, credit cards count as paid in full. To plan a payoff for one, choose **Include a card balance** on **Debt payoff**. That page uses final balances. It says how much isn’t final yet, which **Activity** already counts.

## Bank balances on the Savings page

- A savings or investment account appears on **Savings** with its balance and when the bank last updated it. Each refresh updates the same account.
- If an account you typed in could be the same one, the page asks before adding it. Say it’s the same account to let the bank keep its balance, or choose **Add as new**. Until you choose, the bank’s balance isn’t counted.
- Change the type later in **Activity → Manage accounts**. The Savings page then asks what an account updates if you already typed in one like it. An account follows one bank account at a time.
- Open the account and choose **Stop updating from the bank** to keep the balance yourself. Deleting the account keeps it off the page, even after a refresh. You can add it again from the Savings page.
- If you disconnect, the last balances and holdings stay. Entering a new balance removes the bank’s old list of holdings. Reconnecting or restoring a backup updates the same accounts and adds no copies.
- A scheduled transfer into a bank-linked account doesn’t change its balance. The bank reports the new one.

To link another institution, choose **Add another bank** in the account list and link it in Bridge. Return to BudgetPuffin, refresh if needed and review the new accounts. The same connection covers multiple banks. You can reopen this flow from **Activity → Manage accounts**. If you disconnect or revoke access, reconnect with a fresh token.

**Refresh** or ⌘U checks for updates. On iPhone and iPad you can also pull a page down. With automatic refresh enabled, the app checks on launch, on return and while active when the previous attempt was at least six hours ago. It catches up after being closed. An issuer might update only daily. The requested windows overlap by at least five days, stay below 45 days and use up to four requests per refresh. The app limits this budget to 24 account requests per rolling day. Refresh again if older activity remains. See the [Bridge developer guide](https://beta-bridge.simplefin.org/info/developers).

## Find and open bank entries

BudgetPuffin shows the name of the store or person when it can work it out. Select a bank entry in **Ledger**, or a checking entry in **Activity**, to see its details and **Your bank’s own words**. If nothing else explains the entry, you can make it a bill or repeating income there, match it to one you already have, or add it to someone’s tab. If the app already counts it as a bill, income or a card payment, it says which. You can match it to another bill or income there, or count it as a purchase when it wasn’t a bill.

Search **Activity** or **Ledger** by name, amount, date or the bank’s own words. Dates such as “Jul 1”, “7/1” and “July” all work. Activity lists matching checking entries under the purchases.

## Review activity

- **Accounts** shows each issuer's balance timestamp, available balance if supplied and whether pending activity has ever been observed. Only known holds are included. Check how each issuer treats holds before relying on the totals. Missing data or an issuer error keeps the previous balance.
- **To review** lists only what the bank’s entries leave open, with the reason and the likeliest answer first. When several have a clear answer, one button accepts those. Link an earlier purchase to keep its receipt and split. A changed amount posts as an adjustment. A planned amount returns to the plan when a purchase that replaced it is removed.
- **Sorted for you** lists what the app settled by itself: payments to a card, refunds for the exact price, planned purchases that arrived and orders that were cancelled before they were final. Choose **Change** to decide one yourself. The app doesn’t settle that entry again.
- If the bank changes a hold's ID, the app links the two when the shop and price agree and nothing else fits. Otherwise it asks. In checking, a purchase at the same store replaces a hold that’s gone, even if the final price is a little different. The [SimpleFIN protocol](https://www.simplefin.org/protocol.html) does not promise a link between the two IDs. After seven days of confirmed absence from a fresh feed, a simple unmatched hold expires. Check edited or itemized holds manually. Use **Skipped imports** to review a skipped or removed purchase again.
- **Checking activity** lists every checking entry and lets you match a posted transaction to an uncleared bill or deposit with the same sign within two weeks. The posted amount replaces the estimate for that payment. If you pause or remove the schedule, the budget still counts the payment you matched. Choose **Undo schedule match** to correct a mistaken match.

## Card payments

Paying a card lowers what you owe. It isn’t spending, because the purchases already count.

- A card often shows a payment before checking does. Until checking shows it too, the amount is held out of what you can spend as **On its way**. The hold ends when checking lists the payment, or after seven days. **Net worth** and **Emergency fund** leave the money out too. If the money came from an account outside this budget, select the row and choose **Paid from somewhere else**.
- Some banks only write “Online payment”. If the amount is exactly what one card owes, or owed on a day since its last statement, the app counts it as that card’s payment. For any other amount, it counts as money out until the card shows the payment.
- The next payment is an estimate. When there is enough card history, it’s the balance about 25 days before the due date, less what you paid since. Newer purchases wait for the month after. Two equal payments in a row are treated as a monthly installment. Without enough history, it’s the full balance. The review during setup shows this same amount, and says when you owe more in all. A card you already paid this month is next due the month after.
- To choose the amount yourself, open **Activity → Card payments**, select the card and set **Plan to pay** to **The full balance**, **A fixed amount** or **I’ll add it to Schedules**. **What’s likely due** goes back to the estimate.

**This period** on Today shows loans and transfers, and money in that you didn’t schedule, on their own lines. Select a line to see what adds up to it.

## Import Apple Card

Export transactions as CSV from Wallet or [card.apple.com](https://card.apple.com/) using [Apple's instructions](https://support.apple.com/en-us/102284). Choose **Activity → Import Apple Card CSV**. Choose the destination card and review dates, merchants and amounts before importing. The app accepts UTF-8 exports with US transaction dates, description, merchant, type and Amount (USD). Purchases are positive in the file. Payments and refunds are negative.

The statement adds historical activity, including earlier months. The current budget counts only purchases and credits in its date range. CSV payments lower manual card debt and leave checking unchanged. When setting a manual opening balance, use the amount owed before the first imported entry. An export has no live balance or pending feed. Repeated rows are identified by transaction date, type, description, amount, purchaser and occurrence count. Changes to exported descriptions can require manual review.

## Privacy and recovery

The app accepts HTTPS claims and access URLs from Bridge and its beta host only. It stores the access URL in this device's Keychain, separately from the budget. Account metadata, imported activity and match decisions persist in the local budget. Each device needs its own connection. Bridge processes bank information under its own [security practices](https://beta-bridge.simplefin.org/info/security).

**Activity → Manage accounts → Disconnect this device** removes the local key and retains recorded balances and transactions. To revoke authorization, also sign in at [Bridge](https://bridge.simplefin.org/) and disable this app's token. If a claim fails, disable the token and generate a fresh one. For a single bank's authentication error, renew that institution's access in Bridge and refresh.

Run `sh app/Tests/feed.sh` for offline fixtures. The optional `sh app/Tests/feed.sh --demo` checks a freshly generated public Bridge demo token in memory. It uses no personal accounts or Keychain entries. Developers can also [test discovery with a reusable local connection](../simplefin-testing.md).
