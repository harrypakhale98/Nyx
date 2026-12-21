import Foundation

/// One window's part in asking about a journal file opened from Files.
@MainActor struct JournalWindow {
    /// Which window (`SceneCommands`, one each).
    var id:ObjectIdentifier?
    /// The window has closed (iPad), so nothing asked in it can be answered any more.
    let gone:@MainActor ()->Bool
    /// In sight, with nothing over its tabs.
    let clear:@MainActor ()->Bool
    /// Returns once nothing over it is opening or closing (`LinkQueue.settled`).
    let settled:@MainActor ()async->Void
    /// Closes what would hide the question, where that leaves nothing over the tabs: never what is being written.
    var makeWay:@MainActor ()->Void={}
    /// Brings its Journal to the front, on the screen that asks.
    let show:@MainActor ()->Void
    /// Between two looks.
    var pause:@MainActor ()async->Void={ try? await Task.sleep(for:.milliseconds(250)) }
}
/// A journal file offered to one window's Journal, or read and asked about there.
@MainActor struct JournalAsk {
    let file:URL
    let window:ObjectIdentifier?
    let gone:@MainActor ()->Bool
    /// The person chose Import.
    var confirmed=false
}
/// Journal files on their way from Files to the Journal's question. Each window asks about one at a time; only the
/// file being offered and an import the person confirmed are shared by them all.
@MainActor extension PlanModel {
    /// Hands `file` to the window's Journal when its turn comes: nothing over `window`, and no other file offered,
    /// being imported, or asked about there. Free twice, either side of a rest, since the last file's "Nights added"
    /// is asked for as its import ends and is not on screen yet. What closed over the window may have left a page
    /// that hides the Journal, so it is asked to make way each time. Where the window closes first, the file goes to
    /// the next one in front (`strayJournals`).
    func offerJournal(_ file:URL,in window:JournalWindow) async {
        while !Task.isCancelled {
            guard !window.gone() else { strayJournal(file); return }
            guard journalFree(in:window.id) else { await window.pause(); continue }
            await window.settled()
            guard !window.gone() else { strayJournal(file); return }
            guard journalFree(in:window.id) else { continue }
            if window.clear() {
                window.show()
                offeredJournal=JournalAsk(file:file,window:window.id,gone:window.gone)
                waitingJournals.removeAll { $0 == file }
                return
            }
            window.makeWay()
            await window.pause()
        }
    }
    /// The file offered to this window, which alone may take it.
    func journalOffered(to window:ObjectIdentifier?)->URL? {
        guard let offer=offeredJournal, offer.window == window, !offer.gone() else { return nil }
        return offer.file
    }
    /// The Journal of a window takes `file`, to read it and ask about it there.
    func takeJournal(_ file:URL,in window:ObjectIdentifier?,gone:@escaping @MainActor ()->Bool) {
        if !askedJournals.contains(where:{ $0.file == file && $0.window == window }) { askedJournals.append(JournalAsk(file:file,window:window,gone:gone)) }
        if offeredJournal?.file == file { offeredJournal=nil }
    }
    /// The person chose Import: the window may close now and the import goes on. Returns once no other import runs.
    func beginJournalMerge(_ file:URL,in window:ObjectIdentifier?) async {
        for index in askedJournals.indices where askedJournals[index].file == file && askedJournals[index].window == window { askedJournals[index].confirmed=true }
        while mergingJournal { try? await Task.sleep(for:.milliseconds(50)) }
        mergingJournal=true
    }
    /// The question about `file` in this window is over: merged, cancelled or unreadable.
    func finishJournal(_ file:URL,in window:ObjectIdentifier?) {
        askedJournals.removeAll { $0.file == file && $0.window == window }
    }
    /// Every file waited on, offered or asked about, in any window: the inbox sweep leaves these alone (`JournalInbox`).
    var heldJournals:[URL] { waitingJournals+askedJournals.map(\.file)+[offeredJournal?.file].compactMap { $0 } }
    /// A window that closed lets go of what it was asking: a question left unanswered is put aside, as Cancel
    /// would (the original stays where it was opened from), and a file offered but not yet taken goes to another
    /// window. An import the person confirmed carries on and ends by itself.
    func releaseClosedJournals() {
        if askedJournals.contains(where:{ !$0.confirmed && $0.gone() }) { askedJournals.removeAll { !$0.confirmed && $0.gone() } }
        if let offer=offeredJournal, offer.gone() { offeredJournal=nil; strayJournal(offer.file) }
    }
    private func journalFree(in window:ObjectIdentifier?)->Bool {
        releaseClosedJournals()
        return offeredJournal == nil && !askedJournals.contains { $0.confirmed || $0.window == window }
    }
    /// `file`'s own window has closed: it is asked about in the next one in front.
    func strayJournal(_ file:URL) {
        if !waitingJournals.contains(file) { waitingJournals.append(file) }
        strayJournals.append(file)
    }
}
