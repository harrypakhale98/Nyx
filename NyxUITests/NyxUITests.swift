import XCTest
// Xcode runs App Intents metadata extraction for the UI test bundle too.
import AppIntents

/// Native XCTest is required for UI automation; unit tests remain Swift Testing.
@MainActor
final class NyxUITests:XCTestCase {
    private func offlineApp()->XCUIApplication {
        let app=XCUIApplication()
        app.launchArguments=["-nyx-red-off","-nyx-screen","tonight","-nyx-state","no-forecast","-nyx-reduce-motion"]
        return app
    }
    func testOfflineTabNavigation() {
        continueAfterFailure=false
        let app=offlineApp()
        app.launch()
        XCTAssertTrue(app.navigationBars["Tonight"].waitForExistence(timeout:15))
        for title in ["Parks","Plan","Journal","Tonight"] {
            // iPhone: the tab bar. iPad: the same tabs at the top of the window (or in its sidebar).
            let inBar=app.tabBars.buttons[title]
            let button=inBar.exists ? inBar : app.buttons.matching(identifier:title).firstMatch
            XCTAssertTrue(button.exists,"Missing tab: \(title)")
            button.tap()
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout:10),"Missing screen: \(title)")
        }
    }
    /// A hardware keyboard: ⌘2 opens Parks, on every device.
    func testKeyboardCommands() throws {
        continueAfterFailure=false
        let app=offlineApp()
        app.launch()
        XCTAssertTrue(app.navigationBars["Tonight"].waitForExistence(timeout:15))
        app.connectKeyboard()
        app.typeKey("2",modifierFlags:.command)
        XCTAssertTrue(app.navigationBars["Parks"].waitForExistence(timeout:10),"⌘2 did not open Parks")
    }
    /// On iPad, where Parks shows the park beside the list: ⌘→ moves its river to the next night, ⌘F
    /// focuses search, ⌘N records a night and ⌘, opens Settings. Reported as skipped on iPhone, never passed.
    func testKeyboardCommandsOnIPad() throws {
        guard UIDevice.current.userInterfaceIdiom == .pad else { throw XCTSkip("The park beside the list is iPad's") }
        continueAfterFailure=false
        let app=offlineApp()
        app.launch()
        XCTAssertTrue(app.navigationBars["Tonight"].waitForExistence(timeout:15))
        app.connectKeyboard()
        app.typeKey("2",modifierFlags:.command)
        XCTAssertTrue(app.navigationBars["Parks"].waitForExistence(timeout:10),"⌘2 did not open Parks")
        let river=app.descendants(matching:.any)["Thirty-night darkness timeline"].firstMatch
        XCTAssertTrue(river.waitForExistence(timeout:15),"No park beside the list")
        let before=river.value as? String
        app.typeKey(.rightArrow,modifierFlags:.command)
        let moved=NSPredicate { _,_ in (river.value as? String) != before }
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:moved,object:nil)],timeout:5),.completed,"⌘→ did not move to the next night")
        app.typeKey("f",modifierFlags:.command)
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout:5))
        XCTAssertTrue(app.keyboards.firstMatch.exists || (app.searchFields.firstMatch.value(forKey:"hasKeyboardFocus") as? Bool ?? false),"⌘F did not focus search")
        // ⌘N records a night (not the system's New Window, which Nyx keeps on ⌘⇧N); ⌘, opens Settings.
        app.typeKey(XCUIKeyboardKey.escape.rawValue,modifierFlags:[])
        let parksBars=app.navigationBars.matching(identifier:"Parks").count
        app.typeKey("n",modifierFlags:.command)
        let editor=app.navigationBars["Record a night"]
        XCTAssertTrue(editor.waitForExistence(timeout:5),"⌘N did not open Record a night")
        // A new window would open on Tonight beside this one.
        XCTAssertFalse(app.navigationBars["Tonight"].exists,"⌘N opened a window")
        XCTAssertEqual(app.navigationBars.matching(identifier:"Parks").count,parksBars)
        editor.buttons["Cancel"].tap()
        XCTAssertTrue(editor.waitForNonExistence(timeout:5))
        app.typeKey(",",modifierFlags:.command)
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout:5),"⌘, did not open Settings")
    }
    /// The Sky glow comparison: the segments read "Here · Class 2" and "City · Class 8" for VoiceOver as
    /// on screen (the bridge to the segmented control ignores per-segment accessibility labels, so the
    /// figure's own label carries "estimated"). Choosing the city's sky selects that segment.
    func testCityLightSegmentsSpeakAsShown() {
        continueAfterFailure=false
        let app=XCUIApplication()
        app.launchArguments=["-nyx-red-off","-nyx-screen","light","-nyx-park","deva","-nyx-state","offline","-nyx-reduce-motion"]
        app.launch()
        let picker=app.segmentedControls.firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout:15),"No segmented control on the Sky glow panel")
        let labels=picker.buttons.allElementsBoundByIndex.map(\.label)
        XCTAssertEqual(labels.count,2,"Segments: \(labels)")
        XCTAssertTrue(labels.first?.hasPrefix("Here · Class ") == true,"Segments: \(labels)")
        XCTAssertEqual(labels.last,"City · Class 8","Segments: \(labels)")
        let figure=app.images.matching(NSPredicate(format:"label BEGINSWITH 'Illustration: this park'")).firstMatch
        XCTAssertTrue(figure.exists,"The figure does not name the park's estimated class")
        XCTAssertTrue(figure.label.contains("estimated Class"),figure.label)
        let city=picker.buttons["City · Class 8"]
        city.tap()
        XCTAssertTrue(city.isSelected,"The city's segment is not selected after a tap")
    }
    /// At accessibility text sizes Parks searches from a field in the page (the bar's field draws
    /// nothing at AX5 on iOS 27). Typing in it narrows the list.
    func testAccessibilitySizeSearch() {
        continueAfterFailure=false
        let app=XCUIApplication()
        app.launchArguments=["-nyx-red-off","-nyx-screen","parks","-nyx-state","offline","-nyx-reduce-motion","-nyx-ax5"]
        app.launch()
        let field=app.textFields["Search parks"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout:15),"No search field at AX5")
        field.tap()
        field.typeText("Zion")
        let gone=NSPredicate { _,_ in !app.staticTexts["Acadia"].exists }
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:gone,object:nil)],timeout:5),.completed,"Search did not narrow the list")
        XCTAssertTrue(app.descendants(matching:.any).matching(NSPredicate(format:"label BEGINSWITH 'Zion'")).firstMatch.exists,"Zion is not in the results")
    }
    /// Activating the river the way VoiceOver, Voice Control ("Tap River") and Switch Control
    /// do (`accessibilityActivate`, through a DEBUG button, since XCTest's `tap()` is a real touch)
    /// keeps the chosen night. A real touch at the far end still moves it, so the check can fail.
    func testRiverActivationKeepsTheNight() {
        continueAfterFailure=false
        let app=XCUIApplication()
        app.launchArguments=["-nyx-red-off","-nyx-screen","river","-nyx-state","offline","-nyx-reduce-motion","-nyx-activate-river"]
        app.launch()
        let river=app.descendants(matching:.any)["Thirty-night darkness timeline"].firstMatch
        XCTAssertTrue(river.waitForExistence(timeout:20),"No river")
        let before=river.value as? String
        XCTAssertNotNil(before)
        let activate=app.buttons["Activate the river"].firstMatch
        XCTAssertTrue(activate.waitForExistence(timeout:5))
        activate.tap()
        sleep(1)
        XCTAssertEqual(river.value as? String,before,"Activating the river changed the night")
        river.coordinate(withNormalizedOffset:CGVector(dx:0.97,dy:0.5)).tap()
        let moved=NSPredicate { _,_ in (river.value as? String) != before }
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:moved,object:nil)],timeout:5),.completed,"A touch did not move the river")
    }
    /// The month follows the finger: a swipe pages to the next month and back, the arrows slide the
    /// same pager, the page in view is the one VoiceOver finds (only the current month is in the
    /// tree, and its nights are on screen), and the long-press peek opens on the visible page.
    func testMonthFollowsTheFinger() {
        continueAfterFailure=false
        let app=XCUIApplication()
        // A fixed evening early in a month: on a real date after the 28th's week, that week has folded
        // away as past and the night this test reads for tonight's month is not on the page.
        app.launchArguments=["-nyx-red-off","-nyx-screen","plan","-nyx-state","no-forecast","-nyx-date","2026-11-10"]
        app.launch()
        let next=app.buttons["Next month"].firstMatch
        XCTAssertTrue(next.waitForExistence(timeout:20),"No month bar")
        let header=app.staticTexts.matching(NSPredicate(format:"label MATCHES %@","^[A-Z][a-z]+ [0-9]{4}$")).firstMatch
        XCTAssertTrue(header.waitForExistence(timeout:5))
        func month()->String { header.label }
        let tonightsMonth=month()
        /// A night that stands for the page: the 15th, or the 28th in tonight's month, whose past weeks fold away.
        func day(_ title:String)->String { title == tonightsMonth ? " 28" : " 15" }
        /// The top of the floating tab bar, less a margin, where the bar stands at the foot of the window
        /// (on iPad it sits at the top or gives way to a sidebar, and nothing at the foot covers a night).
        func clearBelow()->CGFloat? {
            let bar=app.tabBars.firstMatch
            guard bar.exists, bar.frame.minY>app.frame.midY else { return nil }
            return bar.frame.minY-16
        }
        /// Scrolls a night out from under the tab bar, so a finger meant for it does not land on a tab.
        /// Which week sits at the foot depends on the date, so this runs whatever the month.
        func reveal(_ element:XCUIElement) {
            guard let limit=clearBelow(), element.frame.maxY>limit else { return }
            let origin=app.coordinate(withNormalizedOffset:.zero)
            let from=origin.withOffset(CGVector(dx:app.frame.midX,dy:limit-8))
            let to=origin.withOffset(CGVector(dx:app.frame.midX,dy:limit-8-(element.frame.maxY-limit)-24))
            from.press(forDuration:0.05,thenDragTo:to,withVelocity:.slow,thenHoldForDuration:0.3)
            sleep(1)
        }
        /// The visible page's nights: a night of the month named by the header is on screen.
        func pageMatches(_ title:String,file:StaticString=#filePath,line:UInt=#line) {
            let short=String(title.prefix(3))
            let night=app.buttons.matching(NSPredicate(format:"label CONTAINS %@",short+day(title))).firstMatch
            XCTAssertTrue(night.waitForExistence(timeout:5),"No night of \(title) in the tree",file:file,line:line)
            reveal(night)
            XCTAssertTrue(night.isHittable,"\(title)'s nights are not on screen",file:file,line:line)
            XCTAssertEqual(app.buttons.matching(NSPredicate(format:"label CONTAINS %@",day(title)+".")).count,1,"More than one month in the tree",file:file,line:line)
        }
        func waitChange(from old:String,file:StaticString=#filePath,line:UInt=#line)->String {
            let changed=NSPredicate { _,_ in header.label != old }
            XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:changed,object:nil)],timeout:5),.completed,"The month did not change",file:file,line:line)
            sleep(1)
            return month()
        }
        /// A quick horizontal drag across the month's middle row, most of the month's width. The month bar's
        /// arrows mark the month's column: on a wide iPad the column is centred and the night's breakdown
        /// stands beside it in an inspector, so a drag across the window's width would start in the inspector.
        func drag(left:Bool) {
            let row=app.buttons.matching(NSPredicate(format:"label CONTAINS %@",day(month()))).firstMatch
            reveal(row)
            let column=app.buttons["Previous month"].firstMatch.frame.union(next.frame)
            let y=min(row.frame.midY,clearBelow() ?? .infinity)/app.frame.height
            func x(_ share:Double)->Double { (column.minX+column.width*share)/app.frame.width }
            let from=app.coordinate(withNormalizedOffset:CGVector(dx:x(left ? 0.85 : 0.15),dy:y))
            from.press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:x(left ? 0.15 : 0.85),dy:y)),withVelocity:.fast,thenHoldForDuration:0)
        }
        let first=month()
        pageMatches(first)
        drag(left:true)
        let second=waitChange(from:first)
        pageMatches(second)
        drag(left:true)
        let third=waitChange(from:second)
        XCTAssertNotEqual(third,first)
        pageMatches(third)
        drag(left:false)
        XCTAssertEqual(waitChange(from:third),second,"Swiping back did not return to the month before")
        pageMatches(second)
        app.buttons["Previous month"].firstMatch.tap()
        XCTAssertEqual(waitChange(from:second),first,"The arrow did not return to the first month")
        pageMatches(first)
        // The peek on the visible page.
        let night=app.buttons.matching(NSPredicate(format:"label CONTAINS %@",String(first.prefix(3))+" 28")).firstMatch
        XCTAssertTrue(night.waitForExistence(timeout:5))
        reveal(night)
        night.press(forDuration:1.2)
        XCTAssertTrue(app.buttons["Why this score"].waitForExistence(timeout:5),"No peek on the visible month")
    }
    /// A night that has begun offers "Record this night" in its menu, which opens the journal's
    /// editor for it (on iPad the same night can be dragged onto the Journal); a night still
    /// ahead does not, since a journal keeps nights that happened.
    func testRecordThisNightFromTheMonth() {
        continueAfterFailure=false
        let app=XCUIApplication()
        app.launchArguments=["-nyx-red-off","-nyx-screen","plan","-nyx-state","no-forecast","-nyx-reduce-motion"]
        app.launch()
        let tonight=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","Tonight, ")).firstMatch
        XCTAssertTrue(tonight.waitForExistence(timeout:20),"No tonight in the month")
        tonight.press(forDuration:1.2)
        let record=app.buttons["Record this night"].firstMatch
        XCTAssertTrue(record.waitForExistence(timeout:5),"Tonight's menu has no Record this night")
        record.tap()
        XCTAssertTrue(app.navigationBars["Record a night"].waitForExistence(timeout:10),"Record this night did not open the editor")
        app.navigationBars["Record a night"].buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["Record a night"].waitForNonExistence(timeout:10))
        // Tomorrow, still ahead: its menu has no Record this night.
        let tomorrow=app.buttons.matching(NSPredicate(format:"label CONTAINS %@ AND NOT (label BEGINSWITH %@)","No cloud forecast yet","Tonight")).firstMatch
        if tomorrow.waitForExistence(timeout:5) {
            tomorrow.press(forDuration:1.2)
            XCTAssertTrue(app.buttons["Why this score"].waitForExistence(timeout:5),"No menu on a night ahead")
            XCTAssertFalse(app.buttons["Record this night"].exists,"A night still ahead offers Record this night")
        }
    }
    /// iPad: the park beside the list keeps its bar (Save, Share), as it does in its own window
    /// or a sheet. The breakdown's inspector once took the page's bar items into its own column.
    func testParkBesideTheListHasItsBar() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad,"iPad only")
        continueAfterFailure=false
        let app=XCUIApplication()
        app.launchArguments=["-nyx-red-off","-nyx-screen","parks","-nyx-state","no-forecast","-nyx-reduce-motion"]
        app.launch()
        // The list stands beside the park from 860 points (`ParksTab.split`): an iPad mini in portrait pushes it.
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout:20))
        try XCTSkipIf(app.windows.firstMatch.frame.width<860,"The list is not beside the park in a window this narrow")
        let river=app.descendants(matching:.any)["Thirty-night darkness timeline"].firstMatch
        XCTAssertTrue(river.waitForExistence(timeout:20),"No park beside the list")
        let save=app.buttons.matching(NSPredicate(format:"label IN %@",["Save park","Remove from saved places"])).firstMatch
        XCTAssertTrue(save.waitForExistence(timeout:5),"No Save in the park's bar")
        XCTAssertGreaterThan(save.frame.minX,app.searchFields.firstMatch.frame.maxX,"Save is not over the park")
        XCTAssertTrue(save.isHittable,"Save is not reachable")
    }
    /// iPad: a search typed in Parks survives a rotation, which on iPad mini trades the stack for
    /// the list beside the park (two lists, one search). Where both orientations show the list beside
    /// the park (13-inch), one list carries it and the test reports itself skipped once it has run.
    func testParksSearchSurvivesRotation() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad,"iPad only")
        continueAfterFailure=false
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }
        let app=XCUIApplication()
        app.launchArguments=["-nyx-red-off","-nyx-screen","parks","-nyx-state","no-forecast","-nyx-reduce-motion"]
        app.launch()
        let field=app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout:20),"No search in Parks")
        let splitBefore=parkBesideTheList(app)
        field.tap()
        field.typeText("Zion")
        XCTAssertTrue(app.staticTexts["Zion"].waitForExistence(timeout:5),"The search found nothing")
        XCUIDevice.shared.orientation = .landscapeLeft
        let kept=NSPredicate { _,_ in (app.searchFields.firstMatch.value as? String) == "Zion" }
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:kept,object:nil)],timeout:10),.completed,"The search was lost in the turn")
        try XCTSkipIf(splitBefore == parkBesideTheList(app),"Both orientations show the same Parks layout on this iPad")
    }
    /// iPad: the Parks list keeps its place in a rotation that trades the stack for the list beside
    /// the park (iPad mini): the row at its top stays in view. Skipped once run where nothing is traded.
    func testParksListKeepsItsPlaceInATurn() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad,"iPad only")
        continueAfterFailure=false
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = .portrait }
        let app=XCUIApplication()
        app.launchArguments=["-nyx-red-off","-nyx-screen","parks","-nyx-state","no-forecast","-nyx-reduce-motion"]
        app.launch()
        let field=app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout:20),"No search in Parks")
        let splitBefore=parkBesideTheList(app)
        // A few screens down the list, whatever its sort.
        let rows=app.buttons.matching(NSPredicate(format:"label CONTAINS %@","Darkness score"))
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout:10),"No parks in the list")
        let firstLabel=rows.firstMatch.label
        // Short drags up the list (below its search field), too quick to lift a row for drag and drop.
        let origin=app.coordinate(withNormalizedOffset:.zero)
        let from=origin.withOffset(CGVector(dx:field.frame.midX,dy:app.frame.height*0.75)), to=origin.withOffset(CGVector(dx:field.frame.midX,dy:app.frame.height*0.35))
        for _ in 0..<4 { from.press(forDuration:0.05,thenDragTo:to,withVelocity:.fast,thenHoldForDuration:0.3) }
        // The row now at the top of the list's column.
        func flat(_ node:XCUIElementSnapshot)->[XCUIElementSnapshot] { [node]+node.children.flatMap(flat) }
        let below=field.frame.maxY+20, column=field.frame
        let top=flat(try app.snapshot()).filter { $0.elementType == .button && $0.label.contains("Darkness score") && $0.frame.minY>=below && $0.frame.minX>=column.minX-60 && $0.frame.maxX<=column.maxX+60 }.min { $0.frame.minY<$1.frame.minY }
        let label=try XCTUnwrap(top?.label,"No row in view after scrolling")
        XCTAssertNotEqual(label,firstLabel,"The list did not scroll")
        XCUIDevice.shared.orientation = .landscapeLeft
        let hittable=NSPredicate(format:"exists == true AND hittable == true")
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:hittable,object:app.buttons[label].firstMatch)],timeout:10),.completed,"The list lost its place in the turn (\(label))")
        try XCTSkipIf(splitBefore == parkBesideTheList(app),"Both orientations show the same Parks layout on this iPad")
    }
    /// Whether Parks shows a park beside its list (the park's river is on screen).
    private func parkBesideTheList(_ app:XCUIApplication)->Bool {
        app.descendants(matching:.any)["Thirty-night darkness timeline"].firstMatch.waitForExistence(timeout:5)
    }
    /// iPad: a night lifted from the month and held over the Journal's row in the sidebar opens
    /// the Journal, whose screen takes the drop ("Record a night" for that night). On iPhone a long
    /// press stays the night's menu alone.
    func testANightHeldOverTheJournalOpensIt() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad,"iPad only")
        continueAfterFailure=false
        // The last test's app closed first: turned while it is still in front, the device waits up to a minute
        // for that app to idle (once after a drop on the Journal). Closed again before the turn back.
        let app=XCUIApplication()
        app.terminate()
        // Landscape, where the sidebar stands beside the month rather than over it.
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { app.terminate(); XCUIDevice.shared.orientation = .portrait }
        app.launchArguments=["-nyx-red-off","-nyx-screen","plan","-nyx-state","no-forecast","-nyx-reduce-motion"]
        app.launch()
        let tonight=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","Tonight, ")).firstMatch
        XCTAssertTrue(tonight.waitForExistence(timeout:20),"No tonight in the month")
        let journal=app.descendants(matching:.any).matching(NSPredicate(format:"label == %@ AND elementType != %d","Journal",XCUIElement.ElementType.navigationBar.rawValue)).firstMatch
        let sidebar=app.buttons.matching(NSPredicate(format:"identifier ==[c] %@","ToggleSidebar")).firstMatch
        if sidebar.exists { sidebar.tap() }
        // The sidebar's Journal and tonight both within reach, rather than a fixed pause for the sidebar to open.
        let reachable=NSPredicate(format:"exists == true AND hittable == true")
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:reachable,object:journal)],timeout:10),.completed,"No Journal in the sidebar")
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:reachable,object:tonight)],timeout:10),.completed,"Tonight is covered")
        tonight.press(forDuration:1.0,thenDragTo:journal,withVelocity:.slow,thenHoldForDuration:3.0)
        XCTAssertTrue(app.navigationBars["Journal"].waitForExistence(timeout:20),"A night held over the Journal did not open it")
    }
    /// iPad: a park row lifted from Parks and held over Plan's row in the sidebar opens Plan, whose
    /// screen takes the drop (that park's month), as the Journal does for a night.
    /// On iPadOS 27.2 a tab item spring-loads with SwiftUI's default (`.automatic`) as well, so this
    /// passes with or without `springLoadingBehavior(.enabled)`: it guards the behavior people see, not
    /// the modifier, which stays for releases whose default differs (no iPadOS 26 runtime here to check).
    func testAParkHeldOverPlanOpensIt() throws { try parkHeld(over:"Plan") }
    private func parkHeld(over target:String) throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad,"iPad only")
        continueAfterFailure=false
        // Portrait: the tabs stand at the top of the window, the list beside the park below them.
        XCUIDevice.shared.orientation = .portrait
        let app=XCUIApplication()
        app.launchArguments=["-nyx-red-off","-nyx-screen","parks","-nyx-state","no-forecast","-nyx-reduce-motion"]
        app.launch()
        // Stacked (under 860 points, `ParksTab.split`: an iPad mini in portrait) the rows are navigation
        // links with the same menu and drag as the split's, but XCUITest's held press scrolls the list
        // instead of lifting one. That drag is left to a check on a device.
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout:20))
        try XCTSkipIf(app.windows.firstMatch.frame.width<860,"Stacked Parks rows are not lifted by XCUITest's press in a window this narrow")
        // Whichever park the Moon leaves in view: which one ranks first changes from night to night.
        let rows=app.buttons.matching(NSPredicate(format:"label CONTAINS %@",". Darkness score"))
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout:20),"No parks in the list")
        let plan=app.buttons.matching(identifier:target).firstMatch
        XCTAssertTrue(plan.waitForExistence(timeout:5),"No \(target) among the tabs")
        let row=try XCTUnwrap((0..<min(rows.count,10)).map { rows.element(boundBy:$0) }.first { $0.isHittable },"No park in view")
        // Held under a second and moved off briskly, as a person lifts a row: held still for 1.5 seconds and dragged
        // slowly, iOS 26 settles into the row's menu and the drag never lifts it (iOS 27 lifts it either way). A drag by
        // hand on iOS 26 (0.9 s, then about 900 points a second) lifts the row and opens Plan. Seen in the simulator, 2026-12-14.
        row.coordinate(withNormalizedOffset:CGVector(dx:0.25,dy:0.3)).press(forDuration:0.8,thenDragTo:plan.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5)),withVelocity:.default,thenHoldForDuration:3.0)
        XCTAssertTrue(app.navigationBars[target].waitForExistence(timeout:10),"A park held over \(target) did not open it")
    }
    /// Where Parks stacks its rows (every iPhone, an iPad window under 860 points), a tap in a row's blank
    /// middle, between the name and the score, opens the park as a tap on its name does.
    func testAStackedParkRowOpensFromItsBlankMiddle() throws {
        continueAfterFailure=false
        XCUIDevice.shared.orientation = .portrait
        let app=XCUIApplication()
        app.launchArguments=["-nyx-red-off","-nyx-screen","parks","-nyx-state","no-forecast","-nyx-reduce-motion"]
        app.launch()
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout:20))
        try XCTSkipIf(app.windows.firstMatch.frame.width>=860,"The list stands beside the park in a window this wide")
        // A row in view with a short name (whatever the sort), so the middle of the row is sky between the name and the score.
        let rows=app.buttons.matching(NSPredicate(format:"label CONTAINS %@",". Darkness score"))
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout:20),"No parks in the list")
        let row=try XCTUnwrap((0..<min(rows.count,10)).map { rows.element(boundBy:$0) }.first { $0.isHittable && ($0.label.components(separatedBy:". Darkness score").first?.count ?? 99)<=12 },"No short name in view")
        let frame=row.frame
        app.coordinate(withNormalizedOffset:.zero).withOffset(CGVector(dx:frame.midX,dy:frame.minY+24)).tap()
        XCTAssertTrue(app.descendants(matching:.any)["Thirty-night darkness timeline"].firstMatch.waitForExistence(timeout:10),"A tap between the name and the score did not open the park")
    }
    /// iPad: a saved spot deleted from its own window (`-nyx-seed-spot`, `-nyx-open-window`) closes that
    /// window, rather than leaving "This spot was deleted" behind, and the main window stays on screen.
    func testASpotDeletedInItsOwnWindowClosesIt() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad,"iPad only")
        continueAfterFailure=false
        let app=XCUIApplication()
        app.launchArguments=["-nyx-red-off","-nyx-screen","parks","-nyx-state","no-forecast","-nyx-reduce-motion","-nyx-seed-spot","-nyx-open-window","pin:00000000-0000-4000-8000-0000000000aa"]
        app.launch()
        let deletes=app.buttons.matching(identifier:"Delete spot")
        let delete=deletes.firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout:30),"The spot's window did not open")
        // The spot's panel opens the page's last chapter, far down its column.
        // Flicked by its edge, clear of the Moon, which takes a finger itself; back a little if it went past.
        let column=app.scrollViews.containing(.button,identifier:"Delete spot").firstMatch, origin=app.coordinate(withNormalizedOffset:.zero)
        for _ in 0..<40 where !delete.isHittable {
            let frame=column.frame, up=delete.frame.minY>frame.midY
            let low=origin.withOffset(CGVector(dx:frame.maxX-40,dy:frame.minY+frame.height*0.8)), high=origin.withOffset(CGVector(dx:frame.maxX-40,dy:frame.minY+frame.height*0.3))
            if up { low.press(forDuration:0.05,thenDragTo:high,withVelocity:.fast,thenHoldForDuration:0) }
            else { high.press(forDuration:0.05,thenDragTo:low,withVelocity:.slow,thenHoldForDuration:0.3) }
        }
        XCTAssertTrue(delete.isHittable,"Delete spot is out of reach")
        let panel=delete.frame
        delete.tap()
        // The confirmation's own Delete spot, beside the panel's.
        let confirmed=NSPredicate { _,_ in deletes.count>1 }
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:confirmed,object:nil)],timeout:5),.completed,"No confirmation")
        let confirm=try XCTUnwrap((0..<deletes.count).map { deletes.element(boundBy:$0) }.first { $0.frame != panel && $0.isHittable },"No confirmation button")
        confirm.tap()
        XCTAssertTrue(app.staticTexts["Your spot"].waitForNonExistence(timeout:10),"The spot's page stayed")
        // Nyx stays in front, on its main window: the Parks bar within reach, not only somewhere in the tree.
        // Whether `MainWindows.bringForward` or the system brought it there, a test cannot tell; the relaunch
        // below is what proves the spot's window was closed rather than left behind.
        let bar=app.navigationBars["Parks"]
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:NSPredicate(format:"exists == true AND hittable == true"),object:bar)],timeout:10),.completed,"The main window is not in front")
        XCTAssertEqual(app.state,.runningForeground,"Nyx left the screen")
        // The window is gone, not left behind: a relaunch restores the main window alone, never "This spot was deleted".
        sleep(2)
        app.terminate()
        app.launchArguments=["-nyx-red-off","-nyx-screen","parks","-nyx-state","no-forecast","-nyx-reduce-motion"]
        app.launch()
        XCTAssertTrue(app.navigationBars["Parks"].waitForExistence(timeout:20),"The main window did not come back")
        XCTAssertFalse(app.staticTexts["This spot was deleted"].waitForExistence(timeout:8),"The deleted spot's window came back")
    }
    /// iPad: a relaunch that restores a park's window alone (it covered the main one) leaves the main window
    /// unconnected; "Show Main Window" brings that window's own session back (`MainWindows.bringForward`).
    func testShowMainWindowAfterARelaunch() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad,"iPad only")
        continueAfterFailure=false
        XCUIDevice.shared.orientation = .portrait
        let app=XCUIApplication()
        app.launchArguments=["-nyx-red-off","-nyx-screen","parks","-nyx-state","no-forecast","-nyx-reduce-motion","-nyx-open-window","deva"]
        app.launch()
        let show=app.buttons["Show Main Window"]
        XCTAssertTrue(show.waitForExistence(timeout:30),"The park's window did not open")
        // To the Home Screen and back, so the system keeps the windows as they stand before the app ends.
        sleep(2)
        XCUIDevice.shared.press(.home)
        sleep(3)
        app.terminate()
        app.launchArguments=["-nyx-red-off","-nyx-screen","parks","-nyx-state","no-forecast","-nyx-reduce-motion"]
        app.launch()
        XCTAssertTrue(show.waitForExistence(timeout:30),"The park's window did not come back")
        let bar=app.navigationBars["Parks"]
        XCTAssertFalse(bar.waitForExistence(timeout:5),"The main window came back with the park's")
        show.tap()
        let reachable=NSPredicate(format:"exists == true AND hittable == true")
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:reachable,object:bar)],timeout:20),.completed,"Show Main Window did not bring the main window forward")
        XCTAssertTrue(app.buttons.matching(identifier:"Tonight").firstMatch.exists,"No tabs in the main window")
        XCTAssertEqual(app.state,.runningForeground,"Nyx left the screen")
        // The main window in front when the app ends, so the next launch opens on it. iPadOS still keeps the park's window
        // and may open a later launch on it, so on iPad run this test last, and clear Nyx's saved windows after it.
        sleep(2)
        app.terminate()
    }
    /// The night-vision switch is a lamp (`NightVisionLamp`): a tap turns the red on under a black
    /// cover, two quick taps turn back and forth from wherever the cover is, and once the lamp has
    /// settled the switch shows the stored setting again. Ends with night vision off, as it began.
    func testNightVisionLamp() {
        continueAfterFailure=false
        let app=XCUIApplication()
        app.launchArguments=["-nyx-red-off","-nyx-screen","tonight","-nyx-state","offline"]
        app.launch()
        let toggle=app.buttons["Night vision"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout:15))
        if toggle.identifier != "flashlight.off.circle" { toggle.tap(); sleep(2) }
        XCTAssertEqual(toggle.identifier,"flashlight.off.circle")
        toggle.tap()
        sleep(2)
        XCTAssertEqual(toggle.identifier,"flashlight.on.circle","The lamp did not turn night vision on")
        toggle.tap(); toggle.tap()
        sleep(2)
        XCTAssertEqual(toggle.identifier,"flashlight.on.circle","Two quick taps did not end where they began")
        toggle.tap()
        sleep(2)
        XCTAssertEqual(toggle.identifier,"flashlight.off.circle","The lamp did not turn night vision off")
    }
    /// The shape of the night answers a held finger: touch and hold the picture, then slide, and the
    /// park page holds still while the finger reads the hours; a plain swipe over it still scrolls.
    func testSkyArcHoldKeepsThePage() {
        continueAfterFailure=false
        let app=XCUIApplication()
        app.launchArguments=["-nyx-red-off","-nyx-screen","detail","-nyx-park","deva","-nyx-state","offline","-nyx-reduce-motion","-nyx-chapter","sky"]
        app.launch()
        let arc=app.descendants(matching:.any).matching(NSPredicate(format:"label BEGINSWITH %@","Sun and Moon paths")).firstMatch
        XCTAssertTrue(arc.waitForExistence(timeout:20),"No sky arc")
        sleep(2)
        let before=arc.frame
        XCTAssertGreaterThan(before.height,0)
        // On the picture, a third of the way across and 60 pt down; then up and to the right, the way
        // a page scroll would carry it.
        let from=arc.coordinate(withNormalizedOffset:.zero).withOffset(CGVector(dx:before.width*0.3,dy:60))
        from.press(forDuration:0.5,thenDragTo:from.withOffset(CGVector(dx:before.width*0.5,dy:-140)),withVelocity:.slow,thenHoldForDuration:0.3)
        sleep(1)
        XCTAssertEqual(arc.frame.minY,before.minY,accuracy:1,"The page scrolled under a held finger")
        // A plain swipe over the same spot scrolls at once.
        from.press(forDuration:0.05,thenDragTo:from.withOffset(CGVector(dx:0,dy:-260)),withVelocity:.fast,thenHoldForDuration:0)
        let moved=NSPredicate { _,_ in abs(arc.frame.minY-before.minY)>20 }
        XCTAssertEqual(XCTWaiter.wait(for:[XCTNSPredicateExpectation(predicate:moved,object:nil)],timeout:5),.completed,"A swipe over the arc did not scroll the page")
    }
    /// A checked answer shows the record it cites first, under its own number, and folds the rest
    /// under one disclosure that opens to them.
    func testAskNyxCitesFirst() {
        continueAfterFailure=false
        let app=XCUIApplication()
        app.launchArguments=["-nyx-red-off","-nyx-screen","ask","-nyx-state","answered","-nyx-reduce-motion"]
        app.launch()
        let others=app.buttons.matching(NSPredicate(format:"label ENDSWITH %@","other records")).firstMatch
        XCTAssertTrue(others.waitForExistence(timeout:20),"No folded records")
        // The fixture cites the first record it looked up, numbered after the records Nyx sends, whose
        // count follows the date's nights and parks: any record shown before the disclosure opens is it.
        XCTAssertTrue(app.descendants(matching:.any).matching(NSPredicate(format:"label MATCHES %@","Record [0-9]+.*")).firstMatch.exists,"The cited record is not shown")
        XCTAssertFalse(app.descendants(matching:.any).matching(NSPredicate(format:"label BEGINSWITH %@","Record 1,")).firstMatch.exists,"An uncited record is not folded")
        others.tap()
        XCTAssertTrue(app.descendants(matching:.any).matching(NSPredicate(format:"label BEGINSWITH %@","Record 1")).firstMatch.waitForExistence(timeout:5),"The disclosure did not open")
    }
    func testOfflineLaunchResponsiveness() {
        let app=offlineApp()
        let options=XCTMeasureOptions()
        options.iterationCount=3
        measure(metrics:[XCTApplicationLaunchMetric(waitUntilResponsive:true)],options:options) {
            app.launch()
        }
    }
}
