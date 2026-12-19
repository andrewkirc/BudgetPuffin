# BudgetPuffin

One repository for the Mac (macOS), iPhone (iOS) and iPad (iPadOS) apps. This branch contains the Mac prototype. The iPhone and iPad apps are planned.

The Mac prototype uses SwiftUI to help households plan their spending. The demo starts on December 18, 2026. Changes live in memory and reset on quit. All bank activity is simulated.

## Build and run on macOS

Use an Apple Silicon Mac with macOS 14 or later and Xcode installed. Run these commands at the project root.

```sh
./build.sh
open BudgetPuffin.app
```

The script builds and ad hoc signs the app locally. No external packages, bank credentials or workbook are required.

## Try the prototype

- **Daily spending** shows weekday and weekend allowances, upcoming expenses and checking shortfalls.
- **Card activity** simulates a pending dinner and the final charge with a tip. Run the update twice, then use Receipt to itemize the sample. Apple Vision processes images on the Mac.
- **Shared tab** supports editable household members, automatic card splits and line-item exceptions.
- **Planning** covers goals, debt, net worth, emergency runway, home equity and retirement projections.
- **Group ledgers** track travel, wedding and family expenses, including weighted splits, refunds and repayments.

## Tests and data

Run `sh Tests/run.sh` to exercise the spending, receipt, planning and settlement models with the sample data in `BudgetSeed.swift`.

For a private local build, create a copy of the sample file at `.private/BudgetSeed.swift` and edit the copy. The build script uses this file when present. Keep the resulting app bundle, screenshots and private inputs off GitHub.

## Notes

- [Feature map](Feature%20map.md)
- [Planning guide](Planning%20guide.md)
- [Bank sync research](Bank%20sync%20research.md)
- [Product brief](PRODUCT.md) and [design notes](DESIGN.md)
