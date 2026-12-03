import XCTest

// Opens the real site, so a run needs the network. Its screenshots and the
// simulator video are the CI artifact. The simulator reads English, so the
// labels below are the site's English ones (calcpace_web config/locales/en.yml).
final class LaunchTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testOpensCalcpace() throws {
        let app = launch()
        attachScreenshot(of: app, named: "home")
    }

    // The app's first screen is Tools (the site's quick calculator is the
    // browser's only): a tool pushed from it and back, then a tab of the
    // bottom bar. What someone does in the first minute, and the part of the
    // video worth watching.
    func testOpensAToolAndChangesTabs() throws {
        let app = launch()
        let webView = app.webViews.firstMatch
        XCTAssertFalse(app.navigationBars.firstMatch.exists, "Tools is a tab root: the site's header only")

        // A tool is not a tab: it is pushed, under the app's bar
        // (/result?from=tools, calcpace_web's path configuration).
        tap(breakdown(in: webView))
        let back = app.navigationBars.buttons.matching(NSPredicate(format: "identifier == 'BackButton'")).firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 30), "the tool did not open under a Back button")
        // Tools gone first: the one web view moves to the new page.
        XCTAssertTrue(breakdown(in: webView).waitForNonExistence(timeout: 30), "Tools stayed on screen")
        XCTAssertTrue(webView.textFields.firstMatch.waitForExistence(timeout: 30), "the tool's form did not load")
        pause()
        attachScreenshot(of: app, named: "pushed")

        back.tap()
        XCTAssertTrue(breakdown(in: webView).waitForExistence(timeout: 30), "back did not return to Tools")
        pause()
        XCTAssertFalse(app.navigationBars.firstMatch.exists, "the bar stayed on Tools after Back")

        // A tab replaces the root: no bar, nothing to go back to.
        // Signed out, the tab is the runs' door (/join/runs).
        tap(webView.links["Training"].firstMatch)
        XCTAssertTrue(breakdown(in: webView).waitForNonExistence(timeout: 30), "Tools stayed on screen")
        XCTAssertTrue(webView.staticTexts["Your runs live here"].firstMatch.waitForExistence(timeout: 30), "the Training tab did not open")
        pause()
        XCTAssertFalse(app.navigationBars.firstMatch.exists, "a tab opened under the app's bar")
        attachScreenshot(of: app, named: "tab")
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launch()

        let webView = waitForWebView(in: app)

        // Tools' first card: a Cloudflare challenge page also says
        // "calcpace.app", but has none.
        XCTAssertTrue(breakdown(in: webView).waitForExistence(timeout: 60), "calcpace.app did not load")
        XCTAssertFalse(webView.staticTexts["Just a moment..."].exists, "Cloudflare challenge instead of the site")
        return app
    }

    // "Breakdown of a run", Tools' first card (its link's label goes on with
    // the card's text).
    private func breakdown(in webView: XCUIElement) -> XCUIElement {
        webView.links.matching(NSPredicate(format: "label BEGINSWITH %@", "Breakdown of a run")).firstMatch
    }

    private func tap(_ element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 30), "\(element) not found")
        element.tap()
    }

    // Long enough for someone watching the video to read the screen.
    private func pause() {
        Thread.sleep(forTimeInterval: 2)
    }

    private func attachScreenshot(of app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
