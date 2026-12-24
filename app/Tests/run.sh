#!/bin/sh
# SPDX-License-Identifier: MPL-2.0
set -eu
APP_DIR="$(cd "$(dirname "$0")/.." && pwd)"
REPO_ROOT="$(cd "$APP_DIR/.." && pwd)"
python3 "$APP_DIR/scripts/test_release.py"
CACHE="$REPO_ROOT/.build/swift-cache"
mkdir -p "$CACHE"
for test in PlanningChecks SpendingChecks BankChecks ForecastChecks LiveChecks SharingChecks BackupChecks AutomaticChecks RecurringChecks OnboardingChecks MoneyChecks TodayChecks ScheduleChecks SavingsChecks RegisterChecks TabsChecks NameChecks LoanChecks PatternChecks CardChecks LayoutChecks ButtonChecks; do
  swiftc -module-cache-path "$CACHE" \
    "$APP_DIR/Sources/App/Buttons.swift" \
    "$APP_DIR/Sources/App/PageLayout.swift" \
    "$APP_DIR/Sources/Budget/BudgetSeed.swift" \
    "$APP_DIR/Sources/Budget/Money.swift" \
    "$APP_DIR/Sources/Budget/Plan.swift" \
    "$APP_DIR/Sources/Budget/Schedule.swift" \
    "$APP_DIR/Sources/Budget/AutomaticBudget.swift" \
    "$APP_DIR/Sources/Budget/CardCash.swift" \
    "$APP_DIR/Sources/Budget/CardForecast.swift" \
    "$APP_DIR/Sources/Budget/PeriodParts.swift" \
    "$APP_DIR/Sources/Budget/Register.swift" \
    "$APP_DIR/Sources/Budget/Cards.swift" \
    "$APP_DIR/Sources/Budget/TodayFacts.swift" \
    "$APP_DIR/Sources/Banking/BankModel.swift" \
    "$APP_DIR/Sources/Banking/AccountNames.swift" \
    "$APP_DIR/Sources/Banking/BankNames.swift" \
    "$APP_DIR/Sources/Banking/BankFeed.swift" \
    "$APP_DIR/Sources/Banking/CardCredits.swift" \
    "$APP_DIR/Sources/Banking/BankDecisions.swift" \
    "$APP_DIR/Sources/Banking/RecurringPayments.swift" \
    "$APP_DIR/Sources/Storage/BudgetStore.swift" \
    "$APP_DIR/Sources/Storage/BudgetBackup.swift" \
    "$APP_DIR/Sources/Sharing/Sharing.swift" \
    "$APP_DIR/Sources/Household/Household.swift" \
    "$APP_DIR/Sources/Household/Tabs.swift" \
    "$APP_DIR/Sources/Household/ExpenseDraft.swift" \
    "$APP_DIR/Sources/Household/SettleTerms.swift" \
    "$APP_DIR/Sources/Receipts/ReceiptScan.swift" \
    "$APP_DIR/Sources/Planning/Planning.swift" \
    "$APP_DIR/Sources/Planning/SavingsForecast.swift" \
    "$APP_DIR/Sources/Planning/SavingsModel.swift" \
    "$APP_DIR/Sources/Planning/Loans.swift" \
    "$APP_DIR/Sources/Ledger/Ledger.swift" \
    "$APP_DIR/Tests/$test.swift" \
    -o "$CACHE/$test"
  "$CACHE/$test"
done
sh "$APP_DIR/Tests/feed.sh"
