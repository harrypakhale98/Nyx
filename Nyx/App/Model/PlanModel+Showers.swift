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
/// `ShowerPlanner.later` for the places in reach, with the answer it was worked out after.
struct LaterShower {
    let after:ShowerInReach
    /// Nil where no later shower has somewhere to go, or the one named by date turned out to.
    let plan:ShowerPlan?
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
    /// Whether a shower is the one the next shower's page plans for. Not in a quiet stretch, where that page gives the next one only by its
    /// date: a night marked with it opens the shower's own page, which names a place.
    func isNextShowerPlanned(_ code:String)->Bool { showerInReach().map { $0.plan.state != .quiet && $0.plan.shower.code==code } ?? false }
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
    /// from then on tonight is no answer. Run in a screen's `task(id:)` with `rankingKey`. `later`: for the page that
    /// shows it, `laterShower` too, each time after the answer it follows, which never waits for it.
    func followShower(only:String?=nil,from:Park?=nil,later:Bool=false) async {
        while !Task.isCancelled {
            await prepareShower(only:only,from:from)
            if later { await prepareLaterShower() }
            guard let kept=currentShower(only,from), kept.expires != .distantFuture else { return }
            // Never a busy loop where the clock stands still (captures and tests with a fixed date).
            try? await Task.sleep(for:.seconds(max(60,kept.expires.timeIntervalSince(present)+1)))
        }
    }
    /// The first later shower with somewhere to go, where the next one in reach has nowhere (`ShowerPlanner.later`): its first row is the place
    /// and night. It belongs beside the next shower's answer, whether the page was opened on that one by name or not. Nil until
    /// `prepareLaterShower` has run, and where there is nothing to add. Works nothing out, so a view's body may read it. A new forecast leaves it standing, as
    /// `showerInReach` does, until the next is ready.
    var laterShower:ShowerPlan? {
        guard let next=showerInReach(), next.plan.recommended==nil, let kept=laterShowerKept, kept.after.reach==next.reach, kept.after.plan.coming.isSame(as:next.plan.coming) else { return nil }
        return kept.plan
    }
    /// Works `laterShower` out, after the next shower's own answer: one shower's nights at a time, off the main thread, stopping at the
    /// first with somewhere to go. For the one page that shows it: weeks ahead of the peaks every other screen prepares. Asks nothing where the
    /// next shower has somewhere to go, or where the one kept still stands. `followShower` runs it.
    func prepareLaterShower() async {
        await prepareShower()
        guard let next=currentShower(nil,nil), next.plan.recommended==nil else { return }
        if let kept=laterShowerKept, kept.after.key==next.key, kept.after.plan.now==next.plan.now { return }
        let places=shortlist(placesInReach().places), planner=NightPlanner(forecasts:forecasts,details:details)
        let closures=lines(places,closure), dangers=lines(places,danger)
        let search=Task.detached(priority:.utility) { planner.laterShower(after:next.plan,among:places,closures:closures,dangers:dangers) }
        // A new radius starts a new search: the old one stops at its next shower.
        let plan=await withTaskCancellationHandler { await search.value } onCancel:{ search.cancel() }
        // The answer it follows may have changed meanwhile: that one asks again.
        guard !Task.isCancelled, let now=currentShower(nil,nil), now.key==next.key, now.plan.now==next.plan.now else { return }
        laterShowerKept=LaterShower(after:next,plan:plan)
    }
    /// One place's own answer for a shower, for a park the ranking does not hold (outside the radius).
    func shower(_ code:String,at park:Park) async->ShowerPlan? {
        await prepareShowerNights([park],only:code)
        return Task.isCancelled ? nil : showerPlan([park],only:code)
    }
    private func showerPlan(_ places:[Park],only:String?,viewing:Park?=nil)->ShowerPlan? {
        ShowerPlanner.plan(places,at:present,closures:lines(places,closure),dangers:lines(places,danger),only:only,viewing:viewing) { night($0,on:$1) }
    }
    private func lines(_ places:[Park],_ line:(Park)->String?)->[String:String] {
        Dictionary(places.compactMap { park in line(park).map { (park.id,$0) } },uniquingKeysWith:{ first,_ in first })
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
