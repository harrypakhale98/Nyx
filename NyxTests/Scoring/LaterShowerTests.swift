import Foundation
import Testing
@testable import Nyx

/// The first later meteor shower with somewhere to go (`ShowerPlanner.later`), where the next one has nowhere.
///
/// The rates are from the calculation `ShowerPlannerTests` describes, done apart from the app: the Astronomical Almanac's low-precision Sun and
/// Moon with the IMO's rate formula. It shares the app's two assumptions, the limiting magnitude of each Bortle class and moonlight's 1.5 magnitudes.
struct LaterShowerTests {
    private let planner = NightPlanner(forecasts: [:])
    private func plan(_ ids: [String], at now: Date, only: String? = nil) throws -> ShowerPlan {
        try #require(planner.nextShower(among: ids.map { try park($0) }, now: now, only: only))
    }
    private func later(_ ids: [String], at now: Date, only: String? = nil) throws -> ShowerPlan? {
        planner.laterShower(after: try plan(ids, at: now, only: only), among: try ids.map { try park($0) })
    }
    private func near(_ rate: Int, _ expected: Double) -> Bool { abs(Double(rate)-expected) <= max(2, expected*0.1) }

    // MARK: Which shower

    struct Case: Sendable, CustomTestStringConvertible {
        let now: String, ids: [String], next: String, weighed: [String], later: String
        /// By the separate calculation: the later shower's rates on the peak's night and the one either side, at each place in `ids`' order.
        let nights: [String], rates: [[Double]]
        var testDescription: String { "\(now) \(ids.joined(separator: " "))" }
    }
    /// `weighed`: what is skipped on the way, each at under ten an hour at every place, then the answer.
    private static let cases = [
        // The Quadrantids of 2027 pass over the Southwest, then a bright Moon hides the April Lyrids.
        Case(now: "2026-12-21T20:00:00Z", ids: ["jotr", "bibe"], next: "QUA", weighed: ["LYR", "ETA"], later: "ETA", nights: ["2027-05-04", "2027-05-05", "2027-05-06"], rates: [[10, 17, 12], [12, 19, 14]]),
        // The Eta Aquariids' and Southern Delta Aquariids' radiants stay low over Washington.
        Case(now: "2027-04-18T20:00:00Z", ids: ["mora", "olym", "noca"], next: "LYR", weighed: ["ETA", "SDA", "PER"], later: "PER", nights: ["2027-08-11", "2027-08-12", "2027-08-13"], rates: [[63, 93, 59], [63, 93, 59], [63, 93, 59]]),
        // No true darkness in Alaska until late August, then two showers under a bright Moon.
        Case(now: "2027-07-28T20:00:00Z", ids: ["dena", "gaar"], next: "SDA", weighed: ["PER", "ORI", "LEO", "GEM"], later: "GEM", nights: ["2027-12-12", "2027-12-13", "2027-12-14"], rates: [[9, 24, 18], [9, 23, 17]]),
        Case(now: "2027-04-18T20:00:00Z", ids: ["npsa"], next: "LYR", weighed: ["ETA"], later: "ETA", nights: ["2027-05-04", "2027-05-05", "2027-05-06"], rates: [[21, 36, 20]]),
        Case(now: "2027-10-18T20:00:00Z", ids: ["jotr", "bibe"], next: "ORI", weighed: ["LEO", "GEM"], later: "GEM", nights: ["2027-12-13", "2027-12-14", "2027-12-15"], rates: [[25, 23, 10], [24, 23, 10]]),
        // Sky glow and a full Moon take the Geminids of 2027 from Indiana Dunes: the answer is in another year.
        Case(now: "2027-11-15T20:00:00Z", ids: ["indu"], next: "LEO", weighed: ["GEM", "QUA"], later: "QUA", nights: ["2028-01-02", "2028-01-03", "2028-01-04"], rates: [[0, 22, 0]]),
        // Half a year from their last peak and half from the next, the Orionids are still a shower to come (`everyShowerHasOneComingReturn`).
        Case(now: "2028-05-01T20:00:00Z", ids: ["glba", "katm"], next: "ETA", weighed: ["SDA", "PER", "ORI"], later: "ORI", nights: ["2028-10-19", "2028-10-20", "2028-10-21"], rates: [[10, 13, 7], [10, 12, 7]])]

