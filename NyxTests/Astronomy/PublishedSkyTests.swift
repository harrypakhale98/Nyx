import Foundation
import Testing
@testable import Nyx

/// Shower peaks and new Moons against what their publishers print: the International Meteor
/// Organization's 2027 Meteor Shower Calendar (IMO, edited by Jürgen Rendtel; read from the calendar
/// itself, not from Nyx's table) and the U.S. Naval Observatory's closest phases in
/// `usno-reference.json`. Each fixture is the published value, typed here from its source.
struct PublishedSkyTests {
    let almanac = SkyAlmanac()
    let showers = SkyEvents.shared.meteorShowers
    func shower(_ code: String) throws -> SkyAlmanac.MeteorShower { try #require(showers.first { $0.code == code }, "\(code)") }
    func sky(_ park: Park, _ iso: String) throws -> SkyConditions {
        AstronomyEngine().conditions(for: park, on: try #require(TripDay(iso: iso)).evening(in: park))
    }
    func night(_ code: String, _ park: Park, _ iso: String) throws -> SkyAlmanac.ShowerNight {
        try #require(almanac.showers([try shower(code)], for: park, sky: try sky(park, iso), bortle: park.bortleEstimate).first, "\(code) \(park.id) \(iso)")
    }

    // MARK: 2027 peaks

    /// The seven 2027 peaks the IMO gives to the hour or better: the table holds them and the engine
    /// uses them, near the peak and up to six months either side of it. The Perseids' "August 13, 08h
    /// to 10h UT" is kept as its middle.
    @Test func timedPeaksOf2027AreTheIMOCalendars() throws {
        let published = [("QUA", "2027-01-04T03:25:00Z"), ("LYR", "2027-04-23T01:40:00Z"), ("PER", "2027-08-13T09:00:00Z"),
                         ("DRA", "2027-10-09T07:00:00Z"), ("LEO", "2027-11-18T06:00:00Z"), ("GEM", "2027-12-14T20:00:00Z"),
                         ("URS", "2027-12-23T04:00:00Z")]
        for (code, text) in published {
            let peak = try date(text), entry = try shower(code)
            #expect(entry.publishedPeaks?[2027] == peak, "\(code)")
            for days in [-150.0, -3, 0, 3, 150] {
                #expect(almanac.peakDate(of: entry, near: peak.addingTimeInterval(days*86400)) == peak, "\(code) \(days) days from the peak")
            }
        }
    }
    /// Six 2027 maxima the IMO's Table 5 gives as a date only. The table keeps only the date, never a
    /// made-up midnight, so the engine times the peak from the Sun's longitude, and that time falls on
    /// the published day (UT).
    @Test func dateOnlyPeaksOf2027FallOnTheirPublishedDays() throws {
        let published = [("ETA", "2027-05-06"), ("SDA", "2027-07-31"), ("CAP", "2027-07-31"), ("ORI", "2027-10-22"),
                         ("STA", "2027-11-06"), ("NTA", "2027-11-13")]
        for (code, day) in published {
            let entry = try shower(code)
            #expect(entry.peaks?["2027"] == day && entry.publishedPeaks?[2027] == nil, "\(code) keeps the date alone")
            let start = try date(day+"T00:00:00Z")
            let peak = try #require(almanac.peakDate(of: entry, near: start.addingTimeInterval(43200)), "\(code)")
            #expect(peak >= start && peak < start.addingTimeInterval(86400), "\(code): \(peak) is not on \(day)")
            #expect(abs(almanac.solarLongitudeJ2000(at: peak)-entry.peakSolarLongitude) < 0.001, "\(code)")
        }
    }

    // MARK: Across the new year and the noon boundary

    /// The Quadrantids are active from December 28 to January 12. In late December 2026 the peak is
    /// the 2027 one a few nights ahead, never the 2026 one a year back; in late December 2027, with no
    /// 2028 peak published yet, it is computed from the Sun's longitude for January 2028, never the
    /// 2027 one a year back.
    @Test func quadrantidsAcrossTheNewYear() throws {
        let jotr = try park("jotr"), published = try date("2027-01-04T03:25:00Z")
        let december = try night("QUA", jotr, "2026-12-30")
        #expect(december.peak == published && !december.isPeakNight)
        let thirtieth = try sky(jotr, "2026-12-30")
        #expect(WhatsUp.peakNote(december, park: jotr, sky: thirtieth, isTonight: true) == "peak in 4 nights")
        // 03:25 UT on January 4 is 7:25 PM on January 3 at Joshua Tree: that evening's night.
        let third = try night("QUA", jotr, "2027-01-03"), tenth = try night("QUA", jotr, "2027-01-10")
        #expect(third.isPeakNight && tenth.peak == published)
        let next = try night("QUA", jotr, "2027-12-30")
        let january2028 = try date("2028-01-04T00:00:00Z")
        #expect(next.peak >= january2028 && next.peak < january2028.addingTimeInterval(86400), "\(next.peak)")
        #expect(abs(almanac.solarLongitudeJ2000(at: next.peak)-283.15) < 0.001)
    }
    /// A night runs from local noon to the next local noon, and a peak exactly at noon opens the
    /// night that begins then. The 2027 Geminid peak, 20:00 UT on December 14, is noon at Joshua
    /// Tree: the peak night there is December 14, and the night before says "peak tomorrow night".
    /// In Hawaiʻi and Alaska it falls in the morning (10 AM, 11 AM), so their peak night is December 13.
    @Test func geminidPeakAtLocalNoonOpensTheComingNight() throws {
        let jotr = try park("jotr"), hale = try park("hale"), dena = try park("dena")
        let peak = try date("2027-12-14T20:00:00Z")
        let opening = try sky(jotr, "2027-12-14"), eve = try sky(jotr, "2027-12-13")
        #expect(opening.evening == peak)
        let on = try night("GEM", jotr, "2027-12-14"), before = try night("GEM", jotr, "2027-12-13")
        #expect(on.isPeakNight && !before.isPeakNight)
        #expect(WhatsUp.peakNote(before, park: jotr, sky: eve, isTonight: true) == "peak tomorrow night")
        #expect(WhatsUp.peakNote(on, park: jotr, sky: opening, isTonight: true) == "peak tonight")
        for west in [hale, dena] {
            let morning = try night("GEM", west, "2027-12-13"), after = try night("GEM", west, "2027-12-14")
            #expect(morning.isPeakNight && !after.isPeakNight, "\(west.id)")
        }
    }

    // MARK: Each year's published rate

    /// The IMO gives the Perseids 100 an hour in its 2026 calendar and 110 in its 2027 calendar: a
    /// night reads its own year's figure, in the hourly guide and in the sentence that cites it.
    @Test func eachReturnReadsItsOwnYearsRate() throws {
        let jotr = try park("jotr")
        let perseids = try shower("PER")
        #expect(perseids.zhrByYear?["2026"] == 100 && perseids.zhrByYear?["2027"] == 110 && perseids.zhr == 110)
        let then = try night("PER", jotr, "2026-08-12"), next = try night("PER", jotr, "2027-08-12")
        #expect(then.zhr == 100 && next.zhr == 110)
        let said = WhatsUp.showerItem(then, park: jotr, sky: try sky(jotr, "2026-08-12"), isTonight: false)
        #expect(said.footnote?.contains("100 an hour") == true && said.spoken.contains("100 an hour"))
        let saidNext = WhatsUp.showerItem(next, park: jotr, sky: try sky(jotr, "2027-08-12"), isTonight: false)
        #expect(saidNext.footnote?.contains("110 an hour") == true)
    }
    /// A return is the year its peak falls in (UT): a late-December night of the Quadrantids reads the
    /// next year's rate, and a year no calendar has given yet reads the newest.
    @Test func rateYearIsThePeaksYear() throws {
        let jotr = try park("jotr")
        var quadrantids = try shower("QUA")
        quadrantids.zhrByYear = ["2026": 40, "2027": 120]
        func rate(_ iso: String) throws -> Double {
            let nights = almanac.showers([quadrantids], for: jotr, sky: try sky(jotr, iso), bortle: jotr.bortleEstimate)
            return try #require(nights.first, "\(iso)").zhr
        }
        let early = try rate("2026-01-02"), late = try rate("2026-12-30"), computed = try rate("2027-12-30")
        #expect(early == 40 && late == 120 && computed == quadrantids.zhr)
        let peak = try date("2027-01-04T03:25:00Z"), lastMinute = try date("2026-12-31T23:59:00Z")
        #expect(SkyAlmanac.year(of: peak) == 2027 && SkyAlmanac.year(of: lastMinute) == 2026)
    }
    /// Reading each year's rate moves no threshold for the bundled table: a shower notable (15) or
    /// major (50) in one year is so in the other. No score reads a shower.
    @Test func yearlyRatesMoveNoThreshold() throws {
        for entry in showers {
            for year in [2026, 2027] {
                let rate = entry.zhr(in: year)
                #expect((rate >= 15) == (entry.zhr >= 15) && (rate >= 50) == (entry.zhr >= 50), "\(entry.code) \(year)")
            }
        }
    }

    // MARK: New Moons against USNO

    /// Every closest phase in `usno-reference.json` (three new Moons of 2026, from three parks each,
    /// on each park's zone) against `NightPlanner.newMoon`, which reads the usual clouds and names the
    /// darkest stretch. USNO gives the minute; the truncated Meeus series lands within 6.2 minutes
    /// (measured 2026-12-15: 1.8, 1.7 and 6.2 minutes), so the gate is 10 minutes. The phase the app
    /// shows at USNO's instant is 0% lit.
    @Test func newMoonsAgainstUSNO() throws {
        struct Reference: Decodable {
            struct Body: Decodable { struct Properties: Decodable { struct Info: Decodable {
                struct Phase: Decodable { let year: Int; let month: Int; let day: Int; let phase: String; let time: String }
                let closestphase: Phase
            }; let data: Info }; let properties: Properties }
            let park: String; let tz: Int; let reference: Body
        }
        let url = try #require(Bundle(for: BundleAnchor.self).url(forResource: "usno-reference", withExtension: "json"))
        let cases = try JSONDecoder().decode([Reference].self, from: Data(contentsOf: url))
        #expect(cases.count == 9)
        var instants: Set<Date> = []
        for item in cases {
            let phase = item.reference.properties.data.closestphase
            #expect(phase.phase == "New Moon", "\(item.park)")
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = try #require(TimeZone(secondsFromGMT: item.tz*3600))
            let clock = phase.time.split(separator: ":").compactMap { Int($0) }
            let usno = try #require(calendar.date(from: DateComponents(year: phase.year, month: phase.month, day: phase.day, hour: clock.first, minute: clock.last)))
            instants.insert(usno)
            let computed = NightPlanner.newMoon(nearest: usno)
            #expect(abs(computed.timeIntervalSince(usno)) < 600, "\(item.park) \(usno): \(computed)")
            #expect(AstronomyEngine().moonPhase(at: usno).percentLit == 0, "\(item.park)")
        }
        #expect(instants.count == 3)
    }
}
