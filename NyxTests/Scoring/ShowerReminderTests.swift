import Foundation
import Testing
@testable import Nyx

/// The shower reminder names the place `ShowerPlanner` would send you to, among the saved places whose peak night
/// earns a reminder: the Darkness Score ranks them, a closure costs ten points, and the meteor rate ranks nothing.
///
/// The Geminids' peak is the IMO's published 2026-12-14 14:00 UT, so its night is December 13 in every US park. The
/// rates (Joshua Tree about 129 an hour, Big Bend 125) are `ShowerPlannerTests`' independent check.
struct ShowerReminderTests {
    private let morning: Date
    private let scheduler = NotificationScheduler(center: StubNotifications(), ledger: ReminderLedger(suite: "nyx-ledger-test-\(UUID().uuidString)"))
    init() throws { morning = try date("2026-12-13T16:00:00Z") }

    /// Each place's nights of December 13 and 14 under its own clouds (percent on each night), by a forecast an hour old.
    private func nights(_ clouds: [(id: String, peak: Double, after: Double)]) throws -> (planner: NightPlanner, places: [Park], nights: [Night]) {
        let places = try clouds.map { try park($0.id) }
        let hours = (0..<72).map { morning.timeIntervalSince1970+Double($0-8)*3600 }
        // 20:00 UT on the 14th is daylight between the two nights in every US park.
        let turn = try date("2026-12-14T20:00:00Z").timeIntervalSince1970
        let forecasts = Dictionary(uniqueKeysWithValues: clouds.map { place in
            (place.id, Forecast(updated: morning.addingTimeInterval(-3600), times: hours, clouds: hours.map { $0 < turn ? place.peak : place.after }))
        })
        let planner = NightPlanner(forecasts: forecasts)
        return (planner, places, places.flatMap { park in (0...1).map { planner.night(park, on: park.date(park.evening(morning), addingDays: $0), now: morning) } })
    }
    private func plan(_ made: (planner: NightPlanner, places: [Park], nights: [Night]), closures: [String: String] = [:]) throws -> ShowerPlan {
        try #require(made.planner.nextShower(among: made.places, now: morning, closures: closures))
    }

