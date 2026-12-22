import Testing
@testable import Nyx

/// No screen or widget nests so deeply that drawing it runs an iPhone's main thread out of stack (`ViewTypes`).
struct ViewTypeDepthTests {
    /// Plan's month crashed at 120. The deepest screen known to open on an iPhone is the park page, at 79.
    private let limit = 90

    @Test func noViewNestsTooDeeplyForAnIPhone() {
        let views = ViewTypes.depths()
        // Private views count too: it reads them all from the binary.
        #expect(views.count > 300)
        #expect(views.contains { $0.name.hasSuffix("CalendarView") })
        for view in views where view.depth > limit {
            Issue.record("\(view.name) nests \(view.depth) types deep, over \(limit). Put `ownType()` round its large parts.")
        }
    }
}