    @Test(arguments: cases) func itNamesTheFirstWithSomewhereToGo(_ expected: Case) throws {
        let now = try date(expected.now), places = try expected.ids.map { try park($0) }, plan = try plan(expected.ids, at: now)
        #expect(plan.shower.code == expected.next && plan.state == .nowhere && plan.isNext)
        var asked: [String] = []
        let later = try #require(ShowerPlanner.later(after: plan, among: places) { asked.append($0.id+$0.isoDay($1)); return planner.night($0, on: $1, now: now) })
        #expect(later.shower.code == expected.later && later.state == .places && !later.isNext && later.rows.count == places.count)
        for (place, rates) in zip(places, expected.rates) {
            let row = try #require(later.row(for: place.id)), offset = try #require(expected.nights.firstIndex(of: place.isoDay(row.night.id)))
            #expect(near(row.shower.hourlyRate, rates[offset]) && row.shower.hourlyRate >= WhatsUp.showerRow, "\(place.id) \(expected.nights[offset]) \(row.shower.hourlyRate)")
        }
        // Three nights a place for each shower weighed, none twice, and it stops at the answer.
        #expect(Array(ShowerPlanner.laterReturns(after: plan).map(\.shower.code).prefix(expected.weighed.count)) == expected.weighed)
        #expect(asked.count == expected.weighed.count*places.count*3 && Set(asked).count == asked.count, "\(asked.count) nights")
    }
    /// At 8 a.m. in Maine on January 4, 2027 the Quadrantids' night is over there and nearly over in California: the shower just gone is never
    /// the next to go out for, though Acadia had 14 an hour, nor is it named a year on.
    @Test func theShowerJustGoneIsNeverNamed() throws {
        let now = try date("2027-01-04 08:00", park: park("acad")), plan = try plan(["acad", "jotr"], at: now)
        try #require(plan.shower.code == "QUA" && plan.recommended == nil)
        #expect(!ShowerPlanner.laterReturns(after: plan).contains { $0.shower.code == "QUA" })
        let later = try #require(try later(["acad", "jotr"], at: now))
        #expect(later.shower.code == "ETA" && later.recommended?.id == "jotr" && later.miss(for: "acad") != nil)
    }
    /// Every shower at most once, the soonest first, each after the one that has nowhere.
    @Test func noShowerIsWeighedTwice() throws {
        let plan = try plan(["jotr"], at: try date("2026-12-21T20:00:00Z")), returns = ShowerPlanner.laterReturns(after: plan)
        #expect(returns.map(\.shower.code) == ["LYR", "ETA", "SDA", "PER", "ORI", "LEO", "GEM"] && returns.allSatisfy { $0.peak > plan.peak })
    }
    /// Two peaks 30 hours apart share their three nights: the higher ZHR is weighed first, as the plan itself would answer.
    @Test func ofTwoLaterPeaksInTheSameNightsTheStrongerIsFirst() throws {
        func shower(_ code: String, _ peak: String, zhr: Double, dec: Double = 58) throws -> SkyAlmanac.MeteorShower {
            SkyAlmanac.MeteorShower(code: code, name: code, start: "08-01", end: "08-30", peakSolarLongitude: 140, radiantRA: 48, radiantDec: dec, zhr: zhr, publishedPeaks: [2027: try date(peak)])
        }
        // The next one's radiant never rises over Joshua Tree (34° N).
        let gone = try shower("NOW", "2027-08-10T06:00:00Z", zhr: 90, dec: -80), early = try shower("AAA", "2027-09-12T06:00:00Z", zhr: 40), strong = try shower("BBB", "2027-09-13T12:00:00Z", zhr: 90)
        let table = SkyEvents(meteorShowers: [gone, early, strong], lunarEclipses: []), jotr = try park("jotr")
        let plan = try #require(planner.nextShower(among: [jotr], now: try date("2027-08-08T20:00:00Z"), table: table))
        try #require(plan.shower.code == "NOW" && plan.state == .nowhere)
        #expect(ShowerPlanner.laterReturns(after: plan, table: table).map(\.shower.code) == ["BBB", "AAA"])
        #expect(planner.laterShower(after: plan, among: [jotr], table: table)?.shower.code == "BBB")
    }

    // MARK: When there is one

