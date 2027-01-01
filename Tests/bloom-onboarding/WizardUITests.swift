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
        tap("bloombox.signer." + signer)
        tap("bloombox.wizard.provider.next")
        if signer == "bari" {
            // No device authentication or provider download in the UI test.
            let close = app.buttons["Cerrar"]
            XCTAssertTrue(close.waitForExistence(timeout: 10))
            close.tap()
        }
        XCTAssertTrue(app.buttons[panel].waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons[panel].waitForExistence(timeout: 10))
        tap("bloombox.wizard.account.next")
        for card in ["jit", "ram"] {
            XCTAssertTrue(app.buttons["bloombox.wizard." + card].waitForExistence(timeout: 10))
        }
        tap("bloombox.wizard.validation.finish")
        tap("bloombox.wizard.launcher.next")
        XCTAssertTrue(app.buttons["bloombox.wizard.guide"].waitForExistence(timeout: 5))
        tap("bloombox.wizard.back")
        tap("bloombox.wizard.launcher.next")
        tap("bloombox.wizard.finish")
        XCTAssertTrue(app.buttons["bloombox.wizard.finish"].waitForNonExistence(timeout: 10))
    }

    func testBari() { enter("bari", panel: "bloombox.wizard.account.bari") }
    func testSide() { enter("side", panel: "bloombox.sidestore.signin") }
}
