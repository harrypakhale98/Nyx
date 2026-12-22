import XCTest
// Xcode runs App Intents metadata extraction for the UI test bundle too.
import AppIntents

/// Voice Control ("names it can say"), on screen: on each main screen every control a
/// finger could reach (buttons, switches, toggles, links, sliders) has a name, the name is words and not
/// an SF Symbol's file name ("moon.stars.fill", "xmark"), and no two controls on one screen share a name,
/// since "Tap Next night" with two of them on screen is a guess between numbers rather than a command.
/// A screen is walked a page at a time, scrolling down until nothing new appears.
///
/// XCUI reads `label`, not `accessibilityInputLabels`: an input label adds words to say, but the label
/// is what Voice Control shows and what VoiceOver reads, so it must be sayable on its own. The source
/// scan (`NyxTests/Accessibility/VoiceControlNameTests`) covers the label closures this walk cannot see.
/// Each screen opens through its DEBUG route (`-nyx-screen`, `-nyx-state offline`, no network) on a
/// fixed evening, so what is on screen does not change with the real Moon.
@MainActor
final class VoiceControlNameUITests: XCTestCase {
    /// "Now" is that afternoon (`DebugScenario.date`): Geminid night, the Moon a few days from new.
    private static let date = "2026-12-13"
    private static let controlTypes: Set<XCUIElement.ElementType> = [.button, .switch, .toggle, .link, .slider]
    /// Pages walked at most per screen (the first, then one scroll each).
    private static let pages = 6

    /// Names that may repeat on one screen, each because every control carrying it does the same thing
    /// (so whichever number a person picks is right), checked in the source:
    /// - Journal, empty: the toolbar's "Record a night" (`JournalViews.recordButton`) and the empty
    ///   constellation's own "Record a night" (`YourSkyPanel`, `YourSkyViews.swift`), both open the editor.
    private static let sameNameAllowed: [String: Set<String>] = [
        "journal": ["record a night"],
    ]

    /// A mark on the parks map with its name beside it (`TonightMapView`, 44 points high) and the taller row under it.
    /// Two marks, or two rows, that share a name are still a finding.
    private static func markAndRow(_ group:[Seen])->Bool {
        let marks=group.filter { $0.frame.height<=44.5 }
        return group.count == 2 && marks.count == 1
    }

    // MARK: Screens

    func testTonightNamesCanBeSaid() throws { try walk("tonight") }
    func testParksNamesCanBeSaid() throws {
        try walk("parks")
        // The map pans under a drag, so it is read as it first appears. On a tall screen a park's mark and its
        // row under the map both show; both open that park (`ParksMapView`'s one `open`).
        try walk("parks-map",scroll:false,sameAction:Self.markAndRow)
    }
    func testParkPageNamesCanBeSaid() throws { try walk("detail") }
    /// The next meteor shower's page (`ShowerPage`): its places, each a different name, and the starting point.
    func testShowerNamesCanBeSaid() throws { try walk("shower") }
    func testPlanNamesCanBeSaid() throws {
        try walk("plan")
        try walk("best")
    }
    /// Plan's night sheet (`CalendarView`'s `chosen`, opened on the month's best night by
    /// `-nyx-night-sheet`): the breakdown and the ways into that night, over the month.
    func testPlanNightSheetNamesCanBeSaid() throws {
        try walk("plan",extra:["-nyx-night-sheet"],ready:"Open this night")
    }
    /// The six-month page (`LongViewPage`): a row per dark weekend, the calendar button and the share.
    /// The weekends are worked out after the page opens; the calendar button comes with them.
    func testLongViewNamesCanBeSaid() throws { try walk("long-view",ready:"Add all to Calendar") }
    func testJournalNamesCanBeSaid() throws {
        try walk("journal")
        // A lived-in journal (`DebugScreens.launch`, "populated"): four entries, a saved park.
        try walk("journal",state:"populated")
    }
    func testSettingsNamesCanBeSaid() throws {
        try walk("settings")
        try walk("privacy")
    }

    // MARK: The checks can fail

