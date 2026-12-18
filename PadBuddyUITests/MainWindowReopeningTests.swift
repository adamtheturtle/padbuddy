import XCTest

#if os(macOS)
    final class MainWindowReopeningTests: XCTestCase {
        /// Opening a seeded window after launch restores a toolbar during AppKit layout.
        @MainActor
        func testReopenMainWindowWithExistingAccount() {
            continueAfterFailure = false
            let app = XCUIApplication()
            app.launchArguments = [
                "-ApplePersistenceIgnoreState", "YES", "-uiTesting", "-uiTestingSection", "pads",
                "-uiTestingWindowSize", "1000x688"
            ]
            app.launch()
            app.showPadBuddyMainWindow()
            let pad = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label BEGINSWITH %@", "Onsite: Senior Backend Engineer")).firstMatch
            XCTAssertTrue(pad.waitForExistence(timeout: 30))
            app.typeKey("w", modifierFlags: .command)
            XCTAssertTrue(app.windows["main"].waitForNonExistence(timeout: 5))
            app.typeKey("0", modifierFlags: .command)
            XCTAssertTrue(app.windows["main"].waitForExistence(timeout: 10))
            XCTAssertTrue(pad.waitForExistence(timeout: 30))
        }
    }
#endif
