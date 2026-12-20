import Foundation
import Synchronization
import Testing
@testable import Nyx

// Conformances in extensions: declared on an actor itself, Swift's conformance-isolation inference
// sometimes marked the actor `nonisolated` (an error) depending on which test files compiled with it.
extension HeaderHTTP: HTTPTransport {}

/// What many suites share: the bundled data decoded once per test run, a defaults suite of a test's
/// own, an HTTP stub that keeps each request's headers, and the switch for wall-clock timing checks.
enum TestData {
    /// The 63 bundled parks, decoded once.
    static let parks: [Park] = (try? ParkData.load()) ?? []
    private static let catalogs = Mutex<[String: [Park]]>([:])
    /// The world catalogue in `language` (nil: the app's own), decoded once per language.
    static func catalog(language: String? = nil) throws -> [Park] {
        let key = language ?? ""
        if let kept = catalogs.withLock({ $0[key] }) { return kept }
        let loaded = try CatalogData.load(language: language)
        catalogs.withLock { $0[key] = loaded }
        return loaded
    }
}

/// A bundled park by id.
func park(_ id: String) throws -> Park { try #require(TestData.parks.first { $0.id == id }) }

/// An ISO 8601 instant: "2026-10-16T21:00:00Z".
func date(_ text: String) throws -> Date { try #require(try? Date(text, strategy: .iso8601)) }

/// "2026-10-03 01:30" on the park's own clock.
func date(_ string: String, park: Park) throws -> Date {
    let formatter=DateFormatter(); formatter.dateFormat="yyyy-MM-dd HH:mm"; formatter.timeZone=park.timeZone
    return try #require(formatter.date(from: string))
}

/// A `UserDefaults` suite no other test touches, emptied before use, so a test that flips a
/// setting never leaves it flipped for the app or for the next test.
func isolatedDefaults(_ name: String = #function) -> UserDefaults {
    let suite = "nyx.tests.\(name).\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite) ?? .standard
    defaults.removePersistentDomain(forName: suite)
    return defaults
}

/// Services that can reach no host and keep nothing on disk: every `PlanModel` a unit test builds
/// takes these (or stubs of its own) for all four, so no test can ask a real server, NOAA's aurora
/// file included, or share a backoff with the app (`NoNetworkInTestsTests` holds every call site to it).
enum Offline {
    static var weather: WeatherService { WeatherService(transport: StubHTTP([:]), persist: false) }
    static var parks: ParkStore { ParkStore(transport: StubHTTP([:]), persist: false) }
    static var detail: ForecastDetailService { ForecastDetailService(transport: StubHTTP([:]), persist: false) }
    static var aurora: AuroraService { AuroraService(transport: StubHTTP([:]), persist: false) }
}

/// Tests that change `JournalAccess`'s shared container or lock state take turns: two at once, in
/// suites that run in parallel, would each see the other's store or `unlocked` between their awaits.
@MainActor enum JournalAccessTurn {
    private static var busy=false
    private static var waiting: [CheckedContinuation<Void, Never>]=[]
    /// Runs `body` alone among the callers, and puts `JournalAccess` back as it found it.
    static func run<T>(_ body: @MainActor () async throws -> T) async rethrows -> T {
        while busy { await withCheckedContinuation { waiting.append($0) } }
        busy=true
        let before=(JournalAccess.container, JournalAccess.unavailable, JournalAccess.unlocked)
        defer {
            JournalAccess.configure(container: before.0, unavailable: before.1); JournalAccess.unlocked=before.2
            busy=false
            if !waiting.isEmpty { waiting.removeFirst().resume() }
        }
        return try await body()
    }
}

/// Polls `condition` with `Task.yield()` until it holds, at most `limit` turns: a regression that
/// never meets it fails the test instead of hanging the run. Returns whether it held.
@discardableResult
func yieldUntil(_ limit: Int = 100_000, isolation: isolated (any Actor)? = #isolation, _ condition: () -> Bool) async -> Bool {
    for _ in 0..<limit {
        if condition() { return true }
        await Task.yield()
    }
    return condition()
}

/// Records every request with its headers; answers by path, optionally after a pause, so tests
/// can hold one request open while another screen asks.
actor HeaderHTTP {
    struct Call: Sendable { let url: URL; let headers: [String: String]; let constrained: Bool }
    var calls: [Call]=[]
    var bodies: [String: [String]]
    var status: Int?
    var error: URLError?
    var delay: Duration?
    init(_ bodies: [String: [String]]) { self.bodies=bodies }
    func set(status: Int?) { self.status=status }
    func set(error: URLError?) { self.error=error }
    func set(delay: Duration?) { self.delay=delay }
    func get(_ url: URL) async throws -> Data { try await get(url, headers: [:], constrained: true) }
    func get(_ url: URL, headers: [String: String], constrained: Bool) async throws -> Data {
        calls.append(Call(url: url, headers: headers, constrained: constrained))
        if let delay { try? await Task.sleep(for: delay) }
        if let error { throw error }
        if let status { throw HTTPStatusError(status: status) }
        guard var queue=bodies[url.path], !queue.isEmpty else { throw URLError(.badServerResponse) }
        let body=queue.count>1 ? queue.removeFirst() : queue[0]
        bodies[url.path]=queue
        return Data(body.utf8)
    }
}

/// Wall-clock limits are checked only when benchmarks are asked for (`TEST_RUNNER_NYX_BENCH=1`):
/// a loaded machine running tests in parallel would otherwise fail them at random.
enum Bench {
    static let enabled = ProcessInfo.processInfo.environment["NYX_BENCH"] != nil
}

// Short forms the suites read results with. The app has no use for them, so they live here.

extension StartingPlace {
    /// "Chicago" finds Chicago; so do "chicago il", "Chicago, Illinois", "Saint Paul" for "St. Paul",
    /// "Sao Paulo" for São Paulo and "Lodz" for Łódź: the picker's own search, asked of one place.
    func matches(_ query: String) -> Bool {
        let query = StartingPlaces.Query(query)
        return !query.isEmpty && StartingPlaces.Index([self]).tier(0, query) != nil
    }
}

extension CloudClimate {
    /// The plain line beside a night that has no cloud forecast; nil without data.
    func sentence(_ park: Park, on evening: Date) -> String? {
        typical(park, on: evening)?.sentence(monthName: park.monthName(evening))
    }
}

extension TripDay {
    /// 1 Sunday … 7 Saturday, as `Calendar` numbers them.
    var weekday: Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let noon = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))
        return noon.map { calendar.component(.weekday, from: $0) } ?? 1
    }
}

