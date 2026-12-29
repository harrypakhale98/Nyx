import XCTest
// Xcode runs App Intents metadata extraction for the UI test bundle too.
import AppIntents

/// A link to Tonight (`nyx://tonight`: a widget, an essay, the Tonight control) never throws away a night
/// being written. It once rebuilt Tonight's stack under the draft, which closed the editor and lost the
/// photos, which are kept nowhere else (round 2, B-R1). `LinkedPages` is unit tested; this is the whole
/// path on screen, where UIKit and SwiftUI decide what a closing page takes with it.
///
/// The editor opens with one photo already in it (`-nyx-state photo`), since the system's picker is another
/// app's. An editor opened afresh would have that photo too, so the typed words are what tell this draft
/// from a new one, and the photo that nothing was dropped from it.
@MainActor
final class JournalDraftLinkUITests:XCTestCase {
    /// Names autocorrection leaves alone.
    private static let words="M31 M13 M42"
    private var app:XCUIApplication { XCUIApplication() }
    private var editor:XCUIElement { app.navigationBars["Record a night"] }
    private var notes:XCUIElement { app.textViews["Observation notes"].firstMatch }
    private var photo:XCUIElement { app.descendants(matching:.any)["Journal photo 1"].firstMatch }
    private var keepThisNight:XCUIElement { app.buttons["Keep this night"].firstMatch }
    /// iPhone's tabs are a tab bar's buttons; iPad's top tabs are buttons of their own.
    private var tonightTab:XCUIElement {
        UIDevice.current.userInterfaceIdiom == .pad ? app.buttons.matching(identifier:"Tonight").firstMatch : app.tabBars.buttons["Tonight"].firstMatch
    }

    override func setUp() async throws { continueAfterFailure=false }

