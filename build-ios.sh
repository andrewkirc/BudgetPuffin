#!/bin/sh
set -eu
cd "$(dirname "$0")"

build_dir=".build/coastal-ios"
app="$build_dir/BudgetPuffinCoastal.app"
mkdir -p "$app" "$build_dir/module-cache" "$build_dir/assets"

cp Info-iOS.plist "$app/Info.plist"

if [ -d Assets/Assets.xcassets ]; then
  xcrun actool Assets/Assets.xcassets \
    --compile "$app" \
    --platform iphonesimulator \
    --minimum-deployment-target 17.0 \
    --target-device iphone \
    --target-device ipad \
    --app-icon AppIcon \
    --output-partial-info-plist "$build_dir/assets/assetcatalog.plist" >/dev/null
fi

sdk_path="$(xcrun --sdk iphonesimulator --show-sdk-path)"

seed=BudgetSeed.swift
if [ -f .private/BudgetSeed.swift ]; then
  seed=.private/BudgetSeed.swift
  echo "Using local data. Keep this build private."
fi

SDKROOT="$sdk_path" xcrun --sdk iphonesimulator swiftc \
  -sdk "$sdk_path" \
  -module-cache-path "$PWD/$build_dir/module-cache" \
  -swift-version 5 \
  -target arm64-apple-ios17.0-simulator \
  -framework PhotosUI \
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
  -o "$app/BudgetPuffinCoastal.new"

mv -f "$app/BudgetPuffinCoastal.new" "$app/BudgetPuffinCoastal"
codesign -s - -f "$app" >/dev/null
echo "Built $app"