    /// The place with fewer meteors and a clearer sky is named, as every surface names it.
    @Test func theScoreDecidesNotTheRate() throws {
        let made = try nights([("jotr", 55, 95), ("bibe", 0, 95)])
        let plan = try plan(made), jotr = try #require(plan.row(for: "jotr")), bibe = try #require(plan.row(for: "bibe"))
        try #require(jotr.shower.hourlyRate > bibe.shower.hourlyRate && jotr.night.score.value < bibe.night.score.value && jotr.earnsReminder && bibe.earnsReminder)
        let reminders = scheduler.showerPlans(nights: made.nights, now: morning, delivered: [])
        #expect(reminders.map(\.parkID) == ["bibe"] && plan.recommended?.id == "bibe")
        #expect(reminders.first?.title.contains("Geminids") == true && reminders.first?.title.contains("Big Bend") == true)
        // The order the places come in never matters.
        #expect(scheduler.showerPlans(nights: made.nights.reversed(), now: morning, delivered: []).map(\.parkID) == ["bibe"])
    }
    /// Every national park saved: one reminder, for the planner's first place of those that earn one.
    @Test func oneReminderANightForThePlannersFirst() throws {
        let clear = NightPlanner(forecasts: [:]), all = TestData.parks
        let peak = all.map { clear.night($0, on: $0.evening(morning), now: morning) }
        try #require(peak.allSatisfy { $0.park.isoDay($0.id) == "2026-12-13" })
        let ids = scheduler.showerPlans(nights: peak, now: morning, delivered: []).map(\.parkID)
        let plan = try #require(clear.nextShower(among: all, now: morning))
        let first = try #require(plan.rows.first { $0.earnsReminder && !$0.park.closesAtNight })
        #expect(ids == [first.id])
    }
    /// Big Bend's clearer night is the one after the peak, so the plan leads with it and its peak night is too cloudy for a
    /// reminder. Joshua Tree's peak night still earns one, and "tonight" is true there: it is named rather than nobody.
    @Test func aLowerPlaceIsNamedWhereTheFirstEarnsNoReminder() throws {
        let made = try nights([("bibe", 85, 0), ("jotr", 45, 90)])
        let plan = try plan(made), led = try #require(plan.recommended)
        try #require(led.id == "bibe" && !led.shower.isPeakNight && !led.earnsReminder)
        let reminders = scheduler.showerPlans(nights: made.nights, now: morning, delivered: [])
        #expect(reminders.map(\.parkID) == ["jotr"])
        // Nothing in it says best, first or darkest.
        for word in ["best place", "first", "darkest"] { #expect(reminders.first?.body.lowercased().contains(word) == false) }
    }
    /// A place whose peak night earns a reminder keeps it, though the night after is clearer still: the plan's row is that one.
    @Test func thePeakNightIsWeighedWhereANeighbourIsBetter() throws {
        let made = try nights([("bibe", 25, 0), ("jotr", 60, 90)])
        try #require(try plan(made).recommended?.shower.isPeakNight == false)
        let reminders = scheduler.showerPlans(nights: made.nights, now: morning, delivered: [])
        #expect(reminders.map(\.parkID) == ["bibe"])
        #expect(reminders.first?.night == "2026-12-13")
    }
    /// A closure costs ten points, as wherever Nyx picks a place: an open park within ten is named instead, a much
    /// cloudier one is not, and the closed park's reminder then says its closure first.
    @Test func aClosureCostsTenPoints() throws {
        let shut = ["bibe": "Ross Maxwell Scenic Drive closed"]
        let close = try nights([("bibe", 0, 95), ("jotr", 5, 95)]), far = try nights([("bibe", 0, 95), ("jotr", 60, 95)])
        func gap(_ made: (planner: NightPlanner, places: [Park], nights: [Night])) throws -> Int {
            let plan = try plan(made)
            return try #require(plan.row(for: "bibe")).night.score.value-(try #require(plan.row(for: "jotr"))).night.score.value
        }
        let small = try gap(close), large = try gap(far)
        try #require(small < NightPlanner.closurePenalty && large > NightPlanner.closurePenalty, "\(small), \(large)")
        #expect(scheduler.showerPlans(nights: close.nights, now: morning, delivered: [], closures: shut).map(\.parkID) == ["jotr"])
        let kept = scheduler.showerPlans(nights: far.nights, now: morning, delivered: [], closures: shut)
        #expect(kept.map(\.parkID) == ["bibe"] && kept.first?.body.hasPrefix("Closure alert: Ross Maxwell Scenic Drive closed.") == true)
        for (made, id) in [(close, "jotr"), (far, "bibe")] { #expect(try plan(made, closures: shut).recommended?.id == id) }
    }
    /// White Sands closes every night: no reminder there, however clear, and none for the shower at all where it is the only place saved.
    @Test func aParkThatClosesEveryNightIsNeverNamed() throws {
        let made = try nights([("whsa", 0, 0), ("jotr", 60, 90)])
        #expect(scheduler.showerPlans(nights: made.nights, now: morning, delivered: []).map(\.parkID) == ["jotr"])
        #expect(scheduler.showerPlans(nights: made.nights.filter { $0.park.closesAtNight }, now: morning, delivered: []).isEmpty)
    }
    /// The iPhone keeps 64 pending reminders for an app: with 63 taken, the shower's takes the last one and no more.
    @Test func itStaysUnderTheSystemsLimit() async throws {
        let made = try nights([("jotr", 0, 0), ("bibe", 0, 0)])
        for (others, expected) in [(64, 0), (63, 1), (60, 4)] {
            let center = StubNotifications(ids: (0..<others).map { "unrelated-\($0)" })
            let scheduler = NotificationScheduler(center: center, ledger: ReminderLedger(suite: "nyx-ledger-test-\(UUID().uuidString)"))
            await scheduler.reschedule(nights: made.nights, now: morning, showers: true)
            let added = await center.requests
            #expect(added.count <= expected && added.filter(\.whatsUp).count <= 1 && added.count+others <= 64, "\(others): \(added.map(\.id))")
            if expected == 4 { #expect(added.filter(\.whatsUp).count == 1) }
        }
    }
}
