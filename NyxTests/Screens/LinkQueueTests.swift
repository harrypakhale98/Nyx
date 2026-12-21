import Foundation
import Testing
@testable import Nyx

/// A window's links are followed in the order they came, each once, and never while a page over it is opening or closing.
@Suite("Link queue") @MainActor struct LinkQueueTests {
    /// A window whose transitions the test plays: each entry is what one look finds, then at rest.
    private final class Window {
        var looks:[Bool]=[]
        var moving=false
        private(set) var seen=0
        func atRest()->Bool {
            seen+=1
            if moving { return false }
            return looks.isEmpty ? true : looks.removeFirst()
        }
    }
    private func queue(_ window:Window)->LinkQueue { LinkQueue(pause:{ await Task.yield() },atRest:{ window.atRest() }) }
    private func until(_ done:@MainActor ()->Bool) async { for _ in 0..<10_000 where !done() { await Task.yield() } }

    @Test("Nothing is shown until the page opening or closing has finished") func waits() async {
        let window=Window(), links=queue(window)
        window.moving=true
        var shown=false
        links.add { await links.settled(); shown=true }
        await until { window.seen>50 }
        #expect(!shown)
        window.moving=false
        await until { shown }
        #expect(shown)
    }
    @Test("A window at rest for one look only, between a sheet asked for and its opening, is not yet at rest") func everyLook() async {
        let window=Window(), links=queue(window)
        window.looks=[true,false,true,true,false]
        await links.settled()
        #expect(window.seen==5+LinkQueue.looks)
    }
    @Test("Links asked in one breath are followed in order, each once, even when a place takes longer to find") func order() async {
        let window=Window(), links=queue(window)
        var shown:[String]=[]
        links.add { for _ in 0..<30 { await Task.yield() }; await links.settled(); shown.append("jotr"); window.looks=[false,false] }
        links.add { await links.settled(); #expect(window.looks.isEmpty); shown.append("deva") }
        links.add { await links.settled(); shown.append("arch") }
        await until { shown.count==3 }
        #expect(shown==["jotr","deva","arch"])
        // The queue starts again for a link that comes later.
        links.add { await links.settled(); shown.append("zion") }
        await until { shown.count==4 }
        #expect(shown==["jotr","deva","arch","zion"])
    }
    @Test("A page that never finishes its transition costs no later link: the wait has an end") func stuck() async {
        let window=Window(), links=queue(window)
        window.moving=true
        var shown:[String]=[]
        links.add { await links.settled(); shown.append("jotr"); window.moving=false }
        links.add { await links.settled(); shown.append("deva") }
        await until { shown.count==2 }
        #expect(shown==["jotr","deva"] && window.seen==LinkQueue.patience+LinkQueue.looks)
    }
    @Test("A wait given up ends, whatever the window is doing") func givenUp() async {
        let window=Window(), links=queue(window)
        window.moving=true
        let wait=Task { await links.settled() }
        await until { window.seen>3 }
        wait.cancel()
        await wait.value
        #expect(window.moving)
    }
}

/// A month held for a draft or any other sheet is shown once nothing is left over Plan (`RootView.followOnceClear`).
@Suite("A month that waits") struct HeldMonthTests {
    @Test("Only over Plan's first screen, at rest, with nothing above it",arguments:[
        (false,1,false,true),(true,1,false,false),(false,2,false,false),(false,1,true,false),(true,2,true,false)])
    func clear(covered:Bool,pages:Int,moving:Bool,expected:Bool) {
        #expect(HeldMonth.clear(covered:covered,planPages:pages,planMoving:moving)==expected)
    }
}
