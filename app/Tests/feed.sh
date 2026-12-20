#!/bin/sh
# SPDX-License-Identifier: MPL-2.0
set -eu
APP_DIR="$(cd "$(dirname "$0")/.." && pwd)"
REPO_ROOT="$(cd "$APP_DIR/.." && pwd)"
CACHE="$REPO_ROOT/.build/swift-cache"
mkdir -p "$CACHE"
swiftc -module-cache-path "$CACHE" -swift-version 5 \
  "$APP_DIR/Sources/Budget/BudgetSeed.swift" \
  "$APP_DIR/Sources/Budget/Plan.swift" \
  "$APP_DIR/Sources/Budget/AutomaticBudget.swift" \
  "$APP_DIR/Sources/Budget/Cards.swift" \
  "$APP_DIR/Sources/Banking/BankModel.swift" \
  "$APP_DIR/Sources/Banking/BankFeed.swift" \
  "$APP_DIR/Sources/Banking/RecurringPayments.swift" \
  "$APP_DIR/Sources/Banking/SimpleFIN.swift" \
  "$APP_DIR/Sources/Banking/BankConnection.swift" \
  "$APP_DIR/Sources/Banking/BankSetupModel.swift" \
  "$APP_DIR/Sources/Banking/BankStatement.swift" \
  "$APP_DIR/Sources/Household/Household.swift" \
  "$APP_DIR/Sources/Receipts/ReceiptScan.swift" \
  "$APP_DIR/Sources/Planning/Planning.swift" \
  "$APP_DIR/Sources/Ledger/Ledger.swift" \
  "$APP_DIR/Tests/FeedChecks.swift" \
  -o "$CACHE/FeedChecks"
"$CACHE/FeedChecks" "$@"
