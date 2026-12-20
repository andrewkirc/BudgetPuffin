#!/bin/sh
# SPDX-License-Identifier: MPL-2.0
# Make scaled resources from the checked-in 1024px SwiftUI illustration.
set -eu
art_dir="$(cd "$(dirname "$0")" && pwd)"
out=$1
case "$2" in
  mac)
    setdir="$out/BudgetPuffin.iconset"
    mkdir -p "$setdir"
    for size in 16 32 128 256 512; do
      sips -Z "$size" "$art_dir/Puffin.png" --out "$setdir/icon_${size}x${size}.png" >/dev/null
      sips -Z "$((size*2))" "$art_dir/Puffin.png" --out "$setdir/icon_${size}x${size}@2x.png" >/dev/null
    done
    iconutil -c icns "$setdir" -o "$out/BudgetPuffin.icns";;
  sim|device)
    sips -Z 120 "$art_dir/Puffin.png" --out "$out/BudgetPuffin60@2x.png" >/dev/null
    sips -Z 180 "$art_dir/Puffin.png" --out "$out/BudgetPuffin60@3x.png" >/dev/null
    sips -Z 152 "$art_dir/Puffin.png" --out "$out/BudgetPuffin76@2x.png" >/dev/null
    sips -Z 167 "$art_dir/Puffin.png" --out "$out/BudgetPuffin83.5@2x.png" >/dev/null;;
esac
