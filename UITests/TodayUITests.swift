import XCTest

/// Today spacing and the Logged meals list (PET-113): 0, 2 and 9 meals in every appearance.
@MainActor
final class TodayUITests: HarnessTestCase {
  private let variants = ["light", "dark", "large-text"]

  func testBalanceAndNutritionDisclosure() {
    launch("today")
    let button = app.buttons["todayNutrition"]
    XCTAssertTrue(button.waitForExistence(timeout: 10))
    let calories = app.descendants(matching: .any)["calorieBalance"]
    XCTAssertTrue(calories.label.contains("kcal left"))
    for (name, eaten, left) in [("Protein", 40, 100), ("Carbs", 70, 150), ("Fat", 20, 50)] {
      let macro = app.staticTexts.matching(identifier: name).element
      XCTAssertTrue(macro.exists, "Missing nutrition summary for \(name)")
      XCTAssertEqual(macro.label, "\(name), \(eaten) grams eaten, \(left) grams left")
      XCTAssertGreaterThan(macro.frame.minY, calories.frame.maxY)
    }
    let fiber = app.descendants(matching: .any)["fiberLine"]
    XCTAssertFalse(fiber.exists)
    button.tap()
    XCTAssertTrue(fiber.waitForExistence(timeout: 3))
    capture("today-nutrition-expanded")
    button.tap()
    XCTAssertFalse(fiber.exists)
  }

  func testMealsAppearances() {
    for variant in variants {
      launch("today", dark: variant == "dark", large: variant == "large-text")
      XCTAssertTrue(app.staticTexts["Protein"].waitForExistence(timeout: 10))
      capture("today-meals-\(variant)")
      XCTAssertTrue(scroll(to: row("Greek yogurt, granola")))
      XCTAssertTrue(app.staticTexts.matching(label("Logged meals")).firstMatch.exists)
      capture("today-meals-end-\(variant)")
    }
  }

  func testEmptyAppearances() {
    for variant in variants {
      launch("todayEmpty", dark: variant == "dark", large: variant == "large-text")
      XCTAssertTrue(app.staticTexts["Protein"].waitForExistence(timeout: 10))
      XCTAssertTrue(scroll(to: app.buttons["Log meal"]))
      XCTAssertTrue(app.staticTexts["Nothing logged yet"].exists)
      capture("today-empty-\(variant)")
    }
  }

  func testManyMealsWithPendingAppearances() {
    for variant in variants {
      launch("todayMany", dark: variant == "dark", large: variant == "large-text")
      XCTAssertTrue(app.staticTexts["Protein"].waitForExistence(timeout: 10))
      capture("today-many-\(variant)")
      XCTAssertTrue(scroll(to: app.staticTexts["Includes 1 meal waiting to sync"]))
      capture("today-many-end-\(variant)")
    }
  }

  func testRowActionsStillWork() {
    launch("today")
    let meal = row("Chicken rice bowl")
    XCTAssertTrue(meal.waitForExistence(timeout: 10))
    // The water card (PET-116) puts the row near the bottom edge, where a swipe can miss.
    let window = app.windows.firstMatch.frame
    if meal.frame.maxY > window.height * 0.75 {
      app.collectionViews.firstMatch.swipeUp(velocity: .slow)
    }
    meal.swipeLeft()
    XCTAssertTrue(app.buttons["Delete"].waitForExistence(timeout: 5))
    capture("today-swipe")
    meal.swipeRight()  // Closes the swipe actions.
    XCTAssertFalse(app.buttons["Log again"].exists)
    meal.press(forDuration: 1.2)
    XCTAssertTrue(app.buttons["Log again"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["Save as meal"].exists)
    // PET-107: Log again opens a sheet. Nothing is saved yet.
    app.buttons["Log again"].tap()
    XCTAssertTrue(app.buttons["logAgainButton"].waitForExistence(timeout: 5))
    capture("today-log-again")
  }

  /// Swipes up until the element is on screen. Rows below the fold are not loaded yet.
  private func scroll(to element: XCUIElement) -> Bool {
    for _ in 0..<20 {
      if element.exists, element.isHittable { return true }
      app.collectionViews.firstMatch.swipeUp(velocity: .slow)
    }
    return element.exists && element.isHittable
  }

  private func label(_ text: String) -> NSPredicate {
    NSPredicate(format: "label ==[c] %@", text)
  }

  private func row(_ title: String) -> XCUIElement {
    app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
  }
}
