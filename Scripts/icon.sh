#!/bin/sh
# Regenerate the app icon PNGs from the vector puffin, so the icon and the
# mascot always match. No Xcode or simulator needed.
#
#   Scripts/icon.sh
#
# It compiles Scripts/IconMain.swift with App/Design/Puffin.swift and
# App/Design/Palette.swift (plus Core, which Palette refers to), then writes
# every PNG and Contents.json into App/Assets.xcassets/AppIcon.appiconset.
set -eu
cd "$(dirname "$0")/.."
work=".build/harbor/icon"
set_dir="App/Assets.xcassets/AppIcon.appiconset"
mkdir -p "$work" .swift-cache
swiftc -swift-version 5 -parse-as-library -module-name BudgetPuffinIcon -Onone \
  -module-cache-path "$PWD/.swift-cache" -target arm64-apple-macosx15.0 \
  Core/*.swift App/Design/Palette.swift App/Design/Puffin.swift Scripts/IconMain.swift \
  -o "$work/icon"
rm -f "$set_dir"/*.png
"$work/icon" "$set_dir"
for f in "$set_dir"/*.png; do
  printf '%s ' "$(basename "$f")"
  sips -g pixelWidth -g pixelHeight -g hasAlpha "$f" | awk 'NR>1 { printf "%s %s ", $1, $2 } END { print "" }'
done
