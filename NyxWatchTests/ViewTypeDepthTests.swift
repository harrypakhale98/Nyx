import Testing
@testable import NyxWatch

/// No watch screen or complication nests so deeply that drawing it runs the watch's main thread out of stack (`ViewTypes`).
struct ViewTypeDepthTests {
    /// The rectangular complication crashed at 50, a wide type with thirteen layouts in it.
    private let limit = 45

    @Test func noViewNestsTooDeeplyForTheWatch() {
        let views = ViewTypes.depths()
        #expect(views.contains { $0.name.hasSuffix("WatchComplicationView") })
        for view in views where view.depth > limit {
            Issue.record("\(view.name) nests \(view.depth) types deep, over \(limit). Put `ownType()` round its large parts.")
        }
    }
}
