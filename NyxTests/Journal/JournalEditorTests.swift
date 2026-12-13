import Foundation
import SwiftData
import Testing
@testable import Nyx

/// The journal editor's kept draft and its photos' identities: a night brought back is never lost
/// by the editor opening on last night, and a photo removed takes nothing of the others with it.
@MainActor struct JournalEditorTests {
    /// A night kept when Nyx left the screen comes back with its own date, still a change: Cancel asks
    /// before it goes, a swipe cannot throw it away, and only discarding lets it go.
    @Test func aRestoredDraftKeepsItsDateAndCountsAsAChange() throws {
        let defaults=isolatedDefaults()
        let written=try date("2026-12-08T04:30:00Z"), lastNight=try date("2026-12-10T01:00:00Z")
        let first=JournalEditorModel(restoring:false,defaults:defaults)
        first.date=written; first.parkID="jotr"; first.notes="Zodiacal light before dawn"
        first.keep()

        let restored=JournalEditorModel(defaults:defaults)
        #expect(restored.restored && restored.notes == "Zodiacal light before dawn" && restored.parkID == "jotr")
        #expect(restored.date == written && restored.hasChanges)
        // Opening never moves it to last night or makes its words the starting point.
        restored.openOnNight(lastNight)
        #expect(restored.date == written && restored.hasChanges)
        // Discarded, it is gone: the next editor opens empty.
        restored.forgetKept()
        let next=JournalEditorModel(defaults:defaults)
        #expect(!next.restored && next.notes.isEmpty && !next.hasChanges)
    }
    /// A new, empty entry opens on last night as its starting point; a prefilled or edited night keeps
    /// the date it was given.
    @Test func aNewEntryOpensOnLastNight() throws {
        let lastNight=try date("2026-12-10T01:00:00Z"), chosen=try date("2026-11-20T03:00:00Z")
        let fresh=JournalEditorModel(defaults:isolatedDefaults())
        fresh.openOnNight(lastNight)
        #expect(fresh.date == lastNight && !fresh.hasChanges)
        let prefilled=JournalEditorModel(restoring:false,defaults:isolatedDefaults())
        prefilled.date=chosen; prefilled.markClean()
        prefilled.openOnNight(lastNight)
        #expect(prefilled.date == chosen && !prefilled.hasChanges)
        let context=ModelContext(try #require(JournalStore.open(inMemory:true).container))
        let entry=JournalEntry(date:chosen,parkID:"jotr")
        context.insert(entry)
        let editing=JournalEditorModel(entry:entry,defaults:isolatedDefaults())
        editing.openOnNight(lastNight)
        #expect(editing.date == chosen && !editing.hasChanges)
    }
    /// Each photo keeps one identity while the editor is open: removing one leaves the others' ids,
    /// descriptions and suggestions with them, and a photo added is a change.
    @Test func photosKeepTheirIdentity() {
        let editor=JournalEditorModel(restoring:false,defaults:isolatedDefaults())
        #expect(!editor.hasChanges)
        editor.photos=[Data([1]),Data([2]),Data([3])]
        #expect(editor.hasChanges && editor.photoIDs.count == 3 && Set(editor.photoIDs).count == 3)
        let ids=editor.photoIDs
        editor.descriptions=["Ridge","Telescope","Tent"]
        editor.suggestions=[2:"A tent under the stars"]
        editor.removePhoto(at:0)
        #expect(editor.photoIDs == Array(ids.dropFirst()) && editor.descriptions == ["Telescope","Tent"])
        #expect(editor.photos == [Data([2]),Data([3])] && editor.suggestions == [1:"A tent under the stars"])
        editor.photos.append(Data([4]))
        #expect(editor.photoIDs.prefix(2) == ids.dropFirst() && editor.photoIDs.count == 3 && !ids.contains(editor.photoIDs[2]))
        // A form back where it started is untouched again, whatever photos it held meanwhile.
        editor.removePhoto(at:2); editor.removePhoto(at:1); editor.removePhoto(at:0)
        #expect(editor.photoIDs.isEmpty && !editor.hasChanges)
    }
    /// An entry reopened gives its photos identities from the start; untouched, it has no changes.
    @Test func anEntryOpensWithOneIdentityPerPhoto() throws {
        let context=ModelContext(try #require(JournalStore.open(inMemory:true).container))
        let entry=JournalEntry(date:.now,parkID:"jotr",photos:[Data([1]),Data([2])])
        context.insert(entry)
        let editor=JournalEditorModel(entry:entry,defaults:isolatedDefaults())
        #expect(editor.photoIDs.count == 2 && editor.descriptions == ["",""] && !editor.hasChanges)
        editor.removePhoto(at:1)
        #expect(editor.hasChanges)
    }
}
