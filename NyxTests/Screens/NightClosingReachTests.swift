import Foundation
import Testing
@testable import Nyx

/// Where a park that closes every night is the only national park in reach: the dark places around it are the
/// answer, the trip planner says why when there are none, and nothing offers reminders that could never come.
@MainActor struct NightClosingReachTests {
    private static let hundredMiles=100*SearchRadius.metersPerMile
    private func model(from town: String, _ state: String) async throws -> PlanModel {
        let model=PlanModel(weather: Offline.weather, parkStore: Offline.parks, detail: Offline.detail, aurora: Offline.aurora,
                  defaults: try #require(UserDefaults(suiteName: "NightClosingReachTests-\(UUID().uuidString)")))
        model.choose(try #require(StartingPlaces.all.first { $0.name == town && $0.state == state }))
        model.radiusMeters=Self.hundredMiles
        // Until the catalogue is read, the only park in reach is no answer: what is around it may take its place.
        #expect(model.awaitingWorld)
        await model.catalogReady()
        #expect(!model.awaitingWorld)
        return model
    }
    private func trip(_ model: PlanModel, drivableOnly: Bool = false) throws -> [Park] {
        let from=try #require(model.origin)
        return model.tripCandidates(latitude: from.latitude, longitude: from.longitude, radiusMeters: Self.hundredMiles, drivableOnly: drivableOnly)
    }

    @Test func nearHolbrookTheDarkPlacesAreInReach() async throws {
        let model=try await model(from: "Holbrook", "AZ"), from=try #require(model.origin)
        let parks=model.nearby(latitude: from.latitude, longitude: from.longitude, radiusMeters: Self.hundredMiles)
        try #require(parks.map(\.id) == ["pefo"])
        let places=TonightReach.candidates(parks: parks, places: model.places(near: from.latitude, longitude: from.longitude, radiusMeters: Self.hundredMiles), originInUS: true)
        #expect(places.contains { $0.id == "pefo" } && places.contains { $0.name.contains("Flagstaff Area National Monuments") })
        // Ranked, the park that closes comes last; a trip never weighs it.
        #expect(model.ranked(places).last?.id == "pefo")
        let trip=try trip(model)
        #expect(!trip.isEmpty && trip.allSatisfy { !$0.closesAtNight })
        // Ask Nyx's records name them too.
        let lookup=NightLookup(parks: model.parks, forecasts: [:], now: .now, others: model.catalog)
        #expect(lookup.parksNear(park: "Holbrook", radius: 100, system: .miles).contains { $0.contains("Flagstaff") })
    }
    /// "My free nights" from abroad waits for the world catalogue, as Tonight and Best nights do: before it is read
    /// nothing is in reach, which would be said as "No parks in reach".
    @Test func aTripFromAbroadWaitsForTheCatalogue() async throws {
        let model=PlanModel(weather: Offline.weather, parkStore: Offline.parks, detail: Offline.detail, aurora: Offline.aurora,
                  defaults: try #require(UserDefaults(suiteName: "NightClosingReachTests-\(UUID().uuidString)")))
        model.choose(try #require(StartingPlaces.all.first { $0.name == "Munich" && $0.countryCode == "DE" }))
        model.radiusMeters=3*Self.hundredMiles
        let before=try trip(model)
        #expect(before.isEmpty && model.awaitingReach && model.rankingKey == nil && model.wholeReach == nil)
        await model.catalogReady()
        let after=try trip(model)
        #expect(!model.awaitingReach && !after.isEmpty)
    }
    /// In the middle of the country with no national park in reach, the catalogue's places are the answer: every screen
    /// waits for them, rather than saying a moment too soon that nothing is in reach.
    @Test func withNoParkInReachTheAnswerWaitsForTheCatalogue() async throws {
        let model=PlanModel(weather: Offline.weather, parkStore: Offline.parks, detail: Offline.detail, aurora: Offline.aurora,
                  defaults: try #require(UserDefaults(suiteName: "NightClosingReachTests-\(UUID().uuidString)")))
        model.choose(try #require(StartingPlaces.all.first { $0.name == "Wichita" && $0.state == "KS" }))
        model.radiusMeters=Self.hundredMiles
        let from=try #require(model.origin)
        try #require(model.nearby(latitude: from.latitude, longitude: from.longitude, radiusMeters: Self.hundredMiles).isEmpty && !model.reachCrossesUSEdge(from: from))
        #expect(model.awaitingWorld && model.wholeReach == nil && model.rankingKey == nil)
        await model.catalogReady()
        #expect(!model.awaitingWorld)
    }
    /// Only White Sands lies within 100 miles of Las Cruces: the planner says why it offers nothing.
    @Test func nearLasCrucesThePlannerSaysWhy() async throws {
        let model=try await model(from: "Las Cruces", "NM"), from=try #require(model.origin)
        #expect(try trip(model).isEmpty)
        for drivableOnly in [true, false] {
            #expect(model.noTripPlaces(latitude: from.latitude, longitude: from.longitude, radiusMeters: Self.hundredMiles, drivableOnly: drivableOnly) == .closesAtNight)
        }
    }
    /// With a park in reach that is open at night, the parks as before; the other two reasons keep their own words.
    @Test func elsewhereNothingChanges() async throws {
        let model=try await model(from: "Las Cruces", "NM"), from=try #require(model.origin)
        let wider=200*SearchRadius.metersPerMile
        let parks=model.nearby(latitude: from.latitude, longitude: from.longitude, radiusMeters: wider), places=model.places(near: from.latitude, longitude: from.longitude, radiusMeters: wider)
        try #require(parks.contains { !$0.closesAtNight } && parks.contains(where: \.closesAtNight))
        let usPlaces=places.filter { $0.countryCode == "US" }
        #expect(TonightReach.candidates(parks: parks, places: usPlaces, originInUS: true) == parks)
        #expect(model.noTripPlaces(latitude: 0, longitude: -140, radiusMeters: Self.hundredMiles, drivableOnly: true) == .nothing)
        let boat=try park("drto")
        #expect(model.noTripPlaces(latitude: boat.latitude, longitude: boat.longitude, radiusMeters: 1_000, drivableOnly: true) == .boatOrPlane)
    }
    /// "Darkest" only where it is true of every place in reach.
    @Test func theAnswerIsTheDarkestUnlessAClosingParkScoresHigher() throws {
        #expect(TonightReach.outscoredByClosingPark((70, false), places: [(60, false), (71, true)]))
        #expect(!TonightReach.outscoredByClosingPark((70, false), places: [(60, false), (70, true)]))
        #expect(!TonightReach.outscoredByClosingPark((70, false), places: [(90, false)]))
        #expect(!TonightReach.outscoredByClosingPark((70, true), places: [(90, true)]))
        // The map's summary follows it.
        let date=Date(timeIntervalSince1970: 1_797_600_000), parks=[try park("pefo"), try park("cong")]
        let nights=parks.map { NightPlanner(forecasts: [:]).night($0, on: $0.currentNight(at: date), now: date) }
        try #require(nights[0].score.value>nights[1].score.value)
        #expect(TonightMap(nights: nights).summary.contains(String(localized: "Map of \(2) places by tonight's score. First choice: \(nights[1].park.shortName), \(nights[1].score.value), \(nights[1].score.band.label).")))
        #expect(TonightMap(nights: [nights[1]]).summary.contains("Darkest: "))
    }

    // MARK: Reminders never offered where none can come

    @Test func aParkThatClosesAtNightUsesUpNoReminderOffer() throws {
        let closing=try park("pefo"), open=try park("jotr")
        #expect(closing.closesAtNight && !NotificationScheduler.canRemind(closing) && NotificationScheduler.canRemind(open))
        #expect(!MomentsWatcher.offers(forSaved: [closing]))
        #expect(!MomentsWatcher.offers(forSaved: []))
        #expect(MomentsWatcher.offers(forSaved: [open]) && MomentsWatcher.offers(forSaved: [closing, open]) && MomentsWatcher.offers(forSaved: [nil]))
    }
    /// Assistive Access offers "Remind me" through the same rule.
    @Test func assistiveAccessAsksTheSameRule() throws {
        let card=try String(contentsOf: URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Nyx/Views/AssistiveAccess/AssistiveAccessViews.swift"), encoding: .utf8)
        #expect(card.contains("reminder && !model.journalUnavailable && NotificationScheduler.canRemind(park)"))
    }
}
