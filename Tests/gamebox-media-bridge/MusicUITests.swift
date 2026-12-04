import XCTest

final class MusicUITests: XCTestCase {
    func testEmptyCompanionHandoff() {
        for missing in [false, true] {
            let app = XCUIApplication()
            app.launchArguments = missing ? ["missing"] : []
            app.launch()
            XCUIDevice.shared.orientation = .portrait
            app.buttons["gamebox.music.open"].tap()
            let open = app.buttons["Open MediaBloom"]
            XCTAssertTrue(open.waitForExistence(timeout: 8))
            open.tap()
            if missing {
                let download = app.buttons["Download MediaBloom"]
                XCTAssertTrue(download.waitForExistence(timeout: 5))
                download.tap()
            } else {
                XCTAssertFalse(app.buttons["Download MediaBloom"].exists)
            }
            app.buttons["Close music"].tap()
            let expected = "bloomboxmedia://" + (missing ? "|https://github.com/AdriFOG/MediaBloom-iOS/releases/latest" : "")
            XCTAssertEqual(app.staticTexts["handoffs"].label, expected)
            XCTAssertTrue(app.buttons["Selected game"].exists)
            app.terminate()
        }
    }

    func testLandscapeTapOutsideLeavesGameAndPlayerAlone() {
        let app = XCUIApplication()
        app.launchArguments = ["playing"]
        app.launch()
        XCUIDevice.shared.orientation = .landscapeLeft
        app.buttons["gamebox.music.open"].tap()
        XCTAssertTrue(app.staticTexts["Fixture song"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Pause"].isEnabled)
        XCTAssertFalse(app.buttons["Open MediaBloom"].exists)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.18, dy: 0.65)).tap()
        XCTAssertTrue(app.buttons["Selected game"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.staticTexts["mailbox"].label, "No audio command")
    }
}
