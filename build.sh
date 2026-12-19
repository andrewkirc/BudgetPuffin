#!/bin/sh
# Native, sample-only prototype. No project generator or provisioning needed.
set -eu
cd "$(dirname "$0")"
platform=${1:-mac}
base="$PWD/.build/editorial/$platform"
set -- ./*.swift
if [ "${REVIEW:-0}" = 1 ]; then
  set -- "$@" -D EDITORIAL_REVIEW Tests/Review.swift
  base="$base-review"
fi
app="$base/BudgetPuffin · Editorial.app"
case "$platform" in
  mac) sdk=macosx; triple=arm64-apple-macosx15.0
    root="$app/Contents"; bin="$root/MacOS"; assets="$root/Resources";;
  sim) sdk=iphonesimulator; triple=arm64-apple-ios18.0-simulator
    root="$app"; bin="$app"; assets="$app";;
  *) echo 'Usage: ./build.sh mac|sim' >&2; exit 2;;
esac
mkdir -p "$base/cache" "$bin" "$assets"
cp Info.plist "$root/Info.plist"
if [ "$platform" = sim ]; then
  cp Simulator.plist "$root/Info.plist"
fi
if [ "$platform" = mac ] && [ "${REVIEW:-0}" = 1 ]; then
  plutil -replace CFBundleIdentifier -string local.budgetpuffin.editorial.review "$root/Info.plist"
fi
cp "Sample receipt.png" "$assets/"
if [ ! -e "$base/icon-stamp" ] || [ Art/Puffin.png -nt "$base/icon-stamp" ] || [ Art/icons.sh -nt "$base/icon-stamp" ]; then
  sh Art/icons.sh "$base" "$platform"
  touch "$base/icon-stamp"
fi
if [ "$platform" = sim ]; then cp "$base"/Editorial*.png "$assets/"
else cp "$base/Editorial.icns" "$assets/"
fi
xcrun --sdk "$sdk" swiftc -module-name Editorial -module-cache-path "$base/cache" -swift-version 5 -j 4 \
  -target "$triple" -sdk "$(xcrun --sdk "$sdk" --show-sdk-path)" "$@" -o "$base/Editorial"
mv -f "$base/Editorial" "$bin/Editorial"
codesign -s - -f "$app"
echo "$app"
