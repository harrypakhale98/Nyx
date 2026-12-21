import UIKit

/// The links, reminders and requests a window was asked to follow, one at a time and in the order they came.
/// Each waits until no page over the window is opening or closing (`settled`), then acts once: UIKit drops a
/// presentation asked of a page in transition, and the link was lost with it. One per window (`SceneCommands`).
@MainActor final class LinkQueue {
    typealias Step=@MainActor ()async->Void
    /// Looks in a row that must find the window at rest. SwiftUI opens or closes a sheet just after its state
    /// changes, so one look could fall between the change and the transition it starts.
    nonisolated static let looks=3
    /// Looks after which a window that never comes to rest is taken as it is (about six seconds in front; none
    /// are spent while the app is suspended, its animations with it). A page stuck in transition, or held half
    /// closed under a finger, may then cost the link that waited on it, never every link after it.
    nonisolated static let patience=100
    /// Nothing over the window is opening or closing.
    private let atRest:@MainActor ()->Bool
    /// Between two looks.
    private let pause:Step
    private var waiting:[Step]=[]
    private var running=false
    init(pause:@escaping Step={ try? await Task.sleep(for:.milliseconds(60)) },atRest:@escaping @MainActor ()->Bool) {
        self.pause=pause; self.atRest=atRest
    }
    /// Follows `step` after every one already waiting. A step that shows something waits for `settled()` itself,
    /// right before it does, since finding its place first can take a moment.
    func add(_ step:@escaping Step) {
        waiting.append(step)
        guard !running else { return }
        running=true
        Task {
            while !waiting.isEmpty { await waiting.removeFirst()() }
            running=false
        }
    }
    /// Returns once nothing over the window is opening or closing, or about to; at once for a task given up, and
    /// at the end of its `patience`.
    func settled() async {
        var calm=0
        for _ in 0..<Self.patience where !Task.isCancelled {
            calm=atRest() ? calm+1 : 0
            if calm>=Self.looks { return }
            await pause()
        }
    }
}
