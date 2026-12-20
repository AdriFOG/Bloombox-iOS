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

    private func checkCommand(initial: String, button: String, next: String, verb: String) {
        let app = XCUIApplication()
        app.launchArguments = [initial]
        app.launch()
        XCUIDevice.shared.orientation = .landscapeLeft
        app.buttons["gamebox.music.open"].tap()
        XCTAssertTrue(app.buttons[button].waitForExistence(timeout: 8))
        app.buttons[button].tap()
        XCTAssertTrue(app.staticTexts["Confirmed by player"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons[next].isEnabled)
        app.buttons["Close music"].tap()
        XCTAssertEqual(app.staticTexts["mailbox"].label, verb)
    }

    func testAdvertisedQueueAndMetadataOnly() {
        for mode in ["queue", "metadata"] {
            let app = XCUIApplication()
            app.launchArguments = ["playing", mode]
            app.launch()
            app.buttons["gamebox.music.open"].tap()
            XCTAssertTrue(app.staticTexts["Fixture song"].waitForExistence(timeout: 8))
            if mode == "queue" {
                app.buttons["Next"].tap()
                XCTAssertTrue(app.staticTexts["Confirmed by player"].waitForExistence(timeout: 6))
            } else {
                XCTAssertTrue(app.staticTexts["Metadata only · controls unavailable"].exists)
                XCTAssertFalse(app.buttons["Next"].exists)
                XCTAssertFalse(app.buttons["Pause"].exists)
            }
            app.terminate()
        }
    }

    func testPauseFromMusicButton() {
        checkCommand(initial: "playing", button: "Pause", next: "Resume", verb: "pause")
    }

    func testResumeFromMusicButton() {
        checkCommand(initial: "paused", button: "Resume", next: "Pause", verb: "play")
    }

    func testLandscapeTapOutsideLeavesGameAndPlayerAlone() {
        let app = XCUIApplication()
        app.launchArguments = ["playing"]
        app.launch()
        XCUIDevice.shared.orientation = .landscapeLeft
        app.buttons["gamebox.music.open"].tap()
        XCTAssertTrue(app.staticTexts["Fixture song"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Pause"].isEnabled)
        XCTAssertFalse(app.buttons["Previous"].exists)
        XCTAssertFalse(app.buttons["Next"].exists)
        XCTAssertFalse(app.images["Previous · Unsupported"].exists)
        XCTAssertFalse(app.images["Next · Unsupported"].exists)
        XCTAssertFalse(app.buttons["Open MediaBloom"].exists)
        XCTAssertFalse(app.buttons["Open YouTube Music"].exists)
        XCTAssertFalse(app.buttons["Open Spotify"].exists)
        XCTAssertFalse(app.buttons["Open Apple Music"].exists)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.18, dy: 0.65)).tap()
        XCTAssertTrue(app.buttons["Selected game"].waitForExistence(timeout: 4))
        XCTAssertEqual(app.staticTexts["mailbox"].label, "No audio command")
    }
}
