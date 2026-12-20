# Bank sync for BudgetPuffin

> Historical research before integration. See [Banking](../guides/banking.md) for current behavior and verification.

Research snapshot · December 18, 2026 · US accounts · read-only

## Recommendation

Try **SimpleFIN Bridge for one month at $1.50 plus tax** if the listed banks are available. Its user-specific connection is a good fit for a native app without a separate server. The annual option is $15 plus tax. Either plan supports up to 25 institutions and 25 apps. Check the [institution directory](https://beta-bridge.simplefin.org/search-institutions) before subscribing. A listed institution does not guarantee access to a particular business card, pending authorizations or reliable balances. [Bridge pricing](https://beta-bridge.simplefin.org/)

The distinction that matters is who runs the service. The app could fetch data directly from Bridge, without a developer-run backend, public callback address or always-on helper. Bridge and its aggregator MX would still process financial data. [Bridge security and incident disclosures](https://beta-bridge.simplefin.org/info/security)

## What the user would do

1. Choose **Connect accounts**. Sign in to Bridge in a browser, select the institutions and complete their authentication prompts. Generate a setup token and paste it into the Mac app once. Each household using a distributed copy would connect its own Bridge account. The app would never ask for a bank password.
2. Review the account matches once. Confirm the opening balances and date. Map the Marriott Amex Business once to the existing 50/50 rule. Link a shared card only once. Keep manual accounts available.
3. Open the app as usual. It would fetch changes on launch, on return when stale and periodically while running. Only show a prompt for a bank that needs renewed consent or an ambiguous transaction. The Mac catches up after sleep or quit. Display a separate last-updated time for each account.

## How the app would work

- Use [the SimpleFIN app protocol](https://www.simplefin.org/protocol.html) to exchange the single-use token over HTTPS. Store the resulting credential-bearing URL in [macOS Keychain](https://developer.apple.com/documentation/security/using-the-keychain-to-manage-user-secrets). Keep credentials out of logs, exports, preferences and the app bundle. Handle revoked access and connection-specific errors. Provide Disconnect and instructions for revoking access at Bridge.
- Add durable local storage before connecting real data. The current in-memory demo resets on quit. Keep the demo, live accounts and what-if scenarios separate. Store account identifiers, balance dates, transaction identifiers, rule snapshots and user edits locally.
- Request accounts with `version=2&pending=1` and a five-day overlap between date windows. Bridge targets daily data and asks clients to stay within 24 requests per day, with at most 90 days per query. Fetching more often cannot force a bank refresh. [Bridge developer guide](https://beta-bridge.simplefin.org/info/developers) and [transaction fields and pending support](https://www.simplefin.org/protocol.html)
- Keep bank-reported balances, pending holds and the app's spending calculation separate. Confirm how each institution handles available versus posted balances. Avoid deducting a hold twice. Match each final charge to its hold, preserve any receipt or split override, release expired holds and reconcile planned expenses. Leave uncertain matches for review. Show **Pending unavailable** or **Last updated** when appropriate. A missing feed does not mean zero spending.

## Other routes

I found no verified free, ongoing, general US bank feed that meets all three requirements of an app-only integration, broad coverage and reliable same-day pending transactions. A provider's free developer allowance cannot guarantee data from a particular issuer.

| Route | Cost and fit |
|---|---|
| [Lunch Money](https://lunchmoney.app/pricing) | Paid fallback if Bridge misses important accounts. $10 monthly or annual pricing starting at $60. The app could call its [API with a user token](https://v1.lunchmoney.dev/) and [request pending transactions](https://alpha.lunchmoney.dev/v2/migration-guide). Another budgeting subscription and another copy of the data. Check coverage before switching. |
| Teller | Exclude from the pilot. The [developer pages](https://teller.io/docs/guides/environments/) still advertise 100 free enrollments, but [developers reported an API withdrawal notice](https://news.ycombinator.com/item?id=48841633). Current onboarding is unverified. |
| [Plaid Trial](https://support.plaid.com/hc/en-us/articles/39994173227159-What-is-the-Plaid-Trial-plan) | Free real data for eligible new US/Canadian developers. Chase, Amex and Capital One are listed for OAuth. [Ten production Items total](https://plaid.com/docs/account/billing/), including removed Items. [Hosted Link](https://plaid.com/docs/link/hosted-link/) simplifies sign-in. [Plaid's integration](https://plaid.com/docs/transactions/add-to-app/) still requires server-side secret handling. Standard updates are [typically one to four times daily](https://plaid.com/docs/transactions/). [Capital One supplies posted transactions only](https://support.plaid.com/hc/en-us/articles/25286986638231-Are-pending-transactions-returned-for-Capital-One-accounts). |
| [Apple FinanceKit](https://developer.apple.com/financekit/) | Potential iPhone route for eligible Apple Card, Apple Cash and Savings accounts. Requires an eligible App Store app, [organization membership and entitlement](https://developer.apple.com/documentation/FinanceKit). Does not give this private Mac app access to every card in Wallet. |
| File import | Free fallback for gaps. For example [Apple Card transaction exports](https://support.apple.com/en-us/102284) could be imported on demand. Requires manual downloads and provides no continuous pending feed. |

## Decision test

Start with the free [Bridge demo data](https://beta-bridge.simplefin.org/info/developers) to verify importing, reopening and duplicate prevention. Then, only with authorization, run one checking account and the shared Amex beside their bank apps for a week. Check a hold that changes at posting, a refund, payment, shared split and account refresh after a restart. Compare transaction timestamps and balances to the bank. Add Chase, Capital One, Discover and Betterment individually after verifying each product. Avoid relying on same-day allowances until coverage is measured. If pending charges arrive too late, keep manual quick entry and test another provider against that specific gap before adding infrastructure.

No provider account was created, no connection was made and no live coverage was tested.
