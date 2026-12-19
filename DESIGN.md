---
name: BudgetPuffin · Harbor
description: Design notes for the Harbor design of BudgetPuffin on Mac, iPhone and iPad.
colors:
  paper: "#F8F2E6"
  paper-dark: "#0E1620"
  card: "#FFFDF8"
  card-dark: "#172230"
  ink: "#1C2630"
  ink-dark: "#F4ECDD"
  action: "#C6470F"
  beak: "#E8612A"
  sun: "#F2B33D"
  sea: "#1F7F8E"
  kelp: "#2E8B63"
  coral: "#D4412F"
  dusk: "#5557A0"
  plum: "#8E4B7F"
typography:
  narrative:
    fontFamily: "ui-serif, New York"
    fontWeight: 600
  money:
    fontFamily: "ui-rounded, system-ui"
    fontWeight: 700
    fontFeature: "tabular-nums"
rounded:
  card: "22px"
  inner: "14px"
  control: "12px"
spacing:
  s: "8px"
  m: "14px"
  l: "20px"
  page: "24px"
---

# BudgetPuffin · Harbor

## Overview

Harbor treats a household budget as a short story told at the kitchen table. Every page opens with one plain sentence that answers the question you came with. The numbers that back it up sit on warm paper cards below. A puffin keeps you company and changes mood with the news.

The design moves from **today** to **the long view**. Daily pages feel like dawn: warm paper, beak orange and sun yellow. Shared and cash pages feel like the shore: sea teal and kelp green. Planning pages feel like dusk: indigo and plum. The change of light tells you how far ahead you are looking.

## Principles

1. **Say it first.** A sentence in the serif face states the answer. Figures inside it are colored, never the only signal.
2. **Two answers stay together.** "Can I keep spending?" and "Will checking cover the bills?" can disagree. They always appear side by side.
3. **Money is legible.** Amounts use the rounded face with tabular digits. Cents are smaller than dollars. Negative amounts carry a minus sign and an icon as well as coral.
4. **Show what is simulated.** Anything scripted wears a "Simulated" badge. Sample data is named in the sidebar and the Field guide.
5. **Everything can be undone.** Each change raises a toast with Undo. Destructive actions ask first.
6. **Whimsy is earned.** The puffin, the stamps and the tide are decoration on top of clear information. They respect Reduce Motion and are hidden from VoiceOver.

## Colors

Colors are defined once in `App/Design/Palette.swift`, each with a light and a dark value.

- **Paper and card.** Cream paper `#F8F2E6` and near-white cards in light. Deep sea `#0E1620` and navy cards `#172230` in dark.
- **Ink.** Three steps of text color. All meet 4.5:1 on paper and on cards.
- **Tones.** Eight named tones: beak, sun, sea, kelp, coral, dusk, plum and neutral. Each has a fill, a darker ink for text, a soft wash for backgrounds and a color for text on the fill.
- **Meaning.** Beak is the primary action and today's number. Sea is checking and money owed to you. Kelp is covered, matched and done. Coral is a shortfall or a removal. Sun is reserved money. Dusk and plum belong to the long view. Members and cards each get a steady tone.

## Typography

- **Titles and narrative** use the system serif (New York) in semibold.
- **Money** uses the rounded system face, bold, with tabular digits. Sizes run from hero (the daily number) to row.
- **Body and labels** use the system face. Section overlines are small rounded capitals with tracking.
- All text uses Dynamic Type styles. Rows wrap before they truncate.

## Layout

- **Page.** `Page` gives every screen the mood background, a header and a width limit. The header holds an overline, the title, the narrative sentence and one accessory.
- **Board.** `Board` is a masonry layout. It shows one column on iPhone, two on iPad and three on a wide Mac window. A card can span columns.
- **Mac** uses the whole window: a drawn sidebar with every page, a toolbar, menus with shortcuts, tables with aligned figures, and a detail panel beside lists.
- **iPad** uses two panes and large touch targets, with a tab bar across the top and floating Sync, Receipt and Add buttons within thumb reach.
- **iPhone** is one column with five tabs. The daily number, the two answers and anything that needs a decision come first. A floating Add button sits above the tab bar.

## Components

- **Card and well.** A card is a raised paper surface with a 22 pt radius. A well is an inset area for a group of figures.
- **Charge ticket.** A charge looks like a ticket stub with a perforated edge, a split bar that shows each person's exact share, and a stamp: HOLD, POSTED, MATCHED or REFUND. A posted hold keeps its earlier amount as "was $80.00".
- **Tide chart.** Checking is drawn as a tide. Water above the line is money in the account. The first day below zero is flagged in coral.
- **Settlement calendar.** The shared tab is a row of dated jars that fill as payments arrive, oldest first.
- **Waterline.** Net worth stacks what you own above a waterline and hangs what you owe below it.
- **Receipt paper.** A receipt is a sheet with a torn edge. People sit above it as plates with running totals. A stamp appears when every cent is assigned.
- **Sheet scaffold.** Every editor shares one frame: icon, title, one-line purpose, the form, then the primary action. On the Mac it is a dialog with Return and Escape. On iPhone and iPad the action is pinned within thumb reach.
- **Toast.** Feedback appears at the bottom with an icon, one sentence and Undo.
- **Puffin.** The mascot is drawn in SwiftUI shapes with six moods: content, happy, alert, sleepy, proud and curious. The app icon comes from the same drawing (`Scripts/icon.sh`).

## Motion and feedback

Transitions are short springs. Numbers animate when they change. The puffin blinks and bobs slowly at larger sizes. All of this stops when Reduce Motion is on.

## Accessibility

- Color is never the only signal. Status uses words, icons and stamps.
- Charts and pictures have a text summary as their accessibility value.
- Controls are at least 44 pt on touch devices and carry labels and identifiers.
- Light, dark and system appearances are available on every device.
