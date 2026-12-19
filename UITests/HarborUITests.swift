import XCTest

// Key flows, driven through the real interface on the iPhone and iPad
// simulators. Every test starts from the sample household on Dec 18, 2026.
// Nothing here touches a network, an account or real money.
final class HarborUITests: XCTestCase {
  private var app: XCUIApplication!

  override func setUp() {
    continueAfterFailure = false
    app = XCUIApplication()
  }

  // MARK: Helpers

  private func launch(_ arguments: String...) {
    app.launchArguments = ["-harborWelcomed", "1"] + arguments
    app.launch()
    XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30))
  }
  private func element(_ id: String) -> XCUIElement {
    app.descendants(matching: .any).matching(identifier: id).firstMatch
  }
  private func text(_ fragment: String) -> XCUIElement {
    app.descendants(matching: .any).matching(
      NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", fragment, fragment)
    ).firstMatch
  }
  private func see(_ fragment: String, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertTrue(
      text(fragment).waitForExistence(timeout: 10), "Expected to see “\(fragment)”", file: file,
      line: line)
  }
  private func absent(_ fragment: String, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertFalse(text(fragment).exists, "Did not expect “\(fragment)”", file: file, line: line)
  }
  private func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
    let target = element(id)
    XCTAssertTrue(target.waitForExistence(timeout: 10), "Missing \(id)", file: file, line: line)
    target.tap()
  }
  // Puts the cursor at the end of a right-aligned amount, clears it and types.
  private func type(
    _ value: String, into id: String, file: StaticString = #filePath, line: UInt = #line
  ) {
    let field = app.textFields.matching(identifier: id).firstMatch
    XCTAssertTrue(field.waitForExistence(timeout: 10), "Missing field \(id)", file: file, line: line)
    field.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
    field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 14) + value)
  }
  private func keep(_ name: String) {
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = name
    shot.lifetime = .keepAlways
    add(shot)
  }
  private func tickets(_ fragment: String) -> Int {
    app.descendants(matching: .any).matching(
      NSPredicate(format: "identifier BEGINSWITH 'ticket.' AND label CONTAINS %@", fragment)
    ).count
  }

  // MARK: The three demonstrations

  // A shared $80 dinner hold posts at $96 with the tip. One charge, split
  // 50/50 by the card rule, never counted twice.
  func testDinnerHoldPostsWithTip() {
    launch("-harborSection", "activity")
    see("$3,600.00")
    tap("activity.sync")
    see("Dinner · Market Street Cafe, $80.00, Marriott AMEX Business, pending hold")
    see("your share $40.00, others $40.00")
    keep("dinner-hold")

    tap("activity.sync")
    see("Dinner · Market Street Cafe, $96.00, Marriott AMEX Business, posted")
    see("your share $48.00, others $48.00")
    absent("pending hold, your share $40.00")
    XCTAssertEqual(tickets("Dinner · Market Street Cafe"), tickets("$96.00, Marriott"))
    keep("dinner-posted")
  }

  // The posted dinner raises what the other member owes by exactly $48.
  func testPostedDinnerJoinsTheSharedTab() {
    launch("-harborState", "posted", "-harborSection", "shared")
    see("$10,248.00")
    see("Dinner · Market Street Cafe, $96.00")
  }

  // A $200 grocery plan meets a $186.50 charge. The plan is used once and
  // the $13.50 left over returns to spending money.
  func testGroceryPlanMatchesTheCharge() {
    launch("-harborState", "posted", "-harborSection", "activity")
    tap("activity.sync")
    see("$186.50")
    see("matched to a planned expense")
    keep("groceries-matched")
  }
  func testMatchedPlanIsCountedOnce() {
    launch("-harborState", "matched", "-harborSection", "plan")
    see("$13.50")
    XCTAssertTrue(element("plan.matched").waitForExistence(timeout: 10))
  }

  // Spending money is positive while checking still runs short. A what-if
  // transfer covers it and can be removed again.
  func testShortfallDespiteSpendingMoney() {
    launch("-harborSection", "today")
    see("Can I keep spending? Yes, $7,392.00")
    see("Will checking cover the bills? Short, $510.00")
    keep("shortfall")

    let model = app.buttons["Model a $510.00 transfer"].firstMatch
    XCTAssertTrue(model.waitForExistence(timeout: 10))
    model.tap()
    see("Will checking cover the bills? Yes")
    keep("shortfall-covered")

    tap("answer.removeBuffer")
    see("Will checking cover the bills? Short, $510.00")
  }

  // MARK: The scenario buttons on Today and in the Field guide

  func testDinnerScenarioButtons() {
    launch("-harborSection", "today")
    tap("scenario.0.start")
    tap("scenario.0.step")
    see("Dinner · Market Street Cafe, $80.00, Marriott AMEX Business, pending hold")
    tap("scenario.0.step")
    see("Dinner · Market Street Cafe, $96.00, Marriott AMEX Business, posted")
    see("your share $48.00, others $48.00")
    XCTAssertEqual(tickets("Dinner · Market Street Cafe"), tickets("$96.00, Marriott"))
  }

  func testGroceryScenarioButtons() {
    launch("-harborSection", "today")
    tap("scenario.1.start")
    tap("scenario.1.step")
    see("$186.50")
    see("Can I keep spending? Yes, $7,405.50")
    let once = tickets("$186.50")
    // The bank sends the same groceries again. Nothing changes.
    tap("scenario.1.step")
    see("Can I keep spending? Yes, $7,405.50")
    XCTAssertEqual(tickets("$186.50"), once)
  }

  func testShortfallScenarioButtons() {
    launch("-harborSection", "today")
    tap("scenario.2.start")
    tap("scenario.2.step")
    see("Will checking cover the bills? Short")
    see("Can I keep spending? Yes, $7,392.00")
    tap("scenario.2.step")
    see("Will checking cover the bills? Yes")
    see("Can I keep spending? Yes, $7,392.00")
  }

  func testGuideStartsADemonstration() {
    launch("-harborSection", "guide")
    tap("guide.demo.0")
    XCTAssertTrue(element("scenario.0.step").waitForExistence(timeout: 10))
  }

  // MARK: First run

  // The one-minute setup: household, privacy, accounts, budget.
  func testWelcomeFlowFinishes() {
    app.launchArguments = ["-harborSheet", "welcome"]
    app.launch()
    XCTAssertTrue(element("welcome.progress").waitForExistence(timeout: 15))
    for _ in 0..<4 { tap("sheet.primary") }
    see("Can I keep spending? Yes, $7,392.00")
    XCTAssertFalse(element("welcome.progress").exists)
  }

  // Where a camera exists, opening it must not end the app.
  func testCameraButtonIsSafe() {
    launch("-harborSection", "activity", "-harborSheet", "receipt")
    XCTAssertTrue(element("receipt.sample").waitForExistence(timeout: 10))
    let camera = element("receipt.camera")
    guard camera.exists else { return }
    camera.tap()
    let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    for label in ["Don’t Allow", "Don't Allow"] where board.buttons[label].waitForExistence(timeout: 3) {
      board.buttons[label].tap()
    }
    sleep(2)
    XCTAssertEqual(app.state, .runningForeground)
  }

  // MARK: Reset

  func testResetReturnsToTheSample() {
    launch("-harborState", "busy", "-harborSection", "today")
    absent("Can I keep spending? Yes, $7,392.00")
    tap("today.reset")
    tap("sheet.primary")
    see("Can I keep spending? Yes, $7,392.00")
  }

  // MARK: Editing

  func testBudgetChangeMovesTheDailyNumber() {
    launch("-harborSection", "today", "-harborSheet", "budget")
    type("22000", into: "budget.cap")
    tap("sheet.primary")
    see("Can I keep spending? Yes, $8,392.00")
  }

  func testPartialSettlementLowersTheTab() {
    launch("-harborSection", "shared", "-harborSheet", "settle")
    type("500", into: "settle.amount")
    tap("sheet.primary")
    see("$9,700.00")
    keep("partial-settlement")
  }

  func testFamilyHousehold() {
    launch("-harborSection", "shared", "-harborSheet", "household")
    tap("household.kind.4")
    tap("sheet.primary")
    see("Member 3")
    see("Member 4")
  }

  // The sample receipt is read on the device, totals $96.00 and offers to
  // itemize the dinner that already posted instead of adding a second charge.
  func testSampleReceiptMatchesThePostedDinner() {
    launch("-harborState", "posted", "-harborSection", "activity", "-harborSheet", "receipt")
    tap("receipt.sample")
    XCTAssertTrue(element("receipt.match").waitForExistence(timeout: 30))
    see("96.00")
    // Says which path read the receipt: Apple Vision, or the labeled sample lines.
    print("RECEIPT_READ_BY=\(element("receipt.simulated").exists ? "sample-fallback" : "vision")")
    keep("receipt-sample")
    tap("receipt.match")
    XCTAssertTrue(element("receipt.stamp").waitForExistence(timeout: 10))
    keep("receipt-balanced")
  }

  // The sample Apple Card file adds its purchases as posted charges.
  func testAppleCardImportAddsCharges() {
    launch("-harborSection", "activity", "-harborSheet", "apple")
    tap("sheet.primary")
    XCTAssertTrue(element("toast").waitForExistence(timeout: 10))
    see("Apple Card, posted")
  }

  // MARK: Every page opens

  func testEveryPageOpens() {
    for place in [
      "today", "activity", "plan", "shared", "cash", "worth", "goals", "debt", "safety", "home",
      "retire", "events", "guide",
    ] {
      launch("-harborSection", place)
      XCTAssertTrue(
        element("screen.\(place)").waitForExistence(timeout: 15), "\(place) did not open")
      keep("page-\(place)")
      app.terminate()
    }
  }

  func testDarkAppearanceAndGuide() {
    launch("-harborSection", "guide", "-harborAppearance", "dark")
    see("simulated")
    XCTAssertTrue(element("guide.reset").waitForExistence(timeout: 10))
  }
}
