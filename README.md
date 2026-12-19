# BudgetPuffin · Coastal

Cross-platform native SwiftUI prototype for **macOS**, **iPhone (iOS)**, and **iPad (iPadOS)** on branch `design/coastal`.

All bank feeds, SimpleFIN Bridge onboarding, Apple Card imports, and household iCloud sync states are **local simulations** using the fictional December 18, 2026 sample data in [BudgetSeed.swift](BudgetSeed.swift). No real bank credentials, external API calls, transfers, or private workbooks are used.

## Build and Run

Requires an Apple Silicon Mac with Xcode installed (verified with Xcode 27.3, macOS 14+ target, iOS/iPadOS 17+ simulator target). Build caches and outputs stay isolated under `.build/coastal-macos` and `.build/coastal-ios`.

### macOS (`BudgetPuffin · Coastal.app`)
```sh
./build.sh
open "BudgetPuffin · Coastal.app"
```
Bundle ID: `local.budgetpuffin.coastal.macos` · Window/App name: `BudgetPuffin · Coastal`.
If `.private/BudgetSeed.swift` exists locally, `build.sh` uses it automatically (keep private builds off GitHub).

### iPhone and iPad Simulator (`BudgetPuffinCoastal.app`)
```sh
./build-ios.sh

# Dedicated iPhone 18 Pro simulator
xcrun simctl install 8041094B-4E51-4E61-95D8-6C2005412055 .build/coastal-ios/BudgetPuffinCoastal.app
xcrun simctl launch 8041094B-4E51-4E61-95D8-6C2005412055 local.budgetpuffin.coastal.ios

# Dedicated iPad Pro 11-inch (M5) simulator
xcrun simctl install E5FC6293-117B-4618-BCED-767D4345CA85 .build/coastal-ios/BudgetPuffinCoastal.app
xcrun simctl launch E5FC6293-117B-4618-BCED-767D4345CA85 local.budgetpuffin.coastal.ios
```
Bundle ID: `local.budgetpuffin.coastal.ios` · Display name: `BudgetPuffin · Coastal`.

### Automated Model & OCR Verification
```sh
sh Tests/run.sh
```
Runs all three test executables:
1. `PlanningChecks` — Net worth, savings goals/pooling, debt payoff, zero APR, emergency runway, mortgage amortization, retirement annuity verification, and 500 weighted FX group settlements.
2. `SpendingChecks` — Spending remainder, shared splits, receipt line parsing, solo/3-member household rules, and exact-cent largest-remainder allocation.
3. `CoastalChecks` — Today allowance & Numbers mode, shortfall diagnostics despite positive spending money, cash schedule overrides, 3-step sync + duplicate replay, hold adjustment/drop restoring matched reserves, refunds, Capital One manual holds & reconnect, idempotent Apple Card import, uncertain match review, duplicate-free recurring suggestions, partial settlements & December carryover, Solo/Couple/Family presets, guided scenarios, reset, and **on-device Apple Vision OCR** on both sample restaurant (`$96.00`) and email order (`$82.00`) receipts.

---

## Feature Checklist & Where to Try Each Capability