    /// The checks themselves, on names written out: a symbol name and an empty name are caught, two
    /// controls named alike are caught however they are cased or spaced, and words pass.
    func testTheChecksCatchUnsayableNames() {
        for symbol in ["moon.stars.fill","xmark","chevron.right","star","square.and.arrow.up","flashlight.on.circle"] {
            XCTAssertTrue(Self.looksLikeSymbolName(symbol),symbol)
        }
        for words in ["Next night","Clear search","Close","Search parks","iPhone","Joshua Tree, 82","Class 2","12"] {
            XCTAssertFalse(Self.looksLikeSymbolName(words),words)
        }
        let a=CGRect(x:0,y:0,width:100,height:44), b=CGRect(x:0,y:60,width:100,height:44)
        let seen=[Seen(type:.button,label:"Next night",frame:a),Seen(type:.button,label:"next  night ",frame:b),Seen(type:.button,label:"Previous night",frame:a)]
        XCTAssertEqual(Self.sameNames(seen).map(\.key),["next night"])
        // One control reported twice (the same frame, or one inside the other) is one control.
        XCTAssertTrue(Self.sameNames([Seen(type:.button,label:"Close",frame:a),Seen(type:.button,label:"Close",frame:a.insetBy(dx:4,dy:4))]).isEmpty)
        XCTAssertEqual(Self.problems([Seen(type:.button,label:" ",frame:a)],allowed:[]).count,1)
        XCTAssertTrue(Self.problems([Seen(type:.button,label:"Record a night",frame:a),Seen(type:.button,label:"Record a night",frame:b)],allowed:["record a night"]).isEmpty)
        // A map's mark and its row pass; two marks, or two rows, do not.
        let mark=CGRect(x:200,y:200,width:180,height:44), row=CGRect(x:24,y:600,width:900,height:70)
        func park(_ frames:CGRect...)->[Seen] { frames.map { Seen(type:.button,label:"Big Bend, 91",frame:$0) } }
        XCTAssertTrue(Self.problems(park(mark,row),allowed:[],sameAction:Self.markAndRow).isEmpty)
        XCTAssertEqual(Self.problems(park(mark,mark.offsetBy(dx:300,dy:0)),allowed:[],sameAction:Self.markAndRow).count,1)
        XCTAssertEqual(Self.problems(park(row,row.offsetBy(dx:0,dy:90)),allowed:[],sameAction:Self.markAndRow).count,1)
    }

    // MARK: The walk

    struct Seen { let type:XCUIElement.ElementType; let label:String; let frame:CGRect }

    /// `extra`: launch flags of the screen's own (`-nyx-night-sheet`). `ready`: a control's name to wait
    /// for before the walk starts, where the screen opens something over itself after it appears.
    private func walk(_ screen:String,state:String="offline",scroll:Bool=true,extra:[String]=[],ready:String?=nil,sameAction:([Seen])->Bool={ _ in false },file:StaticString=#filePath,line:UInt=#line) throws {
        let app=XCUIApplication()
        app.launchArguments=["-nyx-red-off","-nyx-screen",screen,"-nyx-state",state,"-nyx-reduce-motion","-nyx-date",Self.date]+extra
        app.launch()
        XCTAssertTrue(app.wait(for:.runningForeground,timeout:30),"\(screen) did not open",file:file,line:line)
        if let ready {
            let shown=app.descendants(matching:.any).matching(NSPredicate(format:"label == %@",ready)).firstMatch
            XCTAssertTrue(shown.waitForExistence(timeout:20),"\(ready) did not appear on \(screen) \(extra)",file:file,line:line)
        }
        // Any control the walk reads, not only a button: Your privacy opens on its switches.
        let control=app.descendants(matching:.any).matching(NSPredicate(format:"elementType IN %@",Self.controlTypes.map { NSNumber(value:$0.rawValue) })).firstMatch
        XCTAssertTrue(control.waitForExistence(timeout:20),"No control on \(screen)",file:file,line:line)
        Self.settle(app)
        var findings:[String]=[], pagesSeen:[[String]]=[]
        for page in 0..<(scroll ? Self.pages : 1) {
            let controls=try Self.onScreen(app)
            let labels=controls.map(\.label).sorted()
            print("VOICENAMES|\(screen)\(extra.joined())|\(state)|page \(page)|\(labels.joined(separator:" · "))")
            // Nothing new after a scroll: the foot of the page.
            if pagesSeen.contains(labels) { break }
            pagesSeen.append(labels)
            // Each finding confirmed against the live tree: only what XCUI calls hittable counts.
            for problem in Self.problems(controls,allowed:Self.sameNameAllowed[screen] ?? [],sameAction:sameAction) where problem.elements.filter({ Self.hittable(app,$0) }).count>=problem.needed {
                findings.append("page \(page): \(problem.text)")
            }
            guard scroll else { break }
            app.coordinate(withNormalizedOffset:CGVector(dx:0.94,dy:0.72)).press(forDuration:0.05,thenDragTo:app.coordinate(withNormalizedOffset:CGVector(dx:0.94,dy:0.3)))
            Self.settle(app)
        }
        app.terminate()
        XCTAssertTrue(findings.isEmpty,"Voice Control names on \(screen)\(extra.joined()) (\(state)):\n"+findings.joined(separator:"\n"),file:file,line:line)
    }

