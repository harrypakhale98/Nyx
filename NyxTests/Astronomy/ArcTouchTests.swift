import Foundation
import Testing
@testable import Nyx

/// Feel the night under your finger (`ArcTouch`), and the drawn marks that follow Bold Text and
/// Increase Contrast. Real computed nights throughout.
@MainActor @Suite struct ArcTouchTests {
    let engine = AstronomyEngine()
    func night(_ park: Park, _ day: String) throws -> Night {
        let sky = engine.conditions(for: park, on: park.evening(try #require(try? Date(day+"T20:00:00Z", strategy: .iso8601))))
        return Night(park: park, sky: sky, score: ScoreEngine().score(sky: sky, bortle: park.bortleEstimate, cloudCover: nil), cloudCover: nil, forecastUpdated: nil)
    }
    /// The night's nights, one per evening, `days` from `start`.
    func nights(_ park: Park, from start: String, days: Int) throws -> [Night] {
        let first = try #require(try? Date(start+"T20:00:00Z", strategy: .iso8601))
        return (0..<days).map { day in
            let sky = engine.conditions(for: park, on: park.evening(first.addingTimeInterval(Double(day)*86_400)))
            return Night(park: park, sky: sky, score: ScoreEngine().score(sky: sky, bortle: park.bortleEstimate, cloudCover: nil), cloudCover: nil, forecastUpdated: nil)
        }
    }

    /// Denali at the solstice: the finger never meets true darkness, never clicks for it, and every
    /// resting line says why, in the arc's own sentence.
    @Test func denaliInJuneHasNoTrueDarknessCrossing() throws {
        let dena = try park("dena"), june = try night(dena, "2026-06-21")
        #expect(june.sky.darkHours == 0)
        let columns = ArcTouch.columns(night: june, window: ArcTouch.window(june))
        #expect(columns.count == ArcTouch.columnCount)
        #expect(!columns.contains { $0.sky == .darkness })
        #expect(!columns.flatMap(\.crossings).contains { $0.firm })
        #expect(ArcTouch.crossed(columns, from: 0, to: columns.count-1).allSatisfy { !$0.firm })
        for x in stride(from: 0.0, through: 390, by: 39) {
            let sample = ArcTouch.sample(x: x, width: 390, columns: columns, night: june)
            #expect(sample.spoken.hasSuffix("No true darkness tonight at this latitude."))
            #expect(sample.crossing?.firm != true)
        }
        // Another night than tonight names it as such, as the arc does.
        let later = ArcTouch.sample(x: 195, width: 390, columns: columns, night: june, tonight: false)
        #expect(later.spoken.hasSuffix("No true darkness on this night at this latitude."))
    }

    /// The arc's key names the Milky Way core only on a night whose picture draws it: up all July night at
    /// Joshua Tree, gone with the Sun in late December, and never up in Denali's winter.
    @Test func theKeyNamesTheCoreOnlyWhereItIsDrawn() throws {
        let jotr = try park("jotr")
        #expect(SkyArc.drawsCore(try night(jotr, "2026-07-14")))
        #expect(!SkyArc.drawsCore(try night(jotr, "2026-12-20")))
        // It clears the horizon just before sunrise, for less than two of the picture's steps: no line, no key.
        for day in ["2026-12-25", "2026-12-26", "2026-12-27"] { #expect(!SkyArc.drawsCore(try night(jotr, day))) }
        #expect(!SkyArc.drawsCore(try night(try park("dena"), "2026-12-20")))
    }

    /// A Moon rising inside true darkness ticks in the column the arc draws it in, and the sky's
    /// words change from "Moon down" to "Moon up" across it, in park time.
    @Test func moonriseInsideTheWindowCrossesAtItsColumn() throws {
        let jotr = try park("jotr")
        let night = try #require(try nights(jotr, from: "2026-10-01", days: 30).first { night in
            guard let rise = night.sky.moonrise, let start = night.sky.darkStart, let end = night.sky.darkEnd else { return false }
            return rise > start.addingTimeInterval(3600) && rise < end.addingTimeInterval(-3600)
        })
        let window = ArcTouch.window(night), rise = try #require(night.sky.moonrise)
        let expected = Int(rise.timeIntervalSince(window.start)/window.end.timeIntervalSince(window.start)*Double(ArcTouch.columnCount))
        let columns = ArcTouch.columns(night: night, window: window)
        #expect(columns[expected].crossings.contains(.moonrise))
        #expect(columns.indices.filter { columns[$0].crossings.contains(.moonrise) } == [expected])
        let width = 384.0, x = (Double(expected)+0.5)*width/Double(ArcTouch.columnCount)
        let sample = ArcTouch.sample(x: x, width: width, night: night, window: window)
        #expect(sample.column == expected && sample.crossing == .moonrise)
        #expect(!ArcTouch.Milestone.moonrise.firm && ArcTouch.Milestone.darknessBegins.firm)
        // Before and after: the same true darkness, the Moon down then up.
        let before = columns[expected-3], after = columns[expected+3]
        #expect(before.sky == .darkness && !before.moonUp && after.sky == .darkness && after.moonUp)
        let spoken = ArcTouch.spoken(before, night: night)
        #expect(spoken.hasSuffix(". True darkness. Moon down."))
        #expect(ArcTouch.spoken(after, night: night).hasSuffix(". True darkness. Moon up."))
        // Park-local, to five minutes.
        let rounded = Date(timeIntervalSince1970: (before.date.timeIntervalSince1970/300).rounded()*300)
        #expect(spoken.hasPrefix(jotr.time(rounded)+"."))
        // A quick slide across the whole arc still meets each moment once, in order.
        let crossed = ArcTouch.crossed(columns, from: 0, to: columns.count-1)
        #expect(crossed.filter { $0 == .moonrise }.count == 1)
        #expect(crossed.contains(.darknessBegins) && crossed.contains(.darknessEnds))
        let begins = try #require(crossed.firstIndex(of: .darknessBegins)), ends = try #require(crossed.firstIndex(of: .darknessEnds)), risen = try #require(crossed.firstIndex(of: .moonrise))
        #expect(begins < risen && risen < ends)
        #expect(ArcTouch.crossed(columns, from: columns.count-1, to: 0) == crossed.reversed())
    }

    /// Near a new Moon the hum grows steadily through evening twilight into true darkness and
    /// fades steadily through morning twilight, the same strengths Feel tonight plays.
    @Test func strengthIsMonotonicThroughTwilight() throws {
        let jotr = try park("jotr")
        let night = try #require(try nights(jotr, from: "2026-10-01", days: 30).min { $0.sky.moon.illumination < $1.sky.moon.illumination })
        #expect(night.sky.moon.illumination < 0.05)
        let columns = ArcTouch.columns(night: night, window: ArcTouch.window(night))
        let sunset = try #require(columns.firstIndex { $0.sky == .twilight })
        let dark = try #require(columns.firstIndex { $0.sky == .darkness })
        let dawn = try #require(columns.lastIndex { $0.sky == .darkness })
        let sunrise = try #require(columns.lastIndex { $0.sky == .twilight })
        #expect(sunset < dark && dark < dawn && dawn < sunrise)
        let evening = columns[sunset...dark].map(\.strength), morning = columns[dawn...sunrise].map(\.strength)
        #expect(zip(evening, evening.dropFirst()).allSatisfy { $0 <= $1+1e-9 })
        #expect(zip(morning, morning.dropFirst()).allSatisfy { $0+1e-9 >= $1 })
        #expect(evening.first ?? 1 < 0.3 && evening.last ?? 0 > 0.9)
        // The sky's words through the evening: Sun up, twilight, then true darkness.
        #expect(columns[0].sky == .sunUp && ArcTouch.spoken(columns[0], night: night).hasSuffix(". Sun up."))
        #expect(ArcTouch.spoken(columns[sunset], night: night).hasSuffix(". Twilight."))
        // The same strength rule as Feel tonight.
        let mid = columns[(dark+dawn)/2]
        let sun = engine.solarAltitude(at: mid.date, park: jotr), moon = engine.lunarAltitude(at: mid.date, park: jotr)
        #expect(abs(mid.strength - NightTouch.strength(darkness: NightSonification.darkness(sunAltitude: sun), moonlight: night.sky.moon.illumination*min(1, max(0, moon/3)))) < 1e-12)
    }

    /// Bold Text and Increase Contrast make outlines 1.6× heavier; nothing changes otherwise.
    @Test func strokeFollowsBoldTextAndIncreaseContrast() {
        #expect(NyxPalette(nightVision: false, highContrast: false).stroke == 1)
        #expect(NyxPalette(nightVision: true, highContrast: false).stroke == 1)
        #expect(NyxPalette(nightVision: false, highContrast: true).stroke == 1.6)
        #expect(NyxPalette(nightVision: false, highContrast: false, boldText: true).stroke == 1.6)
        #expect(NyxPalette(nightVision: true, highContrast: false, brighterRed: true, boldText: true).stroke == 1.6)
    }
    /// A mark that is not filled never shrinks below 2.6 pt, grown only by the inward half of a
    /// heavier outline, so a score-40 early look still shows its half and its hole stays the size
    /// it is by default; filled marks keep the size their score gives them.
    @Test func unfilledMarksKeepAMinimumRadius() {
        let forty = 1.3+3.6*pow(0.4, 1.5)
        #expect(forty < 2.6)
        #expect(NightMark.drawnRadius(forty, fill: .half, stroke: 1) == 2.6)
        let bold = NightMark.drawnRadius(forty, fill: .hollow, stroke: 1.6)
        #expect(abs(bold - (2.6+1.1*0.6/2)) < 1e-12)
        // The hole inside the ring is the same at 1 and at 1.6.
        #expect(abs((bold - 1.1*1.6/2) - (2.6 - 1.1/2)) < 1e-12)
        // A score-40 early look stays well below a score-85 dot under Bold Text.
        let eightyFive = 1.3+3.6*pow(0.85, 1.5)
        #expect(bold < eightyFive - 0.8)
        #expect(NightMark.drawnRadius(forty, fill: .full, stroke: 1.6) == forty)
        #expect(NightMark.drawnRadius(5, fill: .half, stroke: 1) == 5)
        #expect(NightMark.drawnRadius(forty, fill: .half, lineWidth: 0.8, stroke: 1.6, minimum: 3) == 3)
    }
    /// The week strip's pitch grows with the caption beside it and stops at 1.8×.
    @Test func weekStripPitchScalesAndCaps() {
        #expect(WeekStrip.pitch(16) == 16)
        #expect(WeekStrip.pitch(11) == 16)
        #expect(WeekStrip.pitch(19) == 19)
        #expect(abs(WeekStrip.pitch(40) - 28.8) < 1e-9)
    }
    /// The week strip's dots span the week's own range, so 40 to 62 reads as a peak, not as seven specks.
    @Test func weekStripDotsSpanTheWeek() {
        #expect(NightMark.radius(score:40,low:40,high:62) == 1.6)
        #expect(NightMark.radius(score:62,low:40,high:62) == 5)
        #expect(abs(NightMark.radius(score:51,low:40,high:62) - 3.3) < 1e-9)
        #expect(NightMark.radius(score:70,low:70,high:70) == 3.3)
    }
    @Test func theNowMarkerStepsByTheMinuteInsideTheNight() {
        let start=Date(timeIntervalSinceReferenceDate:799_999_980), end=start.addingTimeInterval(12*3600)
        let window=(start:start,end:end)
        // Rounded down to its minute, so the picture redraws once a minute at most.
        let marked=SkyArc.nowMarker(at:start.addingTimeInterval(3600+42),window:window)
        #expect(marked==start.addingTimeInterval(3600))
        #expect(SkyArc.nowMarker(at:start.addingTimeInterval(3600+59),window:window)==marked)
        // Outside the night's window there is no marker, so the time never redraws the picture.
        #expect(SkyArc.nowMarker(at:start.addingTimeInterval(-60),window:window)==nil)
        #expect(SkyArc.nowMarker(at:end.addingTimeInterval(30),window:window)==nil)
    }
    /// Stepping the sky arc by hour (VoiceOver's swipe, the step buttons): whole park-local hours
    /// inside the window, the first step at the hour nearest now when the night is under way, held at the ends.
    @Test func theArcStepsByTheHour() throws {
        let jotr = try park("jotr"), tonight = try night(jotr, "2026-10-23")
        let window = ArcTouch.window(tonight), hours = SkyArc.hours(window: window, park: jotr)
        var calendar = jotr.calendar; calendar.timeZone = jotr.timeZone
        #expect(hours.count >= 12 && hours.allSatisfy { calendar.component(.minute, from: $0) == 0 && $0 > window.start && $0 < window.end })
        let before = window.start.addingTimeInterval(-86400)
        #expect(SkyArc.steppedHour(from: nil, by: 1, hours: hours, now: before) == hours.first)
        #expect(SkyArc.steppedHour(from: nil, by: -1, hours: hours, now: before) == hours.last)
        #expect(SkyArc.steppedHour(from: nil, by: 1, hours: hours, now: hours[3].addingTimeInterval(600)) == hours[3])
        #expect(SkyArc.steppedHour(from: hours[3], by: 1, hours: hours, now: before) == hours[4])
        #expect(SkyArc.steppedHour(from: hours.last, by: 1, hours: hours, now: before) == hours.last)
        #expect(SkyArc.steppedHour(from: nil, by: 1, hours: [], now: before) == nil)
    }

    /// In Spanish set to the United States a time ends in "a.m.": the sentence after it adds no second full stop.
    @Test func aTimeThatEndsInAFullStopLeavesOne() throws {
        let jotr = try park("jotr"), night = try night(jotr, "2026-12-20")
        var clock = Date.FormatStyle(date: .omitted, time: .shortened, locale: Locale(identifier: "es_US"))
        clock.timeZone = jotr.timeZone
        var skies = Set<String>()
        for column in ArcTouch.columns(night: night, window: ArcTouch.window(night)) {
            let time = column.date.formatted(clock)
            try #require(time.hasSuffix("m."), "\(time)")
            let line = ArcTouch.caption(column, time: time)
            #expect(line.hasPrefix(time+" ") && !line.contains(".."), "\(line)")
            skies.insert("\(column.sky)\(column.moonUp)")
            #expect(ArcTouch.caption(column, time: "2:14 AM").hasPrefix("2:14 AM. "))
        }
        #expect(skies.count > 1, "One kind of sky proves one sentence")
    }
}
