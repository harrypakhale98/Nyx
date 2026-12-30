import Foundation
import CoreLocation
import SwiftUI
import Testing
import WidgetKit
@testable import NyxWatch

/// The complications' timelines (`WatchTimeline.entries`, `WatchTimeline.timeline`): a face redraws
/// in time order through the whole day it was asked for, with no hole where a clock skips an hour
/// or repeats one; at every moment it names the night someone standing in the park is in (still last
/// night after local midnight, tonight from a second past sunrise, the park's own sunrise and zone);
/// and beneath the score it says a danger alert where no closure stands, or that closures were not
/// checked, then what the score rests on: no true darkness, versions that differ, an old forecast, or the iPhone's
/// Cloud forecasts switch.
@Suite struct ComplicationTimelineTests {
    static let plain = WristLook(choice: .standard, phone: nil)

    static func entries(_ parks: [Park], from now: Date, forecasts: [String: Forecast] = [:], look: WristLook = plain,
                        dataDiffers: Bool = false, forecastsOff: Bool = false, closures: [String: String] = [:], alerts: WatchContext? = nil, live: Bool = false) -> [WatchSkyEntry] {
        var snapshot = SavedSkySnapshot(parks: parks, forecasts: forecasts)
        snapshot.closures = closures
        return WatchTimeline.entries(from: now, snapshot: snapshot, look: look, dataDiffers: dataDiffers, forecastsOff: forecastsOff, alerts: alerts, live: live)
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

    /// Denali at midsummer has no true darkness: the face says so with the score, then that the iPhone's
    /// data differs, then the old forecast, in that order.
    @Test func notesComeInTheirOrder() throws {
        let dena = try watchPark("dena"), now = try instant("2027-06-21T08:00:00Z") // midnight in Alaska
        let forecasts = ["dena": hourlyForecast(updated: now.addingTimeInterval(-48*3600), start: now.addingTimeInterval(-50*3600), hours: 96)]
        let entry = try #require(Self.entries([dena], from: now, forecasts: forecasts, dataDiffers: true).first)
        #expect(entry.night?.sky.darkHours == 0)
        #expect(entry.night?.faceShortBand == String(localized: "No true darkness") && entry.notes == [.versionsDiffer, .oldForecast])
    }

    /// At the largest text the week says once, above its nights, what they all rest on (W7), and
    /// under each night only where they differ.
    @Test func theWeekSaysASharedBasisOnce() throws {
        let jotr = try watchPark("jotr"), now = try instant("2026-12-10T06:00:00Z")
        func week(_ forecast: Forecast?) -> [Night] {
            (0..<7).map { WatchSky.night(jotr, evening: jotr.date(jotr.currentNight(at: now), addingDays: $0), forecast: forecast, detail: nil, now: now) }
        }
        let none = week(nil)
        #expect(none.first?.standaloneBasisLabel != nil && WeekPage.sharedBasis(none) == none.first?.standaloneBasisLabel)
        // Three nights of forecast, then none: each night keeps its own line.
        #expect(WeekPage.sharedBasis(week(hourlyForecast(updated: now, start: now.addingTimeInterval(-6*3600), hours: 78))) == nil)
    }

    /// R5, W6: at Denali in June, closures not checked: the note's line goes to access, and why the score
    /// is low stands with the score, so neither pushes the other off. Whether the iPhone's update missed the park or it has never sent anything.
    @Test func closuresNotCheckedAndNoTrueDarknessBothStand() throws {
        let dena = try watchPark("dena"), june = try instant("2027-06-21T08:00:00Z")
        for alerts in [Self.alerts(checked: ["deva"], now: june), nil] {
            let entry = try #require(Self.entries([dena], from: june, alerts: alerts, live: true).first)
            #expect(entry.night?.sky.darkHours == 0)
            #expect(entry.notes == [.unchecked] && entry.night?.faceShortBand == String(localized: "No true darkness"))
        }
    }

    /// B4-5: a watch that has never heard from the iPhone says its park's closures were not checked, on
    /// every entry of a face someone wears, in the app's own line and from Siri; never in the gallery, a
    /// placeholder or a preview, nor at a place the Park Service does not run.
    @Test func aWatchThatNeverHeardFromTheIPhoneSaysClosuresAreNotChecked() throws {
        let jotr = try watchPark("jotr"), now = try instant("2027-03-14T04:15:00Z")
        let worn = Self.entries([jotr], from: now, live: true)
        #expect(!worn.isEmpty && worn.allSatisfy { $0.notes == [.unchecked] })
        #expect(Self.entries([jotr], from: now).allSatisfy { $0.notes.isEmpty })
        let access = MissingInput.unchecked(busy: false)
        #expect(WatchContext.alertsNote(jotr, from: nil) == access && WatchContext.closuresUnchecked(jotr, from: nil))
        let night = try #require(worn.first?.night)
        #expect(WristTonightAnswer.dialog(night, context: nil, now: now).contains(access))
        let pin = try spot(from: jotr, id: "pin:test")
        #expect(Self.entries([pin], from: now, live: true).allSatisfy { $0.notes.isEmpty })
        #expect(WatchContext.alertsNote(pin, from: nil) == nil && !WatchContext.closuresUnchecked(pin, from: nil))
        // With a context, its own answer, unchanged.
        let sent = Self.alerts(checked: ["jotr"], now: now)
        #expect(WatchContext.alertsNote(jotr, from: sent) == nil && Self.entries([jotr], from: now, alerts: sent, live: true).allSatisfy { $0.notes.isEmpty })
    }

    /// B4-6: a saved spot's old forecast asks for no refresh while the iPhone's "Clouds at your saved
    /// spots" is off; a park's still does.
    @Test(.enabled(if: inEnglish, "Reads the English words")) func aSpotsOldForecastAsksForNothingWhileItsSwitchIsOff() throws {
        let jotr = try watchPark("jotr"), pin = try spot(from: jotr, id: "pin:test"), now = try instant("2027-03-14T04:15:00Z")
        let old = hourlyForecast(updated: now.addingTimeInterval(-48*3600), start: now.addingTimeInterval(-50*3600), hours: 96)
        func notes(_ place: Park, off: Bool) -> [FaceNote]? {
            let sent = WatchContext(sent: now, savedParkIDs: [place.id], homeParkID: "jotr", nightVision: false, forecasts: [:], spotForecastsOff: off, checkedParkIDs: ["jotr"])
            return Self.entries([place], from: now, forecasts: [place.id: old], alerts: sent, live: true).first?.notes
        }
        #expect(notes(pin, off: true) == [.oldSpotForecast])
        #expect(notes(pin, off: false) == [.oldForecast] && notes(jotr, off: true) == [.oldForecast])
        #expect(!FaceNote.oldSpotForecast.spoken(wrist: true).contains("refresh") && FaceNote.oldForecast.spoken(wrist: true).contains("refresh"))
    }

    /// R14: a complication's tap while the dark-adaptation screen is up never changes the page under it
    /// unseen. A running clock keeps its screen and the page waits; with nothing to lose the screen closes.
    @Test func aTapUnderTheAdaptationScreenWaitsForARunningClock() throws {
        let now = try instant("2027-03-14T04:15:00Z")
        func of(_ cover: Bool, minutes: Double?) -> CoveredLink {
            CoveredLink.of(coverUp: cover, clock: minutes.map { AdaptationClock(start: now.addingTimeInterval(-$0*60)) }, now: now)
        }
        #expect(of(true, minutes: 0) == .waits && of(true, minutes: 12) == .waits && of(true, minutes: 29.9) == .waits)
        #expect(of(true, minutes: 30) == .closesCover && of(true, minutes: nil) == .closesCover)
        #expect(of(false, minutes: 12) == .opens && of(false, minutes: nil) == .opens)
    }

    /// The Smart Stack's "at the park" circle is where people stand: the first viewing spot, else the
    /// visitor centre. Denali and Kenai Fjords have no spot, and their own points are wilderness, so
    /// someone at the visitor centre was never inside the circle.
    @Test func atTheParkIsWhereVisitorsStand() throws {
        for id in ["dena", "kefj"] {
            let park = try watchPark(id), site = try #require(park.forecastSite), region = AtPark.region(park)
            #expect(park.viewingSpots.isEmpty && region.contains(CLLocationCoordinate2D(latitude: site.latitude, longitude: site.longitude)), "\(id)")
            #expect(!region.contains(CLLocationCoordinate2D(latitude: park.latitude, longitude: park.longitude)), "\(id)")
        }
        let jotr = try watchPark("jotr"), spot = try #require(jotr.viewingSpots.first), region = AtPark.region(jotr)
        #expect(region.center.latitude == spot.latitude && region.center.longitude == spot.longitude && region.radius == 25_000)
    }

    /// The week's key names the marks the week draws and no others.
    @Test(.enabled(if: inEnglish, "Reads the English words")) func theWeeksKeyNamesOnlyTheMarksShown() throws {
        let jotr = try watchPark("jotr"), now = try instant("2027-03-14T04:15:00Z")
        func week(_ forecast: Forecast?) -> [Night] {
            (0..<7).map { WatchSky.night(jotr, evening: jotr.date(jotr.currentNight(at: now), addingDays: $0), forecast: forecast, detail: nil, now: now) }
        }
        let usual = week(nil)
        try #require(usual.allSatisfy { $0.basis.fill == .hollow })
        #expect(NightMark.weekLegend(usual, ringed: false) == String(localized: "Hollow: usual clouds."))
        #expect(NightMark.weekLegend(usual, ringed: true) == Sentences.join([String(localized: "Hollow: usual clouds."), String(localized: "The ring marks the week's best night.")]))
        let forecast = week(hourlyForecast(updated: now, start: now.addingTimeInterval(-3600), hours: 240))
        let fills = forecast.map(\.basis.fill), key = NightMark.weekLegend(forecast, ringed: false)
        try #require(fills.contains(.full) && fills.contains(.half))
        #expect(key.contains("Solid: forecast.") && key.contains("Half-filled: an early look.") && key.contains("Hollow") == fills.contains(.hollow))
    }

    /// What's up: a planet's row has no figure, since its sentence gives the time, as on the iPhone; the
    /// core's and a shower's keep theirs.
    @Test func aPlanetsRowDoesNotSayItsTimeTwice() throws {
        let jotr = try watchPark("jotr"), now = try instant("2026-12-14T04:15:00Z")
        let night = WatchSky.night(jotr, evening: jotr.currentNight(at: now), forecast: nil, detail: nil, now: now)
        let up = WhatsUp(park: jotr, sky: night.sky, isTonight: true)
        try #require(!up.planets.isEmpty && up.planets.contains { $0.value != nil })
        #expect(up.planets.allSatisfy { $0.figure == nil })
        #expect(up.core.figure == up.core.value && up.shower != nil && up.shower?.figure == up.shower?.value)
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
        #expect(bright.notes == [.danger(Self.heat)] && bright.night?.faceShortBand == String(localized: "No true darkness"))
    }

    /// A park that closes every night says so first on every face, before the closure or the danger alert
    /// the iPhone sent, in the one order (`AccessLine`); a hand-over from before the fact reads as false.
    @Test func aParkThatClosesAtNightSaysSoFirst() throws {
        let whsa = try #require(try ParkData.load().first { $0.id == "whsa" }), now = Date(timeIntervalSince1970: 1_790_000_000), road = "Dunes Drive closed"
        #expect(whsa.closesAtNight)
        func access(_ park: Park, _ closures: [String: String] = [:], _ dangers: [String: String] = [:]) -> [AccessLine]? {
            Self.entries([park], from: now, closures: closures, alerts: WatchContext(sent: now, savedParkIDs: ["whsa"], homeParkID: "whsa", nightVision: false, forecasts: [:],
                                                                                    closures: closures, checkedParkIDs: ["whsa"], dangers: dangers)).first?.access
        }
        #expect(access(whsa) == [.closesAtNight])
        #expect(access(whsa, ["whsa": road]) == [.closesAtNight, .closure(road)])
        #expect(access(whsa, [:], ["whsa": Self.heat]) == [.closesAtNight, .danger(Self.heat)])
        // Saved on the watch before the fact was sent: the key is missing, never a failure.
        var fields = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(SavedSkySnapshot(parks: [whsa], forecasts: [:]))) as? [String: Any])
        var parks = try #require(fields["parks"] as? [[String: Any]])
        #expect(parks[0].removeValue(forKey: "closesAtNight") != nil)
        fields["parks"] = parks
        let held = try JSONDecoder().decode(SavedSkySnapshot.self, from: JSONSerialization.data(withJSONObject: fields))
        let old = try #require(held.parks.first)
        #expect(old.id == "whsa" && !old.closesAtNight && access(old) == [] && access(old, ["whsa": road]) == [.closure(road)])
        // A place sent whole in the context, the same way.
        let context = WatchContext(sent: now, savedParkIDs: ["whsa"], homeParkID: "whsa", nightVision: false, forecasts: [:], places: [old])
        #expect(WatchContext(dictionary: context.dictionary)?.places.first?.closesAtNight == false)
    }

    /// Beside a score of 100 on a narrow card, the score gives up a second size before "Closures not checked" is
    /// cut, or "Closes at night" shrinks below three quarters; with no note it never does.
    @MainActor @Test func theScoreGivesWayToANoteThatWouldBeCut() throws {
        func sizes(_ id: String, unchecked: Bool) throws -> Int {
            var cache: [String: SkyConditions] = [:]
            let look = WristLook(choice: .standard, phone: nil)
            let usual = WatchTimeline.entry(at: .now, snapshot: SavedSkySnapshot(parks: [try watchPark(id)], forecasts: [:]), look: look, cache: &cache)
            let plain = try #require(usual.night), full = DarknessScore(value: 100, moonPoints: 40, cloudPoints: 25, bortlePoints: 20, lengthPoints: 15)
            let entry = WatchSkyEntry(date: usual.date, night: Night(park: plain.park, sky: plain.sky, score: full, cloudCover: 0, forecastUpdated: .now), next: usual.next,
                                      nightVision: false, closure: nil, danger: nil, unchecked: unchecked)
            // How far the amber numeral reaches from the leading edge, at each width of card.
            return try Set(stride(from: 110.0, through: 240, by: 5).map { width in
                let renderer = ImageRenderer(content: WatchComplicationView(previewFamily: .accessoryRectangular, entry: entry, clockTimes: true).frame(width: width, height: 72).background(.black))
                renderer.scale = 2
                let image = try #require(renderer.cgImage), space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
                var pixels = [UInt8](repeating: 0, count: image.width*image.height*4)
                let drawn = pixels.withUnsafeMutableBytes { buffer in
                    let context = CGContext(data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width*4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                    context?.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
                    return context != nil
                }
                #expect(drawn)
                return pixels.indices.filter { $0 % 4 == 0 && pixels[$0] > 200 && pixels[$0+2] < 120 }.map { ($0/4) % image.width }.max() ?? 0
            }).count
        }
        #expect(try sizes("jotr", unchecked: true) == 3)
        #expect(try sizes("jotr", unchecked: false) == 1)
        #expect(try sizes("whsa", unchecked: true) <= 3)
    }
    /// At a park that closes every night its line may take two lines, but never the place of a closure or a danger alert:
    /// on every card with room for three lines, a face with one draws more than a face without.
    @MainActor @Test func theClosingLineNeverPushesOutAClosure() throws {
        var cache: [String: SkyConditions] = [:]
        let usual = WatchTimeline.entry(at: .now, snapshot: SavedSkySnapshot(parks: [try watchPark("whsa")], forecasts: [:]), look: WristLook(choice: .standard, phone: nil), cache: &cache)
        func picture(_ width: Double, _ height: Double, closure: String? = nil, danger: String? = nil) throws -> Data {
            let entry = WatchSkyEntry(date: usual.date, night: usual.night, next: nil, nightVision: false, closure: closure, danger: danger, unchecked: false)
            let renderer = ImageRenderer(content: WatchComplicationView(previewFamily: .accessoryRectangular, entry: entry, clockTimes: true).frame(width: width, height: height).background(.black))
            renderer.scale = 2
            let image = try #require(renderer.cgImage), data = try #require(image.dataProvider?.data) as Data
            // The last line alone: where the alert stands.
            return data.suffix(image.bytesPerRow*(image.height/3))
        }
        for (width, height) in [(133.0, 49.0), (146, 52), (154, 56), (157, 52), (165, 60), (175, 60), (130, 59), (191, 81)] {
            let closed = try picture(width, height, closure: "Dunes Drive closed"), other = try picture(width, height, closure: "Road work until spring")
            let heat = try picture(width, height, danger: "Extreme heat"), flood = try picture(width, height, danger: "Flash Flood Warning")
            // Two different alerts draw two different faces only where the alert is drawn.
            #expect(closed != other && heat != flood, "\(width) by \(height)")
        }
    }
    /// "Closes at night" stands only where the whole line does not fit under the park's name: on the narrow card of a
    /// 40 mm watch above a closure, never on a wide one, never on the inline face, which names no park. VoiceOver
    /// always hears the whole line. Two different short forms draw two different faces only where it is drawn.
    @MainActor @Test func theShortClosingLineStandsOnlyWhereTheWholeDoesNotFit() throws {
        var cache: [String: SkyConditions] = [:]
        let usual = WatchTimeline.entry(at: .now, snapshot: SavedSkySnapshot(parks: [try watchPark("whsa")], forecasts: [:]), look: WristLook(choice: .standard, phone: nil), cache: &cache)
        func shortened(_ family: WidgetFamily, _ width: Double, _ height: Double, closure: String? = nil) throws -> Bool {
            let entry = WatchSkyEntry(date: usual.date, night: usual.night, next: usual.next, nightVision: false, closure: closure, danger: nil, unchecked: false)
            let night = try #require(entry.night)
            #expect(WatchComplicationView(previewFamily: family, entry: entry).summary(night).contains(AccessLine.closesAtNight.spoken))
            func picture(_ words: String) throws -> Data {
                let view = WatchComplicationView(previewFamily: family, entry: entry, clockTimes: true, closingShort: words)
                return try #require(ImageRenderer(content: view.frame(width: width, height: height).background(.black)).cgImage?.dataProvider?.data) as Data
            }
            return try picture("Lllll") != picture("Wwwww")
        }
        #expect(try shortened(.accessoryRectangular, 130, 59, closure: "Dunes Drive closed"))
        for closure in [nil, "Dunes Drive closed"] { #expect(try !shortened(.accessoryRectangular, 240, 81, closure: closure)) }
        for width in [60.0, 130, 240] { #expect(try !shortened(.accessoryInline, width, 20)) }
    }
    /// Short of room, "Closes at night" gives way before what the score rests on does ("Estimate", "usual clouds"), and an
    /// alert of one line stands beside both. The same score resting on an early look draws another face only where
    /// that line is drawn.
    @MainActor @Test func theShortClosingLineKeepsWhatTheScoreRestsOn() throws {
        var cache: [String: SkyConditions] = [:]
        let usual = WatchTimeline.entry(at: .now, snapshot: SavedSkySnapshot(parks: [try watchPark("whsa")], forecasts: [:]), look: WristLook(choice: .standard, phone: nil), cache: &cache)
        let plain = try #require(usual.night)
        func picture(_ basis: CloudBasis, _ width: Double, _ height: Double, closure: String?) throws -> Data {
            let score = DarknessScore(value: 56, moonPoints: 20, cloudPoints: 12, bortlePoints: 14, lengthPoints: 10, basis: basis)
            let entry = WatchSkyEntry(date: usual.date, night: Night(park: plain.park, sky: plain.sky, score: score, cloudCover: nil, forecastUpdated: nil), next: nil, nightVision: false, closure: closure, danger: nil, unchecked: false)
            return try #require(ImageRenderer(content: WatchComplicationView(previewFamily: .accessoryRectangular, entry: entry, clockTimes: true).frame(width: width, height: height).background(.black)).cgImage?.dataProvider?.data) as Data
        }
        let early = CloudBasis.blended(weight: 0.5, leadDays: 6)
        for (width, height) in [(133.0, 49.0), (146, 52), (154, 56), (157, 52), (165, 60), (175, 60), (130, 59), (191, 81)] {
            #expect(try picture(.usual, width, height, closure: nil) != picture(early, width, height, closure: nil), "\(width) by \(height)")
        }
        for width in [172.0, 191] { #expect(try picture(.usual, width, 81, closure: "Road") != picture(early, width, 81, closure: "Road"), "\(width) with a closure") }
    }
    /// No closure or danger alert on the rectangular face is drawn under 9 pt or left out for the closing line, on every
    /// Smart Stack card size and at every text size. Measured where it is drawn: two alerts that differ in one letter, "d" for "b" (the same width,
    /// so the face lays out alike), differ over that letter's height, which must reach its height at 9 pt. The closing
    /// line's floor is the same 9 pt of the caption 2 it is set in (`least` in the face).
    @MainActor @Test func anAlertIsNeverDrawnUnderNinePoints() throws {
        func image(_ view: some View) throws -> CGImage { let renderer = ImageRenderer(content: view); renderer.scale = 2; return try #require(renderer.cgImage) }
        func alpha(_ image: CGImage) -> [UInt8] {
            var pixels = [UInt8](repeating: 0, count: image.width*image.height*4)
            pixels.withUnsafeMutableBytes { bytes in
                CGContext(data: bytes.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width*4,
                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            }
            return pixels
        }
        /// The rows of the first run where the two pictures differ.
        func rows(_ a: CGImage, _ b: CGImage) -> Int {
            guard a.width == b.width, a.height == b.height else { return -1 }
            let one = alpha(a), two = alpha(b)
            var run = 0
            for y in 0..<a.height {
                if (0..<a.width).contains(where: { abs(Int(one[(y*a.width+$0)*4+3])-Int(two[(y*a.width+$0)*4+3])) > 76 }) { run += 1 } else if run > 0 { break }
            }
            return run
        }
        func word(_ text: String) throws -> CGImage { try image(Text(text).font(.system(size: 9, weight: .medium)).fixedSize()) }
        let nine = rows(try word("Floob"), try word("Flood"))
        try #require(nine > 0, "b and d set to different widths")
        var cache: [String: SkyConditions] = [:]
        for id in ["whsa", "jotr"] {
            let usual = WatchTimeline.entry(at: .now, snapshot: SavedSkySnapshot(parks: [try watchPark(id)], forecasts: [:]), look: WristLook(choice: .standard, phone: nil), cache: &cache)
            let night = try #require(usual.night)
            for (width, height) in [(133.0, 49.0), (146, 52), (154, 56), (157, 52), (165, 60), (175, 60), (191, 81)] {
                for size in [DynamicTypeSize.xSmall, .large, .xxxLarge, .accessibility3] {
                    // The letter in the first word, so a line cut short is still measured.
                    for (kind, one, two) in [("closure", "Old road closed for missile testing", "Olb road closed for missile testing"),
                                             ("danger", "Flood Warning until 9 p.m.", "Floob Warning until 9 p.m.")] {
                        func face(_ line: String) throws -> CGImage {
                            let entry = WatchSkyEntry(date: usual.date, night: night, next: nil, nightVision: false, closure: kind == "closure" ? line : nil,
                                                      danger: kind == "danger" ? line : nil, unchecked: false)
                            return try image(WatchComplicationView(previewFamily: .accessoryRectangular, entry: entry, clockTimes: true).environment(\.dynamicTypeSize, size).frame(width: width, height: height))
                        }
                        let drawn = rows(try face(one), try face(two))
                        // A closure or danger alert never gives way to the closing line: its first word is drawn.
                        #expect(drawn > 0, "\(id) \(kind) \(width) by \(height) at \(size): its first word is not drawn")
                        #expect(drawn == 0 || drawn >= nine-1, "\(id) \(kind) \(width) by \(height) at \(size): \(drawn) rows, 9 pt is \(nine)")
                    }
                }
            }
        }
    }
    /// A closure's or danger alert's words stay whole wherever they fit at 9 pt or more (`alertSteps`): the next moment, the
    /// notes, the band, "Park closes at night" and then the park's name give way first, and the score never does. Two
    /// alerts that differ only in their last letter, "d" for "b" (the same width, so the face lays out alike), draw two
    /// faces on every Smart Stack card at every text size but those named below.
    @MainActor @Test func anAlertIsWholeWhereverItFitsAtNinePoints() throws {
        var cache: [String: SkyConditions] = [:]
        var cut: [String] = []
        for id in ["whsa", "jotr"] {
            let usual = WatchTimeline.entry(at: .now, snapshot: SavedSkySnapshot(parks: [try watchPark(id)], forecasts: [:]), look: WristLook(choice: .standard, phone: nil), cache: &cache)
            for (width, height) in [(133.0, 49.0), (146, 52), (154, 56), (157, 52), (165, 60), (175, 60), (130, 59), (191, 81)] {
                for size in [DynamicTypeSize.xSmall, .large, .xxxLarge, .accessibility3] {
                    for (kind, one, two) in [("closure", "Kolob Canyons Road closed beyond the trailhead", "Kolob Canyons Road closed beyond the trailheab"),
                                             ("danger", "Flash Flood Warning for the slot canyons and the road", "Flash Flood Warning for the slot canyons and the roab")] {
                        func face(_ line: String) throws -> Data {
                            let entry = WatchSkyEntry(date: usual.date, night: usual.night, next: usual.next, nightVision: false, closure: kind == "closure" ? line : nil,
                                                      danger: kind == "danger" ? line : nil, unchecked: false)
                            let renderer = ImageRenderer(content: WatchComplicationView(previewFamily: .accessoryRectangular, entry: entry, clockTimes: true).environment(\.dynamicTypeSize, size).frame(width: width, height: height).background(.black))
                            renderer.scale = 2
                            return try #require(renderer.cgImage?.dataProvider?.data) as Data
                        }
                        if try face(one) == face(two) { cut.append("\(id) \(kind) \(Int(width))x\(Int(height)) \(size)") }
                    }
                }
            }
        }
        #expect(cut.isEmpty, "cut: \(cut.joined(separator: "; "))")
    }
    /// Beside a closure or danger alert the card gives way in one order, and nothing given way comes back: the next moment,
    /// the notes, the band, "Park closes at night", then the park's name. Every size is 9 pt or more, and the alert is cut
    /// only after every whole layout.
    @MainActor @Test func theCardGivesWayInOneOrderBesideAnAlert() throws {
        for full in [12.0, 14, 16, 20] { for closes in [false, true] { for notes in [0, 1, 2] { for next in [false, true] {
            let steps = WatchComplicationView.alertSteps(full: full, closes: closes, notes: notes, next: next)
            #expect(steps.allSatisfy { $0.point >= 9 && $0.point <= full })
            let whole = Array(steps.prefix { $0.lines == nil })
            #expect(!whole.isEmpty && steps.dropFirst(whole.count).allSatisfy { $0.lines != nil })
            let first = try #require(whole.first)
            #expect(first.next == next && first.notes == notes && first.band && first.name && first.point == full && (first.closing == (closes ? false : nil)))
            for (a, b) in zip(whole, whole.dropFirst()) {
                #expect((a.next || !b.next) && b.notes <= a.notes && (a.band || !b.band) && (a.closing != nil || b.closing == nil) && (a.name || !b.name), "\(a) then \(b)")
            }
            #expect(whole.last?.name == false && whole.last?.band == false && whole.last?.closing == nil)
        } } } }
    }
    /// The Week page never recommends a night above the reason not to go: that the park closes every night, its
    /// closure or danger alert stand before the best night, with the alerts note that explains them. Where none
    /// stands, the note follows the best night.
    @MainActor @Test func theWeekSaysWhatStopsYouBeforeTheBestNight() throws {
        let pefo = try #require(try ParkData.load().first { $0.id == "pefo" }), jotr = try watchPark("jotr"), now = Date(timeIntervalSince1970: 1_790_000_000), road = "Keys View Road closed"
        func words(_ park: Park, _ closures: [String: String] = [:], dangers: [String: String] = [:], checked: [String]) -> [WeekPage.Word] {
            WeekPage.words(park, context: Self.alerts(closures, dangers: dangers, checked: checked, now: now))
        }
        #expect(words(pefo, checked: ["pefo"]) == [.access(.closesAtNight), .best])
        #expect(words(jotr, ["jotr": road], checked: ["jotr"]) == [.access(.closure(road)), .best])
        #expect(words(jotr, dangers: ["jotr": Self.heat], checked: ["jotr"]) == [.access(.danger(Self.heat)), .best])
        #expect(words(jotr, checked: ["jotr"]) == [.best])
        let note = WeekPage.Word.note(MissingInput.unchecked(busy: false))
        #expect(words(pefo, checked: ["jotr"]) == [.access(.closesAtNight), note, .best])
        #expect(words(jotr, checked: ["deva"]) == [.best, note])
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

    // MARK: A place no longer saved

    /// The face that says its place is no longer saved still turns red at dusk and back at dawn, and is asked for again.
    @Test func anUnsavedFaceTurnsRedAtDusk() throws {
        let jotr = try watchPark("jotr"), now = try instant("2027-03-14T19:00:00Z") // noon at Joshua Tree
        let dusk = WristSky.place(latitude: 34.1, longitude: -116.2)
        let night = WatchTimeline.unsaved(from: now, look: WristLook(choice: .automatic, phone: false, dusk: dusk))
        #expect(night.entries.map(\.nightVision) == [false, true, false])
        #expect(night.entries.allSatisfy { $0.unsaved && $0.night == nil } && night.entries.first?.date == now)
        #expect(night.policy == .after(now.addingTimeInterval(86400)))
        // At the same minute as a face that still follows a park.
        let followed = WatchTimeline.entries(from: now, snapshot: SavedSkySnapshot(parks: [jotr], forecasts: [:]), look: WristLook(choice: .automatic, phone: false, dusk: dusk))
        #expect(followed.first { $0.nightVision }?.date == night.entries.first { $0.nightVision }?.date)
        // Before the iPhone has sent a place for dusk, by the watch's own clock: red for some of the day, not all of it.
        let clock = WatchTimeline.unsaved(from: now, look: WristLook(choice: .automatic, phone: false))
        Self.expectCoversTheDay(clock.entries, from: now)
        #expect(Set(clock.entries.map(\.nightVision)) == [true, false])
        // Any other choice holds until something changes it.
        for choice in [PaletteChoice.standard, .red, .phone] {
            let still = WatchTimeline.unsaved(from: now, look: WristLook(choice: choice, phone: false, dusk: dusk))
            #expect(still.entries.count == 1 && still.policy == .never && still.entries.first?.nightVision == (choice == .red), "\(choice)")
        }
    }

    // MARK: What's up

    /// What's up is worked out again when the aurora forecast it holds grows too old to use, so the line does not outlive it.
    @Test func whatsUpDropsAnAuroraForecastWithItsAge() throws {
        let jotr = try watchPark("jotr"), sent = try instant("2027-03-14T19:00:00Z")
        let night = WatchSky.night(jotr, evening: jotr.currentNight(at: sent), forecast: nil, detail: nil, now: sent)
        let outlook = AuroraOutlook(updated: sent, periods: [.init(start: sent, kp: 8, predicted: true)])
        let fresh = WhatsUpPage.key(night, aurora: outlook, now: sent.addingTimeInterval(60))
        #expect(fresh == WhatsUpPage.key(night, aurora: outlook, now: sent.addingTimeInterval(AuroraOutlook.maximumAge-60)))
        #expect(fresh != WhatsUpPage.key(night, aurora: outlook, now: sent.addingTimeInterval(AuroraOutlook.maximumAge+60)))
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
    /// A Moon timeline built before dawn ends a night later than it began: Joshua Tree's of 5 AM on January 16, 2027 still
    /// gives the next rise or set at 3 AM on the 17th, as every entry of any timeline does.
    @Test func theMoonsNextEventLastsTheWholeTimeline() throws {
        let jotr = try watchPark("jotr"), now = try instant("2027-01-16T13:00:00Z") // 5 AM PST
        let entries = WristTimeline.moonEntries(from: now, snapshot: SavedSkySnapshot(parks: [jotr], forecasts: [:]), look: Self.plain)
        let late = try instant("2027-01-17T11:00:00Z") // 3 AM PST
        try #require(entries.contains { $0.date >= late }, "the timeline ends before the hour it is asked about")
        for entry in entries {
            let next = try #require(entry.moon.next, "no next rise or set at \(entry.date)")
            #expect(next.date > entry.date && next.date.timeIntervalSince(entry.date) < 26*3600, "\(entry.date): \(next)")
            // The same event the Moon worked out for that moment alone gives.
            #expect(next == MoonNow(at: entry.date, park: jotr).next, "\(entry.date)")
        }
        // The face still redraws at each rise and set of the day.
        let day = MoonNow.events(at: jotr, around: now).map(\.date).filter { $0 > now && $0 < now.addingTimeInterval(86400) }
        #expect(!day.isEmpty && day.allSatisfy { event in entries.contains { $0.date == event } })
    }
    /// "The Moon sets at 2:14 a.m." never ends in two periods: Spanish closes that sentence with the time.
    @MainActor @Test func theMoonSettingIsSaidWithOneFullStop() throws {
        let park = try #require(try ParkData.load().first { $0.id == "whsa" })
        let sets = try #require(ISO8601DateFormatter().date(from: "2026-12-20T09:14:00Z"))
        let view = NextDarkComplicationView(entry: NextDarkEntry(date: sets.addingTimeInterval(-3600), park: park, moment: .begins(sets, moonset: true), nightVision: false))
        #expect(!view.spoken(park).contains(".."), "\(view.spoken(park))")
        // The Spanish the watch ships, with a time that ends in a period (Spanish set to the United States).
        var clock = Date.FormatStyle(date: .omitted, time: .shortened, locale: Locale(identifier: "es_US"))
        clock.timeZone = park.timeZone
        let time = sets.formatted(clock), spanish = try #require(Bundle.main.path(forResource: "es", ofType: "lproj").flatMap(Bundle.init(path:)))
        let words = spanish.localizedString(forKey: "%@. The Moon sets at %@; truly dark from then.", value: "missing", table: nil)
        let said = String(format: words, park.shortName, time)
        #expect(time.hasSuffix(".") && said.contains(".."), "\(said)")
        #expect(!Sentences.oneStop(said).contains(".."), "\(Sentences.oneStop(said))")
    }
}
