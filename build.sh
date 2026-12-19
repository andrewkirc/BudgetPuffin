#!/bin/sh
set -eu
cd "$(dirname "$0")"

app="BudgetPuffin · Coastal.app"
build_dir=".build/coastal-macos"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$build_dir/module-cache" "$build_dir/assets"

cp Info.plist "$app/Contents/Info.plist"

if [ -d Assets/Assets.xcassets ]; then
  xcrun actool Assets/Assets.xcassets \
    --compile "$app/Contents/Resources" \
    --platform macosx \
    --minimum-deployment-target 14.0 \
    --app-icon AppIcon \
    --output-partial-info-plist "$build_dir/assets/assetcatalog.plist" >/dev/null
fi

seed=BudgetSeed.swift
if [ -f .private/BudgetSeed.swift ]; then
  seed=.private/BudgetSeed.swift
  echo "Using local data. Keep this build private."
fi

swiftc \
  -module-cache-path "$PWD/$build_dir/module-cache" \
  -swift-version 5 \
  -target arm64-apple-macosx14.0 \
  "$seed" \
  Plan.swift \
  Household.swift \
  ReceiptScan.swift \
  Planning.swift \
  Ledger.swift \
  Sources/Coastal/CoastalModels.swift \
  Sources/Coastal/DesignSystem.swift \
  Sources/Coastal/PuffinMascot.swift \
  Sources/Coastal/SheetDestination.swift \
  Sources/Coastal/CoastalBridges.swift \
  Sources/Coastal/AppStore.swift \
  Sources/Coastal/TodayView.swift \
  Sources/Coastal/CashFlowView.swift \
  Sources/Coastal/BankActivityView.swift \
  Sources/Coastal/PlannedExpensesView.swift \
  Sources/Coastal/SharedTabView.swift \
  Sources/Coastal/ReceiptStudioView.swift \
  Sources/Coastal/PlanningSuiteViews.swift \
  Sources/Coastal/GroupLedgersView.swift \
  Sources/Coastal/EditorsAndSheets.swift \
  Sources/Coastal/BudgetPuffinCoastalApp.swift \
  -o "$app/Contents/MacOS/BudgetPuffinCoastal.new"

mv -f "$app/Contents/MacOS/BudgetPuffinCoastal.new" "$app/Contents/MacOS/BudgetPuffinCoastal"
codesign -s - -f "$app" >/dev/null
echo "Built $app"