    /// Where the next shower has somewhere to go, or was not what was asked about, nothing later is looked for.
    @Test func onlyTheNextShowerWithNowhereToGoHasOne() throws {
        let april = try date("2027-04-18T20:00:00Z"), december = try date("2026-12-21T20:00:00Z")
        func none(_ ids: [String], _ now: Date, _ only: String? = nil) throws -> Bool {
            let plan = try plan(ids, at: now, only: only)
            return try ShowerPlanner.laterReturns(after: plan).isEmpty && later(ids, at: now, only: only) == nil
        }
        #expect(try none(["dena"], december))
        // The April Lyrids by name, months before they are next: an answer about them alone.
        #expect(try plan(["jotr"], at: december, only: "LYR").state == .nowhere && none(["jotr"], december, "LYR"))
        // By name while they are the next one, it is the same answer as asking for the next.
        let named = try #require(try later(["jotr"], at: april, only: "LYR")), next = try #require(try later(["jotr"], at: april))
        #expect(named.coming == next.coming && named.recommended?.night.id == next.recommended?.night.id)
    }
    /// With none within 45 days, the shower named by its date is weighed first. The April Lyrids of 2027 have nowhere, so the next is named; the
    /// Southern Delta Aquariids have somewhere, and nothing is added.
    @Test func inAQuietStretchTheShowerNamedByDateIsWeighedFirst() throws {
        let february = try plan(["jotr"], at: try date("2027-02-10T20:00:00Z")), may = try plan(["jotr"], at: try date("2027-05-20T20:00:00Z"))
        try #require(february.state == .quiet && february.shower.code == "LYR" && may.state == .quiet && may.shower.code == "SDA")
        #expect(ShowerPlanner.laterReturns(after: february).prefix(2).map(\.shower.code) == ["LYR", "ETA"])
        #expect(planner.laterShower(after: february, among: [try park("jotr")])?.shower.code == "ETA")
        var nights = 0
        #expect(ShowerPlanner.later(after: may, among: [try park("jotr")]) { nights += 1; return planner.night($0, on: $1, now: may.now) } == nil)
        #expect(nights == 3)
    }
    /// No place, or only parks that close every night: none, before a night is asked for.
    @Test func withNowhereOpenAtNightNothingIsWorkedOut() throws {
        for (now, ids) in [("2027-04-18T20:00:00Z", []), ("2027-04-18T20:00:00Z", ["whsa", "pefo"]), ("2027-02-10T20:00:00Z", ["pefo"]), ("2026-12-10T20:00:00Z", ["whsa"])] as [(String, [String])] {
            let places = try ids.map { try park($0) }, plan = try plan(ids, at: try date(now))
            try #require(plan.recommended == nil)
            #expect(ShowerPlanner.later(after: plan, among: places) { place, evening in Issue.record("asked for \(place.id)"); return planner.night(place, on: evening, now: plan.now) } == nil)
        }
    }
    /// The Orionids of 2028 reach ten an hour at White Sands, which closes every night, and under Gateway Arch's sky glow never do: an answer with
    /// a row and nowhere to go. The Geminids that December bring 16 an hour to the Arch, and White Sands' 117 are not offered.
    @Test func whereOnlyAParkThatClosesQualifiesALaterOneIsNamed() throws {
        let now = try date("2028-10-18T20:00:00Z"), plan = try plan(["whsa", "jeff"], at: now)
        try #require(plan.shower.code == "ORI" && plan.state == .places && plan.recommended == nil)
        let later = try #require(try later(["whsa", "jeff"], at: now)), row = try #require(later.recommended)
        #expect(later.shower.code == "GEM" && later.rows.map(\.id) == ["jeff"] && row.park.isoDay(row.night.id) == "2028-12-13" && near(row.shower.hourlyRate, 16))
    }

    // MARK: One rule

    /// Asked for by name, the shower gets the same places, nights, scores and rates in the same order, over all 63 parks: one way to an answer.
    @Test(arguments: [("2027-04-18T20:00:00Z", "ETA"), ("2027-10-18T20:00:00Z", "GEM")]) func itIsTheAnswerThatShowerGetsByName(_ expected: (now: String, code: String)) throws {
        let now = try date(expected.now), all = TestData.parks
        let closures = ["bibe": "Boquillas Canyon Road closed"], dangers = ["deva": "Extreme heat"]
        let plan = try #require(planner.nextShower(among: all, now: now)), later = try #require(planner.laterShower(after: plan, among: all, closures: closures, dangers: dangers))
        let named = try #require(planner.nextShower(among: all, now: now, closures: closures, dangers: dangers, only: expected.code))
        let open = named.rows.filter { !$0.park.closesAtNight }
        #expect(plan.state == .nowhere && later.coming == named.coming && !open.isEmpty)
        func facts(_ row: ShowerPlan.Row) -> String { "\(row.id) \(row.night.id) \(row.night.score.value) \(row.shower.hourlyRate) \(row.closure ?? "") \(row.danger ?? "") \(row.higher?.score.value ?? 0)" }
        #expect(later.rows.map(facts) == open.map(facts))
        #expect(later.recommended.map(facts) == named.recommended.map(facts) && later.headline == named.headline)
    }

