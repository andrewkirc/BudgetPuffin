#!/bin/sh
# Render one SwiftUI view to a PNG on the Mac, without Xcode or a simulator.
# It compiles the shared foundation plus the folders you name, hosts the view
# in an offscreen window at a device size, and writes the picture.
#
#   Scripts/snap.sh <out.png> <phone|pad|padwide|desk|WxH> <light|dark> <state> '<View expression>' <folders...>
#
#   Scripts/snap.sh /tmp/a.png phone dark posted 'TodayScreen()' App/Features/Today
#
# <state> is an AppModel.preview name: fresh hold posted matched review busy late
# covered solo family unlinked. Controls draw in their macOS style, so treat the
# result as a layout and color check. The simulators are the final word for iOS.
set -eu
cd "$(dirname "$0")/.."
out="$1"; size="$2"; scheme="$3"; state="$4"; expr="$5"; shift 5
case "$size" in
  phone) w=440; h=956; deck=phone ;;
  phonetall) w=440; h=2600; deck=phone ;;
  pad) w=1032; h=1376; deck=pad ;;
  padtall) w=1032; h=2600; deck=pad ;;
  padwide) w=1376; h=1032; deck=pad ;;
  desk) w=1210; h=860; deck=desk ;;
  desktall) w=1210; h=2200; deck=desk ;;
  sheet) w=560; h=760; deck=desk ;;
  *x*) w=${size%x*}; h=${size#*x}; deck=${SNAP_DECK:-desk} ;;
  *) echo "unknown size $size" >&2; exit 2 ;;
esac
work=".build/harbor/snap/$$"
mkdir -p "$work" .swift-cache "$(dirname "$out")"
trap 'rm -rf "$work"' EXIT
cat > "$work/SnapMain.swift" <<SWIFT
import AppKit
import SwiftUI

@main struct SnapMain {
  static func main() {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let dark = "$scheme" == "dark"
    let model = AppModel.preview("$state")
    model.welcomed = ProcessInfo.processInfo.environment["SNAP_WELCOME"] == nil
    let size = CGSize(width: $w, height: $h)
    let root = ZStack {
      Palette.paper
      $expr
    }
    .frame(width: size.width, height: size.height)
    .environment(model).environment(\\.deck, .$deck).tint(Palette.action)
    .environment(\\.colorScheme, dark ? .dark : .light)
    let host = NSHostingView(rootView: root)
    host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    host.frame = CGRect(origin: .zero, size: size)
    let window = NSWindow(
      contentRect: CGRect(x: -20000, y: -20000, width: size.width, height: size.height),
      styleMask: [.borderless], backing: .buffered, defer: false)
    window.appearance = host.appearance
    window.contentView = host
    window.orderBack(nil)
    host.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 1.2))
    host.layoutSubtreeIfNeeded()
    guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { exit(1) }
    host.cacheDisplay(in: host.bounds, to: rep)
    let png = rep.representation(using: .png, properties: [:])!
    try! png.write(to: URL(fileURLWithPath: "$out"))
    exit(0)
  }
}
SWIFT
base="Core/*.swift App/Design/*.swift App/Model/*.swift App/Kit/*.swift"
extra=""
[ $# -gt 0 ] && extra=$(find "$@" -name '*.swift' | sort)
# shellcheck disable=SC2086
swiftc -swift-version 5 -parse-as-library -module-name BudgetPuffin -Onone \
  -module-cache-path "$PWD/.swift-cache" -target arm64-apple-macosx15.0 \
  $base $extra "$work/SnapMain.swift" -o "$work/snap" 2>&1 | grep -E "error" | sort -u | head -40 || true
[ -x "$work/snap" ] || { echo "snap: build failed" >&2; exit 1; }
"$work/snap"
echo "$out"
