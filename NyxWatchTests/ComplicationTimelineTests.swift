import Foundation
import Testing
import WidgetKit
@testable import NyxWatch

/// The complications' timelines (`WatchTimeline.entries`, `WatchTimeline.timeline`): a face redraws
/// in time order through the whole day it was asked for, with no hole where a clock skips an hour
/// or repeats one; at every moment it names the night someone standing in the park is in (still last
/// night after local midnight, tonight from a second past sunrise, the park's own sunrise and zone);
/// and beneath the score it says a danger alert where no closure stands, then what the data rests on:
/// no true darkness, closures not checked, versions that differ, an old forecast, or the iPhone's
/// Cloud forecasts switch.
@Suite struct ComplicationTimelineTests {
    static let plain = WristLook(choice: .standard, phone: nil)

    static func entries(_ parks: [Park], from now: Date, forecasts: [String: Forecast] = [:], look: WristLook = plain,
                        dataDiffers: Bool = false, forecastsOff: Bool = false, closures: [String: String] = [:], alerts: WatchContext? = nil) -> [WatchSkyEntry] {
        var snapshot = SavedSkySnapshot(parks: parks, forecasts: forecasts)
        snapshot.closures = closures
        return WatchTimeline.entries(from: now, snapshot: snapshot, look: look, dataDiffers: dataDiffers, forecastsOff: forecastsOff, alerts: alerts)
    }

    /// What every timeline must hold: entries in time order, starting now, none past the day asked
    /// for, at least one in every hour of it, and each "next" moment still ahead of its entry.
    static func expectCoversTheDay(_ entries: [WatchSkyEntry], from now: Date, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(entries.first?.date == now, sourceLocation: sourceLocation)
        #expect(zip(entries, entries.dropFirst()).allSatisfy { $0.date < $1.date }, "entries out of order or repeated", sourceLocation: sourceLocation)
        #expect(entries.allSatisfy { $0.date >= now && $0.date <= now.addingTimeInterval(86400) }, sourceLocation: sourceLocation)
        let empty = (0..<24).filter { hour in
            !entries.contains { $0.date >= now.addingTimeInterval(Double(hour)*3600) && $0.date < now.addingTimeInterval(Double(hour+1)*3600) }
        }
        #expect(empty.isEmpty, "no entry in hours \(empty)", sourceLocation: sourceLocation)
        #expect(entries.allSatisfy { entry in entry.next.map { $0.date > entry.date } ?? true }, "a next moment already past", sourceLocation: sourceLocation)
    }

    // MARK: Midnight and DST

    /// The night a face names at `date`: last night until sunrise, tonight from sunrise on
    /// (`Park.currentNight`). At the very second of sunrise (the face redraws there for its "Sunrise"
    /// moment) the Sun stands on the rising line, so either name is right; a second later it is tonight.
    static func expectedDay(_ day: String, at date: Date, sunrise: Date, before: String, after: String) -> Bool {
        if abs(date.timeIntervalSince(sunrise)) < 1 { return day == before || day == after }
        return day == (date < sunrise ? before : after)
    }

    /// Joshua Tree as California springs forward (2 AM on March 14, 2027 becomes 3 AM): the face
    /// still names Saturday's night through local midnight and the skipped hour, turns to Sunday's a
    /// second past that morning's sunrise (in daylight time), and leaves no hour of the day without an entry.
    @Test func aFaceNamesTheParksNightAcrossMidnightAndSpringForward() throws {
        let jotr = try watchPark("jotr"), now = try instant("2027-03-14T04:15:00Z") // Sat Mar 13, 8:15 PM PST
        let entries = Self.entries([jotr], from: now)
        Self.expectCoversTheDay(entries, from: now)
        let saturday = jotr.currentNight(at: now)
        #expect(jotr.isoDay(saturday) == "2027-03-13")
        let sunrise = try #require(AstronomyEngine().conditions(for: jotr, on: saturday).sunrise)
        // Sunday's sunrise falls after the change, in daylight time: about 7 AM, not 6 AM standard.
        let local = jotr.calendar.dateComponents([.day, .hour], from: sunrise)
        #expect(local.day == 14 && local.hour.map { (6...7).contains($0) } == true)
        #expect(entries.contains { $0.date == sunrise.addingTimeInterval(1) }, "no redraw as the night turns over")
        for entry in entries {
            let night = try #require(entry.night)
            #expect(night.park.id == "jotr")
            #expect(Self.expectedDay(jotr.isoDay(night.id), at: entry.date, sunrise: sunrise, before: "2027-03-13", after: "2027-03-14"), "at \(entry.date)")
            #expect(jotr.calendar.component(.hour, from: night.id) == 12, "a night is named by its evening, local noon")
        }
        // After local midnight and before the skipped hour, it is still Saturday's night.
        let afterMidnight = entries.filter { let parts = jotr.calendar.dateComponents([.day, .hour], from: $0.date); return parts.day == 14 && (parts.hour ?? 99) < 3 }
        #expect(afterMidnight.count >= 2)
        #expect(afterMidnight.allSatisfy { $0.night.map { jotr.isoDay($0.id) } == "2027-03-13" })
    }

