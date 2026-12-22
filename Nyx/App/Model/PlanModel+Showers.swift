import Foundation

/// `ShowerPlanner`'s answer for the places in reach, with what it was worked out for.
struct ShowerInReach {
    /// `PlanModel.rankingReach` and `rankingKey` when it was worked out.
    let reach:String
    let key:String
    let plan:ShowerPlan
    /// The places weighed, and how many are in reach: abroad a radius can hold hundreds (`PlanModel.shortlist`).
    let weighed:Int
    let inReach:Int
    /// When the first of tonight's dark hours it rests on is over, before the night itself turns over at sunrise.
    let expires:Date
}
/// The next meteor shower for the places in reach: one answer for Plan, Tonight, the calendar, a park's page and the
/// Shower page, kept by what Best nights is kept by (`rankingKey`) and worked out from nights the model already has.
extension PlanModel {
    /// The answer at hand, or nil until there is one for these places. A new forecast leaves the last answer standing
    /// until the next is ready, so nothing blinks. `only`: a shower's code, for a page about that one; `from`: the place that page was opened from, whose
    /// own nights hold a return just past its peak (`ShowerPlanner.plan`, `viewing`).
    func showerInReach(only:String?=nil,from:Park?=nil)->ShowerInReach? {
        guard let reach=rankingReach, let kept=showersKept[Self.slot(only,from)], kept.reach==reach else { return nil }
        return kept
    }
    /// Where an answer is kept. The next shower's is one for every page, wherever it is opened from.
    private static func slot(_ only:String?,_ from:Park?)->String { only.map { $0+(from.map { "-"+$0.id } ?? "") } ?? "" }
    /// The answer that rests on what the model holds now.
    private func currentShower(_ only:String?,_ from:Park?)->ShowerInReach? {
        guard let kept=showersKept[Self.slot(only,from)], kept.key==rankingKey, kept.expires>present else { return nil }
        return kept
    }
    /// Works the answer out, unless the one kept still stands: the nights around the peak off the main thread
    /// (`prepareNights`), then the plan from them. Never called from a view's body.
    func prepareShower(only:String?=nil,from:Park?=nil) async {
        guard let key=rankingKey, let reach=rankingReach, currentShower(only,from)==nil else { return }
        let all=placesInReach().places, pool=shortlist(all)
        let viewing=only == nil ? nil : from
        await prepareShowerNights(pool+(viewing.map { [$0] } ?? []),only:only)
        // Another screen may have asked for the same answer meanwhile, or the places have changed.
        guard !Task.isCancelled, rankingKey==key, currentShower(only,from)==nil else { return }
        guard let plan=showerPlan(pool,only:only,viewing:viewing) else { showersKept[Self.slot(only,from)]=nil; return }
        showersKept[Self.slot(only,from)]=ShowerInReach(reach:reach,key:key,plan:plan,weighed:pool.count,inReach:all.count,expires:Self.expiry(of:plan))
    }
    /// Keeps the answer current while a screen shows it: true darkness ends before sunrise turns the night over, and
    /// from then on tonight is no answer. Run in a screen's `task(id:)` with `rankingKey`.
    func followShower(only:String?=nil,from:Park?=nil) async {
        while !Task.isCancelled {
            await prepareShower(only:only,from:from)
            guard let kept=currentShower(only,from), kept.expires != .distantFuture else { return }
            // Never a busy loop where the clock stands still (captures and tests with a fixed date).
            try? await Task.sleep(for:.seconds(max(60,kept.expires.timeIntervalSince(present)+1)))
        }
    }
    /// One place's own answer for a shower, for a park the ranking does not hold (outside the radius).
    func shower(_ code:String,at park:Park) async->ShowerPlan? {
        await prepareShowerNights([park],only:code)
        return Task.isCancelled ? nil : showerPlan([park],only:code)
    }
    private func showerPlan(_ places:[Park],only:String?,viewing:Park?=nil)->ShowerPlan? {
        func lines(_ line:(Park)->String?)->[String:String] {
            Dictionary(places.compactMap { park in line(park).map { (park.id,$0) } },uniquingKeysWith:{ first,_ in first })
        }
        return ShowerPlanner.plan(places,at:present,closures:lines(closure),dangers:lines(danger),only:only,viewing:viewing) { night($0,on:$1) }
    }
    /// The night of each peak the planner may weigh, and the one either side.
    private func prepareShowerNights(_ places:[Park],only:String?) async {
        let horizon=present.addingTimeInterval(Double(ShowerPlanner.reach)*86_400)
        for coming in ShowerPlanner.returns(at:present) where only == nil ? coming.peak<=horizon : coming.shower.code==only {
            await prepareNights(places,from:{ park in park.date(WhatsUp.peakNight(coming.peak,calendar:park.calendar),addingDays:-1) },count:3)
        }
    }
    /// The first moment a night of tonight's in the plan is over, read as the planner reads it.
    private static func expiry(of plan:ShowerPlan)->Date {
        (plan.rows.map(\.night)+plan.misses.map(\.night)).filter { $0.id==$0.park.currentNight(at:plan.now) }
            .map { $0.sky.darkEnd ?? $0.sky.sunrise ?? $0.sky.end }.filter { $0>plan.now }.min() ?? .distantFuture
    }
}
