import Foundation
import SwiftData
import Testing
@testable import Nyx

/// The journal's kept draft, as a table: how each kind of editor opens with or without words kept
/// from before (none, under two days old, older, empty), and what each way of leaving does to them
/// (kept on leaving with words, let go when the words are deleted, saved, discarded, cancelled), with
/// the entries stored. The promise: words a person wrote for a new night are never lost by Nyx
/// closing, and never come back once saved, discarded or deleted.
///
/// The two-day expiry reads the real clock (`JournalViews.swift`, `kept.timeIntervalSinceNow`), so the
/// drafts here are kept a day or three days before now: a full day from the line either way. The line
/// itself (exactly two days) needs an injected clock (proposed for interface-engineer).
@MainActor struct JournalDraftTableTests {
    /// A draft as `JournalEditorModel.keep` writes it (`KeptDraft`, key "journalDraft"). Written here
    /// field for field, so a draft kept by an earlier build must still come back.
    private struct Kept: Codable { var date: Date; var parkID: String; var observedBortle: Int; var notes: String; var kept: Date }
    private static let key = "journalDraft"
    private static let written = Date(timeIntervalSince1970: 1_797_120_000) // 2026-12-13, a night already seen

    private static func keep(_ notes: String, daysAgo: Double, in defaults: UserDefaults) throws {
        let draft = Kept(date: written, parkID: "jotr", observedBortle: 2, notes: notes, kept: Date.now.addingTimeInterval(-daysAgo*86_400))
        defaults.set(try JSONEncoder().encode(draft), forKey: key)
    }
    private static func keptNotes(_ defaults: UserDefaults) -> String? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Kept.self, from: $0) }?.notes
    }
    private static func store() throws -> ModelContext { ModelContext(try #require(JournalStore.open(inMemory: true).container)) }
    private static func entries(_ context: ModelContext) throws -> Int { try context.fetchCount(FetchDescriptor<JournalEntry>()) }

    enum Opening: String, CaseIterable { case new, prefilled, editing }
    struct Row: CustomStringConvertible {
        let opening: Opening
        /// Days since the draft was kept, and its words; nil: nothing kept.
        let draft: (days: Double, notes: String)?
        let restored: Bool
        var description: String { "\(opening) with \(draft.map { "a draft \($0.days) days old saying \"\($0.notes)\"" } ?? "no draft")" }
    }
    /// Only a new night brings words back, and only words kept under two days ago.
    nonisolated static let openings: [Row] = [
        Row(opening: .new, draft: nil, restored: false),
        Row(opening: .new, draft: (1, "Zodiacal light before dawn"), restored: true),
        Row(opening: .new, draft: (3, "Zodiacal light before dawn"), restored: false),
        Row(opening: .new, draft: (1, ""), restored: false),
        Row(opening: .prefilled, draft: (1, "Zodiacal light before dawn"), restored: false),
        Row(opening: .editing, draft: (1, "Zodiacal light before dawn"), restored: false),
    ]

    private func open(_ opening: Opening, _ defaults: UserDefaults, _ context: ModelContext) -> (JournalEditorModel, JournalEntry?) {
        switch opening {
        case .new: return (JournalEditorModel(defaults: defaults), nil)
        case .prefilled:
            let editor = JournalEditorModel(restoring: false, defaults: defaults)
            editor.parkID = "deva"; editor.markClean()
            return (editor, nil)
        case .editing:
            let entry = JournalEntry(date: Self.written, parkID: "grba", notes: "Saved before.")
            context.insert(entry)
            return (JournalEditorModel(entry: entry, defaults: defaults), entry)
        }
    }

    @Test(arguments: openings) func opening(_ row: Row) throws {
        let defaults = isolatedDefaults("draft-\(row.opening)-\(row.draft?.days ?? -1)-\(row.draft?.notes.count ?? -1)")
        if let draft = row.draft { try Self.keep(draft.notes, daysAgo: draft.days, in: defaults) }
        let context = try Self.store()
        let (editor, entry) = open(row.opening, defaults, context)
        #expect(editor.restored == row.restored, "\(row)")
        if row.restored {
            // Its words, place and own date come back, and they are a change: Cancel asks before they go.
            #expect(editor.notes == row.draft?.notes && editor.parkID == "jotr" && editor.observedBortle == 2 && editor.date == Self.written && editor.hasChanges, "\(row)")
        } else {
            #expect(!editor.hasChanges, "\(row)")
            #expect(editor.notes == (entry?.notes ?? ""), "\(row)")
        }
        // Opening never writes or clears a draft on its own; only an expired one is ignored, not deleted.
        #expect(Self.keptNotes(defaults) == row.draft?.notes, "\(row)")
    }

    enum Leaving: String, CaseIterable { case keepWords, deleteWords, save, discard, cancelUntouched }
    /// What each way of leaving does, for each kind of editor, starting with a draft under two days old
    /// that a new editor brings back. `JournalEditorView.keepDraft` and `discard` are the view's rules
    /// (leaving keeps words, deleted words are let go, discarding a new night lets its draft go); they are
    /// written out here as the view applies them.
    @Test(arguments: Opening.allCases, Leaving.allCases) func leaving(_ opening: Opening, _ leaving: Leaving) async throws {
        let defaults = isolatedDefaults("leave-\(opening)-\(leaving)")
        try Self.keep("Zodiacal light before dawn", daysAgo: 1, in: defaults)
        let context = try Self.store()
        let (editor, entry) = open(opening, defaults, context)
        let before = try Self.entries(context)
        let isNew = entry == nil
        switch leaving {
        case .keepWords:
            editor.notes = opening == .editing ? "Edited." : "Clouds by midnight"
            if isNew, editor.hasChanges, !editor.notes.isEmpty { editor.keep() } else if isNew { editor.forgetKept() }
        case .deleteWords:
            editor.notes = ""
            if isNew, editor.hasChanges, !editor.notes.isEmpty { editor.keep() } else if isNew { editor.forgetKept() }
        case .save:
            if editor.notes.isEmpty { editor.notes = "Clouds by midnight" }
            #expect(await editor.save(context: context, existing: entry))
        case .discard, .cancelUntouched:
            if leaving == .discard { editor.notes = "Something else" }
            if isNew { editor.forgetKept() }
        }
        let kept = Self.keptNotes(defaults), after = try Self.entries(context)
        let label = "\(opening), \(leaving)"
        switch (opening, leaving) {
        case (.new, .keepWords): #expect(kept == "Clouds by midnight", "\(label)")
        case (.prefilled, .keepWords): #expect(kept == "Clouds by midnight", "\(label): the prefilled night's own words are now the ones kept")
        case (.new, .deleteWords), (.new, .save), (.new, .discard), (.new, .cancelUntouched):
            // The words it brought back are its own to let go.
            #expect(kept == nil, "\(label)")
        case (.prefilled, .deleteWords), (.prefilled, .save), (.prefilled, .discard), (.prefilled, .cancelUntouched):
            // A prefilled night never saw the kept words, so it never throws them away.
            #expect(kept == "Zodiacal light before dawn", "\(label)")
        case (.editing, _):
            // Editing a stored night keeps no draft and never touches another night's.
            #expect(kept == "Zodiacal light before dawn", "\(label)")
        }
        // Only saving stores, and a saved edit changes its entry rather than adding one.
        #expect(after == before + (leaving == .save && isNew ? 1 : 0), "\(label): \(before) → \(after)")
    }

    /// Two new-night editors open at once (two iPad windows): the second brings back the first's kept
    /// words and saves them; the first, still open, keeps its words again when it leaves. Nothing
    /// written is lost, and the saved night is stored once.
    @Test func twoEditorsOnOneStore() async throws {
        let defaults = isolatedDefaults()
        let context = try Self.store()
        let first = JournalEditorModel(defaults: defaults)
        first.notes = "Zodiacal light before dawn"
        first.keep()
        let second = JournalEditorModel(defaults: defaults)
        #expect(second.restored && second.notes == "Zodiacal light before dawn")
        #expect(await second.save(context: context, existing: nil))
        let stored = try Self.entries(context)
        #expect(Self.keptNotes(defaults) == nil && stored == 1)
        first.notes += " and the gegenschein"
        first.keep()
        #expect(Self.keptNotes(defaults) == "Zodiacal light before dawn and the gegenschein")
        // A third editor brings those words back; nothing is stored twice on its own.
        let third = JournalEditorModel(defaults: defaults), storedAfter = try Self.entries(context)
        #expect(third.restored && storedAfter == 1)
    }
}