    /// Joshua Tree as California falls back (1 AM on November 7, 2027 happens twice): both 1 AM hours
    /// get an entry, both name Saturday's night, and Sunday's begins a second past sunrise.
    @Test func aFaceNamesTheParksNightThroughTheRepeatedHour() throws {
        let jotr = try watchPark("jotr"), now = try instant("2027-11-07T03:15:00Z") // Sat Nov 6, 8:15 PM PDT
        let entries = Self.entries([jotr], from: now)
        Self.expectCoversTheDay(entries, from: now)
        let firstOne = try instant("2027-11-07T08:00:00Z"), secondOne = try instant("2027-11-07T09:00:00Z"), after = try instant("2027-11-07T10:00:00Z")
        let daylight = entries.filter { $0.date >= firstOne && $0.date < secondOne }, standard = entries.filter { $0.date >= secondOne && $0.date < after }
        #expect(!daylight.isEmpty && !standard.isEmpty)
        for entry in daylight + standard {
            #expect(jotr.calendar.component(.hour, from: entry.date) == 1)
            #expect(entry.night.map { jotr.isoDay($0.id) } == "2027-11-06")
        }
        let sunrise = try #require(AstronomyEngine().conditions(for: jotr, on: jotr.currentNight(at: now)).sunrise)
        #expect(entries.contains { $0.date == sunrise.addingTimeInterval(1) })
        for entry in entries {
            let day = try #require(entry.night.map { jotr.isoDay($0.id) })
            #expect(Self.expectedDay(day, at: entry.date, sunrise: sunrise, before: "2027-11-06", after: "2027-11-07"), "at \(entry.date)")
        }
    }

    /// A face weighing parks in two zones (Acadia in Maine, Joshua Tree in California) picks the
    /// darkest at each moment, names that park's own night by its own clock, and redraws at each
    /// park's sunrise, so it never shows one park's night under another's date.
    @Test func eachParkKeepsItsOwnNightAndSunrise() throws {
        let acad = try watchPark("acad"), jotr = try watchPark("jotr"), now = try instant("2027-01-20T04:20:00Z") // 11:20 PM ET
        let entries = Self.entries([acad, jotr], from: now)
        Self.expectCoversTheDay(entries, from: now)
        for entry in entries {
            let night = try #require(entry.night)
            #expect(night.id == night.park.currentNight(at: entry.date), "\(night.park.id) at \(entry.date)")
        }
        let dates = Set(entries.map(\.date))
        for park in [acad, jotr] {
            let turnovers = park.nightTurnovers(from: now, to: now.addingTimeInterval(86400))
            #expect(!turnovers.isEmpty && turnovers.allSatisfy { dates.contains($0) }, "\(park.id)'s sunrise")
        }
        // Control: the turnover check sees a missing redraw.
        let onlyNow: Set<Date> = [now]
        #expect(!acad.nightTurnovers(from: now, to: now.addingTimeInterval(86400)).allSatisfy { onlyNow.contains($0) })
    }

    // MARK: What a face says

    /// Before the watch app has written anything, a face shows no night and no next moment, still
    /// redraws hourly (so it fills in once the iPhone sends), and takes the wearer's red.
    @Test func withNoSnapshotAFaceShowsNoNightAndKeepsRedrawing() throws {
        let now = try instant("2027-03-14T04:15:00Z")
        let entries = WatchTimeline.entries(from: now, snapshot: nil, look: Self.plain)
        #expect(entries.count == 25, "now and every hour of the day")
        Self.expectCoversTheDay(entries, from: now)
        #expect(entries.allSatisfy { $0.night == nil && $0.next == nil && $0.rank == nil && $0.closure == nil && !$0.cloudsOld && $0.notes.isEmpty })
        #expect(entries.allSatisfy { !$0.nightVision })
        #expect(WatchTimeline.entries(from: now, snapshot: nil, look: .red).allSatisfy { $0.nightVision })
        // The versions note does not need a night: it is about the data.
        #expect(WatchTimeline.entries(from: now, snapshot: nil, look: Self.plain, dataDiffers: true).allSatisfy { $0.notes == [.versionsDiffer] })
    }

