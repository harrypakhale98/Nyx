import Foundation
import Testing
@testable import Nyx

// Conformances in extensions: declared on an actor itself, Swift's conformance-isolation inference
// sometimes marked the actor `nonisolated` (an error) depending on which test files compiled with it.
extension HeldPathHTTP: HTTPTransport {}
extension ConcurrencyHTTP: HTTPTransport {}

/// Answers by path at once, except one path whose requests wait until `release()`: a request that
/// is still on its way while another to the same host is answered. Counts every request.
actor HeldPathHTTP {
    private let replies: [String: PathHTTP.Reply]
    private let heldPath: String
    private var held: [CheckedContinuation<Void, Never>]=[]
    private var open=false
    private(set) var count=0
    var waiting: Bool { !held.isEmpty }
    init(_ replies: [String: PathHTTP.Reply], holding path: String) { self.replies=replies; heldPath=path }
    func release() { open=true; for waiter in held { waiter.resume() }; held=[] }
    func get(_ url: URL) async throws -> Data {
        count+=1
        if url.path == heldPath && !open { await withCheckedContinuation { held.append($0) } }
        switch replies[url.path] {
        case .body(let text): return Data(text.utf8)
        case .status(let code): throw HTTPStatusError(status: code)
        case .failure(let code): throw URLError(code)
        case nil: return OpenMeteoEcho.body(for: url)
        }
    }
}

/// Answers every Open-Meteo request after a short wait, and notes the most requests it ever held
/// at once on each host.
actor ConcurrencyHTTP {
    private var inFlight: [String: Int]=[:]
    private(set) var most: [String: Int]=[:]
    private(set) var urls: [URL]=[]
    func get(_ url: URL) async throws -> Data {
        let host=url.host ?? ""
        urls.append(url)
        inFlight[host, default: 0]+=1
        most[host]=max(most[host] ?? 0, inFlight[host] ?? 0)
        try? await Task.sleep(for: .milliseconds(20))
        inFlight[host, default: 0]-=1
        return OpenMeteoEcho.body(for: url)
    }
}

/// Requests to one host can be on their way together. Their answers are read against when each
/// was sent, so the wait after a refusal is neither doubled nor erased by them; an answer Nyx cannot
/// use is not asked for again on every refresh; and nothing waits for a request it no longer needs.
struct InFlightAnswerTests {
    static let nps=ParkStore.host
    /// Monday 12 October 2026, 00:00 UTC.
    static let monday=Date(timeIntervalSince1970: 1_791_763_200)

    // MARK: The wait after a refusal

