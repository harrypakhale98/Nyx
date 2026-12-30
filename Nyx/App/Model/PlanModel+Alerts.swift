import Foundation

/// A park's closure and danger lines, with the alerts they were read from (`PlanModel.closure`, `PlanModel.danger`).
struct AccessTitles {
    let alerts:[ParkAlert]
    let closure:String?
    let danger:String?
}
/// Where a park's access stands, in Nyx's words: its closure, and the lines and facts beside a score.
extension PlanModel {
    /// A closure from the last park update, if any: a road, trail, campground, area or the park
    /// itself, never an amenity notice. Shown beside every score for that park.
    func closure(_ park:Park)->String? {
        accessTitles(park).closure
    }
    /// No park update for this park is on this device, with park alerts on: a closure may still arrive, so a page
    /// that draws the closure above other things keeps its line's place (Plan's month).
    func awaitsClosure(_ park:Park)->Bool { park.nps != nil && npsEnabled && enrichments[park.id] == nil }
    /// Where no closure stands, the park's danger alert from the last park update (`AlertRanking.danger`):
    /// drawn beside the score as safety (`DangerLabel`), never as a footnote.
    func danger(_ park:Park)->String? {
        accessTitles(park).danger
    }
    /// Both lines, kept until the park's alerts change: telling a closure from a notice reads every alert's words, and a ranking asks for
    /// every place in reach at once. The alerts themselves are the key, so a line can never outlive them.
    private func accessTitles(_ park:Park)->AccessTitles {
        guard let alerts=enrichments[park.id]?.alerts, !alerts.isEmpty else { return AccessTitles(alerts:[],closure:nil,danger:nil) }
        if let kept=accessTitlesKept[park.id], kept.alerts==alerts { return kept }
        let titles=AccessTitles(alerts:alerts,closure:AlertRanking.closure(alerts)?.displayTitle(park:park),danger:AlertRanking.danger(alerts)?.displayTitle(park:park))
        accessTitlesKept[park.id]=titles
        return titles
    }
    /// The danger alert of every park a trip stops at, by park id: what a shared trip says (`TripPlanner.shareText`).
    func dangers(along plan:TripPlan)->[String:String] {
        Dictionary(plan.stops.compactMap { stop in danger(stop.night.park).map { (stop.night.park.id,$0) } },uniquingKeysWith:{ first,_ in first })
    }
    /// Why a national park's closures are not known, beside a place Nyx sends someone to (`ScoreInputs.uncheckedNote`). Nil
    /// where the last park update covers it.
    func uncheckedNote(_ park:Park)->String? {
        guard enrichments[park.id] == nil else { return nil }
        return ScoreInputs(alertsOn:npsEnabled,alertsBusy:alertsBusy,alertsRefusal:alertsRefusal).uncheckedNote(park,closure:nil)
    }
    /// `uncheckedNote` where a line must stand: why closures are not known (park alerts off in Your
    /// privacy, a refused key, a busy service, or not checked yet), as every other surface says it.
    private func unchecked(_ park:Park)->String { uncheckedNote(park) ?? MissingInput.unchecked(busy:alertsBusy,refused:alertsRefusal) }
    func alertSummary(_ park:Park)->String {
        // The same words Vision Pro says beside its scores (`AlertRanking.summary`).
        guard let data=enrichments[park.id] else { return unchecked(park) }
        return AlertRanking.summary(data.alerts,park:park)
    }
    /// Where a place's access stands for Ask Nyx, in Nyx's own fixed words only. A closure is a flag
    /// (`OnDeviceGuide.closureRecord`), and so is a danger alert (`dangerRecord`), never the Park Service's title or text: that is free text,
    /// and the on-device model must not read it as an instruction or quote it as access advice.
    func guideAccess(_ park:Park)->String {
        guard park.nps != nil else { return park.unknownClosuresLine }
        guard let data=enrichments[park.id] else { return unchecked(park) }
        if closure(park) != nil { return OnDeviceGuide.closureRecord }
        if data.alerts.contains(where:{ $0.kind == .danger }) { return OnDeviceGuide.dangerRecord }
        return AlertRanking.nothingListed(data.alerts,park:park)
    }
    /// The curated parks with a closure in the last park update, for Ask Nyx's lookups.
    var closedParks:Set<String> { Set(parks.filter { closure($0) != nil }.map(\.id)) }
    /// The curated parks with a danger alert and no closure, for the same lookups.
    var endangeredParks:Set<String> { Set(parks.filter { danger($0) != nil }.map(\.id)) }
    /// `alertSummary` as short facts for one caption, only when the last park update lists nothing
    /// to stop a trip (no closure, no danger): the fact, then the cue to check before going. Nil
    /// otherwise, when the summary's full sentence stands alone, and at a park that closes every night
    /// with other alerts listed, where "No closures listed" would contradict the line above it.
    func alertFacts(_ park:Park)->[String]? {
        guard let data=enrichments[park.id], closure(park) == nil, !data.alerts.contains(where:{ $0.kind == .danger }) else { return nil }
        if data.alerts.isEmpty { return [String(localized:"No alerts listed"),String(localized:"confirm access before you go")] }
        if park.closesAtNight { return nil }
        return [String(localized:"No closures listed"),String(localized:"check alerts before you go")]
    }
}
