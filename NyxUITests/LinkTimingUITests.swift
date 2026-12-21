import XCTest
// Xcode runs App Intents metadata extraction for the UI test bundle too.
import AppIntents

/// A link that arrives while a page is still opening or closing is followed once that is over: never lost,
/// never twice, and in the order the links came (round 4, R3). UIKit drops a presentation asked of a page in
/// transition, so only the screen can prove it. The steps run inside the app in one breath (`-nyx-links`),
/// since a link sent from outside takes longer than the transition it should land in.
@MainActor
final class LinkTimingUITests:XCTestCase {
    private var app:XCUIApplication { XCUIApplication() }
    private let jotr="Joshua Tree", deva="Death Valley", arch="Arches"

    override func setUp() async throws { continueAfterFailure=false }

    func testTwoLinksInOneBreathStackInOrder() {
        launch("nyx://park/jotr nyx://park/deva nyx://park/arch")
        shows(arch); close(arch); shows(deva); close(deva); shows(jotr); close(jotr); isTonight()
    }
    func testAParkLinkAsAParkPageClosesIsFollowed() {
        launch("nyx://park/jotr wait close nyx://park/deva")
        shows(deva); close(deva); isTonight()
    }
    /// As a link followed from an essay arrives: Learn lives in Settings, which closes first.
    func testAParkLinkAsSettingsClosesIsFollowed() {
        launch("settings wait close nyx://park/deva")
        shows(deva); close(deva); isTonight()
        XCTAssertFalse(app.navigationBars["Settings"].exists,"Settings came back")
    }
    func testTheSameParkTwiceIsOnePageWithTheNextAboveIt() {
        launch("nyx://park/jotr wait nyx://park/jotr nyx://park/jotr nyx://park/deva")
        shows(deva); close(deva); shows(jotr); close(jotr); isTonight()
    }
    func testFieldModeAsAParkPageClosesOpens() {
        launch("nyx://park/jotr wait close nyx://field/jotr")
        XCTAssertTrue(app.buttons["Leave field mode"].firstMatch.waitForExistence(timeout:20),"Field mode did not open")
    }
    /// The same park asked for as its page closes: that page is gone, so the park opens again.
    func testTheSameParkAsItsPageClosesOpensAgain() {
        launch("nyx://park/jotr wait close nyx://park/jotr")
        shows(jotr)
        // Still there once everything has settled, not the first page on its way out.
        let bar=app.navigationBars[jotr]
        holds("The park closed and did not come back") { bar.exists }
        close(jotr); isTonight()
    }
    func testFieldModeAsFieldModeClosesOpensAgain() {
        launch("nyx://field/jotr wait close nyx://field/jotr")
        let leave=app.buttons["Leave field mode"].firstMatch
        XCTAssertTrue(leave.waitForExistence(timeout:20),"Field mode did not open")
        holds("Field mode closed and did not come back") { leave.exists }
    }
    func testALinkToTonightAsAParkPageOpensShowsTonight() {
        launch("nyx://park/jotr nyx://tonight nyx://park/deva nyx://tonight")
        let settings=app.navigationBars["Tonight"].buttons["Settings"], pages=[app.navigationBars[jotr],app.navigationBars[deva]]
        holds("A park page covers Tonight") { settings.exists && settings.isHittable && !pages.contains { $0.exists } }
    }
    /// A journal file opened from Files with Settings up (a file that is not there, so the Journal says it could
    /// not be read): its answer is seen, not left behind the page.
    func testAJournalFileOverSettingsAndAParkPageIsAnswered() {
        launch("settings wait nyx://park/jotr wait file:///private/tmp/nyx-not-there.nyxjournal")
        XCTAssertTrue(app.alerts["Journal import"].waitForExistence(timeout:30),"The Journal did not answer")
        XCTAssertFalse(app.navigationBars[jotr].exists || app.navigationBars["Settings"].exists,"A page still covers the Journal")
    }
    /// And over Plan's night sheet, which closes for it as it does for a link to Tonight.
    func testAJournalFileOverPlansNightSheetIsAnswered() {
        launch("wait wait file:///private/tmp/nyx-not-there.nyxjournal",on:"plan",["-nyx-night-sheet"])
        XCTAssertTrue(app.buttons["Open this night"].firstMatch.waitForExistence(timeout:20),"Plan's night sheet did not open")
        XCTAssertTrue(app.alerts["Journal import"].waitForExistence(timeout:30),"The Journal did not answer")
    }
    /// A month asked for while a park page is still opening over the tabs: the page closes and the month is seen.
    func testACalendarLinkAsAParkPageOpensIsSeen() {
        launch("nyx://park/jotr nyx://calendar/deva?month=2027-01")
        XCTAssertTrue(app.staticTexts["January 2027"].waitForExistence(timeout:20),"Plan is not on the month the link names")
        XCTAssertTrue(app.navigationBars[jotr].waitForNonExistence(timeout:10),"The park page covers Plan's calendar")
        XCTAssertTrue(app.navigationBars["Plan"].isHittable,"Plan is not in front")
    }
    /// The whole path a person takes: Settings, Learn, an essay, its link to the starting park.
    func testAnEssaysParkLinkOpensThePark() {
        launch("")
        let settings=app.navigationBars["Tonight"].buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout:20),"No Settings button")
        settings.tap()
        reach(app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","Learn")).firstMatch)
        reach(app.buttons.matching(NSPredicate(format:"label CONTAINS %@","Safe in the dark")).firstMatch)
        reach(app.buttons["Your starting park's alerts"].firstMatch)
        shows(jotr)
        XCTAssertTrue(app.navigationBars["Settings"].waitForNonExistence(timeout:10) && !app.navigationBars["Learn"].exists,"Settings is still open")
        close(jotr); isTonight()
    }

    // MARK: Steps

    private func launch(_ steps:String,on screen:String="tonight",_ extra:[String]=[]) {
        let app=app
        app.launchArguments=["-nyx-red-off","-nyx-screen",screen,"-nyx-reduce-motion"]+extra+(steps.isEmpty ? [] : ["-nyx-links",steps])
        app.launch()
    }
    private func shows(_ park:String,line:UInt=#line) {
        let bar=app.navigationBars[park]
        XCTAssertTrue(bar.waitForExistence(timeout:20),"\(park) did not open",line:line)
        let front=expectation(for:NSPredicate { _,_ in MainActor.assumeIsolated { bar.buttons["Close"].isHittable } },evaluatedWith:nil)
        wait(for:[front],timeout:10)
    }
    private func close(_ park:String,line:UInt=#line) {
        app.navigationBars[park].buttons["Close"].tap()
        XCTAssertTrue(app.navigationBars[park].waitForNonExistence(timeout:10),"\(park) did not close, or opened twice",line:line)
    }
    private func isTonight(line:UInt=#line) {
        XCTAssertTrue(app.navigationBars["Tonight"].buttons["Settings"].waitForExistence(timeout:10),"Not back on Tonight",line:line)
        XCTAssertTrue(app.navigationBars["Tonight"].buttons["Settings"].isHittable,"Something still covers Tonight",line:line)
    }
    /// True without a break for five seconds, longer than any step takes: where the steps end, not a moment on the way.
    private func holds(_ message:String,line:UInt=#line,_ condition:()->Bool) {
        let end=Date.now.addingTimeInterval(45)
        var since:Date?
        while Date.now<end {
            if condition() {
                let from=since ?? .now
                since=from
                if Date.now.timeIntervalSince(from)>=5 { return }
            } else { since=nil }
            RunLoop.current.run(until:.now.addingTimeInterval(0.2))
        }
        XCTFail(message,line:line)
    }
    private func reach(_ element:XCUIElement,line:UInt=#line) {
        // Settings' rows further down are in the tree only once scrolled to.
        _=element.waitForExistence(timeout:5)
        for _ in 0..<8 where !element.exists || !element.isHittable { app.swipeUp() }
        XCTAssertTrue(element.exists,"\(element) is missing",line:line)
        element.tap()
    }
}
