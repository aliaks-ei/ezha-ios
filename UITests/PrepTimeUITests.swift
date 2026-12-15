import XCTest

@MainActor
final class PrepTimeUITests: HarnessTestCase {
  func testPrepTimeControls() {
    for variant in ["light", "dark", "large-text"] {
      launch("suggestions", dark: variant == "dark", large: variant == "large-text")
      let minutes = app.textFields["prepMinutes"]
      XCTAssertTrue(minutes.waitForExistence(timeout: 10))
      capture("prep-\(variant)")
      app.buttons["Increase Max prep"].tap()
      XCTAssertEqual(minutes.value as? String, "25")
      app.buttons["Decrease Max prep"].tap()
      XCTAssertEqual(minutes.value as? String, "20")
    }
  }
}
