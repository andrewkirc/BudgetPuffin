#!/bin/sh
# Run the UI flow tests on one of the two dedicated simulators, by UDID.
#   Scripts/uitest.sh phone|pad [TestName]
# Results go to .build/harbor/results. Sample data only; nothing leaves the Mac.
set -eu
cd "$(dirname "$0")/.."
case "${1:-phone}" in
  phone) U=55754EB6-0F99-463A-9A2C-E16C3B6DD933 ;;
  pad) U=2B052772-2F46-4908-810A-9A24D553593D ;;
  *) echo "usage: Scripts/uitest.sh phone|pad [TestName]" >&2; exit 2 ;;
esac
only=""
[ -n "${2:-}" ] && only="-only-testing:HarborUITests/HarborUITests/$2"
mkdir -p .build/harbor/results
rm -rf ".build/harbor/results/$1.xcresult"
xcodebuild test -project BudgetPuffin.xcodeproj -scheme BudgetPuffin \
  -destination "platform=iOS Simulator,id=$U" -derivedDataPath .build/harbor/ios \
  -resultBundlePath ".build/harbor/results/$1.xcresult" -parallel-testing-enabled NO $only 2>&1 \
  | grep -E "^Test Case|error:|failed|passed|Executed|TEST (SUCCEEDED|FAILED)|BUILD FAILED" || true
