#!/bin/sh
# Build BudgetPuffin · Harbor with sample data only.
#   Scripts/build.sh mac            build the Mac app
#   Scripts/build.sh ios            build for the iOS Simulator (iPhone and iPad)
# Output goes to .build/harbor, separate from any other build of this repository.
set -eu
cd "$(dirname "$0")/.."
PHONE=55754EB6-0F99-463A-9A2C-E16C3B6DD933
case "${1:-mac}" in
  mac)
    xcodebuild -project BudgetPuffin.xcodeproj -scheme BudgetPuffin -configuration Debug \
      -destination 'platform=macOS,arch=arm64' -derivedDataPath .build/harbor/mac build 2>&1 \
      | grep -E "error|warning: unre|BUILD (SUCCEEDED|FAILED)" || true
    echo ".build/harbor/mac/Build/Products/Debug/BudgetPuffin · Harbor.app" ;;
  ios)
    xcodebuild -project BudgetPuffin.xcodeproj -scheme BudgetPuffin -configuration Debug \
      -destination "platform=iOS Simulator,id=$PHONE" -derivedDataPath .build/harbor/ios build 2>&1 \
      | grep -E "error|warning: unre|BUILD (SUCCEEDED|FAILED)" || true
    echo ".build/harbor/ios/Build/Products/Debug-iphonesimulator/BudgetPuffin · Harbor.app" ;;
  *) echo "usage: Scripts/build.sh mac|ios" >&2; exit 2 ;;
esac
