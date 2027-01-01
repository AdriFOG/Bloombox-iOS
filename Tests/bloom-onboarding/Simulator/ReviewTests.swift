import XCTest

final class ReviewTests: XCTestCase {
    @MainActor func testProviderEntryPoints() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-providerFixture"]
        app.launch()
        for (action, route) in [("localIPA", "picker"), ("apps", "apps"),
                                ("expiry", "expiry"), ("renewal", "renewal"), ("memory", "ram")] {
            let button = app.buttons["bloombox.provider." + action]
            XCTAssertTrue(button.waitForExistence(timeout: 20))
            button.tap()
            let close = app.buttons["mock." + route]
            XCTAssertTrue(close.waitForExistence(timeout: 15))
            close.tap()
            XCTAssertTrue(close.waitForNonExistence(timeout: 12))
        }
    }

    @MainActor func testPreferencesAndReviewedDeletion() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(es)", "-AppleLocale", "es_MX"]
        app.launch()

        func toggle(_ identifier: String) {
            let control = app.switches[identifier].firstMatch
            XCTAssertTrue(control.waitForExistence(timeout: 15), identifier)
            if !control.isHittable { app.swipeUp() }
            XCTAssertTrue(control.wait(for: \.isEnabled, toEqual: true, timeout: 15))
            // Tap the center of the switch itself, regardless of the row width.
            let point = control.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0.5))
            point.withOffset(CGVector(dx: -26, dy: 0)).tap()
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
        XCTAssertTrue(remove.wait(for: \.isEnabled, toEqual: true, timeout: 12))
        remove.tap()
        let cancel = app.buttons.matching(NSPredicate(format: "label IN %@", ["Cancelar", "Cancel"])).firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 5))
        cancel.tap()
        XCTAssertTrue(remove.wait(for: \.isEnabled, toEqual: true, timeout: 12))
        remove.tap()
        app.buttons["Eliminar definitivamente"].tap()
        XCTAssertTrue(app.staticTexts["Limpieza terminada."].waitForExistence(timeout: 12))
        XCTAssertTrue(remove.wait(for: \.isEnabled, toEqual: false, timeout: 12))
    }
}
