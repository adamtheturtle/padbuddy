//
//  CoderpadVisionUITests.swift
//  PadBuddyUITests
//
//  Opt-in spatial UI smoke coverage. Run through the CI workflow dispatch or
//  the documented targeted xcodebuild command; it is intentionally not part of
//  the default macOS/iOS UI run.
//

import XCTest

#if os(visionOS)
    @MainActor
    final class CoderpadVisionUITests: XCTestCase {
        override func setUpWithError() throws {
            continueAfterFailure = false
        }

        func testNarrowWelcomeState() {
            let app = launch(arguments: [
                "-uiTesting",
                "-showWelcome", "-uiTestingNoAccounts", "-uiTestingTextSize", "accessibility1",
                "-uiTestingWindowSize", "640x520"
            ])

            XCTAssertTrue(app.staticTexts["Welcome to PadBuddy"].waitForExistence(timeout: 10))
            let window = app.windows.containing(.staticText, identifier: "Welcome to PadBuddy").firstMatch
            assertUsable(app.staticTexts["Welcome to PadBuddy"], in: window)
            assertUsable(app.buttons["Add CoderPad Account"], in: window, mustBeHittable: true)
            capture("vision-welcome-narrow", window: window)
        }

        func testDefaultSeededMainWindowAndAccountSettings() {
            let app = launch(arguments: ["-uiTesting", "-uiTestingSection", "pads"])
            let pad = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label BEGINSWITH %@", "Pairing: React Performance"))
                .firstMatch

            let pads = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label == %@", "Pads"))
                .firstMatch
            let questions = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label == %@", "Questions"))
                .firstMatch
            XCTAssertTrue(pads.waitForExistence(timeout: 10))
            let window = app.windows.containing(.button, identifier: "Switch account").firstMatch
            assertUsable(pads, in: window, mustBeHittable: true)
            assertUsable(questions, in: window, mustBeHittable: true)
            XCTAssertTrue(app.staticTexts["Select a pad"].waitForExistence(timeout: 5))
            assertUsable(app.staticTexts["Select a pad"], in: window)
            XCTAssertTrue(pad.waitForExistence(timeout: 10))
            assertUsable(pad, in: window, mustBeHittable: true)

            pad.tap()
            let padSections = app.buttons["Overview"].firstMatch
            XCTAssertTrue(padSections.waitForExistence(timeout: 10))
            assertUsable(padSections, in: window)
            capture("vision-main-default", window: window)

            questions.tap()
            XCTAssertTrue(app.staticTexts["Select a question"].waitForExistence(timeout: 5))
            let question = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label BEGINSWITH %@", "Two Sum"))
                .firstMatch
            XCTAssertTrue(question.waitForExistence(timeout: 10))
            assertUsable(question, in: window, mustBeHittable: true)
            question.tap()
            let description = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label == %@", "Description")).firstMatch
            XCTAssertTrue(description.waitForExistence(timeout: 10))
            assertUsable(description, in: window, mustBeHittable: true)
            description.tap()
            capture("vision-question-detail", window: window)

            verifyAccountSettings(in: app)
        }

        private func verifyAccountSettings(in app: XCUIApplication) {
            let accountMenu = app.buttons["Switch account"].firstMatch
            XCTAssertTrue(accountMenu.waitForExistence(timeout: 5))
            accountMenu.tap()
            let manageAccounts = app.buttons["Manage Accounts…"]
            XCTAssertTrue(manageAccounts.waitForExistence(timeout: 5))
            manageAccounts.tap()

            let addAccount = app.buttons["Add Account"].firstMatch
            XCTAssertTrue(addAccount.waitForExistence(timeout: 5))
            let window = app.windows.containing(.button, identifier: "Done").firstMatch
            assertUsable(addAccount, in: window, mustBeHittable: true)
            assertUsable(app.buttons["Done"], in: window, mustBeHittable: true)
            capture("vision-settings-accounts", window: window)

            let account = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Fawlty Towers"))
                .firstMatch
            assertUsable(account, in: window, mustBeHittable: true)
            account.tap()
            XCTAssertTrue(app.secureTextFields["API Key"].waitForExistence(timeout: 5))
            let editor = app.windows.containing(.secureTextField, identifier: "API Key").firstMatch
            capture("vision-settings-account-editor", window: editor)
        }

        func testLargeTextAcrossWindowSizesAndAppearances() {
            for size in ["640x520", "1040x720", "1440x900"] {
                for appearance in ["light", "dark"] {
                    let app = launch(arguments: [
                        "-uiTesting", "-uiTestingSection", "pads", "-uiTestingWindowSize", size,
                        "-uiTestingTextSize", "accessibility1", "-general.appearance", appearance
                    ])
                    let pad = app.descendants(matching: .any)
                        .matching(NSPredicate(format: "label BEGINSWITH %@", "Pairing: React Performance")).firstMatch
                    XCTAssertTrue(pad.waitForExistence(timeout: 15))
                    let window = app.windows.containing(.button, identifier: "Switch account").firstMatch
                    let dimensions = size.split(separator: "x").compactMap { Double($0) }
                    let frame = window.frame
                    XCTAssertEqual(frame.width, dimensions[0], accuracy: 1)
                    XCTAssertEqual(frame.height, dimensions[1], accuracy: 1)
                    assertUsable(pad, in: window, mustBeHittable: true)
                    assertUsable(app.buttons["Language"].firstMatch, in: window, mustBeHittable: true)
                    capture("vision-large-text-\(size)-\(appearance)", window: window)
                    app.terminate()
                }
            }
        }

        private func launch(arguments: [String]) -> XCUIApplication {
            let app = XCUIApplication()
            app.launchArguments = ["-uiTesting"] + arguments.filter { $0 != "-uiTesting" }
            app.launch()
            return app
        }

        private func launch(_ arguments: [String]) -> XCUIApplication {
            launch(arguments: arguments)
        }

        func testWelcomeContentFitsInTheSpatialWindow() {
            let app = launch(["-showWelcome", "-uiTestingNoAccounts"])
            let welcome = app.staticTexts["Welcome to PadBuddy"]
            let addAccount = app.buttons["Add CoderPad Account"]

            XCTAssertTrue(welcome.waitForExistence(timeout: 10))
            XCTAssertTrue(addAccount.exists)
            let window = app.windows.containing(.staticText, identifier: "Welcome to PadBuddy").firstMatch
            XCTAssertTrue(window.frame.contains(welcome.frame))
            XCTAssertTrue(window.frame.contains(addAccount.frame))
        }

        func testSeededPadsRenderInThePrimaryWindow() {
            let app = launch(["-uiTesting", "-uiTestingSection", "pads"])
            let pad = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label BEGINSWITH %@", "Pairing: React Performance"))
                .firstMatch

            XCTAssertTrue(pad.waitForExistence(timeout: 15))
            XCTAssertTrue(app.staticTexts["Select a pad"].exists)
            let window = app.windows.containing(.button, identifier: "Switch account").firstMatch
            XCTAssertTrue(window.frame.contains(pad.frame))
        }

        private func capture(_ name: String, window: XCUIElement) {
            let screenshot = window.screenshot()
            XCTAssertGreaterThan(screenshot.image.size.width, 1)
            XCTAssertGreaterThan(screenshot.image.size.height, 1)
            let shot = XCTAttachment(screenshot: screenshot)
            shot.name = name
            shot.lifetime = .keepAlways
            add(shot)
        }

        private func assertUsable(
            _ element: XCUIElement,
            in window: XCUIElement,
            mustBeHittable: Bool = false,
            file: StaticString = #filePath,
            line: UInt = #line
        ) {
            XCTAssertTrue(element.exists, file: file, line: line)
            let frame = element.frame
            XCTAssertGreaterThan(frame.width, 0, file: file, line: line)
            XCTAssertGreaterThan(frame.height, 0, file: file, line: line)
            XCTAssertTrue(
                window.frame.contains(frame),
                file: file,
                line: line
            )
            if mustBeHittable {
                XCTAssertTrue(element.isHittable, file: file, line: line)
            }
        }
    }
#endif
