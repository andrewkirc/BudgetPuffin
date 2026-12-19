# BudgetPuffin · Editorial
## Platform
ios

Native SwiftUI on iPhone, iPad and macOS. This branch builds a Mac app and a universal iPhone and iPad app for both Simulator and devices.

## Stack
SwiftUI, Swift Charts, Foundation and Vision. A local Swift model holds cents, split snapshots, household tabs, cash schedules and long-term scenarios in a device-local encrypted store.

## Users
One cardholder manages a spending plan alone, with a partner or in a family. Household display names and permissions are editable. People in a group ledger are independent of household membership.

## Product Purpose
Answer two daily questions together. How much can I spend today? Will my checking account cover the bills? A positive allowance can coexist with a shortfall. Let people trace the answer, match actual charges against reserves and model a transfer before taking action.

## Receipt review
Recognize receipt photos and email screenshots on device. Let the cardholder correct lines, match the charge and check everyone's allocation before saving.

## Modes and data
The offline household reproduces the repository’s December 18, 2026 sample. It simulates account activity, statement import and household sharing. Edits to the sample disappear when the app quits.

A personal budget starts empty and uses the local calendar. The app saves an encrypted budget on this device. Users can enter activity manually, import Apple Card CSV files or connect USD accounts through read-only SimpleFIN Bridge. The Bridge credential stays in Keychain. An encrypted backup can start a separate budget on a new device.

The cardholder can export a read-only statement for one household member. Provisioned builds also support private CloudKit invitations and optional updates. No transfer, trade or repayment moves money.
