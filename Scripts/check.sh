#!/bin/sh
# Typecheck the app for macOS and the iOS Simulator without Xcode.
#   Scripts/check.sh                       every app source file
#   Scripts/check.sh App/Features/Shared   the shared foundation plus that feature only
# The second form lets one feature be checked while others are still in progress.
set -eu
cd "$(dirname "$0")/.."
mkdir -p .swift-cache
base="Core/*.swift App/Design/*.swift App/Model/*.swift App/Kit/*.swift"
if [ $# -eq 0 ]; then
  files=$(find Core App -name '*.swift' | sort)
else
  files="$(ls $base) $(find "$@" -name '*.swift' | sort)"
fi
status=0
for target in "arm64-apple-macosx15.0 macosx" "arm64-apple-ios18.0-simulator iphonesimulator"; do
  set -- $target
  echo "== $2"
  # shellcheck disable=SC2086
  if out=$(swiftc -typecheck -swift-version 5 -parse-as-library -module-name BudgetPuffin \
    -module-cache-path "$PWD/.swift-cache" -target "$1" -sdk "$(xcrun --sdk "$2" --show-sdk-path)" \
    $files 2>&1); then echo "ok"; else status=1; echo "FAILED"; fi
  echo "$out" | grep -E "error:|warning: " | sort -u | head -50 || true
done
exit $status
