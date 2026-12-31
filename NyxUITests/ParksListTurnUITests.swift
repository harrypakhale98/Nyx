import XCTest
// Xcode runs App Intents metadata extraction for the UI test bundle too.
import AppIntents

/// A turn of the iPad keeps the Parks list on the row that was being read. The tabs move between the top of
/// the window and the sidebar, which changes the list's top inset, and once the list kept its offset or went
/// back to a row read earlier (`ParksView.keepRow`). Only the screen can prove it: SwiftUI decides what is at
/// the top of a scroll view, and when a turn's changes of size arrive.
@MainActor
final class ParksListTurnUITests:XCTestCase {
    private var app:XCUIApplication { XCUIApplication() }
    private static let row=". Darkness score"

    override func setUp() async throws {
        continueAfterFailure=true
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad,"The tabs move beside the list on iPad only")
    }
    override func tearDown() async throws { XCUIDevice.shared.orientation = .portrait }

    /// Scrolled and left at rest in either orientation, then turned, and turned back.
    func testTheRowBeingReadStaysAtTheTopThroughATurn() throws {
        XCUIDevice.shared.orientation = .landscapeLeft
        let app=app
        app.launchArguments=["-nyx-red-off","-nyx-screen","parks","-nyx-reduce-motion"]
        app.launch()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format:"label CONTAINS %@",Self.row)).firstMatch.waitForExistence(timeout:30),"No parks")
        for (reading,next) in [(UIDeviceOrientation.landscapeLeft,UIDeviceOrientation.portrait),(.portrait,.landscapeLeft),(.landscapeLeft,.portrait)] {
            turn(reading)
            try scroll()
            let before=try tuck()
            turn(next)
            let after=try rest()
            XCTAssertEqual(after.name,before.name,"Turned from \(reading.rawValue): \(before) became \(after)")
            turn(reading)
            let back=try rest()
            XCTAssertEqual(back.name,before.name,"Turned back to \(reading.rawValue): \(before) became \(back)")
        }
    }

    // MARK: Steps

    private struct Top:Equatable { let name:String; let offset:Double; let width:Double }
    private func turn(_ orientation:UIDeviceOrientation) {
        XCUIDevice.shared.orientation=orientation
        let wide=orientation.isLandscape
        let turned=expectation(for:NSPredicate { _,_ in MainActor.assumeIsolated { let frame=XCUIApplication().frame; return (frame.width>frame.height)==wide } },evaluatedWith:nil)
        wait(for:[turned],timeout:15)
    }
    /// A person's drag up the list and its end, away from the row now at the top.
    private func scroll() throws {
        let start=try rest(), list=app.coordinate(withNormalizedOffset:.zero), window=app.frame
        let x=app.searchFields.firstMatch.frame.midX
        list.withOffset(CGVector(dx:x,dy:window.height*0.8)).press(forDuration:0.05,thenDragTo:list.withOffset(CGVector(dx:x,dy:window.height*0.45)),withVelocity:.default,thenHoldForDuration:0.2)
        let top=try rest()
        XCTAssertNotEqual(top.name,start.name,"The list did not scroll, so this test proves nothing")
    }
    /// Nudges the list up until the row above the one being read is nearly all hidden behind the search field,
    /// the case that once brought that hidden row back after a turn (`ParksView.rowToKeep`).
    private func tuck() throws -> Top {
        let list=app.coordinate(withNormalizedOffset:.zero), window=app.frame
        let x=app.searchFields.firstMatch.frame.midX
        for _ in 0..<15 {
            let top=try rest()
            if (4...36).contains(top.offset) { return top }
            list.withOffset(CGVector(dx:x,dy:window.height*0.6)).press(forDuration:0.05,thenDragTo:list.withOffset(CGVector(dx:x,dy:window.height*0.6-37)),withVelocity:.slow,thenHoldForDuration:0.2)
        }
        XCTFail("No row came to rest just under the search field")
        return try rest()
    }
    /// The row being read: the first at least half showing under the list's bar, read until two readings in a row agree.
    private func rest() throws -> Top {
        var last:Top?
        for _ in 0..<40 {
            let now=try top()
            if let now, now == last { return now }
            last=now
            RunLoop.current.run(until:.now.addingTimeInterval(0.2))
        }
        return try XCTUnwrap(last,"The list never came to rest")
    }
    private func top() throws -> Top? {
        let tree=try app.snapshot()
        var rows:[XCUIElementSnapshot]=[], field=CGRect.null
        func walk(_ element:XCUIElementSnapshot) {
            if element.elementType == .searchField { field=field.union(element.frame) }
            if element.elementType == .button, element.label.contains(Self.row) { rows.append(element) }
            element.children.forEach(walk)
        }
        walk(tree)
        guard !field.isNull else { return nil }
        // Just under the search field, where a scroll to a row puts its top.
        let edge=field.maxY+10
        // A row of the list's own column, with at least half of it below the bar.
        return rows.filter { $0.frame.midX>field.minX && $0.frame.midX<field.maxX && $0.frame.midY>edge }.min { $0.frame.minY<$1.frame.minY }
            .map { Top(name:String($0.label.prefix(while:{ $0 != "." })),offset:(($0.frame.minY-edge)).rounded(),width:$0.frame.width.rounded()) }
    }
}
