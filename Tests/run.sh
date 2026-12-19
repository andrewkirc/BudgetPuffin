#!/bin/sh
# Model checks. They compile only the Foundation code in Core with the sample data.
set -eu
cd "$(dirname "$0")/.."
mkdir -p .swift-cache
for test in PlanningChecks SpendingChecks HarborChecks; do
  swiftc -swift-version 5 -module-cache-path "$PWD/.swift-cache" Core/*.swift "Tests/$test.swift" -o ".swift-cache/$test"
  ".swift-cache/$test"
done