    /// A forecast turns old 36 hours after it was issued, and the face says so from that very moment
    /// (an entry is made there): "No recent forecast", or, with Cloud forecasts off on the iPhone,
    /// that the switch is off, never asking to refresh what the iPhone will not fetch.
    @Test func anOldForecastIsSaidOnTimeAndNamesTheSwitchWhenOff() throws {
        let jotr = try watchPark("jotr"), now = try instant("2027-03-14T04:15:00Z")
        let issued = now.addingTimeInterval(-30*3600), turnsOld = issued.addingTimeInterval(Forecast.recentFor)
        let forecasts = ["jotr": hourlyForecast(updated: issued, start: now.addingTimeInterval(-2*3600), hours: 72)]
        for off in [false, true] {
            let entries = Self.entries([jotr], from: now, forecasts: forecasts, forecastsOff: off)
            Self.expectCoversTheDay(entries, from: now)
            #expect(entries.contains { $0.date == turnsOld }, "no entry as the forecast turns old")
            for entry in entries {
                let old = entry.date >= turnsOld
                #expect(entry.cloudsOld == old, "at \(entry.date)")
                #expect(entry.notes == (old ? [off ? .forecastsOff : .oldForecast] : []), "at \(entry.date)")
            }
        }
    }

    /// Denali at midsummer has no true darkness: the face says so first, then that the iPhone's
    /// data differs, then the old forecast, in that order.
    @Test func notesComeInTheirOrder() throws {
        let dena = try watchPark("dena"), now = try instant("2027-06-21T08:00:00Z") // midnight in Alaska
        let forecasts = ["dena": hourlyForecast(updated: now.addingTimeInterval(-48*3600), start: now.addingTimeInterval(-50*3600), hours: 96)]
        let entry = try #require(Self.entries([dena], from: now, forecasts: forecasts, dataDiffers: true).first)
        #expect(entry.night?.sky.darkHours == 0)
        #expect(entry.notes == [.noDarkness, .versionsDiffer, .oldForecast])
    }

    /// What the iPhone last sent about the parks' alerts, with nothing else in it.
    static func alerts(_ closures: [String: String] = [:], dangers: [String: String] = [:], off: Bool = false, checked: [String]? = nil, now: Date) -> WatchContext {
        WatchContext(sent: now, savedParkIDs: ["jotr"], homeParkID: "jotr", nightVision: false, forecasts: [:], closures: closures,
                     alertsOff: off, checkedParkIDs: checked, dangers: dangers)
    }
    static let heat = "Extreme heat. Avoid hiking after 10 a.m."

    /// A danger alert the iPhone sent leads every entry's notes, ahead of no true darkness and the
    /// data, until a closure stands: the closure has its own line, and the danger gives way to it.
    @Test func aDangerAlertLeadsTheNotesUntilAClosureStands() throws {
        let jotr = try watchPark("jotr"), now = try instant("2027-03-14T04:15:00Z")
        let sent = Self.alerts(dangers: ["jotr": Self.heat], checked: ["jotr"], now: now)
        let entries = Self.entries([jotr], from: now, dataDiffers: true, alerts: sent)
        #expect(!entries.isEmpty && entries.allSatisfy { $0.shownDanger == Self.heat && $0.notes == [.danger(Self.heat), .versionsDiffer] })
        // Where the face cannot draw it whole, its glyph is not the closure's.
        #expect(DangerLine.symbol != ClosureLine.symbol)
        let road = "Keys View Road closed"
        let closed = Self.entries([jotr], from: now, closures: ["jotr": road], alerts: Self.alerts(["jotr": road], dangers: ["jotr": Self.heat], checked: ["jotr"], now: now))
        #expect(closed.allSatisfy { $0.closure == road && $0.shownDanger == nil && $0.notes.isEmpty })
        // Another park's alert is not this one's.
        let elsewhere = Self.entries([jotr], from: now, alerts: Self.alerts(dangers: ["deva": Self.heat], checked: ["jotr", "deva"], now: now))
        #expect(elsewhere.allSatisfy { $0.shownDanger == nil && $0.notes.isEmpty })
        // Denali at midsummer: safety first, then why the score is low.
        let dena = try watchPark("dena"), june = try instant("2027-06-21T08:00:00Z")
        let bright = try #require(Self.entries([dena], from: june, alerts: Self.alerts(dangers: ["dena": Self.heat], checked: ["dena"], now: june)).first)
        #expect(bright.notes == [.danger(Self.heat), .noDarkness])
    }

