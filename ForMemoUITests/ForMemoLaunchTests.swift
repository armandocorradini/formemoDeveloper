import XCTest

final class ForMemoLaunchTests: XCTestCase {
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
}
