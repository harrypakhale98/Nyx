import ActivityKit
import Foundation
import Testing
@testable import Nyx

/// A followed night's Live Activity follows the forecast: its score, band and closure travel in the
/// content state, old scores name their day, and a refresh decides between keeping, updating and
/// requesting a scheduled night again. ActivityKit itself is not reachable from unit tests, so the
/// decisions are tested as the pure functions `FieldActivities.refresh` calls.
@MainActor struct FieldActivityRefreshTests {
    typealias State=FieldActivityAttributes.ContentState
    typealias Scored=FieldActivityAttributes.Scored
    let engine=AstronomyEngine()
    /// Joshua Tree on Sunday 13 December 2026, followed with a 94, Pristine and a closure.
    func followed() throws -> (park: Park, sky: SkyConditions, attributes: FieldActivityAttributes, heading: State) {
        let jotr=try park("jotr")
        let sky=engine.conditions(for: jotr, on: jotr.evening(try #require(try? Date("2026-12-13T20:00:00Z", strategy: .iso8601))))
        let attributes=FieldActivityAttributes(night: FieldNight(park: jotr, sky: sky), score: 94, band: "Pristine", closure: "Keys View Road closed")
        let start=FieldActivityAttributes.followStart(sky)
        return (jotr, sky, attributes, attributes.state(at: start, nightVision: false, heading: true))
    }
    func scored(_ state: State, _ score: Int, _ band: String, _ closure: String?, at: Date) -> State {
        FieldActivityAttributes.rescored(state, score: score, band: band, closure: closure, at: at)
    }

    /// A state written by build 8 has no score: it still decodes, and the faces show the attributes'.
    @Test func buildEightStateDecodesAndShowsTheAttributesScore() throws {
        let (_, _, attributes, _)=try followed()
        let old=#"{"nightVision":false,"finished":false,"heading":true}"#.data(using: .utf8) ?? Data()
        let state=try JSONDecoder().decode(State.self, from: old)
        #expect(state.score == nil && state.scored == nil)
        #expect(attributes.score(state) == 94 && attributes.band(state) == "Pristine" && attributes.closure(state) == "Keys View Road closed")
        #expect(attributes.scoreLine(state) == "94 · Pristine")
        // And the new fields round-trip, within ActivityKit's 4 KB.
        let now=scored(state, 71, "Good", nil, at: attributes.dusk)
        let data=try JSONEncoder().encode(now)
        #expect(try JSONDecoder().decode(State.self, from: data) == now)
        #expect(try JSONEncoder().encode(attributes).count+data.count<4096)
    }

    /// Where the whole band would be cut, the face shows its one word, and keeps the "as of" day.
    @Test func shortScoreLineKeepsTheBandWord() throws {
        let (_, _, attributes, heading)=try followed()
        let long=scored(heading, 64, "Good, early look, haze or smoke", nil, at: attributes.dusk.addingTimeInterval(-12*3600))
        #expect(attributes.scoreLine(long) == "64 · Good, early look, haze or smoke")
        #expect(attributes.scoreLine(long, short: true) == "64 · Good")
        let old=scored(heading, 64, "Good, early look, haze or smoke", nil, at: attributes.dusk.addingTimeInterval(-4*24*3600))
        #expect(attributes.scoreLine(old, short: true) == "64 · Good as of Wed")
    }

    /// More than 18 hours before dusk the face names the score's day, and VoiceOver hears it in full.
    @Test func oldScoreNamesItsDay() throws {
        let (_, _, attributes, heading)=try followed()
        // Wednesday 9 December, four days before.
        let wednesday=attributes.dusk.addingTimeInterval(-4*24*3600)
        let old=scored(heading, 94, "Pristine", "Keys View Road closed", at: wednesday)
        #expect(attributes.scoreLine(old) == "94 · Pristine as of Wed")
        #expect(attributes.spokenScore(old) == "Darkness score 94, Pristine, as of Wednesday.")
        // Twelve hours before dusk is recent: no day.
        let recent=scored(heading, 94, "Pristine", nil, at: attributes.dusk.addingTimeInterval(-12*3600))
        #expect(attributes.scoreLine(recent) == "94 · Pristine" && attributes.spokenScore(recent) == "Darkness score 94, Pristine.")
        // A night followed ahead by build 8 counts from when it was planned.
        var planned=heading
        planned.updated=wednesday
        #expect(attributes.scoreDay(planned) == wednesday)
    }

    /// A score worked out in the small hours of the night's own day, still more than 18 hours before
    /// sunset (a June night at Joshua Tree, sunset near 8 PM), names its time in park time, never
    /// today's weekday; one from the evening before still names its day.
    @Test func oldScoreFromTheSameDayNamesItsTime() throws {
        let jotr=try park("jotr")
        let sky=engine.conditions(for: jotr, on: jotr.evening(try #require(try? Date("2027-06-20T20:00:00Z", strategy: .iso8601))))
        let attributes=FieldActivityAttributes(night: FieldNight(park: jotr, sky: sky), score: 94, band: "Pristine", closure: nil)
        let heading=attributes.state(at: FieldActivityAttributes.followStart(sky), nightVision: false, heading: true)
        var calendar=Calendar(identifier: .gregorian)
        calendar.timeZone=attributes.timeZone
        let early=calendar.startOfDay(for: attributes.dusk).addingTimeInterval(70*60)
        try #require(attributes.dusk.timeIntervalSince(early)>FieldActivityAttributes.scoreAgeLimit)
        let same=scored(heading, 88, "Excellent", nil, at: early)
        let plain={ (text: String) in text.replacingOccurrences(of: "\u{202F}", with: " ") }
        // An explicit locale, so the clock and weekday read the same on any simulator's region.
        let english=Locale(identifier: "en_US")
        #expect(plain(attributes.scoreLine(same, locale: english)) == "88 · Excellent as of 1:10 AM")
        #expect(plain(attributes.spokenScore(same, locale: english)) == "Darkness score 88, Excellent, as of 1:10 AM.")
        let evening=scored(heading, 88, "Excellent", nil, at: early.addingTimeInterval(-3*3600))
        #expect(attributes.scoreLine(evening, locale: english) == "88 · Excellent as of Sat")
    }

    /// The closure follows the state: posted after following, it appears; lifted, it goes.
    @Test func closureFollowsTheState() throws {
        let (_, _, attributes, heading)=try followed()
        let lifted=scored(heading, 94, "Pristine", nil, at: .now)
        #expect(attributes.closure(lifted) == nil)
        let plain=FieldActivityAttributes(night: FieldNight(park: try park("jotr"), sky: try followed().sky), score: 94, band: "Pristine")
        let posted=scored(heading, 94, "Pristine", "Park Boulevard closed", at: .now)
        #expect(plain.closure(heading) == nil && plain.closure(posted) == "Park Boulevard closed")
    }

    /// Without the park's alerts read, the last closure stays: an unknown is never a lifted closure.
    @Test func unknownClosureKeepsTheLastOne() throws {
        let (jotr, sky, attributes, heading)=try followed()
        let night=NightPlanner(forecasts: [:]).night(jotr, on: sky.evening, now: attributes.dusk.addingTimeInterval(-86400))
        let unknown=FieldActivities.Now(night: night, closure: nil, closureKnown: false)
        let known=FieldActivities.Now(night: night, closure: nil, closureKnown: true)
        let now=attributes.dusk.addingTimeInterval(-3600)
        #expect(FieldActivities.scored(unknown, attributes: attributes, previous: heading, now: now)?.closure == "Keys View Road closed")
        #expect(FieldActivities.scored(known, attributes: attributes, previous: heading, now: now)?.closure == nil)
        #expect(FieldActivities.scored(known, attributes: attributes, previous: heading, now: now)?.score == night.score.value)
        // Nothing handed over: the state keeps what it carries.
        let carried=scored(heading, 80, "Excellent", nil, at: now)
        #expect(FieldActivities.scored(nil, attributes: attributes, previous: carried, now: now) == carried.scored)
    }

    /// Where no closure stands the activity says the park's danger alert, before arrival and in its
    /// spoken score; it appears, clears and, with the alerts unread, stays as the closure does.
    @Test func aDangerAlertFollowsTheStateWhereNoClosureStands() throws {
        let (jotr, sky, closedAttributes, heading)=try followed()
        let attributes=FieldActivityAttributes(night: FieldNight(park: jotr, sky: sky), score: 94, band: "Pristine", closure: nil, danger: "Extreme heat")
        #expect(attributes.danger(heading) == "Extreme heat")
        #expect(attributes.spokenScore(heading, heading: true).hasPrefix("Safety alert: Extreme heat. Darkness score 94"))
        #expect(!attributes.spokenScore(heading, heading: false).contains("Safety alert"))
        let night=NightPlanner(forecasts: [:]).night(jotr, on: sky.evening, now: attributes.dusk.addingTimeInterval(-86400)), now=attributes.dusk.addingTimeInterval(-3600)
        func next(_ closure: String?, _ danger: String?, known: Bool=true, held: Bool=false) -> Scored? {
            FieldActivities.scored(FieldActivities.Now(night: night, closure: closure, danger: danger, closureKnown: known), attributes: attributes, previous: heading, now: now, held: held)
        }
        // Arrived, cleared, and kept while the park's alerts are not known; the same while field mode holds the score.
        for held in [false, true] {
            #expect(next(nil, "Flash flood watch", held: held)?.danger == "Flash flood watch")
            #expect(next(nil, nil, held: held)?.danger == nil)
            #expect(next(nil, nil, known: false, held: held)?.danger == "Extreme heat")
        }
        // A closure always replaces it, in the state as in the attributes.
        let both=FieldActivityAttributes.rescored(heading, score: 94, band: "Pristine", closure: "Keys View Road closed", danger: "Extreme heat", at: now)
        #expect(attributes.danger(both) == nil && attributes.closure(both) == "Keys View Road closed")
        #expect(attributes.spokenScore(both, heading: true).hasPrefix("Closure alert: Keys View Road closed.") && !attributes.spokenScore(both, heading: true).contains("Safety alert"))
        #expect(closedAttributes.danger(heading) == nil)
        // A danger alert posted or cleared is a change the face shows.
        let calm=FieldActivityAttributes.rescored(heading, score: 94, band: "Pristine", closure: nil, at: now)
        let warned=Scored(score: 94, band: "Pristine", closure: nil, danger: "Extreme heat", at: now)
        #expect(FieldActivities.action(pending: true, canRequest: true, attributes: attributes, previous: calm, scored: warned) == .reschedule)
        // It round-trips within ActivityKit's 4 KB, and a state and attributes from before the field still decode.
        let warnedState=FieldActivityAttributes.rescored(heading, score: 94, band: "Pristine", closure: nil, danger: String(repeating: "Extreme heat. ", count: 12), at: now)
        let data=try JSONEncoder().encode(warnedState)
        #expect(try JSONDecoder().decode(State.self, from: data) == warnedState && JSONEncoder().encode(attributes).count+data.count<4096)
        let old=#"{"nightVision":false,"finished":false,"heading":true,"score":71,"band":"Good"}"#.data(using: .utf8) ?? Data()
        let before=try JSONDecoder().decode(State.self, from: old)
        #expect(before.danger == nil && attributes.danger(before) == nil && attributes.score(before) == 71)
        var keys=try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(attributes)) as? [String: Any])
        let had=keys.removeValue(forKey: "danger") != nil
        #expect(had)
        #expect(try JSONDecoder().decode(FieldActivityAttributes.self, from: JSONSerialization.data(withJSONObject: keys)).danger == nil)
    }

    /// The score's time is its forecast's; a night no forecast reaches is scored now.
    @Test func scoreTimeIsTheForecastsTime() throws {
        let (jotr, sky, attributes, _)=try followed()
        let now=attributes.dusk.addingTimeInterval(-2*86400)
        let hours=(0..<(16*24)).map { floor(now.timeIntervalSince1970/86400)*86400-86400+Double($0)*3600 }
        let issued=now.addingTimeInterval(-5*3600)
        let forecast=Forecast(updated: issued, times: hours, clouds: hours.map { _ in 70 })
        let clouded=NightPlanner(forecasts: ["jotr": forecast]).night(jotr, on: sky.evening, now: now)
        #expect(clouded.forecastUpdated == issued && FieldActivities.scoredAt(clouded, now: now) == issued)
        let usual=NightPlanner(forecasts: [:]).night(jotr, on: sky.evening, now: now)
        #expect(FieldActivities.scoredAt(usual, now: now) == now)
    }

    /// The decision: a scheduled night is requested again when its face changed and Nyx is in the
    /// foreground; a running one is updated; nothing changes without a new score.
    @Test func refreshDecidesKeepUpdateOrReschedule() throws {
        let (_, _, attributes, heading)=try followed()
        // Tuesday 8 and Saturday 12 December, in park time, before Sunday's dusk.
        let tuesday=attributes.dusk.addingTimeInterval(-5*24*3600), saturday=attributes.dusk.addingTimeInterval(-26*3600)
        let followed=scored(heading, 94, "Pristine", "Keys View Road closed", at: tuesday)
        func action(pending: Bool, canRequest: Bool=true, _ previous: State, _ next: Scored?) -> FieldActivities.Action {
            FieldActivities.action(pending: pending, canRequest: canRequest, attributes: attributes, previous: previous, scored: next)
        }
        // Scheduled: 70% cloud arrived, the band changed.
        #expect(action(pending: true, followed, Scored(score: 58, band: "Fair", closure: "Keys View Road closed", at: saturday)) == .reschedule)
        // Scheduled: the closure lifted, or a new one posted.
        #expect(action(pending: true, followed, Scored(score: 94, band: "Pristine", closure: nil, at: saturday)) == .reschedule)
        #expect(action(pending: true, followed, Scored(score: 94, band: "Pristine", closure: "Park Boulevard closed", at: saturday)) == .reschedule)
        // Scheduled: the same answer from a later day moves its "as of" day, so it is requested again.
        #expect(action(pending: true, followed, Scored(score: 94, band: "Pristine", closure: "Keys View Road closed", at: saturday)) == .reschedule)
        // ... and confirmed within 18 hours of dusk, it names no day at all.
        #expect(action(pending: true, followed, Scored(score: 94, band: "Pristine", closure: "Keys View Road closed", at: attributes.dusk.addingTimeInterval(-3600))) == .reschedule)
        // Scheduled: the same answer later the same day shows the same face and keeps its plan.
        #expect(action(pending: true, followed, Scored(score: 94, band: "Pristine", closure: "Keys View Road closed", at: tuesday.addingTimeInterval(3600))) == .keep)
        #expect(action(pending: true, followed, nil) == .keep)
        // In the background iOS refuses a request: a scheduled night keeps its plan, never unfollowed.
        #expect(action(pending: true, canRequest: false, followed, Scored(score: 58, band: "Fair", closure: nil, at: saturday)) == .keep)
        #expect(action(pending: true, canRequest: false, followed, Scored(score: 94, band: "Pristine", closure: "Keys View Road closed", at: saturday)) == .keep)
        // A build-8 scheduled night (no score in its state) compares with its attributes.
        let recent=attributes.dusk.addingTimeInterval(-3600)
        #expect(action(pending: true, heading, Scored(score: 94, band: "Pristine", closure: "Keys View Road closed", at: recent)) == .keep)
        #expect(action(pending: true, heading, Scored(score: 61, band: "Good", closure: "Keys View Road closed", at: recent)) == .reschedule)
        // Running: any change of score, band or closure updates it, foreground or not.
        let running=attributes.state(at: attributes.dusk.addingTimeInterval(3000), nightVision: false)
        let tonight=scored(running, 94, "Pristine", "Keys View Road closed", at: attributes.dusk.addingTimeInterval(-3600))
        #expect(action(pending: false, canRequest: false, tonight, Scored(score: 92, band: "Pristine", closure: "Keys View Road closed", at: attributes.dusk)) == .update)
        #expect(action(pending: false, tonight, Scored(score: 94, band: "Pristine", closure: "Keys View Road closed", at: attributes.dusk)) == .keep)
        // Running with Tuesday's score: the same score confirmed today drops "as of Tue".
        let stale=scored(running, 94, "Pristine", "Keys View Road closed", at: tuesday)
        #expect(action(pending: false, stale, Scored(score: 94, band: "Pristine", closure: "Keys View Road closed", at: attributes.dusk)) == .update)
        // ... and confirmed on a later, still old, day it reads that day instead.
        #expect(action(pending: false, stale, Scored(score: 94, band: "Pristine", closure: "Keys View Road closed", at: saturday)) == .update)
        #expect(action(pending: false, stale, Scored(score: 94, band: "Pristine", closure: "Keys View Road closed", at: tuesday.addingTimeInterval(3600))) == .keep)
    }

    /// `changed` ignores the exact score time unless it changes the day the face names.
    @Test func changedIgnoresScoreTimeUnlessTheDayShows() throws {
        let (_, _, attributes, heading)=try followed()
        let a=scored(heading, 94, "Pristine", nil, at: attributes.dusk.addingTimeInterval(-3600))
        let b=scored(heading, 94, "Pristine", nil, at: attributes.dusk.addingTimeInterval(-7200))
        #expect(!FieldActivities.changed(a, b, attributes: attributes))
        let old=scored(heading, 94, "Pristine", nil, at: attributes.dusk.addingTimeInterval(-3*86400))
        #expect(FieldActivities.changed(a, old, attributes: attributes))
        // Two old scores from different days name different days; from the same day, the same one.
        let older=scored(heading, 94, "Pristine", nil, at: attributes.dusk.addingTimeInterval(-4*86400))
        #expect(attributes.scoreLine(old) != attributes.scoreLine(older))
        #expect(FieldActivities.changed(old, older, attributes: attributes))
        #expect(!FieldActivities.changed(old, scored(heading, 94, "Pristine", nil, at: attributes.dusk.addingTimeInterval(-3*86400+3600)), attributes: attributes))
        #expect(FieldActivities.changed(a, scored(heading, 94, "Pristine", "Park Boulevard closed", at: attributes.dusk.addingTimeInterval(-3600)), attributes: attributes))
    }

    // MARK: Field mode's night

    /// Field mode opens its Live Activity with the park's closure, as Tonight and the park page show it.
    @Test func fieldActivityStartsWithTheClosure() throws {
        let model=PlanModel(weather: WeatherService(transport: StubHTTP([:]), persist: false), parkStore: ParkStore(transport: StubHTTP([:]), persist: false),
                            detail: ForecastDetailService(transport: StubHTTP([:]), persist: false), aurora: Offline.aurora, defaults: isolatedDefaults())
        let jotr=try park("jotr")
        model.enrichments[jotr.id]=ParkEnrichment(updated: .now, alerts: [ParkAlert(id: "c", title: "Keys View Road closed", description: "", category: "Park Closure")],
                                                  programs: [], description: nil, programsUpdated: nil)
        let session=FieldSession(park: jotr, model: model, changesPhone: false)
        let closure=try #require(model.closure(jotr))
        #expect(session.closure == closure)
        let now=Date.now
        let scored=FieldActivities.fieldScored(session.score, closure: session.closure, at: session.scoredAt)
        let attributes=FieldActivityAttributes(night: session.night, score: scored.score, band: scored.band, closure: session.closure)
        let state=attributes.content(at: now, nightVision: true, scored: scored).state
        #expect(attributes.closure(state) == closure && attributes.score(state) == session.score.value)
        #expect(attributes.band(state) == session.score.bandWithBasis)
    }

    /// While field mode is open its night keeps the score the field screen shows: a later publish
    /// with new clouds changes nothing on the face, a new closure still reaches it. Once field mode
    /// closes, the night follows the forecast again.
    @Test func fieldActivityKeepsTheFieldScreensScore() throws {
        let (jotr, sky, attributes, _)=try followed()
        let open=attributes.dusk.addingTimeInterval(3600)
        let field=attributes.content(at: open, nightVision: true, scored: Scored(score: 94, band: "Pristine", closure: "Keys View Road closed", at: open)).state
        let later=open.addingTimeInterval(1800)
        let hours=(0..<(16*24)).map { floor(later.timeIntervalSince1970/86400)*86400-86400+Double($0)*3600 }
        let cloudy=NightPlanner(forecasts: ["jotr": Forecast(updated: later, times: hours, clouds: hours.map { _ in 80 })]).night(jotr, on: sky.evening, now: later)
        try #require(cloudy.score.value != 94)
        let publish=FieldActivities.Now(night: cloudy, closure: "Keys View Road closed", closureKnown: true)
        func action(_ scored: Scored?) -> FieldActivities.Action {
            FieldActivities.action(pending: false, canRequest: true, attributes: attributes, previous: field, scored: scored)
        }
        let held=FieldActivities.scored(publish, attributes: attributes, previous: field, now: later, held: true)
        #expect(held?.score == 94 && held?.band == "Pristine" && action(held) == .keep)
        let posted=FieldActivities.scored(FieldActivities.Now(night: cloudy, closure: "Park Boulevard closed", closureKnown: true), attributes: attributes, previous: field, now: later, held: true)
        #expect(posted?.score == 94 && posted?.closure == "Park Boulevard closed" && action(posted) == .update)
        // Not held (field mode closed): the night takes the new clouds.
        let free=FieldActivities.scored(publish, attributes: attributes, previous: field, now: later)
        #expect(free?.score == cloudy.score.value && action(free) == .update)
        // Only field mode's own park and night are held, and only until it closes.
        FieldActivities.hold(parkID: jotr.id, night: sky.evening)
        #expect(FieldActivities.holds(attributes))
        FieldActivities.release(parkID: "deva")
        #expect(FieldActivities.holds(attributes))
        FieldActivities.release(parkID: jotr.id)
        #expect(!FieldActivities.holds(attributes))
    }
}

/// The Lock Screen countdown is a system timer; VoiceOver hears a fixed label, the milestone and
/// its clock time in the park's zone, which stays true while the timer runs and survives the system's
/// archive of the face. Where a face shows a clock time in a countdown's place, it is marked as one.
@MainActor struct FieldActivityTimerTests {
    let en=Locale(identifier: "en_US")
    /// 7:16 PM in Joshua Tree on Sunday 13 December 2026 (PST).
    let darkness=FieldActivityAttributes.Milestone(title: "True darkness", date: Date(timeIntervalSince1970: 1_797_218_160), symbol: "moon.stars")
    let pacific=TimeZone(identifier: "America/Los_Angeles") ?? .gmt

    @Test func spokenAsTheMomentInParkTime() throws {
        let spoken=FieldActivityTimer.spoken(darkness, zone: pacific, locale: en)
        #expect(spoken == "True darkness, at \(FieldActivityClock.time(darkness.date, zone: pacific, locale: en))")
        // Park time wherever the phone is, and never the timer's digits.
        let clock=FieldActivityClock.time(darkness.date, zone: pacific, locale: en)
        #expect(clock.hasPrefix("7:16") && clock.hasSuffix("PM"))
        let denver=try #require(TimeZone(identifier: "America/Denver"))
        #expect(FieldActivityClock.time(darkness.date, zone: denver, locale: en).hasPrefix("8:16"))
        #expect(FieldActivityClock.time(darkness.date, zone: pacific, locale: Locale(identifier: "de_DE")) == "19:16")
        // The island's narrowest clock form keeps the glyph and drops only a 12-hour time's day period.
        #expect(FieldActivityClock.narrow(darkness.date, zone: pacific, locale: en) == "7:16")
        #expect(FieldActivityClock.narrow(darkness.date, zone: pacific, locale: Locale(identifier: "es_US")) == "7:16")
        #expect(FieldActivityClock.narrow(darkness.date, zone: pacific, locale: Locale(identifier: "de_DE")) == "19:16")
        #expect(FieldActivityClock.narrow(darkness.date, zone: pacific, locale: Locale(identifier: "ja_JP")) == "19:16")
        #expect(FieldActivityClock.narrow(darkness.date, zone: pacific, locale: Locale(identifier: "ko_KR")) == "7:16")
    }
}

/// The DEBUG review moves a night onto the real clock by whole minutes and keeps its clock times; a
/// night on which the park's clock changes stays on its own dates.
@MainActor struct FieldActivityShiftTests {
    let en=Locale(identifier: "en_US")
    func night(dusk: Date, hours: Double) -> FieldActivityAttributes {
        let dark=dusk.addingTimeInterval(85*60)
        return FieldActivityAttributes(parkID: "jotr", parkName: "Joshua Tree", score: 94, band: "Pristine", dusk: dusk, dawn: dusk.addingTimeInterval(hours*3600),
            darkStart: dark, darkEnd: nil, milestones: [.init(title: "True darkness", date: dark, symbol: "moon.stars")], timeZoneID: "America/Los_Angeles")
    }
    func clock(_ date: Date, _ zone: TimeZone) -> String { date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: en, timeZone: zone)) }

    @Test func movesByWholeMinutesKeepingClockTimes() throws {
        let a=night(dusk: Date(timeIntervalSince1970: 1_797_213_060), hours: 12.7)
        // 205.76 minutes moves 206: no part minute to tip a clock time over.
        let moved=try #require(a.shifted(by: 12_345.6))
        #expect(moved.dusk.timeIntervalSince(a.dusk) == 206*60)
        for (old, new) in zip([a.dusk, a.dawn, a.milestones[0].date], [moved.dusk, moved.dawn, moved.milestones[0].date]) {
            #expect(clock(new, moved.timeZone) == clock(old, a.timeZone))
        }
    }

    @Test func keepsAClockChangeNightOnItsDates() throws {
        // Saturday 31 October 2026: the clocks go back between sunset (PDT) and sunrise (PST).
        let dusk=try Date("2026-11-01T00:47:00Z", strategy: .iso8601)
        #expect(night(dusk: dusk, hours: 13.25).shifted(by: 3600) == nil)
        #expect(night(dusk: dusk.addingTimeInterval(7*86400), hours: 13.25).shifted(by: 3600) != nil)
    }
}
