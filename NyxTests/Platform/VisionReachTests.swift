import Foundation
import Testing
@testable import Nyx

/// Vision Pro's reach in 1.4: the planner's darkest of the next 30 nights (`NightsAhead`; 14 at first) and
/// the widget's large face, the Moon over the coming week (`MoonWeek`). Both are shared code the
/// visionOS targets compile, tested here against the iPhone's engine.
struct VisionReachTests {
    private static func date(_ iso: String) throws -> Date { try Date(iso, strategy: .iso8601) }
    /// Constant cover, issued at `issued`: sixteen days of hours from the day before, like Open-Meteo's.
    private static func forecast(cover: Double, issued: Date) -> Forecast {
        let start = (issued.timeIntervalSince1970/3600).rounded(.down)*3600-86400
        let times = (0..<384).map { start+Double($0)*3600 }
        return Forecast(updated: issued, times: times, clouds: times.map { _ in cover })
    }

    // MARK: Darkest of the next 30 nights

    /// Vision Pro looks as far ahead as the iPhone's best night (`NightPlanner.horizon`), so a park's
    /// darkest night is the same night on both; every older name for that window is the same window.
    @Test func reachIsTheIPhonesBestNightHorizon() throws {
        let park = try park("jotr"), now = try Self.date("2026-10-10T21:00:00Z")
        let ahead = NightsAhead(park: park, planner: NightPlanner(forecasts: [:]), now: now, limit: .max)
        #expect(ahead.picks.count == NightPlanner.horizon)
    }
    /// The picks are `NightPlanner.bestNights` over tonight and the next 29 nights, in its
    /// order, and each offset steps the planner to exactly that night.
    @Test func picksAreThePlannersBestNightsWithTheirOffsets() throws {
        let park = try park("jotr"), now = try Self.date("2026-10-10T21:00:00Z")
        let planner = NightPlanner(forecasts: [park.id: Self.forecast(cover: 30, issued: now)])
        let ahead = NightsAhead(park: park, planner: planner, now: now)
        let expected = planner.bestNights([park], from: now, count: NightPlanner.horizon, now: now, limit: 3)
        #expect(ahead.picks.count == 3)
        #expect(ahead.picks.map(\.id) == expected.map(\.id))
        #expect(ahead.picks.map(\.night.score.value) == expected.map(\.score.value))
        let tonight = park.currentNight(at: now)
        for pick in ahead.picks {
            #expect((0..<NightPlanner.horizon).contains(pick.offset))
            // The planner's own night for that offset (`VisionModel.night(for:)`) is the pick's night.
            #expect(park.date(tonight, addingDays: pick.offset) == pick.night.id)
        }
        // Best first, by the one ranking every surface uses.
        for (a, b) in zip(ahead.picks, ahead.picks.dropFirst()) { #expect(!NightPlanner.better(b.night, a.night)) }
    }
    /// Without any forecast, every night rests on the usual clouds, so the first pick is the one
    /// explained beneath ("No cloud forecast yet. …"), and none is presented as forecast.
    @Test func withoutAForecastEveryPickIsAnEstimate() throws {
        let park = try park("arch"), now = try Self.date("2026-11-03T20:00:00Z")
        let ahead = NightsAhead(park: park, planner: NightPlanner(forecasts: [:]), now: now)
        #expect(!ahead.picks.isEmpty)
        #expect(ahead.picks.allSatisfy { $0.night.basis == .usual && $0.night.compactBandLabel == String(localized: "Estimate") })
        #expect(ahead.firstEstimate?.id == ahead.picks.first?.id)
    }
    /// With a full forecast tonight, the first night not fully forecast is the one explained; a
    /// forecast night is never called an estimate.
    @Test func firstEstimateSkipsForecastNights() throws {
        let park = try park("jotr"), now = try Self.date("2026-10-10T21:00:00Z")
        let ahead = NightsAhead(park: park, planner: NightPlanner(forecasts: [park.id: Self.forecast(cover: 0, issued: now)]), now: now, limit: 14)
        #expect(ahead.picks.count == 14)
        let first = try #require(ahead.firstEstimate)
        #expect(!first.night.score.hasForecast)
        let before = ahead.picks.prefix { $0.id != first.id }
        #expect(before.allSatisfy { $0.night.score.hasForecast })
    }
    /// Hours of one value for each key from 00:00 UTC on the day `updated` falls on, as Open-Meteo gives them.
    private static func series(_ keys: [String], _ value: Double, days: Int, updated: Date) -> HourlySeries {
        let start = (updated.timeIntervalSince1970/86400).rounded(.down)*86400, times = (0..<(days*24)).map { start+Double($0)*3600 }
        return HourlySeries(updated: updated, times: times, values: Dictionary(uniqueKeysWithValues: keys.map { ($0, times.map { _ in value }) }))
    }
    /// Vision Pro's `now` stands still from one night's turnover to the next. Smoke and summit layers that arrive hours
    /// after it, or are days old, count in full whatever the clock: a smoky night never scores higher for its smoke's age.
    @Test func smokeAndSummitLayersCountWhateverTheClockSays() throws {
        let turned = try Self.date("2026-12-30T21:00:00Z"), arrived = turned.addingTimeInterval(5*3600), evening = try Self.date("2026-12-31T06:30:00Z")
        let smoke = Self.series(["aerosol_optical_depth"], 1, days: 5, updated: arrived), layers = Self.series(ForecastDetail.layerRequired, 30, days: 7, updated: arrived)
        try #require(!smoke.usable(now: turned) && !layers.usable(now: turned))
        let jotr = try park("jotr"), hale = try park("hale"), clear = Self.forecast(cover: 0, issued: arrived)
        func night(_ park: Park, _ detail: ForecastDetail?, _ now: Date) -> Night {
            NightPlanner.night(park: park, sky: AstronomyEngine().conditions(for: park, on: park.currentNight(at: turned)), forecast: clear, detail: detail, now: now)
        }
        for now in [turned, evening, evening.addingTimeInterval(3*86400)] {
            let smoky = night(jotr, ForecastDetail.vision(layers: nil, air: smoke), now)
            #expect(smoky.aerosol == 1 && smoky.score.value == night(jotr, ForecastDetail.vision(layers: nil, air: smoke), evening).score.value)
            #expect(smoky.score.value < night(jotr, nil, now).score.value)
            let summit = night(hale, ForecastDetail.vision(layers: layers, air: nil), now)
            #expect(summit.upperCloudOnly && summit.score.value == night(hale, ForecastDetail.vision(layers: layers, air: nil), evening).score.value)
        }
    }
    /// What the clock does decide: with no summit layers, whether Haleakalā's seventh night is past the days they
    /// reach. That day turns at 00:00 UTC, in the middle of the evening's use, so nights ahead are judged by the real
    /// clock, as on the iPhone, while tonight and each offset stay the planner's own.
    @Test func nightsAheadAreJudgedByTheRealClock() throws {
        let hale = try park("hale"), planner = NightPlanner(forecasts: [:])
        let turned = try Self.date("2026-12-30T21:00:00Z"), evening = try Self.date("2026-12-31T06:30:00Z")
        try #require(hale.currentNight(at: turned) == hale.currentNight(at: evening))
        let seventh = hale.date(hale.currentNight(at: turned), addingDays: 6)
        func night(_ ahead: NightsAhead) throws -> Night { try #require(ahead.picks.first { $0.id == seventh }).night }
        let held = try night(NightsAhead(park: hale, planner: planner, now: turned, limit: .max))
        try #require(held.score.cloudPoints == nil && held.beyondForecast)
        let ahead = NightsAhead(park: hale, planner: planner, now: turned, present: evening, limit: .max), phone = planner.bestNights([hale], from: evening, count: NightPlanner.horizon, now: evening, limit: .max)
        #expect(ahead.picks.map(\.id) == phone.map(\.id) && ahead.picks.map(\.night.score.value) == phone.map(\.score.value))
        #expect(ahead.picks.map(\.night.beyondForecast) == phone.map(\.beyondForecast))
        let real = try night(ahead)
        #expect(real.score.cloudPoints != nil && !real.beyondForecast && real.score.value < held.score.value)
        #expect(ahead.picks.first { $0.id == seventh }?.offset == 6)
    }
    /// The night, the list, the nights ahead and the next meteor shower on Vision Pro all read a forecast by that one
    /// clock. No test target runs the headset's model, so this reads its source.
    @Test func visionProJudgesEveryNightByTheRealClock() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let model = try String(contentsOf: root.appending(path: "NyxVision/App/VisionModel.swift"), encoding: .utf8)
        for part in ["private var present: Date { pinned ? now : .now }", "layers: layers, air: air, now: present, aurora: aurora) }",
                     "air: smoke[park.id]), now: present)", "now: now, present: present)", "let parks = parks, now = present, forecasts = forecasts"] {
            #expect(model.components(separatedBy: part).count == 2, "\(part)")
        }
    }
    /// Denali in June has no true darkness on any of the nights: still ranked, and said once.
    @Test func noTrueDarknessInReachIsSaid() throws {
        let denali = try park("dena"), june = try Self.date("2026-06-21T21:00:00Z")
        #expect(NightsAhead(park: denali, planner: NightPlanner(forecasts: [:]), now: june).noDarkness)
        let arches = try park("arch")
        #expect(!NightsAhead(park: arches, planner: NightPlanner(forecasts: [:]), now: june).noDarkness)
    }
    /// Vision Pro's planner and Siri's best night say it in one sentence, built once
    /// (`Park.noDarknessAhead`): Vision Pro once said "No true darkness in the next 30 nights at this
    /// latitude." while Siri named the park. Siri adds the best night after the same first sentence.
    @Test func noTrueDarknessAheadIsOneSentenceEverywhere() throws {
        let denali = try park("dena"), june = try Self.date("2026-06-21T21:00:00Z")
        let ahead = NightsAhead(park: denali, planner: NightPlanner(forecasts: [:]), now: june)
        try #require(ahead.noDarkness)
        let said = denali.noDarknessAhead(NightPlanner.horizon)
        #expect(said == "No true darkness at Denali in the next 30 nights.")
        let answer = try #require(BestNightSearch.answer(parks: [denali], planner: NightPlanner(forecasts: [:]), from: june, nights: NightPlanner.horizon, now: june))
        try #require(answer.noDarkness)
        for voiceOnly in [false, true] {
            let siri = answer.best.spokenSummary(.siriBest(count: answer.count, voiceOnly: voiceOnly, noDarkness: true))
            #expect(siri.hasPrefix(said + " The best is "), "\(siri)")
            #expect(siri.contains("\(answer.best.score.value) out of 100."), "\(siri)")
        }
    }
    /// Offsets count park-local nights, across the change from daylight time and never below zero.
    @Test func offsetsCountParkNights() throws {
        let park = try park("grsm")
        let tonight = park.evening(try Self.date("2026-10-30T18:00:00Z"))
        #expect(NightsAhead.offset(of: tonight, after: tonight, in: park) == 0)
        #expect(NightsAhead.offset(of: park.date(tonight, addingDays: 5), after: tonight, in: park) == 5)
        #expect(NightsAhead.offset(of: park.date(tonight, addingDays: -2), after: tonight, in: park) == 0)
    }

    // MARK: The Moon over the coming week

    private static func calendar(_ zone: String) throws -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: zone))
        return calendar
    }
    /// Seven nights after tonight, each at 10 PM local on consecutive days, across a clock change.
    @Test func weekIsTheNextSevenEvenings() throws {
        let calendar = try Self.calendar("America/Denver")
        // 2 PM on Friday, October 30, 2026 in Denver; clocks go back on Sunday, November 1.
        let week = MoonWeek(at: try Self.date("2026-10-30T20:00:00Z"), calendar: calendar)
        #expect(week.nights.count == 7)
        for (index, night) in week.nights.enumerated() {
            let parts = calendar.dateComponents([.month, .day, .hour, .minute], from: night.date)
            #expect(parts.hour == MoonWeek.hour && parts.minute == 0)
            #expect(parts.month == 10 ? parts.day == 31 : parts.day == index)
        }
    }
    /// Before 6 AM it is still last night, so the week starts from tonight's evening, not tomorrow's.
    @Test func earlyMorningIsStillLastNight() throws {
        let calendar = try Self.calendar("America/Los_Angeles")
        // 2 AM on October 11 in Los Angeles: still the night of October 10.
        let late = try Self.date("2026-10-11T09:00:00Z"), evening = try Self.date("2026-10-11T03:00:00Z")
        #expect(MoonWeek.tonight(at: late, calendar: calendar) == MoonWeek.tonight(at: evening, calendar: calendar))
        #expect(calendar.component(.day, from: MoonWeek(at: late, calendar: calendar).nights[0].date) == 11)
        // 7 AM is a new day.
        let morning = try Self.date("2026-10-11T14:00:00Z")
        #expect(calendar.component(.day, from: MoonWeek(at: morning, calendar: calendar).nights[0].date) == 12)
    }
    /// Tonight's Moon is drawn at 10 PM on tonight's evening, the moment the week's nights use: last
    /// night's before 6 AM, the coming evening's from then on, the same all afternoon and evening.
    @Test func tonightsMoonIsTenPMOnTonightsEvening() throws {
        let calendar = try Self.calendar("America/Los_Angeles")
        // 2 AM on October 11 in Los Angeles: still the night of October 10, so 10 PM on October 10.
        let late = try Self.date("2026-10-11T09:00:00Z"), lastNight = try Self.date("2026-10-11T05:00:00Z")
        #expect(MoonWeek.evening(at: late, calendar: calendar) == lastNight)
        // 7 AM and 11 PM on October 11 are both the night of October 11.
        let morning = try Self.date("2026-10-11T14:00:00Z"), night = try Self.date("2026-10-12T06:00:00Z")
        let tonight = try Self.date("2026-10-12T05:00:00Z")
        #expect(MoonWeek.evening(at: morning, calendar: calendar) == tonight)
        #expect(MoonWeek.evening(at: night, calendar: calendar) == tonight)
        // The night before the week's first.
        let week = MoonWeek(at: morning, calendar: calendar)
        #expect(week.nights[0].date.timeIntervalSince(tonight) == 86400)
    }
    /// Each night's lit fraction is the engine's, and the next new moon is a true new moon: after
    /// the date, the Moon dark there, and one lunar month before the one after it.
    @Test func phasesAndTheNextNewMoon() throws {
        let engine = AstronomyEngine(), calendar = try Self.calendar("America/Denver")
        let now = try Self.date("2026-10-14T03:00:00Z")
        let week = MoonWeek(at: now, calendar: calendar)
        for night in week.nights {
            #expect(abs(night.illumination-engine.moonPhase(at: night.date).illumination) < 1e-9)
            #expect(night.waxing == engine.moonPhase(at: night.date).waxing)
        }
        let nextNewMoon = MoonWeek.newMoon(after: now)
        #expect(nextNewMoon > now)
        #expect(engine.moonPhase(at: nextNewMoon).illumination < 0.001)
        let following = MoonWeek.newMoon(after: nextNewMoon.addingTimeInterval(86400))
        #expect(abs(following.timeIntervalSince(nextNewMoon)/86400-AstronomyEngine.synodicDays) < 0.6)
    }
    /// The new moon's night is ringed only when it falls within the week, on the date the face prints for it.
    @Test func newMoonNightIsMarkedWithinTheWeek() throws {
        let calendar = try Self.calendar("America/Denver")
        let start = try Self.date("2026-10-14T03:00:00Z")
        let newMoon = MoonWeek.newMoon(after: start)
        let before = MoonWeek(at: newMoon.addingTimeInterval(-3*86400), calendar: calendar)
        let index = try #require(before.newMoonNight)
        #expect(calendar.isDate(before.nights[index].date, inSameDayAs: newMoon))
        #expect(before.nights[index].illumination < 0.02)
        // Just after a new moon, the next one is a month away: nothing in the week is ringed.
        #expect(MoonWeek(at: newMoon.addingTimeInterval(86400), calendar: calendar).newMoonNight == nil)
    }
    /// Every new moon of two years, on four clocks: the ringed night and the printed date are one, though a new moon
    /// can fall in the small hours, nearer the evening before.
    @Test(arguments: ["America/Denver", "America/New_York", "Asia/Tokyo", "Pacific/Pago_Pago"]) func theRingAndTheDateAreOneNight(_ zone: String) throws {
        let calendar = try Self.calendar(zone)
        var newMoon = MoonWeek.newMoon(after: try Self.date("2026-12-30T12:00:00Z")), small = 0
        for _ in 0..<24 {
            let week = MoonWeek(at: newMoon.addingTimeInterval(-3*86400), calendar: calendar), index = try #require(week.newMoonNight)
            #expect(calendar.isDate(week.nights[index].date, inSameDayAs: newMoon), "\(newMoon)")
            #expect(week.nights[index].percent <= 2, "\(newMoon)")
            if calendar.component(.hour, from: newMoon) < 10 { small += 1 }
            newMoon = MoonWeek.newMoon(after: newMoon.addingTimeInterval(86400))
        }
        #expect(small > 0, "no new moon fell where the two could differ")
    }
}
