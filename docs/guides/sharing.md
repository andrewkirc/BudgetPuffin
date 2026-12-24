# Sharing a tab

## Send a summary

This is the quickest way to tell someone what they owe, or what you owe them. It works with any messaging app, and the other person doesn’t need BudgetPuffin.

1. Open **Tabs** and choose the person. Choose **Send summary**.
2. Read the message and change anything you like. It lists the open costs, their share of each and what has been paid. Purchase names can contain private information typed by you or imported from a bank.
3. Choose **Send** and pick an app.

The summary covers everything between the two of you, including events. It leaves out your cards, your notes and what anyone else owes. Nothing is sent until you choose an app and send it there.

## Read-only statements

A statement is a longer, dated copy that someone can open in BudgetPuffin. Each recipient can use a different Apple Account and can open a statement without setting up a personal budget. The sample household is a local preview. Use a personal budget to send a real statement.

### Review what someone sees

1. Open **Tabs**. Add the person, or rename them under **Set up → People** first.
2. Open **Set up → Statement files and iCloud**. Select a member if there are several. Expand **Purchases** and **Payments** to review the exact rows.
3. Check the names carefully. Purchase names can contain private information typed by the cardholder or imported from a bank. The statement includes the member’s display name, each nonzero share with its purchase and due dates, bills they paid for you, pending status, refunds, payments, the balance in US dollars and a creation timestamp. It includes all recorded history for this member. Pending amounts can change.

The balance is the sum of that member’s assigned amounts, less your share of bills they paid and less their payments. A negative balance means you owe them. Amounts you evened out with a group are listed with the payments. Entries kept only inside an event are left out, along with any payment toward them. When that changes the total, the app says how much is missing. Send a summary to include everything. The app also leaves out personal purchases, your notes, other people’s shares, receipt lines and images, card and account fields, bank identifiers, source credentials, savings, investments, loans and forecasts. Sending a statement does not transfer money or grant access to the budget.

### Send a file from any build

Choose **Export statement** and save the JSON file. Use a private channel to send it. Anyone with a copy can read or change it. Copies cannot be recalled.

On the receiving device choose **Tabs → Set up → Statement files and iCloud** in a budget. Choose **Open statement file**. The app validates the format, calendar dates and totals, then displays the copy without merging anything into the personal budget. Check the source separately because a valid file can still be edited. Open a newer copy to see updates.

### Share through iCloud

Use [builds configured for CloudKit](../distribution.md) on both devices. Sign in to iCloud through the operating system. BudgetPuffin does not ask for an Apple Account password.

1. In **Statement files and iCloud**, choose **Check iCloud**. Select the member and enter their Apple Account email. Verify the address before confirming **Create invitation**. This saves the reviewed statement to the cardholder’s private iCloud database. The invitation restricts access to one recipient. Apple handles identity checks, including [verification of email addresses](https://developer.apple.com/documentation/cloudkit/ckcontainer/shareparticipant%28foremailaddress%3A%29).
2. Choose **Send invitation link** and send it to the intended recipient. The recipient opens the link and chooses **Accept invitation**. If the system does not route the link into the app, open **Statement files and iCloud → Have an invitation link?**, paste it and choose **Review invitation**. Accept only invitations you recognize.
3. On another device using the recipient’s Apple Account, open **Statement files and iCloud → Check iCloud → Shared with you**. Choose **Refresh iCloud** to fetch the latest published amounts. The app clears the displayed iCloud list on backgrounding or an account change.
4. To update a fixed copy, the cardholder reviews the new preview, checks iCloud and chooses **Publish current statement**. After acceptance and when the preview is current, the cardholder may turn on **Publish changes automatically** for this member on this device. This includes future purchases and payments. The app checks for changes while active and again when returning to the foreground. It does not run a background delivery service. After a connection error, refresh and compare before assuming an update arrived.
5. To withdraw access, choose **Stop sharing** under **Your invitations**, confirm, then refresh. A recipient can choose **Leave statement** instead. Turning off updates only freezes the last published copy. Removing or renaming a member pauses automatic publication and keeps the prior invitation visible for revocation. Stop sharing the prior statement before inviting a renamed member. Previously viewed data and saved copies cannot be erased remotely.

## Scope and verification

- Both file and cloud paths encode the same versioned statement. The limit is 750,000 bytes and 10,000 combined purchase and payment rows. The app rejects an invalid or oversized statement as a whole.
- Each member has a random persistent identifier. The app creates a separate custom zone with a single `MemberStatement` record and a [zone-wide private CKShare](https://developer.apple.com/documentation/cloudkit/ckshare). The share has no public access and one read-only participant. No personal budget record belongs in this zone. The owner can delete the entire statement zone. Recipients leave by deleting the share from their shared database, following [Apple’s shared records model](https://developer.apple.com/documentation/cloudkit/shared-records).
- Automatic publication is off initially. Local preferences record the member identifier, invited participant identifier and last approved record version. Updates check that the member name, recipient and server revision still match. Concurrent changes require review. A change of iCloud account or recovery from a previous save disables automatic publication. This feature shares individual statements, and each device keeps its own personal budget.
- `sh app/Tests/run.sh` includes `app/Tests/SharingChecks.swift`. It checks member isolation, exact allocations, receipts, partial payments, credits, approval changes, file round trips and malformed inputs without using iCloud.

### Signed-device acceptance check

Use fictional entries and two test Apple Accounts on provisioned builds with the same container and CloudKit environment. Create a personal purchase, two other members and one split purchase. Invite one member. Verify the link opens with the receiving app both quit and running. Confirm the recipient sees only their split. If a third test account is available, verify that it cannot use the private link. Refresh on the recipient’s second device. Test a posted amount, a settlement, a refund, automatic updates and a paused update. Revoke, refresh and verify the statement disappears. Reinvite and test **Leave statement**. Repeat with the Mac and mobile devices exchanging roles. These network and account checks require real provisioning and are separate from the offline suite.
