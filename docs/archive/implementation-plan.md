# BudgetPuffin delivery plan

[PR #1](https://github.com/andrewkirc/BudgetPuffin/pull/1) preserves the original offline design at `0405b23`. The combined PR targets `main` and includes that commit plus the four review areas below. Reviewing the combined PR alone covers all three platforms. They share the same source and money rules. The remaining areas are grouped as commits in the combined PR to avoid needing five merges.

| Review area | Changes | Acceptance checks |
| --- | --- | --- |
| 1. Native prototype | Mac, phone and tablet layouts, twelve destinations, sample receipt and baseline calculations | Run the dinner, groceries and shortfall scenarios in the sample. Compare [native captures](prototype-renders). |
| 2. Personal budget | Real calendar dates, monthly renewal, persistent balances, manual payments, schedules, live projections, onboarding and encrypted backup | Test leap days, month boundaries, cleared and overdue bills, pending amounts, relaunch, file recovery, concurrent writes and backup validation. |
| 3. Account connections | HTTPS SimpleFIN Bridge, device Keychain, explicit account mapping, refresh windows, pending and duplicate review, Apple Card CSV | Run the fixtures and optional [public demo](../guides/banking.md). Reopen and replay a feed. Confirm credentials stay out of the budget. |
| 4. Household and receipts | Personal and shared splits, payments and credits, camera, reviewed receipts, per-member file and CloudKit sharing | Verify exact cents, recipient isolation, malformed files and revocation paths. Use two provisioned test accounts for the [signed-device checks](../guides/sharing.md). |
| 5. Distribution | Automated build, checks, signing and version-tag release jobs | Run the [packaging checks](../distribution.md). Verify archive signatures and device families. GitHub publishes only on a release tag. |

## Deployment gates

- Use synthetic data for CI and integration checks. Each person enters their own one-use Bridge token in the app. Compare issuer balances, pending behavior and timestamps before relying on a feed.
- The unsigned workflow needs no Apple credentials. Configure the Apple environment and CloudKit schema before distributing to registered devices. Use a real version tag only when ready to publish.
- A personal budget lives on one device. An encrypted backup creates a separate copy. Household sharing distributes only the chosen member's statement. There is no automatic merge between two independently edited budgets.
