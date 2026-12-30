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
    /// A prefilled night (field mode at dawn, a park's page the morning after) opens without the kept
    /// words and never lets them go: closing it, or its words being left empty, keeps the draft for the
    /// next new night. Once it writes words of its own, they are the ones kept, and its to let go.
    @Test func aPrefilledNightLeavesAnotherDraftKept() throws {
        let defaults=isolatedDefaults()
        let first=JournalEditorModel(restoring:false,defaults:defaults)
        first.parkID="jotr"; first.notes="Zodiacal light before dawn"
        first.keep()

        let prefilled=JournalEditorModel(restoring:false,defaults:defaults)
        prefilled.parkID="deva"; prefilled.markClean()
        #expect(!prefilled.restored && prefilled.notes.isEmpty)
        prefilled.forgetKept()
        let next=JournalEditorModel(defaults:defaults)
        #expect(next.restored && next.notes == "Zodiacal light before dawn")

        let writing=JournalEditorModel(restoring:false,defaults:defaults)
        writing.parkID="deva"; writing.notes="Clouds by midnight"
        writing.keep()
        writing.forgetKept()
        #expect(!JournalEditorModel(defaults:defaults).restored)
    }
    /// An entry's page hears its entry deleted by a save elsewhere (another iPad window shares the
    /// store), and only that entry.
    @Test func anEntryPageHearsItsEntryDeleted() throws {
        let context=ModelContext(try #require(JournalStore.open(inMemory:true).container))
        let entry=JournalEntry(date:.now,parkID:"jotr"), other=JournalEntry(date:.now,parkID:"deva")
        context.insert(entry); context.insert(other)
        try context.save()
        let id=entry.persistentModelID, otherID=other.persistentModelID
        final class Heard: @unchecked Sendable { var mine=false, others=false }
        let heard=Heard()
        // Heard as it is posted, on the saving thread.
        let observer=NotificationCenter.default.addObserver(forName:ModelContext.didSave,object:nil,queue:nil) { note in
            if JournalDetailView.deleted(id,in:note) { heard.mine=true }
            if JournalDetailView.deleted(otherID,in:note) { heard.others=true }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        context.delete(entry)
        try context.save()
        #expect(heard.mine && !heard.others)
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
    /// A new entry's class starts at its place's own estimate, as a kept night's and Siri's do, and goes with the place chosen;
    /// none of that alone makes the form changed. Once the person sets a class it is theirs, whatever place they choose after.
    @Test func aNewEntryStartsAtItsPlacesEstimate() throws {
        let fresh=JournalEditorModel(defaults:isolatedDefaults())
        fresh.startBortle(at:2); fresh.openOnNight(try date("2026-12-10T01:00:00Z"))
        #expect(fresh.observedBortle == 2 && !fresh.hasChanges)
        // Another place is a change, and brings its own class; the first place again is an untouched form again.
        fresh.parkID="cuva"; fresh.startBortle(at:7)
        #expect(fresh.observedBortle == 7 && fresh.hasChanges)
        fresh.parkID=Park.defaultID; fresh.startBortle(at:2)
        #expect(fresh.observedBortle == 2 && !fresh.hasChanges)
        // A place no longer known changes nothing.
        fresh.startBortle(at:nil)
        #expect(fresh.observedBortle == 2 && !fresh.hasChanges)
        fresh.observedBortle=4
        #expect(fresh.bortleChosen && fresh.hasChanges)
        fresh.parkID="cuva"; fresh.startBortle(at:7)
        #expect(fresh.observedBortle == 4)
        // A night kept from its place's page follows it too.
        let prefilled=JournalEditorModel(restoring:false,defaults:isolatedDefaults())
        prefilled.parkID="deva"; prefilled.startBortle(at:1); prefilled.markClean()
        #expect(prefilled.observedBortle == 1 && !prefilled.bortleChosen && !prefilled.hasChanges)
    }
    /// A night brought back and a night being edited keep the class they were written with, whatever place is chosen.
    @Test func aKeptOrEditedNightKeepsItsClass() throws {
        let defaults=isolatedDefaults()
        let first=JournalEditorModel(restoring:false,defaults:defaults)
        first.startBortle(at:2); first.observedBortle=1; first.notes="Zodiacal light before dawn"
        first.keep()
        let restored=JournalEditorModel(defaults:defaults)
        restored.startBortle(at:6)
        #expect(restored.restored && restored.observedBortle == 1 && restored.hasChanges)
        let context=ModelContext(try #require(JournalStore.open(inMemory:true).container))
        let entry=JournalEntry(date:.now,parkID:"jotr",observedBortle:5)
        context.insert(entry)
        let editing=JournalEditorModel(entry:entry,defaults:isolatedDefaults())
        editing.startBortle(at:2)
        #expect(editing.observedBortle == 5 && !editing.hasChanges)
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
