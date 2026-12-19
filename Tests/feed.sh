#!/bin/sh
# SPDX-License-Identifier: MPL-2.0
set -eu
cd "$(dirname "$0")/.."
mkdir -p .swift-cache
swiftc -module-cache-path "$PWD/.swift-cache" -swift-version 5 \
  BudgetSeed.swift Plan.swift BankModel.swift BankFeed.swift SimpleFIN.swift \
  BankConnection.swift BankStatement.swift Household.swift ReceiptScan.swift \
  Planning.swift Ledger.swift Tests/FeedChecks.swift -o .swift-cache/FeedChecks
.swift-cache/FeedChecks "$@"
