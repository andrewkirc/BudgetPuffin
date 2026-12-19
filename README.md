# BudgetPuffin · Harbor

One SwiftUI app for Mac, iPhone and iPad that helps a household plan its spending. This branch, `design/harbor`, is the **Harbor** design: a working, high-fidelity prototype on all three devices.

The demo opens on December 18, 2026 with a sample household. Changes live in memory and reset on quit. Bank activity, the Apple Card import and household sync are simulated. Nothing leaves the device and no money moves.

- [Feature checklist](Feature%20checklist.md): every feature, where to try it on each device, what is simulated and what is missing.
- [Design notes](DESIGN.md): the Harbor design system.
- [Renders](Renders/README.md): pictures of the sample app on each device.

## What it answers

1. **How much can I spend today?** Per weekday, per weekend and on average, after holds, shared purchases and planned expenses.
2. **Will checking still cover the bills?** A dated forecast flags the first shortfall and the smallest transfer that covers it.

The two answers can disagree, so the app always shows both.

## Build and run

You need an Apple Silicon Mac with Xcode 27 and the iOS 27 simulator runtime. There are no packages to fetch. Run these from the repository root.

**Mac**

```sh
Scripts/build.sh mac
open ".build/harbor/mac/Build/Products/Debug/BudgetPuffin · Harbor.app"
```

**iPhone and iPad in Simulator**

```sh
Scripts/build.sh ios
Scripts/sim.sh phone    # iPhone 18 Pro Max
Scripts/sim.sh pad      # iPad Pro 13-inch (M5)
```

`Scripts/sim.sh` installs and launches on two dedicated simulators by UDID. Edit the two UDIDs at the top of `Scripts/sim.sh`, `Scripts/build.sh` and `Scripts/uitest.sh` to use your own. You can also open `BudgetPuffin.xcodeproj` in Xcode and run the `BudgetPuffin` scheme on any Mac, iPhone or iPad destination.

The app is named **BudgetPuffin · Harbor** with the bundle ID `local.budgetpuffin.harbor`. Builds are signed ad hoc and go to `.build/harbor`, apart from any other build of this repository.

## Try it

Open **Today** and scroll to **Try a scenario**. Each demonstration takes two taps.

- **Shared dinner.** An $80.00 hold arrives and splits 50/50. It posts at $96.00 with the tip and stays one charge.
- **Grocery plan.** A $186.50 charge meets the $200.00 plan. The $13.50 left over returns to spending money.
- **Checking shortfall.** There is $7,392.00 to spend, yet checking reaches −$510.00 on June 21. Model a transfer to cover it.

Then open **Receipt** and choose **Try the sample receipt** to itemize the dinner. Use **Reset demo** to start over.

## How the code is laid out

| Folder | What is in it |
|---|---|
| `Core/` | The money model in plain Swift with integer cents: budget, schedules, bank feed, settlement, suggestions, sharing, forecast, planning and ledgers. No UI. |
| `App/Design/` | The Harbor design system: palette, type, cards, controls, charts and the puffin. |
| `App/Model/` | One observable store that the three device shells share. |
| `App/Shell/` | The Mac, iPad and iPhone shells. |
| `App/Features/` | One folder per feature. Every screen is shared by all three devices and adapts to the space it gets. |
| `Tests/` | Model checks that run with `swiftc`. |
| `UITests/` | Flow tests that drive the app in Simulator. |
| `Scripts/` | Build, launch, render and test helpers. |

## Tests

```sh
sh Tests/run.sh             # model checks
Scripts/check.sh            # typecheck for macOS and iOS
Scripts/uitest.sh phone     # UI flows on the iPhone simulator
Scripts/uitest.sh pad       # UI flows on the iPad simulator
```

The model checks cover the daily allowance, the checking forecast, the bank feed (holds, postings, duplicates, refunds, drops, review and reconnect), settlement with partial payments and carryover, recurring suggestions, sharing choices, receipts, planning and group ledgers. The original spending and planning checks run unchanged.

The UI tests drive the three demonstrations, reset, a budget change, a partial settlement, a family household, the sample receipt and the Apple Card import, and open every page.

## Launch arguments

These put the app in a known sample state for renders and tests.

| Argument | Values |
|---|---|
| `-harborState` | `fresh`, `hold`, `posted`, `matched`, `review`, `busy`, `late`, `covered`, `solo`, `family`, `unlinked` |
| `-harborSection` | `today`, `activity`, `plan`, `shared`, `cash`, `worth`, `goals`, `debt`, `safety`, `home`, `retire`, `events`, `guide` |
| `-harborAppearance` | `light`, `dark` |
| `-harborSheet` | `budget`, `receipt`, `household`, `connect`, `welcome`, `charge`, `rule`, `settle`, `member`, `apple` |
| `-harborWelcomed 1` | Skips the welcome card |

`Scripts/macshot.sh <name> [arguments]` saves a picture of the Mac window, drawn by the app itself. `Scripts/sim.sh shot phone|pad <name> [arguments]` saves a Simulator screenshot.

## Limits

- Sample data only. Nothing is saved between launches.
- No real bank, card, SimpleFIN, Apple Card, iCloud or payment connection. See [bank sync research](Bank%20sync%20research.md) for the proposed pilot.
- One cardholder pays every shared charge. New shared charges all settle on the January date.
- The camera needs a real iPhone or iPad.
- Inventory, donations, PTO, rewards and travel history are out of scope.

## Notes

- [Feature map](Feature%20map.md) and [planning guide](Planning%20guide.md)
- [Product brief](PRODUCT.md)
