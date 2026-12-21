import XCTest
// Xcode runs App Intents metadata extraction for the UI test bundle too.
import AppIntents

/// Plan's page where only a finger or a turn can prove it: the picker's segments answer a tap on their glass,
/// the breakdown beside the month comes back with its room, and a closure is on the page with it closed.
@MainActor
final class PlanPageUITests:XCTestCase {
    private var app:XCUIApplication { XCUIApplication() }

    override func setUp() async throws { continueAfterFailure=false }
    override func tearDown() async throws { XCUIDevice.shared.orientation = .portrait }

    /// Each segment, tapped as a person taps, shows its own page; in the normal palette, where the bar is glass.
    func testEachOfPlansPagesOpensFromItsSegment() {
        launch()
        normalPalette()
        // The first and the last again, so every segment is tapped from another one.
        for name in ["Best nights","Nights I can go","One park","Nights I can go","Best nights","One park"] {
            let segment=app.segmentedControls.buttons[name].firstMatch
            XCTAssertTrue(segment.waitForExistence(timeout:20),"No \(name) in Plan's picker")
            // By where it is drawn, so the glass under it takes part, as it does for a finger.
            segment.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5)).tap()
            let chosen=expectation(for:NSPredicate(format:"isSelected == YES"),evaluatedWith:segment)
            wait(for:[chosen],timeout:10)
            let month=app.buttons["Next month"].firstMatch
            if name == "One park" { XCTAssertTrue(month.waitForExistence(timeout:10),"One park did not open") }
            else { XCTAssertTrue(month.waitForNonExistence(timeout:10),"\(name) did not open") }
        }
    }
    /// A turn may take the breakdown's room for a moment; it is not the person closing it.
    func testTheBreakdownComesBackAfterATurn() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad,"The breakdown sits beside the month on a wide iPad")
        XCUIDevice.shared.orientation = .landscapeLeft
        launch()
        let hide=app.buttons["Hide the breakdown"].firstMatch, show=app.buttons["Show the breakdown"].firstMatch
        XCTAssertTrue(hide.waitForExistence(timeout:20),"The breakdown is not open in landscape")
        turn(.portrait); turn(.landscapeLeft)
        XCTAssertTrue(hide.waitForExistence(timeout:15),"The breakdown stayed closed after two turns")
        // Closed by the person, it stays closed.
        hide.tap()
        XCTAssertTrue(show.waitForExistence(timeout:10),"The breakdown did not close")
        turn(.portrait); turn(.landscapeLeft)
        XCTAssertTrue(show.waitForExistence(timeout:15) && !hide.exists,"The breakdown opened by itself")
    }
    /// The closure is on the page once: under the park's name, or in the breakdown beside it.
    func testAClosureIsOnTheMonthsPageOnce() {
        if UIDevice.current.userInterfaceIdiom == .pad { XCUIDevice.shared.orientation = .landscapeLeft }
        launch(["-nyx-state","closure"])
        let closure=app.staticTexts.matching(NSPredicate(format:"label BEGINSWITH %@","Closure alert"))
        XCTAssertTrue(closure.firstMatch.waitForExistence(timeout:20),"The closure is nowhere on the page")
        XCTAssertEqual(closure.count,1)
        let hide=app.buttons["Hide the breakdown"].firstMatch
        guard hide.exists else { return }
        hide.tap()
        XCTAssertTrue(app.buttons["Show the breakdown"].firstMatch.waitForExistence(timeout:10))
        let one=expectation(for:NSPredicate { _,_ in MainActor.assumeIsolated { closure.count == 1 } },evaluatedWith:nil)
        wait(for:[one],timeout:10)
        XCTAssertTrue(closure.firstMatch.isHittable)
    }

    private func launch(_ extra:[String]=[]) {
        let app=app
        app.launchArguments=["-nyx-red-off","-nyx-screen","plan","-nyx-reduce-motion"]+extra
        app.launch()
    }
    /// Night vision draws no glass, so the glass this test is about needs it off, whatever the last launch left.
    private func normalPalette() {
        let lamp=app.buttons["Night vision"].firstMatch
        XCTAssertTrue(lamp.waitForExistence(timeout:20),"No night vision switch")
        guard lamp.identifier != "flashlight.off.circle" else { return }
        lamp.tap()
        let off=expectation(for:NSPredicate(format:"identifier == %@","flashlight.off.circle"),evaluatedWith:lamp)
        wait(for:[off],timeout:10)
    }
    private func turn(_ orientation:UIDeviceOrientation) {
        XCUIDevice.shared.orientation=orientation
        let wide=orientation.isLandscape
        let turned=expectation(for:NSPredicate { _,_ in MainActor.assumeIsolated { let frame=XCUIApplication().frame; return (frame.width>frame.height)==wide } },evaluatedWith:nil)
        wait(for:[turned],timeout:15)
        _=app.buttons["Next month"].firstMatch.waitForExistence(timeout:10)
    }
}
