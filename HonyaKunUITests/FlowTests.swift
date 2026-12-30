import XCTest

/// Walks through every main screen with the demo talk and keeps a screenshot of each.
@MainActor
final class FlowTests: XCTestCase {
    func testMainFlow() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-uiTest", "-AppleLanguages", "(ja)", "-AppleLocale", "ja_JP"]
        app.launch()

        let hear = app.buttons["mode.hearJapanese"]
        XCTAssertTrue(hear.waitForExistence(timeout: 20))
        capture("1-start")
        hear.tap()
        XCTAssertTrue(app.staticTexts["故障したのは20台ではなく、12台だけです。"].waitForExistence(timeout: 30))
        app.buttons["しおり"].firstMatch.tap()
        capture("2-hear")

        let say = app.buttons["mode.sayEnglish"]
        say.tap()
        XCTAssertTrue(app.staticTexts["その12台に試作機は含まれますか？"].waitForExistence(timeout: 20))
        capture("3-speak")
        say.tap()
        XCTAssertTrue(app.staticTexts["english"].waitForExistence(timeout: 20))
        XCTAssertEqual(app.staticTexts["english"].label, "Do those 12 devices include prototypes?")
        capture("4-check")

        app.buttons["相手に見せる"].tap()
        XCTAssertTrue(app.staticTexts["shown"].waitForExistence(timeout: 10))
        capture("5-show")
        app.buttons["show.back"].tap()
        XCTAssertTrue(hear.waitForExistence(timeout: 10))
        XCTAssertTrue(hear.isSelected)

        app.buttons["終了"].tap()
        app.buttons["記録を終了"].tap()
        XCTAssertTrue(app.staticTexts["その12台に試作機は含まれますか？"].waitForExistence(timeout: 10))
        capture("6-review")
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