    /// No closure never reads as "nothing closed": a face says its park's closures were not checked
    /// when the iPhone's park alerts are off or its last update did not cover the park, and nothing
    /// when it did, when a closure stands, or when an older iPhone does not say.
    @Test func aFaceSaysWhenClosuresWereNotChecked() throws {
        let jotr = try watchPark("jotr"), now = try instant("2027-03-14T04:15:00Z")
        func notes(_ alerts: WatchContext?, closures: [String: String] = [:]) -> [FaceNote]? {
            Self.entries([jotr], from: now, closures: closures, alerts: alerts).first?.notes
        }
        #expect(notes(Self.alerts(off: true, now: now)) == [.unchecked])
        #expect(notes(Self.alerts(checked: ["deva"], now: now)) == [.unchecked])
        #expect(notes(Self.alerts(checked: ["jotr"], now: now)) == [])
        #expect(notes(Self.alerts(now: now)) == [])
        #expect(notes(nil) == [])
        let road = ["jotr": "Keys View Road closed"]
        #expect(notes(Self.alerts(road, off: true, now: now), closures: road) == [])
    }

    /// Siri on the wrist says a danger alert first, in the iPhone's words, with a screen or without,
    /// and the closure instead where one stands.
    @Test func siriOnTheWristSaysADangerAlertFirst() throws {
        let jotr = try watchPark("jotr"), now = try instant("2027-03-14T04:15:00Z")
        let night = try #require(Self.entries([jotr], from: now).first?.night)
        let safety = DangerLine.spoken(Self.heat), road = "Keys View Road closed"
        for voiceOnly in [false, true] {
            let warned = WristTonightAnswer.dialog(night, context: Self.alerts(dangers: ["jotr": Self.heat], checked: ["jotr"], now: now), now: now, voiceOnly: voiceOnly)
            #expect(warned.hasPrefix(safety), "\(warned)")
            let closed = WristTonightAnswer.dialog(night, context: Self.alerts(["jotr": road], dangers: ["jotr": Self.heat], checked: ["jotr"], now: now), now: now, voiceOnly: voiceOnly)
            #expect(closed.hasPrefix(ClosureLine.spoken(road)) && !closed.contains(safety), "\(closed)")
            let quiet = WristTonightAnswer.dialog(night, context: Self.alerts(checked: ["jotr"], now: now), now: now, voiceOnly: voiceOnly)
            #expect(!quiet.contains(safety))
        }
    }

    // MARK: When a timeline ends

    /// A timeline whose followed place changes on its own (Tonight's pick on the iPhone, its night
    /// over) stops there and is asked for again then; otherwise it runs to its last entry, and never
    /// asks again sooner than an hour from now.
    @Test func aTimelineEndsWhereWhatItFollowsChanges() throws {
        let jotr = try watchPark("jotr"), now = try instant("2027-03-14T04:15:00Z")
        let entries = Self.entries([jotr], from: now)
        let last = try #require(entries.last).date
        let until = now.addingTimeInterval(5*3600)
        let cut = WatchTimeline.timeline(entries, now: now, until: until)
        #expect(cut.entries.allSatisfy { $0.date < until })
        #expect(cut.entries.count == entries.filter { $0.date < until }.count)
        #expect(cut.policy == .after(until))
        // Nothing to follow change: to the last entry.
        #expect(WatchTimeline.timeline(entries, now: now, until: nil).policy == .after(last))
        #expect(WatchTimeline.timeline(entries, now: now, until: nil).entries.count == entries.count)
        // A change already past is no reason to end early.
        #expect(WatchTimeline.timeline(entries, now: now, until: now.addingTimeInterval(-60)).policy == .after(last))
        // Only `now`: asked for again in an hour, never at once.
        #expect(WatchTimeline.timeline(Array(entries.prefix(1)), now: now, until: nil).policy == .after(now.addingTimeInterval(3600)))
        #expect(WatchTimeline.timeline([WatchSkyEntry](), now: now, until: nil).policy == .after(now.addingTimeInterval(3600)))
    }
}