extension SkyMap {
    /// A park's place on the lower 48's map (canvas units). Outside it, still its true place on that
    /// projection, off the canvas.
    static func position(_ park: Park) -> CGPoint { lower48.point(park) ?? CGPoint(x: 0.5, y: aspect/2) }
}

/// Night-vision red as it reaches the eye: white multiplied by the standard red (`NightTint.standard`).
enum NightRed {
    /// Text opacities the watch uses on black in red: primary, then muted and faint, which are one
    /// level in red.
    static var levels: [Double] { [1.0, NyxPalette.mutedOpacity(nightVision: true, highContrast: false)] }
    /// WCAG 2 contrast of red at an opacity, composited over black.
    static func contrastOnBlack(opacity: Double) -> Double { ColorVision.typical.contrast(NightTint.standard.rgb*opacity, .zero) }
}

extension MoonGlobeGrid {
    /// The shader's lookup for a direction in the Moon's frame, from the image's top-left
    /// (`Moon.metal`: longitude = atan2(x, z), latitude = asin(y)).
    static func shaderUV(_ m: SIMD3<Double>) -> SIMD2<Double> {
        let longitude = atan2(m.x, m.z), latitude = asin(max(-1, min(1, m.y)))
        return SIMD2(longitude/(2*Double.pi)+0.5, 0.5-latitude/Double.pi)
    }
}
