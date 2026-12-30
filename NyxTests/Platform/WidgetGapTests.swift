import Foundation
import Testing

/// B-R8 (bug-auditor, 2026-12-15), the half `WristAndWidgetNotesTests` cannot reach. The moments the
/// Tonight widget must redraw at are worked out in `TonightTimeline`, shared with the app and tested
/// there; the provider that has to ask for them (`TonightProvider.timeline`) builds only in the widget
/// extension, which no unit test can call. So its source is read: a moment worked out and never asked
/// for leaves the face up to 59 minutes late, with every other test passing.
struct WidgetGapTests {
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    @Test func theTonightWidgetAsksForEveryMomentItsFaceChanges() throws {
        let source = try String(contentsOf: Self.root.appending(path: "NyxWidgets/NyxWidgetsBundle.swift"), encoding: .utf8)
        let start = try #require(source.range(of: "func timeline(for configuration:TonightWidgetIntent"), "TonightProvider's timeline was not found")
        let end = try #require(source.range(of: "\n    }", range: start.upperBound..<source.endIndex), "the timeline's end was not found")
        // Code only: a name left in a comment is not a call.
        let body = source[start.lowerBound..<end.lowerBound].split(separator: "\n")
            .map { line in line.range(of: "//").map { line[..<$0.lowerBound] } ?? line }.joined(separator: "\n")
        let moments = ["duskWindows": "a promising dusk begins or ends",
                       "turnovers": "a park's night turns over at its sunrise",
                       "ageMoments": "a forecast turns 36 hours old",
                       "showerMoments": "a night is over for a meteor shower as its true darkness ends"]
        for (call, change) in moments.sorted(by: { $0.key < $1.key }) {
            #expect(body.contains("builder.\(call)("), "the Tonight widget has no entry when \(change): its timeline never asks for \(call)")
        }
    }
}