    /// Two requests sent together and both refused are one refusal: one strike, an hour's wait.
    /// A request sent after the refusal arrived and refused too is the second.
    @Test func refusalsSentTogetherAreOneStrike() {
        let backoff=HostBackoff(file: nil, random: { 0 }), sent=Self.monday
        backoff.record(HTTPStatusError(status: 429), host: Self.nps, sentAt: sent, now: sent.addingTimeInterval(1))
        backoff.record(HTTPStatusError(status: 429), host: Self.nps, sentAt: sent, now: sent.addingTimeInterval(2))
        #expect(backoff.strikes(Self.nps) == 1)
        // The later of the two answers sets the end of the wait; it is not doubled.
        #expect(backoff.retryAfter(Self.nps) == sent.addingTimeInterval(2+3600))
        backoff.record(HTTPStatusError(status: 429), host: Self.nps, sentAt: sent.addingTimeInterval(3), now: sent.addingTimeInterval(4))
        #expect(backoff.strikes(Self.nps) == 2)
        #expect(backoff.retryAfter(Self.nps) == sent.addingTimeInterval(4+7200))
    }
    /// A success for a request sent before the refusal arrived says nothing about the host since:
    /// the wait and the streak stay. One sent after the refusal ends them.
    @Test func onlyASuccessSentAfterTheRefusalEndsTheWait() {
        let backoff=HostBackoff(file: nil, random: { 0 }), sent=Self.monday
        backoff.record(HTTPStatusError(status: 429), host: Self.nps, sentAt: sent.addingTimeInterval(1), now: sent.addingTimeInterval(2))
        backoff.succeeded(Self.nps, sentAt: sent)
        backoff.succeeded(Self.nps, sentAt: sent.addingTimeInterval(2))
        #expect(backoff.strikes(Self.nps) == 1 && !backoff.allows(Self.nps, now: sent.addingTimeInterval(3)))
        backoff.succeeded(Self.nps, sentAt: sent.addingTimeInterval(3))
        #expect(backoff.strikes(Self.nps) == 0 && backoff.allows(Self.nps, now: sent.addingTimeInterval(3)))
        // Without a time (a new key, say), the wait ends whatever was sent when.
        backoff.record(HTTPStatusError(status: 429), host: Self.nps, sentAt: sent.addingTimeInterval(4), now: sent.addingTimeInterval(5))
        backoff.succeeded(Self.nps)
        #expect(backoff.strikes(Self.nps) == 0)
    }
    /// What NPS does: the alerts are refused while the campgrounds, asked a moment earlier, are still
    /// on their way. Their answer, when it lands, leaves the alerts' wait in place.
    @Test func anAnswerAlreadyOnItsWayKeepsTheWait() async throws {
        let clock=BudgetClock(Self.monday), backoff=HostBackoff(file: nil, random: { 0 })
        let http=HeldPathHTTP(["/api/v1/alerts": .status(429), "/api/v1/campgrounds": .body("{\"total\":\"0\",\"data\":[]}")], holding: "/api/v1/campgrounds")
        let store=ParkStore(transport: http, persist: false, backoff: backoff, clock: { clock.now })
        let parks=TestData.parks
        let campgrounds=Task { await store.campgrounds(for: parks, key: "k", network: true, force: true) }
        var tries=0
        while !(await http.waiting), tries<500 { tries+=1; try await Task.sleep(for: .milliseconds(5)) }
        clock.advance(1)
        let alerts=await store.alerts(for: parks, key: "k", network: true, force: true)
        #expect(alerts.busy)
        clock.advance(1)
        await http.release()
        _=await campgrounds.value
        #expect(backoff.strikes(Self.nps) == 1 && !backoff.allows(Self.nps, now: clock.now))
        // So the next refresh does not ask at once.
        let asked=await http.count
        _=await store.alerts(for: parks, key: "k", network: true, force: true)
        #expect(await http.count == asked)
    }
    /// Holds kept by earlier versions, without the refusal's time, still read; a hold written now
    /// keeps it across a relaunch.
    @Test func holdsKeptOnDiskStillRead() throws {
        let until=Self.monday.addingTimeInterval(3600)
        let file=FileManager.default.temporaryDirectory.appendingPathComponent("nyx-backoff-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        try Data("{\"\(Self.nps)\":{\"until\":\(until.timeIntervalSinceReferenceDate),\"strikes\":2}}".utf8).write(to: file)
        let old=HostBackoff(file: file, now: Self.monday)
        #expect(old.strikes(Self.nps) == 2 && old.retryAfter(Self.nps) == until)
        // Any later answer may end it.
        old.succeeded(Self.nps, sentAt: Self.monday)
        #expect(old.strikes(Self.nps) == 0)
        // The earliest format, a date per host, reads as a first refusal.
        try Data("{\"\(Self.nps)\":\(until.timeIntervalSinceReferenceDate)}".utf8).write(to: file)
        #expect(HostBackoff(file: file, now: Self.monday).strikes(Self.nps) == 1)
        // Written now, read again: an answer to a request sent before the refusal still leaves it.
        let current=HostBackoff(file: file, now: Self.monday, random: { 0 })
        current.record(HTTPStatusError(status: 503), host: Self.nps, sentAt: Self.monday.addingTimeInterval(10), now: Self.monday.addingTimeInterval(20))
        let relaunched=HostBackoff(file: file, now: Self.monday.addingTimeInterval(30))
        relaunched.succeeded(Self.nps, sentAt: Self.monday.addingTimeInterval(15))
        #expect(relaunched.strikes(Self.nps) == 2)
        relaunched.succeeded(Self.nps, sentAt: Self.monday.addingTimeInterval(25))
        #expect(relaunched.strikes(Self.nps) == 0)
    }

    // MARK: Answers Nyx cannot use

    /// The parks' clouds, saved spots, catalogue tiles and the summit's layers, refused as a request
    /// (a 400) or answered with a field renamed, are not asked for again on every refresh: ten
    /// minutes on a pull asks, an hour on any refresh, and a usable answer clears it.
    @Test func anUnusableCloudAnswerIsNotAskedForOnEveryRefresh() async throws {
        let renamed=PathHTTP.Reply.body("[{\"hourly\":{\"time\":[1790000000],\"cloud_cover_renamed\":[10]}}]")
        let parks=Array(TestData.parks.prefix(3))
        let hale=try #require(TestData.parks.first { $0.aboveInversion == true })
        let tile=try #require(CatalogForecast.Regions(try TestData.catalog()).requests.first?.first)
        let suite="nyx-unusable-\(UUID().uuidString)"
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        let spots=[Place(spotID: "pin:00000000-0000-4000-8000-000000000001", name: "Spot", latitude: 34.01, longitude: -116.01, timeZoneID: "America/Denver",
                         countryCode: "US", region: "CO", grid: SkyGrid(bundle: .main, layers: [])),
                   Place(spotID: "pin:00000000-0000-4000-8000-000000000002", name: "Spot", latitude: 36.5, longitude: -118.6, timeZoneID: "America/Denver",
                         countryCode: "US", region: "CO", grid: SkyGrid(bundle: .main, layers: []))]
        for reply in [renamed, .status(400)] {
            let clock=BudgetClock(Self.monday)
            // Each service with a stand-in server of its own; the summit's layers have no pull to refresh, only the hour.
            func service(_ index: Int) -> (PathHTTP, @Sendable (Bool) async -> Int) {
                let http=PathHTTP(["/v1/forecast": reply])
                let weather=WeatherService(transport: http, persist: false, suite: suite, clock: { clock.now })
                switch index {
                case 0: return (http, { await weather.forecasts(for: parks, network: true, force: $0).count })
                case 1: return (http, { await weather.spotForecasts(for: spots, network: true, force: $0).count })
                case 2: return (http, { await weather.catalogForecasts([tile], network: true, force: $0).count })
                default:
                    let summit=SummitLayerService(transport: http, persist: false, clock: { clock.now })
                    return (http, { _ in await summit.layers(for: [hale], network: true).count })
                }
            }
            let asks=(0..<4).map(service)
            for (http, ask) in asks {
                #expect(await ask(false) == 0)
                #expect(await http.urls.count == 1)
                _=await ask(false)
                _=await ask(true)
                #expect(await http.urls.count == 1)
            }
            clock.advance(601)
            for (index, (http, ask)) in asks.enumerated() {
                _=await ask(true)
                #expect(await http.urls.count == (index == 3 ? 1 : 2))
            }
            clock.advance(3600)
            for (index, (http, ask)) in asks.enumerated() {
                _=await ask(false)
                #expect(await http.urls.count == (index == 3 ? 2 : 3))
            }
            // Open-Meteo answers again: kept, and fresh from then on.
            clock.advance(3600)
            for (http, ask) in asks {
                await http.set("/v1/forecast", nil)
                let before=await http.urls.count
                #expect(await ask(false)>0)
                _=await ask(false)
                #expect(await http.urls.count == before+1)
            }
        }
    }

    // MARK: Waiting

    /// A background refresh out of time stops waiting for NOAA at once; the answer still lands and
    /// is kept for the next caller.
    @Test(.timeLimit(.minutes(1))) func aCancelledCallerStopsWaitingForTheAuroraForecast() async throws {
        let gate=GatedHTTP(body: "[{\"time_tag\":\"2026-10-15T00:00:00\",\"kp\":3,\"observed\":\"predicted\"}]")
        let service=AuroraService(transport: gate, persist: false)
        let caller=Task { await service.outlook(network: true) }
        var tries=0
        while !(await gate.waiting), tries<500 { tries+=1; try await Task.sleep(for: .milliseconds(5)) }
        caller.cancel()
        #expect(await caller.value == nil)
        await gate.release()
        tries=0
        while await service.cached() == nil, tries<500 { tries+=1; try await Task.sleep(for: .milliseconds(5)) }
        #expect(await service.cached()?.periods.count == 1)
    }
    /// The parks' smoke and the world's are asked for separately, but the air-quality host still
    /// has one request from Nyx at a time.
    @Test func smokeRequestsTakeTurnsOnTheAirQualityHost() async throws {
        let catalog=try TestData.catalog()
        let kruger=try #require(catalog.first { $0.id == "wd:Q24451" })
        let requests=CatalogForecast.Regions(catalog).plan(wanted: [kruger])
        let http=ConcurrencyHTTP()
        let service=ForecastDetailService(transport: http, persist: false, pause: { _ in })
        async let parks=service.details(for: TestData.parks, weather: false, smoke: true, force: true)
        async let world=service.catalogAir(requests, network: true, force: true)
        _=await (parks, world)
        await service.followUpFinished()
        let air="air-quality-api.open-meteo.com"
        let sent=await http.urls.filter { $0.host == air }
        #expect(sent.filter { OpenMeteoEcho.list($0, "latitude").count == 50 }.count >= 1)
        #expect(sent.count >= 3)
        #expect(await http.most[air] == 1)
    }

    // MARK: Request size

    /// Every request the catalogue and the parks make stays well inside one URL (8,000 characters,
    /// the conservative limit of servers and proxies along the way), and no catalogue request weighs
    /// more than the browsing budget allows in an hour, so a single request can never spend it.
    @Test func everyRequestFitsOneURLAndTheCatalogueFitsTheBrowsingHour() throws {
        let catalog=try TestData.catalog(), regions=CatalogForecast.Regions(catalog)
        let cap=CallBudget.standard.browsing.hour
        let tiles=Array(regions.requests.joined())
        let clouds=tiles.compactMap { CatalogForecast.url(for: $0) }
        let smoke=ForecastDetailService.airParts(tiles).compactMap { ForecastDetailService.request(.air, $0, extras: true)?.url }
        #expect(clouds.count == tiles.count && !smoke.isEmpty)
        for url in clouds+smoke {
            #expect(url.absoluteString.count < 8_000, "\(url.absoluteString.count) characters")
            #expect(CallWeight.of(url) <= cap, "\(CallWeight.of(url)) calls")
        }
        // The 63 parks in their chunks of fifty: clouds, each kind of detail, and the summit's layers.
        let parks=TestData.parks
        let chunks=stride(from: 0, to: parks.count, by: 50).map { Array(parks[$0..<min(parks.count, $0+50)]) }
        var own: [URL]=chunks.compactMap { WeatherService.url(for: $0) }
        for kind in ForecastDetailService.Kind.allCases { own+=chunks.compactMap { ForecastDetailService.request(kind, $0, extras: true)?.url } }
        own+=[SummitLayerService.url(for: parks.filter { $0.aboveInversion == true })].compactMap { $0 }
        #expect(own.count == chunks.count*(1+ForecastDetailService.Kind.allCases.count)+1)
        for url in own { #expect(url.absoluteString.count < 8_000, "\(url.absoluteString.count) characters") }
    }
}
