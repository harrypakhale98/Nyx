import Foundation
import Testing
@testable import Nyx

/// What the model keeps between screens stays bounded and is let go in one piece: spots' kept
/// clouds arrive as one change, and the catalogue places `tick` watches do not grow without end.
@MainActor struct ModelUpkeepTests {
    /// Kept clouds for every spot asked about, from the files alone.
    actor SpotWeather: WeatherProviding {
        let kept: Forecast
        init(kept: Forecast) { self.kept=kept }
        func forecasts(for parks: [Park], network: Bool, force: Bool) async -> [String: Forecast] { [:] }
        func hydrate(_ parks: [Park]) async -> [String: Forecast] { [:] }
        func seed(_ cached: [String: Forecast], parks: [Park]) async {}
        func spotForecasts(for spots: [Park], network: Bool, force: Bool) async -> [String: Forecast] {
            Dictionary(spots.map { ($0.id, kept) }, uniquingKeysWith: { first, _ in first })
        }
    }
    func model(_ weather: any WeatherProviding) -> PlanModel {
        PlanModel(weather: weather, parkStore: ParkStore(transport: StubHTTP([:]), persist: false),
                  detail: ForecastDetailService(transport: StubHTTP([:]), persist: false),
                  aurora: AuroraService(transport: StubHTTP([:]), persist: false), defaults: isolatedDefaults())
    }
    func spot(_ n: Int) -> Park {
        Place(spotID: "pin:00000000-0000-4000-8000-00000000000\(n)", name: "Pullout \(n)", latitude: 34+Double(n)/10, longitude: -116,
              timeZoneID: "America/Los_Angeles", countryCode: "US", region: "CA")
    }
    func catalogPlace(_ n: Int) -> Park {
        Park(id: "wd:Q\(n)", nps: nil, name: "Place \(n)", countryCode: "AU", region: "", kind: .darkSkyPark, curated: false,
             latitude: -30+Double(n%10), longitude: 110+Double(n), timeZoneID: "Australia/Perth", darkSkyDesignated: false,
             bortleEstimate: 2, description: "", sourceURL: "", sourceNote: "", viewingSpots: [])
    }

    /// Three new spots' kept clouds land as one change: the nights worked out are let go once, not per spot.
    @Test func newSpotsKeptCloudsArriveAsOneChange() async throws {
        let now=Date.now, start=now.timeIntervalSince1970-86400
        let kept=Forecast(updated: now, times: (0..<(16*24)).map { start+Double($0)*3600 }, clouds: Array(repeating: 20, count: 16*24))
        let model=model(SpotWeather(kept: kept))
        await model.cachesReady()
        await model.catalogReady()
        let spots=(1...3).map(spot)
        let before=model.dataRevision
        model.setSpots(places: spots)
        for _ in 0..<500 where !spots.allSatisfy({ model.forecasts[$0.id] != nil }) { try await Task.sleep(for: .milliseconds(10)) }
        #expect(spots.allSatisfy { model.forecasts[$0.id]?.clouds == kept.clouds })
        #expect(model.dataRevision == before+1)
    }

    /// Every catalogue place asked about since the last turnover stays watched, however many; of those
    /// no screen has asked about since, only the most recent `watchedCatalogLimit` do. A place let go
    /// still answers as before when asked again.
    @Test func watchedCatalogPlacesStayBounded() throws {
        let model=model(SpotWeather(kept: Forecast(updated: .now, times: [], clouds: [])))
        let limit=PlanModel.watchedCatalogLimit
        let places=(1...(limit+16)).map(catalogPlace)
        let t0=Date(timeIntervalSince1970: 1_794_268_800)
        model.pinClock(t0)
        for place in places { _=model.tonight(place) }
        #expect(model.watchedCatalogCount == places.count)
        // All asked about in the night that just turned over: none is let go.
        let t1=t0.addingTimeInterval(2*86400)
        model.tick(t1)
        #expect(model.watchedCatalogCount == places.count)
        // Five still on screen; the rest are cut to the most recent `limit`.
        for place in places.prefix(5) { _=model.tonight(place) }
        let t2=t1.addingTimeInterval(2*86400)
        model.tick(t2)
        #expect(model.watchedCatalogCount == 5+limit)
        model.tick(t2.addingTimeInterval(2*86400))
        #expect(model.watchedCatalogCount == limit)
        // Asked again, a place let go answers as a fresh one would, and is watched again.
        let last=try #require(places.last)
        #expect(model.tonight(last) == last.currentNight(at: model.today))
        #expect(model.night(last).id == model.night(last, on: last.currentNight(at: model.today)).id)
        #expect(model.watchedCatalogCount == limit+1)
    }
}
