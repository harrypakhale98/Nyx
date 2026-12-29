import XCTest
// Xcode runs App Intents metadata extraction for the UI test bundle too.
import AppIntents

/// Plan and the searches where only the screen can prove it: a short, wide window shows the answer and more than one
/// week of nights, a closure that arrives late moves nothing, and what is typed survives night vision.
@MainActor
final class ShortWindowUITests:XCTestCase {
    private var app:XCUIApplication { XCUIApplication() }

    override func setUp() async throws { continueAfterFailure=false }
    override func tearDown() async throws { XCUIDevice.shared.orientation = .portrait }

    func testPlanInAShortWideWindow() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone,"An iPad window is never this short")
        XCUIDevice.shared.orientation = .landscapeLeft
        // Mid-month, so weeks of nights are still to come whatever today is: past ones are folded away.
        launch(["-nyx-screen","best","-nyx-date","2026-12-13"])
        // The picker stands in the bar's own row, so nothing is pinned under it.
        let segment=app.segmentedControls.buttons["One park"].firstMatch
        XCTAssertTrue(segment.waitForExistence(timeout:20),"No picker in the bar")
        XCTAssertLessThan(segment.frame.maxY,80,"The picker still takes a row of its own")
        let hero=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","The best night")).firstMatch
        XCTAssertTrue(hero.waitForExistence(timeout:20),"No best night")
        picture("best-landscape")
        let other=app.staticTexts["Other places, each at its best"].firstMatch
        XCTAssertTrue(other.exists && other.frame.minX>hero.frame.maxX,"The other places are not beside the answer")
        segment.tap()
        let next=app.buttons["Next month"].firstMatch
        XCTAssertTrue(next.waitForExistence(timeout:20))
        let rows=Set(nights().filter(\.isHittable).map { Int($0.frame.minY.rounded()) })
        picture("month-landscape")
        XCTAssertGreaterThan(rows.count,1,"One week of nights shows")
        app.segmentedControls.buttons["Nights I can go"].firstMatch.tap()
        XCTAssertTrue(next.waitForNonExistence(timeout:10))
        picture("free-landscape")
    }
    /// The closure reaches a captured screen after its first frame (`DebugAlerts`), as one fetched for the first time does.
    func testALateClosureMovesNothing() {
        launch(["-nyx-screen","plan","-nyx-state","closure"])
        let next=app.buttons["Next month"].firstMatch
        XCTAssertTrue(next.waitForExistence(timeout:20))
        let before=next.frame.minY
        let closure=app.staticTexts.matching(NSPredicate(format:"label BEGINSWITH %@","Closure alert")).firstMatch
        let early=closure.exists
        XCTAssertTrue(closure.waitForExistence(timeout:20),"No closure")
        picture("month-closure\(early ? "-early" : "")")
        XCTAssertEqual(next.frame.minY,before,accuracy:1,"The calendar moved when the closure arrived")
    }
    func testTheKeyDrawsItsMarks() {
        launch(["-nyx-screen","plan","-nyx-legend"])
        XCTAssertTrue(app.buttons["Next month"].firstMatch.waitForExistence(timeout:20))
        let row=app.staticTexts["Darkness score, 0 to 100. The dot grows with it"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout:10),"The key has no rows")
        picture("key")
    }
    /// The bar's search leaves in night vision and the page's own takes its place, with the words typed kept both ways.
    func testWhatIsTypedSurvivesNightVision() {
        launch(["-nyx-screen","parks"])
        let bar=app.searchFields.firstMatch, page=app.textFields["Search parks"].firstMatch
        let lamp=app.buttons["Night vision"].firstMatch
        XCTAssertTrue(lamp.waitForExistence(timeout:20))
        if lamp.identifier != "flashlight.off.circle" { lamp.tap() }
        XCTAssertTrue(bar.waitForExistence(timeout:10),"No search in the bar")
        picture("search-normal")
        lamp.tap()
        XCTAssertTrue(page.waitForExistence(timeout:10) && bar.waitForNonExistence(timeout:5),"The bar's search stayed in night vision")
        picture("search-night")
        page.tap(); page.typeText("Zion\n")
        XCTAssertTrue(lamp.waitForExistence(timeout:10))
        lamp.tap()
        XCTAssertTrue(bar.waitForExistence(timeout:10))
        XCTAssertEqual(bar.value as? String,"Zion","Turning night vision off lost the search")
        lamp.tap()
        XCTAssertTrue(page.waitForExistence(timeout:10))
        XCTAssertEqual(page.value as? String,"Zion","Turning night vision on lost the search")
        lamp.tap()
    }
    /// For the eye: the tip over the river in night vision, and the month under Bold Text.
    func testPicturesOfTheTipAndBoldText() {
        parkPage("Joshua Tree",["-nyx-river-tip","-nyx-night-vision"])
        let tip=app.staticTexts["Drag along the nights"].firstMatch
        for _ in 0..<6 where !tip.isHittable { app.swipeUp(velocity:.slow) }
        XCTAssertTrue(tip.waitForExistence(timeout:10),"No tip over the river")
        picture("tip-night")
        launch(["-nyx-screen","plan","-nyx-bold"])
        XCTAssertTrue(app.buttons["Next month"].firstMatch.waitForExistence(timeout:20))
        picture("month-bold")
        launch(["-nyx-screen","best","-nyx-bold"])
        XCTAssertTrue(app.staticTexts["Other places, each at its best"].firstMatch.waitForExistence(timeout:20))
        picture("best-bold")
    }
    /// A park that closes every night says so on its page, whatever its alerts, and names no best window. The open
    /// park beside it shows one that night, so the check means something. Pictures of each, for the eye.
    func testAParkThatClosesAtNightSaysSoAndNamesNoBestWindow() {
        let window=app.descendants(matching:.any).matching(NSPredicate(format:"label BEGINSWITH %@","Best window")).firstMatch
        let gate=app.staticTexts["Park closes at night."].firstMatch
        parkPage("Mesa Verde",["-nyx-park","meve"]+Self.clear)
        XCTAssertTrue(window.waitForExistence(timeout:20),"An open park shows no best window, so this test proves nothing")
        XCTAssertFalse(gate.exists,"An open park says it closes at night")
        picture("open")
        for (name,arguments) in [("gate",Self.clear),("gate-closure",["-nyx-state","closure"]),("gate-danger",["-nyx-state","danger"])] {
            parkPage("Petrified Forest",["-nyx-park","pefo"]+arguments)
            XCTAssertTrue(gate.waitForExistence(timeout:20),"\(name): the line is missing")
            XCTAssertFalse(window.waitForExistence(timeout:3),"\(name): a best window")
            picture(name)
        }
        let largest=["-UIPreferredContentSizeCategoryName","UICTContentSizeCategoryAccessibilityXXXL"]
        parkPage("Mesa Verde",["-nyx-park","meve"]+Self.clear+largest)
        picture("open-ax5")
        parkPage("Petrified Forest",["-nyx-park","pefo","-nyx-state","closure"]+largest)
        for _ in 0..<6 where !gate.isHittable { app.swipeUp(velocity:.slow) }
        XCTAssertTrue(gate.exists,"AX5: the line is missing")
        picture("gate-closure-ax5")
        launch(["-nyx-screen","plan","-nyx-park","pefo","-nyx-state","closure","-nyx-date",Self.date])
        XCTAssertTrue(app.navigationBars["Plan"].waitForExistence(timeout:20) && gate.waitForExistence(timeout:20))
        picture("gate-plan")
    }
    /// By score, Arizona's closing park stands under its own heading, after the open ones; in A to Z order there is none.
    func testTheClosingParksStandUnderTheirHeading() {
        let heading=app.staticTexts["Listed last"].firstMatch
        for byScore in [true,false] {
            launch(["-nyx-screen","parks","-nyx-date",Self.date,"-parksByScore",byScore ? "YES" : "NO"])
            let field=app.searchFields.firstMatch
            XCTAssertTrue(field.waitForExistence(timeout:20))
            field.tap(); field.typeText("Arizona\n")
            let open=row("Saguaro"), closing=row("Petrified Forest")
            XCTAssertTrue(open.waitForExistence(timeout:10) && closing.waitForExistence(timeout:10),"No parks in Arizona")
            picture("listed-last-\(byScore ? "score" : "a-z")")
            XCTAssertEqual(heading.exists,byScore)
            guard byScore else { continue }
            XCTAssertTrue(open.frame.maxY<=heading.frame.minY && heading.frame.maxY<=closing.frame.minY+1,"The heading does not stand between them")
        }
    }
    /// White Sands is the only park within 100 miles of Las Cruces: Tonight and Plan show it with its line, and offer
    /// no night there. Near Carlsbad the same night both do, so the check means something.
    func testNoNightIsRecommendedWhereTheParkClosesAtNight() {
        let best=app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@","The best night")).firstMatch
        for (town,offered) in [("Las Cruces, NM",false),("Carlsbad, NM",true)] {
            let place=["-nyx-place",town,"-nyx-date","2026-12-20","-radiusMeters","<real>160934</real>","-startChosen","YES"]+Self.clear
            launch(["-nyx-screen","tonight"]+place)
            XCTAssertTrue(button(offered ? "Carlsbad Caverns" : "White Sands").waitForExistence(timeout:30),"Tonight: \(town) has no park")
            XCTAssertEqual(button("Darker on").waitForExistence(timeout:8),offered,"Tonight: \(town)")
            if !offered { XCTAssertTrue(app.descendants(matching:.any).matching(NSPredicate(format:"label CONTAINS %@","Park closes at night")).firstMatch.exists,"Tonight: the line is missing") }
            picture("offer-tonight-\(offered)")
            launch(["-nyx-screen","best"]+place)
            let shut=app.buttons.matching(NSPredicate(format:"label BEGINSWITH 'White Sands' AND label CONTAINS 'Park closes at night'")).firstMatch
            XCTAssertTrue((offered ? best : shut).waitForExistence(timeout:30),"Plan: \(town) has no answer")
            XCTAssertEqual(best.exists,offered,"Plan: \(town)")
            picture("offer-plan-\(offered)")
        }
        launch(["-nyx-screen","best","-nyx-place","Las Cruces, NM","-nyx-date","2026-12-20","-radiusMeters","<real>160934</real>","-startChosen","YES","-UIPreferredContentSizeCategoryName","UICTContentSizeCategoryAccessibilityXXXL"]+Self.clear)
        XCTAssertTrue(button("White Sands").waitForExistence(timeout:30))
        picture("offer-plan-ax5")
    }
    /// In a window that does not fill the screen the system's own background is a flat grey. On iPad none of it may show
    /// behind the bars of a page with an inspector: a park beside the list, with the list hidden, and Plan.
    func testTheBarsStandOnBlackInAWindow() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad,"iPad only")
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        for (name,arguments) in [("parks",["-nyx-screen","parks"]),("hidden",["-nyx-screen","parks","-nyx-list-hidden"]),("plan",["-nyx-screen","plan"])] {
            launch(["-nyx-window","878x669"]+arguments)
            // In the park's bar in one column and in two; its chapters are only in one.
            let ready=name=="plan" ? app.navigationBars["Plan"] : app.buttons["Share this night"].firstMatch
            XCTAssertTrue(ready.waitForExistence(timeout:30),"\(name) did not open")
            let shot=XCUIScreen.main.screenshot().image, screen=app.frame
            let window=CGRect(x:(screen.width-878)/2,y:(screen.height-669)/2,width:878,height:669)
            // Down the page's trailing edge, past every button; the darkest, so a star cannot decide.
            let shades=try [12.0,32,52,72].map { try brightness(shot,at:CGPoint(x:window.maxX-4,y:window.minY+$0),in:screen) }
            picture("bars-\(name)")
            XCTAssertLessThan(try XCTUnwrap(shades.min()),16,"\(name): \(shades)")
        }
        launch(["-nyx-screen","parks"])
        XCTAssertTrue(app.buttons["Share this night"].firstMatch.waitForExistence(timeout:30))
        picture("bars-full")
        launch(["-nyx-screen","parks","-nyx-list-hidden"])
        XCTAssertTrue(app.buttons["Share this night"].firstMatch.waitForExistence(timeout:30))
        picture("bars-full-hidden")
    }
    /// The brightest channel, 0 to 255, at a point of the screen.
    private func brightness(_ image:UIImage,at point:CGPoint,in screen:CGRect) throws->Int {
        var pixel=[UInt8](repeating:0,count:4)
        let context=try XCTUnwrap(CGContext(data:&pixel,width:1,height:1,bitsPerComponent:8,bytesPerRow:4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue))
        UIGraphicsPushContext(context)
        defer { UIGraphicsPopContext() }
        // UIKit draws from the top; a bitmap context from the bottom.
        context.translateBy(x:0,y:1); context.scaleBy(x:1,y:-1)
        image.draw(in:CGRect(x:-point.x,y:-point.y,width:screen.width,height:screen.height))
        return Int(pixel[0...2].max() ?? 0)
    }
    /// VoiceOver hears the trip planner's distance once, with its value.
    func testTheDistanceMenuSaysItsValue() {
        // The stock picker, and the menu that takes its place at accessibility sizes.
        for size in ["UICTContentSizeCategoryL","UICTContentSizeCategoryAccessibilityXXXL"] {
            launch(["-nyx-screen","trip","-UIPreferredContentSizeCategoryName",size])
            let named=app.descendants(matching:.any).matching(NSPredicate(format:"label == %@","Farthest between nights"))
            XCTAssertTrue(named.firstMatch.waitForExistence(timeout:20),"No distance menu at \(size)")
            let spoken=named.allElementsBoundByIndex.map { ($0.elementType.rawValue,$0.value as? String ?? "") }
            XCTAssertTrue(spoken.contains { $0.1.contains("mi") },"No value at \(size): \(spoken)")
            XCTAssertFalse(app.staticTexts["Farthest between nights"].exists,"Said twice at \(size): \(spoken)")
        }
    }
    /// Within 100 miles of Holbrook the only national park closes at night: the dark places around Flagstaff are in reach too.
    func testNearAParkThatClosesAtNightTheDarkPlacesAreInReach() {
        // The radius as a number, which an argument is only as a property list.
        launch(["-nyx-screen","tonight","-nyx-place","Holbrook, AZ","-nyx-date",Self.date,"-radiusMeters","<real>160934</real>","-startChosen","YES"]+Self.clear)
        XCTAssertTrue(button("Flagstaff").waitForExistence(timeout:30),"Nothing but the park that closes")
        XCTAssertTrue(button("within 100 mi").exists,"Not the radius asked for")
        picture("near-100")
    }
    /// Where a park that closes every night scores higher than the place Tonight names, that place is the first choice,
    /// not the darkest. Pictures at the largest text and in the other languages.
    func testTheFirstChoiceIsNotCalledTheDarkest() throws {
        let closing="White Sands"
        let night=["-nyx-screen","tonight","-nyx-place","Albuquerque, NM","-nyx-date","2027-01-07","-radiusMeters","<real>321869</real>","-startChosen","YES","-nyx-state","no-forecast"]
        launch(night)
        let listed=row(closing)
        XCTAssertTrue(listed.waitForExistence(timeout:30),"\(closing) is not listed")
        // The premise, read from the page itself: without it "Darkest within" would be right.
        let dial=app.descendants(matching:.any).matching(NSPredicate(format:"label BEGINSWITH %@","Darkness score ")).firstMatch
        XCTAssertTrue(dial.waitForExistence(timeout:10),"No dial")
        let shut=try score(listed), answer=try score(dial)
        XCTAssertGreaterThan(shut,answer,"Choose another night: \(closing) has \(shut) and the answer \(answer)")
        XCTAssertTrue(button("First choice within 200 mi").waitForExistence(timeout:10),"Named the darkest with \(answer), beside \(closing) with \(shut)")
        XCTAssertFalse(button("Darkest within").exists)
        picture("first-choice-en")
        for (name,extra) in [("ax5",["-UIPreferredContentSizeCategoryName","UICTContentSizeCategoryAccessibilityXXXL"])]+["de","es","fr","ja"].map({ ($0,["-AppleLanguages","("+$0+")"]) }) {
            launch(night+extra)
            XCTAssertTrue(button(closing).waitForExistence(timeout:30),name)
            picture("first-choice-"+name)
        }
    }
    /// The score a label says: "… Darkness score 62, Good …".
    private func score(_ element:XCUIElement) throws->Int {
        let words=element.label.components(separatedBy:"Darkness score ")
        return try XCTUnwrap(words.dropFirst().first.flatMap { Int($0.prefix { $0.isNumber }) },"No score in \(element.label)")
    }
    private func button(_ text:String)->XCUIElement { app.buttons.matching(NSPredicate(format:"label CONTAINS %@",text)).firstMatch }
    private func row(_ park:String)->XCUIElement { app.buttons.matching(NSPredicate(format:"label BEGINSWITH %@",park)).firstMatch }
    /// A night with the Moon down before dawn.
    private static let date="2026-12-19"
    /// Clear skies on whatever night a test names (`DebugForecasts`): the real forecast leaves a night behind once it is past.
    private static let clear=["-nyx-state","agree"]
    /// A park's own page (`-nyx-screen detail`): its name in the bar and no tabs, which no other screen has.
    private func parkPage(_ park:String,_ arguments:[String],line:UInt=#line) {
        launch(["-nyx-screen","detail","-nyx-date",Self.date]+arguments)
        XCTAssertTrue(app.navigationBars[park].waitForExistence(timeout:20),"\(park)'s page did not open",line:line)
        XCTAssertFalse(app.tabBars.firstMatch.exists,"This is a tab, not \(park)'s page",line:line)
    }

    private func nights()->[XCUIElement] {
        app.buttons.matching(NSPredicate(format:"label MATCHES %@",".*[A-Z][a-z]{2}, [A-Z][a-z]{2} [0-9]+\\. .*")).allElementsBoundByIndex
    }
    private func launch(_ arguments:[String]) {
        let app=app
        app.launchArguments=["-nyx-red-off","-nyx-reduce-motion"]+arguments
        app.launch()
    }
    private func picture(_ name:String) {
        let shot=XCTAttachment(screenshot:XCUIScreen.main.screenshot()); shot.name=name; shot.lifetime = .keepAlways; add(shot)
    }
}
