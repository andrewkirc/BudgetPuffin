#!/bin/sh
set -eu
cd "$(dirname "$0")"
app="Budget Prototype.app"
mkdir -p "$app/Contents/MacOS" .swift-cache
cp Info.plist "$app/Contents/Info.plist"
seed=BudgetSeed.swift
if [ -f .private/BudgetSeed.swift ]; then
  seed=.private/BudgetSeed.swift
  echo "Using local data. Keep this build private."
fi
swiftc -module-cache-path "$PWD/.swift-cache" -swift-version 5 -target arm64-apple-macosx14.0 "$seed" Plan.swift Household.swift HouseholdViews.swift ReceiptScan.swift Receipts.swift Planning.swift PlanningViews.swift Ledger.swift LedgerViews.swift Budget.swift -o "$app/Contents/MacOS/Budget.new"
mv -f "$app/Contents/MacOS/Budget.new" "$app/Contents/MacOS/Budget"
codesign -s - -f "$app"