| Area | Capabilities | Where to Try | Simulation / Scope Notes |
|---|---|---|---|
| **Daily Spending & Ritual** | Today, per-weekday, per-weekend (2-day), and daily average allowances; live weekend weighting slider; Numbers-mode exclude-today toggle + separate today spend tracker; Pip the reactive puffin companion; editable budget/range/checking | **Today** (`Edit plan…`, inline slider, `+ Log today spend`) | Clock fixed at Dec 18, 2026; in-memory state resets on quit or via `Reset…`. |
| **Checking Shortfall & Cash Flow** | Side-by-side checking warning even when spending money is positive (`+$7,392` room vs `-$510` Jun 21 dip); first shortfall & causing bill; scrubbable stepped forecast chart; what-if savings transfer slider & 1-tap cover; editable/custom income & bills with `Included`/`Expected`/`Cleared` states | **Today** (`Will checking cover bills?`) & **Cash Flow** | All transfers and status changes are local modeling only—never moves funds. |
| **Bank Onboarding & Feed Sync** | Guided 3-step simulated SimpleFIN Bridge wizard; per-account freshness & pending coverage (`Pending supported`, Capital One `Pending unavailable`, Apple Card `Import only`); consent-expired reconnect; Apple Card statement import with duplicate guard; hold adjust/drop (restoring reserves), refunds, manual holds, uncertain match review queue, sync log | **Card Activity** (`Connect bank (SimpleFIN)`, `Apple Card import`, `Simulate bank update`, `Needs match review`, `Reconnect`, `Add manual hold`) | Strictly simulated locally; no network requests, Keychain writes, or bank logins. |
| **Recurring Expenses** | Smart recurring suggestions (including rate-change update on `Phone` without duplicating); editable rules (`Once`/`Weekly`/`Every two weeks`/`Monthly`/`Every five weeks`), pause/resume toggles, upcoming occurrence timeline, reserve matching without double counting | **Planned** (Mac/iPad sidebar) or **Plan → Planned** (iPhone) | Suggestions are seeded locally to demonstrate duplicate-safe adoption. |
| **Household & Shared Tab** | Solo / Couple / Family presets; editable display names & simulated separate Apple Accounts; Shared vs Private visibility controls; Marriott AMEX Business 50/50 auto-split & custom card rules; per-charge overrides; independent settlement due dates; December carryover toggle; partial settlements & reimbursements | **Shared Tab** (`Household mode`, `Manage household…`, `Sync & privacy…`, `Record payment`, `Due` pills) | iCloud sync and Apple Accounts are simulated locally for single-device preview. |
| **Receipt Itemization & Vision OCR** | On-device Apple Vision OCR on **macOS, iPhone, and iPad**; sample restaurant (`$96`) & email order (`$82` with discount/tax/tip) receipts; Mac drag/drop, `⇧⌘V` paste, file picker; iPhone/iPad `PhotosPicker`, Files picker, clipboard paste; exact-cent allocation, discounts, proportional tax/tip, auto-match to `$96` dinner | Toolbar **Receipt** (`⌘R` on Mac), **Card Activity → Itemize**, or **Shared Tab → Itemize** | Images are processed locally on-device and discarded when the sheet closes. |
| **Planning Suite** | Net worth & holdings (manual quotes like `SGOL`/`VT`), Savings goals (3–18 mo + pooling), Debt payoff (parallel + extra payments + posted card toggle + timeline chart), Emergency fund (runway depletion chart + benefits + prepaid bills), Mortgage (current vs second home + ownership + amortization chart/table), Retirement (base vs alt vs real dollars chart + stop ages + one-time events) | **Long-Term Planning** sidebar (Mac/iPad) or **Plan** tab (iPhone) | Manual quotes; no live market feeds, tax modeling, or automated transfers. |
| **Reusable Group Ledgers** | Travel, Wedding (with guest count & per-guest cost), and Family ledgers; Reuse template; Planned → Expense in-place toggle; multi-currency FX conversion; treats; weighted splits (1, 0.5, 0); refunds; suggested full & partial repayments | **Group Ledgers** (Mac/iPad sidebar) or **Plan → Group Ledgers** (iPhone) | Local records isolated from daily spending & bank balances. |
| **Required Guided Demos & Reset** | Interactive walkthroughs for: (1) `$80` pending dinner → `$96` posted with tip (+ 1-tap Receipt OCR), (2) `$200` grocery reserve → `$186.50` match + duplicate replay, (3) checking shortfall despite positive spending money + transfer cover; full Reset to Dec 18 | **Today** (`Try a scenario` deck) & sidebar/menu **Reset…** | Preserves out-of-scope exclusions (inventory, donations, PTO, rewards, travel history). |

---

## Sample-Only Comparison Screenshots

Retained sample-only renders across macOS, iPhone and iPad in Light and Dark appearances live under [docs/coastal-previews](docs/coastal-previews):

- macOS: `mac-today-light.png`, `mac-cashflow-dark.png`, `mac-receipt-light.png`, `mac-ledgers-light.png`, `mac-retire-dark.png`
- iPhone 17 (Today) and iPhone 18 Pro (remaining screens): `iphone-today-light.png`, `iphone-cashflow-dark.png`, `iphone-shared-light.png`, `iphone-receipt-light.png`, `iphone-worth-light.png`
- iPad Air 11-inch (M4): `ipad-today-light.png`, `ipad-activity-dark.png`, `ipad-ledgers-light.png`

## Notes

- [Design System (Coastal)](DESIGN.md)
- [Product brief](PRODUCT.md)
- [Feature map](Feature%20map.md)
- [Planning guide](Planning%20guide.md)
- [Bank sync research](Bank%20sync%20research.md)
