import XCTest

final class ForMemoLaunchTests: XCTestCase {
    private func launchApp(file: StaticString = #filePath, line: UInt = #line) -> XCUIApplication {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(
            app.wait(for: .runningForeground, timeout: 30),
            "ForMemo did not reach the foreground after launch.",
            file: file,
            line: line
        )
        return app
    }

    private func returnToForeground(
        _ app: XCUIApplication,
        transition: Int,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(
            app.wait(for: .runningBackground, timeout: 15),
            "ForMemo did not enter the background during transition \(transition).",
            file: file,
            line: line
        )

        app.activate()
        XCTAssertTrue(
            app.wait(for: .runningForeground, timeout: 20),
            "ForMemo did not return to the foreground during transition \(transition).",
            file: file,
            line: line
        )
    }

    // MARK: - Existing tests

    func testAppLaunchesOnDevice() {
        let app = XCUIApplication()
        app.launch()

        XCTAssertTrue(
            app.wait(for: .runningForeground, timeout: 20),
            "ForMemo did not reach the foreground within 20 seconds."
        )
    }

    func testAppReturnsToForeground() {
        let app = XCUIApplication()
        app.launch()

        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))

        XCUIDevice.shared.press(.home)
        app.activate()

        XCTAssertTrue(
            app.wait(for: .runningForeground, timeout: 15),
            "ForMemo did not return to the foreground."
        )
    }

    func testAppColdRelaunches() {
        let app = XCUIApplication()
        app.launch()

        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))

        app.terminate()
        app.launch()

        XCTAssertTrue(
            app.wait(for: .runningForeground, timeout: 20),
            "ForMemo did not reach the foreground after a cold relaunch."
        )
    }

    func testAppSurvivesMultipleBackgroundTransitions() {
        let app = XCUIApplication()
        app.launch()

        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))

        for transition in 1...3 {
            XCUIDevice.shared.press(.home)

            XCTAssertTrue(
                app.wait(for: .runningBackground, timeout: 10),
                "ForMemo did not enter the background during transition \(transition)."
            )

            app.activate()

            XCTAssertTrue(
                app.wait(for: .runningForeground, timeout: 15),
                "ForMemo did not return to the foreground during transition \(transition)."
            )
        }
    }

    func testMainWindowExistsAfterLaunch() {
        let app = XCUIApplication()
        app.launch()

        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))

        XCTAssertTrue(
            app.windows.firstMatch.waitForExistence(timeout: 10),
            "ForMemo did not expose a main window after launch."
        )
    }

    func testMainInterfaceRemainsAvailableAfterForegroundTransition() {
        let app = XCUIApplication()
        app.launch()

        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))

        XCUIDevice.shared.press(.home)
        app.activate()

        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))

        XCTAssertTrue(
            app.windows.firstMatch.exists,
            "ForMemo's main window was not available after returning to the foreground."
        )
    }

    // MARK: - Additional lifecycle tests

    func testAppCanBeActivatedWhileAlreadyRunning() {
        let app = launchApp()

        app.activate()

        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))
        XCTAssertTrue(app.windows.firstMatch.exists)
    }

    func testAppSurvivesFiveBackgroundForegroundCycles() {
        let app = launchApp()

        for transition in 1...5 {
            returnToForeground(app, transition: transition)
            XCTAssertTrue(
                app.windows.firstMatch.exists,
                "The main window was unavailable after transition \(transition)."
            )
        }
    }

    func testAppSurvivesRepeatedColdRelaunches() {
        let app = XCUIApplication()

        for launchNumber in 1...3 {
            app.launch()
            XCTAssertTrue(
                app.wait(for: .runningForeground, timeout: 30),
                "ForMemo did not launch during cycle \(launchNumber)."
            )
            XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 10))

            if launchNumber < 3 {
                app.terminate()
                XCTAssertTrue(
                    app.wait(for: .notRunning, timeout: 15),
                    "ForMemo did not terminate after cycle \(launchNumber)."
                )
            }
        }
    }

    func testAppCanReturnToForegroundAfterExtendedBackgroundPeriod() {
        let app = launchApp()

        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 15))

        // A short controlled delay checks that activation still succeeds after
        // the app has remained outside the foreground.
        Thread.sleep(forTimeInterval: 5)
        app.activate()

        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
        XCTAssertTrue(app.windows.firstMatch.exists)
    }

    func testAppWindowRemainsAvailableAcrossRepeatedActivations() {
        let app = launchApp()

        for activation in 1...3 {
            app.activate()
            XCTAssertTrue(
                app.wait(for: .runningForeground, timeout: 15),
                "ForMemo did not remain active during activation \(activation)."
            )
            XCTAssertTrue(
                app.windows.firstMatch.exists,
                "The main window was unavailable during activation \(activation)."
            )
        }
    }
}
