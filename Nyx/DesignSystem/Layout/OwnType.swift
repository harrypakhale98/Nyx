import SwiftUI

extension View {
    /// This view with its type kept to itself. A screen's whole layout is one Swift type, which the runtime builds by
    /// recursion on the main thread the first time the screen is drawn, and an iPhone or an Apple Watch gives that
    /// thread 1 MB: Plan's month and the watch's rectangular complication nested deeply enough to run out of it and
    /// crash (2.17 (42)). Put it round a screen's large parts, never round each cell of a grid. The part's own type
    /// never changes, so its state, transitions and identity are as they were. `ViewTypeDepthTests` keeps the limit.
    func ownType() -> AnyView { AnyView(self) }
}
