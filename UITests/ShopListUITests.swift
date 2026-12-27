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
      field.tap()
      field.typeText("2 L Milk")
      let submit = app.buttons["entry.submit"]
      XCTAssertTrue(submit.isEnabled)
      record("Keyboard overlay")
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

  @MainActor func testReceiptCaptureFallbackOnSimulator() {
    let app = XCUIApplication()
    app.launchEnvironment["SHOPLIST_UI_TEST_ID"] = UUID().uuidString
    app.launchArguments += ["-provider", "apple", "-classify", "NO", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    app.launch()
    let capture = app.buttons["home.receiptCapture"]
    XCTAssertTrue(capture.waitForExistence(timeout: 20))
    capture.tap()
    // VisionKit document scanning is not available on the simulator; users
    // must still have immediate access to the other two sources.
    XCTAssertTrue(app.descendants(matching: .any)["receipt.photos"].firstMatch.waitForExistence(timeout: 15))
    XCTAssertTrue(app.buttons["receipt.files"].exists)
    let attachment = XCTAttachment(screenshot: app.screenshot())
    attachment.name = "Camera-unavailable import alternatives"
    attachment.lifetime = .keepAlways
    add(attachment)
    app.terminate()
  }
}
