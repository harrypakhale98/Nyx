import AppIntents
import CoreSpotlight
import Foundation
import SwiftUI
import Testing
@testable import Nyx

/// Widgets (relevance, month, park cycling), the "Find the best night" intent, Spotlight entities,
/// Ask Nyx's tools and the MetricKit reading: everything the platform surfaces compute.
@MainActor struct PlatformTests {
    let parks: [Park]
    init() throws { parks=try ParkData.load() }
    /// 2026-12-01, 21:00 UTC: afternoon in every US park, so "tonight" is Dec 1 everywhere.
    let now = Date(timeIntervalSince1970: 1_796_158_800)
    /// A full cloud forecast for `days` days from yesterday, clear (5%) unless `cover` says otherwise.
    func forecast(days: Int = 16, cover: Double = 5) -> Forecast {
        let first = (floor(now.timeIntervalSince1970/86400)-1)*86400
        let hours = (0..<(days*24)).map { first+Double($0)*3600 }
        return Forecast(updated: now.addingTimeInterval(-1800), times: hours, clouds: hours.map { _ in cover })
    }
    func night(_ park: Park, offset: Int = 0, value: Int, forecast: Bool) -> Night {
        let sky = AstronomyEngine().conditions(for: park, on: park.date(park.currentNight(at: now), addingDays: offset))
        return Night(park: park, sky: sky, score: DarknessScore(value: value, moonPoints: 30, cloudPoints: forecast ? 20 : nil, bortlePoints: 15, lengthPoints: 10), cloudCover: forecast ? 5 : nil, forecastUpdated: forecast ? now : nil)
    }

    // MARK: Widget relevance

    @Test func duskWindowCoversSunsetToAnHourIntoDarknessOnGoodNights() throws {
        let jotr = try park("jotr")
        let good = night(jotr, value: 72, forecast: true)
        let window = try #require(NightPlanner.duskWindow(good))
        let sunset = try #require(good.sky.sunset), dark = try #require(good.sky.darkStart)
        #expect(window.start == sunset.addingTimeInterval(-90*60))
        #expect(window.end == dark.addingTimeInterval(3600))
        // Fair nights never rise; a moon-and-darkness-only score must reach Excellent.
        #expect(NightPlanner.duskWindow(night(jotr, value: 59, forecast: true)) == nil)
        #expect(NightPlanner.duskWindow(night(jotr, value: 72, forecast: false)) == nil)
        #expect(NightPlanner.duskWindow(night(jotr, value: 80, forecast: false)) != nil)
        // Inside the window the widget's score is the night's; outside it is zero.
        let inside = NightPlanner.relevance(at: sunset, nights: [good])
        #expect(abs(inside.score - 0.72) < 0.0001 && inside.duration == window.end.timeIntervalSince(sunset))
        #expect(NightPlanner.relevance(at: window.start.addingTimeInterval(-60), nights: [good]).score == 0)
        // Two saved parks at dusk together: the better night sets the relevance.
        let both = NightPlanner.relevance(at: sunset, nights: [good, night(jotr, value: 91, forecast: true)])
        #expect(abs(both.score - 0.91) < 0.0001)
    }
    @Test func noDuskWindowWithoutTrueDarkness() throws {
        // Denali in June: no astronomical darkness, so no "go tonight" moment, whatever the score.
        let dena = try park("dena")
        let june = Date(timeIntervalSince1970: 1_782_086_400)
        let sky = AstronomyEngine().conditions(for: dena, on: dena.currentNight(at: june))
        #expect(sky.darkHours == 0)
        let midsummer = Night(park: dena, sky: sky, score: DarknessScore(value: 39, moonPoints: 40, cloudPoints: 25, bortlePoints: 17, lengthPoints: 0), cloudCover: 0, forecastUpdated: june)
        #expect(NightPlanner.duskWindow(midsummer) == nil)
    }

    // MARK: Large widget month

