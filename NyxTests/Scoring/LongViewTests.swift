import Foundation
import Testing
@testable import Nyx

/// The long view: weekends around new moons, the Milky Way's season, and the calendar file.
@Suite struct LongViewTests {
    let engine = AstronomyEngine()
    let start = Date(timeIntervalSince1970: 1_792_663_200) // 2026-10-22, 10:00 UTC
    func night(_ park: Park, _ evening: Date, score: Int) -> Night {
        Night(park: park, sky: engine.conditions(for: park, on: evening), score: DarknessScore(value: score, moonPoints: 30, cloudPoints: 20, bortlePoints: 16, lengthPoints: 10, basis: .usual), cloudCover: nil, forecastUpdated: nil)
    }

    @Test func sixNewMoonsAMonthApart() {
        let moons = DarkWeekends.newMoons(after: start)
        #expect(moons.count == 6)
        #expect(moons.first.map { $0 > start } == true)
        for (a, b) in zip(moons, moons.dropFirst()) {
            let days = b.timeIntervalSince(a)/86400
            #expect(days > 29 && days < 30.1)
        }
        // Each one is a new moon: almost none of the disc lit.
        #expect(moons.allSatisfy { engine.moonPhase(at: $0).illumination < 0.01 })
    }
    @Test func weekendsAreFridaysNearTheNewMoon() throws {
        let jotr = try park("jotr"), moon = try #require(DarkWeekends.newMoons(after: start, count: 1).first)
        var satSun = Calendar(identifier: .gregorian); satSun.locale = Locale(identifier: "en_US")
        let fridays = DarkWeekends.firstNights(around: moon, park: jotr, calendar: satSun)
        #expect(!fridays.isEmpty)
        #expect(fridays.allSatisfy { jotr.calendar.component(.weekday, from: $0) == 6 })
        #expect(fridays.allSatisfy { abs($0.timeIntervalSince(jotr.evening(moon))) <= Double(DarkWeekends.reach)*86400+3600 })
    }
    @Test func weekendsFollowTheRegionsDaysOff() throws {
        // Where the weekend is Friday and Saturday, its nights are Thursday and Friday.
        let jotr = try park("jotr"), moon = try #require(DarkWeekends.newMoons(after: start, count: 1).first)
        var friSat = Calendar(identifier: .gregorian); friSat.locale = Locale(identifier: "he_IL")
        let thursdays = DarkWeekends.firstNights(around: moon, park: jotr, calendar: friSat)
        #expect(!thursdays.isEmpty)
        #expect(thursdays.allSatisfy { jotr.calendar.component(.weekday, from: $0) == 5 })
    }
    @Test func planPicksTheBestWeekendAndSkipsPastOnes() throws {
        let jotr = try park("jotr"), moons = DarkWeekends.newMoons(after: start, count: 2)
        var satSun = Calendar(identifier: .gregorian); satSun.locale = Locale(identifier: "en_US")
        // Scores rise through the days, so the later weekend near a moon wins when there are two.
        let first = jotr.evening(start)
        let score = { (evening: Date) in 50+Int((evening.timeIntervalSince(first)/86400).rounded()) % 40 }
        let plan = DarkWeekends.plan(park: jotr, newMoons: moons, tonight: first, closure: nil, calendar: satSun) { night(jotr, $0, score: score($0)) }
        #expect(plan.count == moons.count)
        for weekend in plan {
            #expect(jotr.calendar.component(.weekday, from: weekend.firstNight.id) == 6)
            #expect(weekend.secondNight.id == jotr.date(weekend.firstNight.id, addingDays: 1))
            #expect(weekend.firstNight.id >= first)
            // The weekend whose better night scores highest of those around its new moon.
            let rivals = DarkWeekends.firstNights(around: weekend.newMoon, park: jotr, calendar: satSun).filter { $0 >= first }
            #expect(weekend.best.score.value == rivals.map { max(score($0), score(jotr.date($0, addingDays: 1))) }.max())
        }
        #expect(DarkWeekends.spoken(plan[0]).contains("New moon"))
    }
    /// Haleakalā past its summit forecast counts no clouds: the header says so from every row, never
    /// that the place has no usual clouds, and such a row names its basis.
    @Test func headerAndRowsSayWhenNoCloudsCount() throws {
        let hale = try park("hale"), jotr = try park("jotr"), moon = start
        func weekend(_ park: Park, clouds: Bool) -> DarkWeekends.Weekend {
            let first = park.evening(start), second = park.date(first, addingDays: 1)
            func bare(_ evening: Date) -> Night {
                Night(park: park, sky: engine.conditions(for: park, on: evening), score: DarknessScore(value: 96, moonPoints: 40, cloudPoints: nil, bortlePoints: 20, lengthPoints: 15, basis: .usual), cloudCover: nil, forecastUpdated: nil)
            }
            return clouds ? .init(newMoon: moon, firstNight: night(park, first, score: 80), secondNight: night(park, second, score: 82))
                : .init(newMoon: moon, firstNight: bare(first), secondNight: bare(second))
        }
        let usual = DarkWeekends.header([weekend(hale, clouds: true)])
        #expect(usual.contains("scores rest on the usual clouds;"))
        #expect(DarkWeekends.header([]) == usual)
        let summit = DarkWeekends.header([weekend(hale, clouds: false), weekend(hale, clouds: false)])
        #expect(summit.contains("the usual clouds cannot be used here") && !summit.contains("no usual clouds"))
        let mixed = DarkWeekends.header([weekend(hale, clouds: true), weekend(hale, clouds: false)])
        #expect(mixed.contains("or on the Moon and darkness only where those cannot be used"))
        // A place with no usual clouds at all keeps its own words.
        #expect(DarkWeekends.header([weekend(jotr, clouds: false)]).contains("this place has no usual clouds"))
        // Rows: the usual clouds go unsaid (the header says them), a night that counts none says so.
        #expect(DarkWeekends.rowLabels(weekend(hale, clouds: true)).isEmpty)
        #expect(DarkWeekends.rowLabels(weekend(hale, clouds: false)) == ["Moon and darkness only"])
        #expect(DarkWeekends.spoken(weekend(hale, clouds: false)).contains("Moon and darkness only."))
    }
    @Test func milkyWaySeasonByLatitude() throws {
        let jotr = try park("jotr")
        // In late October the core still clears an hour of true darkness at Joshua Tree, not for long.
        let autumn = try #require(CoreSeason.find(park: jotr, from: start))
        #expect(autumn.start <= autumn.end)
        #expect(autumn.sentence(jotr).hasPrefix("Milky Way season at \(jotr.shortName)"))
        // From December the next season lies ahead and opens in late winter.
        let winter = try #require(CoreSeason.find(park: jotr, from: Date(timeIntervalSince1970: 1_796_083_200))) // 2026-12-01
        #expect(!winter.now)
        let month = jotr.calendar.component(.month, from: winter.start)
        #expect((1...4).contains(month))
        #expect(winter.sentence(jotr).contains("opens about"))
        // Far north, the core never stands an hour in true darkness.
        #expect(CoreSeason.find(park: try park("gaar"), from: start) == nil)
    }
    /// Write-only access cannot see the calendar, so the nights added are kept here and never added twice.
    @MainActor @Test func calendarLedgerSkipsNightsAlreadyAdded() throws {
        let jotr = try park("jotr"), defaults = isolatedDefaults()
        let nights = [night(jotr, jotr.evening(start), score: 80), night(jotr, jotr.date(jotr.evening(start), addingDays: 1), score: 82)]
        #expect(CalendarWriter.fresh(nights, defaults: defaults).count == 2)
        defaults.set([CalendarWriter.id(nights[0])], forKey: CalendarWriter.key)
        #expect(CalendarWriter.fresh(nights, defaults: defaults).map(\.id) == [nights[1].id])
        #expect(CalendarWriter.id(nights[0]) == "jotr-\(jotr.isoDay(nights[0].id))")
    }
    @Test func calendarFileIsValidICalendar() throws {
        let jotr = try park("jotr")
        let nights = [night(jotr, jotr.evening(start), score: 80), night(jotr, jotr.date(jotr.evening(start), addingDays: 1), score: 82)]
        let text = DarkNightsCalendar(park: jotr, nights: nights).text(now: start)
        #expect(text.hasPrefix("BEGIN:VCALENDAR\r\nVERSION:2.0\r\n"))
        #expect(text.hasSuffix("END:VCALENDAR\r\n"))
        #expect(text.components(separatedBy: "BEGIN:VEVENT").count == 3)
        #expect(text.contains("DTSTAMP:20261022T100000Z"))
        #expect(text.contains("UID:nyx-jotr-"))
        // No physical line longer than 75 bytes.
        #expect(text.components(separatedBy: "\r\n").allSatisfy { $0.utf8.count <= 75 })
        // A danger alert is in every night's notes where no closure stands (unfolded: lines break at 75 bytes).
        func unfolded(_ closure: String?, _ danger: String?) -> String { DarkNightsCalendar(park: jotr, nights: nights, closure: closure, danger: danger).text(now: start).replacingOccurrences(of: "\r\n ", with: "") }
        #expect(unfolded(nil, "Extreme heat").components(separatedBy: "The last park update listed a safety alert: Extreme heat").count == 3)
        #expect(unfolded("Keys View Road closed", "Extreme heat") == unfolded("Keys View Road closed", nil))
        #expect(DarkNightsCalendar.escape("a, b; c\nd\\") == "a\\, b\\; c\\nd\\\\")
    }
    /// A row whose better night has no true darkness says so first (its score is capped below 40 for
    /// it), on screen and to VoiceOver; a row with true darkness never does.
    @Test func aWeekendWithoutTrueDarknessSaysSo() throws {
        let gaar = try park("gaar"), jotr = try park("jotr")
        let june = TripDay(year: 2027, month: 6, day: 4).evening(in: gaar)
        let summer = DarkWeekends.Weekend(newMoon: june, firstNight: night(gaar, june, score: 30), secondNight: night(gaar, gaar.date(june, addingDays: 1), score: 31))
        try #require(summer.best.sky.darkHours == 0)
        #expect(DarkWeekends.rowLabels(summer).first == "No true darkness")
        #expect(DarkWeekends.spoken(summer).contains("No true darkness."))
        let october = jotr.evening(start)
        let dark = DarkWeekends.Weekend(newMoon: october, firstNight: night(jotr, october, score: 80), secondNight: night(jotr, jotr.date(october, addingDays: 1), score: 82))
        try #require(dark.best.sky.darkHours > 0)
        #expect(!DarkWeekends.rowLabels(dark).contains("No true darkness") && !DarkWeekends.spoken(dark).contains("No true darkness"))
    }
}
