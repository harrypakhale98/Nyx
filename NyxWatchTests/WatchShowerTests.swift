import Foundation
import Testing
@testable import NyxWatch

/// "Next meteor shower" on the wrist: the shared planner over the places Tonight weighs here, worked out from what the
/// iPhone sent, in the iPhone's words.
struct WatchShowerTests {
    private let now: Date
    init() throws { now = try instant("2026-12-10T20:00:00Z") }
    private func context(_ saved: [String], closures: [String: String] = [:], dangers: [String: String] = [:], forecastsOff: Bool = false) -> WatchContext {
        WatchContext(sent: now, savedParkIDs: saved, homeParkID: "jotr", nightVision: false, forecasts: [:], closures: closures, dangers: dangers, forecastsOff: forecastsOff)
    }
    private func answer(_ context: WatchContext?, pinned: String? = nil, only: String? = nil, at now: Date? = nil, voiceOnly: Bool = false) throws -> String {
        try #require(WristShowerAnswer.dialog(in: WatchTestData.parks, context: context, pinned: pinned, only: only, now: now ?? self.now, voiceOnly: voiceOnly))
    }

    /// The saved places are weighed as the iPhone weighs them, and the answer says it was those.
    @Test(.enabled(if: inEnglish, "Reads the English words")) func theSavedPlacesAreWeighedByTheSharedPlanner() throws {
        let saved = ["bibe", "jotr", "acad"]
        let plan = try #require(NightPlanner(forecasts: [:]).nextShower(among: saved.map(watchPark), now: now))
        let best = try #require(plan.recommended)
        for voiceOnly in [true, false] {
            let words = try answer(context(saved), voiceOnly: voiceOnly)
            #expect(words.contains(plan.answer(voiceOnly: voiceOnly)) && words.contains("Among your saved places."), "\(words)")
            for id in saved where id != best.id { #expect(!words.contains(try watchPark(id).shortName)) }
        }
    }
    /// A closure counts and is said first, as on the iPhone; a danger alert is said where none stands.
    @Test(.enabled(if: inEnglish, "Reads the English words")) func aClosureOrDangerComesFirst() throws {
        #expect(try answer(context(["jotr"], closures: ["jotr": "Keys View Road closed"])).hasPrefix("Closure alert: Keys View Road closed."))
        #expect(try answer(context(["jotr"], dangers: ["jotr": "Extreme cold"]), voiceOnly: true).hasPrefix("Safety alert: Extreme cold."))
    }
    /// One place kept on this watch is no choice among the saved: nothing says it was.
    @Test func aPlaceKeptOnThisWatchIsTheOnlyOneWeighed() throws {
        let words = try answer(context(["jotr", "acad"]), pinned: "bibe")
        #expect(words.contains("Big Bend") && !words.contains("Among your saved places"))
    }
    /// With nothing to plan for, and somewhere to go for the shower named by date, that date and nothing about places.
    @Test(.enabled(if: inEnglish, "Reads the English words")) func withNoShowerNearItGivesADate() throws {
        #expect(try answer(context(["jotr"]), at: try instant("2027-05-20T20:00:00Z")) == "No notable meteor shower peaks in the next 45 days. Next: Southern Delta Aquariids on Sat, Jul 31.")
    }
    /// Where the next shower has nowhere to go, or the one named by date has not, the first later one that has, as on the iPhone: its closure after it, then the places weighed.
    @Test(.enabled(if: inEnglish, "Reads the English words"), arguments: ["2027-04-15T20:00:00Z", "2027-02-10T20:00:00Z"]) func theLaterShowerIsNamedWhereTheNextHasNowhere(_ day: String) throws {
        let now = try instant(day), saved = ["bibe", "jotr"], places = try saved.map(watchPark), planner = NightPlanner(forecasts: [:])
        let plan = try #require(planner.nextShower(among: places, now: now)), later = try #require(planner.laterShower(after: plan, among: places)), row = try #require(later.recommended)
        for voiceOnly in [true, false] {
            let expected = try Sentences.join([plan.answer(voiceOnly: voiceOnly), #require(later.laterAnswer()), "Closure alert: Road closed.", "Among your saved places."])
            #expect(try answer(context(saved, closures: Dictionary(uniqueKeysWithValues: saved.map { ($0, "Road closed") })), at: now, voiceOnly: voiceOnly) == expected)
        }
        #expect(later.shower.code == "ETA" && saved.contains(row.id))
    }
    /// With nothing saved, why it weighed the one place it did is said with no screen in view too.
    @Test func whyThatPlaceIsSaidWithoutAScreen() throws {
        let caption = try #require(WristShowerAnswer.scope(.start))
        for voiceOnly in [true, false] { #expect(try answer(context([]), voiceOnly: voiceOnly).contains(caption)) }
    }
    /// A shower named answers however far off; one Nyx plans no night for has no answer.
    @Test(.enabled(if: inEnglish, "Reads the English words")) func aNamedShowerAnswersFarOff() throws {
        let february = try instant("2027-02-10T20:00:00Z"), jotr = try watchPark("jotr")
        let plan = try #require(NightPlanner(forecasts: [:]).nextShower(among: [jotr], now: february, only: "PER"))
        #expect(jotr.isoDay(plan.peakNight(at: jotr)) == "2027-08-12" && plan.recommended?.id == "jotr")
        // There is a place to go, and its peak night is close enough to its best scored one to be named.
        let words = try answer(context(["jotr"]), only: "PER", at: february)
        #expect(words.contains(plan.answer(voiceOnly: false)) && words.hasPrefix("Perseids peak on Thu, Aug 12: ") && words.contains("Joshua Tree") && !words.contains("scores higher"), "\(words)")
        #expect(WristShowerAnswer.dialog(in: WatchTestData.parks, context: context(["jotr"]), pinned: nil, only: "URS", now: now, voiceOnly: false) == nil)
    }
    /// With the iPhone's forecasts off, the answer says why no forecast counts, as tonight's score does.
    @Test func forecastsOffIsSaid() throws {
        let tonight = try instant("2026-12-13T20:00:00Z")
        let off = try answer(context(["jotr"], forecastsOff: true), at: tonight), said = FaceNote.forecastsOff.spoken(wrist: true)
        let brief = try answer(context(["jotr"], forecastsOff: true), at: tonight, voiceOnly: true)
        #expect(off.contains(said) && !brief.contains(said), "\(off)")
    }
    /// Closures the watch does not know are said, for the one place it sends someone to, and never beside a closure.
    @Test func closuresNotCheckedAreSaid() throws {
        let unknown = MissingInput.unchecked(busy: false)
        func sent(_ checked: [String], closures: [String: String] = [:]) -> WatchContext {
            WatchContext(sent: now, savedParkIDs: ["jotr"], homeParkID: "jotr", nightVision: false, forecasts: [:], closures: closures, checkedParkIDs: checked)
        }
        for voiceOnly in [true, false] {
            #expect(try answer(sent([]), voiceOnly: voiceOnly).contains(unknown))
            #expect(try !answer(sent(["jotr"]), voiceOnly: voiceOnly).contains(unknown))
            #expect(try !answer(sent([], closures: ["jotr": "Keys View Road closed"]), voiceOnly: voiceOnly).contains(unknown))
        }
    }
    /// With a forecast, a screen in view says when the iPhone sent it, as tonight's score does, once and not twice.
    @Test(.enabled(if: inEnglish, "Reads the English words")) func aForecastSaysWhenItWasSent() throws {
        let tonight = try instant("2026-12-13T20:00:00Z")
        let forecast = hourlyForecast(updated: tonight, start: tonight.addingTimeInterval(-6*3600), hours: 78)
        let sky = try #require(CompactForecast(forecast, from: tonight.addingTimeInterval(-3600), to: tonight.addingTimeInterval(72*3600)))
        let sent = WatchContext(sent: tonight, savedParkIDs: ["jotr"], homeParkID: "jotr", nightVision: false, forecasts: ["jotr": sky], closures: [:])
        let full = try answer(sent, at: tonight)
        #expect(full.contains("From the cloud forecast your iPhone sent at") && !full.contains("Includes cloud forecast"), "\(full)")
        #expect(try !answer(sent, at: tonight, voiceOnly: true).contains("your iPhone sent"))
    }

    // MARK: The week page's row

    private func week(_ park: Park, at now: Date) -> [Night] {
        (0..<7).map { NightPlanner(forecasts: [:]).night(park, on: park.date(park.currentNight(at: now), addingDays: $0), now: now) }
    }
    /// The row stands on a week page only while the shower's peak is one of the page's seven nights; it is the plan Siri
    /// answers with on the wrist, and says which places were weighed on screen and aloud.
    @Test(.enabled(if: inEnglish, "Reads the English words")) func theWeekPageShowsTheShowerOnlyInItsPeakWeek() throws {
        let saved = ["bibe", "jotr", "acad"], jotr = try watchPark("jotr")
        let found = try #require(WristShowerAnswer.plan(in: WatchTestData.parks, context: context(saved), pinned: nil, now: now))
        #expect(found.rule == .saved)
        let nights = week(jotr, at: now)
        guard case .row(let row)? = WeekPage.shower(found.plan, park: jotr, nights: nights, best: nil) else { Issue.record("no row in the peak week"); return }
        #expect(row.id == found.plan.recommended?.id)
        let scope = try #require(WeekPage.showerScope(found.rule, isHome: true))
        #expect(scope.hasPrefix(ShowerPlan.amongSaved))
        let spoken = WeekShower.spoken(found.plan, row: row, clouds: nil, scope: scope)
        #expect(spoken.contains(row.spoken(inList: false)) && spoken.contains(found.plan.headline) && spoken.hasSuffix("Among your saved places."), "\(spoken)")
        // Three weeks before the peak, the same plan has no row on the page.
        let early = try instant("2026-11-22T20:00:00Z")
        let before = try #require(WristShowerAnswer.plan(in: WatchTestData.parks, context: context(saved), pinned: nil, now: early))
        #expect(WeekPage.shower(before.plan, park: jotr, nights: week(jotr, at: early), best: nil) == nil)
    }
    /// The week page asks for its plan again as true darkness ends, within the hour, when the night stops counting for the shower:
    /// kept until sunrise, it still said tonight after the iPhone had moved on. Drawn again before then, it keeps its answer.
    @Test func theKeptPlanIsLetGoAsTrueDarknessEnds() throws {
        let jotr = try watchPark("jotr"), evening = jotr.evening(try instant("2026-12-13T20:00:00Z"))
        let over = try #require(AstronomyEngine().conditions(for: jotr, on: evening).darkEnd)
        // 13:11 UTC: every moment here is in one hour and one night, so only the night's end tells them apart.
        let moments = [-300.0, -60, 0, 60].map(over.addingTimeInterval)
        #expect(Set(moments.map { Int($0.timeIntervalSince1970/3600) }).count == 1 && moments.allSatisfy { jotr.currentNight(at: $0) == evening })
        var skies: [String: SkyConditions] = [:]
        let keys = moments.map { WatchStore.showerKey([jotr], at: $0, skies: &skies) }
        #expect(keys[0] == keys[1] && keys[1] != keys[2] && keys[2] == keys[3], "\(keys)")
        func tonight(_ now: Date) throws -> Bool? { try #require(WristShowerAnswer.plan(in: WatchTestData.parks, context: context(["jotr"]), pinned: nil, now: now)).plan.recommended?.isTonight }
        #expect(try tonight(moments[1]) == true)
        #expect(try tonight(moments[2]) == false)
    }
    /// Where the answer is this very place and the week's best night, the best night takes the meteor line and no row stands.
    @Test func theWeeksOwnBestNightTakesTheMeteorLine() throws {
        let jotr = try watchPark("jotr")
        let found = try #require(WristShowerAnswer.plan(in: WatchTestData.parks, context: context(["jotr"]), pinned: nil, now: now))
        let row = try #require(found.plan.recommended)
        #expect(WeekPage.shower(found.plan, park: jotr, nights: week(jotr, at: now), best: row.night) == .line(row.meteorLine, spoken: row.spokenMeteorLine))
    }
    /// A place whose clouds the iPhone could not send says so beside the row, as Siri's answer does (`CloudSource.dropped`).
    @Test func aPlaceLeftOutOfTheHandOverSaysWhy() throws {
        let dropped = WatchContext(sent: now, savedParkIDs: ["jotr"], homeParkID: "jotr", nightVision: false, forecasts: [:], closures: [:], droppedParkIDs: ["jotr"])
        let found = try #require(WristShowerAnswer.plan(in: WatchTestData.parks, context: dropped, pinned: nil, now: now))
        let row = try #require(found.plan.rows.first)
        let why = WristShowerAnswer.missingClouds(row.night, context: dropped, now: now)
        #expect(why == CloudSource.dropped.line(for: row.park), "\(why ?? "nil")")
        #expect(WeekShower.spoken(found.plan, row: row, clouds: why, scope: nil).contains(why ?? "-"))
    }
}
