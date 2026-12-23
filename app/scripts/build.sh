#!/bin/sh
# SPDX-License-Identifier: MPL-2.0
# Local apps use an ad hoc signature. Distribution signing runs separately.
set -eu
APP_DIR="$(cd "$(dirname "$0")/.." && pwd)"
REPO_ROOT="$(cd "$APP_DIR/.." && pwd)"
platform=${1:-mac}
base="${BUDGETPUFFIN_BUILD_DIR:-$REPO_ROOT/.build/budgetpuffin}/$platform"
set -- "$APP_DIR"/Sources/*/*.swift
if [ "${REVIEW:-0}" = 1 ]; then
  set -- "$@" -D BUDGETPUFFIN_REVIEW "$APP_DIR/Tests/Review.swift" "$APP_DIR/Tests/ButtonCheck.swift"
  base="$base-review"
fi
if [ "${BUDGETPUFFIN_CLOUD:-0}" = 1 ]; then
  set -- "$@" -D BUDGETPUFFIN_CLOUD
  base="$base-cloud"
fi
if [ "${BUDGETPUFFIN_RELEASE:-0}" = 1 ]; then set -- "$@" -O; fi

case "$platform" in
  mac) sdk=macosx; triple=arm64-apple-macosx15.0;;
  sim) sdk=iphonesimulator; triple=arm64-apple-ios18.0-simulator;;
  device) sdk=iphoneos; triple=arm64-apple-ios18.0;;
  *) echo 'Usage: ./app/scripts/build.sh mac|sim|device' >&2; exit 2;;
esac

# Always assemble a fresh bundle, including when rebuilding after signing.
mkdir -p "$base/cache"
stage=$(mktemp -d "$base/stage.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
name='BudgetPuffin.app'
app="$stage/$name"
if [ "$platform" = mac ]; then
  root="$app/Contents"; bin="$root/MacOS"; assets="$root/Resources"
  plist="$APP_DIR/Config/Info.plist"
else
  root="$app"; bin="$app"; assets="$app"
  plist="$APP_DIR/Config/Simulator.plist"
fi
mkdir -p "$bin" "$assets"
info="$root/Info.plist"
cp "$plist" "$info"
if [ "$platform" = device ]; then
  plutil -replace CFBundleSupportedPlatforms -json '["iPhoneOS"]' "$info"
elif [ "$platform" = sim ]; then
  # Simulator reads entitlements from Mach-O sections. Its local Keychain
  # needs an application identifier even when no Apple team is configured.
  id=$(plutil -extract CFBundleIdentifier raw "$info")
  plutil -create xml1 "$stage/sim.plist"
  plutil -insert application-identifier -string "FAKETEAMID.$id" "$stage/sim.plist"
  derq query -f xml -i "$stage/sim.plist" -o "$stage/sim.der" --raw
  set -- "$@" \
    -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __entitlements -Xlinker "$stage/sim.plist" \
    -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __ents_der -Xlinker "$stage/sim.der"
elif [ "$platform" = mac ] && [ "${REVIEW:-0}" = 1 ]; then
  plutil -replace CFBundleIdentifier -string local.budgetpuffin.review "$info"
fi
if [ "${BUDGETPUFFIN_CLOUD:-0}" = 1 ]; then
  plutil -insert CKSharingSupported -bool YES "$info"
fi
if [ -n "${BUDGETPUFFIN_VERSION:-}" ]; then plutil -replace CFBundleShortVersionString -string "$BUDGETPUFFIN_VERSION" "$info"; fi
if [ -n "${BUDGETPUFFIN_BUILD_NUMBER:-}" ]; then plutil -replace CFBundleVersion -string "$BUDGETPUFFIN_BUILD_NUMBER" "$info"; fi
cp "$APP_DIR/Resources/Sample receipt.png" "$assets/"
cp "$APP_DIR/Resources/Changelog.json" "$assets/"
cp "$REPO_ROOT/LICENSE" "$assets/LICENSE.txt"
# Release builds point to the exact source revision that was packaged.
repository=${GITHUB_REPOSITORY:-andrewkirc/BudgetPuffin}
revision=${GITHUB_SHA:-$(git -C "$REPO_ROOT" rev-parse --verify HEAD 2>/dev/null || echo main)}
plutil -insert BudgetPuffinSource -string "https://github.com/$repository/tree/$revision" "$info"
if [ ! -e "$base/icon-stamp" ] || [ "$APP_DIR/Art/Puffin.png" -nt "$base/icon-stamp" ] || [ "$APP_DIR/Art/icons.sh" -nt "$base/icon-stamp" ]; then
  sh "$APP_DIR/Art/icons.sh" "$base" "$platform"
  touch "$base/icon-stamp"
fi
if [ "$platform" = mac ]; then cp "$base/BudgetPuffin.icns" "$assets/"
else cp "$base"/BudgetPuffin*.png "$assets/"
fi
xcrun --sdk "$sdk" swiftc -module-name BudgetPuffin -module-cache-path "$base/cache" -swift-version 5 -j 4 \
  -target "$triple" -sdk "$(xcrun --sdk "$sdk" --show-sdk-path)" "$@" -o "$bin/BudgetPuffin"
codesign -s - -f "$app"
codesign --verify --strict "$app"
if [ -e "$base/$name" ]; then mv "$base/$name" "$stage/previous.app"; fi
mv "$app" "$base/$name"
echo "$base/$name"
