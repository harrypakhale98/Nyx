#if DEBUG
import Foundation

/// `-nyx-state closure`, or `danger` for a danger alert with no closure (DEBUG): the scenario's park (`-nyx-park`, else the starting park) has a
/// closure in its park update, so every screen that shows one (the park's page, Tonight, Plan's night
/// sheet and peek, Best nights) can be captured with it. It is added to the alerts as they arrive,
/// before any screen reads them, so each surface finds it where it finds a real one
/// (`PlanModel.closure`, `AlertRanking.closure`). Illustrative sample text, never shipped.
enum DebugAlerts {
    static var enabled: Bool { DebugScenario.state == "closure" || DebugScenario.state == "danger" }
    /// `cache` with the sample closure first in the park's alerts; `cache` unchanged otherwise. With no
    /// park update on the device at all (a fresh simulator, the network off for screenshots), an update
    /// holding only that park.
    static func withClosure(_ cache: ParkAlertsCache?, parks: [Park]) -> ParkAlertsCache? {
        guard enabled, let park=parks.first(where: { $0.id == (DebugScenario.park ?? "jotr") }), let code=park.nps else { return cache }
        var alerts=cache?.alerts ?? [:]
        let listed=alerts[code] ?? []
        guard !listed.contains(where: { $0.id == sample.id }) else { return cache }
        alerts[code]=[sample]+listed
        return ParkAlertsCache(updated: cache?.updated ?? Date.now, alerts: alerts)
    }
    /// In NPS's own form: a Title Case headline, filed as a park closure.
    private static var sample: ParkAlert { DebugScenario.state == "danger" ? danger : closure }
    private static let danger=ParkAlert(id: "debug-danger", title: "Extreme Heat",
                                        description: "Carry water and avoid hiking after 10 a.m.", category: "Danger")
    private static let closure=ParkAlert(id: "debug-closure", title: "Keys View Road Closed at Night for Repairs",
                                        description: "Keys View Road is closed from sunset to sunrise while the road is resurfaced. Other roads in the park stay open.",
                                        category: "Park Closure")
}
#endif
