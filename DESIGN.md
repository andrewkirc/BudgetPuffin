---
name: Budget Prototype
description: A macOS spending plan and checking forecast.
typography:
  allowance:
    fontFamily: "ui-rounded, system-ui"
    fontSize: "33px"
    fontWeight: 600
spacing:
  metric: "4px"
  ledger: "10px"
  section: "20px"
  gutter: "30px"
components:
  allowance:
    typography: "{typography.allowance}"
  forecast:
    height: "125px"
  forecast-expanded:
    height: "160px"
---

# Budget Prototype

## Overview

A personal ledger puts the allowance first. Aligned columns show how charges, reserves and shared purchases affect the totals.

## Colors

Use macOS system colors. Teal highlights the weekday allowance, available funds and checking line. Red flags negative balances and overspending. Keep warning text in the primary label color and use secondary text for counts and assumptions.

## Typography

Use the rounded system face with tabular digits for allowances. Use bold `.title2` for section headings and semibold totals. Right-align monetary columns with `.monospacedDigit()`.

## Layout

The preview units above map one-to-one to SwiftUI points. A resizable sidebar (185–250 pt) sits beside a scrolling detail pane (up to 1120 pt). Dividers separate the three equal allowance columns and the full-width sections. Keep the spending plan and shared ledger side by side.

## Components

- **Allowance** shows a weekday rate, a two-day weekend rate and the daily average as an alternative. Put the applicable count under each value.
- **Forecast** uses a stepped line and dashed zero rule. Mark a negative low with an orange point and warning triangle. State the amount and date above the chart.
- **Controls** use a native toolbar for new entries, links for section actions and sheets for edits. Keep the simulation notice in the sidebar footer.
