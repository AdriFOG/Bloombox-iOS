import XCTest

// Run in an iOS UI-test target with a fresh simulator data container per test.
final class WizardUITests: XCTestCase {
    private func enter(_ signer: String, panel: String) {
        let app = XCUIApplication()
        app.launch()
        func tap(_ id: String) {
            let control = app.buttons[id]
            guard control.waitForExistence(timeout: 10) else { XCTFail(id); return }
            if !control.isHittable { app.swipeUp() }
            control.tap()
        }
        tap("bloombox.wizard.continue")
        let name = app.textFields["bloombox.wizard.profile.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Fixture\n")
        tap("bloombox.wizard.profile.continue")
        tap("bloombox.signer." + signer)
        tap("bloombox.wizard.provider.next")
        if signer == "bari" {
            // No device authentication or provider download in the UI test.
            let close = app.buttons["Cerrar"]
            XCTAssertTrue(close.waitForExistence(timeout: 10))
            close.tap()
        }
        tap("bloombox.wizard.network.next")
        XCTAssertTrue(app.buttons[panel].waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons[panel].waitForExistence(timeout: 10))
        tap("bloombox.wizard.account.next")
        tap("bloombox.wizard.highlights.next")
        tap("bloombox.wizard.validation.finish")
        XCTAssertTrue(app.staticTexts["JIT"].waitForExistence(timeout: 5))
        tap("bloombox.wizard.validation.finish")
        tap("bloombox.wizard.theme.finish")
        XCTAssertTrue(app.switches["bloombox.wizard.preference.wifi"].waitForExistence(timeout: 5))
        tap("bloombox.wizard.preference.next")
        XCTAssertTrue(app.staticTexts["08 / 09"].waitForExistence(timeout: 5))
    }

    func testBari() { enter("bari", panel: "bloombox.wizard.account.bari") }
    func testSide() { enter("side", panel: "bloombox.sidestore.signin") }
}
