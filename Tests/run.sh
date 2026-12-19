#!/bin/sh
# SPDX-License-Identifier: MPL-2.0
set -eu
cd "$(dirname "$0")/.."
mkdir -p .swift-cache
for test in PlanningChecks SpendingChecks BankChecks ForecastChecks LiveChecks SharingChecks BackupChecks; do
  swiftc -module-cache-path "$PWD/.swift-cache" BudgetSeed.swift Plan.swift BankModel.swift BankFeed.swift BudgetStore.swift BudgetBackup.swift Sharing.swift Household.swift ReceiptScan.swift Planning.swift Ledger.swift "Tests/$test.swift" -o ".swift-cache/$test"
  ".swift-cache/$test"
done
sh Tests/feed.sh
