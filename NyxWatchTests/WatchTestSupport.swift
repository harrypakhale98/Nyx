import Foundation
import Testing
@testable import NyxWatch

/// What the watch's suites share: the parks the watch bundles, fixed instants, and small fixtures.
/// Nothing here reads the clock, the App Group or WatchConnectivity.
enum WatchTestData {
    /// The parks bundled in the watch app (the test host), decoded once.
    static let parks: [Park] = (try? ParkData.load()) ?? []
}

/// A park the watch bundles, by id.
func watchPark(_ id: String) throws -> Park { try #require(WatchTestData.parks.first { $0.id == id }) }

/// Whether the app under test speaks English: a test that reads English words has nothing to check in another language.
let inEnglish = Bundle.main.preferredLocalizations.first == "en"
/// An ISO 8601 instant: "2027-03-14T04:15:00Z".
func instant(_ text: String) throws -> Date { try #require(try? Date(text, strategy: .iso8601)) }

/// An hourly cloud forecast issued at `updated`, `hours` long from `start`, all at `cloud` percent.
func hourlyForecast(updated: Date, start: Date, hours: Int = 48, cloud: Double = 10) -> Forecast {
    Forecast(updated: updated, times: (0..<hours).map { start.timeIntervalSince1970 + Double($0)*3600 }, clouds: Array(repeating: cloud, count: hours))
}

/// An hourly series of the named variables, for smoke and summit layers.
func hourlySeries(updated: Date, start: Date, keys: [String], hours: Int = 48, value: Double = 0.05) -> HourlySeries {
    HourlySeries(updated: updated, times: (0..<hours).map { start.timeIntervalSince1970 + Double($0)*3600 },
                 values: Dictionary(uniqueKeysWithValues: keys.map { ($0, Array(repeating: Optional(value), count: hours)) }))
}

/// A bundled park sent again under another id, as a saved spot travels whole in the context.
func spot(from park: Park, id: String) throws -> Place {
    var object = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(park)) as? [String: Any])
    object["id"] = id
    object["nps"] = nil; object["apiCode"] = nil // the same code under its older name
    return try JSONDecoder().decode(Place.self, from: JSONSerialization.data(withJSONObject: object))
}
