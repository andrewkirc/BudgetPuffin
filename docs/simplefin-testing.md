# Live SimpleFIN testing on macOS

For routine work, run `sh app/Tests/feed.sh` with offline fixtures. The optional `--demo` uses public sample data. Use `--live` only for a developer who wants to test their own accounts on a trusted checkout. Live commands are disabled in CI.

## Start here in every thread

From the repository root, run `sh app/Tests/feed.sh --live status`. This checks for a local Keychain entry without reading the credential or contacting SimpleFIN.

- **Test connection saved.** Run `sh app/Tests/feed.sh --live check` to see all account names and classifications. Use `--live counts` for a summary without names. Reuse the same connection across branches, worktrees and threads under this Mac login.
- **No test connection saved.** If this is the first setup, follow the steps below. If you expected an existing connection, check the Mac, login and Keychain permissions first.
- **Keychain access failed.** Unlock the login Keychain and run the command with local Keychain access. A rebuilt test executable may trigger a macOS permission prompt. Check that the executable came from a trusted checkout.

## Connect once

1. Create a dedicated test setup token in [SimpleFIN Bridge](https://bridge.simplefin.org/simplefin/create). Each developer uses their own Bridge account and macOS login.
2. Run `sh app/Tests/feed.sh --live connect` and paste the token at the hidden terminal prompt. In an agent session use a private secret input delivered as a file and redirect it to standard input. Never paste a token into chat or put it in command arguments, environment variables or repository files.
3. Run `sh app/Tests/feed.sh --live check`. The runner claims the token only during setup and verifies the saved access key before any discovery request. Repeating `connect` with a saved entry leaves it in place.

The dedicated Keychain entry is labeled **BudgetPuffin · SimpleFIN discovery test**. It holds the access URL and recent request times. It is independent of app budgets, simulator connections and other macOS users. Deleting a worktree leaves the entry in place.

## Choose the output

| Command after `sh app/Tests/feed.sh --live` | Effect |
| --- | --- |
| `check` | Prints classification counts and every account's full institution name, account name and classification, including hints and unavailable accounts. |
| `counts` | Prints only classification counts. Use this when sharing output. |
| `names` | Prints counts and the full institution and account names of eligible rows without a suggestion or hint. |
| `self-test` | Exercises Keychain storage, reuse and cleanup with a temporary synthetic entry and an offline response. |

The three discovery commands use the app's classifier and balances-only requests. They sort accounts by name and account type alone. In the app, setup also reads recent activity, so it can recognize more accounts than these commands do. They do not print balances, fetch transaction history, change mappings or import anything. Names can contain personal details and account numbers. Keep named output private and create synthetic examples for regression tests.

Each discovery attempt, including automatic retries, counts toward the rolling 24-hour limit. If a check times out, retry with the saved connection. If another test holds the lock, let it finish first. A saved entry confirms local setup only. A successful check confirms that Bridge still accepts the credential.

## Disconnect or replace

Only when the developer requests it, run `sh app/Tests/feed.sh --live forget` to remove the local test entry. Disable the corresponding test authorization in [SimpleFIN Bridge](https://bridge.simplefin.org/) to revoke access. Leave unrelated app connections alone. If access has expired or been revoked, remove the stale entry before connecting again.
