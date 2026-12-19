#!/bin/sh
# Save a render of the real Mac app, drawn by the app itself.
#   Scripts/macshot.sh <name> [launch arguments]
# Writes .build/harbor/shots/<name>.png and a smaller <name>-s.png. A sheet opened
# with -harborSheet is saved as <name>-sheet.png. Run Scripts/build.sh mac first.
set -eu
cd "$(dirname "$0")/.."
name="$1"; shift
mkdir -p .build/harbor/shots
out="$PWD/.build/harbor/shots/$name.png"
rm -f "$out" "${out%.png}-sheet.png"
".build/harbor/mac/Build/Products/Debug/BudgetPuffin · Harbor.app/Contents/MacOS/BudgetPuffin · Harbor" \
  -harborWelcomed 1 "$@" -harborSnapshot "$out" -harborSnapshotQuit 1 \
  -ApplePersistenceIgnoreState YES >/dev/null 2>&1 || true
[ -f "$out" ] || { echo "no render written" >&2; exit 1; }
sips -Z "${SHOT_SIZE:-1700}" "$out" --out "${out%.png}-s.png" >/dev/null
echo "${out%.png}-s.png"