    @Test func monthStartsUnderTonightsWeekdayAndMarksTheBestAndEvents() throws {
        let jotr = try park("jotr")
        let planner = NightPlanner(forecasts: ["jotr": forecast()])
        let clock = ContinuousClock()
        var month: NightPlanner.Month?
        let elapsed = clock.measure { month = planner.month(jotr, at: now, firstWeekday: 1) }
        let result = try #require(month)
        // Measured for the widget's budget: 30+ skies plus shower and eclipse checks, once per night turnover.
        print("Large widget month (jotr, 35 cells, events): \(elapsed)")
        if Bench.enabled { #expect(elapsed < .seconds(2)) }
        #expect(result.nights.count == 35)
        // Tonight is Tuesday, December 1: two blanks under weeks that start on Sunday, one under Monday's.
        #expect(result.nights.prefix { $0 == nil }.count == 2)
        let monday = planner.month(jotr, at: now, events: false, firstWeekday: 2)
        #expect(monday.nights.prefix { $0 == nil }.count == 1 && monday.tonight?.id == jotr.currentNight(at: now))
        #expect(result.tonight?.id == jotr.currentNight(at: now))
        let nights = result.nights.compactMap { $0 }
        #expect(result.best == nights.sorted(by: NightPlanner.better).first?.id)
        // A full forecast for three days, then an early look fading toward the usual clouds;
        // past the forecast's reach (16 days from yesterday), the usual clouds alone.
        #expect(!nights.prefix(3).contains { !$0.score.hasForecast })
        #expect(nights[5].basis.isEarlyLook)
        #expect(nights.suffix(10).allSatisfy { $0.basis == .usual })
        // The Geminids peak (Dec 13-14, 2026) carries the meteor glyph.
        let marked = nights.filter { result.events[$0.id] == .meteors }.map { jotr.isoDay($0.id) }
        #expect(marked.contains { $0.hasPrefix("2026-12-1") })
    }

    // MARK: Cycling saved parks

    @Test func cyclingWalksSavedParksByTonightsScoreThenReturnsToTheBest() throws {
        let suite = "nyx-tests-widget-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let saved = try ["jotr", "grba", "deva"].map(park)
        let snapshot = SavedSkySnapshot(parks: saved, forecasts: [:])
        let planner = NightPlanner(forecasts: [:])
        let tonight = saved.map { planner.night($0, on: $0.currentNight(at: now), now: now) }
        let order = WidgetSelection.ordered(tonight).map(\.park.id)
        let medium = WidgetNightStep.scope(place: nil, family: "medium"), large = WidgetNightStep.scope(place: nil, family: "large")
        #expect(WidgetSelection.pick(tonight, scope: medium, defaults: defaults)?.park.id == order[0])
        var seen: [String] = []
        for _ in 0..<3 {
            WidgetSelection.cycle(snapshot: snapshot, scope: medium, now: now, defaults: defaults)
            seen.append(try #require(WidgetSelection.pick(tonight, scope: medium, defaults: defaults)).park.id)
        }
        #expect(seen == [order[1], order[2], order[0]])
        #expect(WidgetSelection.position(of: try #require(tonight.first { $0.park.id == order[2] }), in: tonight) == 3)
        // Each size keeps its own choice; a size without the button (no scope) stays on the darkest.
        WidgetSelection.cycle(snapshot: snapshot, scope: medium, now: now, defaults: defaults)
        #expect(WidgetSelection.pick(tonight, scope: medium, defaults: defaults)?.park.id == order[1])
        #expect(WidgetSelection.pick(tonight, scope: large, defaults: defaults)?.park.id == order[0])
        #expect(WidgetSelection.pick(tonight, scope: nil, defaults: defaults)?.park.id == order[0])
        // The next day the choice lapses: tomorrow's nights do not match the chosen night.
        let tomorrow = saved.map { planner.night($0, on: $0.date($0.currentNight(at: now), addingDays: 1), now: now) }
        #expect(WidgetSelection.pick(tomorrow, scope: medium, defaults: defaults)?.park.id == WidgetSelection.ordered(tomorrow).first?.park.id)
        // One saved park: nothing to cycle, and no stale choice is kept.
        WidgetSelection.cycle(snapshot: SavedSkySnapshot(parks: [saved[0]], forecasts: [:]), scope: medium, now: now, defaults: defaults)
        #expect(defaults.dictionary(forKey: WidgetSelection.key) == nil)
    }

    // MARK: Find the best night

    @Test func bestNightIsTheHighestScoreInTheRangeAndClamped() throws {
        let jotr = try park("jotr"), grba = try park("grba")
        let planner = NightPlanner(forecasts: ["jotr": forecast()])
        let answer = try #require(BestNightSearch.answer(parks: [jotr, grba], planner: planner, from: now, nights: 14, now: now))
        let all = [jotr, grba].flatMap { planner.nights($0, from: now, count: 14, now: now) }
        // Ranked as every list of nights is: the score with a forecast, the usual clouds without one.
        #expect(answer.best.score.value == all.map(\.score.value).max())
        #expect(answer.ranked.count == 5 && zip(answer.ranked, answer.ranked.dropFirst()).allSatisfy { NightPlanner.better($0, $1) })
        #expect(BestNightSearch.answer(parks: [jotr], planner: planner, from: now, nights: 0, now: now)?.count == 1)
        #expect(BestNightSearch.answer(parks: [jotr], planner: planner, from: now, nights: 99, now: now)?.count == 30)
        #expect(BestNightSearch.answer(parks: [], planner: planner, from: now, nights: 14, now: now) == nil)
        // A night with a forecast outranks an equal rank without one: it is the surer number. (A night
        // without a forecast ranks by its score under the park's usual clouds, `Night.score`.)
        let unsure = night(jotr, offset: 1, value: 80, forecast: false)
        let sure = night(jotr, offset: 3, value: unsure.score.value, forecast: true)
        #expect(NightPlanner.best([unsure, sure])?.id == sure.id)
    }
    /// A picked day is that day's night, whatever the time attached to it: midnight Pacific, or
    /// 9 AM Eastern (before sunrise in California), never starts the night before. A day already
    /// past starts tonight.
    @Test func pickedStartDayIsThatNight() throws {
        let jotr = try park("jotr")
        let planner = NightPlanner(forecasts: [:])
        var pacific = Calendar(identifier: .gregorian); pacific.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        let midnight = try #require(pacific.date(from: DateComponents(year: 2026, month: 12, day: 10)))
        let picked = TripDay(midnight, calendar: pacific)
        #expect(picked.iso == "2026-12-10")
        let answer = try #require(BestNightSearch.answer(parks: [jotr], planner: planner, day: picked, nights: 3, now: now))
        #expect(answer.ranked.allSatisfy { jotr.isoDay($0.id) >= "2026-12-10" })
        #expect(Set(answer.ranked.map { jotr.isoDay($0.id) }) == ["2026-12-10", "2026-12-11", "2026-12-12"])
        let past = try #require(BestNightSearch.answer(parks: [jotr], planner: planner, day: TripDay(year: 2020, month: 1, day: 1), nights: 1, now: now))
        #expect(past.best.id == jotr.currentNight(at: now))
        #expect(BestNightSearch.answer(parks: [jotr], planner: planner, day: nil, nights: 1, now: now)?.best.id == jotr.currentNight(at: now))
    }
    /// A journal entry written after midnight or the next morning belongs to the night before;
    /// one written after sunset, to tonight.
    @Test func journalNightIsTheLastNightBegun() throws {
        let jotr = try park("jotr")
        var pacific = Calendar(identifier: .gregorian); pacific.timeZone = jotr.timeZone
        func at(_ day: Int, _ hour: Int) throws -> Date { try #require(pacific.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))) }
        #expect(jotr.isoDay(jotr.lastNightBegun(at: try at(5, 1))) == "2026-12-04")
        #expect(jotr.isoDay(jotr.lastNightBegun(at: try at(5, 10))) == "2026-12-04")
        #expect(jotr.isoDay(jotr.lastNightBegun(at: try at(5, 21))) == "2026-12-05")
    }
    /// Recorded by voice without a date, a note lands on the night the editor would choose; a date
    /// given is kept as it is.
    @Test func spokenJournalEntryLandsOnTheLastNightBegun() throws {
        let jotr = try park("jotr")
        var pacific = Calendar(identifier: .gregorian); pacific.timeZone = jotr.timeZone
        let late = try #require(pacific.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 1)))
        #expect(jotr.isoDay(JournalAccess.entryDate(nil, park: jotr, now: late)) == "2026-12-04")
        #expect(JournalAccess.entryDate(nil, park: jotr, now: late) <= late)
        #expect(JournalAccess.entryDate(late, park: jotr, now: now) == late)
        #expect(JournalAccess.entryDate(nil, park: nil, now: late) == late)
    }
    /// A spoken answer names a closure from the widgets' copy, else from the last park alerts on
    /// disk while park alerts are on; never for a place the Park Service does not run.
    @Test func spokenAnswersFindCachedClosures() throws {
        let jotr = try park("jotr")
        let cache = ParkAlertsCache(updated: now, alerts: ["jotr": [ParkAlert(id: "1", title: "Heat Danger", description: "", category: "Danger"),
                                                                   ParkAlert(id: "2", title: "Geology Tour Road Closed", description: "", category: "Information")]])
        let closure = IntentClosure.closure(jotr, shared: nil, enabled: true, cached: { _ in cache })
        #expect(closure == ParkAlert(id: "2", title: "Geology Tour Road Closed", description: "", category: "Information").displayTitle(park: jotr))
        #expect(IntentClosure.closure(jotr, shared: nil, enabled: false, cached: { _ in cache }) == nil)
        var saved = SavedSkySnapshot(parks: [jotr], forecasts: [:])
        saved.closures = ["jotr": "Park road closed"]
        saved.closuresUpdated = now
        #expect(IntentClosure.closure(jotr, shared: saved, enabled: true, cached: { _ in cache }) == "Park road closed")
        // Whichever is newer wins: alerts fetched after the widgets' copy that no longer list the
        // closure clear it, and a newer copy stands over older alerts on disk.
        let cleared = ParkAlertsCache(updated: now.addingTimeInterval(3600), alerts: ["jotr": [ParkAlert(id: "1", title: "Heat Danger", description: "", category: "Danger")]])
        #expect(IntentClosure.closure(jotr, shared: saved, enabled: true, cached: { _ in cleared }) == nil)
        saved.closuresUpdated = now.addingTimeInterval(7200)
        #expect(IntentClosure.closure(jotr, shared: saved, enabled: true, cached: { _ in cleared }) == "Park road closed")
        // A copy from before the time was kept defers to the alerts on disk.
        saved.closuresUpdated = nil
        #expect(IntentClosure.closure(jotr, shared: saved, enabled: true, cached: { _ in cleared }) == nil)
        // The time travels with the snapshot.
        var stamped = SavedSkySnapshot(parks: [jotr], forecasts: [:])
        stamped.closuresUpdated = now
        let decoded = try JSONDecoder().decode(SavedSkySnapshot.self, from: try JSONEncoder().encode(stamped))
        #expect(decoded.closuresUpdated == now && decoded.version == SavedSkySnapshot.currentVersion)
        if let abroad = ParkLibrary.catalog().first { #expect(IntentClosure.closure(abroad, shared: nil, enabled: true, cached: { _ in cache }) == nil) }
        let best = try #require(BestNightSearch.answer(parks: [jotr], planner: NightPlanner(forecasts: [:]), from: now, nights: 3, now: now))
        #expect(BestNightSearch.dialog(best, voiceOnly: true, closure: closure).contains(try #require(closure)))
    }
    @Test func bestNightDialogIsHonestAndShorterForVoice() throws {
        let jotr = try park("jotr")
        let planner = NightPlanner(forecasts: [:])
        let answer = try #require(BestNightSearch.answer(parks: [jotr], planner: planner, from: now, nights: 30, now: now))
        let full = BestNightSearch.dialog(answer, voiceOnly: false), voice = BestNightSearch.dialog(answer, voiceOnly: true)
        #expect(full.contains("Joshua Tree") && full.contains("\(answer.best.score.value) out of 100"))
        let basis = try #require(answer.best.noForecastSentence)
        #expect(full.contains(basis) && full.contains("Confirm conditions and park access"))
        #expect(voice.count < full.count && voice.contains(basis))
        // Gates of the Arctic in June: no true darkness, said plainly.
        let gaar = try park("gaar")
        let june = Date(timeIntervalSince1970: 1_782_086_400)
        let polar = try #require(BestNightSearch.answer(parks: [gaar], planner: planner, from: june, nights: 7, now: june))
        #expect(BestNightSearch.dialog(polar, voiceOnly: false).hasPrefix("No true darkness"))
    }
    /// The card says that a park's night sky takes a boat or a plane, and keeps to its height at any text size,
    /// with a closure or without.
    @MainActor @Test func bestNightCardSaysHowABoatParkIsReached() throws {
        func card(_ park: Park, _ size: DynamicTypeSize, closure: String? = nil) throws -> Double {
            let answer = try #require(BestNightSearch.answer(parks: [park], planner: NightPlanner(forecasts: [:]), from: now, nights: 30, now: now))
            let view = BestNightSnippetView(night: answer.best, rank: 0, total: answer.ranked.count, nights: answer.count, following: false, closure: closure).environment(\.dynamicTypeSize, size)
            return UIHostingController(rootView: view).sizeThatFits(in: CGSize(width: 362, height: CGFloat.greatestFiniteMagnitude)).height
        }
        let boats = parks.filter { $0.boatOrPlaneNote != nil }
        #expect(boats.count == 11)
        var road = try park("drto")
        road.access = nil
        #expect(try card(park("drto"), .large) > card(road, .large))
        for place in boats + [try park("jotr")] {
            for size in [DynamicTypeSize.large, .xxxLarge, .accessibility1, .accessibility3, .accessibility5] {
                for closure in [nil, "White Sands National Park closed on Friday December 25 for Christmas",
                                "Park road closed from the visitor center to the summit until further notice, with no access for vehicles, bicycles or people on foot"] {
                    let height = try card(place, size, closure: closure)
                    #expect(height > 100 && height <= 340, "\(place.id), \(size), closure of \(closure?.count ?? 0): \(height) points")
                }
            }
        }
    }
    @Test func snippetBrowsingStepsThroughTheRankedNightsAndWraps() throws {
        let suite = "nyx-tests-browse-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        BestNightBrowse.reset(defaults)
        for expected in [1, 2, 0] { BestNightBrowse.advance(count: 3, defaults); #expect(BestNightBrowse.rank(defaults) == expected) }
    }

    // MARK: Spotlight and App Intents

    @Test func spotlightItemsAreTheParkEntities() throws {
        let items = SpotlightIndexer.items(parks)
        #expect(items.count == parks.count && Set(items.map(\.uniqueIdentifier)) == Set(parks.map(\.id)))
        let jotr = try #require(items.first { $0.uniqueIdentifier == "jotr" })
        #expect(jotr.domainIdentifier == SpotlightIndexer.domain)
        #expect(jotr.attributeSet.title == "Joshua Tree" && jotr.attributeSet.keywords?.contains("dark sky park") == true)
        #expect(try #require(items.first { $0.uniqueIdentifier == "dena" }).attributeSet.keywords?.contains("dark sky park") == false)
        if #available(iOS 27.0, *) {
            #expect(jotr.relatedAppEntityIdentifier == EntityIdentifier(for: ParkEntity.self, identifier: "jotr"))
        }
        let entity = ParkEntity(try park("jotr"))
        #expect(entity.id == "jotr" && entity.name == "Joshua Tree" && entity.state == "CA" && entity.darkSky)
        #expect(entity.attributeSet.contentDescription == jotr.attributeSet.contentDescription)
    }
    @Test func parkQueryFindsParksAndSuggestsAll() async throws {
        let query = ParkQuery()
        #expect(try await query.suggestedEntities().count == parks.count)
        #expect(try await query.entities(matching: "joshua").map(\.id) == ["jotr"])
        #expect(try await query.entities(for: ["grca", "arch"]).map(\.id).sorted() == ["arch", "grca"])
    }
    @Test func openParkRequestIsTakenOnceAndExpires() throws {
        let suite = "nyx-tests-open-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        ParkOpenRequest.post(parkID: "grca", now: now, defaults: defaults)
        #expect(ParkOpenRequest.take(now: now.addingTimeInterval(5), defaults: defaults) == ParkOpenRequest.Pending(parkID: "grca"))
        #expect(ParkOpenRequest.take(now: now.addingTimeInterval(6), defaults: defaults) == nil)
        ParkOpenRequest.post(parkID: "grca", now: now, defaults: defaults)
        #expect(ParkOpenRequest.take(now: now.addingTimeInterval(120), defaults: defaults) == nil)
        // The Tonight control before any park is saved: no park, which opens the Tonight tab.
        ParkOpenRequest.post(parkID: nil, now: now, defaults: defaults)
        #expect(ParkOpenRequest.take(now: now.addingTimeInterval(1), defaults: defaults) == ParkOpenRequest.Pending(parkID: nil))
        // The best-night card's night ahead travels with the park, as the park's own day.
        let grca = try park("grca"), night = grca.date(grca.currentNight(at: now), addingDays: 3)
        let open = OpenParkNightIntent(park: grca, night: night)
        ParkOpenRequest.post(parkID: open.parkID, night: open.night, now: now, defaults: defaults)
        let taken = try #require(ParkOpenRequest.take(now: now.addingTimeInterval(1), defaults: defaults))
        #expect(taken == ParkOpenRequest.Pending(parkID: "grca", night: grca.isoDay(night)))
        #expect(taken.night.flatMap(TripDay.init(iso:)) != nil)
    }

    // MARK: Ask Nyx's tools

    @Test func toolsReturnComputedRecordsTheModelCanCite() throws {
        let lookup = NightLookup(parks: parks, forecasts: ["jotr": forecast()], now: now)
        let best = lookup.bestNights(park: "Joshua Tree", from: "2026-12-01", nights: 30)
        #expect(best.count == 5 && best.allSatisfy { $0.hasPrefix("Joshua Tree;") && $0.contains("(2026-12-") })
        // Records carry the engine's own score, best first.
        let planner = NightPlanner(forecasts: ["jotr": forecast()])
        let top = try #require(planner.bestNights([try park("jotr")], from: now, count: 30, now: now, limit: 1).first)
        #expect(best[0] == lookup.describe(top))
        // On a tie the night with more Moon-free darkness leads: the 4th's thinner crescent, an early look.
        #expect(best[0].contains("early look") && best.contains { $0.contains("cloud forecast included") } && best.last?.contains("score") == true, "\(best)")
        // "tonight" and unreadable dates start tonight; an unknown park says so instead of guessing.
        #expect(lookup.bestNights(park: "joshua tree", from: "tonight", nights: 3, limit: 3).count == 3)
        #expect(lookup.bestNights(park: "Atlantis", from: "tonight", nights: 3).first?.hasPrefix("No park or dark-sky place matched") == true)
        // What's up on the Geminid peak names the shower.
        let sky = lookup.whatsUp(park: "Joshua Tree", on: "2026-12-13")
        #expect(sky.first?.contains("2026-12-13") == true && sky.contains { $0.contains("Geminids") })
        // Parks near Arches: straight-line miles only, within the radius, Canyonlands among them.
        let near = lookup.parksNear(park: "Arches", radius: 150, system: .miles)
        #expect(near.contains { $0.hasPrefix("Canyonlands") } && near.allSatisfy { $0.contains("straight-line") })
        let miles = near.compactMap { $0.split(separator: ";").dropFirst().first?.split(separator: " ").first.flatMap { Int($0) } }
        #expect(miles.count == near.count && miles.allSatisfy { $0 <= 150 })
        // The starting park counts (0 miles); American Samoa has no other park within reach.
        let samoa = lookup.parksNear(park: "American Samoa", radius: 100, system: .miles)
        #expect(samoa.count == 1 && samoa[0].contains("0 miles straight-line"))
    }
    @Test func ledgerNumbersToolRecordsAfterTheInjectedOnes() {
        let ledger = GuideLedger(firstID: 4)
        #expect(ledger.add(["a", "b"]) == "ID 4: a\nID 5: b")
        #expect(ledger.add(["c"]) == "ID 6: c")
        #expect(ledger.ids == [4, 5, 6] && ledger.all == ["a", "b", "c"])
    }

    // MARK: MetricKit

    @Test func luminanceReadingIsOnlyEverAMeasuredValue() throws {
        let end = now
        #expect(LuminanceReading.make(percent: nil, end: end) == nil)
        #expect(LuminanceReading.make(percent: .nan, end: end) == nil)
        #expect(LuminanceReading.make(percent: 140, end: end) == nil)
        let dim = try #require(LuminanceReading.make(percent: 0.4, end: end))
        #expect(dim.rounded == 1 && !dim.sentence.contains("Debug"))
        #expect(try #require(LuminanceReading.make(percent: 6.6, end: end)).sentence.contains("averaged 7%"))
        let suite = "nyx-tests-luminance-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(LuminanceReading.load(defaults) == nil)
        dim.save(defaults)
        #expect(LuminanceReading.load(defaults) == dim)
        #expect(LuminanceReading.fixture.sentence.hasPrefix("Debug fixture, not a measurement."))
    }
}
