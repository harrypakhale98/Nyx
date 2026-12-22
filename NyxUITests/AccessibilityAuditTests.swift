import XCTest
import AppIntents

/// Apple's automated accessibility audit (contrast, hit regions, labels, Dynamic Type,
/// clipping, traits) on every screen, in the standard palette and in night vision, and on the key
/// screens at the largest accessibility text size with Increase Contrast and Bold Text.
/// It complements, and never replaces, a VoiceOver pass on a real iPhone.
///
/// Run one screen: `TEST_RUNNER_NYX_AUDIT_SCREENS=river xcodebuild test -only-testing:NyxUITests/AccessibilityAuditTests ...`
/// A screen may name its fixture state after a colon (`ask:answered`); the palette still follows the pass.
/// After a plus, launch flags of its own (`nps-key+nps-key-refused` adds `-nyx-nps-key-refused`).
@MainActor
final class AccessibilityAuditTests:XCTestCase {
    private var screens:[String] {
        if let only=ProcessInfo.processInfo.environment["NYX_AUDIT_SCREENS"], !only.isEmpty { return only.components(separatedBy:",") }
        return ["tonight","going","parks","parks-map","calendar","best","shower","journal","learn","detail","breakdown","editor","entry",
                "onboarding","settings","privacy","data","article","share","river","skyarc","whatsup",
                "field","field-compass","alarm-explainer","light","lights-out","long-view","listen","accessibility","trip","constellation","recap","icons","first-light","sky","ask:answered",
                "assistive","assistive-tonight","assistive-saved","save-spot","spot","places","credits","location-explainer","notification-explainer",
                "diagnostics","stay","from-home","loader","nps-key","nps-key+nps-key-refused"]
        // Not "live-activity": that DEBUG page redraws Lock Screen and Dynamic Island faces outside the
        // system containers that host, scale and tint them, so its findings do not transfer. Reviewed by screenshot.
    }

    /// The screens people live in, for the heavier passes.
    private var keyScreens:[String] {
        if let only=ProcessInfo.processInfo.environment["NYX_AUDIT_SCREENS"], !only.isEmpty { return only.components(separatedBy:",") }
        // Learn since 2026-10-13: its cards broke titles mid-word at AX5 on a wide iPad, which only this pass would see.
        // "going" (Tonight led by a kept night, `GoingPanel`) since 2026-10-22.
        // Your privacy → Advanced (the key field, then a refused key of one's own) since 2026-10-31.
        // The next meteor shower's page (`ShowerPage`) since 2026-12-21: rows, and a picture with a key of its own.
        // The six-month page (`LongViewPage`) since 2026-12-15: its rows stack words over scores at AX5.
        return ["tonight","going","parks","parks-map","detail","plan","best","shower","journal","settings","field","river","editor","learn","long-view","nps-key","nps-key+nps-key-refused"]
    }

    func testEveryScreenPassesTheAudit() throws { try audit(state:"offline",screens:screens) }
    func testNightVisionPassesTheAudit() throws { try audit(state:"night-vision",screens:screens) }
    /// AX5 (the system's own content size, so system controls grow too), Increase Contrast and Bold
    /// Text together: the states the Larger Text and Sufficient Contrast labels claim.
    func testLargestTextPassesTheAudit() throws {
        try audit(state:"offline",screens:keyScreens,extra:["-UIPreferredContentSizeCategoryName","UICTContentSizeCategoryAccessibilityXXXL","-nyx-contrast","-nyx-bold"],pass:"ax5")
    }
    func testLargestTextInNightVisionPassesTheAudit() throws {
        try audit(state:"night-vision",screens:keyScreens,extra:["-UIPreferredContentSizeCategoryName","UICTContentSizeCategoryAccessibilityXXXL","-nyx-contrast","-nyx-bold"],pass:"ax5")
    }

