import Foundation
import Testing
@testable import Nyx

/// A journal file opened from Files is asked about once, in one window that is still open, and never lost behind
/// another page or another window.
@Suite("Journal files opened from Files") @MainActor struct JournalFileTests {
    @MainActor private final class Window {
        var closed=false
        /// What stands over the tabs, bottom first: a page gives way only with nothing above it.
        var over:[String]=[]
        private(set) var shown=0
        var id:ObjectIdentifier { ObjectIdentifier(self) }
        var journal:JournalWindow {
            JournalWindow(id:id,gone:{ self.closed },clear:{ self.over.isEmpty },settled:{ await Task.yield() },
                          makeWay:{ if self.over == ["page"] { self.over=[] } },show:{ self.shown+=1 },pause:{ await Task.yield() })
        }
    }
    private let first=URL(filePath:"/tmp/first.nyxjournal"), second=URL(filePath:"/tmp/second.nyxjournal")
    private func model(_ name:String)->PlanModel {
        PlanModel(weather:WeatherService(transport:StubHTTP([:]),persist:false),parkStore:ParkStore(transport:StubHTTP([:]),persist:false),
                  detail:ForecastDetailService(transport:StubHTTP([:]),persist:false),aurora:Offline.aurora,defaults:isolatedDefaults("journal-\(name)"))
    }
    private func until(_ done:()->Bool) async { for _ in 0..<2_000 where !done() { await Task.yield() } }
    /// Opened, as `RootView.openJournal` does.
    private func open(_ file:URL,in window:Window,_ model:PlanModel)->Task<Void,Never> {
        model.waitingJournals.append(file)
        return Task { await model.offerJournal(file,in:window.journal) }
    }
    private func take(_ file:URL,in window:Window,_ model:PlanModel) { model.takeJournal(file,in:window.id,gone:{ window.closed }) }

    @Test("A question left up in one window never holds up a file opened in another") func windowsAskApart() async {
        let model=model("apart"), hidden=Window(), other=Window()
        take(first,in:hidden,model)
        let opened=open(second,in:other,model)
        defer { opened.cancel() }
        await until { model.offeredJournal != nil }
        #expect(model.offeredJournal?.file == second && other.shown == 1)
        take(second,in:other,model)
        #expect(Set(model.heldJournals) == [first,second],"The inbox sweep would clear one of them")
    }
    @Test("Only the window a file is offered to takes it") func offeredToOneWindow() async {
        let model=model("one"), own=Window(), other=Window()
        await model.offerJournal(first,in:own.journal)
        #expect(model.journalOffered(to:own.id) == first && model.journalOffered(to:other.id) == nil)
    }
    @Test("Two files in one window are asked about one at a time") func oneAtATime() async {
        let model=model("two"), own=Window()
        take(first,in:own,model)
        let opened=open(second,in:own,model)
        defer { opened.cancel() }
        await until { model.offeredJournal != nil }
        #expect(model.offeredJournal == nil && model.waitingJournals == [second],"Asked about two files at once")
        model.finishJournal(first,in:own.id)
        await until { model.offeredJournal != nil }
        #expect(model.offeredJournal?.file == second && model.waitingJournals.isEmpty)
    }
    @Test("A window that closes while it asks lets go of its file") func askingWindowCloses() {
        let model=model("asking"), asked=Window()
        take(first,in:asked,model)
        model.releaseClosedJournals()
        #expect(model.heldJournals == [first],"Let go of by a window still open")
        asked.closed=true
        model.releaseClosedJournals()
        #expect(model.heldJournals.isEmpty && model.strayJournals.isEmpty)
    }
    @Test("An import under way outlives its window, and the next file waits for it") func importCarriesOn() async {
        let model=model("merging"), asked=Window(), other=Window()
        take(first,in:asked,model)
        await model.beginJournalMerge(first,in:asked.id)
        asked.closed=true
        let opened=open(second,in:other,model)
        defer { opened.cancel() }
        await until { model.offeredJournal != nil }
        #expect(model.offeredJournal == nil && model.askedJournals.map(\.file) == [first] && model.waitingJournals == [second])
        // As the import ends (`JournalView.confirmImport`).
        model.mergingJournal=false; model.finishJournal(first,in:asked.id)
        await until { model.offeredJournal != nil }
        #expect(model.offeredJournal?.file == second)
    }
    @Test("Two imports confirmed in two windows run one after the other") func importsInTurn() async throws {
        let model=model("turns"), one=Window(), two=Window()
        take(first,in:one,model); take(second,in:two,model)
        await model.beginJournalMerge(first,in:one.id)
        var began=false
        let next=Task { await model.beginJournalMerge(second,in:two.id); began=true }
        try await Task.sleep(for:.milliseconds(200))
        #expect(!began && model.askedJournals.allSatisfy(\.confirmed))
        // Confirmed, so it goes on though its window closes while it waits its turn.
        two.closed=true
        model.releaseClosedJournals()
        #expect(model.heldJournals == [first,second])
        model.mergingJournal=false; model.finishJournal(first,in:one.id)
        await next.value
        #expect(began && model.mergingJournal)
    }
    @Test("What a draft stood on gives way once the draft closes, never before") func pageUnderADraft() async {
        let model=model("draft"), own=Window()
        own.over=["page","draft"]
        let opened=open(first,in:own,model)
        defer { opened.cancel() }
        await until { model.offeredJournal != nil }
        #expect(own.over == ["page","draft"] && model.offeredJournal == nil)
        own.over=["page"]
        await until { model.offeredJournal != nil }
        #expect(own.over.isEmpty && model.offeredJournal?.file == first && own.shown == 1)
    }
    @Test("A file whose own window closes while it waits is handed on") func waitingWindowCloses() async {
        let model=model("waiting"), own=Window(), other=Window()
        own.over=["draft"]
        let opened=open(first,in:own,model)
        defer { opened.cancel() }
        own.closed=true
        // With its window gone, what is looked at is another window's, with nothing over it.
        own.over=[]
        await until { !model.strayJournals.isEmpty || model.offeredJournal != nil }
        #expect(model.strayJournals == [first] && model.offeredJournal == nil && own.shown == 0)
        #expect(model.waitingJournals == [first],"The inbox sweep would clear it")
        let handedOn=open(first,in:other,model)
        defer { handedOn.cancel() }
        await until { other.shown>0 }
        #expect(model.offeredJournal?.file == first && other.shown == 1)
    }
    @Test("A file offered to a window that closes before taking it is handed on") func offeredWindowCloses() async {
        let model=model("offered"), own=Window()
        await model.offerJournal(first,in:own.journal)
        model.releaseClosedJournals()
        #expect(model.offeredJournal?.file == first,"Let go of by a window still open")
        own.closed=true
        model.releaseClosedJournals()
        #expect(model.offeredJournal == nil && model.strayJournals == [first] && model.waitingJournals == [first])
    }
}
