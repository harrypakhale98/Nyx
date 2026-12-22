import CoreGraphics
import Foundation
import Synchronization
import Testing
@testable import Nyx

/// The iPhone and iPad screens of the next meteor shower (`ShowerPlanner`): the one answer the model keeps for them, which line
/// Tonight carries, what opens the Shower page, and the picture's meteors. What the planner ranks and says is `ShowerPlannerTests`'.
@MainActor @Suite struct ShowerScreensTests {
    /// 2026-12-13 20:00 UTC: the afternoon before the Geminids' peak night, the Moon a few days old.
    private static let eve = Date(timeIntervalSince1970: 1_797_192_000)
    private func model(_ now: Date = eve, from town: String = "Las Vegas, NV") throws -> PlanModel {
        let model = PlanModel(weather: Offline.weather, parkStore: Offline.parks, detail: Offline.detail, aurora: Offline.aurora, defaults: isolatedDefaults())
        model.choose(try #require(StartingPlaces.named(town)))
        model.pinClock(now); model.presentOverride = now
        return model
    }
    private func ready(_ model: PlanModel, only: String? = nil) async throws -> ShowerInReach {
        await model.cachesReady()
        await model.prepareShower(only: only)
        return try #require(model.showerInReach(only: only))
    }

    // MARK: The model's answer

    /// The kept answer is the planner's own for the places in reach, and is not worked out again while nothing changed.
    @Test func theModelKeepsThePlannersAnswer() async throws {
        let model = try model(), found = try await ready(model)
        let places = model.placesInReach().places
        let direct = try #require(ShowerPlanner.plan(places, at: Self.eve) { model.night($0, on: $1) })
        #expect(found.plan.shower.code == "GEM" && found.plan.rows.map(\.id) == direct.rows.map(\.id) && !direct.rows.isEmpty)
        #expect(found.weighed == places.count && found.inReach == places.count)
        await model.prepareShower()
        #expect(model.showerInReach()?.key == found.key)
    }
    /// A changed radius or start is another question: no answer stands until its own is ready.
    @Test func anotherRadiusLeavesNoOldAnswer() async throws {
        let model = try model(), found = try await ready(model)
        model.radiusMeters = found.plan.rows.isEmpty ? model.radiusMeters : 200_000
        #expect(model.showerInReach() == nil)
        let nearer = try await ready(model)
        #expect(nearer.inReach < found.inReach)
    }
    /// True darkness ends before sunrise turns the night over: from then on tonight is no answer, so the plan is worked out again.
    @Test func tonightsAnswerEndsWithItsDarkness() async throws {
        let model = try model(), found = try await ready(model)
        let tonight = found.plan.rows.map(\.night).filter { $0.id == $0.park.currentNight(at: Self.eve) }
        let ends = try #require(tonight.compactMap(\.sky.darkEnd).min())
        #expect(!tonight.isEmpty && found.expires <= ends && found.expires > Self.eve)
        model.presentOverride = ends.addingTimeInterval(60)
        await model.prepareShower()
        let after = try #require(model.showerInReach())
        #expect(after.expires > ends)
        #expect(!after.plan.rows.contains { row in tonight.contains { $0.park.id == row.id && $0.id == row.night.id && ($0.sky.darkEnd ?? .distantFuture) <= ends } })
    }
    /// The place the page was opened from is told why it is not ranked, and never that it is too far when it is not: near a US
    /// start with only US places in range, a dark-sky place inside the radius is left out for not being a national park.
    @Test func anUnrankedPlaceIsToldTheTrueReason() async throws {
        let model = try model(from: "Denver, CO")
        model.prepareCatalog()
        await model.cachesReady()
        let origin = try #require(model.reachOrigin), ranked = model.placesInReach().places
        let inRange = model.places(near: origin.latitude, longitude: origin.longitude, radiusMeters: model.radiusMeters)
        let left = try #require(inRange.first { place in !ranked.contains { $0.id == place.id } })
        #expect(ShowerPage.unranked(left, by: model) == "Only national parks are ranked from this starting point.")
        #expect(ShowerPage.unranked(try #require(model.park("acad")), by: model) == "Outside your radius, so not ranked here.")
        #expect(ShowerPage.unranked(try #require(ranked.first), by: model) == nil)
    }
    /// A page about one shower keeps its answer apart from the next one's.
    @Test func aNamedShowerIsKeptApart() async throws {
        let model = try model()
        _ = try await ready(model)
        let perseids = try await ready(model, only: "PER")
        #expect(perseids.plan.shower.code == "PER" && model.showerInReach()?.plan.shower.code == "GEM")
    }
    /// April 2027, a bright Moon over the Lyrids: the later shower is the planner's own, from the model's places and nights. Nothing stands until it is worked out, and neither working it out nor
    /// reading it asks the model, on the main thread, for a night.
    @Test func theLaterShowerIsWorkedOutApart() async throws {
        let now = try date("2027-04-18T20:00:00Z"), sky = CountedSky(), model = PlanModel(astronomy: sky, weather: Offline.weather, parkStore: Offline.parks, detail: Offline.detail, aurora: Offline.aurora, defaults: isolatedDefaults())
        model.choose(try #require(StartingPlaces.named("Las Vegas, NV"))); model.pinClock(now); model.presentOverride = now
        let found = try await ready(model), places = model.placesInReach().places
        try #require(found.plan.state == .nowhere && found.plan.shower.code == "LYR")
        #expect(model.laterShower == nil)
        let before = sky.count.withLock { $0 }
        await model.followShower(later: true)
        let later = try #require(model.laterShower), row = try #require(later.recommended)
        #expect(sky.count.withLock { $0 } == before)
        let direct = try #require(NightPlanner(forecasts: [:]).laterShower(after: found.plan, among: places))
        #expect(later.shower.code == "ETA" && later.rows.map(\.id) == direct.rows.map(\.id) && later.laterAnswer() == direct.laterAnswer())
        // The night opened from it is the night named.
        #expect(model.night(row.park, on: row.night.id).score.value == row.night.score.value)
        // Another radius is another question.
        model.radiusMeters = 200_000
        #expect(model.laterShower == nil)
    }
    /// Where the next shower has somewhere to go there is none to add; in a quiet stretch there is, once asked for.
    @Test func theLaterShowerOnlyFollowsAnAnswerWithNowhereToGo() async throws {
        let model = try model()
        await model.cachesReady(); await model.prepareLaterShower()
        #expect(model.showerInReach()?.plan.recommended != nil && model.laterShower == nil && model.laterShowerKept == nil)
        let quiet = try self.model(try date("2027-02-10T20:00:00Z"))
        await quiet.cachesReady(); await quiet.prepareLaterShower()
        let next = try #require(quiet.showerInReach()?.plan)
        #expect(next.state == .quiet && quiet.laterShower?.shower.code == "ETA")
        // A night marked with the shower given only by its date opens that shower's own page, which names a place.
        #expect(!quiet.isNextShowerPlanned(next.shower.code))
        #expect(model.isNextShowerPlanned(try #require(model.showerInReach()?.plan.shower.code)))
    }
    /// A park outside the radius has its own answer, for the page opened from it.
    @Test func aParkOutsideTheRadiusHasItsOwnAnswer() async throws {
        let model = try model(), found = try await ready(model), acadia = try park("acad")
        #expect(found.plan.row(for: "acad") == nil && found.plan.miss(for: "acad") == nil)
        let own = try #require(await model.shower("GEM", at: acadia))
        #expect(own.rows.map(\.id) == ["acad"] || own.misses.map(\.id) == ["acad"])
    }
    /// A place Nyx sends someone to says when its closures are not checked, until a park update covers it.
    @Test func thePlaceToGoSaysClosuresAreNotChecked() async throws {
        let model = try model(), best = try #require(try await ready(model).plan.recommended), park = best.park
        try #require(park.nps != nil)
        model.enrichments[park.id] = nil
        let note = try #require(model.uncheckedNote(park))
        #expect(BestNightHero.spoken(best.night, closure: nil, unchecked: note).contains(note))
        #expect(best.spoken(inList: false, unchecked: note).contains(note))
        model.enrichments[park.id] = ParkEnrichment(updated: Self.eve, alerts: [], programs: [], description: nil)
        #expect(model.uncheckedNote(park) == nil)
    }

    /// The page's first place says why its night, where another there scores higher, on screen as aloud; else it says nothing of it.
    @Test func thePageSaysWhyThisNight() async throws {
        let rows = try await ready(try model(Date(timeIntervalSince1970: 1_817_928_000))).plan.rows
        let traded = try #require(rows.first { $0.higher != nil }, "no place trades a point for meteors"), why = try #require(traded.whyThisNight)
        #expect(ShowerPage.lines(traded) == [traded.rateInFull, traded.bestMoment(), why].compactMap(\.self) && traded.spoken(inList: false).contains(why))
        if let plain = rows.first(where: { $0.higher == nil }) { #expect(ShowerPage.lines(plain).count == (plain.bestMoment() == nil ? 1 : 2)) }
    }

    // MARK: Tonight's line

    private func own(_ id: String, _ now: Date = eve) throws -> TonightReach.Event? {
        let place = try park(id)
        let nights = (0..<TonightReach.eventNights).map { NightPlanner(forecasts: [:]).night(place, on: place.date(place.currentNight(at: now), addingDays: $0), now: now) }
        return TonightReach.upcomingEvent(place, nights: nights) { WhatsUp.Events(park: $0.park, sky: $0.sky) }
    }
    private func plan(_ ids: [String], _ now: Date = eve) throws -> ShowerPlan {
        try #require(NightPlanner(forecasts: [:]).nextShower(among: ids.map { try park($0) }, now: now))
    }
    /// The line names the place the Shower page leads with, whichever park Tonight itself answers with.
    @Test func tonightNamesThePlannersPlace() throws {
        let plan = try plan(["jotr", "deva", "grca"]), best = try #require(plan.recommended)
        #expect(best.earnsReminder)
        for id in ["jotr", "deva", "grca"] {
            guard case .shower(let row) = TonightReach.upcoming(own: try own(id), shower: plan, ready: true) else { Issue.record("\(id): no shower"); continue }
            #expect(row.id == best.id && row.night.id == best.night.id)
        }
    }
    /// Until the plan is ready, a shower at Tonight's own park shows nothing rather than a place that may change.
    @Test func tonightWaitsForThePlan() throws {
        let event = try #require(try own("jotr"))
        guard case .waits = TonightReach.upcoming(own: event, shower: nil, ready: false) else { Issue.record("did not wait"); return }
        guard case .none = TonightReach.upcoming(own: nil, shower: nil, ready: false) else { Issue.record("waited for nothing"); return }
        // With no plan to follow (no place in reach), today's line stands.
        guard case .event = TonightReach.upcoming(own: event, shower: nil, ready: true) else { Issue.record("lost the park's own line"); return }
    }
    /// A plan that sends nobody out, or names another night, is never answered back with Tonight's own park at its peak.
    @Test func tonightNeverContradictsThePlan() throws {
        let event = try #require(try own("jotr")), other = try plan(["whsa"])
        try #require(event.glyph == .meteors && other.recommended == nil)
        guard case .none = TonightReach.upcoming(own: event, shower: other, ready: true) else { Issue.record("named a park the plan does not"); return }
    }
    /// A shower weeks away, or one no place earns a line for, leaves Tonight to its darker night.
    @Test func tonightSaysNothingOfAFarOrPoorShower() throws {
        for (now, why) in [("2026-12-08T20:00:00Z", "five nights ahead"), ("2027-04-20T20:00:00Z", "a bright Moon")] {
            let now = try date(now), plan = try plan(["jotr", "deva"], now)
            guard case .none = TonightReach.upcoming(own: nil, shower: plan, ready: true) else { Issue.record("\(why)"); continue }
        }
    }
    /// A park that closes at night is never offered there.
    @Test func tonightNeverOffersAParkThatCloses() throws {
        let plan = try plan(["whsa"])
        #expect(!plan.rows.isEmpty && plan.recommended == nil)
        guard case .none = TonightReach.upcoming(own: try own("whsa"), shower: plan, ready: true) else { Issue.record("offered a closed park"); return }
    }

    // MARK: What's up

    /// A shower's row opens the page about that very return, and only while it is ahead.
    @Test func onlyAComingNotableShowerOpensItsPage() throws {
        let place = try park("jotr")
        func shower(_ day: String) throws -> SkyAlmanac.ShowerNight? {
            let night = NightPlanner(forecasts: [:]).night(place, on: place.date(place.currentNight(at: try date(day)), addingDays: 0), now: try date(day))
            return WhatsUp.Events(park: place, sky: night.sky).shower
        }
        let geminids = try #require(try shower("2026-12-13T20:00:00Z"))
        #expect(geminids.shower.code == "GEM" && WhatsUpPanel.isComing(geminids, now: Self.eve))
        // The same return once it is over, and another year's.
        #expect(!WhatsUpPanel.isComing(geminids, now: try date("2027-01-10T20:00:00Z")))
        // A minor shower (the Ursids, ZHR 10) has no page.
        if let ursids = try shower("2026-12-22T20:00:00Z"), ursids.shower.code == "URS" { #expect(!WhatsUpPanel.isComing(ursids, now: try date("2026-12-22T20:00:00Z"))) }
    }

    // MARK: The picture's meteors

    /// Over an hour of the shower's time, as many fall as its rate says, for a sparse shower and a rich one.
    @Test func meteorsFallAtTheRateThePageStates() {
        for rate in [5, 20, 75, 120] {
            let fall = MeteorFall(seed: "jotr-GEM", rate: rate), hour = 3600/MeteorFall.pace
            #expect(abs(hour/fall.interval-Double(rate)) < 0.001)
            // Counted as they are drawn: each beginning seen once, over ten such hours.
            let begun = (0..<rate*10).map { fall.meteor($0).begins }
            #expect(begun.allSatisfy { $0 >= 0 && $0 < hour*10 } && begun == begun.sorted())
            #expect(fall.still().count == max(1, Int((Double(rate)/6).rounded())))
        }
    }
    /// The same night falls the same way each time, and another place's its own way.
    @Test func meteorsAreSeeded() {
        let size = CGSize(width: 354, height: 130), radiant = CGPoint(x: 200, y: 20)
        func streaks(_ seed: String) -> [MeteorFall.Meteor.Streak] { MeteorFall(seed: seed, rate: 60).still().map { $0.streak(from: radiant, in: size, progress: nil) } }
        #expect(streaks("jotr-GEM") == streaks("jotr-GEM") && streaks("jotr-GEM") != streaks("deva-GEM"))
    }
    /// Meteors stay in the picture, wherever the radiant stands, and point away from it.
    @Test func meteorsLeaveTheRadiantAndStayInThePicture() {
        for (width, height) in [(320.0, 122.0), (354, 162), (700, 230)] {
            for x in [0.1, 0.5, 0.9] {
                for y in [0.02, 0.4, 0.8] {
                    let size = CGSize(width: width, height: height), radiant = CGPoint(x: width*x, y: height*y)
                    var outside = 0
                    let all = (0..<300).map { MeteorFall(seed: "test", rate: 100).meteor($0).streak(from: radiant, in: size, progress: nil) }
                    for streak in all {
                        if !CGRect(origin: .zero, size: size).contains(streak.tail) || !CGRect(origin: .zero, size: size).contains(streak.head) { outside += 1 }
                        #expect(hypot(streak.head.x-radiant.x, streak.head.y-radiant.y) > hypot(streak.tail.x-radiant.x, streak.tail.y-radiant.y))
                    }
                    #expect(outside == 0, "\(outside) of 300 leave a \(width) by \(height) picture from \(x), \(y)")
                }
            }
        }
    }
    /// VoiceOver hears the night, the moment, the radiant's height and what the picture draws; nothing is named for a park that closes.
    @Test func thePictureIsSpoken() throws {
        let row = try #require(try plan(["jotr"]).rows.first), said = ShowerSky.spoken(row), moment = try #require(row.bestMoment())
        #expect(said.contains(row.shortSentence) && said.contains(moment) && said.contains("above the horizon"))
        #expect(!said.contains("nan") && !said.contains(".."))
        let closed = try #require(try plan(["whsa"]).rows.first)
        #expect(closed.best == nil && !ShowerSky.spoken(closed).contains("The radiant"))
    }
}

/// The engine, counting the nights asked of it.
private final class CountedSky: AstronomyProviding {
    let count = Mutex(0)
    func conditions(for park: Park, on date: Date) -> SkyConditions { count.withLock { $0 += 1 }; return AstronomyEngine().conditions(for: park, on: date) }
}
