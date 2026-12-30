import Foundation
import Testing
@testable import Nyx

/// "Where, and on which night, for the next good meteor shower?" (`ShowerPlanner`), and the words every device
/// answers it in (`ShowerPlan`).
///
/// Where the expected values come from:
/// - Peak instants, dates and rates (ZHR): the International Meteor Organization's 2026 and 2027 calendars, as
///   `sky-events.json` keeps them. The dates here are typed from its notes, not read back from it.
/// - Which local night a peak falls in: the published instant and the zone's UTC offset, by hand.
/// - Rates, radiant heights and dark hours: worked out apart from the app in Python from the Astronomical
///   Almanac's low-precision Sun and Moon and the IMO's rate formula (ZHR · activity · sin h / r^(6.5 − LM)). That check takes
///   from the app only its two assumptions, the limiting magnitude of each Bortle class and moonlight's 1.5 magnitudes.
/// - Moon phases: full 2027-04-20 22:27 UT and 2027-12-13 16:09 UT, new 2027-05-06 10:58 UT, worked out apart from the app
///   by Meeus, Astronomical Algorithms, chapter 49; not read from a published table.
struct ShowerPlannerTests {
    private func plan(_ ids: [String], at now: Date, closures: [String: String] = [:], dangers: [String: String] = [:], only: String? = nil) throws -> ShowerPlan {
        try #require(NightPlanner(forecasts: [:]).nextShower(among: ids.map { try park($0) }, now: now, closures: closures, dangers: dangers, only: only))
    }
    /// The rate the independent check gives, within a tenth or two meteors: the two Moons and Suns differ by a few minutes.
    private func near(_ rate: Int, _ expected: Double) -> Bool { abs(Double(rate)-expected) <= max(2, expected*0.1) }
    private func day(_ row: ShowerPlan.Row) -> String { row.park.isoDay(row.night.id) }

    // MARK: When an answer is stale

    /// A plan is stale from the first of tonight's nights in it to end, whichever place that is: Acadia's, hours before
    /// Joshua Tree's, though Joshua Tree leads. Vision Pro once waited for the first row's own night. Asked again then,
    /// the plan has moved on from Acadia's.
    @Test func aPlanIsStaleOnceAnyOfTonightsNightsIsOver() throws {
        let now = try date("2026-12-13T20:00:00Z"), plan = try plan(["jotr", "acad"], at: now)
        let nights = plan.rows.map(\.night) + plan.misses.map(\.night)
        let tonight = nights.filter { $0.id == $0.park.currentNight(at: now) }
        try #require(Set(tonight.map(\.park.id)) == ["jotr", "acad"] && plan.rows.first?.id == "jotr", "both nights are tonight's, Joshua Tree first")
        let maine = try #require(tonight.first { $0.park.id == "acad" }), leads = try #require(plan.rows.first?.night.sky.darkEnd)
        let expiry = ShowerPlanner.expiry(of: plan)
        #expect(expiry == maine.sky.darkEnd && expiry > now && expiry < leads.addingTimeInterval(-3600))
        #expect(!ShowerPlanner.isOver(maine.sky, at: expiry.addingTimeInterval(-1)) && ShowerPlanner.isOver(maine.sky, at: expiry))

        let after = try self.plan(["jotr", "acad"], at: expiry)
        #expect(!(after.rows.map(\.night) + after.misses.map(\.night)).contains { $0.park.id == "acad" && $0.id == maine.id })
        #expect(ShowerPlanner.expiry(of: after) > expiry)
    }
    /// With none of tonight's nights in it (no notable shower within reach), a plan does not go stale by a night's end.
    @Test func aQuietPlanDoesNotGoStale() throws {
        let quiet = try plan(["jotr", "acad"], at: try date("2027-02-10T12:00:00Z"))
        #expect(quiet.rows.isEmpty && ShowerPlanner.expiry(of: quiet) == .distantFuture)
    }
    /// A night without true darkness is over at its sunrise: Denali in May.
    @Test func aNightWithoutTrueDarknessIsOverAtSunrise() throws {
        let dena = try park("dena"), sky = AstronomyEngine().conditions(for: dena, on: dena.evening(try date("2027-05-10T20:00:00Z")))
        let sunrise = try #require(sky.sunrise)
        #expect(sky.darkEnd == nil)
        #expect(!ShowerPlanner.isOver(sky, at: sunrise.addingTimeInterval(-1)) && ShowerPlanner.isOver(sky, at: sunrise))
    }

    // MARK: Which shower

