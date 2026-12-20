import Foundation

/// What Nyx on Vision Pro knows beside a park's score, and the words it says for what it does not.
/// The headset asks for smoke and park alerts as the iPhone does, each behind its own switch in
/// Your privacy; with a switch off, no key built in, or nothing arrived yet, the score says so, so
/// a score without smoke or closures never passes for the iPhone's. Pure (tested on the iPhone's
/// target); the access lines are the iPhone's own (`AlertRanking.summary`, `.unchecked`).
nonisolated struct ScoreInputs: Sendable, Equatable {
    /// "Smoke and haze" in Your privacy (`smokeEnabled`).
    var smokeOn = true
    /// Parks with an aerosol forecast on this device, of any age. Whether it counts is the night's
    /// (`Night.aerosol`): only a forecast that covers the night's dark window does.
    var smokeKnown: Set<String> = []
    /// "Park alerts" in Your privacy (`npsEnabled`).
    var alertsOn = true
    /// The last park update on this device, whichever switch: a known closure is never hidden.
    var alerts: ParkAlertsCache?
    /// The Park Service refused the last request, or is being left alone after one (`AlertsUpdate.busy`).
    var alertsBusy = false
    /// That refusal was of the key itself (`AlertsUpdate.keyRefused`), named in the access line.
    var alertsRefusal: MissingInput.KeyRefusal?

    /// The closure beside the park's score, from the last park update.
    func closure(_ park: Park) -> String? { alerts?.closure(for: park) }
    /// The park's danger alert from the last park update, where no closure stands (`AlertRanking.danger`).
    func danger(_ park: Park) -> String? { alerts?.danger(for: park) }
    /// True when no park update covers the park, so its closures are not known.
    func unchecked(_ park: Park) -> Bool { park.nps.map { alerts?.alerts[$0] == nil } ?? true }
    /// Why smoke is not in the night's score; nil when it is (`Night.aerosol`). A forecast that ends
    /// before the night (beyond its few days, or a cache left from a week offline) is said too, never
    /// passed off as clear air. Without the night (not scored yet), only whether any forecast is here.
    func smokeNote(_ park: Park, night: Night?) -> String? { MissingInput.smoke(on: smokeOn, known: smokeKnown.contains(park.id), counted: night.map { $0.aerosol != nil }) }
    /// The line under the score: what the last park update lists when no closure or danger alert stands beside it,
    /// or why there is none to read (switched off, no key, not fetched yet, or busy). While the Park
    /// Service refuses requests, alerts an earlier update left say so too (`MissingInput.stale`),
    /// closure, danger alert or neither, so an old update never passes for a current one.
    func accessNote(_ park: Park) -> String? {
        if let code = park.nps, let listed = alerts?.alerts[code] {
            let summary = closure(park) == nil && danger(park) == nil ? AlertRanking.summary(listed, park: park) : nil
            guard alertsBusy else { return summary }
            return Sentences.join([summary.map { Sentences.end($0) } ?? "", MissingInput.stale(refused: alertsRefusal)])
        }
        if alertsBusy { return MissingInput.unchecked(busy: true, refused: alertsRefusal) }
        if !alertsOn { return MissingInput.alertsOff }
        return MissingInput.unchecked(busy: false)
    }
    /// Why a national park's closures are not known, when no closure stands beside its score and no
    /// park update covers it: park alerts off, the Park Service busy, or not checked yet. Nil when the
    /// last update covers it, and for a place the Park Service does not run (`ClosureLine.unknown`).
    func uncheckedNote(_ park: Park, closure: String?) -> String? {
        guard park.nps != nil, closure == nil, unchecked(park) else { return nil }
        return accessNote(park)
    }
    /// Siri's tonight answer (`TonightAnswer`) with what this device knows beside the score: the
    /// closure given, else the park's danger alert: the one given, else from the last park update.
    func answer(_ night: Night, closure: String?, danger given: String? = nil, forecastsOn: Bool = true) -> TonightAnswer {
        TonightAnswer(night: night, closure: closure, danger: closure == nil ? given ?? danger(night.park) : nil, smokeNote: smokeNote(night.park, night: night),
                      unchecked: uncheckedNote(night.park, closure: closure), forecastsOn: forecastsOn)
    }
    /// What a short spoken row says after its score: the closure, or that closures are not
    /// checked, and that smoke is not counted.
    func spoken(_ park: Park, night: Night?) -> [String] {
        var parts: [String] = []
        if let closure = closure(park) { parts.append(Sentences.end(ClosureLine.spoken(closure))) }
        else if unchecked(park) { parts.append(String(localized: "Closures not checked.")) }
        if smokeNote(park, night: night) != nil { parts.append(String(localized: "Smoke not counted.")) }
        return parts
    }
    /// Once above a list of every park: what no score in it counts yet. Nil when smoke and the
    /// park update are both here (a closure then stands in its own row). `nights`: the rows' nights,
    /// by park id; when smoke is here but reaches none of them, that is said too.
    func listNote(_ parks: [Park], nights: [String: Night] = [:]) -> String? {
        var parts: [String] = []
        if !smokeOn { parts.append(MissingInput.smokeOff) }
        else if !parks.contains(where: { smokeKnown.contains($0.id) }) { parts.append(MissingInput.noSmokeYet) }
        else if !nights.isEmpty, !parks.contains(where: { nights[$0.id]?.aerosol != nil }) { parts.append(MissingInput.smokeShort) }
        if let first = parks.first(where: unchecked) { accessNote(first).map { parts.append($0) } }
        return parts.isEmpty ? nil : Sentences.join(parts)
    }
}
