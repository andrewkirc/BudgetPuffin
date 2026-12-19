---
name: BudgetPuffin · Coastal
description: North Atlantic Field Ledger design system for macOS, iPhone, and iPad.
colors:
  light:
    canvas: "#F6F3EC"
    surface: "#FFFFFF"
    surfaceSecondary: "#EFECE4"
    hairline: "#DFDBD2"
    ink: "#15202B"
    inkSecondary: "#536270"
    fjordTeal: "#0C7C7B"
    puffinCoral: "#E55A32"
    beaconAmber: "#C97A12"
    cliffCrimson: "#C83737"
    atlanticBlue: "#2D669B"
    duskIndigo: "#5D50B8"
  dark:
    canvas: "#0F151C"
    surface: "#18212B"
    surfaceSecondary: "#121A22"
    hairline: "#2A3644"
    ink: "#F2F5F8"
    inkSecondary: "#9BA9B8"
    fjordTeal: "#2CC7C2"
    puffinCoral: "#FF744A"
    beaconAmber: "#F2AE40"
    cliffCrimson: "#F25F60"
    atlanticBlue: "#5EA0DF"
    duskIndigo: "#9488F0"
typography:
  heroMoney:
    fontFamily: "SF Pro Rounded, ui-rounded"
    tabularDigits: true
    mutedCentsOpacity: 0.56
  interface:
    fontFamily: "SF Pro, system-ui"
spacing:
  cardRadius: "14pt"
  controlRadius: "10pt"
  cardPadding: "16pt"
  sectionSpacing: "20pt"
  minTouchTarget: "44pt"
---

# BudgetPuffin · Coastal — Design System

## Visual World: North Atlantic Field Ledger

BudgetPuffin · Coastal replaces the initial unstyled wireframe with a calm, tactile coastal field-ledger world derived directly from the Atlantic Puffin (*Fratercula arctica*) and maritime watch stations.

- **Light Mode ("Sea-Mist Paper & Puffin Bill")**: Warm limestone parchment (`#F6F3EC`) paired with crisp ivory ledger sheets (`#FFFFFF`), 1pt warm hairlines (`#DFDBD2`), abyssal slate ink (`#15202B`), deep fjord teal (`#0C7C7B`) for liquidity and positive runway, and puffin-bill coral-vermilion (`#E55A32`) reserved for primary actions and attention focus.
- **Dark Mode ("Midnight Fjord & Beacon")**: Deep slate-obsidian hull canvas (`#0F151C`), buoyant charcoal surfaces (`#18212B`), sea-salt typography (`#F2F5F8`), luminous fjord mint-teal (`#2CC7C2`), and beacon amber/crimson shortfall cues.
- **Single Elevation Grammar**: Ledger cards use 14pt continuous corners and a clean 1pt hairline border over tonal surface separation—never heavy competing drop shadows or nested card stacks.

## Pip the Lookout Puffin (`PuffinMascotView`)

Rather than decorative clip-art, Pip is an animated, pure-SwiftUI vector Atlantic Puffin companion whose posture and vector props react directly to the live financial model (with full `accessibilityReduceMotion` support and tap feedback):

| State (`PuffinState`) | Trigger | Visual Cue |
|---|---|---|
| `watchfulTide` | Checking dips below $0 (even with positive spending money) | Glowing amber lighthouse lantern + plain-English shortfall cause |
| `jugglingHold` | Active pending card authorization (e.g. $80 dinner hold) | Floating shimmering hold ticket |
| `underBudgetCatch` | Matched charge beats planned reserve (e.g. $186.50 vs $200 groceries) | Silver-teal catch & sparkle |
| `needsReview` | Uncertain bank match or expired bank consent waiting | Amber magnifier cue |
| `overBudget` | Remaining spending room falls below $0 | Sheltered stance + crimson tide cue |
| `settled` | Shared household tab or group ledger fully settled | Celebratory wing lift + sea-glass checkmark |
| `calmWaters` | Positive spending room and positive checking floor | Gentle breathing ripple |

## Legible Money & Typography

- **SF Pro** carries navigation, tables, forms, and explanations; **SF Pro Rounded** with `.monospacedDigit()` carries hero allowances and monetary totals.
- Large hero balances use dimmed fractional cents (`56%` opacity, `64%` scale) so `$13.39`, `-$510.00`, and `$4,954,759.44` scan instantly without losing cent precision.
- Every monetary column right-aligns with tabular figures; negative checking balances and over-budget states tint in Cliff Crimson.

## Adaptive Platform Ergonomics

- **macOS (`BudgetPuffin · Coastal.app`)**: Full-canvas `NavigationSplitView` sidebar (live shortfall, pending, and suggestion badges + appearance switcher + Household/Sync/Reset controls), side-by-side Two-Answers Hero on Today, side-by-side Receipt Studio with drag/drop + `⇧⌘V` paste + `⌘O` open, Master-Detail Group Ledgers, and keyboard shortcuts (`⌘1`–`⌘9`, `⌘N`, `⌘R`, `⇧⌘S`, `⇧⌘P`).
- **iPhone (`BudgetPuffinCoastal.app`, compact width)**: One-handed 5-tab `TabView` (`Today`, `Activity`, `Cash Flow`, `Shared`, `Plan`), large scrolling titles, 44pt+ touch targets, `PhotosPicker` + Files + clipboard paste in Receipt Studio, and a structured `Plan & Ledgers` hub linking into all 6 planning suites and reusable group ledgers.
- **iPad (`BudgetPuffinCoastal.app`, regular width)**: Width-aware `NavigationSplitView` that automatically switches between multi-column layouts (landscape) and spacious full-width stacked sheets (portrait with sidebar open or Split View), eliminating double-sidebar cramping and truncated metrics.
