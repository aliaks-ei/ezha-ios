import XCTest

/// Logger and Today flows. Launch scenarios are in `LoggerFixtures.state`.
@MainActor
final class LoggerUITests: HarnessTestCase {
  override func launch(_ scenario: String = "review", dark: Bool = false, large: Bool = false) {
    super.launch(scenario, dark: dark, large: large)
    if scenario == "today" || scenario == "libraryTab" { return }
    XCTAssertTrue(app.buttons["loggerPrimary"].waitForExistence(timeout: 10))
  }

  func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
  func per100g(_ macro: String, _ index: Int = 0) -> XCUIElement {
    app.textFields["per100g-\(macro)\(index)"]
  }
  func hideKeyboard() { app.buttons["Hide keyboard"].tap() }
  func replace(_ field: XCUIElement, with text: String) {
    field.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
    let old = field.value as? String ?? ""
    field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count + 2) + text)
  }

  func testSingleFoodShowsNutritionAndDayBalance() {
    launch()
    XCTAssertEqual(app.buttons["loggerPrimary"].label, "Log meal")
    XCTAssertFalse(per100g("calories").exists)
    app.buttons["foodRow0"].tap()
    XCTAssertTrue(per100g("calories").waitForExistence(timeout: 5))
    XCTAssertEqual(per100g("calories").value as? String, "165")
    XCTAssertEqual(per100g("protein").value as? String, "31")
    XCTAssertTrue(element("reviewTotal").label.contains("165 kcal"))
    XCTAssertEqual(element("dayRemaining").label, "Calories after this meal")
    let calories = element("dayRemaining").value as? String ?? ""
    XCTAssertTrue(calories.hasPrefix("805 of ") && calories.hasSuffix(" left"), calories)
    XCTAssertTrue(app.buttons["loggerPrimary"].isHittable)
    XCTAssertFalse(app.textFields["mealText"].exists)
    capture("review-light")
    launch(dark: true)
    capture("review-dark")
    launch(large: true)
    capture("review-large-text")
  }

  /// Overages remain visible when the daily breakdown is collapsed.
  func testDayImpactOverTarget() {
    launch("reviewOver")
    let calories = element("dayRemaining")
    XCTAssertTrue(calories.waitForExistence(timeout: 5))
    XCTAssertEqual(calories.value as? String, "805 of 700 kilocalories, 105 over")
    XCTAssertEqual(element("dayMacros").value as? String, "Protein 11 grams over.")
    capture("review-over-light")
    app.buttons["toggleDayDetails"].tap()
    let macros = element("dayMacros").value as? String ?? ""
    XCTAssertTrue(macros.hasPrefix("Protein 11 grams over."), macros)
    XCTAssertTrue(macros.contains("Carbs 70 of 120 grams."), macros)
    capture("review-over-expanded")
    let grams = app.textFields.matching(NSPredicate(format: "label BEGINSWITH 'Portion of'"))
      .firstMatch
    XCTAssertTrue(grams.waitForExistence(timeout: 5))
    grams.tap()
    XCTAssertTrue(app.buttons["Hide keyboard"].waitForExistence(timeout: 5))
    let compact = expectation(
      for: NSPredicate(format: "value == %@", "Protein 11 grams over."),
      evaluatedWith: element("dayMacros"))
    wait(for: [compact], timeout: 5)
    XCTAssertTrue(app.buttons["loggerPrimary"].isHittable)
    capture("review-over-keyboard")
    launch("reviewOver", dark: true)
    capture("review-over-dark")
    launch("reviewOver", large: true)
    XCTAssertTrue(app.buttons["loggerPrimary"].isHittable)
    capture("review-over-large-text")
  }

  /// PET-111: with no target, the day's totals show without a bar or "left".
  func testDayImpactNoTarget() {
    launch("reviewNoTarget")
    let calories = element("dayRemaining")
    XCTAssertTrue(calories.waitForExistence(timeout: 5))
    XCTAssertEqual(
      calories.value as? String, "805 kilocalories today, 640 before this meal")
    XCTAssertFalse(element("dayMacros").exists)
    capture("review-no-target-light")
    app.buttons["toggleDayDetails"].tap()
    XCTAssertEqual(
      element("dayMacros").value as? String, "Protein 71 grams. Carbs 70 grams. Fat 24 grams.")
    capture("review-no-target-expanded")
    launch("reviewNoTarget", dark: true)
    capture("review-no-target-dark")
    launch("reviewNoTarget", large: true)
    capture("review-no-target-large-text")
    launch("multiple")
    capture("review-multiple-light")
    launch("multiple", dark: true)
    capture("review-multiple-dark")
    launch("multiple", large: true)
    capture("review-multiple-large-text")
  }

  /// PET-110: the queued entry is already in the day while the sheet saves; count it once.
  func testDayPreviewDoesNotChangeWhileLogging() {
    launch("slowLog")
    let remaining = element("dayRemaining")
    XCTAssertTrue(remaining.waitForExistence(timeout: 5))
    let before = remaining.value as? String
    XCTAssertNotNil(before)
    app.buttons["loggerPrimary"].tap()
    // The slow draft delete keeps the sheet open for about 5 s after the log is queued.
    // Sample across that window: the queued entry appears in the day at an unknown moment.
    for sample in 0..<8 {
      Thread.sleep(forTimeInterval: 0.5)
      guard remaining.exists else { break }
      XCTAssertEqual(remaining.value as? String, before, "sample \(sample)")
      if sample == 3 { capture("review-saving") }
    }
  }

  func testGramsEditUpdatesTotalsInPlace() {
    launch()
    app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Increase Portion'")).firstMatch
      .tap()
    XCTAssertTrue(element("reviewTotal").label.contains("173 kcal"))
    let grams = app.textFields.matching(NSPredicate(format: "label BEGINSWITH 'Portion of'"))
      .firstMatch
    replace(grams, with: "200")
    XCTAssertTrue(element("reviewTotal").label.contains("330 kcal"))
    capture("grams-keyboard")
    hideKeyboard()
    XCTAssertEqual(grams.value as? String, "200")
    XCTAssertTrue(element("reviewTotal").label.contains("330 kcal"))
  }

  func testPer100gEditUpdatesPortion() {
    launch()
    app.buttons["foodRow0"].tap()
    replace(per100g("calories"), with: "200")
    XCTAssertTrue(element("reviewTotal").label.contains("200 kcal"))
    hideKeyboard()
    XCTAssertEqual(per100g("calories").value as? String, "200")
    replace(per100g("protein"), with: "25")
    hideKeyboard()
    XCTAssertEqual(per100g("protein").value as? String, "25")
    XCTAssertTrue(app.staticTexts["25 g"].exists)
  }

  func testMultipleFoodsExpandOneAtATimeAndRemove() {
    launch("multiple")
    XCTAssertTrue(element("reviewTotal").label.contains("459 kcal"))
    XCTAssertFalse(per100g("calories", 0).exists)
    capture("multiple-collapsed")
    app.buttons["foodRow1"].tap()
    XCTAssertTrue(per100g("calories", 1).waitForExistence(timeout: 5))
    XCTAssertEqual(per100g("calories", 1).value as? String, "130")
    capture("multiple-expanded")
    app.buttons["foodRow0"].tap()
    XCTAssertTrue(per100g("calories", 0).waitForExistence(timeout: 5))
    XCTAssertFalse(per100g("calories", 1).exists)
    app.swipeUp()
    app.buttons["foodRow2"].tap()
    app.swipeUp()
    app.buttons["removeFood2"].tap()
    app.buttons["Remove food"].tap()
    XCTAssertFalse(app.buttons["foodRow2"].waitForExistence(timeout: 2))
    XCTAssertTrue(element("reviewTotal").label.contains("399 kcal"))
  }

  /// Nutrition and portion controls share one row unless larger type needs more room.
  func testNutritionAndPortionLayout() {
    let portion = { (index: Int) in
      self.app.textFields.matching(NSPredicate(format: "label BEGINSWITH 'Portion of'"))
        .element(boundBy: index)
    }
    for variant in ["light", "dark", "large-text"] {
      launch("longName", dark: variant == "dark", large: variant == "large-text")
      let row = app.buttons["foodRow1"]
      XCTAssertTrue(row.waitForExistence(timeout: 5))
      XCTAssertTrue(row.label.hasSuffix("Nutrition details"), row.label)
      XCTAssertTrue(row.label.contains("kilocalories"), row.label)
      XCTAssertEqual(row.value as? String, "Collapsed")
      XCTAssertGreaterThanOrEqual(row.frame.height, 44)
      let field = portion(1)
      XCTAssertTrue(field.exists)
      // The name and the portion control never overlap.
      XCTAssertFalse(row.frame.intersects(field.frame), "\(row.frame) \(field.frame)")
      if variant == "large-text" {
        XCTAssertGreaterThanOrEqual(field.frame.minY, row.frame.maxY - 1)
      } else {
        XCTAssertLessThan(field.frame.minY, row.frame.maxY)
        XCTAssertGreaterThan(field.frame.minX, row.frame.maxX - 1)
      }
      capture("compact-row-\(variant)")
    }
    launch("longName")
    app.buttons["foodRow1"].tap()
    XCTAssertTrue(per100g("calories", 1).waitForExistence(timeout: 5))
    XCTAssertEqual(app.buttons["foodRow1"].value as? String, "Expanded")
    capture("compact-row-expanded")
    app.buttons["foodRow1"].tap()
    XCTAssertTrue(per100g("calories", 1).waitForNonExistence(timeout: 3))
    portion(2).coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
    XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
    capture("compact-row-keyboard")
  }

  func testLabelShowsPer100gValues() {
    launch("label")
    app.buttons["foodRow0"].tap()
    XCTAssertTrue(per100g("calories").waitForExistence(timeout: 5))
    XCTAssertEqual(per100g("calories").value as? String, "442")
    XCTAssertTrue(app.staticTexts["From label"].exists)
    XCTAssertTrue(element("reviewTotal").label.contains("221 kcal"))
    capture("label")
  }

  func testEntryShowsThreeSourcesAndEstimates() {
    launch("entry")
    XCTAssertTrue(app.buttons["attachCamera"].exists)
    XCTAssertTrue(app.buttons["attachScan"].exists)
    XCTAssertTrue(app.buttons["attachLibrary"].exists)
    XCTAssertTrue(app.buttons["attachPhotos"].exists)
    XCTAssertFalse(app.buttons["loggerPrimary"].isEnabled)
    capture("entry-light")
    let field =
      app.textFields["mealText"].exists ? app.textFields["mealText"] : app.textViews["mealText"]
    field.tap()
    field.typeText("Chicken breast 100 g")
    XCTAssertTrue(app.buttons["loggerPrimary"].isEnabled)
    capture("entry-keyboard")
    app.buttons["loggerPrimary"].tap()
    XCTAssertTrue(app.buttons["foodRow0"].waitForExistence(timeout: 10))
    XCTAssertEqual(app.buttons["loggerPrimary"].label, "Log meal")
  }

  func testOptionalClarificationFailureAndRecovery() {
    launch("failure")
    XCTAssertTrue(app.buttons["loggerPrimary"].isEnabled)
    app.buttons["adjustFood0"].firstMatch.tap()
    XCTAssertTrue(app.buttons["updateEstimate"].waitForExistence(timeout: 5))
    app.buttons["Cooked"].tap()
    app.buttons["updateEstimate"].tap()
    XCTAssertTrue(app.buttons["restoreEstimate"].waitForExistence(timeout: 10))
    app.buttons["restoreEstimate"].tap()
    XCTAssertTrue(app.buttons["foodRow0"].waitForExistence(timeout: 5))
    XCTAssertEqual(app.buttons["loggerPrimary"].label, "Log meal")
    app.buttons["loggerPrimary"].tap()
    XCTAssertTrue(app.buttons["Save to Library"].waitForExistence(timeout: 5))
  }

  func testAddFoodReturnsToEntryAndBack() {
    launch("multiple")
    // Three foods fill the sheet: "Add food" is below the day preview until the list scrolls.
    app.swipeUp()
    app.buttons["addFood"].tap()
    XCTAssertTrue(app.buttons["attachPhotos"].waitForExistence(timeout: 5))
    XCTAssertEqual(app.buttons["loggerPrimary"].label, "Review meal")
    app.buttons["loggerPrimary"].tap()
    XCTAssertTrue(app.buttons["foodRow0"].waitForExistence(timeout: 5))
    XCTAssertTrue(element("reviewTotal").label.contains("459 kcal"))
  }

  func title(_ date: Date) -> String {
    date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
  }

  func testTodayCalendarChangesDayAndSwipeDoesNot() {
    launch("today")
    let day: TimeInterval = 86_400
    let dayTitle = app.staticTexts["dayTitle"]
    let previous = app.buttons["previousDay"]
    let next = app.buttons["nextDay"]
    XCTAssertTrue(dayTitle.waitForExistence(timeout: 10))
    XCTAssertEqual(dayTitle.label, "Today")
    XCTAssertTrue(app.staticTexts["Protein"].firstMatch.waitForExistence(timeout: 10))
    XCTAssertFalse(next.isEnabled, "no future days")
    XCTAssertEqual(previous.label, "Previous day")
    XCTAssertEqual(next.label, "Next day")
    capture("today")
    app.swipeRight()
    XCTAssertEqual(dayTitle.label, "Today", "swipe keeps today")

    previous.tap()
    XCTAssertTrue(waitForLabel(dayTitle, title(.now - day)), "previous day")
    XCTAssertTrue(next.isEnabled)
    XCTAssertTrue(app.buttons["Today"].exists)
    previous.tap()
    XCTAssertTrue(waitForLabel(dayTitle, title(.now - 2 * day)), "two days back")
    next.tap()
    XCTAssertTrue(waitForLabel(dayTitle, title(.now - day)), "next day")
    next.tap()
    XCTAssertTrue(waitForLabel(dayTitle, "Today"), "next reaches today")
    XCTAssertFalse(next.isEnabled)

    app.buttons["Choose day"].tap()
    XCTAssertTrue(app.datePickers.firstMatch.waitForExistence(timeout: 3))
    capture("today-calendar")
    let yesterday = (Date.now - day).formatted(.dateTime.weekday(.wide).month(.wide).day())
    app.datePickers.firstMatch.buttons[yesterday].tap()
    XCTAssertTrue(waitForLabel(dayTitle, title(.now - day)), "picked day")
    XCTAssertTrue(app.staticTexts["Protein"].firstMatch.waitForExistence(timeout: 10))
    capture("today-yesterday")
    app.swipeLeft()
    XCTAssertEqual(dayTitle.label, title(.now - day), "swipe keeps the picked day")
    app.buttons["Today"].firstMatch.tap()
    XCTAssertTrue(waitForLabel(dayTitle, "Today"), "back to today")
  }

  func testTodayDayTitleAppearances() {
    for (suffix, dark, large) in [("dark", true, false), ("large", false, true)] {
      launch("today", dark: dark, large: large)
      XCTAssertTrue(app.staticTexts["dayTitle"].waitForExistence(timeout: 10))
      XCTAssertTrue(app.staticTexts["Protein"].firstMatch.waitForExistence(timeout: 10))
      capture("today-\(suffix)")
      app.buttons["previousDay"].tap()
      XCTAssertTrue(waitForLabel(app.staticTexts["dayTitle"], title(.now - 86_400)))
      capture("today-yesterday-\(suffix)")
    }
  }

  func waitForLabel(_ element: XCUIElement, _ label: String) -> Bool {
    let predicate = NSPredicate(format: "label == %@", label)
    let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
    return XCTWaiter().wait(for: [expectation], timeout: 3) == .completed
  }

  func testLibraryItemCanBeFavoritedAndEdited() {
    launch("libraryTab")
    let yogurt = app.staticTexts["Greek yogurt"].firstMatch
    XCTAssertTrue(yogurt.waitForExistence(timeout: 10))
    yogurt.tap()
    let favorite = app.buttons["favoriteButton"]
    XCTAssertTrue(favorite.waitForExistence(timeout: 5))
    XCTAssertEqual(favorite.label, "Add to favorites")
    favorite.tap()
    XCTAssertTrue(waitForLabel(favorite, "Remove from favorites"))
    capture("library-quicklog-favorite")
    app.buttons["editButton"].tap()
    XCTAssertTrue(app.navigationBars["Edit food"].waitForExistence(timeout: 5))
    app.buttons["Cancel"].firstMatch.tap()
    XCTAssertTrue(favorite.waitForExistence(timeout: 5))
    app.buttons["Close"].firstMatch.tap()
    let row = app.cells.containing(.staticText, identifier: "Greek yogurt").firstMatch
    XCTAssertTrue(row.images["Favorite"].waitForExistence(timeout: 3))
  }

  func testMealIngredientsExpandSheetToLarge() {
    launch("libraryTab")
    // The meal sits under "O", below the first screen.
    let search = app.searchFields.firstMatch
    XCTAssertTrue(search.waitForExistence(timeout: 10))
    search.tap()
    search.typeText("overnight")
    let meal = app.staticTexts["Overnight oats"].firstMatch
    XCTAssertTrue(meal.waitForExistence(timeout: 10))
    meal.tap()
    let ingredients = app.buttons["Ingredients"].firstMatch
    XCTAssertTrue(ingredients.waitForExistence(timeout: 5))
    let mediumTop = app.navigationBars["Overnight oats"].frame.minY
    ingredients.tap()
    XCTAssertTrue(app.staticTexts["Ingredient 1"].waitForExistence(timeout: 5))
    sleep(1)
    XCTAssertLessThan(app.navigationBars["Overnight oats"].frame.minY, mediumTop - 200)
    XCTAssertTrue(app.staticTexts["Ingredient 1"].isHittable)
    capture("library-meal-ingredients")
    app.buttons["editButton"].tap()
    XCTAssertTrue(app.navigationBars["Edit meal"].waitForExistence(timeout: 5))
  }
}
