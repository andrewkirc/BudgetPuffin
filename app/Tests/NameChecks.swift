// SPDX-License-Identifier: MPL-2.0
import Foundation

// Every name here is made up. The shapes are what real banks send.
@main struct NameChecks {
  static func title(_ raw: String, _ payee: String? = nil, memo: String? = nil) -> String {
    BankName.title(raw, payee: payee, memo: memo)
  }

  static func main() {
    func expect(_ got: String, _ want: String, line: Int = #line) {
      precondition(got == want, "line \(line): got “\(got)”, wanted “\(want)”")
    }
    // A clear payee is what people read.
    expect(title("Corner Mark* 7q1zz0aa1 Corner.example", "Corner"), "Corner")
    expect(title("PAYROLL CO DIR DEP PPD ID: 9000000001", "Payroll Co"), "Payroll Co")
    expect(title("ACME DEV WEB PYMT", "ACME DEVELOPMENT"), "Acme Development")
    expect(title("CVS", "CVS"), "CVS")
    // Two loans at one bank share a payee, so the account number stays.
    expect(
      title("CITY BANK WEB PYMT ***********1111 WEB ID: 5000000000", "City Bank Payment"),
      "City Bank Payment ·1111")
    expect(
      title("Payment to City card ending in 4444 01/02", "City Credit Card"),
      "City Credit Card ·4444")
    expect(title("Transfer to SAV ...3333 transaction#: XXXXXXX0001", "Transfer to Savings 3333"),
      "Transfer to Savings 3333")
    // A reference that changes every time isn't an account number.
    expect(title("BROKER Funds XXXXX0002 WEB ID: XXXXXX0003", "Broker"), "Broker")
    // Payees that say nothing.
    expect(title("AplPay TST* NOODLE BAR", "Aplpay"), "Noodle Bar")
    expect(title("AplPay NOODLE BAR", "Aplpay Noodle Bar"), "Noodle Bar")
    expect(title("AUTOPAY PAYMENT - THANK YOU", "Payment"), "Card payment")
    expect(title("ACH Cash Inflow", "Cash Inflow", memo: "Yearly contribution"), "Yearly contribution")
    expect(title("ACH Cash Inflow", "Cash Inflow"), "ACH Cash Inflow")
    // This was a payment. Calling it a transfer would hide a real bill.
    expect(
      title("CITY BANK ONLINE PMT ABC100000001POS WEB ID: 9000000000", "City Bank Transfer"),
      "City Bank Online PMT")
    expect(title("City Bank transfer 1111", "City Bank Transfer"), "City Bank Transfer")
    // Paying a person says who and how.
    expect(title("PAYPAL *DOE JANE 01/02", "Doe Jane"), "PayPal · Doe Jane")
    expect(
      title("Zelle payment to JANE Q DOE 10000000001", "Zelle Transfer To Jane Q Doe"),
      "Zelle to Jane Q Doe")
    // No payee: older entries and statement files.
    expect(title("SQ *BLUE HERON COFFEE 0417 OAKRIDGE CA"), "Blue Heron Coffee 0417 Oakridge CA")
    expect(title("DELI 90210"), "Deli")
    expect(title("A 12345"), "A 12345")
    expect(title("Groceries"), "Groceries")
    expect(title(""), "")

    // Changing codes belong together, and different accounts don't.
    func key(_ raw: String, _ payee: String?) -> String { BankName.key(raw, payee: payee) }
    precondition(
      key("ACME SEC TRANSFER B100000001 WEB ID: 2000000001", "Acme")
        == key("ACME SEC TRANSFER B200000002 WEB ID: 1000000001", "Acme"))
    precondition(
      key("CITY BANK WEB PYMT ****1111", "City Bank Payment")
        != key("CITY BANK WEB PYMT ****2222", "City Bank Payment"))
    precondition(key("AplPay TST* NOODLE BAR", "Aplpay") != key("AplPay TST* SOUP BAR", "Aplpay"))

    // A renamed or older bill still matches.
    let row = BankTransaction(
      id: "1", account: "a", date: snapshot, name: "Online Payment XXXXXXX0004 To LND 0000 01/02",
      amount: -123_400, pending: false, payee: "Mortgage Payment to LND")
    precondition(row.isFrom("Online Payment XXXXXXX0004 To LND 0000"))
    precondition(row.isFrom("Mortgage Payment to LND") && !row.isFrom("Corner"))

    // Saved entries from before this version still open.
    let old = #"{"id":"1","account":"a","date":0,"name":"DELI","amount":-100,"pending":false,"payment":false}"#
    let saved = try! JSONDecoder().decode(BankTransaction.self, from: Data(old.utf8))
    precondition(saved.payee == nil && saved.title == "Deli")
    print("Bank names passed.")
  }
}
