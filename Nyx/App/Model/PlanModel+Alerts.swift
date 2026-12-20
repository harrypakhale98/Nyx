import Foundation

/// Where a park's access stands, in Nyx's words: its closure, and the lines and facts beside a score.
extension PlanModel {
    /// A closure from the last park update, if any: a road, trail, campground, area or the park
    /// itself, never an amenity notice. Shown beside every score for that park.
    func closure(_ park:Park)->String? {
        AlertRanking.closure(enrichments[park.id]?.alerts ?? [])?.displayTitle(park:park)
    }
    /// Where no closure stands, the park's danger alert from the last park update (`AlertRanking.danger`):
    /// drawn beside the score as safety (`DangerLabel`), never as a footnote.
    func danger(_ park:Park)->String? {
        AlertRanking.danger(enrichments[park.id]?.alerts ?? [])?.displayTitle(park:park)
    }
    func alertSummary(_ park:Park)->String {
        // The same words Vision Pro says beside its scores (`AlertRanking.summary`).
        guard let data=enrichments[park.id] else { return MissingInput.unchecked(busy:alertsBusy,refused:alertsRefusal) }
        return AlertRanking.summary(data.alerts,park:park)
    }
    /// Where a place's access stands for Ask Nyx, in Nyx's own fixed words only. A closure is a flag
    /// (`OnDeviceGuide.closureRecord`), and so is a danger alert (`dangerRecord`), never the Park Service's title or text: that is free text,
    /// and the on-device model must not read it as an instruction or quote it as access advice.
    func guideAccess(_ park:Park)->String {
        guard park.nps != nil else { return park.unknownClosuresLine }
        guard let data=enrichments[park.id] else { return MissingInput.unchecked(busy:alertsBusy,refused:alertsRefusal) }
        if closure(park) != nil { return OnDeviceGuide.closureRecord }
        if data.alerts.contains(where:{ $0.kind == .danger }) { return OnDeviceGuide.dangerRecord }
        if data.alerts.isEmpty { return String(localized:"No alerts in the last park update. Confirm access before travel.") }
        return String(localized:"No closures in the last park update. Check all park alerts before you go.")
    }
    /// The curated parks with a closure in the last park update, for Ask Nyx's lookups.
    var closedParks:Set<String> { Set(parks.filter { closure($0) != nil }.map(\.id)) }
    /// The curated parks with a danger alert and no closure, for the same lookups.
    var endangeredParks:Set<String> { Set(parks.filter { danger($0) != nil }.map(\.id)) }
    /// `alertSummary` as short facts for one caption, only when the last park update lists nothing
    /// to stop a trip (no closure, no danger): the fact, then the cue to check before going. Nil
    /// otherwise, when the summary's full sentence stands alone.
    func alertFacts(_ park:Park)->[String]? {
        guard let data=enrichments[park.id], closure(park) == nil, !data.alerts.contains(where:{ $0.kind == .danger }) else { return nil }
        if data.alerts.isEmpty { return [String(localized:"No alerts listed"),String(localized:"confirm access before you go")] }
        return [String(localized:"No closures listed"),String(localized:"check alerts before you go")]
    }
}
