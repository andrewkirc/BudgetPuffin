---
name: BudgetPuffin
description: An illustrated personal ledger with a live checking forecast.
colors:
  primary: "#00664F"
  paper: "#F8F8F2"
  surface: "#FFFFFF"
  rail: "#E8EFE8"
  tide: "#CCECDD"
  ink: "#0C392F"
  subtle: "#4B5E57"
  shortfall: "#AB3C20"
  reserved: "#8A5A12"
  comparison: "#2F6690"
  primary-dark: "#80E4BC"
  paper-dark: "#101B1A"
  surface-dark: "#192927"
  rail-dark: "#142421"
  tide-dark: "#15463C"
  ink-dark: "#E1FAEA"
  subtle-dark: "#BFD0C9"
  shortfall-dark: "#FF9777"
  reserved-dark: "#F9C574"
  comparison-dark: "#8FC7EE"
typography:
  allowance:
    fontFamily: "New York, ui-serif"
    fontSize: "74px"
    fontWeight: 500
  allowance-compact:
    fontFamily: "New York, ui-serif"
    fontSize: "55px"
    fontWeight: 500
  section:
    fontFamily: "New York, ui-serif"
    fontSize: "23px"
    fontWeight: 500
  body:
    fontFamily: "SF Pro, system-ui"
    fontSize: "17px"
    fontWeight: 400
rounded:
  panel: "18px"
  allowance: "20px"
spacing:
  gutter: "34px"
  page: "22px"
  compact: "16px"
  panel: "18px"
components:
  allowance:
    backgroundColor: "{colors.tide}"
    textColor: "{colors.ink}"
    typography: "{typography.allowance}"
    rounded: "{rounded.allowance}"
  panel:
    backgroundColor: "{colors.surface}"
    padding: "{spacing.panel}"
    rounded: "{rounded.panel}"
---

# BudgetPuffin

## Overview

A coastal field guide for a daily money decision. The first spread pairs a spendable amount with the first checking shortfall. The original puffin on the headland anchors the allowance, sidebar and app icon. The figure stays visible as new charges arrive.

## Colors

Green marks spendable money and actions. Amber means money already spoken for: holds, planned costs and reserves. Coral is only for problems, such as a shortfall, an overdue bill or an error. Sea blue marks a second series or a helpful extra, such as an alternative return or a benefit. Pair every state with words, amounts or symbols. Use the adaptive colors in [Coast.swift](../app/Sources/App/Coast.swift) for both appearances. A second series uses a dashed line for distinction without color. On savings charts a solid line is recorded, a dashed line is a forecast and a dotted line is a comparison.

## Typography

Use the system serif for section headings and the lead figure. Set rows, dates and controls in the system sans. Use tabular digits in financial columns. The allowance gets the strongest size change across devices. Measurements above map to Apple points and body text follows platform defaults. Serif sizes grow with Dynamic Type up to 1.5 times.

## Layout

The full sidebar groups everyday work, shared expenses and planning. At narrower tablet widths it contracts into a rail. A wide canvas puts upcoming bills beside the forecast and assumptions beside projections. On phones the first scroll shows the spending rate and coverage together with bottom navigation. Keep the action for undoing a transfer where it was modeled. On Mac, put the shortcuts for adding and refreshing in the File menu too, so people can find them and they work on pages without those buttons.

A folding phone keeps the tabs in every position, at the side where the system puts them. Decide by the room there is, never by the device. [PageLayout.swift](../app/Sources/App/PageLayout.swift) holds those rules, and `LayoutChecks` covers them without a screen. Open and wide, a page splits at the fold into two halves that scroll on their own: the summary, then the rest. Bent across the middle, the same two parts sit above and below the fold. Mark each part with `.part(.first)` or `.part(.rest)`, use `PageColumns` for two columns and `SetupPage` for a setup step. The upper half is wide but short. Give a chart its height with `.chartHeight(_:)` and put its figures in a `ChartStack`, so the lowest point shows without scrolling, and move controls down with `.part(.first, below: true)`. Put `.foldSheet()` on a sheet so it rests below a bend. Very large text gets one wide column unless the screen is bent.

## Elevation & Depth

Use a fine inset border for a ledger panel. Reserve the offset shadow for transient confirmation. Let native sheets handle the depth of editors.

## Components

The date control opens the budget editor. The allowance strip distinguishes a two-day weekend from a daily average. The checking chart steps on dates with activity and turns coral below zero. It labels today and the lowest day in words. A dashed line means an estimate, and an amber dashed line is the amount you always keep. A touched or clicked day stays selected so it can be found in the list. On Mac, pointing previews a day. Nothing outside the chart’s dates is drawn on it. The ledger keeps date, amount and balance in the same place on every row and stacks them at the largest text sizes. The bank feed, receipt and settlement controls update a single in-memory plan.

A button’s words stay on one line. When space is short the buttons move, never the words. [Buttons.swift](../app/Sources/App/Buttons.swift) does this for you:

- Style a button with `.primary`, `.secondary` or `.quiet`, not the system’s `.borderedProminent`, `.bordered` or `.borderless`. Use `MenuButton` for a menu that looks like a button, and `NamePicker` for a menu that chooses between people, cards or accounts.
- Put actions that belong together in a `ButtonRow`, most important first. They share a line when they all fit. Otherwise every line is full: one wide button, or two equal halves. Icons go before words do. Use `ButtonRow(.edges)` at the bottom of a sheet, and `.fullWidth()` for a button on its own that should span the page.
- Small tools or links of equal weight, such as the ones under a chart, go in a `ToolRow`. Each keeps its icon and its own width, and flows onto the next line.
- Use `SideAction` for words with one button beside them, and `HeadingRow` for a heading with a small action. A heading’s action shows only its icon when space is short, so give it an icon and a tooltip.
- Keep labels to two or three words. Put amounts, dates and long names in the text beside the button. When the name is the choice, such as a purchase to link, use a `PickButton` row, where it may wrap. When a name has to be inside a button, use `ShortName`, which drops its last words instead of ending in dots. Chips do this already and flow onto more rows in a `Wrap`.
- Only the accessibility text sizes may use a second line, and only in a full-width button.

`ButtonChecks` fails when a page uses a system style or lines up buttons in a plain `HStack`. After moving buttons around, also run the button check. It lays out every page, sheet and setup screen in ten widths and lists each button whose words wrap, get cut or run off the page. Build the review app with `REVIEW=1 sh app/scripts/build.sh sim`, install it, launch it with the argument `button-check` and read `Documents/button-check.txt`. [ButtonCheck.swift](../app/Tests/ButtonCheck.swift) lists its options.

Shared pieces live in [Kit.swift](../app/Sources/App/Kit.swift). Use `MoneyField` for every dollar amount, the `.row` toggle style for settings, `PersonBadge` for people and `PuffinEmptyState` instead of a page of zeros. Editors don’t close on a stray swipe. After an edit, a message at the bottom offers Undo. Call `change(_:_:)` for quick edits made from a list.
