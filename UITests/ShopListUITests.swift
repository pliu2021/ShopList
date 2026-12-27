import XCTest

final class ShopListUITests: XCTestCase {
  override func setUpWithError() throws { continueAfterFailure = false }

  @MainActor func testOfflinePreviewCancelSaveAndRelaunch() throws {
    let app = XCUIApplication()
    let testID = UUID().uuidString
    app.launchEnvironment["SHOPLIST_UI_TEST_ID"] = testID
    app.launchArguments += ["-provider", "apple", "-classify", "NO", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    app.launch()
    XCTAssertTrue(app.buttons["home.keyboard"].waitForExistence(timeout: 20))

    func record(_ name: String) {
      let attachment = XCTAttachment(screenshot: app.screenshot())
      attachment.name = name
      attachment.lifetime = .keepAlways
      add(attachment)
    }

    func showPreview() {
      app.buttons["home.keyboard"].tap()
      let field = app.textViews["entry.input"].firstMatch
      XCTAssertTrue(field.waitForExistence(timeout: 10))
      XCTAssertTrue(app.buttons["entry.submit"].waitForExistence(timeout: 5))
      XCTAssertTrue(app.buttons["entry.cancel"].exists)
      XCTAssertFalse(app.buttons["entry.stop"].exists)
      XCTAssertFalse(app.buttons["entry.offline"].exists)
      field.tap()
      field.typeText("2 L Milk")
      let submit = app.buttons["entry.submit"]
      XCTAssertTrue(submit.isEnabled)
      // Measure against the available area above the actual software keyboard,
      // not the full display (the material's 75% height excludes the keyboard).
      let keyboard = app.keyboards.firstMatch
      if keyboard.exists {
        let usableHeight = keyboard.frame.minY - app.frame.minY
        XCTAssertGreaterThan(field.frame.minY, app.frame.minY + usableHeight * 0.52)
        XCTAssertLessThan(field.frame.minY, submit.frame.minY)
      }
      record("Keyboard overlay · text in opaque material")
      submit.tap()
      XCTAssertTrue(app.buttons["entry.previewSave"].waitForExistence(timeout: 10))
      record("Edit preview")
    }

    showPreview()
    app.buttons["entry.cancel"].tap()
    XCTAssertTrue(app.buttons["home.keyboard"].waitForExistence(timeout: 10))
    XCTAssertFalse(app.buttons["home.item.Milk"].exists)

    showPreview()
    app.buttons["entry.previewSave"].tap()
    XCTAssertTrue(app.buttons["home.item.Milk"].waitForExistence(timeout: 10))
    record("Flat shopping list")

    app.terminate()
    app.launch()
    XCTAssertTrue(app.buttons["home.item.Milk"].waitForExistence(timeout: 15))
    app.terminate()
  }

  @MainActor func testVoiceStopsDirectlyIntoReviewWithSyntheticTranscript() throws {
    let app = XCUIApplication()
    app.launchEnvironment["SHOPLIST_UI_TEST_ID"] = UUID().uuidString
    app.launchEnvironment["SHOPLIST_UI_TEST_VOICE_TRANSCRIPT"] = "2 L Milk"
    app.launchArguments += ["-provider", "apple", "-classify", "NO", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    app.launch()
    XCTAssertTrue(app.buttons["home.voice"].waitForExistence(timeout: 20))
    app.buttons["home.voice"].tap()
    let stop = app.buttons["entry.stop"]
    XCTAssertTrue(stop.waitForExistence(timeout: 10))
    let transcript = app.descendants(matching: .any)["entry.transcript"].firstMatch
    XCTAssertTrue(transcript.waitForExistence(timeout: 5))
    XCTAssertTrue(transcript.label.contains("2 L Milk"))
    XCTAssertGreaterThan(transcript.frame.minY, app.frame.minY + app.frame.height * 0.55)
    XCTAssertLessThan(transcript.frame.minY, stop.frame.minY)
    XCTAssertFalse(app.keyboards.firstMatch.exists)
    let voiceAttachment = XCTAttachment(screenshot: app.screenshot())
    voiceAttachment.name = "Voice overlay · text in opaque material"
    voiceAttachment.lifetime = .keepAlways
    add(voiceAttachment)
    XCTAssertTrue(app.buttons["entry.cancel"].exists)
    XCTAssertFalse(app.buttons["entry.submit"].exists)
    XCTAssertFalse(app.textViews["entry.input"].exists)
    XCTAssertFalse(app.buttons["entry.offline"].exists)
    XCTAssertTrue(stop.isEnabled)
    stop.tap()
    XCTAssertTrue(app.buttons["entry.previewSave"].waitForExistence(timeout: 10))
    XCTAssertFalse(app.buttons["entry.submit"].exists)
    app.buttons["entry.previewSave"].tap()
    let item = app.buttons["home.item.Milk"]
    XCTAssertTrue(item.waitForExistence(timeout: 10))
    XCTAssertTrue(item.label.contains("Milk"))
    XCTAssertTrue(item.label.contains("2"))
    XCTAssertTrue(item.label.contains("L"))
    let attachment = XCTAttachment(screenshot: app.screenshot())
    attachment.name = "Separated item name and quantity"
    attachment.lifetime = .keepAlways
    add(attachment)
    app.terminate()
  }

  @MainActor func testLeadingMenuGestureAndAccessibleButton() {
    let app = XCUIApplication()
    app.launchEnvironment["SHOPLIST_UI_TEST_ID"] = UUID().uuidString
    app.launchArguments += ["-provider", "apple", "-classify", "NO", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    app.launch()
    let menu = app.buttons["home.menu"]
    XCTAssertTrue(menu.waitForExistence(timeout: 20))
    XCTAssertFalse(app.buttons["home.store"].exists)
    XCTAssertFalse(app.navigationBars.staticTexts["Shopping list"].exists)
    menu.tap()
    let title = app.staticTexts["menu.title"]
    XCTAssertTrue(title.waitForExistence(timeout: 10))
    XCTAssertEqual(title.label, "Shopping list")
    XCTAssertFalse(app.buttons["menu.close"].exists)
    XCTAssertTrue(app.buttons["menu.store"].exists)
    XCTAssertTrue(app.buttons["menu.receipts"].exists)
    XCTAssertTrue(app.buttons["menu.orders"].exists)
    XCTAssertTrue(app.buttons["menu.history"].exists)
    // Store filtering is still directly accessible inside the drawer.
    app.buttons["menu.store"].tap()
    let allStores = app.buttons["All stores"].firstMatch
    XCTAssertTrue(allStores.waitForExistence(timeout: 5))
    allStores.tap()
    XCTAssertTrue(menu.waitForExistence(timeout: 10))
    // Tap the scrim outside the drawer to dismiss, instead of an x button.
    menu.tap()
    XCTAssertTrue(title.waitForExistence(timeout: 10))
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.96, dy: 0.55)).tap()
    XCTAssertTrue(menu.waitForExistence(timeout: 10))
    // The drawer can also be opened with a deliberate leading horizontal drag.
    let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.09, dy: 0.46))
    let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.76, dy: 0.46))
    start.press(forDuration: 0.1, thenDragTo: end)
    XCTAssertTrue(title.waitForExistence(timeout: 10))
    let attachment = XCTAttachment(screenshot: app.screenshot())
    attachment.name = "Localized drawer title and store filter without close button"
    attachment.lifetime = .keepAlways
    add(attachment)
    // Close with an opposite swipe, not a close button.
    let closeStart = app.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.46))
    let closeEnd = app.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.46))
    closeStart.press(forDuration: 0.1, thenDragTo: closeEnd)
    XCTAssertTrue(menu.waitForExistence(timeout: 10))
    XCTAssertFalse(title.exists)
    app.terminate()
  }

  @MainActor func testInventoryPeerSectionCountDeductAndRelaunch() throws {
    let app = XCUIApplication()
    app.launchEnvironment["SHOPLIST_UI_TEST_ID"] = UUID().uuidString
    app.launchArguments += ["-provider", "apple", "-classify", "NO", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    app.launch()
    let menu = app.buttons["home.menu"]
    XCTAssertTrue(menu.waitForExistence(timeout: 20))
    menu.tap()
    let inventory = app.buttons["menu.inventory"]
    XCTAssertTrue(inventory.waitForExistence(timeout: 10))
    inventory.tap()
    let addStock = app.buttons["stock.add"]
    XCTAssertTrue(addStock.waitForExistence(timeout: 10))
    XCTAssertFalse(app.buttons["home.keyboard"].exists)
    addStock.tap()
    let name = app.textFields["stock.name"]
    XCTAssertTrue(name.waitForExistence(timeout: 10))
    name.tap(); name.typeText("Milk")
    let quantity = app.textFields["stock.quantity"]
    quantity.tap(); quantity.typeText("2")
    let unit = app.textFields["stock.unit"]
    unit.tap(); unit.typeText("L")
    app.buttons["stock.save"].tap()
    let row = app.descendants(matching: .any)["stock.row.Milk"].firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 10))
    XCTAssertTrue(row.label.contains("2"))
    row.tap()
    let deduct = app.buttons["Deduct stock"]
    XCTAssertTrue(deduct.waitForExistence(timeout: 10))
    deduct.tap()
    quantity.tap(); quantity.typeText("2")
    app.buttons["stock.save"].tap()
    XCTAssertTrue(row.waitForExistence(timeout: 10))
    XCTAssertTrue(row.label.contains("Out of stock"))
    let attachment = XCTAttachment(screenshot: app.screenshot())
    attachment.name = "Inventory after explicit deduction to zero"
    attachment.lifetime = .keepAlways
    add(attachment)
    app.terminate()
    app.launch()
    XCTAssertTrue(menu.waitForExistence(timeout: 15))
    menu.tap(); inventory.tap()
    XCTAssertTrue(row.waitForExistence(timeout: 10))
    XCTAssertTrue(row.label.contains("Out of stock"))
    menu.tap(); app.buttons["menu.shoppingList"].tap()
    XCTAssertTrue(app.buttons["home.keyboard"].waitForExistence(timeout: 10))
    XCTAssertFalse(app.buttons["home.item.Milk"].exists)
    app.terminate()
  }

  @MainActor func testReceiptCaptureFallbackOnSimulator() {
    let app = XCUIApplication()
    app.launchEnvironment["SHOPLIST_UI_TEST_ID"] = UUID().uuidString
    app.launchArguments += ["-provider", "apple", "-classify", "NO", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    app.launch()
    let capture = app.buttons["home.receiptCapture"]
    XCTAssertTrue(capture.waitForExistence(timeout: 20))
    capture.tap()
    // The simulator has no direct rear camera; its initial camera surface must
    // expose photo and PDF alternatives without an intermediate import screen.
    XCTAssertTrue(app.buttons["receipt.cameraCancel"].waitForExistence(timeout: 15))
    XCTAssertTrue(app.buttons["receipt.cameraCapture"].exists)
    XCTAssertFalse(app.buttons["receipt.cameraCapture"].isEnabled)
    XCTAssertTrue(app.descendants(matching: .any)["receipt.photos"].firstMatch.exists)
    XCTAssertTrue(app.buttons["receipt.files"].exists)
    let attachment = XCTAttachment(screenshot: app.screenshot())
    attachment.name = "Camera-unavailable import alternatives"
    attachment.lifetime = .keepAlways
    add(attachment)
    app.terminate()
  }
}
