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

    func showPreview() {
      app.buttons["home.keyboard"].tap()
      let field = app.descendants(matching: .any)["entry.input"].firstMatch
      XCTAssertTrue(field.waitForExistence(timeout: 10))
      let offline = app.buttons["entry.offline"]
      if offline.exists { offline.tap() }
      field.tap()
      field.typeText("2 L Milk")
      let submit = app.buttons["entry.submit"]
      XCTAssertTrue(submit.waitForExistence(timeout: 5))
      submit.tap()
      XCTAssertTrue(app.buttons["entry.previewSave"].waitForExistence(timeout: 10))
    }

    showPreview()
    app.buttons["entry.cancel"].tap()
    XCTAssertTrue(app.buttons["home.keyboard"].waitForExistence(timeout: 10))
    XCTAssertFalse(app.buttons["home.item.Milk"].exists)

    showPreview()
    app.buttons["entry.previewSave"].tap()
    XCTAssertTrue(app.buttons["home.item.Milk"].waitForExistence(timeout: 10))

    app.terminate()
    app.launch()
    XCTAssertTrue(app.buttons["home.item.Milk"].waitForExistence(timeout: 15))
    app.terminate()
  }
}
