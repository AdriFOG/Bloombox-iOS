import XCTest

final class ReviewTests: XCTestCase {
    @MainActor func testPreferencesAndReviewedDeletion() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(es)", "-AppleLocale", "es_MX"]
        app.launch()

        func toggle(_ identifier: String) {
            let control = app.switches[identifier].firstMatch
            XCTAssertTrue(control.waitForExistence(timeout: 15), identifier)
            if !control.isHittable { app.swipeUp() }
            control.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        }

        XCTAssertTrue(app.staticTexts["07 / 09"].waitForExistence(timeout: 15))
        XCTAssertGreaterThanOrEqual(app.switches.count, 4)
        toggle("bloombox.wizard.preference.wifi")
        let next = app.buttons["bloombox.wizard.preference.next"]
        if !next.isHittable { app.swipeUp() }
        next.tap()

        let remove = app.buttons["bloombox.storage.cleanup.confirm"]
        XCTAssertTrue(remove.waitForExistence(timeout: 12))
        XCTAssertFalse(remove.isEnabled)
        toggle("bloombox.storage.trash.all")
        XCTAssertTrue(remove.isEnabled)
        remove.tap()
        let cancel = app.buttons.matching(NSPredicate(format: "label IN %@", ["Cancelar", "Cancel"])).firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        cancel.tap()
        XCTAssertTrue(remove.isEnabled)
        remove.tap()
        app.buttons["Eliminar definitivamente"].tap()
        XCTAssertTrue(app.staticTexts["Limpieza terminada."].waitForExistence(timeout: 12))
        XCTAssertFalse(remove.isEnabled)
    }
}
