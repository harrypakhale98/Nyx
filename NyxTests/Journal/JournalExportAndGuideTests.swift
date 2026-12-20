import CoreHaptics
import Foundation
import SwiftData
import Testing
import UIKit
@testable import Nyx

private func jpeg(_ color: UIColor) throws -> Data {
    try #require(UIGraphicsImageRenderer(size: CGSize(width: 40, height: 30)).image { context in
        color.setFill(); context.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
    }.jpegData(compressionQuality: 0.8))
}

/// The journal's export written to disk, the editor's photo messages, the Moon's touch layers and
/// spoken label, and Ask Nyx's rows built from data rather than from words.
@MainActor struct JournalExportAndGuideTests {
    let parks: [Park]
    init() throws { parks=try ParkData.load() }
    /// 2026-12-01, 21:00 UTC: afternoon in every US park.
    let now=Date(timeIntervalSince1970: 1_796_158_800)

    // MARK: Journal

    /// The year's recap in its season opens on the year it recaps: in the first week of January, the year
    /// just ended, even when a night is already logged in the new one (bug-auditor, round 1: it opened on
    /// the new year's single night). Out of season, or with no night in that year, there is no season.
    @Test func theRecapSeasonOpensOnTheYearJustEnded() throws {
        let zone=try #require(TimeZone(identifier: "America/Denver"))
        let calendar=JournalYear.calendar(zone)
        func day(_ y: Int, _ m: Int, _ d: Int, hour: Int = 12) throws -> Date { try #require(calendar.date(from: DateComponents(year: y, month: m, day: d, hour: hour))) }
        let october=LoggedNight(id: UUID(), date: try day(2026, 10, 9, hour: 22), parkID: "grba", observedBortle: 1, timeZone: zone)
        let newYear=LoggedNight(id: UUID(), date: try day(2027, 1, 2, hour: 22), parkID: "jotr", observedBortle: 2, timeZone: zone)
        let both=[october, newYear]
        // The fixed clock: January 1 to 7, 2027, the recap is 2026's, even with a 2027 night logged.
        #expect(JournalYear.recapSeason(try day(2027, 1, 1, hour: 0), zone: zone, nights: both) == 2026)
        #expect(JournalYear.recapSeason(try day(2027, 1, 7, hour: 23), zone: zone, nights: both) == 2026)
        // The 8th ends the season; December is its own year's.
        #expect(JournalYear.recapSeason(try day(2027, 1, 8, hour: 0), zone: zone, nights: both) == nil)
        #expect(JournalYear.recapSeason(try day(2026, 12, 1), zone: zone, nights: both) == 2026)
        #expect(JournalYear.recapSeason(try day(2026, 11, 30), zone: zone, nights: both) == nil)
        // No night in the year just ended: no season, so the page opens on the newest night's year as before.
        #expect(JournalYear.recapSeason(try day(2027, 1, 3), zone: zone, nights: [newYear]) == nil)
    }

    /// The export written straight to disk, a night's photos at a time, is the same package byte for
    /// byte as the archive made in memory, and it imports.
    @Test func exportOnDiskMatchesTheArchiveAndImports() async throws {
        let schema=Schema(versionedSchema: NyxSchemaV3.self)
        let container=try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        let phone=container.mainContext
        let first=JournalEntry(date: Date(timeIntervalSince1970: 1_790_899_200.6), parkID: "jotr", observedBortle: 2, notes: "Saturn's rings.")
        let second=JournalEntry(date: Date(timeIntervalSince1970: 1_790_999_200), parkID: "deva", notes: "Windy.")
        let third=JournalEntry(date: Date(timeIntervalSince1970: 1_791_099_200), parkID: "grba", notes: "Clear.")
        for entry in [first, second, third] { phone.insert(entry) }
        phone.insert(SavedSpot(id: "pin:00000000-0000-4000-8000-000000000001", name: "Pullout", latitude: 34, longitude: -116, timeZoneID: "America/Los_Angeles", countryCode: "US", region: "CA"))
        try phone.save()
        first.photos=[try jpeg(.orange), try jpeg(.blue)]
        first.orderedPhotos.first?.altText="The Milky Way over Joshua trees."
        third.photos=[try jpeg(.green)]
        try phone.save()
        let moment=Date(timeIntervalSince1970: 1_796_000_000.4)
        let made=JournalArchive.make(from: try phone.fetch(FetchDescriptor<JournalEntry>()), now: moment)
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent("nyx-test-\(UUID().uuidString).nyxjournal", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try await Task.detached { try JournalArchive.write(container, to: folder, now: moment, batch: 1) }.value
        let memory=try made.fileWrapper()
        #expect(try Data(contentsOf: folder.appendingPathComponent("entries.json")) == memory.fileWrappers?["entries.json"]?.regularFileContents)
        let files=try FileManager.default.contentsOfDirectory(atPath: folder.appendingPathComponent("Photos").path)
        #expect(Set(files) == Set(made.photos.keys) && files.count == 3 && made.manifest.format == 2)
        for (name, data) in made.photos { #expect(try Data(contentsOf: folder.appendingPathComponent("Photos").appendingPathComponent(name)) == data) }
        // Read back as the exporter reads it, and imported on another device.
        #expect(try JournalArchive(wrapper: FileWrapper(url: folder, options: [])) == made)
        let other=ModelContext(try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)))
        let prepared=try JournalImport.read(folder)
        #expect(try await prepared.merge(into: other, batch: 2).added == 3)
        let imported=try #require(try other.fetch(FetchDescriptor<JournalEntry>()).first { $0.id == first.id })
        #expect(imported.photos.count == 2 && imported.orderedPhotos.first?.altText == "The Milky Way over Joshua trees.")
        // Staged for the exporter in a folder of its own, cleared when asked.
        let staged=try await Task.detached { try JournalExport.stage(container, now: moment) }.value
        #expect(staged.deletingLastPathComponent().path == JournalExport.folder.path)
        #expect(FileManager.default.fileExists(atPath: staged.appendingPathComponent("entries.json").path))
        JournalExport.clear(staged)
        #expect(!FileManager.default.fileExists(atPath: staged.path))
        // A package says when it was staged in its name; an hour on, the next export sweeps it.
        let named=JournalExport.folder.appendingPathComponent("1700000000-\(UUID().uuidString).nyxjournal", isDirectory: true)
        #expect(JournalExport.stagedAt(named) == Date(timeIntervalSince1970: 1_700_000_000))
        #expect(JournalExport.stagedAt(JournalExport.folder.appendingPathComponent("leftover")) == nil)
    }
    /// Clearing the picker after a load changes it to an empty pick: that pick loads nothing and
    /// leaves the last load's message ("This photo is too large…") on screen.
    @Test func anEmptyPickKeepsTheMessage() async {
        let editor=JournalEditorModel(defaults: isolatedDefaults())
        editor.error="This photo is too large. Choose a smaller image."
        await editor.load([])
        #expect(editor.error == "This photo is too large. Choose a smaller image." && !editor.loadingPhotos && editor.photos.isEmpty)
    }
    /// A photo removed while a description is being suggested for a later one: the spinner and the
    /// answer move with that photo; an answer for a photo removed meanwhile is dropped.
    @Test func aSuggestionFollowsItsPhoto() async throws {
        let editor=JournalEditorModel(restoring:false, defaults: isolatedDefaults())
        editor.photos=[Data([1]),Data([2]),Data([3])]
        editor.suggestions=[2:"Third"]
        editor.unsuggested=[0]
        let gate=SuggestionGate()
        let asking=Task { await editor.suggest(1) { _ in await gate.answer() } }
        try #require(await yieldUntil { gate.waiting }, "the suggestion never asked")
        #expect(editor.suggesting == [1])
        editor.removePhoto(at:0)
        #expect(editor.suggesting == [0] && editor.suggestions == [1:"Third"] && editor.unsuggested.isEmpty)
        gate.release("A dark ridge")
        await asking.value
        #expect(editor.suggesting.isEmpty && editor.suggestions == [0:"A dark ridge",1:"Third"])
        // The photo itself removed while asked about: nothing lands on another photo.
        let again=Task { await editor.suggest(1) { _ in await gate.answer() } }
        try #require(await yieldUntil { gate.waiting }, "the suggestion never asked")
        editor.removePhoto(at:1)
        gate.release("Gone")
        await again.value
        #expect(editor.suggesting.isEmpty && editor.suggestions == [0:"A dark ridge"] && editor.photos == [Data([2])])
    }

    // MARK: Moon by touch

    /// A pattern's intensity curve scales every event in it, so the hum's curve sits on a layer of
    /// its own and the taps and swells keep their strength.
    @Test func humCurvesNeverDimTheTaps() throws {
        let texture=MoonTexture.moon(illumination: 0.5, waxing: true)
        let layers=MoonHaptics.layers(texture)
        #expect(layers.count == 2)
        for layer in layers where !layer.curves.isEmpty { #expect(layer.events.allSatisfy { $0.type == .hapticContinuous } && layer.events.count == 1) }
        let taps=try #require(layers.first { $0.curves.isEmpty })
        #expect(taps.events.count == texture.taps.count && taps.events.allSatisfy { $0.type == .hapticTransient })
        #expect(MoonHaptics.layers(MoonTexture.moon(illumination: 0, waxing: true)).count == 1)

        let jotr=try park("jotr")
        let night=NightPlanner(forecasts: [:]).night(jotr, on: jotr.currentNight(at: now), now: now)
        let touch=NightTouch(NightSonification(park: jotr, sky: night.sky))
        let night24=MoonHaptics.layers(touch)
        let hum=try #require(night24.first { !$0.curves.isEmpty })
        #expect(hum.events.count == 1 && hum.curves.count == MoonHaptics.humCurves(touch).count)
        let marks=night24.filter { $0.curves.isEmpty }
        #expect(marks.flatMap(\.events).count == touch.taps.count+touch.swells.count)
    }
    /// A Moon with no lit side to see is not said to be lit from one.
    @Test func aNewMoonHasNoLitSide() {
        let new=MoonGeometry(phaseAngle: .pi, brightLimb: 0, north: 0, librationLongitude: 0, librationLatitude: 0, waxing: true)
        #expect(!MoonView.label(new).contains("lit from") && MoonView.label(new).hasSuffix(", 0 percent lit"))
        #expect(!MoonView.label(new, moment: "at 9:00 PM").contains("lit from") && MoonView.label(new, moment: "at 9:00 PM").hasSuffix("as seen at 9:00 PM"))
        let crescent=MoonGeometry(phaseAngle: 2.5, brightLimb: 0, north: 0, librationLongitude: 0, librationLatitude: 0, waxing: true)
        #expect(MoonView.label(crescent).contains("lit from the top"))
    }

    // MARK: Ask Nyx

    /// Each record carries its place, night and score as data, so its row needs no English words.
    @Test func recordsCarryTheirNightAsData() throws {
        let arch=try park("arch")
        let lookup=NightLookup(parks: parks, forecasts: [:], now: now)
        let night=NightPlanner(forecasts: [:]).night(arch, on: arch.currentNight(at: now), now: now)
        let fact=lookup.fact(night)
        #expect(fact.text == lookup.describe(night) && fact.place?.id == "arch" && fact.night == night.id && fact.score == night.score.value && fact.band == night.score.band.label)
        // A record worded in Japanese, with its full-width semicolons and its own word for tonight, still makes the right row.
        let japanese=GuideRecord(GuideFact(text: "アーチーズ；12月1日（火）（2026-12-01）；スコア94/100 最高；雲の予報なし", place: arch, night: night.id, score: 94, band: "最高"))
        #expect(japanese.park?.id == "arch" && japanese.night == night.id && japanese.score == 94 && japanese.band == "最高" && japanese.line.isEmpty)
        let start=GuideRecord(GuideFact(text: "Starting point: Chicago, IL. Distances are straight-line estimates."))
        #expect(start.park == nil && start.score == nil && start.line.hasPrefix("Starting point"))
        // Parks near: the distance and tonight's night come with the record.
        let near=try #require(lookup.parksNearFacts(park: "Arches", radius: 150, system: .miles).first { $0.place != nil })
        let row=GuideRecord(near)
        #expect(row.detail?.contains("miles straight-line from Arches") == true && near.text.contains(row.detail ?? "-") && row.night != nil && row.score != nil)
        // What's up: each sky event is about that night at that park, its own line the event alone.
        let sky=lookup.whatsUpFacts(park: "Arches", on: "tonight")
        #expect(sky.first?.score != nil && sky.dropFirst().allSatisfy { $0.place?.id == "arch" && $0.night == sky.first?.night && $0.line != nil && $0.score == nil })
        #expect(lookup.whatsUp(park: "Arches", on: "tonight") == sky.map(\.text))
        // The ledger keeps the data beside the words it numbers.
        let ledger=GuideLedger(firstID: 2)
        #expect(ledger.add([fact]) == "ID 2: \(fact.text)" && ledger.facts == [fact] && ledger.all == [fact.text])
        #expect(OnDeviceGuide.recordPlace("アーチーズ；12月1日") == "アーチーズ")
    }
    /// Fitting records or notes to the model's context takes a handful of token counts, not one per item.
    @Test func fittingTakesAFewCountsNotOneEach() async {
        var calls=0
        #expect(await OnDeviceGuide.most(200, least: 0) { calls+=1; return $0<=37 } == 37)
        #expect(calls<=10)
        calls=0
        #expect(await OnDeviceGuide.most(50, least: 1) { calls+=1; return $0<=50 } == 50)
        #expect(calls == 1)
        #expect(await OnDeviceGuide.most(50, least: 1) { _ in false } == 1)
        #expect(await OnDeviceGuide.most(0, least: 0) { _ in false } == 0)
    }
    /// The year's few words may repeat a number from the notes the model was given.
    @Test func reflectionsMayQuoteTheNotes() {
        let facts=["Nights out: 3", "Darkest sky: Great Basin, Bortle 1"]
        #expect(OnDeviceGuide.reflectionGrounded("You counted 40 meteors at Great Basin.", facts: facts, notes: ["Saw 40 meteors before midnight."]))
        #expect(!OnDeviceGuide.reflectionGrounded("You counted 40 meteors at Great Basin.", facts: facts, notes: ["Cold and clear."]))
        #expect(!OnDeviceGuide.reflectionGrounded("What a year!", facts: facts, notes: []))
    }
}
/// Holds a suggested description until the test lets it through.
@MainActor private final class SuggestionGate {
    private var held: CheckedContinuation<String?, Never>?
    var waiting: Bool { held != nil }
    func answer() async -> String? { await withCheckedContinuation { held=$0 } }
    func release(_ line: String?) { held?.resume(returning: line); held=nil }
}