    // MARK: Words

    @Test func itSaysThePlaceTheNightTheRateAndTheScore() throws {
        let later = try #require(try later(["mora", "olym", "noca"], at: try date("2027-04-18T20:00:00Z"))), row = try #require(later.recommended), score = row.night.score
        let place = row.park.shortName
        #expect(later.laterSentence() == "Perseids on Thu, Aug 12 are the next to go out for: \(row.rate) at \(place).")
        #expect(later.laterSentence(spoken: true) == "Perseids on Thu, Aug 12 are the next to go out for: \(row.spokenRate) at \(place).")
        #expect(later.laterAnswer() == "Perseids on Thu, Aug 12 are the next to go out for: \(row.spokenRate) at \(place). Darkness score \(score.value), \(score.band.label), usual clouds.")
        // The answers it follows never say it themselves.
        let next = try plan(["mora", "olym", "noca"], at: try date("2027-04-18T20:00:00Z"))
        #expect(next.laterSentence() == nil && next.laterAnswer() == nil && next.message()?.contains("go out for") == false)
    }
    /// The Geminids of 2027 stand under a full Moon: named, with the score that says what kind of night it is, and never as a good one.
    @Test func aFullMoonsShowerIsNamedWithItsBand() throws {
        let later = try #require(try later(["jotr", "bibe"], at: try date("2027-10-18T20:00:00Z"))), row = try #require(later.recommended), words = try #require(later.laterAnswer())
        #expect(row.night.score.band == .fair && words.contains("Darkness score \(row.night.score.value), Fair, usual clouds.") && !words.lowercased().contains("good"), "\(words)")
    }
    /// Past the new year the date says which.
    @Test func anotherYearIsSaid() throws {
        #expect(try later(["indu"], at: try date("2027-11-15T20:00:00Z"))?.laterSentence()?.hasPrefix("Quadrantids on Mon, Jan 3, 2028 are the next to go out for: ") == true)
    }
    /// How a park no car reaches is reached is never dropped.
    @Test func aBoatOrPlaneIsSaid() throws {
        let later = try #require(try later(["drto"], at: try date("2027-04-18T20:00:00Z"))), note = try #require(try park("drto").boatOrPlaneNote)
        #expect(later.shower.code == "ETA" && later.laterAnswer()?.hasSuffix(note) == true)
    }

    // MARK: What it costs

    /// Not run with the suite: `TEST_RUNNER_NYX_BENCH=1`. The slowest questions: Alaska in April 2027, and all 63 parks on Vision Pro.
    @Test(.enabled(if: Bench.enabled)) func costOfTheSlowestQuestions() throws {
        let alaska = ["dena", "gaar", "glba", "katm", "kefj", "kova", "lacl", "wrst"]
        for (name, ids, now) in [("Alaska, April 2027", alaska, "2027-04-18T20:00:00Z"), ("63 parks, April 2027", TestData.parks.map(\.id), "2027-04-18T20:00:00Z"),
                                 ("63 parks, October 2027", TestData.parks.map(\.id), "2027-10-18T20:00:00Z"), ("63 parks, quiet May 2027", TestData.parks.map(\.id), "2027-05-20T20:00:00Z")] {
            let places = try ids.map { try park($0) }, now = try date(now), clock = ContinuousClock()
            var plan: ShowerPlan?, later: ShowerPlan?, nights = 0
            let first = clock.measure { plan = planner.nextShower(among: places, now: now) }
            let answered = try #require(plan)
            let second = clock.measure { later = ShowerPlanner.later(after: answered, among: places) { nights += 1; return planner.night($0, on: $1, now: now) } }
            print("BENCH \(name): plan \(first), later \(later?.shower.code ?? "none") \(nights) nights \(second)")
        }
    }
}
