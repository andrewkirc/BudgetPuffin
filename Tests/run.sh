#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p .swift-cache
for test in PlanningChecks SpendingChecks; do
  swiftc -module-cache-path "$PWD/.swift-cache" BudgetSeed.swift Plan.swift Household.swift ReceiptScan.swift Planning.swift Ledger.swift "Tests/$test.swift" -o ".swift-cache/$test"
  ".swift-cache/$test"
done
swiftc -module-cache-path "$PWD/.swift-cache" BudgetSeed.swift Plan.swift Household.swift ReceiptScan.swift Planning.swift Ledger.swift Sources/Coastal/CoastalModels.swift Sources/Coastal/SheetDestination.swift Sources/Coastal/AppStore.swift Tests/CoastalChecks.swift -o .swift-cache/CoastalChecks
.swift-cache/CoastalChecks
