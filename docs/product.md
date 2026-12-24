# BudgetPuffin

## Platform

BudgetPuffin uses native SwiftUI on iPhone, iPad and macOS. It builds a Mac app and a universal iPhone and iPad app for both Simulator and devices. Pages fit the room they have, from a small phone to a resized iPad window. An open iPhone Duo shows two columns that meet at the fold.

## Stack
SwiftUI, Swift Charts, Foundation and Vision. A local Swift model holds cents, split snapshots, household tabs, cash schedules and long-term scenarios in a device-local encrypted store.

## Users
One cardholder manages a spending plan alone, with a partner or in a family. Household display names and permissions are editable. Roommates and friends share tabs the same way. A guest in an event can be linked to someone the cardholder already shares a tab with, so each person has one balance.

## Product Purpose
Answer two daily questions together. How much can I spend today? Will my checking account cover the bills? Use upcoming checking balances and a user-adjustable cushion to limit daily spending. Let people trace the answer, match actual charges against reserves and model a transfer before taking action.

## Receipt review
Recognize receipt photos and email screenshots on device. Let the cardholder correct lines, match the charge and check everyone's allocation before saving.

## Modes and data
The offline household reproduces the repository’s December 18, 2026 sample. It simulates account activity, statement import and household sharing. Edits to the sample disappear when the app quits.

A personal budget starts with bank discovery or a manual checking balance. Users review suggested income, bills, savings, card payments and planned purchases before the first estimate. The app calculates weekday, two-day weekend and daily average amounts using the local calendar. The user can adjust the weekend share or the amount to keep in checking. Household setup and card splits are optional.

A payment to a linked card moves money and isn’t spending. If the bank doesn’t say where a payment went, it counts as money out until the card shows it. If the card shows it before checking does, the amount is held for up to a week. The checking forecast estimates each linked card’s last statement when there is enough history. The user can plan for the full balance, a fixed amount or their own schedule instead. The app settles bank entries it’s sure about, lists them, and asks only about the rest.

Savings shows recorded balances and a forecast on one timeline. Balances come from the user, from cleared payments that save into an account, or from a linked bank. Goals live on accounts and can have a date. Forecasts are estimates in whole dollars. An account's bank balance is always its total, and any investments the bank lists only explain it.

A linked loan fills in Debt payoff, and the first mortgage fills in the Mortgage page. Its balance follows the bank and counts once in net worth. The app asks for an interest rate instead of assuming one. In a new budget, credit cards count as paid in full until the user says one carries a balance.

The app saves an encrypted budget on this device. Users can enter activity manually, import Apple Card CSV files or connect USD accounts through read-only SimpleFIN Bridge. The Bridge credential stays in Keychain. An encrypted backup can start a separate budget on a new device.

The cardholder can export a read-only statement for one household member. Provisioned builds also support private CloudKit invitations and optional updates. No transfer, trade or repayment moves money.
