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

    /// A service's switch turned back on asks at once for what is due, as on Vision Pro, not at the next refresh.
    @Test func switchingCloudsBackOnAsksAtOnce() async throws {
        let http=OpenMeteoEcho()
        let model=PlanModel(weather: WeatherService(transport: http, persist: false), parkStore: ParkStore(transport: StubHTTP([:]), persist: false),
                            detail: ForecastDetailService(transport: http, persist: false), aurora: Offline.aurora, defaults: isolatedDefaults())
        model.weatherEnabled=false
        await model.refreshForecasts(watching: [])
        #expect(await http.urls.isEmpty)
        model.weatherEnabled=true
        let clock=ContinuousClock(), end=clock.now.advanced(by: .seconds(5))
        while await http.urls.isEmpty, clock.now<end { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(await http.urls.first?.host == WeatherService.host)
        // Held to here: the ask itself keeps no hold on the model.
        #expect(model.weatherEnabled)
    }
    /// So does "Clouds at your saved spots": the spots' own request goes at once, and the parks' clouds, still
    /// fresh, are not asked for again. With Cloud forecasts off it asks for nothing.
    @Test func switchingSpotCloudsBackOnAsksAtOnce() async throws {
        let http=OpenMeteoEcho(), place=spot(1)
        let model=PlanModel(weather: WeatherService(transport: http, persist: false), parkStore: ParkStore(transport: StubHTTP([:]), persist: false),
                            detail: ForecastDetailService(transport: http, persist: false), aurora: Offline.aurora, defaults: isolatedDefaults())
        let request=try #require(SpotForecast.url(for: SpotForecast.points([place]).points))
        model.setSpots(places: [place])
        model.spotForecastsEnabled=false
        await model.refreshForecasts(watching: [])
        let before=await http.urls
        #expect(!before.isEmpty && !before.contains(request))
        model.spotForecastsEnabled=true
        let clock=ContinuousClock(), end=clock.now.advanced(by: .seconds(5))
        while await !http.urls.contains(request), clock.now<end { try? await Task.sleep(for: .milliseconds(10)) }
        let after=await http.urls
        #expect(after.filter { $0 == request }.count == 1)
        #expect(after.filter { $0 == before.first }.count == 1)

        let quiet=OpenMeteoEcho()
        let off=PlanModel(weather: WeatherService(transport: quiet, persist: false), parkStore: ParkStore(transport: StubHTTP([:]), persist: false),
                          detail: ForecastDetailService(transport: quiet, persist: false), aurora: Offline.aurora, defaults: isolatedDefaults())
        off.setSpots(places: [place])
        off.weatherEnabled=false; off.spotForecastsEnabled=false
        off.spotForecastsEnabled=true
        try? await Task.sleep(for: .milliseconds(300))
        #expect(await quiet.urls.isEmpty)
        #expect(model.spotForecastsEnabled && off.spotForecastsEnabled)
    }
    /// Waits up to five seconds for a request to `host`, and returns every one made to it.
    private func requests(to host: String, _ urls: () async -> [URL]) async -> [URL] {
        let clock=ContinuousClock(), end=clock.now.advanced(by: .seconds(5))
        while await !urls().contains(where: { $0.host == host }), clock.now<end { try? await Task.sleep(for: .milliseconds(10)) }
        return await urls().filter { $0.host == host }
    }
    /// So does "Park alerts": the closures a score is ranked by are asked for now, with the key in hand.
    @Test func switchingParkAlertsBackOnAsksAtOnce() async throws {
        let nps=StubHTTP([:])
        let model=PlanModel(weather: Offline.weather, parkStore: ParkStore(transport: nps, persist: false),
                            detail: Offline.detail, aurora: Offline.aurora, defaults: isolatedDefaults())
        model.ownNPSKey={ "test" }
        model.npsEnabled=false
        await model.refresh([try park("jotr")])
        #expect(await nps.urls.isEmpty)
        model.npsEnabled=true
        let asked=await requests(to: ParkStore.host) { await nps.urls }
        #expect(!asked.isEmpty)
        #expect(model.npsEnabled)
    }
    /// So does "Smoke and haze", once a park's page has been opened (before that, smoke waits for a page).
    @Test func switchingSmokeBackOnAsksAtOnce() async throws {
        let http=OpenMeteoEcho()
        let model=PlanModel(weather: WeatherService(transport: http, persist: false), parkStore: Offline.parks,
                            detail: ForecastDetailService(transport: http, persist: false), aurora: Offline.aurora, defaults: isolatedDefaults())
        model.smokeEnabled=false
        await model.refresh([try park("jotr")], parkUpdates: false, programs: true, page: true)
        let before=await http.urls
        #expect(!before.isEmpty && !before.contains { $0.host == NetworkService.smoke.host })
        model.smokeEnabled=true
        let asked=await requests(to: NetworkService.smoke.host) { await http.urls }
        #expect(!asked.isEmpty)
        #expect(model.smokeEnabled)
    }
    /// So does "Aurora forecast".
    @Test func switchingAuroraBackOnAsksAtOnce() async throws {
        let noaa=StubHTTP([:])
        let model=PlanModel(weather: Offline.weather, parkStore: Offline.parks, detail: Offline.detail,
                            aurora: AuroraService(transport: noaa, persist: false), defaults: isolatedDefaults())
        model.auroraEnabled=false
        await model.refreshForecasts(watching: [])
        #expect(await noaa.urls.isEmpty)
        model.auroraEnabled=true
        let asked=await requests(to: AuroraService.host) { await noaa.urls }
        #expect(!asked.isEmpty)
        #expect(model.auroraEnabled)
    }
    /// Left open, Nyx asks half an hour after the last refresh, and never spins on a clock set back.
    @Test func theHalfHourRunsFromTheLastRefresh() {
        let now=Date(timeIntervalSince1970: 1_791_763_200)
        #expect(PlanModel.untilNextAsk(nil, now: now) == PlanModel.refreshEvery)
        #expect(PlanModel.untilNextAsk(now.addingTimeInterval(-600), now: now) == 1200)
        #expect(PlanModel.untilNextAsk(now.addingTimeInterval(-7200), now: now) == 0)
        #expect(PlanModel.untilNextAsk(now.addingTimeInterval(7200), now: now) == PlanModel.refreshEvery)
    }
}