    /// The dates and rates the IMO publishes. Eta Aquariids, Southern Delta Aquariids and Orionids have only a
    /// date there, so their instant is worked out and must fall on it; the rest are the published instants.
    @Test func everyNotableShowerOf2027IsAReturnOnItsPublishedDate() throws {
        let returns = ShowerPlanner.returns(at: try date("2026-12-21T12:00:00Z"))
        let expected: [(code: String, peak: String, zhr: Double)] = [
            ("QUA", "2027-01-04T03:25:00Z", 80), ("LYR", "2027-04-23T01:40:00Z", 18), ("ETA", "2027-05-06", 50), ("SDA", "2027-07-31", 25),
            ("PER", "2027-08-13T09:00:00Z", 110), ("ORI", "2027-10-22", 20), ("LEO", "2027-11-18T06:00:00Z", 15), ("GEM", "2027-12-14T20:00:00Z", 150)]
        #expect(returns.map(\.shower.code) == expected.map(\.code))
        for (found, want) in zip(returns, expected) {
            #expect(found.zhr == want.zhr, "\(want.code)")
            if want.peak.contains("T") {
                let published = try date(want.peak)
                #expect(found.peak == published, "\(want.code)")
            } else { #expect(found.peak.formatted(.iso8601.year().month().day()) == want.peak, "\(want.code)") }
        }
        // The Sun reaches the published longitudes 45.5°, 128° and 208° at these times by the Astronomical Almanac's formula.
        for (code, instant) in [("ETA", "2027-05-06T15:17:00Z"), ("SDA", "2027-07-31T19:42:00Z"), ("ORI", "2027-10-22T00:44:00Z")] {
            let found = try #require(returns.first { $0.shower.code == code })
            let expected = try date(instant)
            #expect(abs(found.peak.timeIntervalSince(expected)) < 1800, "\(code) \(found.peak)")
        }
    }
    /// The Ursids (ZHR 10) never are, by the calendar's own bar: after the Geminids the Quadrantids come next.
    @Test func theUrsidsAreLeftOutByTheBar() throws {
        let now = try date("2027-12-18T20:00:00Z")
        let ursids = try #require(SkyEvents.shared.meteorShowers.first { $0.code == "URS" })
        let peak = try date("2027-12-23T04:00:00Z")
        #expect(!WhatsUp.Events.isNotable(ursids, peak: peak))
        #expect(!ShowerPlanner.returns(at: now).contains { $0.shower.code == "URS" })
        #expect(try plan(["jotr"], at: now).shower.code == "QUA")
        #expect(NightPlanner(forecasts: [:]).nextShower(among: [], now: now, only: "URS") == nil)
    }
    /// The planner's bar is the one the calendar's mark reads, for every shower and both published years.
    @Test func theBarIsTheCalendarsOwn() throws {
        let jotr = try park("jotr"), almanac = SkyAlmanac()
        for shower in SkyEvents.shared.meteorShowers {
            for year in [2026, 2027] {
                let peak = try #require(almanac.peakDate(of: shower, near: try date("\(year)-\(shower.end)T00:00:00Z")))
                let sky = AstronomyEngine().conditions(for: jotr, on: WhatsUp.peakNight(peak, calendar: jotr.calendar))
                let night = try #require(almanac.showers([shower], for: jotr, sky: sky, bortle: 3).first)
                #expect(WhatsUp.Events.isNotable(night) == WhatsUp.Events.isNotable(shower, peak: peak))
                #expect(WhatsUp.Events.isNotable(shower, peak: peak) == ((shower.zhrByYear?["\(year)"] ?? 0) >= 15))
            }
        }
    }
    /// Two peaks 30 hours apart share their three nights: the higher ZHR answers, whichever comes first. Two days
    /// apart they do not, and the nearer one does.
    @Test func ofTwoPeaksInTheSameNightsTheStrongerAnswers() throws {
        func shower(_ code: String, _ peak: String, zhr: Double) throws -> SkyAlmanac.MeteorShower {
            SkyAlmanac.MeteorShower(code: code, name: code, start: "08-01", end: "08-30", peakSolarLongitude: 140, radiantRA: 48, radiantDec: 58, zhr: zhr, publishedPeaks: [2027: try date(peak)])
        }
        func next(_ showers: [SkyAlmanac.MeteorShower]) throws -> String? {
            let table = SkyEvents(meteorShowers: showers, lunarEclipses: [])
            return NightPlanner(forecasts: [:]).nextShower(among: [try park("jotr")], now: try date("2027-08-08T20:00:00Z"), table: table)?.shower.code
        }
        let early = try shower("AAA", "2027-08-12T06:00:00Z", zhr: 40), strong = try shower("BBB", "2027-08-13T12:00:00Z", zhr: 90)
        #expect(try next([early, strong]) == "BBB")
        #expect(try next([strong, early]) == "BBB")
        #expect(try next([shower("AAA", "2027-08-12T06:00:00Z", zhr: 90), shower("BBB", "2027-08-13T12:00:00Z", zhr: 40)]) == "AAA")
        #expect(try next([early, shower("BBB", "2027-08-14T06:00:00Z", zhr: 90)]) == "AAA")
    }
    /// 45 days before the Lyrids' peak they are the answer; a day sooner nothing is, and the next one is named with its date.
    @Test func pastFortyFiveDaysItNamesTheNextOne() throws {
        let peak = try date("2027-04-23T01:40:00Z")
        let quiet = try plan(["jotr", "bibe"], at: peak.addingTimeInterval(-45*86400-60))
        #expect(quiet.state == .quiet && quiet.rows.isEmpty && quiet.misses.isEmpty && quiet.recommended == nil)
        #expect(quiet.message() == "No notable meteor shower peaks in the next 45 days. Next: April Lyrids on Thu, Apr 22.")
        #expect(quiet.answer(voiceOnly: true) == quiet.message())
        #expect(try plan(["jotr", "bibe"], at: peak.addingTimeInterval(-45*86400)).state != .quiet)
        // A date with its own full stop takes no second one.
        #expect(Sentences.oneStop("Der nächste: Lyriden am Do., 22. Apr..") == "Der nächste: Lyriden am Do., 22. Apr.")
    }
    /// On any day of the year every notable shower has one coming return, within a year and the days a peak can move. The Orionids had none from
    /// February to May, nor the Eta Aquariids from August to November: half a year from a peak the Sun's uneven pace put it outside the search.
    @Test func everyShowerHasOneComingReturn() throws {
        let start = try date("2026-01-01T20:00:00Z")
        for day in stride(from: 0, to: 6*365, by: 2) {
            let now = start.addingTimeInterval(Double(day)*86400), returns = ShowerPlanner.returns(at: now)
            #expect(returns.map(\.shower.code).sorted() == ["ETA", "GEM", "LEO", "LYR", "ORI", "PER", "QUA", "SDA"], "\(now)")
            #expect(returns.allSatisfy { $0.peak.addingTimeInterval(48*3600) > now && $0.peak < now.addingTimeInterval(369*86400) }, "\(now)")
        }
        #expect(try plan(["jotr"], at: date("2027-04-18T20:00:00Z"), only: "ORI").shower.code == "ORI")
    }
    /// Quiet costs no night at all, and a shower asks for three nights a place at most, with somewhere to go or not: what comes later is another call.
    @Test func onlyCandidateNightsAreWorkedOut() throws {
        let planner = NightPlanner(forecasts: [:])
        func asked(_ now: Date) -> [String] {
            var nights: [String] = []
            _ = ShowerPlanner.plan(TestData.parks, at: now) { nights.append($0.id+$0.isoDay($1)); return planner.night($0, on: $1, now: now) }
            return nights
        }
        #expect(asked(try date("2027-02-10T12:00:00Z")).isEmpty)
        #expect(asked(try date("2027-04-18T20:00:00Z")).count == TestData.parks.count*3)
        let ahead = asked(try date("2027-08-08T20:00:00Z"))
        #expect(ahead.count == TestData.parks.count*3 && Set(ahead).count == ahead.count)
        // The peak's own night is over everywhere by the evening of the 13th (5 p.m. in Honolulu): the night after is left.
        #expect(asked(try date("2027-08-14T03:00:00Z")).count == TestData.parks.count)
    }
    /// A question that names a shower is answered however far off it is, on the usual clouds; one just over, with its next return.
    @Test func aNamedShowerIsAnsweredAtAnyDistance() throws {
        let now = try date("2026-12-21T20:00:00Z")
        let perseids = try plan(["jotr", "yell"], at: now, only: "PER")
        let august = try date("2027-08-13T09:00:00Z"), december = try date("2027-12-14T20:00:00Z")
        #expect(perseids.shower.code == "PER" && perseids.state == .places && perseids.peak == august)
        #expect(perseids.rows.allSatisfy { $0.night.basis == .usual })
        let geminids = try plan(["jotr"], at: now, only: "GEM")
        #expect(geminids.peak == december)
        // A week after this year's Geminids, next year's say their year wherever they are dated, so no answer reads as the one just gone.
        let row = try #require(geminids.rows.first)
        for words in [geminids.headline, geminids.answer(voiceOnly: true), row.sentence, row.when, row.spoken(inList: false)] { #expect(words.contains("2027"), "\(words)") }
        // The Quadrantids two weeks on are in another year too, and need none.
        #expect(try plan(["jotr"], at: now, only: "QUA").headline.contains("2027") == false)
    }
    /// The night after the 2027 Eta Aquariids, asked for by name: still that return where a night is left, though none near Seattle
    /// earns a row, and the place whose page asks holds it once theirs are over. Next year's only when no night is left anywhere.
    @Test func aNamedShowerJustPastItsPeakIsNotNextYears() throws {
        let seattle = ["mora", "olym", "noca"], evening = try date("2027-05-07T00:00:00Z"), planner = NightPlanner(forecasts: [:])
        let plan = try plan(seattle, at: evening, only: "ETA")
        #expect(plan.state == .nowhere && plan.misses.count == 3 && plan.peakIsOver && SkyAlmanac.year(of: plan.peak) == 2027)
        #expect(plan.misses.first?.reason == .radiantLow && plan.headline == "Eta Aquariids, the night after the peak")
        #expect(try self.plan(["bibe"], at: evening, only: "ETA").coming == plan.coming)
        #expect(try self.plan(seattle, at: evening).shower.code == "SDA")
        // Both nights over, Big Bend's not: its page keeps the return, and does not rank it.
        let late = try date("2027-05-07T09:00:00Z"), bend = try park("bibe"), east = try ["acad", "shen"].map { try park($0) }
        func asked(_ places: [Park], from: Park?) -> ShowerPlan? { ShowerPlanner.plan(places, at: late, only: "ETA", viewing: from) { planner.night($0, on: $1, now: late) } }
        let kept = try #require(asked(east, from: bend))
        #expect(kept.coming.isSame(as: plan.coming) && kept.rows.isEmpty && kept.miss(for: "bibe") == nil)
        #expect(asked([], from: bend)?.coming.isSame(as: plan.coming) == true)
        #expect(asked(east, from: nil).map { SkyAlmanac.year(of: $0.peak) } == 2028)
        // The Quadrantids are gone within a day: nothing left to say of them, so next year's.
        #expect(try SkyAlmanac.year(of: self.plan(["jotr"], at: date("2027-01-05T00:00:00Z"), only: "QUA").peak) == 2028)
    }

    // MARK: Which nights

    /// The Geminids of 2026 peaked on Dec 14 at 14:00 UT, before noon everywhere in the US, so in the night of the
    /// 13th. On the evening of the 14th the shower is under way: tonight is offered, and never called the peak.
    @Test func geminids2026StillOfferTonight() throws {
        let places = ["jotr", "bibe", "havo", "acad"], jotr = try park("jotr")
        let evening = try plan(places, at: date("2026-12-14 17:00", park: jotr))
        #expect(evening.shower.code == "GEM" && evening.state == .places && evening.rows.count == 4)
        for (id, rate) in [("jotr", 72.4), ("bibe", 74.6), ("havo", 63.6), ("acad", 80.2)] {
            let row = try #require(evening.row(for: id))
            #expect(day(row) == "2026-12-14" && row.isTonight && !row.shower.isPeakNight, "\(id)")
            #expect(near(row.shower.hourlyRate, rate), "\(id) \(row.shower.hourlyRate)")
        }
        #expect(evening.headline == "Geminids, the night after the peak")
        #expect(evening.row(for: "jotr")?.sentence == "Geminids tonight: 35–70 an hour at Joshua Tree")
        #expect(evening.row(for: "jotr")?.meteorLine == "Geminids, the night after the peak: 35–70 an hour")
        // At one in the morning it is still that night; once its true darkness is over, it is not offered.
        #expect(try plan(["jotr"], at: date("2026-12-15 01:00", park: jotr)).rows.first?.isTonight == true)
        let dawn = try plan(["jotr"], at: date("2026-12-15 05:45", park: jotr))
        #expect(dawn.shower.code == "QUA")
        // So with the peak's own night: true darkness ends about 5:10, and "tonight" moves on at sunrise, about 6:45.
        for (time, isTonight, sentence) in [("05:45", false, "Geminids on Mon, Dec 14: 35–70 an hour at Joshua Tree"), ("07:00", true, "Geminids tonight: 35–70 an hour at Joshua Tree")] {
            let morning = try plan(["jotr"], at: date("2026-12-14 \(time)", park: jotr)), next = try #require(morning.rows.first)
            #expect(day(next) == "2026-12-14" && next.isTonight == isTonight && next.sentence == sentence, "\(time) \(next.sentence)")
            #expect(morning.headline == "Geminids, the night after the peak", "\(time)")
        }
        #expect(try plan(["jotr"], at: date("2026-12-14 04:00", park: jotr)).headline == "Geminids peak tonight")
        // The evening before, the peak's own.
        let peak = try plan(places, at: date("2026-12-13 17:00", park: jotr))
        #expect(peak.headline == "Geminids peak tonight")
        #expect(peak.row(for: "jotr").map { near($0.shower.hourlyRate, 129) } == true)
    }
    /// The Geminids of 2027 peak on Dec 14 at 20:00 UT: noon in Los Angeles, 1 p.m. in Phoenix, 3 p.m. in New York, so the
    /// night of the 14th there, and 11 a.m. in Anchorage, 10 in Honolulu and 9 in Pago Pago, so the night of the 13th.
    @Test func aPeakNearNoonFallsOnTwoDates() throws {
        let now = try date("2027-12-10T20:00:00Z")
        let mainland = ["jotr", "grca", "bibe", "acad"], pacific = ["dena", "havo", "npsa"]
        let geminids = try plan(mainland+pacific, at: now)
        for id in mainland { #expect(try park(id).isoDay(geminids.peakNight(at: park(id))) == "2027-12-14", "\(id)") }
        for id in pacific { #expect(try park(id).isoDay(geminids.peakNight(at: park(id))) == "2027-12-13", "\(id)") }
        // Under the Full Moon (Dec 13, 16:09 UT) every night of the three still passes ten an hour, or comes close.
        for (id, rate) in [("jotr", 22.9), ("acad", 25.1), ("havo", 26.6), ("dena", 23.6), ("npsa", 19.2)] {
            let alone = try plan([id], at: now), planner = NightPlanner(forecasts: [:]), place = try park(id)
            let sky = planner.astronomy.conditions(for: place, on: alone.peakNight(at: place))
            let night = try #require(SkyAlmanac().showers([alone.shower], for: place, sky: sky, bortle: place.bortleEstimate).first)
            #expect(night.isPeakNight && !night.moonDownAtBest && near(night.hourlyRate, rate), "\(id) \(night.hourlyRate)")
            #expect(alone.rows.count == 1, "\(id)")
        }
        // A plan's date is its best place's.
        #expect(try plan(["havo"], at: now).headline == "Geminids peak on Mon, Dec 13")
        #expect(try plan(["jotr"], at: now).headline == "Geminids peak on Tue, Dec 14")
    }
    /// The Quadrantids rise and fall within hours: the nights beside the peak bring none, so only the peak's own is offered,
    /// and the evening after it the shower is no longer the answer.
    @Test func theQuadrantidsDropTheNightsBesideThePeak() throws {
        let now = try date("2027-01-01T18:00:00Z"), places = ["acad", "dena", "gaar", "jotr", "bibe"]
        let quadrantids = try plan(places, at: now)
        #expect(quadrantids.shower.code == "QUA" && Set(quadrantids.rows.map(\.id)) == ["acad", "dena", "gaar"])
        for (id, rate) in [("acad", 14.1), ("dena", 31.2), ("gaar", 35.9)] {
            let row = try #require(quadrantids.row(for: id))
            #expect(day(row) == "2027-01-03" && row.shower.isPeakNight && near(row.shower.hourlyRate, rate), "\(id) \(row.shower.hourlyRate)")
        }
        // Out west the peak (7:25 p.m.) comes with the radiant near the horizon: 3.6 and 4.3 an hour.
        #expect(quadrantids.misses.map(\.id) == ["jotr", "bibe"] || quadrantids.misses.map(\.id) == ["bibe", "jotr"])
        #expect(quadrantids.miss(for: "jotr")?.reasonSentence == "The peak falls while the radiant is low here, so few meteors reach this sky.")
        #expect(quadrantids.notes == ["Rates vary from year to year."])
        // At 8 a.m. in Maine on the 4th its night is over, and what is left there is the night after; in Alaska, at 4, it goes on.
        let morning = try plan(["acad", "dena"], at: date("2027-01-04 08:00", park: park("acad")))
        #expect(morning.rows.map(\.id) == ["dena"] && morning.rows.first?.isTonight == true && morning.headline == "Quadrantids peak tonight")
        #expect(morning.miss(for: "acad")?.reason == .past && morning.miss(for: "acad")?.reasonSentence == "The peak is over.")
        let after = try plan(places, at: date("2027-01-04 18:00", park: park("acad")))
        #expect(after.shower.code == "LYR" && after.state == .quiet)
    }
    @Test func perseids2027() throws {
        let perseids = try plan(["jotr", "bibe", "yell", "npsa", "gaar", "dena"], at: try date("2027-08-08T20:00:00Z"))
        #expect(perseids.shower.code == "PER" && perseids.rows.count == 4)
        for (id, rates) in [("jotr", [62.9, 89.8, 56.9]), ("bibe", [60.1, 87.9, 55.7]), ("yell", [63.0, 94.1, 59.6]), ("npsa", [24.0, 28.3, 17.7])] {
            let row = try #require(perseids.row(for: id)), offset = try #require(["2027-08-11", "2027-08-12", "2027-08-13"].firstIndex(of: day(row)))
            #expect(near(row.shower.hourlyRate, rates[offset]), "\(id) \(day(row)) \(row.shower.hourlyRate)")
            // The radiant climbs until dawn, after the Moon has set.
            #expect(row.bestMoment(device: row.park.timeZone) == "Best before dawn, Moon down.")
        }
        // No true darkness in either Alaskan park in mid August.
        for id in ["gaar", "dena"] { #expect(perseids.miss(for: id)?.reason == .noDarkness, "\(id)") }
        #expect(perseids.leftOutNote == "Places where fewer than 10 meteors an hour are expected around the peak are left out.")
        #expect(perseids.notes == ["Active for weeks; its strongest nights are around the peak."])
        let alone = try plan(["gaar"], at: try date("2027-08-08T20:00:00Z"))
        #expect(alone.state == .nowhere && alone.message() == "Perseids peak on Thu, Aug 12. Without true darkness at this latitude, few meteors will show.")
        #expect(alone.leftOutNote == nil)
    }
    /// Gates of the Arctic for the Southern Delta Aquariids: their radiant never climbs past 90 − 67.8 − 16 = 6°
    /// there, and at the end of July the Sun never goes 18° down either, which is what is said.
    @Test func gatesOfTheArcticHasNoSouthernDeltaAquariids() throws {
        let now = try date("2027-07-28T20:00:00Z"), gates = try park("gaar")
        let plan = try plan(["gaar"], at: now)
        #expect(plan.shower.code == "SDA" && plan.state == .nowhere && plan.miss(for: "gaar")?.reason == .noDarkness)
        let highest = stride(from: 0.0, to: 24, by: 0.25).map { SkyAlmanac().engine.horizontal(date: now.addingTimeInterval($0*3600), park: gates, ra: 340*SkyAlmanac.rad, dec: -16*SkyAlmanac.rad).altitude }.max() ?? 90
        #expect(highest < 7)
        // Farther south, a dark sky and a radiant 40° up: 12 to 13 an hour.
        #expect(try self.plan(["jotr"], at: now).rows.first.map { near($0.shower.hourlyRate, 12.7) } == true)
    }
    /// The Eta Aquariids favour the south: 37 an hour at best from American Samoa with the radiant 49° up, 18 from Joshua Tree,
    /// 4 from Glacier, where it stands under 6° as dawn breaks. New Moon falls on the peak (May 6). The radiant climbs until the last
    /// minute of true darkness, so these come from the check at one-minute steps.
    @Test func americanSamoaHasTheEtaAquariids() throws {
        let aquariids = try plan(["npsa", "jotr", "glac"], at: try date("2027-05-03T20:00:00Z"))
        #expect(aquariids.shower.code == "ETA" && Set(aquariids.rows.map(\.id)) == ["npsa", "jotr"])
        let samoa = try #require(aquariids.row(for: "npsa")), offset = try #require(["2027-05-04", "2027-05-05", "2027-05-06"].firstIndex(of: day(samoa)))
        #expect(near(samoa.shower.hourlyRate, [21.9, 36.8, 20.9][offset]) && abs(samoa.shower.radiantAltitude-49) < 1.5)
        let glacier = try #require(aquariids.miss(for: "glac"))
        #expect(glacier.reason == .radiantLow && near(glacier.shower.hourlyRate, 4.3) && glacier.shower.radiantAltitude < 7)
        #expect(glacier.sentence() == "At best 2–4 an hour, at Glacier. The radiant, the point the meteors seem to come from, is low here while the sky is darkest, so few meteors show.")
    }
    /// Two nights after the Full Moon of April 20, the Lyrids pass ten an hour nowhere, and the Moon is why.
    @Test func aBrightMoonAtThePeak() throws {
        let lyrids = try plan(["bibe", "jotr", "npsa"], at: try date("2027-04-18T20:00:00Z"))
        #expect(lyrids.shower.code == "LYR" && lyrids.state == .nowhere && lyrids.recommended == nil)
        #expect(lyrids.misses.first?.reason == .moonlight && lyrids.misses.first.map { near($0.shower.hourlyRate, 5.1) } == true)
        #expect(lyrids.misses.last?.id == "npsa")
        #expect(lyrids.message() == "April Lyrids peak on Thu, Apr 22. At best 3–5 an hour, at Big Bend. A bright Moon hides all but the brightest meteors.")
        #expect(lyrids.message(spoken: true)?.contains("At best from 3 to 5 meteors an hour, at Big Bend.") == true)
        #expect(lyrids.answer(voiceOnly: false) == lyrids.message(spoken: true))
    }
    /// Under city sky glow (Bortle 8 at Gateway Arch, 6 at Cuyahoga Valley) it is the glow, with the Moon down.
    @Test func skyGlowIsNamedWhereItCostsTheMost() throws {
        let orionids = try plan(["jeff"], at: try date("2028-10-18T20:00:00Z"))
        #expect(orionids.shower.code == "ORI" && orionids.miss(for: "jeff")?.reason == .skyGlow)
        #expect(orionids.miss(for: "jeff")?.reasonSentence == "Sky glow here hides more than half of the meteors.")
    }
    /// One night is one noon to the next on each place's clock, over a daylight-saving change too: on Nov 7, 2027 noon in
    /// New York is 17:00 UT, where the day before it was 16:00.
    @Test func thePeaksNightIsNoonToNoonOverAClockChange() throws {
        let acadia = try park("acad")
        for (instant, night) in [("2027-11-06T15:59:00Z", "2027-11-05"), ("2027-11-06T16:00:00Z", "2027-11-06"), ("2027-11-07T16:59:00Z", "2027-11-06"), ("2027-11-07T17:00:00Z", "2027-11-07"),
                                 ("2027-03-14T15:59:00Z", "2027-03-13"), ("2027-03-14T16:00:00Z", "2027-03-14")] {
            let peak = try date(instant)
            #expect(acadia.isoDay(WhatsUp.peakNight(peak, calendar: acadia.calendar)) == night, "\(instant)")
        }
        let shower = SkyAlmanac.MeteorShower(code: "DST", name: "Test", start: "11-01", end: "11-14", peakSolarLongitude: 224, radiantRA: 95, radiantDec: 40, zhr: 100,
                                             publishedPeaks: [2027: try date("2027-11-07T05:00:00Z")])
        var nights: [String] = []
        let planner = NightPlanner(forecasts: [:]), now = try date("2027-11-03T12:00:00Z")
        let plan = ShowerPlanner.plan([acadia], at: now, table: SkyEvents(meteorShowers: [shower], lunarEclipses: [])) { nights.append($0.isoDay($1)); return planner.night($0, on: $1, now: now) }
        #expect(nights == ["2027-11-05", "2027-11-06", "2027-11-07"] && plan?.rows.count == 1)
    }

    // MARK: The night at each place

    /// One night of a place with its score, cloud and smoke set by hand, on its real sky, so the rate is the shower's own there.
    private func night(_ park: Park, _ day: String, score: Int, cloud: Double? = 0, limit: ScoreLimit? = nil, smokeTie: Int? = nil) throws -> Night {
        let sky = AstronomyEngine().conditions(for: park, on: try date("\(day) 12:00", park: park))
        return Night(park: park, sky: sky, score: DarknessScore(value: score, moonPoints: 30, cloudPoints: cloud.map { 25*(1-$0/100) }, bortlePoints: 17.5, lengthPoints: 12,
                                                                basis: .forecast, cloudUsed: cloud, limit: limit, smokeTie: smokeTie), cloudCover: cloud, forecastUpdated: nil)
    }
    /// The Perseids of 2027 at Joshua Tree, their nights of August 11, 12 (the peak) and 13 as given: 63, 90 and 57 an hour by the check.
    private func perseids(_ nights: [Night], at now: String = "2027-08-08 12:00") throws -> ShowerPlan.Row {
        let jotr = try park("jotr"), now = try date(now, park: jotr)
        let plan = try #require(ShowerPlanner.plan([jotr], at: now, only: "PER") { park, evening in nights.first { $0.id == evening } ?? NightPlanner(forecasts: [:]).night(park, on: evening, now: now) })
        return try #require(plan.rows.first)
    }
    private func three(_ first: Night, _ peak: Night, _ last: Int = 10) throws -> [Night] { [first, peak, try night(first.park, "2027-08-13", score: last)] }

    /// The IMO's peaks, Dec 14 at 14:00 UT in 2026 and Aug 13 at 09:00 UT in 2027, are the nights of Dec 13 and Aug 12 in the
    /// mainland US. With no forecast the nights beside them score the same or a few points more; the peak brings far more meteors.
    @Test func thePeakIsNamedWhereItsNeighboursScoreALittleMore() throws {
        for (now, night, ids) in [("2026-12-07T18:00:00Z", "2026-12-13", ["bibe", "jotr", "acad", "yell", "deva", "zion"]), ("2027-08-05T18:00:00Z", "2027-08-12", ["bibe", "jotr", "acad", "yell", "deva", "zion"])] {
            let plan = try plan(ids, at: try date(now)), planner = NightPlanner(forecasts: [:]), now = try date(now)
            #expect(plan.rows.count == ids.count)
            for row in plan.rows {
                #expect(day(row) == night && row.shower.isPeakNight, "\(row.id) \(day(row))")
                // Never more than ten points under the best scored of the three, and said wherever it is under.
                let best = try #require(NightPlanner.best((-1...1).map { planner.night(row.park, on: row.park.date(row.night.id, addingDays: $0), now: now) }))
                #expect((0...10).contains(best.score.value-row.night.score.value) && (row.whyThisNight != nil) == (best.score.value > row.night.score.value), "\(row.id)")
            }
        }
        // American Samoa, under the new Moon of May 2027: the Eta Aquariids' own night, May 5 there (the peak is May 6 at 15:17 UT, 4 a.m.).
        #expect(try plan(["npsa"], at: try date("2027-04-29T20:00:00Z")).rows.first.map(day) == "2027-05-05")
    }
    /// Ten points under the best scored night is as far as it goes.
    @Test func tenPointsAreGivenUpAndElevenAreNot() throws {
        let jotr = try park("jotr"), first = try night(jotr, "2027-08-11", score: 80)
        for (score, expected) in [(80, "2027-08-12"), (70, "2027-08-12"), (69, "2027-08-11")] {
            let row = try perseids(try three(first, try night(jotr, "2027-08-12", score: score)))
            #expect(day(row) == expected, "\(score)")
        }
        #expect(ShowerPlanner.pointsForMeteors == 10)
    }
    /// August 11 and 13 bring 63 and 57 an hour, both said as "30–60 an hour": nothing to give a point up for. At the same score
    /// the one with a few more is taken, which costs nothing.
    @Test func noPointIsGivenUpForTheSameShownRate() throws {
        let jotr = try park("jotr"), peak = try night(jotr, "2027-08-12", score: 40)
        let near = try perseids([try night(jotr, "2027-08-11", score: 77), peak, try night(jotr, "2027-08-13", score: 80)])
        let even = try perseids([try night(jotr, "2027-08-11", score: 80), peak, try night(jotr, "2027-08-13", score: 80)])
        try #require(near.rate == even.rate && even.shower.hourlyRate > near.shower.hourlyRate)
        #expect(day(near) == "2027-08-13" && near.whyThisNight == nil)
        #expect(day(even) == "2027-08-11" && even.whyThisNight == nil)
    }
    /// The Geminids of 2027 at Rocky Mountain: two nights both say "10–25 an hour", at 24 and 23. The one that scores five points
    /// more is named. And at no park is a night named beside one that shows the same rate, scores higher and is no cloudier.
    @Test func noPointIsGivenUpBetweenTwoNightsThatReadAlike() throws {
        let now = try date("2027-12-07T18:00:00Z"), plan = try plan(TestData.parks.map(\.id), at: now), planner = NightPlanner(forecasts: [:])
        let shower = try #require(SkyEvents.shared.meteorShowers.first { $0.code == "GEM" })
        #expect(plan.rows.first { $0.id == "romo" }?.night.score.value == 47)
        for row in plan.rows {
            for other in (-2...2).map({ planner.night(row.park, on: row.park.date(row.night.id, addingDays: $0), now: now) }) where other.score.value > row.night.score.value {
                guard let there = SkyAlmanac().showers([shower], for: row.park, sky: other.sky, bortle: row.park.bortleEstimate).first, there.hourlyRate >= WhatsUp.showerRow else { continue }
                #expect(WhatsUp.rateText(there.hourlyRate) != row.rate || (other.score.cloudUsed ?? 0) > (row.night.score.cloudUsed ?? 0), "\(row.id) \(day(row))")
            }
        }
    }
    /// The rate knows no clouds, so it is weighed by the clear sky left: 90 an hour behind 36% cloud is 57, under a clear night's 63.
    @Test func aCloudierPeakIsNoGain() throws {
        let jotr = try park("jotr"), first = try night(jotr, "2027-08-11", score: 80)
        #expect(day(try perseids(try three(first, try night(jotr, "2027-08-12", score: 72, cloud: 36)))) == "2027-08-11")
        #expect(day(try perseids(try three(first, try night(jotr, "2027-08-12", score: 74, cloud: 20)))) == "2027-08-12")
        // An equal score does not hide it: a peak as high but far cloudier loses too.
        #expect(day(try perseids(try three(first, try night(jotr, "2027-08-12", score: 80, cloud: 60)))) == "2027-08-11")
    }
    /// The same through real forecasts and the clouds cap, 0.9 of a point for each percent: from 70 to 81% the clear sky left falls by a
    /// third and the peak's half as many meteors again are lost; from 45 to 55% they are not.
    @Test func underTheCloudsCapTheClearSkyDecides() throws {
        for (beside, atPeak, expected) in [(70.0, 81.0, "2027-08-11"), (45, 55, "2027-08-12")] {
            let made = try forecast([beside, atPeak, 100])
            let row = try #require(made.plan.rows.first)
            #expect(made.gap >= 8 && made.gap <= 10 && made.limits == [.clouds, .clouds], "\(made.gap) \(made.limits)")
            #expect(day(row) == expected, "\(beside), \(atPeak)")
        }
    }
    private enum Held { case clouds, smoke, other }
    /// Joshua Tree's Perseids of 2027 under a forecast an hour old: percent of cloud, and aerosol, on the nights of August 11, 12 and 13.
    private func forecast(_ clouds: [Double], aerosol: [Double] = [0, 0, 0]) throws -> (plan: ShowerPlan, gap: Int, limits: [Held]) {
        let jotr = try park("jotr"), now = try date("2027-08-11 12:00", park: jotr)
        let times = (0..<96).map { now.timeIntervalSince1970+Double($0-3)*3600 }
        // Noon to noon, a night each.
        func each(_ values: [Double]) -> [Double] { times.map { values[min(2, max(0, Int(($0-now.timeIntervalSince1970)/86400)))] } }
        let made = now.addingTimeInterval(-3600)
        let planner = NightPlanner(forecasts: ["jotr": Forecast(updated: made, times: times, clouds: each(clouds))],
                                   details: ["jotr": ForecastDetail(air: HourlySeries(updated: made, times: times, values: ["aerosol_optical_depth": each(aerosol)]))])
        let nights = (0...1).map { planner.night(jotr, on: jotr.date(jotr.evening(now), addingDays: $0), now: now) }
        let limits = nights.map { night -> Held in if night.score.isSmokeLimited { .smoke } else if case .clouds = night.score.limit { .clouds } else { .other } }
        return (try #require(planner.nextShower(among: [jotr], now: now, only: "PER")), nights[0].score.value-nights[1].score.value, limits)
    }
    /// Smoke hides meteors too, and the rate does not know it: a peak held down by smoke is not named over a night that is not, unless
    /// both are. Smoke that ties with the clouds cap counts the same.
    @Test func aSmokyPeakIsNotNamedOverAClearerNight() throws {
        // Thick smoke caps a night at 59, and 34% cloud at 69: ten points, and without the smoke's part of the rule the peak would win them.
        for (aerosol, gap, expected) in [([0, 0.6, 0], 10, "2027-08-11"), ([0.6, 0.6, 0], 0, "2027-08-12"), ([0, 0.2, 0], nil, "2027-08-12")] as [([Double], Int?, String)] {
            let made = try forecast([34, 0, 100], aerosol: aerosol)
            try #require((gap == nil || made.gap == gap) && (made.limits[1] == .smoke) == (aerosol[1] >= 0.5), "\(made.gap) \(made.limits)")
            #expect(made.plan.rows.first.map(day) == expected, "\(aerosol)")
        }
        let jotr = try park("jotr"), first = try night(jotr, "2027-08-11", score: 80)
        #expect(day(try perseids(try three(first, try night(jotr, "2027-08-12", score: 74, cloud: 29, limit: .clouds(74), smokeTie: 74)))) == "2027-08-11")
    }
    /// A night whose clouds nobody knows is no answer beside one whose clouds are counted, whatever its score, and nothing says it is better.
    @Test func aNightThatCountsNoCloudsNeverReplacesOneThatDoes() throws {
        let jotr = try park("jotr"), first = try night(jotr, "2027-08-11", score: 60, cloud: 44)
        for score in [55, 60, 95] {
            let row = try perseids(try three(first, try night(jotr, "2027-08-12", score: score, cloud: nil)))
            #expect(day(row) == "2027-08-11" && row.whyThisNight == nil, "\(score)")
        }
        // With no clouds known on any of them, the meteors decide within the ten points.
        let blind = [try night(jotr, "2027-08-11", score: 80, cloud: nil), try night(jotr, "2027-08-12", score: 75, cloud: nil), try night(jotr, "2027-08-13", score: 70, cloud: nil)]
        #expect(day(try perseids(blind)) == "2027-08-12")
    }
    /// The nights in any order, and the places in any order, give one answer.
    @Test func theOrderOfInputNeverChangesTheAnswer() throws {
        let jotr = try park("jotr"), shower = try #require(SkyEvents.shared.meteorShowers.first { $0.code == "PER" })
        for scores in [[80, 72, 75], [80, 70, 80], [70, 70, 70], [60, 66, 74], [80, 69, 71]] {
            for clouds in [[0.0, 0, 0], [10, 35, 0], [50, 50, 50], [100, 100, 100]] {
                let nights = try zip(["2027-08-11", "2027-08-12", "2027-08-13"], zip(scores, clouds)).map { day, made in
                    let night = try night(jotr, day, score: made.0, cloud: made.1)
                    return (night: night, shower: try #require(SkyAlmanac().showers([shower], for: jotr, sky: night.sky, bortle: jotr.bortleEstimate).first))
                }
                let answers = [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]].map { order in ShowerPlanner.choose(order.map { nights[$0] }) }
                #expect(Set(answers.map { $0?.night.id }).count == 1 && Set(answers.map { $0?.higher?.id }).count == 1, "\(scores) \(clouds)")
                // Fully overcast nights leave no meteors to weigh: the best scored stands.
                if clouds == [100, 100, 100] { #expect(answers[0]?.night.id == NightPlanner.best(nights.map(\.night))?.id && answers[0]?.higher == nil) }
            }
        }
        #expect(ShowerPlanner.choose([]) == nil)
        for now in ["2026-12-07T18:00:00Z", "2027-12-07T18:00:00Z"] {
            let there = try plan(TestData.parks.map(\.id), at: try date(now)), back = try plan(TestData.parks.reversed().map(\.id), at: try date(now))
            #expect(there.rows.map { [$0.id, day($0)] } == back.rows.map { [$0.id, day($0)] })
        }
    }
    /// Where points are given up, the one answer says which night scores higher and why this one is named; a list, Siri and the short lines do not.
    @Test func theRowSaysWhyNotTheHigherNight() throws {
        let jotr = try park("jotr"), nights = try three(try night(jotr, "2027-08-11", score: 80), try night(jotr, "2027-08-12", score: 74))
        let row = try perseids(nights), said = "Wed, Aug 11 scores higher, but fewer meteors are expected."
        #expect(day(row) == "2027-08-12" && row.whyThisNight == said)
        #expect(row.spoken(inList: false).contains("Moon down. \(said.dropLast())") && !row.spoken(inList: true).contains("scores higher") && !row.spoken(inList: false).contains(".."))
        #expect(![row.sentence, row.shortSentence, row.meteorLine, row.placeAndScore].contains { $0.contains("scores higher") })
        // On the evening of the 11th that night is tonight.
        #expect(try perseids(nights, at: "2027-08-11 18:00").whyThisNight == "Tonight scores higher, but fewer meteors are expected.")
        // The same score, or the best scored night itself: nothing to explain.
        for (first, peak) in [(74, 74), (70, 74), (90, 74)] {
            let row = try perseids(try three(try night(jotr, "2027-08-11", score: first), try night(jotr, "2027-08-12", score: peak)))
            #expect(row.whyThisNight == nil && !row.spoken(inList: false).contains("scores higher"), "\(first), \(peak)")
        }
    }

    // MARK: The order

    /// Best nights' own order, whatever order the places come in, and the scores `NightPlanner.night` gives:
    /// the rate never ranks a place, and the rules version has not moved.
    @Test func placesRankAsBestNightsRanksThem() throws {
        #expect(ScoreEngine.rulesVersion == 5)
        let now = try date("2027-08-08T20:00:00Z"), planner = NightPlanner(forecasts: [:])
        let all = try #require(planner.nextShower(among: TestData.parks, now: now))
        #expect(all.rows.count+all.misses.count == TestData.parks.count && Set(all.rows.map(\.id)).count == all.rows.count)
        for (a, b) in zip(all.rows, all.rows.dropFirst()) { #expect(NightPlanner.better(a.night, b.night, closures: [:]), "\(a.id) \(b.id)") }
        #expect(all.rows.map(\.shower.hourlyRate) != all.rows.map(\.shower.hourlyRate).sorted(by: >))
        for row in all.rows {
            let same = planner.night(row.park, on: row.night.id, now: now)
            #expect(same.score.value == row.night.score.value && same.score.rawPartsSum == row.night.score.rawPartsSum)
            #expect(row.shower.hourlyRate >= WhatsUp.showerRow && row.shower.radiantAltitude.isFinite)
        }
        #expect(planner.nextShower(among: TestData.parks.reversed(), now: now)?.rows.map(\.id) == all.rows.map(\.id))
        let first = try #require(all.recommended)
        #expect(all.isLed(by: first.night) && !all.isLed(by: all.rows[1].night))
    }
    /// A closure in the last park update costs its place ten points where places are ranked, and nothing on its score.
    @Test func aClosureRanksLowerAndKeepsItsScore() throws {
        let now = try date("2027-08-08T20:00:00Z"), ids = ["bibe", "jotr", "yell", "zion", "grba"]
        let open = try plan(ids, at: now), leader = try #require(open.rows.first)
        let closed = try plan(ids, at: now, closures: [leader.id: "Main road closed"], dangers: [leader.id: "Extreme heat"])
        let row = try #require(closed.row(for: leader.id))
        #expect(closed.rows.first?.id != leader.id && row.night.score.value == leader.night.score.value)
        #expect(row.access(inList: true) == [.closure("Main road closed")])
        #expect(row.spoken(inList: true).contains("Closure alert: Main road closed"))
        #expect(closed.rows.filter(\.lowered).count <= 1)
        #expect((closed.closureNote == nil) == row.lowered && open.closureNote == nil)
        // Alone, it ranks below nothing.
        #expect(try plan([leader.id], at: now, closures: [leader.id: "Main road closed"]).closureNote == nil)
        // A screen that still puts it first says why the shower does not; only that place, and only for its closure.
        #expect(closed.closureReason(leader.park) == "For the shower, \(leader.park.shortName) ranks lower because of its closure.")
        let first = try #require(closed.rows.first)
        #expect(open.closureReason(leader.park) == nil && closed.closureReason(first.park) == nil)
        #expect(open.rows.allSatisfy { open.closureReason($0.park) == nil })
    }
    /// A danger alert stands beside the one answer and stays out of a ranked list, as on every other page.
    @Test func aDangerAlertStandsBesideTheAnswer() throws {
        let plan = try plan(["deva"], at: try date("2027-08-08T20:00:00Z"), dangers: ["deva": "Extreme heat"]), row = try #require(plan.recommended)
        #expect(row.access(inList: false) == [.danger("Extreme heat")] && row.access(inList: true).isEmpty)
        #expect(row.spoken(inList: false).contains("Safety alert: Extreme heat") && !row.spoken(inList: true).contains("Safety alert"))
        #expect(row.access(inList: false, unchecked: "Closures not checked") == [.danger("Extreme heat")])
    }
    /// Petrified Forest and White Sands close to the public every night: after every open place whatever their
    /// score, with no moment to be there, and never recommended, even with nowhere else to name.
    @Test func aParkThatClosesAtNightIsNeverTheAnswer() throws {
        let now = try date("2027-08-08T20:00:00Z")
        let mixed = try plan(["pefo", "whsa", "cuva", "jotr"], at: now)
        #expect(mixed.rows.suffix(2).allSatisfy { $0.park.closesAtNight } && !mixed.rows.dropLast(2).contains { $0.park.closesAtNight })
        #expect(NightPlanner.partedAtNight(mixed.rows, park: \.park).last.count == 2)
        #expect(mixed.recommended?.park.closesAtNight == false)
        let shut = try plan(["whsa", "pefo"], at: now), row = try #require(shut.rows.first)
        #expect(shut.state == .places && shut.recommended == nil && !shut.isLed(by: row.night))
        #expect(row.best == nil && row.bestMoment() == nil && row.shower.best != nil)
        #expect(row.spoken(inList: true).contains("Park closes at night.") && !row.spoken(inList: true).contains("Best "))
        #expect(!shut.answer(voiceOnly: false).contains("Best "))
        // Nor is it the place a weak shower is best from.
        let lyrids = try plan(["whsa", "jotr"], at: try date("2027-04-18T20:00:00Z"))
        #expect(lyrids.misses.map(\.id) == ["jotr", "whsa"])
    }

    // MARK: Words

    /// The row for the ear: place and night, score and band, rate with its unit, the moment, what the clouds rest on, then
    /// getting in. Two numbers are never read one after the other.
    @Test func theSpokenRowSaysEverythingOnce() throws {
        let now = try date("2027-08-08T20:00:00Z")
        let perseids = try plan(["jotr", "dena"], at: now, closures: ["jotr": "Keys View Road closed"]), row = try #require(perseids.rows.first)
        let score = "\(row.night.score.value), \(row.night.score.band.label)", (low, high) = WhatsUp.rateRange(row.shower.hourlyRate)
        #expect(row.spoken(inList: true, device: row.park.timeZone)
            == "Joshua Tree, \(row.park.dayLabel(row.night.id)). Darkness score \(score). From \(low) to \(high) meteors an hour. Best before dawn, Moon down. Cloud forecast unavailable. Closure alert: Keys View Road closed.")
        // Past the forecast it is the usual clouds, and said so.
        let far = try #require(try plan(["jotr"], at: now, only: "GEM").rows.first)
        let farSpoken = far.spoken(inList: true)
        #expect(far.night.basis == .usual && farSpoken.hasSuffix(". No cloud forecast yet"))
        // A forecast made now covers Tonight: nothing is said about the clouds, as in every list.
        let start = (now.timeIntervalSince1970/3600).rounded(.down)*3600
        let clear = Forecast(updated: now, times: (0..<120).map { start+Double($0)*3600 }, clouds: Array(repeating: 0, count: 120))
        let sure = try #require(NightPlanner(forecasts: ["jotr": clear]).nextShower(among: [park("jotr")], now: now)?.rows.first)
        #expect(sure.night.basis == .forecast || sure.night.basis.isEarlyLook)
        #expect(!sure.spoken(inList: true).contains("cloud forecast") && !sure.spoken(inList: true).contains("Cloud forecast"))
    }
    /// The place's clock, and whose it is where the device keeps another. "Before dawn" names no time and takes no zone.
    @Test func theBestMomentNamesItsZone() throws {
        let row = try #require(try plan(["bibe"], at: date("2026-12-14 17:00", park: park("bibe"))).rows.first)
        let here = try #require(row.bestMoment(device: row.park.timeZone)), away = try #require(row.bestMoment(device: TimeZone(identifier: "America/New_York") ?? .gmt))
        #expect(here.hasPrefix("Best around ") && here.hasSuffix("Moon down.") && away == here+" Times in Central Time.")
        #expect(row.bestMoment(clock: { _ in "2 o'clock there" }) == "Best around 2 o'clock there, Moon down.")
        // The moment itself: 2 a.m. on the 10-minute grid of the check, within half an hour.
        let best = try #require(row.best), two = try date("2026-12-15 02:00", park: row.park)
        #expect(abs(best.timeIntervalSince(two)) <= 1800)
        let dawn = try #require(try plan(["jotr"], at: date("2027-08-08T20:00:00Z")).rows.first)
        #expect(dawn.bestMoment(device: .gmt) == "Best before dawn, Moon down.")
    }
    /// The compact pieces and the lines that stand alone, on the peak's night and beside it.
    @Test func theShortLinesSayThePlaceAndTheNight() throws {
        // 112 an hour by the check, so 56 to 112 before rounding to tens.
        let row = try #require(try plan(["acad"], at: date("2026-12-13 17:00", park: park("acad"))).rows.first)
        #expect(row.shower.isPeakNight && row.isTonight && row.sentence == "Geminids peak tonight: 60–110 an hour at Acadia")
        #expect(row.shortSentence == "Geminids tonight at Acadia" && row.placeAndScore == "Acadia, \(row.night.score.value)")
        #expect(row.meteorLine == "Geminids, peak tonight: 60–110 an hour" && row.earnsReminder && row.spokenRate == "from 60 to 110 meteors an hour")
        let events = WhatsUp.Events(park: row.park, sky: row.night.sky)
        #expect(events.reminderShower == row.shower)
        let after = try #require(try plan(["bibe"], at: date("2026-12-14 17:00", park: park("bibe"))).rows.first)
        #expect(after.placeAndScore == "Big Bend, \(after.night.score.value) tonight" && !after.earnsReminder)
        #expect(ShowerPlan.title == "Next meteor shower" && ShowerPlan.amongSaved == "Among your saved places")
        #expect(ShowerPlan.spokenRate(120) == "from 60 to 120 meteors an hour" && ShowerPlan.spokenRate(1) == "about 1 an hour" && ShowerPlan.spokenRate(0) == "fewer than 1 an hour")
    }
    /// Siri with no screen: the place, the night and the rate, then the score with what it rests on; with one, the moment too.
    @Test func siriNamesOnePlaceAndOneNight() throws {
        let plan = try plan(["bibe", "dena"], at: date("2026-12-13 17:00", park: park("bibe"))), row = try #require(plan.rows.first)
        let voice = plan.answer(voiceOnly: true)
        #expect(voice.hasPrefix("Geminids ") && voice.contains(": \(row.spokenRate) at \(row.park.shortName). Darkness score \(row.night.score.value), \(row.night.bandWithBasis)."))
        #expect(!voice.contains("Best "))
        let full = plan.answer(voiceOnly: false, device: row.park.timeZone)
        #expect(full.contains("Best around ") && full.contains(row.night.cloudSentence()) && !voice.contains("!") && !full.contains(".."))
        // No place asked about: the shower and its date alone, dated in the device's own zone.
        let none = try #require(ShowerPlanner.plan([], at: date("2026-12-13T12:00:00Z"), zone: TimeZone(identifier: "Europe/Madrid") ?? .gmt) { NightPlanner(forecasts: [:]).night($0, on: $1, now: .now) })
        #expect(none.state == .nowhere && none.message() == "Geminids peak on Mon, Dec 14.")
    }

    // MARK: Cost

    /// What one answer costs for all 63 parks, printed when benchmarks are asked for (`TEST_RUNNER_NYX_BENCH=1`).
    @Test(.enabled(if: Bench.enabled)) func costForEveryPark() throws {
        let planner = NightPlanner(forecasts: [:]), now = try date("2027-08-08T20:00:00Z"), quiet = try date("2027-02-10T12:00:00Z")
        _ = planner.nextShower(among: TestData.parks, now: now)
        func milliseconds(_ body: () -> Void) -> Double {
            let clock = ContinuousClock(), runs = (0..<5).map { _ in clock.measure(body) }.sorted()
            return Double(runs[2].components.attoseconds)/1e15+Double(runs[2].components.seconds)*1000
        }
        let all = milliseconds { _ = planner.nextShower(among: TestData.parks, now: now) }
        let five = milliseconds { _ = planner.nextShower(among: Array(TestData.parks.prefix(5)), now: now) }
        let none = milliseconds { _ = planner.nextShower(among: TestData.parks, now: quiet) }
        var kept: [String: Night] = [:]
        _ = ShowerPlanner.plan(TestData.parks, at: now) { let night = planner.night($0, on: $1, now: now); kept[$0.id+$0.isoDay($1)] = night; return night }
        let cached = milliseconds { _ = ShowerPlanner.plan(TestData.parks, at: now) { kept[$0.id+$0.isoDay($1)] ?? planner.night($0, on: $1, now: now) } }
        print("SHOWER COST ms: 63 parks \(all), nights in hand \(cached), 5 places \(five), quiet \(none)")
    }
}
