import XCTest
// Xcode runs App Intents metadata extraction for the UI test bundle too.
import AppIntents

/// The Shower page's way in and out: back returns to where the person was, and a link from outside Nyx is never
/// hidden behind it, as over a pushed park page (`JournalDraftLinkUITests`). On the evening of the Geminids, no network.
@MainActor
final class ShowerPageUITests:XCTestCase {
    private var app:XCUIApplication { XCUIApplication() }
    private var page:XCUIElement { app.navigationBars["Next meteor shower"] }
    private static let hint=NSPredicate(format:"label CONTAINS %@ AND label CONTAINS %@","Geminids","an hour")

    override func setUp() async throws { continueAfterFailure=false }

    /// From a park's What's up and back: the same park page, scrolled where it was.
    func testBackFromTheParkPage() throws {
        launch("detail",["-nyx-park","zion","-nyx-chapter","whatsup"])
        let row=app.buttons.matching(Self.hint).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout:30),"What's up does not offer the shower")
        scrollDown(to:row)
        let before=row.frame.midY
        row.tap()
        XCTAssertTrue(page.waitForExistence(timeout:10),"The Shower page did not open")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format:"label CONTAINS %@","The place you were viewing")).firstMatch.waitForExistence(timeout:20) || app.staticTexts["The place you were viewing"].exists,"The park it was opened from is not marked")
        goBack()
        XCTAssertTrue(app.navigationBars["Zion"].waitForExistence(timeout:10),"Not back on the park")
        XCTAssertEqual(row.frame.midY,before,accuracy:80,"The park page lost its place")
    }
    /// From a marked night of Plan's month, and back to it with the inspector (a wide iPad) still beside it.
    /// Death Valley's month, where the peek also names the better place in reach.
    func testBackFromPlansMonth() throws {
        launch("plan",["-nyx-park","deva"])
        let night=app.buttons.matching(NSPredicate(format:"label CONTAINS %@","Geminids peak")).firstMatch
        XCTAssertTrue(night.waitForExistence(timeout:30),"No Geminids on the month")
        scrollDown(to:night)
        night.press(forDuration:1.2)
        let item=app.buttons["Next meteor shower"].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout:10),"The night's menu does not offer the shower")
        let shot=XCTAttachment(screenshot:app.screenshot()); shot.name="peek"; shot.lifetime = .keepAlways; add(shot)
        item.tap()
        XCTAssertTrue(page.waitForExistence(timeout:10),"The Shower page did not open")
        goBack()
        XCTAssertTrue(app.navigationBars["Plan"].waitForExistence(timeout:10),"Not back on Plan")
        XCTAssertTrue(night.waitForExistence(timeout:10),"Not back on the month")
        // The breakdown stands beside the month on a wide iPad, and still does.
        if app.windows.firstMatch.frame.width>=1000 { XCTAssertTrue(app.staticTexts["Moonlight"].firstMatch.exists,"The breakdown beside the month is gone") }
    }
    /// A link to Tonight, with the page open from Tonight's own line.
    func testATonightLinkIsSeenOverThePage() throws {
        launch("tonight")
        let line=app.buttons.matching(Self.hint).firstMatch
        XCTAssertTrue(line.waitForExistence(timeout:30),"Tonight does not carry the shower's line")
        scrollDown(to:line)
        line.tap()
        XCTAssertTrue(page.waitForExistence(timeout:10),"The Shower page did not open")
        openLink("nyx://tonight")
        XCTAssertTrue(page.waitForNonExistence(timeout:10),"The Shower page still covers Tonight")
        XCTAssertTrue(app.navigationBars["Tonight"].waitForExistence(timeout:10),"Not on Tonight")
    }
    /// A link to a month, with the page open inside Plan.
    func testACalendarLinkIsSeenOverThePage() throws {
        launch("plan")
        let night=app.buttons.matching(NSPredicate(format:"label CONTAINS %@","Geminids peak")).firstMatch
        XCTAssertTrue(night.waitForExistence(timeout:30),"No Geminids on the month")
        scrollDown(to:night)
        night.press(forDuration:1.2)
        app.buttons["Next meteor shower"].firstMatch.tap()
        XCTAssertTrue(page.waitForExistence(timeout:10),"The Shower page did not open")
        openLink("nyx://calendar/deva?month=2027-01")
        XCTAssertTrue(page.waitForNonExistence(timeout:10),"The Shower page still covers Plan's calendar")
        XCTAssertTrue(app.staticTexts["January 2027"].waitForExistence(timeout:10),"Plan is not on the month the link names")
    }

    // MARK: Steps

    private func launch(_ screen:String,_ extra:[String]=[]) {
        let app=app
        app.launchArguments=["-nyx-red-off","-nyx-screen",screen,"-nyx-state","offline","-nyx-date","2026-12-13","-nyx-reduce-motion"]+extra
        app.launch()
    }
    private func goBack() {
        app.coordinate(withNormalizedOffset:CGVector(dx:0.002,dy:0.5)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.95,dy:0.5)))
        XCTAssertTrue(page.waitForNonExistence(timeout:10),"The Shower page did not close")
    }
    private func openLink(_ link:String) {
        guard let url=URL(string:link) else { return XCTFail("No link") }
        XCUIDevice.shared.system.open(url)
        let open=XCUIApplication(bundleIdentifier:"com.apple.springboard").buttons["Open"].firstMatch
        if open.waitForExistence(timeout:5) { open.tap() }
        XCTAssertTrue(app.wait(for:.runningForeground,timeout:10),"Nyx did not come back to the front")
    }
    private func scrollDown(to element:XCUIElement) {
        for _ in 0..<12 where !element.isHittable {
            app.coordinate(withNormalizedOffset:CGVector(dx:0.96,dy:0.7)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.96,dy:0.4)),withVelocity:.default,thenHoldForDuration:0.2)
        }
        XCTAssertTrue(element.isHittable,"Not reached by scrolling")
    }
}
