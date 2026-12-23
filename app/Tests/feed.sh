#!/bin/sh
# SPDX-License-Identifier: MPL-2.0
set -eu
APP_DIR="$(cd "$(dirname "$0")/.." && pwd)"
REPO_ROOT="$(cd "$APP_DIR/.." && pwd)"
CACHE="$REPO_ROOT/.build/swift-cache"
mkdir -p "$CACHE"
# Keep private input for the runner. Concurrent builds publish only complete executables.
stage=$(mktemp -d "$CACHE/feed.XXXXXXXX")
trap 'rm -f "$stage/FeedChecks"; rmdir "$stage"' EXIT
swiftc -module-cache-path "$CACHE" -swift-version 5 \
  "$APP_DIR/Sources/Budget/BudgetSeed.swift" \
  "$APP_DIR/Sources/Budget/Money.swift" \
  "$APP_DIR/Sources/Budget/Plan.swift" \
  "$APP_DIR/Sources/Budget/Schedule.swift" \
  "$APP_DIR/Sources/Budget/AutomaticBudget.swift" \
  "$APP_DIR/Sources/Budget/CardCash.swift" \
  "$APP_DIR/Sources/Budget/CardForecast.swift" \
  "$APP_DIR/Sources/Budget/PeriodParts.swift" \
  "$APP_DIR/Sources/Budget/Cards.swift" \
  "$APP_DIR/Sources/Banking/BankModel.swift" \
  "$APP_DIR/Sources/Banking/BankNames.swift" \
  "$APP_DIR/Sources/Banking/BankFeed.swift" \
  "$APP_DIR/Sources/Banking/CardCredits.swift" \
  "$APP_DIR/Sources/Banking/BankDecisions.swift" \
  "$APP_DIR/Sources/Banking/RecurringPayments.swift" \
  "$APP_DIR/Sources/Banking/SimpleFIN.swift" \
  "$APP_DIR/Sources/Banking/BankConnection.swift" \
  "$APP_DIR/Sources/Storage/BudgetStore.swift" \
  "$APP_DIR/Sources/Banking/PendingBankSetup.swift" \
  "$APP_DIR/Sources/Banking/AccountNames.swift" \
  "$APP_DIR/Sources/Banking/AccountClues.swift" \
  "$APP_DIR/Sources/Banking/BankSetupModel.swift" \
  "$APP_DIR/Sources/Banking/BankStatement.swift" \
  "$APP_DIR/Sources/Household/Household.swift" \
  "$APP_DIR/Sources/Receipts/ReceiptScan.swift" \
  "$APP_DIR/Sources/Planning/Planning.swift" \
  "$APP_DIR/Sources/Planning/SavingsForecast.swift" \
  "$APP_DIR/Sources/Planning/SavingsModel.swift" \
  "$APP_DIR/Sources/Planning/Loans.swift" \
  "$APP_DIR/Sources/Ledger/Ledger.swift" \
  "$APP_DIR/Tests/RolePreferenceChecks.swift" \
  "$APP_DIR/Tests/SavingsLinkChecks.swift" \
  "$APP_DIR/Tests/SimpleFINDiscovery.swift" \
  "$APP_DIR/Tests/RecognitionChecks.swift" \
  "$APP_DIR/Tests/AccountChecks.swift" \
  "$APP_DIR/Tests/FeedChecks.swift" \
  -o "$stage/FeedChecks" </dev/null
mv -f "$stage/FeedChecks" "$CACHE/FeedChecks"
"$CACHE/FeedChecks" "$@"
