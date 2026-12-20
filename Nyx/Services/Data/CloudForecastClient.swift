import Foundation
import Synchronization

// The guarded transport and the cloud forecast client, shared by Nyx on iPhone and iPad (with the
// widgets, which read the cache) and by Nyx on Vision Pro. Park updates, forecast detail and the
// smoke and aurora forecasts live in DataServices.swift, which Vision Pro compiles too: it asks for this file's
// cloud forecast and Haleakalā's summit cloud layers (`SummitLayerService`), the smoke forecast and
// the park alerts, and the aurora forecast: the same four hosts as the iPhone, each behind its own switch.

/// The four services Nyx may reach, each with its one host and its switch in Your privacy (on
/// unless turned off), on iPhone, iPad and Vision Pro alike. The transport refuses a host whose
/// switch is off before any connection (`SafeHTTP.preferences`, built from this table), and every
/// screen and intent reads a switch here. The keys are the ones people's choices are stored under:
/// never renamed, or a switch someone turned off would quietly turn back on.
nonisolated enum NetworkService: CaseIterable, Sendable {
    /// Cloud forecasts and their models (Open-Meteo).
    case forecasts
    /// The aerosol forecast that warns of smoke and haze (Open-Meteo's air quality API).
    case smoke
    /// NOAA's planetary K-index forecast, one global file that names no place.
    case aurora
    /// Park alerts and ranger programs (the National Park Service).
    case alerts
    var host: String {
        switch self {
        case .forecasts: "api.open-meteo.com"
        case .smoke: "air-quality-api.open-meteo.com"
        case .aurora: "services.swpc.noaa.gov"
        case .alerts: "developer.nps.gov"
        }
    }
    var key: String {
        switch self {
        case .forecasts: "weatherEnabled"
        case .smoke: "smokeEnabled"
        case .aurora: "auroraEnabled"
        case .alerts: "npsEnabled"
        }
    }
    func isOn(_ defaults: UserDefaults = .standard) -> Bool { defaults.object(forKey: key) as? Bool ?? true }
}
/// Saved spots' cloud forecasts: their own switch in Your privacy, on unless turned off, and
/// effective only while `NetworkService.forecasts` is on too. A saved spot is the one request that
/// carries a place the person chose rather than a public park, so it carries less: the spot's
/// coordinates rounded to 0.1° (about 11 km), clouds only, in a request of its own that never
/// mixes spots with the parks. Never the device's location, unless the person saved it as a spot.
nonisolated enum SpotForecast {
    static let key = "spotForecastsEnabled"
    static func isOn(_ defaults: UserDefaults = .standard) -> Bool { defaults.object(forKey: key) as? Bool ?? true }
    /// How far the rounding can move a spot, as the reader's region writes it: "about 7 mi" in the
    /// United States, "about 11 km" in most other places. 0.1° of latitude is 11.1 km everywhere.
    static func roundingDistance(locale: Locale = .current) -> String {
        Measurement(value: 11.1, unit: UnitLength.kilometers)
            .formatted(.measurement(width: .abbreviated, usage: .road, numberFormatStyle: .number.precision(.fractionLength(0)).locale(locale)).locale(locale))
    }
    /// A point on the 0.1° grid, held as whole tenths of a degree so it is exact and compares exactly.
    nonisolated struct Point: Hashable, Sendable {
        let latitudeTenths: Int
        let longitudeTenths: Int
        /// The nearest grid point (halves away from zero); latitudes clamp to ±90°, longitudes wrap into −180…180°.
        /// Nil for a coordinate that is not a number.
        init?(latitude: Double, longitude: Double) {
            guard latitude.isFinite, longitude.isFinite else { return nil }
            latitudeTenths=min(900, max(-900, Int((latitude*10).rounded())))
            var lon=Int((longitude*10).rounded()) % 3600
            if lon > 1800 { lon -= 3600 } else if lon < -1800 { lon += 3600 }
            longitudeTenths=lon
        }
        var latitude: Double { Double(latitudeTenths)/10 }
        var longitude: Double { Double(longitudeTenths)/10 }
        /// "37.1", "-0.5", "180.0": always one decimal, written from the tenths, never from a float.
        static func text(_ tenths: Int) -> String { "\(tenths<0 ? "-" : "")\(abs(tenths)/10).\(abs(tenths)%10)" }
    }
    /// Each spot's grid point, and the distinct points in the order first seen: spots that round to
    /// the same point are asked about once.
    static func points(_ spots: [Park]) -> (points: [Point], byID: [String: Point]) {
        var points: [Point]=[], seen=Set<Point>(), byID: [String: Point]=[:]
        for spot in spots {
            guard let point=Point(latitude: spot.latitude, longitude: spot.longitude) else { continue }
            byID[spot.id]=point
            if seen.insert(point).inserted { points.append(point) }
        }
        return (points, byID)
    }
    /// The parks' cloud request with only rounded points in it: the same host, hours and fields,
    /// and nothing else (no name, no id, no zone).
    static func url(for points: [Point]) -> URL? {
        guard !points.isEmpty else { return nil }
        var parts=URLComponents()
        parts.scheme="https"; parts.host=WeatherService.host; parts.path="/v1/forecast"
        parts.queryItems=[URLQueryItem(name: "latitude", value: points.map { Point.text($0.latitudeTenths) }.joined(separator: ",")),
            URLQueryItem(name: "longitude", value: points.map { Point.text($0.longitudeTenths) }.joined(separator: ",")),
            URLQueryItem(name: "hourly", value: "cloud_cover"), URLQueryItem(name: "forecast_days", value: "15"), URLQueryItem(name: "past_days", value: "1"),
            URLQueryItem(name: "timeformat", value: "unixtime"), URLQueryItem(name: "timezone", value: "GMT")]
        return parts.url
    }
    /// A place's forecast cache file: "weather-jotr" for a park, as always; "weather-pin-<uuid>" for a spot (no colon in a file name).
    static func cacheName(_ id: String) -> String { "weather-"+id.replacingOccurrences(of: ":", with: "-") }
}
/// World catalogue places' cloud forecasts. A catalogue
/// place is never asked about alone: its forecast comes with every other catalogue place in the
/// same 10° × 10° tile of latitude and longitude, so a request names a region about the size of a
/// country, never the place being looked at, and never the device's position (only catalogue
/// coordinates, which are public and the same in every copy of Nyx, are ever sent). Tiles too sparse
/// to hide a place among others are asked about all together (`Regions`). A dense region is split into
/// requests of at most `maxPointsPerRequest`, by Wikidata number rather than by position, so each part
/// still spans the whole region. Same host, switch, hours and fields as the curated parks' request,
/// which stays as it was.
nonisolated enum CatalogForecast {
    static let tileDegrees = 10.0
    /// Never more than 1,000 coordinates in one request.
    static let maxPointsPerRequest = 1_000
    /// At most this many catalogue points in one refresh: whole tiles, in the order their places were
    /// asked for, until the next tile would pass it (the first tile always goes). A very wide radius in
    /// a dense region then costs no more than about two requests' worth; places beyond it keep their
    /// cached forecast or their usual clouds, labelled as such.
    static let maxPointsPerRefresh = 2_000
    /// A 10° cell: rows from the south pole, columns from the antimeridian.
    nonisolated struct Tile: Hashable, Comparable, Sendable {
        let row: Int
        let column: Int
        init(row: Int, column: Int) { self.row = row; self.column = column }
        /// The tile holding a point; nil for a coordinate that is not a number. 90° N belongs to the
        /// last row and 180° E to the first column (the same meridian as 180° W).
        init?(latitude: Double, longitude: Double) {
            guard latitude.isFinite, longitude.isFinite else { return nil }
            let rows = Int(180/CatalogForecast.tileDegrees), columns = Int(360/CatalogForecast.tileDegrees)
            row = min(rows-1, max(0, Int(((latitude+90)/CatalogForecast.tileDegrees).rounded(.down))))
            var lon = (longitude+180).truncatingRemainder(dividingBy: 360)
            if lon < 0 { lon += 360 }
            column = min(columns-1, max(0, Int((lon/CatalogForecast.tileDegrees).rounded(.down))))
        }
        init?(_ place: Park) { self.init(latitude: place.latitude, longitude: place.longitude) }
        static func < (a: Tile, b: Tile) -> Bool { (a.row, a.column) < (b.row, b.column) }
        /// "-30,140": the tile's south-west corner in degrees, for tests and logs.
        var corner: String { "\(row*Int(CatalogForecast.tileDegrees)-90),\(column*Int(CatalogForecast.tileDegrees)-180)" }
    }
    /// The number of a `wd:Q…` id, for a stable order inside a tile; ids that are not one sort last.
    static func itemNumber(_ id: String) -> Int {
        guard id.hasPrefix(Place.catalogPrefix + "Q") else { return .max }
        return Int(id.dropFirst(Place.catalogPrefix.count + 1)) ?? .max
    }
    /// One tile's places as requests: every member, ordered by Wikidata number (then id), split into
    /// as few near-equal parts as keep each within `maxPointsPerRequest`. Deterministic for the same members.
    static func chunks(_ members: [Park], limit: Int = maxPointsPerRequest) -> [[Park]] {
        var seen = Set<String>()
        let ordered = members.filter { seen.insert($0.id).inserted }.sorted { (itemNumber($0.id), $0.id) < (itemNumber($1.id), $1.id) }
        guard !ordered.isEmpty, limit > 0 else { return [] }
        let parts = (ordered.count + limit - 1) / limit
        let base = ordered.count / parts, extra = ordered.count % parts
        var result: [[Park]] = [], start = 0
        for part in 0..<parts {
            let size = base + (part < extra ? 1 : 0)
            result.append(Array(ordered[start..<start+size]))
            start += size
        }
        return result
    }
    /// Below this many catalogue places a tile is too sparse to hide one among the others (a lone
    /// island park would be named by its own tile): every such tile is asked about together, as one
    /// region of the world's remote places (about 330 points today).
    static let minimumPoints = 8
    /// The fixed partition of the catalogue into what is requested together: each tile with at least
    /// `minimumPoints` places on its own, and every sparser tile in one shared region. It depends only
    /// on the bundled catalogue, never on the place viewed or where the person is.
    nonisolated struct Regions: Sendable {
        /// Each region's requests, whole and in order (`chunks`).
        let requests: [[[Park]]]
        /// The region of each tile that holds a catalogue place.
        let regionOfTile: [Tile: Int]
        init(_ catalog: [Park], minimum: Int = CatalogForecast.minimumPoints) {
            var byTile: [Tile: [Park]] = [:]
            for place in catalog where place.isCatalogPlace { if let tile = Tile(place) { byTile[tile, default: []].append(place) } }
            var requests: [[[Park]]] = [], regionOfTile: [Tile: Int] = [:], sparse: [Park] = [], sparseTiles: [Tile] = []
            for tile in byTile.keys.sorted() {
                let members = byTile[tile] ?? []
                if members.count >= minimum {
                    regionOfTile[tile] = requests.count
                    requests.append(CatalogForecast.chunks(members))
                } else { sparse += members; sparseTiles.append(tile) }
            }
            if !sparse.isEmpty {
                for tile in sparseTiles { regionOfTile[tile] = requests.count }
                requests.append(CatalogForecast.chunks(sparse))
            }
            self.requests = requests; self.regionOfTile = regionOfTile
        }
        /// The requests that cover `wanted`: for each catalogue place among them, in order, its whole
        /// region, each region once, within `budget` points (the first region always goes). Curated
        /// parks and saved spots among `wanted` are ignored: they have requests of their own.
        func plan(wanted: [Park], budget: Int = CatalogForecast.maxPointsPerRefresh) -> [[Park]] {
            var regions: [Int] = [], seen = Set<Int>()
            for place in wanted where place.isCatalogPlace {
                guard let tile = Tile(place), let region = regionOfTile[tile], seen.insert(region).inserted else { continue }
                regions.append(region)
            }
            var planned: [[Park]] = [], points = 0
            for region in regions {
                let count = requests[region].reduce(0) { $0 + $1.count }
                if !planned.isEmpty && points + count > budget { break }
                planned += requests[region]
                points += count
            }
            return planned
        }
    }
    /// The curated parks' request with these catalogue places' public coordinates: the same host,
    /// hours and fields, and nothing else (no name, id or zone).
    static func url(for places: [Park]) -> URL? {
        guard !places.isEmpty else { return nil }
        var parts = URLComponents()
        parts.scheme = "https"; parts.host = WeatherService.host; parts.path = "/v1/forecast"
        parts.queryItems = [URLQueryItem(name: "latitude", value: places.map { String($0.latitude) }.joined(separator: ",")),
            URLQueryItem(name: "longitude", value: places.map { String($0.longitude) }.joined(separator: ",")),
            URLQueryItem(name: "hourly", value: "cloud_cover"), URLQueryItem(name: "forecast_days", value: "15"), URLQueryItem(name: "past_days", value: "1"),
            URLQueryItem(name: "timeformat", value: "unixtime"), URLQueryItem(name: "timezone", value: "GMT")]
        return parts.url
    }
}
nonisolated protocol HTTPTransport: Sendable {
    func get(_ url: URL) async throws -> Data
    /// With request headers (the NPS key travels as `X-Api-Key`, never in the URL) and whether the
    /// request may use a constrained network (Low Data Mode). Transports that ignore both may rely
    /// on the default, which calls `get(_:)`.
    func get(_ url: URL, headers: [String: String], constrained: Bool) async throws -> Data
}
nonisolated extension HTTPTransport {
    func get(_ url: URL, headers: [String: String], constrained: Bool) async throws -> Data { try await get(url) }
}
/// The server answered, but not with success: 429 when the shared quota is spent, 403 for a
/// refused key, 5xx when it is struggling, 3xx when a captive portal answered instead. Only 429
/// and 5xx make the services wait before asking again (`Backoff`).
nonisolated struct HTTPStatusError: Error, Sendable {
    let status: Int
    /// The server's own `Retry-After`, in seconds from its answer, when it sent one.
    var retryAfter: TimeInterval?=nil
    /// The short reason in an error body (`{"error":true,"reason":"…"}`): Open-Meteo says there
    /// which of its limits was reached (`Backoff.Window`). Matched, never shown.
    var reason: String?=nil
    /// The service refused this request itself (a 4xx other than 429: a refused key, a request it
    /// cannot serve), so asking again at once would be refused the same way. A 429 or 5xx is about the
    /// service's load (`HostBackoff` waits it out) and a 3xx about the network (a Wi-Fi sign-in page):
    /// neither says anything lasting about the request.
    var refusesRequest: Bool { (400..<500).contains(status) && status != 429 }
    /// `Retry-After` as seconds or as an HTTP date; nil when absent or unreadable.
    static func retryAfter(_ value: String?, now: Date) -> TimeInterval? {
        guard let value=value?.trimmingCharacters(in: .whitespaces), !value.isEmpty else { return nil }
        if let seconds=TimeInterval(value) { return seconds.isFinite && seconds>=0 ? seconds : nil }
        let format=DateFormatter()
        format.locale=Locale(identifier: "en_US_POSIX"); format.timeZone=TimeZone(identifier: "GMT")
        format.dateFormat="EEE, dd MMM yyyy HH:mm:ss zzz"
        return format.date(from: value).map { max(0, $0.timeIntervalSince(now)) }
    }
    /// The `reason` of a small JSON error body, if it has one.
    static func reason(in body: Data) -> String? {
        struct Body: Decodable { let reason: String? }
        guard body.count<=4096 else { return nil }
        return (try? JSONDecoder().decode(Body.self, from: body))?.reason.map { String($0.prefix(200)) }
    }
}
/// How long to leave a host alone after it refused a request. Without a hint: an hour after 429
/// (the NPS key is shared by every install, 1,000 requests an hour), fifteen minutes after a server
/// error, doubling with each refusal in a row. A `Retry-After` is honoured as given. Open-Meteo
/// names the limit it reached (per minute, hour or day, per network address, in fixed UTC windows,
/// verified in its server source on 2026-10-11), so Nyx waits for that window to reset. A little
/// jitter keeps devices refused together from returning together. A 3xx (a campground Wi-Fi
/// sign-in page), any other 4xx, being offline or a switch turned off never waits: the service
/// itself did not ask for less traffic. Nothing ever retries on its own; the next refresh asks.
nonisolated enum Backoff {
    static func delay(after error: any Error) -> TimeInterval? {
        guard let status=(error as? HTTPStatusError)?.status else { return nil }
        if status == 429 { return 3600 }
        return (500..<600).contains(status) ? 900 : nil
    }
    /// The longest Nyx ever waits on its own reckoning (a server's later reset is still honoured).
    static let longest: TimeInterval=24*3600
    /// The limit an Open-Meteo 429 names: its windows reset on the UTC minute, hour and day.
    enum Window: Equatable {
        case minute, hour, day, concurrent
        init?(_ reason: String?) {
            guard let reason=reason?.lowercased() else { return nil }
            if reason.contains("daily") { self = .day }
            else if reason.contains("hourly") { self = .hour }
            else if reason.contains("minutely") { self = .minute }
            else if reason.contains("concurrent") { self = .concurrent }
            else { return nil }
        }
        /// The next reset after `now` (UTC), for the windows that reset.
        func reset(after now: Date) -> Date {
            let length: TimeInterval = switch self { case .minute, .concurrent: 60; case .hour: 3600; case .day: 86400 }
            let t=now.timeIntervalSince1970
            return Date(timeIntervalSince1970: ((t/length).rounded(.down)+1)*length)
        }
        /// How far past the reset a device may return at most (`jitter` spreads them).
        var spread: TimeInterval { switch self { case .minute, .concurrent: 30; case .hour: 600; case .day: 1800 } }
    }
    /// The wait after the `strike`-th refusal in a row (1 for the first); `jitter` in 0..<1.
    static func wait(after error: any Error, strike: Int, now: Date, jitter: Double) -> TimeInterval? {
        guard let refusal=error as? HTTPStatusError, let base=delay(after: error) else { return nil }
        let doubling=pow(2, Double(min(max(strike, 1)-1, 10))), jitter=min(max(jitter, 0), 1)
        // The server's own time, never shortened, a few seconds more for the spread.
        if let after=refusal.retryAfter { return min(after, longest)+jitter*min(60, max(1, after*0.1)) }
        if refusal.status == 429, let window=Window(refusal.reason) {
            let reset=window.reset(after: now).timeIntervalSince(now)
            switch window {
            // Back at the next window, and a window later for every refusal in a row since.
            case .minute: return min(reset+60*(doubling-1), 3600)+jitter*window.spread
            case .hour: return min(reset+3600*(doubling-1), longest)+jitter*window.spread
            // The day's quota returns at midnight UTC, and not before.
            case .day: return reset+jitter*window.spread
            case .concurrent: return min(60*doubling, 3600)+jitter*window.spread
            }
        }
        // No hint: the base wait, doubling, a little shorter at random so returns spread out.
        let cap: TimeInterval=refusal.status == 429 ? longest : 6*3600
        return min(base*doubling, cap)*(1-0.2*jitter)
    }
    /// True when the request failed only because Low Data Mode keeps it off a constrained network.
    static func constrained(_ error: any Error) -> Bool {
        guard let error=error as? URLError else { return false }
        let reason=error.networkUnavailableReason ?? (error.userInfo[NSURLErrorNetworkUnavailableReasonKey] as? Int).flatMap(URLError.NetworkUnavailableReason.init(rawValue:))
        return reason == .constrained
    }
}
/// When each host may be asked again after refusing a request, and how many refusals in a row it
/// has made. Kept on disk, so a quota refusal survives a relaunch instead of every cold launch
/// asking again at once. Per host: the forecast, air-quality and park services refuse independently.
/// Requests to one host can be on their way together, so every answer is read against when its
/// request was sent: refusals of requests sent before the last refusal arrived are that same
/// refusal, not a streak, and a success for one of them says nothing about the host since.
nonisolated final class HostBackoff: Sendable {
    nonisolated struct Hold: Codable, Sendable, Equatable {
        var until: Date
        var strikes: Int
        /// When the refusal that set the latest strike arrived. Optional, so holds kept before it
        /// was recorded still read (as a refusal any later answer may end).
        var refusedAt: Date?=nil
    }
    private let state: Mutex<[String: Hold]>
    private let writer: OrderedWriter
    private let random: @Sendable () -> Double
    /// `file` nil keeps the holds in memory only (tests, and services that do not persist).
    /// `random` (0..<1) spreads the waits; tests pin it.
    init(file: URL?, now: Date = .now, random: @escaping @Sendable () -> Double = { Double.random(in: 0..<1) }) {
        self.writer=OrderedWriter(file: file); self.random=random
        let data=file.flatMap { try? Data(contentsOf: $0) }
        // Earlier versions kept a date per host; it reads as a first refusal.
        let stored=data.flatMap { try? JSONDecoder().decode([String: Hold].self, from: $0) }
            ?? data.flatMap { try? JSONDecoder().decode([String: Date].self, from: $0) }?.mapValues { Hold(until: $0, strikes: 1) } ?? [:]
        // A date further ahead than any backoff could set (a clock that moved) is not honoured;
        // one long past is no longer a streak.
        state=Mutex(stored.filter { $0.value.until<now.addingTimeInterval(Backoff.longest+2*3600) && $0.value.until>now.addingTimeInterval(-86400) })
    }
    static let shared=HostBackoff(file: CacheDirectory.url.appendingPathComponent("nyx-backoff.json"))
    func allows(_ host: String, now: Date = .now) -> Bool { state.withLock { now >= ($0[host]?.until ?? .distantPast) } }
    func retryAfter(_ host: String) -> Date? { state.withLock { $0[host]?.until } }
    func strikes(_ host: String) -> Int { state.withLock { $0[host]?.strikes ?? 0 } }
    /// Records a refusal, arriving `now`, of a request sent at `sentAt` (nil: sent after every
    /// refusal so far); anything `Backoff` does not wait for is ignored. Refusals less than a day
    /// apart count as a streak, and each one in a streak waits longer (`Backoff.wait`). A request
    /// sent before the last refusal arrived was refused for the same reason: it keeps the wait it
    /// earns, if longer, but adds no strike, so requests refused together never double the wait.
    func record(_ error: any Error, host: String, sentAt: Date? = nil, now: Date = .now) {
        guard Backoff.delay(after: error) != nil else { return }
        let jitter=random()
        let (snapshot, ticket)=state.withLock { holds -> ([String: Hold], Int) in
            let previous=holds[host]
            let joins=previous.flatMap { hold in hold.refusedAt.map { (sentAt ?? now)<$0 } } ?? false
            let strikes=previous.map { joins ? $0.strikes : now.timeIntervalSince($0.until)<86400 ? $0.strikes+1 : 1 } ?? 1
            let wait=Backoff.wait(after: error, strike: strikes, now: now, jitter: jitter) ?? 0
            holds[host]=Hold(until: max(previous?.until ?? .distantPast, now.addingTimeInterval(wait)), strikes: strikes,
                             refusedAt: joins ? previous?.refusedAt : now)
            holds=holds.filter { $0.value.until>now.addingTimeInterval(-86400) }
            return (holds, writer.ticket())
        }
        writer.write(snapshot, ticket: ticket)
    }
    /// The host answered a request sent at `sentAt`: its streak is over, unless the request was
    /// sent before the last refusal arrived (it was already on its way, and says nothing about the
    /// host since). Nil ends the streak whatever was sent when (a new key, say).
    func succeeded(_ host: String, sentAt: Date? = nil) {
        let changed=state.withLock { holds -> ([String: Hold], Int)? in
            guard let hold=holds[host] else { return nil }
            if let sentAt, let refused=hold.refusedAt, sentAt <= refused { return nil }
            holds.removeValue(forKey: host)
            return (holds, writer.ticket())
        }
        if case let (snapshot, ticket)?=changed { writer.write(snapshot, ticket: ticket) }
    }
}
/// Writes snapshots of one file's contents in the order they were taken. A snapshot is taken (and
/// numbered with `ticket`) under the lock of the type that keeps it, then written outside it, so the
/// disk is never held under that lock; a snapshot older than one already written is dropped, so the
/// file never goes back.
nonisolated final class OrderedWriter: Sendable {
    private let file: URL?
    private let order=Mutex<(taken: Int, written: Int)>((0, 0))
    init(file: URL?) { self.file=file }
    /// The number of a snapshot taken now; called under the lock the snapshot is taken under.
    func ticket() -> Int { order.withLock { $0.taken+=1; return $0.taken } }
    func write<T: Encodable>(_ value: T, ticket: Int) {
        guard let file, let data=try? JSONEncoder().encode(value) else { return }
        order.withLock { order in
            guard ticket>order.written else { return }
            try? data.write(to: file, options: .atomic)
            order.written=ticket
        }
    }
}
/// What Open-Meteo counts a request as. Its free service is limited in "calls", not requests, and
/// weighs each location of a request on its own: `max(1, v/10, v/10 × d/14)`, where `v` is the
/// number of weather variables times the number of models and `d` the days of data (forecast plus
/// past days). So every place in a request is at least one call, and a request for 63 parks is 63
/// calls. Read from Open-Meteo's server source (`ForecastApiResult.calculateQueryWeight`) on
/// 2026-10-11.
nonisolated enum CallWeight {
    static func of(_ url: URL) -> Double {
        let items=URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        func list(_ name: String) -> [String] { value(name)?.split(separator: ",").map(String.init).filter { !$0.isEmpty } ?? [] }
        let locations=max(1, list("latitude").count)
        let variables=max(1, ["hourly", "daily", "current", "minutely_15"].reduce(0) { $0+list($1).count })
        let models=max(1, list("models").count)
        // Open-Meteo's defaults: seven days of forecast, five for air quality.
        let forecastDays=value("forecast_days").flatMap(Int.init) ?? (url.path.hasSuffix("air-quality") ? 5 : 7)
        let days=max(1, forecastDays+(value("past_days").flatMap(Int.init) ?? 0))
        let variableShare=Double(variables*models)/10
        return Double(locations)*max(1, variableShare, variableShare*Double(days)/14)
    }
}
/// This device's own ceiling on Open-Meteo calls, per host, in the same fixed UTC windows as the
/// service's limits (600 a minute, 5,000 an hour, 10,000 a day for each network address). Kept
/// well below them, because carriers and campground Wi-Fi put many devices behind one address.
/// Browsing the world (catalogue tiles) stops earlier than the parks' own forecast, so looking
/// around can never leave tonight's forecast without room.
nonisolated struct CallBudget: Sendable, Equatable {
    nonisolated struct Caps: Sendable, Equatable {
        let minute: Double
        let hour: Double
        let day: Double
    }
    /// The parks, saved spots, forecast detail and Haleakalā's summit layers.
    let essential: Caps
    /// World catalogue tiles.
    let browsing: Caps
    static let standard=CallBudget(essential: Caps(minute: 400, hour: 1_000, day: 3_000), browsing: Caps(minute: 300, hour: 700, day: 2_000))
}
/// Every Open-Meteo request this device made in the last day or so: when, to which host, and what
/// Open-Meteo counts it as (`CallWeight`). Kept in Application Support on this device and never
/// sent anywhere. It holds requests to the budget (`CallBudget`) and tells Your privacy how many
/// forecast requests went out today.
nonisolated final class CallLedger: Sendable {
    nonisolated struct Entry: Codable, Sendable, Equatable {
        let id: UUID
        let date: Date
        let host: String
        var calls: Double
    }
    private let state: Mutex<[Entry]>
    private let writer: OrderedWriter
    /// `file` nil keeps the ledger in memory only (tests, and services that do not persist).
    init(file: URL?, now: Date = .now) {
        self.writer=OrderedWriter(file: file)
        let stored=file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? []
        state=Mutex(stored.filter { $0.date>now.addingTimeInterval(-Self.kept) && $0.date<now.addingTimeInterval(3600) })
    }
    static let shared=CallLedger(file: CacheDirectory.url.appendingPathComponent("nyx-calls.json"))
    /// A little over a day: the UTC day and the local day both fit, whatever the time zone.
    static let kept: TimeInterval=50*3600
    /// The start of the UTC minute, hour or day holding `now`: the service's own windows.
    static func windowStart(_ now: Date, length: TimeInterval) -> Date {
        Date(timeIntervalSince1970: (now.timeIntervalSince1970/length).rounded(.down)*length)
    }
    /// Calls counted for `host` from `start` on.
    func used(_ host: String, since start: Date) -> Double {
        state.withLock { $0.reduce(0) { $1.host == host && $1.date >= start ? $0+$1.calls : $0 } }
    }
    /// Whether a request of `calls` fits every window. An empty window takes any one request, as
    /// the service does (it checks usage before a request, not its size), so no tile is ever out of reach.
    private static func fits(_ entries: [Entry], host: String, calls: Double, caps: CallBudget.Caps, now: Date) -> Bool {
        for (length, cap) in [(60.0, caps.minute), (3600.0, caps.hour), (86400.0, caps.day)] {
            let start=windowStart(now, length: length)
            let used=entries.reduce(0) { $1.host == host && $1.date >= start ? $0+$1.calls : $0 }
            if used>0 && used+calls>cap { return false }
        }
        return true
    }
    func allows(_ host: String, calls: Double, caps: CallBudget.Caps, now: Date = .now) -> Bool {
        state.withLock { Self.fits($0, host: host, calls: calls, caps: caps, now: now) }
    }
    /// Counts a request before it goes, so requests sent together cannot overrun the budget; nil
    /// (nothing counted) when it does not fit.
    func reserve(_ host: String, calls: Double, caps: CallBudget.Caps, now: Date = .now) -> UUID? {
        let id=UUID()
        let reserved=state.withLock { entries -> ([Entry], Int)? in
            guard Self.fits(entries, host: host, calls: calls, caps: caps, now: now) else { return nil }
            entries=entries.filter { $0.date>now.addingTimeInterval(-Self.kept) }
            entries.append(Entry(id: id, date: now, host: host, calls: calls))
            return (entries, writer.ticket())
        }
        guard case let (snapshot, ticket)?=reserved else { return nil }
        writer.write(snapshot, ticket: ticket)
        return id
    }
    /// What the request finally counted as (a refused request is one call).
    func settle(_ id: UUID, calls: Double) {
        let (snapshot, ticket)=state.withLock { entries -> ([Entry], Int) in
            if let index=entries.firstIndex(where: { $0.id == id }) { entries[index].calls=calls }
            return (entries, writer.ticket())
        }
        writer.write(snapshot, ticket: ticket)
    }
    /// The request never reached the service (offline, a switch turned off, Low Data Mode).
    func cancel(_ id: UUID) {
        let (snapshot, ticket)=state.withLock { entries -> ([Entry], Int) in entries.removeAll { $0.id == id }; return (entries, writer.ticket()) }
        writer.write(snapshot, ticket: ticket)
    }
    /// Requests to Open-Meteo's hosts since local midnight, and the calls they count as.
    func today(now: Date = .now, calendar: Calendar = .current) -> (requests: Int, calls: Double) {
        let start=calendar.startOfDay(for: now)
        return state.withLock { entries in
            let today=entries.filter { $0.date >= start && $0.host.hasSuffix("open-meteo.com") }
            return (today.count, today.reduce(0) { $0+$1.calls })
        }
    }
}
/// How long a forecast is used before it is asked for again, by what it is. Open-Meteo's models
/// update hourly (GFS and HRRR, behind the best-match forecast over the US), every three hours
/// (ICON), every six (ECMWF IFS) and every twelve (CAMS, the smoke forecast). In normal use clouds
/// are asked for once they are six hours old and forecast detail at twelve. Pulling to refresh asks
/// sooner, but never before the fastest model behind that forecast can have run again: an hour for
/// clouds, three hours for model comparison and layers, and never for smoke (CAMS runs twice a day).
nonisolated enum ForecastReuse {
    static let clouds: TimeInterval=6*3600
    static let cloudsForced: TimeInterval=3600
    static let detail: TimeInterval=12*3600
    static let detailForced: TimeInterval=3*3600
    static let airForced: TimeInterval=12*3600
    /// Due when older than `normal`, or with `force` older than `forced`; always when there is none.
    /// Also due when stamped well after `now` (`Forecast.ahead`): kept while the device clock ran ahead,
    /// its age says nothing, and `Forecast.newer` lets the fresh answer take its place.
    static func due(_ updated: Date?, now: Date, force: Bool, normal: TimeInterval, forced: TimeInterval) -> Bool {
        guard let updated else { return true }
        let age=now.timeIntervalSince(updated)
        return age>=normal || (force && age>=forced) || Forecast.ahead(updated, of: now)
    }
    static func cloudsDue(_ updated: Date?, now: Date, force: Bool) -> Bool {
        due(updated, now: now, force: force, normal: clouds, forced: cloudsForced)
    }
    /// After a request the service answered with nothing usable for a place (a refusal of the request
    /// itself, `HTTPStatusError.refusesRequest`, or an answer Nyx cannot read, such as a renamed field), that place is asked again an hour later, or ten
    /// minutes later when pulled to refresh: never on every refresh, however often the screens ask.
    static let retry: TimeInterval=3600
    static let retryForced: TimeInterval=600
    /// Whether a place last tried at `tried` (nil: never, or it succeeded since) may be asked again.
    static func retryable(_ tried: Date?, now: Date, force: Bool) -> Bool { due(tried, now: now, force: force, normal: retry, forced: retryForced) }
}
/// Hands what a service has just kept to whoever shows it (the planner), as it lands: a request that
/// outlives the screen that asked (it went back, or a background refresh ran out of time) still
/// reaches the screens. Each delivery is its own task, so deliveries can arrive out of order; the
/// receiver keeps only what is newer than what it has.
nonisolated final class StoreObserver<Value: Sendable>: Sendable {
    private let handler=Mutex<(@Sendable (Value) async -> Void)?>(nil)
    init() {}
    func set(_ handler: @escaping @Sendable (Value) async -> Void) { self.handler.withLock { $0=handler } }
    func send(_ value: Value) {
        guard let handler=handler.withLock({ $0 }) else { return }
        Task { await handler(value) }
    }
}
/// One request to an Open-Meteo host, sent only while the host is not cooling down and the
/// request fits this device's budget; counted in the ledger, its refusal recorded. Never retried.
nonisolated enum ForecastRequest {
    /// Not sent: the service asked Nyx to wait, or this device's budget for now is spent.
    nonisolated struct HeldBack: Error {}
    static func get(_ url: URL, transport: any HTTPTransport, constrained: Bool, backoff: HostBackoff, ledger: CallLedger,
                    caps: CallBudget.Caps, clock: @Sendable () -> Date) async throws -> Data {
        guard let host=url.host else { throw URLError(.unsupportedURL) }
        let now=clock()
        guard backoff.allows(host, now: now), let ticket=ledger.reserve(host, calls: CallWeight.of(url), caps: caps, now: now) else { throw HeldBack() }
        do {
            let data=try await transport.get(url, headers: [:], constrained: constrained)
            backoff.succeeded(host, sentAt: now)
            return data
        } catch {
            // Open-Meteo counts a request it answered with an error as one call, and one that never
            // left this device as none. Any other failure (a timeout, a dropped connection, a request
            // cancelled on its way, an answer too large) may have reached it: counted in full, as sent.
            if error is HTTPStatusError { ledger.settle(ticket, calls: 1) } else if unsent(error) { ledger.cancel(ticket) }
            backoff.record(error, host: host, sentAt: now, now: clock())
            throw error
        }
    }
    /// Whether a failure proves the request never reached the service: refused before connecting
    /// (`SafeHTTP.refusedBeforeConnecting`), held off a constrained network by Low Data Mode, no
    /// connection at all (cellular data off for Nyx, roaming off abroad, or a call holding the
    /// line included), or a host that could not be found or connected to.
    static func unsent(_ error: any Error) -> Bool {
        if SafeHTTP.refusedBeforeConnecting(error) || Backoff.constrained(error) { return true }
        guard let code=(error as? URLError)?.code else { return false }
        return [.notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff, .callIsActive,
                .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed].contains(code)
    }
}
/// How the last request for the parks' or saved spots' clouds went, as Tonight says it.
nonisolated enum ForecastAttempt: Sendable, Equatable {
    /// Answered with forecasts, or nothing has been asked yet.
    case answered
    /// Due but not sent: the service asked Nyx to wait, or this device's budget is spent (`ForecastRequest.HeldBack`).
    case heldBack
    /// Failed for want of a connection: "Refresh when a connection returns" is true.
    case offline
    /// Answered with an error or with nothing Nyx can read, or failed some other way while online.
    case unusable
    /// What a failed request says; nil for a request cancelled on its way, which says nothing about the forecast.
    init?(_ error: any Error) {
        if error is ForecastRequest.HeldBack { self = .heldBack; return }
        if error is CancellationError { return nil }
        guard let code=(error as? URLError)?.code else { self = .unusable; return }
        switch code {
        case .cancelled: return nil
        case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff, .callIsActive,
             .timedOut, .networkConnectionLost, .cannotConnectToHost, .dnsLookupFailed, .cannotFindHost: self = .offline
        default: self = .unusable
        }
    }
}
/// A redirect is never followed. Runtime requests can reach exactly four hosts, each behind its
/// own switch in Your privacy: park updates, forecasts, (since 2026-10-05) the aerosol forecast
/// that warns of smoke, and (since 2026-10-15) NOAA's aurora forecast. Nyx on Vision Pro reaches
/// the same four, behind the same switches (`SafeHTTP.preferences`).
nonisolated final class HostGuard: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
nonisolated struct SafeHTTP: HTTPTransport {
    /// Each host and the preference that must not be off before it is contacted, on iPhone, iPad
    /// and Vision Pro alike (since 2026-10-14 the headset asks for smoke and park alerts too, so its
    /// scores and closures match the iPhone's; since 2026-10-15 both ask NOAA for the aurora forecast).
    static let preferences: [String: String] = Dictionary(uniqueKeysWithValues: NetworkService.allCases.map { ($0.host, $0.key) })
    static var hosts: Set<String> { Set(preferences.keys) }
    /// Where the switches live; tests use their own suite.
    let suite: String?
    /// One ephemeral session per transport, reused for every request: no cookies, no cache, and
    /// one TLS handshake per host instead of one per request. A session holds its delegate until it
    /// is invalidated, so it lives as long as the app: services share `shared` rather than making one each.
    private let session: URLSession
    /// The transport every service uses unless a test hands it its own: one session for the app,
    /// however many services Siri, Shortcuts or a background refresh build.
    static let shared=SafeHTTP()
    /// The most a response may hold. The largest answer Nyx asks for, the cloud forecast for 1,000
    /// catalogue places in one request, is about 5.5 MB (546 KB measured for 100 places on
    /// 2026-10-12); the NPS campgrounds for all 63 parks about 2 MB. A body past this is refused
    /// as it arrives, never held in memory whole: no host answers Nyx with that much.
    static let maxResponseBytes=16_000_000
    /// `protocols`: the tests' stand-in servers (`URLProtocol`), answered without a network.
    init(suite: String? = nil, protocols: [AnyClass] = []) {
        self.suite=suite
        let configuration=URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest=20
        configuration.timeoutIntervalForResource=30
        configuration.httpCookieStorage=nil
        configuration.urlCache=nil
        if !protocols.isEmpty { configuration.protocolClasses=protocols }
        session=URLSession(configuration: configuration, delegate: HostGuard(), delegateQueue: nil)
    }
    func get(_ url: URL) async throws -> Data { try await get(url, headers: [:], constrained: true) }
    /// Why a request may not be made, decided before any connection: `.unsupportedURL` for anything
    /// but HTTPS to the listed hosts, `.cancelled` when that host's switch is off; nil when allowed.
    /// Thrown marked (`refusedBeforeConnecting`), so the call ledger never counts it.
    static func refusal(_ url: URL, defaults: UserDefaults) -> URLError.Code? {
        guard url.scheme == "https", let host=url.host, let preference=preferences[host] else { return .unsupportedURL }
        return defaults.object(forKey: preference) as? Bool == false ? .cancelled : nil
    }
    private static let refusedKey="NyxRefusedBeforeConnecting"
    /// True for the error `get` throws for a `refusal`, before any connection is made.
    static func refusedBeforeConnecting(_ error: any Error) -> Bool { (error as? URLError)?.userInfo[refusedKey] as? Bool == true }
    func get(_ url: URL, headers: [String: String], constrained: Bool) async throws -> Data {
        let defaults=suite.flatMap(UserDefaults.init(suiteName:)) ?? .standard
        // Checked before any connection is made: a switch turned off means no request at all.
        if let refusal=Self.refusal(url, defaults: defaults) { throw URLError(refusal, userInfo: [Self.refusedKey: true]) }
        var request=URLRequest(url: url)
        for (field, value) in headers { request.setValue(value, forHTTPHeaderField: field) }
        request.allowsConstrainedNetworkAccess=constrained
        let (bytes,response)=try await session.bytes(for: request)
        guard let http=response as? HTTPURLResponse else { bytes.task.cancel(); throw URLError(.badServerResponse) }
        // Refused by its declared length before a byte is read, else counted as it streams in.
        let limit=Self.maxResponseBytes
        guard response.expectedContentLength<=Int64(limit) else { bytes.task.cancel(); throw URLError(.dataLengthExceedsMaximum) }
        var data=Data()
        data.reserveCapacity(Int(max(0, response.expectedContentLength)))
        for try await byte in bytes {
            guard data.count<limit else { bytes.task.cancel(); throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        guard (200..<300).contains(http.statusCode) else {
            throw HTTPStatusError(status: http.statusCode, retryAfter: HTTPStatusError.retryAfter(http.value(forHTTPHeaderField: "Retry-After"), now: .now),
                                  reason: HTTPStatusError.reason(in: data))
        }
        return data
    }
}
/// The last forecasts and park updates. Application Support, not Caches: iOS empties Caches when
/// storage runs low, and these files are what keep clouds and closures available offline. They are
/// excluded from backup because they can always be fetched again.
nonisolated enum CacheDirectory {
    static let url: URL = {
        let manager=FileManager.default
        guard var folder=manager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?.appendingPathComponent("Offline", isDirectory: true),
              (try? manager.createDirectory(at: folder, withIntermediateDirectories: true)) != nil else { return legacyFolder }
        var values=URLResourceValues()
        values.isExcludedFromBackup=true
        try? folder.setResourceValues(values)
        return folder
    }()
    /// Where earlier versions kept these files; still read until the next successful update.
    static var legacyFolder: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
    }
    /// A file that is missing costs one existence check, not two failed reads. A park's forecast is
    /// read only once `ForecastPoints` has dropped any kept for a point the park no longer uses.
    static func read<T: Decodable>(_ type: T.Type, name: String) -> T? {
        if ForecastPoints.prefixes.contains(where: name.hasPrefix) { ForecastPoints.reconcileOnce() }
        let file="nyx-\(name).json", manager=FileManager.default
        let current=url.appendingPathComponent(file), old=legacyFolder.appendingPathComponent(file)
        let source=manager.fileExists(atPath: current.path) ? current : manager.fileExists(atPath: old.path) ? old : nil
        guard let source, let data=try? Data(contentsOf: source) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
    static func write<T: Encodable>(_ value: T, name: String) {
        guard let data=try? JSONEncoder().encode(value) else { return }
        try? data.write(to: url.appendingPathComponent("nyx-\(name).json"), options: .atomic)
    }
    static func remove(name: String) {
        for folder in [url, legacyFolder] { try? FileManager.default.removeItem(at: folder.appendingPathComponent("nyx-\(name).json")) }
    }
}
/// A kept forecast belongs to the point it was asked for. When a park's forecast point moves (its
/// first viewing spot corrected or replaced), the clouds, smoke and layers kept for the old point are
/// for somewhere else, so they are dropped before anything reads them, and the park waits for a
/// forecast of its own point (the usual clouds stand in until then, as for any park without one).
/// The points last seen are kept beside the forecasts (`nyx-points.json`).
nonisolated enum ForecastPoints {
    /// The kept files that describe one park's point: clouds, smoke and cloud layers, summit layers.
    static let prefixes=["weather-", "detail-", "summit-"]
    /// Parks whose point moved before points were kept: their forecasts from earlier versions are
    /// dropped once. Great Basin's first spot was corrected on 2026-10-15 (it sat on Wheeler Peak's flank);
    /// Denali and Kenai Fjords moved from their centres to visitor centres (`Park.forecastSite`) on 2026-10-31;
    /// the other sixteen when every viewing spot was re-sourced from federal records on 2026-12-15 (100 m to 3.9 km).
    static let movedBeforeLedger: Set<String>=["dena", "grba", "kefj",
                                               "acad", "arch", "badl", "brca", "cany", "care", "cave", "crla",
                                               "deva", "jotr", "meve", "neri", "shen", "wica", "yose", "zion"]
    /// A move smaller than this keeps the forecast (Open-Meteo answers on a grid of about 1 to 11 km).
    static let tolerance=100.0
    private static let once: Void = {
        let folders=[CacheDirectory.url, CacheDirectory.legacyFolder]
        reconcile(parks: (try? ParkData.load()) ?? [], folders: folders)
        // Off the caller's thread: a traveller's folder can hold a few thousand kept forecasts.
        Task.detached(priority: .utility) { sweep(folders: folders) }
    }()
    /// Forecasts kept this long without being written again are let go. A forecast reaches 15 days
    /// ahead, so by then every hour in it has passed; without this, each place ever looked at abroad
    /// and each deleted spot left its files behind for good. A night they covered is scored on the
    /// usual clouds instead, and says so, like any night without a forecast.
    static let stale: TimeInterval=30*86_400
    /// Removes kept forecasts (clouds, smoke and layers, summit layers) last written before `now − stale`.
    /// Returns the file names removed.
    @discardableResult
    static func sweep(folders: [URL], now: Date = .now) -> [String] {
        let manager=FileManager.default
        var removed: [String]=[]
        for folder in folders {
            guard let files=try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey]) else { continue }
            for file in files {
                let name=file.lastPathComponent
                guard name.hasSuffix(".json"), prefixes.contains(where: { name.hasPrefix("nyx-"+$0) }),
                      let written=(try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
                      now.timeIntervalSince(written) > stale, (try? manager.removeItem(at: file)) != nil else { continue }
                removed.append(name)
            }
        }
        return removed
    }
    static func reconcileOnce() { once }
    /// Whether what another copy of a park kept (the widgets' snapshot, written before an update) was asked
    /// for at this park's own point. A park the copy does not name is taken as it is.
    static func sharesPoint(_ park: Park, with copy: Park?) -> Bool {
        guard let copy else { return true }
        let a=park.forecastPoint, b=copy.forecastPoint
        return Park.distance(a.latitude, a.longitude, b.latitude, b.longitude) <= tolerance
    }
    /// Compares each park's forecast point with the one kept, drops the moved parks' forecasts and
    /// keeps the new points. Without kept points (the first run of this version) only the parks in
    /// `movedBeforeLedger` count as moved. The points live in the first folder; forecasts are dropped
    /// from every folder (earlier versions kept them elsewhere). Returns the parks whose forecasts were dropped.
    @discardableResult
    static func reconcile(parks: [Park], folders: [URL]) -> [String] {
        guard !parks.isEmpty, let folder=folders.first else { return [] }
        let file=folder.appendingPathComponent("nyx-points.json")
        let kept=(try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([String: [Double]].self, from: $0) }
        var points: [String: [Double]]=[:], moved: [String]=[]
        for park in parks {
            let point=park.forecastPoint
            points[park.id]=[point.latitude, point.longitude]
            let wasMoved: Bool
            if let kept {
                wasMoved=kept[park.id].map { $0.count == 2 && Park.distance($0[0], $0[1], point.latitude, point.longitude) > tolerance } ?? false
            } else {
                wasMoved=movedBeforeLedger.contains(park.id)
            }
            if wasMoved {
                moved.append(park.id)
                for prefix in prefixes {
                    for base in folders { try? FileManager.default.removeItem(at: base.appendingPathComponent("nyx-\(prefix)\(park.id).json")) }
                }
            }
        }
        if kept != points, let data=try? JSONEncoder().encode(points) { try? data.write(to: file, options: .atomic) }
        return moved
    }
}
extension Park {
    /// Where the forecast is asked for: the park's first named viewing spot (where people actually
    /// stand under the sky, often far higher or lower than the park's centre point), else its
    /// forecast-only point (`forecastSite`, a visitor centre: the park's centre is wilderness, or high
    /// above where people stand, as at Great Sand Dunes), else the
    /// park's own coordinates. Open-Meteo corrects for the terrain height at the point it is given.
    /// Moving a point drops the forecasts kept for the old one (`ForecastPoints.reconcile`).
    nonisolated var forecastPoint: (latitude: Double, longitude: Double) {
        viewingSpots.first.map { ($0.latitude, $0.longitude) } ?? forecastSite.map { ($0.latitude, $0.longitude) } ?? (latitude, longitude)
    }
}
/// Open-Meteo answers one coordinate with an object and several with an array, in request order.
nonisolated enum OpenMeteoAnswer {
    /// Every answer in request order; empty when the body cannot be read.
    static func decode<T: Decodable>(_ type: T.Type, from data: Data) -> [T] {
        (try? JSONDecoder().decode([T].self, from: data)) ?? (try? JSONDecoder().decode(T.self, from: data)).map { [$0] } ?? []
    }
    /// Each place's hourly series for `keys`, with the places' `ids` in request order. A place whose
    /// answer is not whole is left out; empty unless there is one answer per place. `extras` are kept
    /// when they come whole and skipped otherwise, so context the score never reads cannot cost a
    /// place the series it does.
    static func series(_ data: Data, ids: [String], keys: [String], extras: [String] = [], now: Date) -> [(String, HourlySeries)] {
        struct Response: Decodable { let hourly: [String: [Double?]] }
        let decoded=decode(Response.self, from: data)
        guard decoded.count == ids.count else { return [] }
        return zip(ids, decoded).compactMap { id, response in
            guard let times=response.hourly["time"].map({ $0.compactMap { $0 } }), !times.isEmpty, times.count == response.hourly["time"]?.count else { return nil }
            var values: [String: [Double?]] = [:]
            for key in keys {
                guard let series=response.hourly[key], series.count == times.count else { return nil }
                values[key]=series
            }
            for key in extras { if let series=response.hourly[key], series.count == times.count { values[key]=series } }
            return (id, HourlySeries(updated: now, times: times, values: values))
        }
    }
}
/// Waiting on a request that several callers share (`WeatherService`, `ParkStore`). A cancelled
/// caller stops waiting at once and gets nil, without cancelling the request for the others; the
/// service decides whether anyone is still waiting.
nonisolated enum SharedRequest {
    static func value<T: Sendable>(of task: Task<T, Never>) async -> T? {
        let waiter=Waiter<T>()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                waiter.set(continuation)
                Task { waiter.resume(await task.value) }
                // Cancelled before the continuation was set: the handler below found nothing to resume.
                if Task.isCancelled { waiter.resume(nil) }
            }
        } onCancel: {
            waiter.resume(nil)
        }
    }
    /// Resumes its continuation once, with the value or with nil, whichever comes first.
    private final class Waiter<T: Sendable>: Sendable {
        private let state=Mutex<CheckedContinuation<T?, Never>?>(nil)
        func set(_ continuation: CheckedContinuation<T?, Never>) { state.withLock { $0=continuation } }
        func resume(_ value: T?) { state.withLock { $0.take() }?.resume(returning: value) }
    }
}
nonisolated protocol WeatherProviding: Sendable {
    func forecasts(for parks: [Park], network: Bool, force: Bool) async -> [String: Forecast]
    /// The cached forecasts, read once from disk off the main actor at launch.
    func hydrate(_ parks: [Park]) async -> [String: Forecast]
    /// Forecasts already read at launch (`CachePreload`), so no file is read again.
    func seed(_ cached: [String: Forecast], parks: [Park]) async
    /// Saved spots' clouds: cached, and with `network` refreshed in a request of their own
    /// (`SpotForecast`). Services without spots answer with nothing.
    func spotForecasts(for spots: [Park], network: Bool, force: Bool) async -> [String: Forecast]
    /// World catalogue places' clouds, by whole tiles (`CatalogForecast.Regions.plan`): every member of
    /// every request cached, and with `network` the requests that are due asked again. Services
    /// without a catalogue answer with nothing.
    func catalogForecasts(_ requests: [[Park]], network: Bool, force: Bool) async -> [String: Forecast]
    /// How the last request for the parks' or spots' forecast went (`ForecastAttempt`): held back
    /// because the service asked Nyx to wait or this device's budget was spent, failed offline,
    /// answered with nothing usable, or answered.
    func lastAttempt() async -> ForecastAttempt
    /// Called with every forecast the service keeps from a request, as it lands (`StoreObserver`).
    func observe(_ handler: @escaping @Sendable ([String: Forecast]) async -> Void)
}
nonisolated extension WeatherProviding {
    /// A provider that never fetches (a test double) has nothing to hand on.
    func observe(_ handler: @escaping @Sendable ([String: Forecast]) async -> Void) {}
    func spotForecasts(for spots: [Park], network: Bool, force: Bool) async -> [String: Forecast] { [:] }
    func catalogForecasts(_ requests: [[Park]], network: Bool, force: Bool) async -> [String: Forecast] { [:] }
    func lastAttempt() async -> ForecastAttempt { .answered }
    /// True when the parks' or spots' forecast was due but not asked for (`ForecastAttempt.heldBack`).
    func heldBack() async -> Bool { await lastAttempt() == .heldBack }
    func forecast(for park: Park, network: Bool, force: Bool = false) async -> Forecast? {
        await forecasts(for: [park], network: network, force: force)[park.id]
    }
}
actor WeatherService: WeatherProviding {
    static let host="api.open-meteo.com"
    private let transport: any HTTPTransport
    private let persist: Bool
    private let backoff: HostBackoff
    private let ledger: CallLedger
    private let budget: CallBudget
    private let clock: @Sendable () -> Date
    private var memory: [String: Forecast] = [:]
    /// Parks whose cache file has been looked for, found or not, so no file is read twice.
    private var loaded=Set<String>()
    /// Requests already on their way, so Tonight, Parks and saved parks never fetch the same park twice at once.
    private var inFlight: [String: Task<[String: Forecast], Never>] = [:]
    /// How many callers are still waiting on each request in flight.
    private var waiters: [Task<[String: Forecast], Never>: Int] = [:]
    /// The saved spots' request under way, if any, with the spots it asked about; later callers wait for it.
    private var spotFlight: (task: Task<[String: Forecast], Never>, attempted: Set<String>)?
    /// Callers waiting for the spots' request to end, the one that started it included (tests read it).
    private(set) var spotWaiting=0
    /// Catalogue tile requests under way, by their members; a caller asking for the same tile waits for it.
    private var catalogFlight: [String: Task<[String: Forecast], Never>] = [:]
    /// How the parks' or spots' last request went (`lastAttempt()`): set whenever one is due, so one
    /// that fails offline after a wait is said as offline, not paused.
    private var attempt=ForecastAttempt.answered
    /// When each park, spot or catalogue place was last sent and answered with nothing usable for it
    /// (`ForecastReuse.retryable`), by its id; cleared by a usable answer. The screens refresh often
    /// (the parks list on every scroll), and a request the service cannot answer must not go each time.
    private var tried: [String: Date]=[:]
    /// Where the spots' switch is read; tests use their own suite.
    private let suite: String?
    private let observer=StoreObserver<[String: Forecast]>()
    nonisolated func observe(_ handler: @escaping @Sendable ([String: Forecast]) async -> Void) { observer.set(handler) }
    init(transport: any HTTPTransport = SafeHTTP.shared, persist: Bool = true, backoff: HostBackoff? = nil, suite: String? = nil,
         ledger: CallLedger? = nil, budget: CallBudget = .standard, clock: @escaping @Sendable () -> Date = { .now }) {
        self.transport=transport; self.persist=persist; self.clock=clock; self.suite=suite; self.budget=budget
        self.backoff=backoff ?? (persist ? .shared : HostBackoff(file: nil))
        self.ledger=ledger ?? (persist ? .shared : CallLedger(file: nil))
    }
    func hydrate(_ parks: [Park]) async -> [String: Forecast] {
        for park in parks { load(park.id) }
        return memory
    }
    func seed(_ cached: [String: Forecast], parks: [Park]) {
        for park in parks where loaded.insert(park.id).inserted && memory[park.id] == nil { memory[park.id]=cached[park.id] }
    }
    /// Async, as the protocol declares it, so it is this method (not the protocol's default) that answers.
    func lastAttempt() async -> ForecastAttempt { attempt }
    private func load(_ id: String) {
        guard loaded.insert(id).inserted, memory[id] == nil, persist, let cached=CacheDirectory.read(Forecast.self, name: SpotForecast.cacheName(id)) else { return }
        memory[id]=cached
    }
    /// Cached forecasts for every park, refreshed in as few requests as possible: Open-Meteo
    /// accepts many coordinates at once, so all 63 parks cost two requests, not 63 (though
    /// Open-Meteo still counts each park as a call, `CallWeight`). The requests go one after the
    /// other, never side by side. A failed request keeps the last forecast; nothing is ever filled
    /// in as clear. Due at six hours, or at an hour when pulled to refresh (`ForecastReuse`).
    func forecasts(for parks: [Park], network: Bool, force: Bool = false) async -> [String: Forecast] {
        var result: [String: Forecast] = [:]
        var due: [Park] = []
        let now=clock()
        for park in parks {
            load(park.id)
            let cached=memory[park.id]
            if let cached { result[park.id]=cached }
            if network && ForecastReuse.cloudsDue(cached?.updated, now: now, force: force) && ForecastReuse.retryable(tried[park.id], now: now, force: force) { due.append(park) }
        }
        // The service asked Nyx to wait: the cached forecasts, and say so.
        if !due.isEmpty && !backoff.allows(Self.host, now: now) { attempt = .heldBack; due=[] }
        var waits: [Task<[String: Forecast], Never>] = due.compactMap { inFlight[$0.id] }
        let fresh=due.filter { inFlight[$0.id] == nil }
        if !fresh.isEmpty {
            let chunks=stride(from: 0, to: fresh.count, by: 50).map { Array(fresh[$0..<min(fresh.count, $0+50)]) }
            let task=Task { () -> [String: Forecast] in
                var fetched: [String: Forecast] = [:]
                for chunk in chunks {
                    guard !Task.isCancelled else { break }
                    guard let part=await self.fetch(chunk, caps: self.budget.essential) else { break }
                    // Kept by the request itself, not by whoever waits: a forecast that arrives after
                    // every caller stopped waiting still counts.
                    var kept: [String: Forecast] = [:]
                    for (park, forecast) in part { kept[park.id]=forecast }
                    self.keep(kept)
                    fetched.merge(kept) { _, new in new }
                }
                return fetched
            }
            for park in fresh { inFlight[park.id]=task }
            waits.append(task)
        }
        var seen=Set<Task<[String: Forecast], Never>>()
        let shared=waits.filter { seen.insert($0).inserted }
        for task in shared { waiters[task, default: 0]+=1 }
        for task in shared {
            // A cancelled caller (a background refresh out of time) stops waiting at once and
            // returns what is cached; the request goes on for anyone else still waiting.
            let fetched=await SharedRequest.value(of: task)
            leave(task, finished: fetched != nil)
            for id in (fetched ?? [:]).keys where due.contains(where: { $0.id == id }) { result[id]=memory[id] }
        }
        return result
    }
    /// Saved spots' clouds, kept and refreshed as the parks' are (`ForecastReuse`, the same
    /// cache, backoff, budget and guarded transport), but never in the parks' request: one request
    /// of their own (two past fifty distinct points) carrying only each spot's coordinates rounded
    /// to 0.1°, the same rounded point asked once. Asked only with `network` and the spots' switch
    /// on (`SpotForecast`); otherwise the cached forecasts, or none, and each night falls back to
    /// the usual clouds from the world grid, as for any place.
    func spotForecasts(for spots: [Park], network: Bool, force: Bool = false) async -> [String: Forecast] {
        func kept() -> [String: Forecast] {
            var result: [String: Forecast]=[:]
            for spot in spots { if let kept=memory[spot.id] { result[spot.id]=kept } }
            return result
        }
        for spot in spots { load(spot.id) }
        let defaults=suite.flatMap(UserDefaults.init(suiteName:)) ?? .standard
        guard network && SpotForecast.isOn(defaults) else { return kept() }
        // Another request is on its way (perhaps for other spots): wait for it, then decide again
        // what is due, leaving out the spots it already asked about, so a request that failed
        // without a backoff is not sent again once per waiter. A cancelled caller stops waiting and
        // returns what is kept.
        var attempted=Set<String>()
        while let running=spotFlight {
            spotWaiting+=1
            let finished=await SharedRequest.value(of: running.task) != nil
            spotWaiting-=1
            guard finished else { return kept() }
            attempted.formUnion(running.attempted)
        }
        let now=clock()
        var due=spots.filter { spot in
            !attempted.contains(spot.id) && ForecastReuse.cloudsDue(memory[spot.id]?.updated, now: now, force: force)
                && ForecastReuse.retryable(tried[spot.id], now: now, force: force)
        }
        if !due.isEmpty && !backoff.allows(Self.host, now: now) { attempt = .heldBack; due=[] }
        if !due.isEmpty {
            let task=Task {
                let fetched=await self.fetchSpots(due)
                // Kept by the request itself, so a forecast that arrives after its caller stopped waiting still counts.
                self.keep(fetched)
                self.spotFlight=nil
                return fetched
            }
            spotFlight=(task, Set(due.map(\.id)))
            spotWaiting+=1
            _=await SharedRequest.value(of: task)
            spotWaiting-=1
        }
        return kept()
    }
    /// World catalogue places' clouds, by whole tiles: `requests` comes from
    /// `CatalogForecast.Regions.plan`, each one every catalogue place of a 10° tile (or of the sparse
    /// tiles together, or a part of a dense region), never a place alone. Cached and kept as the
    /// parks' are (`ForecastReuse`, the same cache files by id, backoff and guarded transport). A
    /// request is due when its freshest member is (they arrive together); due requests go one after
    /// another, within the browsing budget (`CallBudget.browsing`), and the first that fails or does
    /// not fit stops the rest, so scrolling the world can never send a burst. Returns every member's
    /// kept forecast; places left out keep their last forecast or their usual clouds, labelled.
    func catalogForecasts(_ requests: [[Park]], network: Bool, force: Bool = false) async -> [String: Forecast] {
        let now=clock()
        var due: [[Park]]=[]
        for request in requests {
            for place in request { load(place.id) }
            guard network, !request.isEmpty, request.count <= CatalogForecast.maxPointsPerRequest else { continue }
            // Its places arrive together, so it is due as its freshest member is, unless it was just
            // answered with nothing usable.
            let newest=request.compactMap { memory[$0.id]?.updated }.max()
            if ForecastReuse.cloudsDue(newest, now: now, force: force) && ForecastReuse.retryable(request.compactMap { tried[$0.id] }.max(), now: now, force: force) {
                due.append(request)
            }
        }
        for request in due {
            guard backoff.allows(Self.host, now: clock()) else { break }
            let key=request.map(\.id).joined(separator: ",")
            let task: Task<[String: Forecast], Never>
            if let running=catalogFlight[key] { task=running } else {
                task=Task {
                    var fetched: [String: Forecast]=[:]
                    for (place, forecast) in await self.fetch(request, url: CatalogForecast.url(for: request), caps: self.budget.browsing) ?? [] { fetched[place.id]=forecast }
                    // Kept by the request itself, so a forecast that arrives after its caller stopped waiting still counts.
                    self.keep(fetched)
                    self.catalogFlight[key]=nil
                    return fetched
                }
                catalogFlight[key]=task
            }
            // A cancelled caller stops waiting; a request that brought nothing (offline, refused, over budget) ends the round.
            guard let fetched=await SharedRequest.value(of: task), !fetched.isEmpty else { break }
        }
        var result: [String: Forecast]=[:]
        for request in requests { for place in request { if let kept=memory[place.id] { result[place.id]=kept } } }
        return result
    }
    private func fetchSpots(_ spots: [Park]) async -> [String: Forecast] {
        let grid=SpotForecast.points(spots)
        var byPoint: [SpotForecast.Point: Forecast]=[:]
        for start in stride(from: 0, to: grid.points.count, by: 50) {
            let chunk=Array(grid.points[start..<min(grid.points.count, start+50)])
            guard let url=SpotForecast.url(for: chunk) else { continue }
            let data: Data
            let asked=Set(chunk), ids=grid.byID.filter { asked.contains($0.value) }.map(\.key)
            do { data=try await ForecastRequest.get(url, transport: transport, constrained: true, backoff: backoff, ledger: ledger, caps: budget.essential, clock: clock) } catch {
                if let failed=ForecastAttempt(error) { attempt=failed }
                if (error as? HTTPStatusError)?.refusesRequest == true { note(ids, kept: []) }
                break
            }
            struct Response: Decodable { struct Hourly: Decodable { let time: [Double]; let cloud_cover: [Double?] }; let hourly: Hourly }
            let decoded=OpenMeteoAnswer.decode(Response.self, from: data)
            attempt=decoded.count == chunk.count ? .answered : .unusable
            guard decoded.count == chunk.count else { note(ids, kept: []); continue }
            let now=clock()
            for (point, response) in zip(chunk, decoded) where response.hourly.time.count == response.hourly.cloud_cover.count && !response.hourly.time.isEmpty {
                byPoint[point]=Forecast(updated: now, times: response.hourly.time, clouds: response.hourly.cloud_cover)
            }
            note(ids, kept: ids.filter { id in grid.byID[id].flatMap { byPoint[$0] } != nil })
        }
        return grid.byID.compactMapValues { byPoint[$0] }
    }
    private func keep(_ fetched: [String: Forecast]) {
        var kept: [String: Forecast]=[:]
        let now=clock()
        for (id, forecast) in fetched where Forecast.replaces(forecast, memory[id], now: now) {
            memory[id]=forecast; kept[id]=forecast
            if persist { CacheDirectory.write(forecast, name: SpotForecast.cacheName(id)) }
        }
        if !kept.isEmpty { observer.send(kept) }
    }
    /// One caller has stopped waiting. A finished request leaves `inFlight`; one nobody waits for
    /// any more is cancelled, so a background refresh out of time leaves nothing running.
    private func leave(_ task: Task<[String: Forecast], Never>, finished: Bool) {
        let remaining=(waiters[task] ?? 1)-1
        waiters[task]=remaining>0 ? remaining : nil
        guard finished || remaining == 0 else { return }
        if !finished { task.cancel() }
        inFlight=inFlight.filter { $0.value != task }
    }
    /// The parks' cloud request: each park's `forecastPoint`, clouds only.
    static func url(for parks: [Park]) -> URL? {
        guard !parks.isEmpty else { return nil }
        var parts=URLComponents()
        parts.scheme="https"; parts.host=host; parts.path="/v1/forecast"
        // Hours start at 00:00 UTC; yesterday's hours keep an eastern park's night in progress covered.
        // Fifteen days ahead plus yesterday is sixteen days of hours (verified 2026-10-07), the
        // forecast's full useful range; one variable over sixteen days is one call a place.
        parts.queryItems=[URLQueryItem(name: "latitude", value: parks.map { String($0.forecastPoint.latitude) }.joined(separator: ",")),
            URLQueryItem(name: "longitude", value: parks.map { String($0.forecastPoint.longitude) }.joined(separator: ",")),
            URLQueryItem(name: "hourly", value: "cloud_cover"), URLQueryItem(name: "forecast_days", value: "15"), URLQueryItem(name: "past_days", value: "1"),
            URLQueryItem(name: "timeformat", value: "unixtime"), URLQueryItem(name: "timezone", value: "GMT")]
        return parts.url
    }
    /// Places answered without a usable forecast are tried again later (`ForecastReuse.retryable`); the rest are clear.
    private func note(_ ids: [String], kept: [String]) {
        let now=clock(), usable=Set(kept)
        for id in ids { tried[id]=usable.contains(id) ? nil : now }
    }
    /// `given`: the catalogue's request for exactly these places (`CatalogForecast.url`); the parks' otherwise.
    /// Nil when the request was not sent (`ForecastRequest.HeldBack`); empty when it failed or could not be read.
    /// Places whose request the service refused as such (`HTTPStatusError.refusesRequest`) or answered
    /// without a forecast for them are noted in `tried`; a 429 or 5xx is left to `HostBackoff`, and
    /// being offline or a 3xx to the next refresh.
    private func fetch(_ parks: [Park], url given: URL? = nil, caps: CallBudget.Caps) async -> [(Park, Forecast)]? {
        guard !parks.isEmpty, let url=given ?? Self.url(for: parks) else { return [] }
        struct Response: Decodable { struct Hourly: Decodable { let time: [Double]; let cloud_cover: [Double?] }; let hourly: Hourly }
        let data: Data
        let curated=given == nil
        do { data=try await ForecastRequest.get(url, transport: transport, constrained: true, backoff: backoff, ledger: ledger, caps: caps, clock: clock) } catch {
            // Only the parks' own forecast says how it went; places abroad keep their labels.
            if curated, let failed=ForecastAttempt(error) { attempt=failed }
            if (error as? HTTPStatusError)?.refusesRequest == true { note(parks.map(\.id), kept: []) }
            return error is ForecastRequest.HeldBack ? nil : []
        }
        let decoded=OpenMeteoAnswer.decode(Response.self, from: data)
        // Answered, but not with one forecast for each place asked about: nothing in it can be placed.
        if curated { attempt=decoded.count == parks.count ? .answered : .unusable }
        guard decoded.count == parks.count else { note(parks.map(\.id), kept: []); return [] }
        let now=clock()
        let forecasts=zip(parks, decoded).compactMap { park, response -> (Park, Forecast)? in
            guard response.hourly.time.count == response.hourly.cloud_cover.count, !response.hourly.time.isEmpty else { return nil }
            return (park, Forecast(updated: now, times: response.hourly.time, clouds: response.hourly.cloud_cover))
        }
        note(parks.map(\.id), kept: forecasts.map(\.0.id))
        return forecasts
    }
}
/// The cloud layers over a summit that sits above the trade-wind inversion (`Park.aboveInversion`,
/// Haleakalā alone), for Nyx on Vision Pro, which asks forecast detail for smoke only: the iPhone scores
/// that park from mid and high cloud (`NightPlanner.night`), and these two layers let Vision Pro
/// score it the same way. One small request, at most every twelve hours, carrying only the
/// summit's public viewing-spot coordinates: same host, same switch, same guarded transport and
/// backoff as the cloud forecast. Seven days ahead plus yesterday, as the iPhone's layer forecast,
/// so nights past its reach use the summit's usual clouds on both. Kept on disk beside the forecast;
/// a failed request keeps the last layers, and without any the score counts the usual clouds (never
/// the total cloud, which the low inversion cloud below the summit dominates).
/// The iPhone does not use this service. It sends the same request through forecast detail
/// (`ForecastDetailService.summitLayers`, `Kind.summit` in DataServices.swift) with the clouds,
/// until a park page asks for the whole layers, which carry these two (`PlanModel`).
actor SummitLayerService {
    static let keys=["cloud_cover_mid","cloud_cover_high"]
    /// The iPhone's layer freshness (`ForecastDetailService.freshFor`): the layers are the summit's
    /// clouds, eased toward its usual clouds as they age, so they are asked for again at this age.
    static let freshFor: TimeInterval=12*3600
    private let transport: any HTTPTransport
    private let persist: Bool
    private let backoff: HostBackoff
    private let ledger: CallLedger
    private let budget: CallBudget
    private let clock: @Sendable () -> Date
    private var memory: [String: HourlySeries] = [:]
    /// Parks whose cache file has been looked for, found or not, so no file is read twice.
    private var loaded=Set<String>()
    /// A request already under way, with the summits it asked about; later callers wait for it instead of asking again.
    private var running: (task: Task<Void, Never>, attempted: Set<String>)?
    /// Callers waiting for a request to end, the one that started it included (tests read it).
    private(set) var waiting=0
    /// When each summit was last sent and answered with nothing usable for it (`ForecastReuse.retryable`);
    /// cleared by a usable answer, so a request the service cannot answer is not sent on every refresh.
    private var tried: [String: Date]=[:]
    init(transport: any HTTPTransport = SafeHTTP.shared, persist: Bool = true, backoff: HostBackoff? = nil, ledger: CallLedger? = nil,
         budget: CallBudget = .standard, clock: @escaping @Sendable () -> Date = { .now }) {
        self.transport=transport; self.persist=persist; self.clock=clock; self.budget=budget
        self.backoff=backoff ?? (persist ? .shared : HostBackoff(file: nil))
        self.ledger=ledger ?? (persist ? .shared : CallLedger(file: nil))
    }
    /// The cached layers for the summits among `parks`, and with `network` a refresh of those
    /// twelve hours old. Parks below the inversion are never asked about.
    func layers(for parks: [Park], network: Bool) async -> [String: HourlySeries] {
        let summits=parks.filter { $0.aboveInversion == true }
        for park in summits { load(park.id) }
        // Another request is on its way (perhaps for other summits): wait for it, then decide again
        // what is due, leaving out the summits it already asked about (a failure without a backoff
        // is not sent again once per waiter). A cancelled caller stops waiting and returns what is
        // kept; the request finishes and stores itself.
        var attempted=Set<String>()
        while network, let current=running {
            waiting+=1
            let finished=await SharedRequest.value(of: current.task) != nil
            waiting-=1
            guard finished else { return kept(summits) }
            attempted.formUnion(current.attempted)
        }
        if network {
            let now=clock()
            let due=summits.filter { park in
                !attempted.contains(park.id) && ForecastReuse.due(memory[park.id]?.updated, now: now, force: false, normal: Self.freshFor, forced: Self.freshFor)
                    && ForecastReuse.retryable(tried[park.id], now: now, force: false)
            }
            if !due.isEmpty, backoff.allows(WeatherService.host, now: now) {
                let task=Task {
                    self.keep(await self.fetch(due))
                    self.running=nil
                }
                running=(task, Set(due.map(\.id)))
                waiting+=1
                _=await SharedRequest.value(of: task)
                waiting-=1
            }
        }
        return kept(summits)
    }
    private func kept(_ summits: [Park]) -> [String: HourlySeries] {
        var result: [String: HourlySeries] = [:]
        for park in summits { if let series=memory[park.id] { result[park.id]=series } }
        return result
    }
    private func load(_ id: String) {
        guard loaded.insert(id).inserted, memory[id] == nil, persist, let cached=CacheDirectory.read(HourlySeries.self, name: "summit-\(id)") else { return }
        memory[id]=cached
    }
    private func keep(_ fetched: [(String, HourlySeries)]) {
        let now=clock()
        for (id, series) in fetched where Forecast.newer(series.updated, than: memory[id]?.updated, now: now) {
            memory[id]=series
            if persist { CacheDirectory.write(series, name: "summit-\(id)") }
        }
    }
    /// `hourly=cloud_cover_mid,cloud_cover_high&forecast_days=7&past_days=1&timeformat=unixtime&timezone=GMT`
    /// at each summit's `forecastPoint`.
    static func url(for parks: [Park]) -> URL? {
        guard !parks.isEmpty else { return nil }
        var parts=URLComponents()
        parts.scheme="https"; parts.host="api.open-meteo.com"; parts.path="/v1/forecast"
        parts.queryItems=[URLQueryItem(name: "latitude", value: parks.map { String($0.forecastPoint.latitude) }.joined(separator: ",")),
            URLQueryItem(name: "longitude", value: parks.map { String($0.forecastPoint.longitude) }.joined(separator: ",")),
            URLQueryItem(name: "hourly", value: keys.joined(separator: ",")), URLQueryItem(name: "forecast_days", value: "7"), URLQueryItem(name: "past_days", value: "1"),
            URLQueryItem(name: "timeformat", value: "unixtime"), URLQueryItem(name: "timezone", value: "GMT")]
        return parts.url
    }
    /// Empty when the request failed or its answer could not be read whole. Summits the service
    /// refused the request for as such (`HTTPStatusError.refusesRequest`), or answered without whole
    /// layers for, are noted in `tried`, as for the clouds.
    private func fetch(_ parks: [Park]) async -> [(String, HourlySeries)] {
        guard let url=Self.url(for: parks) else { return [] }
        let data: Data
        // Low Data Mode is allowed, as for the cloud forecast: on Vision Pro these layers are the score's clouds.
        do { data=try await ForecastRequest.get(url, transport: transport, constrained: true, backoff: backoff, ledger: ledger, caps: budget.essential, clock: clock) } catch {
            if (error as? HTTPStatusError)?.refusesRequest == true { note(parks.map(\.id), kept: []) }
            return []
        }
        let series=OpenMeteoAnswer.series(data, ids: parks.map(\.id), keys: Self.keys, now: clock())
        note(parks.map(\.id), kept: series.map(\.0))
        return series
    }
    private func note(_ ids: [String], kept: [String]) {
        let now=clock(), usable=Set(kept)
        for id in ids { tried[id]=usable.contains(id) ? nil : now }
    }
}
