#!/bin/sh
# SPDX-License-Identifier: MPL-2.0
set -eu
cd "$(dirname "$0")"
base=${BUDGETPUFFIN_BUILD_DIR:-$PWD/.build/budgetpuffin}
case "${1:-mac}" in
  mac) open "$base/mac/BudgetPuffin.app"; exit;;
  phone) id=2E54381E-7DE2-48B1-A440-D5AC808EA89E;;
  tablet) id=519F7058-8788-4C81-A548-9E078206CF07;;
  *) echo "Usage: ./launch.sh mac|phone|tablet"; exit 2;;
esac
shift
xcrun simctl bootstatus "$id" -b
developer="$(xcode-select -p)"
if [ -d "$developer/../Applications/DeviceHub.app" ]; then
  open -g "$developer/../Applications/DeviceHub.app"
else
  open "$developer/Applications/Simulator.app" --args -CurrentDeviceUDID "$id"
fi
app="$base/sim/BudgetPuffin.app"
bundle=$(plutil -extract CFBundleIdentifier raw "$app/Info.plist")
xcrun simctl install "$id" "$app"
xcrun simctl launch --terminate-running-process "$id" "$bundle" "$@"
