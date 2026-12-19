# Move a personal budget

1. In the original build, open the profile menu or **More** and choose **Export encrypted backup**. Save the recovery code somewhere private and separate from the file, such as a password manager. Copying the code puts it on the clipboard.
2. Confirm you saved the code and select **Save encrypted file**. Transfer the file to the new device or build using a location you control. Keep the original until you have checked the imported budget.
3. On the destination welcome screen choose **Import encrypted backup**, select the file and enter its code. Check the preview, then select **Import this budget**. The option is available only when no personal budget or previous save exists. Existing budgets cannot be merged or overwritten.
4. Check the balances. Reconnect SimpleFIN under **Activity** if desired. Review sharing separately on both devices. Existing shares and automatic updates from the original installation remain in place unless you stop them there.

The two budgets are independent. The copy includes financial plans, balances, household and ledger names, receipt items, transaction history and bank identifiers used to recognize previously imported rows. It omits bank access credentials, automatic publishing permissions and the temporary savings transfer. Monthly plans advance to the current month when imported.

Each export uses a fresh random 256-bit key and CryptoKit AES-GCM. The code is that file’s key. Anyone with the file and code can read the entire budget. BudgetPuffin does not retain a copy of the code. If you lose it, export again from a device that still has the budget. Only import files you created and trust. The transfer limit is 32 MiB.
