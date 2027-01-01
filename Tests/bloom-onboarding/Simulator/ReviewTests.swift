import XCTest

final class ReviewTests: XCTestCase {
    @MainActor func testWelcomePerformanceAndSummary() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-wizardFixture"]
        app.launch()
        func tap(_ id: String) {
            let button = app.buttons[id]
            XCTAssertTrue(button.waitForExistence(timeout: 15), id)
            if !button.isHittable { app.swipeUp() }
            button.tap()
        }
        tap("bloombox.wizard.continue")
        let jit = app.staticTexts["bloombox.wizard.jit.status"]
        XCTAssertTrue(jit.waitForExistence(timeout: 10))
        XCTAssertTrue(jit.label.contains("Emparejado"))
        XCTAssertEqual(app.staticTexts["bloombox.wizard.ram.status"].label, "Pendiente")
        for card in ["jit", "ram"] {
            tap("bloombox.wizard." + card)
            tap("mock." + card)
        }
        tap("bloombox.wizard.validation.finish")
        tap("bloombox.wizard.back")
        tap("bloombox.wizard.validation.finish")
        tap("bloombox.wizard.guide")
        tap("mock.tour")
        tap("bloombox.wizard.finish")
        XCTAssertTrue(app.buttons["mock.home"].waitForExistence(timeout: 10))
    }

    @MainActor func testPerformancePreviewIsReadOnly() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-wizardFixture", "-previewFixture"]
        app.launch()
        let start = app.buttons["bloombox.wizard.continue"]
        XCTAssertTrue(start.waitForExistence(timeout: 15))
        start.tap()
        for card in ["jit", "ram"] {
            let button = app.buttons["bloombox.wizard." + card]
            XCTAssertTrue(button.waitForExistence(timeout: 10))
            XCTAssertFalse(button.isEnabled)
        }
    }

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

        XCTAssertTrue(app.staticTexts["04 / 05"].waitForExistence(timeout: 15))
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