    /// The draft opened from the Journal tab. Its tab turns to Tonight under it, seen once it is closed.
    func testADraftFromTheJournalSurvivesALinkToTonight() {
        launch("journal")
        XCTAssertTrue(app.navigationBars["Journal"].waitForExistence(timeout:20),"No Journal")
        app.navigationBars["Journal"].buttons["Record a night"].tap()
        writeTheDraft()
        openTonight()
        assertTheDraftIsWhole()
        discard()
        XCTAssertTrue(app.navigationBars["Tonight"].waitForExistence(timeout:10),"The link did not turn the window to Tonight, so this test proved nothing")
    }
    /// The draft opened from a park page that a link opened over the Journal tab: the page stays with it.
    func testADraftOverALinkedParkPageSurvivesALinkToTonight() {
        launch("journal",["-nyx-keep-night","-nyx-link","nyx://park/jotr"])
        XCTAssertTrue(app.navigationBars["Joshua Tree"].waitForExistence(timeout:20),"The link did not open the park")
        openKeepThisNight()
        writeTheDraft()
        openTonight()
        assertTheDraftIsWhole()
        discard()
        XCTAssertTrue(keepThisNight.waitForExistence(timeout:10),"The park page under the draft closed")
        app.navigationBars["Joshua Tree"].buttons["Close"].tap()
        XCTAssertTrue(app.navigationBars["Tonight"].waitForExistence(timeout:10),"The link did not turn the window to Tonight, so this test proved nothing")
    }
    /// The failing case itself: the draft opened from a park page pushed on the Tonight tab. The page stays
    /// with it; with the draft closed, the same link goes back to Tonight's first screen.
    func testADraftOverAPagePushedOnTonightSurvivesALinkToTonight() {
        launch("tonight",["-nyx-keep-night"])
        XCTAssertTrue(app.navigationBars["Tonight"].waitForExistence(timeout:20),"No Tonight")
        let row=app.buttons.matching(NSPredicate(format:"label CONTAINS %@",". Darkness score")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout:20),"No other place in reach on Tonight")
        scrollDown(to:row)
        row.tap()
        XCTAssertTrue(keepThisNight.waitForExistence(timeout:10),"The row did not open a park page")
        openKeepThisNight()
        writeTheDraft()
        openTonight()
        assertTheDraftIsWhole()
        discard()
        XCTAssertTrue(keepThisNight.waitForExistence(timeout:10),"The park page under the draft closed")
        openTonight()
        XCTAssertTrue(keepThisNight.waitForNonExistence(timeout:10),"With no draft over it, the link did not go back to Tonight, so this test proved nothing")
        XCTAssertTrue(app.navigationBars["Tonight"].waitForExistence(timeout:10),"Not on Tonight's first screen")
    }

    /// With no draft, a link to a park's calendar closes the park page a link opened, as Tonight's does: the
    /// month once turned unseen behind it.
    func testACalendarLinkIsSeenOverALinkedParkPage() {
        launch("tonight",["-nyx-link","nyx://park/deva"])
        XCTAssertTrue(app.navigationBars["Death Valley"].waitForExistence(timeout:20),"The link did not open the park")
        openLink("nyx://calendar/jotr?month=2027-01")
        XCTAssertTrue(app.navigationBars["Death Valley"].waitForNonExistence(timeout:10),"The park page still covers Plan's calendar")
        XCTAssertTrue(app.navigationBars["Plan"].waitForExistence(timeout:10),"The link did not turn the window to Plan")
    }
    /// And over Plan's own night sheet, which would hide the month the link turns to.
    func testACalendarLinkClosesPlansNightSheet() {
        launch("plan",["-nyx-night-sheet"])
        // The sheet by its own bar: on a wide iPad the breakdown beside the month has an "Open this night" too, and it stays.
        let night=app.navigationBars["Score breakdown"]
        XCTAssertTrue(night.waitForExistence(timeout:20),"Plan's night sheet did not open")
        openLink("nyx://calendar/deva?month=2027-01")
        XCTAssertTrue(night.waitForNonExistence(timeout:10),"The night sheet still covers Plan's calendar")
        XCTAssertTrue(app.navigationBars["Plan"].isHittable,"Plan is not in front")
        XCTAssertTrue(app.staticTexts["January 2027"].waitForExistence(timeout:5),"Plan is not on the month the link names")
    }

    /// And over a page pushed inside Plan, which the tab alone would leave in front of the month.
    func testACalendarLinkReturnsPlanToItsMonth() {
        launch("plan")
        let six=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","The next six months")).firstMatch
        XCTAssertTrue(six.waitForExistence(timeout:20),"Plan does not offer the next six months")
        for _ in 0..<4 where !six.isHittable { app.swipeUp() }
        six.tap()
        XCTAssertTrue(app.navigationBars["Plan"].waitForNonExistence(timeout:10),"The six-month page did not open")
        // From another tab, as a link mostly arrives.
        tonightTab.tap()
        XCTAssertTrue(app.navigationBars["Tonight"].waitForExistence(timeout:10),"Not on Tonight")
        openLink("nyx://calendar/deva?month=2027-01")
        XCTAssertTrue(app.navigationBars["Plan"].waitForExistence(timeout:10),"The six-month page still covers Plan's calendar")
        XCTAssertTrue(app.staticTexts["January 2027"].waitForExistence(timeout:5),"Plan is not on the month the link names")
    }

    /// A park opened from Tonight's list, left for another tab: a link to Tonight still returns to its first screen.
    func testATonightLinkFromAnotherTabLeavesTheParkTonightHadOpen() {
        launch("tonight")
        let rows=app.buttons.matching(NSPredicate(format:"label MATCHES %@",".*[0-9]+, (Pristine|Excellent|Good|Fair|Poor).*"))
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout:30),"No park on Tonight")
        // Scrolled first, whatever the day puts above the list, so the tab bar is always minimised (`RootView`'s
        // `.onScrollDown`) when Plan is reached.
        app.coordinate(withNormalizedOffset:CGVector(dx:0.96,dy:0.7)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.96,dy:0.4)),withVelocity:.default,thenHoldForDuration:0.2)
        let row=rows.allElementsBoundByIndex.first { $0.isHittable } ?? rows.firstMatch
        scrollDown(to:row)
        row.tap()
        XCTAssertTrue(app.navigationBars["Tonight"].waitForNonExistence(timeout:10),"The row did not open a park page")
        // On iPhone a park page has no tab bar, so another link is how a person leaves it open for another tab.
        openLink("nyx://calendar/deva?month=2027-01")
        XCTAssertTrue(app.navigationBars["Plan"].waitForExistence(timeout:10),"Not on Plan")
        // The minimised bar shows only Plan's tab, at the window's bottom leading corner; a tap on it opens the bar,
        // as a person does. iOS 26.0 reports it as the tab bar's button; 27.3 leaves it out of the tree, so it is
        // tapped where it is drawn (a 48-point button, 28 points in, 28 above the window's bottom).
        if !tonightTab.waitForExistence(timeout:3) {
            let collapsed=app.tabBars.buttons["Plan"].firstMatch
            if collapsed.exists { collapsed.tap() } else {
                let window=app.windows.firstMatch.frame
                app.coordinate(withNormalizedOffset:.zero).withOffset(CGVector(dx:window.minX+52,dy:window.maxY-52)).tap()
            }
        }
        XCTAssertTrue(tonightTab.waitForExistence(timeout:10),"The minimised tab bar did not open")
        tonightTab.tap()
        XCTAssertTrue(app.navigationBars["Plan"].waitForNonExistence(timeout:10),"Still on Plan")
        XCTAssertFalse(app.navigationBars["Tonight"].waitForExistence(timeout:2),"The first link closed the park page, so this test proves nothing")
        openLink("nyx://calendar/deva?month=2027-01")
        XCTAssertTrue(app.navigationBars["Plan"].waitForExistence(timeout:10),"Not on Plan again")
        openTonight()
        XCTAssertTrue(app.navigationBars["Tonight"].waitForExistence(timeout:10),"The park page still covers Tonight")
    }

    /// A draft over a park page pushed from Best nights keeps its words, its photo and that page, though the link
    /// asks Plan for another of its modes. The month is there when the page is left.
    func testADraftOverAPageFromBestNightsSurvivesACalendarLink() {
        launch("best",["-nyx-keep-night"])
        let row=app.buttons.matching(NSPredicate(format:"label MATCHES %@",".*[0-9]+, (Pristine|Excellent|Good|Fair|Poor).*")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout:30),"No best night in reach")
        scrollDown(to:row)
        row.tap()
        XCTAssertTrue(keepThisNight.waitForExistence(timeout:10),"The row did not open a park page")
        openKeepThisNight()
        writeTheDraft()
        openLink("nyx://calendar/deva?month=2027-01")
        assertTheDraftIsWhole()
        discard()
        XCTAssertTrue(keepThisNight.waitForExistence(timeout:10),"The park page under the draft closed")
        // Back, by the edge, as the two systems' bars give their back buttons to a test differently.
        app.coordinate(withNormalizedOffset:CGVector(dx:0.002,dy:0.5)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.95,dy:0.5)))
        XCTAssertTrue(app.navigationBars["Plan"].waitForExistence(timeout:10),"Not back on Plan")
        XCTAssertTrue(app.staticTexts["January 2027"].waitForExistence(timeout:10),"Plan did not turn to the month the link named")
    }
    /// Settings holds nothing to lose, so a link from outside Nyx is not hidden behind it.
    func testACalendarLinkClosesSettings() {
        launch("tonight")
        let settings=app.navigationBars["Tonight"].buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout:20),"No Settings button")
        settings.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout:10),"Settings did not open")
        openLink("nyx://calendar/deva?month=2027-01")
        XCTAssertTrue(app.navigationBars["Settings"].waitForNonExistence(timeout:10),"Settings still covers Plan's calendar")
        XCTAssertTrue(app.staticTexts["January 2027"].waitForExistence(timeout:10),"Plan is not on the month the link names")
    }

    /// A link to a month that comes while the starting point is being chosen over Best nights is followed as
    /// soon as the picker closes, not when Plan is next opened.
    func testACalendarLinkIsFollowedWhenTheStartingPointPickerCloses() {
        launch("best")
        let from=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","From Joshua Tree")).firstMatch
        XCTAssertTrue(from.waitForExistence(timeout:30),"Best nights does not say where it starts from")
        scrollDown(to:from)
        from.tap()
        let picker=app.navigationBars["Starting point"]
        XCTAssertTrue(picker.waitForExistence(timeout:10),"The picker did not open")
        openLink("nyx://calendar/deva?month=2027-01")
        XCTAssertTrue(picker.exists,"The link closed the picker")
        picker.buttons.firstMatch.tap()
        XCTAssertTrue(picker.waitForNonExistence(timeout:10),"The picker did not close")
        XCTAssertTrue(app.staticTexts["January 2027"].waitForExistence(timeout:10),"Plan did not turn to the month the link named")
    }
    /// And while a night is being written from ⌘N over Plan.
    func testACalendarLinkIsFollowedWhenACommandNEntryCloses() {
        launch("best")
        XCTAssertTrue(app.navigationBars["Plan"].waitForExistence(timeout:20),"No Plan")
        app.connectKeyboard()
        app.typeKey("n",modifierFlags:.command)
        writeTheDraft()
        openLink("nyx://calendar/deva?month=2027-01")
        assertTheDraftIsWhole()
        discard()
        XCTAssertTrue(app.staticTexts["January 2027"].waitForExistence(timeout:10),"Plan did not turn to the month the link named")
    }

    /// A journal file opened from Files while a draft stands over a linked park page: the draft stays, and once it
    /// closes the page under it gives way, so the Journal's answer is seen (B4-11).
    func testAJournalFileBehindADraftIsAnsweredOnceItCloses() {
        launch("journal",["-nyx-keep-night","-nyx-links","nyx://park/jotr above wait "+Self.noFile])
        XCTAssertTrue(app.navigationBars["Joshua Tree"].waitForExistence(timeout:20),"The link did not open the park")
        openKeepThisNight()
        writeTheDraft()
        XCTAssertFalse(app.alerts["Journal import"].waitForExistence(timeout:8),"The Journal answered over a draft")
        assertTheDraftIsWhole()
        discard()
        XCTAssertTrue(app.alerts["Journal import"].waitForExistence(timeout:15),"The file waits unseen behind the park page")
    }
    /// And behind what Plan's night sheet opened: the explainer "I'm going" shows before iOS is asked.
    func testAJournalFileBehindWhatTheNightSheetOpenedIsAnsweredOnceItCloses() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone,"On a wide iPad the breakdown stands beside the month")
        launch("plan",["-nyx-night-sheet","-nyx-unasked","-goingRemindersOffered","NO","-notificationsEnabled","NO","-nyx-links","above wait "+Self.noFile])
        let going=app.switches.matching(NSPredicate(format:"label BEGINSWITH %@","I'm going to")).firstMatch
        XCTAssertTrue(app.navigationBars["Score breakdown"].waitForExistence(timeout:20),"Plan's night sheet did not open")
        XCTAssertTrue(going.waitForExistence(timeout:10),"The night sheet does not offer I'm going")
        scrollDown(to:going)
        // Kept by an earlier run: let go first, so that the tap asks.
        if going.value as? String == "1" { going.tap() }
        going.tap()
        let explainer=app.staticTexts["Know if this night changes"].firstMatch
        XCTAssertTrue(explainer.waitForExistence(timeout:10),"The explainer did not open")
        XCTAssertFalse(app.alerts["Journal import"].waitForExistence(timeout:8),"The Journal answered over the explainer")
        // The night sheet behind has a Close too: the explainer's is the one that can be tapped.
        let close=app.buttons.matching(identifier:"Close").allElementsBoundByIndex.first { $0.isHittable }
        XCTAssertNotNil(close,"The file closed the explainer")
        close?.tap()
        XCTAssertTrue(app.alerts["Journal import"].waitForExistence(timeout:15),"The file waits unseen behind the night sheet")
    }
    /// A file that is not there, so the Journal says it could not be read.
    private static let noFile="file:///private/tmp/nyx-not-there.nyxjournal"

    // MARK: Steps

    private func launch(_ screen:String,_ extra:[String]=[]) {
        let app=app
        app.launchArguments=["-nyx-red-off","-nyx-screen",screen,"-nyx-state","photo","-nyx-reduce-motion"]+extra
        app.launch()
    }
    private func openKeepThisNight() {
        XCTAssertTrue(keepThisNight.waitForExistence(timeout:20),"The park page does not offer Keep this night")
        scrollDown(to:keepThisNight)
        keepThisNight.tap()
    }
    private func writeTheDraft() {
        XCTAssertTrue(editor.waitForExistence(timeout:10),"No editor")
        bring(photo,below:true,"The editor opened without its photo (`-nyx-state photo`)")
        bring(notes,below:false,"No notes field")
        notes.tap()
        notes.typeText(Self.words)
        XCTAssertTrue(written,"The words were not typed: \(String(describing:notes.value))")
    }
    private func assertTheDraftIsWhole() {
        XCTAssertTrue(editor.exists,"The link closed the draft")
        bring(notes,below:false,"The draft lost its notes field")
        XCTAssertTrue(written,"The draft lost its words: \(String(describing:notes.value))")
        bring(photo,below:true,"The draft lost its photo")
    }
    private var written:Bool { (notes.value as? String)?.contains(Self.words) == true }
    /// Closes the draft as a person does, which also lets go of the words kept for the next new night.
    private func discard() {
        editor.buttons["Cancel"].tap()
        let discard=app.buttons["Discard"].firstMatch
        XCTAssertTrue(discard.waitForExistence(timeout:5),"Cancel did not ask before throwing the words away")
        discard.tap()
        XCTAssertTrue(editor.waitForNonExistence(timeout:10),"The draft did not close")
    }
    /// Opens the link as another app would (`onOpenURL`). iOS may ask "Open in Nyx?" first; the app is in
    /// front again, with the link handed over, once that is answered. (`XCUIApplication.open` relaunches
    /// the app, which would end the draft itself.)
    private func openTonight() { openLink("nyx://tonight") }
    private func openLink(_ link:String) {
        guard let url=URL(string:link) else { return XCTFail("No link") }
        XCUIDevice.shared.system.open(url)
        let open=XCUIApplication(bundleIdentifier:"com.apple.springboard").buttons["Open"].firstMatch
        if open.waitForExistence(timeout:5) {
            open.tap()
            XCTAssertTrue(open.waitForNonExistence(timeout:10),"\"Open in Nyx?\" did not close")
        }
        XCTAssertTrue(app.wait(for:.runningForeground,timeout:10),"Nyx did not come back to the front")
    }
    /// Scrolls the editor until a row is in the tree: a form drops the rows out of sight. Drags run in the
    /// form's margin, above the keyboard, clear of the notes field, which scrolls within itself.
    private func bring(_ element:XCUIElement,below:Bool,_ missing:String,file:StaticString=#filePath,line:UInt=#line) {
        let bar=editor.frame, origin=app.coordinate(withNormalizedOffset:.zero)
        let high=origin.withOffset(CGVector(dx:bar.maxX-6,dy:bar.maxY+50)), low=origin.withOffset(CGVector(dx:bar.maxX-6,dy:bar.maxY+230))
        for _ in 0..<8 where !element.isHittable {
            (below ? low : high).press(forDuration:0.05,thenDragTo:below ? high : low,withVelocity:.default,thenHoldForDuration:0.2)
        }
        XCTAssertTrue(element.waitForExistence(timeout:5),missing,file:file,line:line)
    }
    /// Scrolls the page down, a third of the window at a time so nothing is passed over, until `element` can
    /// be tapped. By the page's edge, clear of the Moon and the dial, which take a finger themselves. A page in a
    /// sheet of its own size (iPad) is dragged inside the sheet, found by its bar: past its edge a drag moves nothing.
    private func scrollDown(to element:XCUIElement) {
        let window=app.windows.firstMatch.frame, origin=app.coordinate(withNormalizedOffset:.zero)
        var low=app.coordinate(withNormalizedOffset:CGVector(dx:0.96,dy:0.7)), high=app.coordinate(withNormalizedOffset:CGVector(dx:0.96,dy:0.4))
        if let sheet=app.navigationBars.allElementsBoundByIndex.map(\.frame).first(where:{ $0.minX>window.minX+40 && $0.maxX<window.maxX-40 }) {
            low=origin.withOffset(CGVector(dx:sheet.maxX-14,dy:sheet.maxY+400)); high=origin.withOffset(CGVector(dx:sheet.maxX-14,dy:sheet.maxY+130))
        }
        for _ in 0..<15 where !element.isHittable { low.press(forDuration:0.05,thenDragTo:high,withVelocity:.default,thenHoldForDuration:0.2) }
        XCTAssertTrue(element.isHittable,"\(element) is out of reach")
    }
}
