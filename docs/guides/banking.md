# Banking in BudgetPuffin

The personal budget supports read-only SimpleFIN Bridge connections and local Apple Card CSV imports. The sample household stays offline. Nothing in Activity initiates a payment or transfer.

## Connect checking and cards

1. In **Activity → Connect accounts**, choose **Get a setup token**. Sign in at [SimpleFIN Bridge](https://bridge.simplefin.org/simplefin/create), check coverage and subscription terms, and choose your institutions. Authenticate with the provider in your browser.
2. Paste the single-use setup token into BudgetPuffin. Never paste a bank password. The app retrieves account names and balances for review.
3. Choose **Checking** and one destination per card. Leave other accounts on **Skip**. Only USD accounts can be mapped. Check the balance, date and debt sign with the issuer. A negative bank balance means positive card debt. Set any shared-card split in **Household** before importing.
4. **Save & refresh** confirms the balances and imports transactions from the current budget period. The reported balance replaces the manual balance. Activity affects spending once, separate from that balance. **Card payments** manages manual opening balances, payments and projected due days.

**Refresh** or ⌘U checks for updates. With automatic refresh enabled, the app checks on launch, on return and while active when the previous attempt was at least six hours ago. It catches up after being closed. An issuer might update only daily. The requested windows overlap by at least five days, stay below 90 days and use up to four requests per refresh. The app limits this budget to 24 account requests per rolling day. Refresh again if older activity remains. See the [Bridge developer guide](https://beta-bridge.simplefin.org/info/developers).

## Review activity

- **Accounts** shows each issuer's balance timestamp, available balance if supplied and whether pending activity has ever been observed. Only known holds are included. Check how each issuer treats holds before relying on the totals. Missing data or an issuer error keeps the previous balance.
- **Review** appears for possible duplicates, matching reserves, payments and credits. Link an earlier purchase to keep its receipt and split. A changed amount posts as an adjustment. A matching reserve returns to the plan when a hold is removed. A full refund reverses the original allocations. Payments reduce debt without increasing the spending allowance.
- If the bank changes a hold's ID, check possible matches manually. The [SimpleFIN protocol](https://www.simplefin.org/protocol.html) does not promise a link between the two IDs. After seven days of confirmed absence from a fresh feed, a simple unmatched hold expires. Check edited or itemized holds manually. Use **Skipped imports** to review a skipped or removed purchase again.
- **Checking activity** lets you match a posted transaction to an uncleared bill or deposit with the same sign within two weeks. Clearing removes the forecast occurrence. The imported checking balance already includes the transaction.

## Import Apple Card

Export transactions as CSV from Wallet or [card.apple.com](https://card.apple.com/) using [Apple's instructions](https://support.apple.com/en-us/102284). Choose **Activity → Import Apple Card CSV**. Review dates, merchants and amounts before importing. The app accepts UTF-8 exports with US transaction dates, description, merchant, type and Amount (USD). Purchases are positive in the file. Payments and refunds are negative.

The statement adds historical activity, including earlier months. The current budget counts only purchases and credits in its date range. CSV payments lower manual card debt and leave checking unchanged. When setting a manual opening balance, use the amount owed before the first imported entry. An export has no live balance or pending feed. Repeated rows are identified by transaction date, type, description, amount, purchaser and occurrence count. Changes to exported descriptions can require manual review.

## Privacy and recovery

The app accepts HTTPS claims and access URLs from Bridge and its beta host only. It stores the access URL in this device's Keychain, separately from the budget. Account metadata, imported activity and match decisions persist in the local budget. Each device needs its own connection. Bridge processes bank information under its own [security practices](https://beta-bridge.simplefin.org/info/security).

**Activity → Manage → Disconnect this device** removes the local key and retains recorded balances and transactions. To revoke authorization, also sign in at [Bridge](https://bridge.simplefin.org/) and disable this app's token. If a claim fails, disable the token and generate a fresh one. For a single bank's authentication error, renew that institution's access in Bridge and refresh.

Run `sh app/Tests/feed.sh` for offline fixtures. The optional `sh app/Tests/feed.sh --demo` checks a freshly generated public Bridge demo token in memory. It uses no personal accounts or Keychain entries.