    /// Every control whose frame shows in the window, read from one snapshot of the tree (a query per
    /// element would take minutes on a long page). A control's own parts are the control: the walk does
    /// not look inside it (a switch reported inside its row's switch is that switch), and its name is its own label.
    private static func onScreen(_ app:XCUIApplication) throws -> [Seen] {
        let window=app.frame
        var out:[Seen]=[]
        func visit(_ node:any XCUIElementSnapshot) {
            if controlTypes.contains(node.elementType) {
                let shown=node.frame.intersection(window)
                if !shown.isNull, shown.width>=1, shown.height>=1 {
                    out.append(Seen(type:node.elementType,label:node.label,frame:node.frame))
                }
                return
            }
            for child in node.children { visit(child) }
        }
        visit(try app.snapshot())
        return out
    }

    struct Problem { let text:String; let elements:[Seen]; let needed:Int }
    /// What a page gets wrong: an empty name, a symbol's file name, or a name two controls share.
    static func problems(_ controls:[Seen],allowed:Set<String>,sameAction:([Seen])->Bool={ _ in false })->[Problem] {
        var out:[Problem]=[]
        for control in controls {
            let name=control.label.trimmingCharacters(in:.whitespacesAndNewlines)
            if name.isEmpty { out.append(Problem(text:"a \(kind(control.type)) with no name at \(control.frame)",elements:[control],needed:1)) }
            else if looksLikeSymbolName(name) { out.append(Problem(text:"a \(kind(control.type)) named by its symbol, \"\(name)\", at \(control.frame)",elements:[control],needed:1)) }
        }
        for (key,group) in sameNames(controls) where !allowed.contains(key) && !sameAction(group) {
            let places=group.map { "\(kind($0.type)) at \($0.frame)" }.joined(separator:", ")
            out.append(Problem(text:"\(group.count) controls named \"\(group[0].label)\": \(places)",elements:group,needed:2))
        }
        return out
    }

    /// Controls that share a name, by the words a person would say (case and spacing aside). The same
    /// control reported twice (one frame inside the other) counts once.
    static func sameNames(_ controls:[Seen])->[(key:String,elements:[Seen])] {
        var groups:[String:[Seen]]=[:]
        for control in controls {
            let key=control.label.lowercased().split(whereSeparator:\.isWhitespace).joined(separator:" ")
            guard !key.isEmpty else { continue }
            if let kept=groups[key], kept.contains(where: { $0.frame.contains(control.frame) || control.frame.contains($0.frame) }) { continue }
            groups[key,default:[]].append(control)
        }
        return groups.filter { $0.value.count>1 }.map { (key:$0.key,elements:$0.value) }.sorted { $0.key<$1.key }
    }

    /// An SF Symbol's name rather than words: lowercase tokens joined by dots, or one lowercase token
    /// ("star", "xmark"). Names Nyx writes begin with a capital in English, the language this walk runs in.
    static func looksLikeSymbolName(_ name:String)->Bool {
        name.wholeMatch(of:/[a-z][a-z0-9]*(\.[a-z0-9]+)*/) != nil
    }

    /// The live element behind a snapshot entry (same type, name and frame) is hittable now.
    private static func hittable(_ app:XCUIApplication,_ seen:Seen)->Bool {
        app.descendants(matching:seen.type).matching(NSPredicate(format:"label == %@",seen.label)).allElementsBoundByIndex
            .contains { $0.frame == seen.frame && $0.isHittable }
    }

    private static func kind(_ type:XCUIElement.ElementType)->String {
        switch type {
        case .switch,.toggle: "switch"
        case .link: "link"
        case .slider: "slider"
        default: "button"
        }
    }

    /// Waits until two captures half a second apart match (no count-up, scroll or loader moving), as the
    /// accessibility audit does; gives up after `timeout` and reads the screen anyway.
    private static func settle(_ app:XCUIApplication,timeout:TimeInterval=8) {
        let deadline=Date.now.addingTimeInterval(timeout)
        var last=app.screenshot().pngRepresentation
        while Date.now<deadline {
            Thread.sleep(forTimeInterval:0.5)
            let now=app.screenshot().pngRepresentation
            if now == last { return }
            last=now
        }
    }
}
