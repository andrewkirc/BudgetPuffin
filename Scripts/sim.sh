#!/bin/sh
# Install and launch the iOS build on one of the two dedicated simulators.
#   Scripts/sim.sh phone|pad [launch arguments]
#   Scripts/sim.sh shot phone|pad <name> [launch arguments]   also saves a screenshot
# Only these two simulators are ever addressed, always by UDID.
set -eu
cd "$(dirname "$0")/.."
ID=local.budgetpuffin.harbor
APP=".build/harbor/ios/Build/Products/Debug-iphonesimulator/BudgetPuffin · Harbor.app"
udid() {
  case "$1" in
    phone) echo 55754EB6-0F99-463A-9A2C-E16C3B6DD933 ;;
    pad) echo 2B052772-2F46-4908-810A-9A24D553593D ;;
    *) echo "unknown device $1" >&2; exit 2 ;;
  esac
}
shot=""
if [ "$1" = "shot" ]; then shot="$3"; device="$2"; shift 3; else device="$1"; shift; fi
U=$(udid "$device")
xcrun simctl bootstatus "$U" -b >/dev/null 2>&1 || true
xcrun simctl install "$U" "$APP"
xcrun simctl launch --terminate-running-process "$U" "$ID" "$@" >/dev/null
if [ -n "$shot" ]; then
  mkdir -p .build/harbor/shots
  sleep "${SHOT_DELAY:-3}"
  xcrun simctl io "$U" screenshot ".build/harbor/shots/$shot.png" >/dev/null 2>&1
  sips -Z "${SHOT_SIZE:-1100}" ".build/harbor/shots/$shot.png" --out ".build/harbor/shots/$shot-s.png" >/dev/null
  echo ".build/harbor/shots/$shot-s.png"
fi
