import Foundation

/// The next meteor shower on Vision Pro: one way of asking `ShowerPlanner` for the park list and for Siri
/// (`NextMeteorShowerIntent`), so both name the same park and night.
extension VisionModel {
    /// `ShowerPlanner`'s answer among `parks` from what this headset holds: forecasts, summit layers, smoke (none
    /// where it is switched off) and the last park update. `only`: a shower's code, for a question that names one.
    nonisolated static func nextShower(among parks: [Park], now: Date, forecasts: [String: Forecast], layers: [String: HourlySeries], smoke: [String: HourlySeries],
                                       alerts: ParkAlertsCache?, only: String? = nil) -> ShowerPlan? {
        func each(_ line: (Park) -> String?) -> [String: String] { lines(parks, line) }
        return NightPlanner(forecasts: forecasts, details: details(layers: layers, smoke: smoke))
            .nextShower(among: parks, now: now, closures: each { alerts?.closure(for: $0) }, dangers: each { alerts?.danger(for: $0) }, only: only)
    }
    /// The first later shower with somewhere to go, where `plan` has nowhere (`ShowerPlanner.later`), from the same `parks` and what this
    /// headset holds. Off the main thread: it can work out several showers' nights at every park.
    nonisolated static func laterShower(after plan: ShowerPlan, among parks: [Park], forecasts: [String: Forecast], layers: [String: HourlySeries], smoke: [String: HourlySeries],
                                        alerts: ParkAlertsCache?) -> ShowerPlan? {
        NightPlanner(forecasts: forecasts, details: details(layers: layers, smoke: smoke))
            .laterShower(after: plan, among: parks, closures: lines(parks) { alerts?.closure(for: $0) }, dangers: lines(parks) { alerts?.danger(for: $0) })
    }
    private nonisolated static func lines(_ parks: [Park], _ line: (Park) -> String?) -> [String: String] {
        Dictionary(parks.compactMap { park in line(park).map { (park.id, $0) } }, uniquingKeysWith: { first, _ in first })
    }
    /// Whether the next notable shower is within the planner's reach, by its peak alone: no night is worked out.
    nonisolated static func showerIsClose(at now: Date) -> Bool {
        ShowerPlanner.returns(at: now).first.map { $0.peak.timeIntervalSince(now) <= Double(ShowerPlanner.reach)*86400 } ?? false
    }
    #if DEBUG
    /// A park update in which every park has one alert: `closure`, else a danger. Screenshots and previews only.
    nonisolated static func alertFixture(_ kind: String, parks: [Park], updated: Date) -> ParkAlertsCache {
        let alert = kind == "closure" ? ParkAlert(id: "closure", title: "Scenic Drive closed for repairs", description: "", category: "Park Closure")
            : ParkAlert(id: "danger", title: "Extreme heat", description: "", category: "Danger")
        return ParkAlertsCache(updated: updated, alerts: Dictionary(parks.compactMap(\.nps).map { ($0, [alert]) }, uniquingKeysWith: { first, _ in first }))
    }
    #endif
}

nonisolated extension MeteorSky {
    /// What the sky says of the meteors it draws, so no one takes it for the pace of the real one.
    static func note(still: Bool) -> String {
        still ? String(localized: "The meteors are a drawing of about \(stillMinutes) minutes of the shower.", comment: "Under the immersive sky on Vision Pro, when the meteors are drawn as still streaks (Reduce Motion). The number is always 10.")
            : String(localized: "The meteors are drawn: an hour of the shower passes in \(Int(60/pace)) minutes.", comment: "Under the immersive sky on Vision Pro, where drawn meteors fall faster than real ones. The number is always 6.")
    }
}