    /// Tonight scrolled down, with the tab bar minimised (`RootView`'s `.onScrollDown`) and a followed
    /// night's strip beside it when one is under way: the page and the strip pass too, and the small bar where
    /// the system reports it (iOS 27.3 leaves its one tab out of the tree; check that by hand with VoiceOver).
    func testMinimisedTabBarPassesTheAudit() throws {
        var failures:[String]=[]
        for state in ["offline","night-vision"] {
            let app=XCUIApplication()
            // iOS 26.0 keeps the full bar on a page little longer than the screen, which this fixture's Tonight is at
            // the default size (checked by hand, 2026-12-19: Parks' bar shrinks there, and so does Tonight's at the
            // largest size short of the accessibility ones). Later systems shrink it on either.
            let longer=Self.hasStrip ? [] : ["-UIPreferredContentSizeCategoryName","UICTContentSizeCategoryXXXL"]
            // The same offline page in both palettes: the night-vision fixture's own is shorter still.
            app.launchArguments=["-nyx-red-off","-nyx-screen","tonight","-nyx-state","offline","-nyx-reduce-motion","-nyx-following"]+(state=="night-vision" ? ["-nyx-night-vision"] : [])+longer
            app.launch()
            _=app.wait(for:.runningForeground,timeout:30)
            // Regular width (iPad full screen, 2026-10-13): `.sidebarAdaptable` floats the tab bar at the top of the
            // window, and the system minimises only the bottom tab bar of a compact width; the top bar keeps its size
            // and its tabs are not reported as a tab bar at all. Nothing to minimise, so nothing for this pass to
            // audit there; Tonight itself is audited at that width by the other passes. A compact window (iPhone)
            // with no bottom bar still fails below.
            if UIDevice.current.userInterfaceIdiom == .pad, app.windows.firstMatch.frame.width>=700, !app.tabBars.firstMatch.exists || app.tabBars.firstMatch.frame.midY<app.frame.height/2 {
                app.terminate()
                throw XCTSkip("Regular width: the tab bar floats at the top of the window and does not minimise on scroll.")
            }
            Self.minimiseTabBar(app,state:state)
            let shot=XCTAttachment(screenshot:app.screenshot()); shot.name="minimised-\(state)"; shot.lifetime = .keepAlways; add(shot)
            // The scroll's deceleration and the bar's own animation done before the audit walks the screen.
            Self.settle(app)
            // Late in a full test run, an audit part here can time out twice in a row (never alone): the app is
            // started afresh with the same arguments and scrolled down again before that part's last try.
            let relaunch={
                app.terminate()
                app.launch()
                _=app.wait(for:.runningForeground,timeout:30)
                Self.minimiseTabBar(app,state:state)
            }
            failures+=try auditOpen(app,screen:"tonight",state:state,pass:"minimised",relaunch:relaunch)
            app.terminate()
        }
        XCTAssertTrue(failures.isEmpty,"Accessibility audit issues:\n"+failures.joined(separator:"\n"))
    }
    /// The followed night's strip needs iOS 26.1 (`NightInProgressAccessory`).
    private nonisolated static var hasStrip:Bool { if #available(iOS 26.1,*) { true } else { false } }
    /// What counts as minimised, on tabs written out: the followed night's strip down in the bar's row with
    /// Tonight alone beside it, or no tab reported (iOS 27.3). The bar at rest, a bar on its way out, and
    /// Tonight's button measured beside its own full bar's three others do not.
    func testOnlyTonightAloneCountsAsMinimised() {
        let full=CGRect(x:25,y:877,width:390,height:54), one=CGRect(x:28,y:880,width:48,height:48)
        let above=CGRect(x:21,y:817,width:398,height:48), beside=CGRect(x:90,y:880,width:322,height:48)
        XCTAssertTrue(TabState(names:["Tonight"],span:one,strip:beside).minimised(from:full,strip:true))
        XCTAssertTrue(TabState(names:[],span:.null,strip:beside).minimised(from:full,strip:true))
        XCTAssertFalse(TabState(names:Set(Self.tabNames),span:full,strip:above).minimised(from:full,strip:true))
        XCTAssertFalse(TabState(names:["Tonight"],span:one,strip:above).minimised(from:full,strip:true))
        XCTAssertFalse(TabState(names:["Tonight","Parks"],span:one.union(CGRect(x:120,y:880,width:48,height:48)),strip:beside).minimised(from:full,strip:true))
        XCTAssertFalse(TabState.none.minimised(from:full,strip:true))
        XCTAssertFalse(TabState(names:["Tonight"],span:one,strip:beside).minimised(from:.null,strip:true))
        // iOS 26.0, with no strip: Tonight's button alone, small, in the bar's row.
        XCTAssertTrue(TabState(names:["Tonight"],span:one,strip:.null).minimised(from:full,strip:false))
        XCTAssertFalse(TabState(names:Set(Self.tabNames),span:full,strip:.null).minimised(from:full,strip:false))
        XCTAssertFalse(TabState(names:["Tonight"],span:full,strip:.null).minimised(from:full,strip:false))
        XCTAssertFalse(TabState.none.minimised(from:full,strip:false))
    }
    /// Scrolls Tonight down by one short drag until the tab bar minimises. The drag is fixed (200 pt) and
    /// held at its end, so the page cannot fling on to rest at its foot: iOS brings the full bar back there
    /// (iOS 26.0, 2026-12-15: three slow swipes let the page settle at its end and the bar came back).
    /// A slow simulator may miss a drag's scroll: up to three drags are tried, each given about five
    /// seconds to minimise the bar, and none once it has. A bar that never minimises fails here rather
    /// than being audited at full size.
    private static func minimiseTabBar(_ app:XCUIApplication,state:String) {
        let before=fullBarSpan(app,timeout:10)
        var after=TabState.none
        for drag in 0..<3 {
            let start=app.coordinate(withNormalizedOffset:CGVector(dx:0.9,dy:0.6))
            start.press(forDuration:0.05,thenDragTo:start.withOffset(CGVector(dx:0,dy:-200)),withVelocity:XCUIGestureVelocity(400),thenHoldForDuration:0.4)
            after=tabState(app,timeout:5) { $0.minimised(from:before) }
            print("MINIMISED|\(state)|drag \(drag+1)|before \(before)|after \(after)")
            if after.minimised(from:before) { break }
        }
        XCTAssertTrue(after.minimised(from:before),"The tab bar did not minimise on scrolling Tonight (\(state)): before \(before), after \(after)")
    }

    /// `NYX_AUDIT_LANGUAGE` ("de", "ja"…) runs a pass in that language and its region's formats, as the
    /// app ships it: words grow, dates and times change shape, and clipping shows where English fits.
    /// In German and Japanese (2026-10-30) its "Text clipped" findings over-report: every one checked on
    /// screen (Learn titles, hyphenated names, the closure line, short Japanese labels) was drawn in full,
    /// and lines under the tab bar's fade are reported for contrast. Check a finding on screen before acting.
    private static var language:[String] {
        guard let code=ProcessInfo.processInfo.environment["NYX_AUDIT_LANGUAGE"], !code.isEmpty else { return [] }
        let region=["de":"DE","es":"ES","fr":"FR","ja":"JP"][code] ?? "US"
        return ["-AppleLanguages","(\(code))","-AppleLocale","\(code)_\(region)"]
    }
    /// `NYX_AUDIT_ORIENTATION=landscape` runs a pass with the device turned: an iPhone's landscape layouts
    /// (Tonight's pill beside its dial) are audited as they are drawn.
    private static var landscape:Bool { ProcessInfo.processInfo.environment["NYX_AUDIT_ORIENTATION"]=="landscape" }
    private func audit(state:String,screens:[String],extra:[String]=[],pass:String="default") throws {
        var failures:[String]=[]
        XCUIDevice.shared.orientation=Self.landscape ? .landscapeLeft : .portrait
        defer { XCUIDevice.shared.orientation = .portrait }
        for listed in screens {
            // "nps-key+nps-key-refused": the screen with launch flags of its own.
            let flagged=listed.split(separator:"+").map(String.init)
            let spec=flagged.first ?? listed, own=flagged.dropFirst().map { "-nyx-"+$0 }
            // "ask:answered" opens a screen in its own fixture state; night vision then comes from its flag.
            let parts=spec.split(separator:":",maxSplits:1).map(String.init)
            let screen=parts.first ?? spec
            let fixture=parts.count>1 ? parts[1] : state
            let palette=parts.count>1 && state=="night-vision" ? ["-nyx-night-vision"] : []
            let app=XCUIApplication()
            // The editor opens on the starting park, which the simulator keeps from earlier runs: pin the longest
            // park name, so the row is audited at its widest every time.
            // The Shower page: the evening of the Geminids, so every run audits places, rates and the moving picture.
            let pinned=screen=="editor" ? ["-homePark","blca"] : screen=="shower" ? ["-nyx-date","2026-12-13"] : []
            app.launchArguments=["-nyx-red-off","-nyx-screen",screen,"-nyx-state",fixture,"-nyx-reduce-motion"]+palette+pinned+own+extra+Self.language
            app.launch()
            _=app.wait(for:.runningForeground,timeout:30)
            sleep(2)
            Self.settle(app)
            failures+=try auditOpen(app,screen:screen,state:state,pass:pass)
            app.terminate()
        }
        XCTAssertTrue(failures.isEmpty,"Accessibility audit issues:\n"+failures.joined(separator:"\n"))
    }
    /// The tabs as they can be tapped now, wherever they are in the window. At rest they sit in
    /// `app.tabBars`; once minimised, iOS 27.3 (2026-12-19) reports the one tab left nowhere in the window,
    /// so what shows the bar minimised on every system is the followed night's strip: above the bar at rest,
    /// down in the bar's own row once it has shrunk. Both are looked for by name among every button in the
    /// window's lowest fifth.
    struct TabState:CustomStringConvertible {
        /// The tab names that can be tapped, and the span of their buttons.
        let names:Set<String>
        let span:CGRect
        /// The followed night's strip.
        let strip:CGRect
        static let none=TabState(names:[],span:.null,strip:.null)
        /// The strip is in the row the full bar held, with Tonight alone beside it (or not reported): not the
        /// full bar (the strip above it), not a bar caught on its way out (the strip not yet down). Before iOS 26.1
        /// there is no strip: Tonight's button alone in that row, less than half the bar's width.
        func minimised(from full:CGRect,strip hasStrip:Bool=AccessibilityAuditTests.hasStrip)->Bool {
            guard hasStrip else { return !full.isNull && names == ["Tonight"] && span.width<full.width/2 && span.midY>full.minY && span.midY<full.maxY }
            return !full.isNull && !strip.isNull && strip.midY>full.minY && strip.midY<full.maxY && names.isSubset(of:["Tonight"])
        }
        var description:String { "\(names.sorted()) \(span) strip \(strip)" }
    }
    private static let tabNames=["Tonight","Parks","Plan","Journal"]
    private static func tabState(_ app:XCUIApplication)->TabState {
        let window=app.frame
        func low(_ match:NSPredicate)->[XCUIElement] {
            app.buttons.matching(match).allElementsBoundByIndex
                .filter { $0.exists && !$0.frame.isEmpty && $0.frame.midY>window.maxY-window.height*0.2 && $0.isHittable }
        }
        let found=low(NSPredicate(format:"label IN %@",tabNames))
        let strip=low(NSPredicate(format:"label BEGINSWITH %@","Joshua Tree tonight")).first?.frame ?? .null
        return TabState(names:Set(found.map(\.label)),span:found.reduce(CGRect.null) { $0.union($1.frame) },strip:strip)
    }
    /// The tabs once they meet `done` and hold still for one more look (so a bar caught mid-animation is
    /// not measured), or the last seen when `timeout` runs out.
    private static func tabState(_ app:XCUIApplication,timeout:TimeInterval,until done:(TabState)->Bool)->TabState {
        let deadline=Date.now.addingTimeInterval(timeout)
        var last=tabState(app)
        while Date.now<deadline {
            Thread.sleep(forTimeInterval:0.3)
            let now=tabState(app)
            if done(now), now.names == last.names, now.span == last.span, now.strip == last.strip { return now }
            last=now
        }
        return last
    }
    /// The full bar at rest: the span of all four tabs, once they all show and hold still.
    private static func fullBarSpan(_ app:XCUIApplication,timeout:TimeInterval)->CGRect {
        let rest=tabState(app,timeout:timeout) { $0.names == Set(tabNames) }
        XCTAssertEqual(rest.names,Set(tabNames),"Tonight did not open with the full tab bar: \(rest)")
        return rest.span
    }
    /// Waits until the screen holds still: two captures half a second apart are the same, so no
    /// count-up, loader, scroll or bar animation is running when the audit walks the screen (an audit of
    /// a moving screen is slower and can time out on a loaded simulator). Gives up after `timeout` and
    /// audits anyway: a screen that never rests (a turning sky) is still audited, as before.
    private static func settle(_ app:XCUIApplication,timeout:TimeInterval=6) {
        let deadline=Date.now.addingTimeInterval(timeout)
        var last=app.screenshot().pngRepresentation
        while Date.now<deadline {
            Thread.sleep(forTimeInterval:0.5)
            let now=app.screenshot().pngRepresentation
            if now == last { return }
            last=now
        }
        print("AUDITSETTLE|still moving after \(Int(timeout)) s")
    }
    /// The audit types the full audit runs on iOS, one by one: together exactly `.all` there.
    private static let auditParts:[(name:String,type:XCUIAccessibilityAuditType)]=[
        ("contrast",.contrast),("elementDetection",.elementDetection),("hitRegion",.hitRegion),
        ("sufficientElementDescription",.sufficientElementDescription),("dynamicType",.dynamicType),
        ("textClipped",.textClipped),("trait",.trait),
    ]
    /// "Audit failed to complete in time": the audit itself gave up, which says nothing about the screen.
    private static func timedOut(_ error:Error)->Bool {
        let error=error as NSError
        return error.domain=="com.apple.xcode.xctest.accessibilityAudit" && error.code == -56
    }
    /// Audits the screen the app shows now; returns the findings that are not known false positives.
    /// When every finding is about an element that no longer exists by the time it is reported (no
    /// element, no frame), the screen is audited once more after it settles and that pass decides: on
    /// iOS 26.5 the minimised pass sometimes catches the system tab bar re-expanding under the audit's
    /// own probing, and the views in flight report "no description" (2026-10-09; the tree at that moment
    /// held only labelled app elements). A finding that is still there the second time fails.
    ///
    /// A full audit that times out (seen on a loaded simulator, never alone) is not retried whole: the
    /// screen is left to settle and audited again one audit type at a time, every type the full audit
    /// covers, each a smaller walk that fits the audit's time limit. A part that times out gets one more
    /// try after the screen settles again; a second timeout fails, unless the caller passes `relaunch`
    /// (the minimised pass): then the app is started afresh in the same state, the bars are measured
    /// again, and the part gets a last try after the screen settles; a third timeout fails. Findings are
    /// never retried away: what the timed-out walks reported stays in the list, once each.
    private func auditOpen(_ app:XCUIApplication,screen:String,state:String,pass:String,retry:Bool=true,relaunch:(()->Void)?=nil) throws->[String] {
        var failures:[String]=[]
        var unresolved:Set<String>=[]
        let window=app.frame
        // Field mode's milestones fade into the dark above the eye's clock and footer (a scroll-edge fade, by
        // design): the lowest 30% of the window, where cards scroll out under the clock.
        let fieldFade=screen=="field" ? CGRect(x:0,y:window.height*0.7,width:window.width,height:window.height*0.3) : .null
        var tabBar=CGRect.null, navigationBar=CGRect.null, footField=CGRect.null
        var barLabels:Set<String>=[]
        // Measured again after a relaunch, so findings are excused against the bars of the screen the audit walks.
        func measureBars() {
            tabBar=app.tabBars.firstMatch.exists ? app.tabBars.firstMatch.frame : .null
            navigationBar=app.navigationBars.firstMatch.exists ? app.navigationBars.firstMatch.frame : .null
            // What the navigation bar itself shows (its title, search field, buttons), so the bar's own text is never
            // mistaken for page content scrolled under it.
            barLabels=navigationBar.isNull ? [] : Set(app.navigationBars.firstMatch.descendants(matching:.any).allElementsBoundByIndex.map(\.label).filter { !$0.isEmpty })
            // A field held to the foot of the page (Ask Nyx's question): content scrolling under it and the edge effect
            // above it (about 28 pt) is dimmed by design, as under the tab bar. Found on iPad at AX5 (2026-10-09), where
            // the tab bar sits at the top and a citation passed under the field.
            let footInput=[app.textViews.firstMatch,app.textFields.firstMatch].first { $0.exists && !$0.frame.isEmpty && $0.frame.minY>window.height/2 }
            footField=footInput.map { CGRect(x:0,y:$0.frame.minY-28,width:window.width,height:window.height-$0.frame.minY+28) } ?? .null
            // The bars each pass measured against, so a finding near an edge can be read in context.
            print("AUDITBARS|\(pass)|\(state)|\(screen)|tabBar \(tabBar)|navigationBar \(navigationBar)|window \(window)")
        }
        measureBars()
        let handler:(XCUIAccessibilityAuditIssue) throws->Bool = { issue in
            let frame=issue.element?.frame ?? .null
            let label=issue.element?.label ?? ""
            let line="AUDIT|\(pass)|\(state)|\(screen)|\(issue.auditType.rawValue)|\(issue.compactDescription)|'\(label)'|\(frame)"
            print(line)
            if Self.isKnownFalsePositive(issue,screen:screen,pass:pass,frame:frame,window:window,tabBar:tabBar,navigationBar:navigationBar,barLabels:barLabels,footField:footField) { return true }
            if !fieldFade.isNull, frame.intersects(fieldFade), issue.auditType == .contrast || issue.auditType == .textClipped { return true }
            failures.append(line)
            if issue.element==nil { unresolved.insert(line) }
            return true // collect everything; fail once at the end with the full list
        }
        do { try app.performAccessibilityAudit(for:.all,handler) } catch where Self.timedOut(error) {
            print("AUDITTIMEOUT|\(pass)|\(state)|\(screen)|all")
            // What the timed-out walk reported is found again by the parts below.
            failures=[]; unresolved=[]
            Self.settle(app)
            for part in Self.auditParts {
                do { try app.performAccessibilityAudit(for:part.type,handler) } catch where Self.timedOut(error) {
                    print("AUDITTIMEOUT|\(pass)|\(state)|\(screen)|\(part.name)")
                    Self.settle(app)
                    do { try app.performAccessibilityAudit(for:part.type,handler) } catch where Self.timedOut(error) && relaunch != nil {
                        print("AUDITRELAUNCH|\(pass)|\(state)|\(screen)|\(part.name) timed out twice")
                        relaunch?()
                        measureBars()
                        Self.settle(app)
                        try app.performAccessibilityAudit(for:part.type,handler)
                    }
                }
            }
        }
        // A part tried more than once may report the same finding more than once: once each.
        var listed:Set<String>=[]
        failures=failures.filter { listed.insert($0).inserted }
        if retry, !failures.isEmpty, failures.allSatisfy(unresolved.contains) {
            print("AUDITRETRY|\(pass)|\(state)|\(screen)|\(failures.count) findings without an element")
            sleep(2)
            return try auditOpen(app,screen:screen,state:state,pass:pass,retry:false,relaunch:relaunch)
        }
        // The screen as the audit left it, so a finding can be read against the pixels it was measured on.
        if !failures.isEmpty {
            let shot=XCTAttachment(screenshot:app.screenshot()); shot.name="audit-\(pass)-\(state)-\(screen)"; shot.lifetime = .keepAlways; add(shot)
        }
        return failures
    }

    /// Elements the audit calls "partially" Dynamic Type, each checked by hand at AX5 (screen, label
    /// prefix). Replaces a blanket exemption, so a new element that stops scaling fails the audit.
    /// An empty label matches only an element without one.
    private static let partialDynamicType:[(screen:String,label:String)]=[
        // The park's name in the navigation bar once the serif title scrolls away: a system bar, which caps its own type.
        ("detail","Joshua Tree"),
        // Plan's park menu steps from largeTitle down to title2 at accessibility sizes, by design, so long names wrap
        // in two lines rather than six; title2 still grows to about 42 pt at AX5 (checked in a system AX5 capture).
        ("plan","Joshua Tree"),
        // The same menu under the screen's older route name (`-nyx-screen calendar`).
        ("calendar","Joshua Tree"),
        // Nights I can go: the hero score stops at 150 pt (about three times AX5 body text) so "100" still fits the
        // width; "#" matches a label of digits only. Checked in a system AX5 capture (2026-10-08).
        ("trip","#"),
        // Plan's best nights: the same hero numeral, capped the same way.
        ("best","#"),
        // The next meteor shower: the same hero (`BestNightHero`); "68" stands 158 pt wide in the audit's own AX5 capture (2026-12-21).
        ("shower","#"),
        // An unlabelled element of the system search bar (no frame; reported at AX5 only).
        ("parks",""),
    ]
    /// Rows whose "Text clipped" finding was checked on screen and found drawn in full (`isKnownFalsePositive`).
    private static let symbolRows:[(screen:String,label:String)]=[
        ("assistive","Tonight"),("assistive","Saved places"),("assistive","Night vision"),
        ("save-spot","Coordinates"),("save-spot","Use where I am now"),
        ("diagnostics","Copy diagnostic report"),
        // Its neighbour, the same icon-and-title row, reported in both palettes on iOS 27.2 from 2026-12-12 and drawn
        // in full in the audit's own capture (text ends near 257 pt of a frame to 258).
        ("diagnostics","Share diagnostic report"),
    ]
    /// A text's contrast in its own capture: the most common colour (the ground) against the most common colour at
    /// least 3:1 brighter than it (the glyphs' solid core), which must cover 24 pixels or more, so a star or a
    /// glyph's anti-aliased edge cannot stand in for the text. 3:1, not 1.5:1, since 2026-12-12: a dim sky star
    /// (2.05:1) drawn as a solid 100-pixel disc in Plan's "7" outnumbered the thin numeral's 73 core pixels; no
    /// colour under 3:1 could pass as text, so a text that truly fails still fails (nil keeps the finding). Nil for anything but static text or a button, or when
    /// no such colour is found (the audit's finding then stands).
    /// A colour drawn in fewer pixel rows than a fifth of the capture is a rule, not glyphs (2026-12-14): on iPad a credit
    /// row's element is the whole 992-point row, and its hairline divider (#62605C, 3.35:1) outnumbered a short line's
    /// starlight glyphs (18.6:1) by two pixels, 2,980 to 2,978, over 7 rows to the text's 27.
    private static func measuredTextContrast(_ element:XCUIElement,screen:String="")->Double? {
        func unmeasured(_ reason:String)->Double? { print("AUDITUNMEASURED|\(screen)|'\(element.label)'|\(reason)"); return nil }
        guard [.staticText,.button].contains(element.elementType) else { return unmeasured("type \(element.elementType.rawValue)") }
        guard let image=element.screenshot().image.cgImage else { return unmeasured("no capture") }
        let width=image.width, height=image.height
        guard width>0, height>0, let space=CGColorSpace(name:CGColorSpace.sRGB) else { return unmeasured("empty capture") }
        var pixels=[UInt8](repeating:0,count:width*height*4)
        let drawn=pixels.withUnsafeMutableBytes { buffer->Bool in
            guard let context=CGContext(data:buffer.baseAddress,width:width,height:height,bitsPerComponent:8,bytesPerRow:width*4,space:space,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            context.draw(image,in:CGRect(x:0,y:0,width:width,height:height))
            return true
        }
        guard drawn else { return unmeasured("not drawn") }
        // Colours are grouped 16 levels to a channel and measured at each group's mean (2026-12-14): a caption-2 glyph
        // ("/25", "6:53 AM") in an element capture spreads over many near-identical shades, none 24 pixels alone, so the
        // finding stood unmeasured. Grouping can only pull a glyph's colour towards its anti-aliased edge, so it never
        // reads a text brighter than it is.
        struct Tone { var count=0, red=0.0, green=0.0, blue=0.0; var rows=Set<Int>() }
        var tones:[Int:Tone]=[:]
        for i in stride(from:0,to:pixels.count,by:4) {
            let key=Int(pixels[i]>>4)<<8 | Int(pixels[i+1]>>4)<<4 | Int(pixels[i+2]>>4)
            var tone=tones[key,default:Tone()]
            tone.count+=1; tone.red+=Double(pixels[i]); tone.green+=Double(pixels[i+1]); tone.blue+=Double(pixels[i+2])
            tone.rows.insert(i/4/width)
            tones[key]=tone
        }
        func luminance(_ tone:Tone)->Double {
            func linear(_ v:Double)->Double { let c=v/Double(tone.count)/255; return c<=0.04045 ? c/12.92 : pow((c+0.055)/1.055,2.4) }
            return 0.2126*linear(tone.red)+0.7152*linear(tone.green)+0.0722*linear(tone.blue)
        }
        guard let ground=tones.values.max(by:{ $0.count<$1.count }) else { return unmeasured("no ground") }
        let floor=luminance(ground)+0.05
        // Glyphs span at least 10 pixel rows (a fifth of a short capture): a caption-2 numeral at 2x does, a hairline rule does not.
        // A fifth of every capture (until 2026-12-14) left a small numeral in a tall calendar cell unmeasured.
        let lines=max(1,min(10,height/5))
        // A core of 24 pixels, or a fortieth of a small capture (at least 12): a caption-2 numeral is only so big.
        let core=min(24,max(12,width*height/40))
        // The strongest colour with a glyph's rows and core, not the most common (2026-12-14): on the iOS 26 iPad, a short
        // night-vision credit line's anti-aliased red edges (3.69:1) outnumbered its letters (6.86:1, measured by hand in a
        // capture). Stars cannot pass for text here: none spans ten rows. A colour drawn in under a quarter of the pixels of
        // the commonest one (a glass rim, a highlight) is not the letters.
        let candidates=tones.values.filter { (luminance($0)+0.05)/floor>=3 && $0.rows.count>=lines && $0.count>=core }
        let commonest=candidates.map(\.count).max() ?? 0
        guard let glyphs=candidates.filter({ $0.count*4>=commonest }).max(by:{ luminance($0)<luminance($1) }) else {
            return unmeasured("no colour 3:1 over the ground in \(lines)+ rows and \(core)+ px, \(width)x\(height)")
        }
        return (luminance(glyphs)+0.05)/floor
    }
    /// Each exclusion was checked by hand.
    private static func isKnownFalsePositive(_ issue:XCUIAccessibilityAuditIssue,screen:String,pass:String,frame:CGRect,window:CGRect,tabBar:CGRect,navigationBar:CGRect,barLabels:Set<String>,footField:CGRect)->Bool {
        // The tab bar plus the scroll-edge fade the system draws just above it (about 56 pt): content
        // scrolling through that band is dimmed by design, whatever the app's colours.
        // On iPad the tab bar floats at the top of the window and the edge effect runs below it (to about 84 pt).
        let topBar = !tabBar.isNull && tabBar.midY<window.height/2
        // Separate bands, never one union: the bounding box of a top band and a bottom band is the whole
        // window, which would excuse every finding on the page (the minimised pass did until 2026-10-09).
        var fadeZones:[CGRect]=tabBar.isNull ? [] : [tabBar.insetBy(dx:0,dy:-56).offsetBy(dx:0,dy:topBar ? 28 : -28)]
        let navigationFade=navigationBar.isNull ? CGRect.null : CGRect(x:0,y:0,width:window.width,height:navigationBar.maxY+56)
        // iPad: the navigation bar's own scroll-edge effect at the top of the window, whatever the tab bar reports.
        if UIDevice.current.userInterfaceIdiom == .pad, !navigationFade.isNull { fadeZones.append(navigationFade) }
        if !footField.isNull { fadeZones.append(footField) }
        // Tonight scrolled with the tab bar minimised: content passing under the navigation bar's own
        // scroll-edge effect at the top is dimmed by design, as under the tab bar.
        if pass=="minimised", !navigationFade.isNull { fadeZones.append(navigationFade) }
        // iOS 27.3 reports no frame for the minimised bar, so the band above never covers it there: the same band, by the
        // window's foot, as iOS 26 measures it (an 83-point bar and its fade). Tonight's "Starting point" stood behind the
        // strip and the bar (2026-12-21, seen in the audit's own capture). Not for buttons: the strip and the page's own are measured.
        if pass=="minimised", tabBar.isNull, issue.element?.elementType != .button { fadeZones.append(CGRect(x:0,y:window.height-167,width:window.width,height:167)) }
        // The minimised bar and the followed night's strip are what that pass is for: their own controls
        // are measured in full, never excused by the band they sit in.
        let barControl=pass=="minimised" && issue.element?.elementType == .button && !tabBar.isNull && tabBar.contains(frame)
        let visible=frame.isNull ? false : window.contains(frame) && (barControl || !fadeZones.contains { frame.intersects($0) })
        switch issue.auditType {
        case .dynamicType:
            // "Fully unsupported" always fails (the share card's route shows the rendered image, as people
            // receive it, with its spoken summary, so its fixed artwork is no longer live text). At the default
            // size the audit calls dozens of scaling texts "partially unsupported", system controls included
            // (Done, Cancel, Form headers): noise. At AX5, where it matters, only the elements below (each
            // checked in a system AX5 capture) may.
            let label=issue.element?.label ?? ""
            guard issue.compactDescription.contains("partially") else { return false }
            if pass != "ax5" { return true }
            // A system toolbar button in the navigation bar (Done, Cancel): the bar caps its own type, and
            // its buttons are reachable with the Large Content Viewer.
            if issue.element?.elementType == .button, !navigationBar.isNull, frame.intersects(navigationBar) { return true }
            // iPad (2026-10-09): the floating tab bar's four tabs (Tonight, Parks, Plan, Journal) keep their size at AX5,
            // as the system bar does everywhere, and come back with no element or frame: four such findings on each tab's
            // root screen, none elsewhere. Checked in a system AX5 capture of Plan; the bar's sidebar button opens the
            // sidebar, whose rows grow with the text.
            if UIDevice.current.userInterfaceIdiom == .pad, issue.element==nil, frame.isNull { return true }
            return partialDynamicType.contains { entry in
                guard entry.screen==screen else { return false }
                switch entry.label {
                case "": return label.isEmpty
                case "#": return !label.isEmpty && label.allSatisfy(\.isNumber)
                default: return label.hasPrefix(entry.label)
                }
            }
        case .contrast:
            // Text measured against the translucent tab bar, or glass with no element, not against its own background.
            // "Nearly passed" is not a failure; it is measured where a star sits beside small text.
            // Night-vision score numerals: the red is 6.2:1 on black (large text needs 3:1); the audit samples the
            // anti-aliased diagonal of thin serif digits such as "77". Checked by eye in a captured frame.
            let numeral = !(issue.element?.label ?? "").isEmpty && (issue.element?.label ?? "").allSatisfy(\.isNumber)
            // Parks band labels under each score ("Pristine", "Estimate"), in the standard passes only: starlight at 72% on
            // black is about 11:1, and the audit can sample a real star inside the glyph box on some nights. Under Increase
            // Contrast (the AX5 passes) the sky is veiled by half and the stars fainter than about magnitude 3 are gone, so
            // those passes carry no exemption (2026-10-08).
            let bandLabel=pass != "ax5" && ["Pristine","Excellent","Good","Fair","Poor","Estimate"].contains(issue.element?.label ?? "")
            // iOS 27 draws system toolbar buttons (Done, Cancel, Save, Edit) on glass the audit cannot sample;
            // they render light-on-dark and legible (checked by screenshot). iOS 26 passes the same buttons.
            // The same glass, unsampled, on a sheet's own top-corner "Close" (permission explainers), checked by screenshot.
            let toolbarButton=issue.element?.elementType == .button && ((!navigationBar.isNull && frame.intersects(navigationBar)) || (screen.hasSuffix("explainer") && frame.maxY<120))
            // Year recap (2026-10-06): its light serif tile numerals ("7") in night vision and the serif heading over the row of
            // Moons sample as low contrast on the same anti-aliased strokes; starlight on solid indigo is about 13:1, red on
            // night-vision black 6.2:1. Checked by eye in zoomed iOS 27 captures in both palettes.
            let recapSerif=screen=="recap" && (numeral || issue.element?.label=="The Moon's phases you met")
            // iPad Learn grid (2026-10-06): the right-hand cards' "2-minute read" captions, starlight at 86% on the indigo
            // panel (about 12:1); the audit samples the glass over the Milky Way behind them. Checked in a zoomed capture.
            let learnCaption=screen=="learn" && (issue.element?.label ?? "").hasSuffix("-minute read")
            // Plan's score under each night (2026-10-08): "77" at 11 pt, starlight at 72% (#B1AEA6) on black is 9.5:1 and
            // night vision's red 5.7:1, measured in the audit's own captures; the audit fails the doubled thin diagonals
            // of "77" only (semibold fails the same way). Checked by eye, zoomed, in both palettes on iOS 27.
            let nightScore=(screen=="calendar" || screen=="plan") && numeral && frame.height<20
            // iOS 26.5 (2026-10-13): the audit's own walk scrolls Parks about 187 pt, leaving rows under the status bar, the
            // navigation bar and its always-shown search field, where the bar's glass dims them by design ("Best Wed · 97"
            // measured 1.50:1 through the search field's glass). Captures before and after the audit: the list at rest
            // starts below the field; afterwards "Darkest tonight first" sits under the status bar. Page content under the
            // bar only; the bar's own title, field and buttons are not excused here. Parks only: its list begins below the
            // field at rest, while other pages (the park's hero) may sit under a clear bar by design and stay measured.
            let underBar=screen=="parks" && !navigationBar.isNull && frame.minY<navigationBar.maxY && !barLabels.contains(issue.element?.label ?? "")
            // iPad Parks (2026-10-22): the caption under the river in the split view's park page, "Cloud forecast" in muted
            // starlight (72%) on the indigo panel, about 9:1. Measured only since the river and its summary became one element;
            // the audit fails it there in the standard pass while passing the same caption on Tonight and the park page, and the
            // fallback finds too few glyph pixels in 12 pt caption type to measure it. Checked in a zoomed iPad Pro 13-inch capture.
            let riverCaption=screen=="parks" && UIDevice.current.userInterfaceIdiom == .pad && issue.element?.elementType == .staticText && issue.element?.label=="Cloud forecast"
            // A control that is switched off ("Use this key" before a key is typed) is dimmed by the system on purpose;
            // WCAG 1.4.3 does not ask inactive controls for contrast. An enabled control is always measured.
            let inactive=issue.element?.elementType == .button && issue.element?.isEnabled == false
            if !visible || underBar || riverCaption || inactive || issue.compactDescription.contains("nearly") || (screen=="parks" && (numeral || bandLabel)) || toolbarButton || recapSerif || learnCaption || nightScore { return true }
            // iPad (2026-10-09): over the real sky the audit misjudges small text it can read in the pixels. Plan's
            // "CA · International Dark Sky Park" captures at 9.6:1 (5.7:1 in night vision) and passes over plain black or
            // with the faint layer off: the Milky Way's glow, one to five levels above black and invisible, outnumbers the
            // glyphs in the audit's own colour count (onboarding's "Skip", 18.6:1 in its capture, the same). So on iPad a
            // text's or a button's finding is measured once more in its own capture, and stands unless its glyphs reach
            // 4.5:1 there (`measuredTextContrast`).
            // iPhone too (2026-10-10): the darkness essay's second paragraph, starlight on black, failed in both palettes
            // while measuring 18.6:1 in its own capture; the still, seeded stars behind the column misled the colour count.
            guard let element=issue.element, let ratio=measuredTextContrast(element,screen:screen) else { return false }
            print("AUDITMEASURED|\(screen)|'\(element.label)'|\(String(format:"%.2f",ratio)):1")
            return ratio>=4.5
        case .textClipped:
            // Scrolled below the fold or behind the tab bar, not truncated; the system search field's placeholder;
            // or PhotosPicker's own "Choose photos" label, which renders in full (checked by screenshot).
            // On iPad the Parks search field sits in the split view's list column; its placeholder is reported as its own element.
            // The DEBUG `light` route (the Sky glow panel pushed alone, no tab bar) opens at the top with its content running
            // on past the home indicator, so whichever line lies across the home-indicator inset (the bottom 34 pt) at rest is
            // reported as clipped by that inset. It renders in full there (capture 2026-10-09) and scrolls clear of it; on the
            // park page the same panel sits mid-page. Clipping only, and only across that inset: contrast there is measured, as
            // is clipping everywhere else on the route. Replaces a 62 pt band that also excused contrast.
            let homeIndicator=CGRect(x:0,y:window.height-34,width:window.width,height:34)
            let pastHomeIndicator=screen=="light" && tabBar.isNull && UIDevice.current.userInterfaceIdiom == .phone && frame.intersects(homeIndicator)
            // iPad Learn grid (2026-10-13): the three-column card's title "Watching a / meteor shower" (the system lifts "meteor"
            // so "shower" is not left alone) gets a frame hugging its wider line, "meteor shower" (New York 20 pt, 136.46 pt),
            // which SwiftUI sets at 136.5 pt on the 2x pixel grid; laid out again in that frame, the audit's own measure pushes
            // "shower" to a third line. Both lines render in full (zoomed iPad Pro 13-inch capture, both palettes). Giving the
            // title the card's width (2026-10-09) and starting it on a whole point did not change the text's own frame.
            // Standard text sizes only: at AX5 the cards stand one to a row, and a clipped title there is measured.
            let learnTitle=screen=="learn" && pass != "ax5" && UIDevice.current.userInterfaceIdiom == .pad && issue.element?.elementType == .staticText && issue.element?.label=="Watching a meteor shower"
            // iPad Your privacy (2026-10-14): the four- and five-line caption under Smoke and haze and under Park alerts, in some
            // runs only (default and night vision), on iOS 27. The audit's own captures show both in full, down to "IP address.";
            // the same quirk as the Learn title. These network captions only, at standard sizes; AX5 still measures them.
            let privacyCaption=screen=="privacy" && pass != "ax5" && UIDevice.current.userInterfaceIdiom == .pad && issue.element?.elementType == .staticText && (issue.element?.label ?? "").hasSuffix("network information such as your IP address.")
            // The `light` route's Protect this sky card (2026-10-21, once it became its own card and moved on screen): the
            // two-line serif "An International Dark Sky Park, certified by DarkSky International." Its second line sets at about
            // 290 of the frame's 299 pt; laid out again by the audit's own measure it takes a third line. Both lines render in
            // full (capture 2026-10-21), and the text grows with its content, so a real third line would show.
            // The same quirk as the Learn title. This line only, at standard sizes; AX5 still measures it.
            let designationLine=screen=="light" && pass != "ax5" && issue.element?.elementType == .staticText && issue.element?.label=="An International Dark Sky Park, certified by DarkSky International."
            // Rows with a leading symbol (2026-10-30): Assistive Access's three choices, Save a spot's "Coordinates" choice and
            // its "Use where I am now" button, and Diagnostics' "Copy diagnostic report". The audit reports each label as
            // clipped in both palettes; every one is drawn in full on one line with room to spare (iPhone 18 Pro captures,
            // both palettes). These labels on these screens only, at standard sizes; AX5 still measures them.
            let symbolRow=pass != "ax5" && Self.symbolRows.contains { $0.screen==screen && $0.label==issue.element?.label }
            // Plan's eyebrow over the park menu at AX5 with Bold Text (2026-10-30, once the Bold Text flag set real bold
            // glyphs): "CA · International Dark Sky Park" sets "CA · International" within a few points of the column, and
            // laid out again by the audit's own measure it takes a third line. Both lines render in full (iPhone 18 Pro
            // capture, AX5, Bold Text, Increase Contrast), and the eyebrow grows with its text (`Eyebrow`), so a real third
            // line would show. The same quirk as the Learn title. This eyebrow on Plan only; the park page's passes.
            let planEyebrow=pass=="ax5" && (screen=="plan" || screen=="calendar") && issue.element?.elementType == .staticText && issue.element?.label=="CA · International Dark Sky Park"
            // Your privacy's key field (2026-10-31): its prompt is reported as clipped at the standard size in both palettes
            // while drawn whole with room to spare in every language on the narrowest iPhone (SE, iOS 26.5, en/es/de/fr/ja).
            // A one-line field's prompt, never its contents (the field is named by its label for VoiceOver), on that screen
            // only and at standard sizes only, so a longer translation at AX5 is still measured.
            let keyPrompt=screen=="nps-key" && pass != "ax5" && issue.element?.elementType == .secureTextField
            // iPad Parks map at AX5 (2026-12-14): "71 places on this map" under the night, an `Eyebrow` that wraps with
            // vertical `fixedSize` and no line limit, so it cannot be cut. On the wide iPad it sets on one line, its frame
            // hugging it; laid out again by the audit's own measure it wraps. Drawn whole in the audit's own AX5 capture,
            // both palettes. The same quirk as the Learn title; iPhone's AX5 pass measures it and passes.
            let mapCount=screen=="parks-map" && pass=="ax5" && UIDevice.current.userInterfaceIdiom == .pad && issue.element?.elementType == .staticText && (issue.element?.label ?? "").hasSuffix("places on this map")
            // The next meteor shower at AX5 with Bold Text (2026-12-21): "The night to go" over its hero, an `Eyebrow` that wraps
            // with vertical `fixedSize` and no line limit, so it cannot be cut. Drawn whole on one line, 297 of the column's
            // 392 points, in the audit's own iPhone 18 Pro Max capture, both palettes. The same quirk as the map's count.
            // This eyebrow on this screen only.
            let showerEyebrow=screen=="shower" && pass=="ax5" && issue.element?.elementType == .staticText && issue.element?.label=="The night to go"
            return !visible || showerEyebrow || mapCount || pastHomeIndicator || learnTitle || privacyCaption || designationLine || symbolRow || planEyebrow || keyPrompt || issue.element?.elementType == .searchField || issue.element?.label=="Park or state" || (screen=="editor" && issue.element?.label=="Choose photos")
        case .elementDetection:
            // Decorative "NYX" wordmark; the sky map's Canvas-drawn inset names (Alaska, Hawaiʻi, Am. Samoa, Virgin Is.):
            // decoration; each star is a labelled button and the map has a spoken summary.
            // Not the time river (2026-10-22): what was excused on Tonight, the park page, the river route and iPad Parks as
            // its "Canvas-drawn dates" was the summary under the river (the chosen night's date, score and basis), on screen
            // but hidden from accessibility. The river and its summary are now one element, and Tonight, the park page and the
            // river route are measured.
            // iPad Parks still reports five to fifteen element-less findings in its split view (list beside a park's page) in
            // the standard passes, in some runs only, with the river fixed; not identified yet, so the iPad split view keeps
            // the exemption it had since 2026-10-09. The list itself passes on iPhone.
            let padParks=screen=="parks" && UIDevice.current.userInterfaceIdiom == .pad
            // The minimised pass audits the bars over a scrolled page: where a swipe leaves it resting varies by
            // a line (2026-12-12: one swipe in night vision, two in the standard palette), and page text passing
            // sharp behind the inline title reads as text with no element. The bars' own controls stay measured.
            let underBars=pass=="minimised"
            return issue.element==nil && (padParks || underBars || ["onboarding","constellation","journal","recap"].contains(screen))
        default:
            return false
        }
    }
}
