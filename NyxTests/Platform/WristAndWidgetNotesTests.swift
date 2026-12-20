import Foundation
import Testing
import WidgetKit
@testable import Nyx

/// What the wrist and the widgets say beside a score besides the score itself: a park's danger alert
/// on the watch where no closure stands (as iPhone and Vision Pro say it), the iPhone's Cloud
/// forecasts switch named instead of "Open Nyx on iPhone to refresh", closures not checked, an old
/// forecast and no true darkness on the widgets, and the complications reloaded only for what a
/// face reads. The watch and widget views build in their own targets; these are their rules.
@MainActor @Suite struct WristAndWidgetNotesTests {
    private let now = Date(timeIntervalSince1970: 1_791_158_400) // 2026-10-05 00:00 UTC
    private static let danger = "Flash Flood Warning"

    // MARK: Danger alerts on the wrist

    @Test func aDangerAlertStandsOnlyWhereNoClosureDoes() throws {
        let closure = ParkAlert(id: "c1", title: "Keys View Road Closed", description: "", category: "Park Closure")
        let danger = ParkAlert(id: "d1", title: Self.danger, description: "", category: "Danger")
        #expect(AlertRanking.danger([danger]) == danger)
        #expect(AlertRanking.danger([closure, danger]) == nil)
        // The iPhone's own line under the score is the same alert's title.
        let jotr = try park("jotr")
        #expect(AlertRanking.summary([danger], park: jotr) == danger.displayTitle(park: jotr))
    }

    @Test func dangersTravelWithTheContextAndStepAsideForAClosure() throws {
        let context = WatchContext.make(savedParkIDs: ["jotr", "deva"], homeParkID: "jotr", nightVision: false, forecasts: [:],
                                        closures: ["deva": "Badwater Road closed"], checkedParkIDs: ["jotr", "deva"],
                                        dangers: ["jotr": Self.danger, "deva": "Extreme heat"], now: now)
        let decoded = try #require(WatchContext(dictionary: context.dictionary))
        #expect(decoded == context)
        #expect(decoded.dangers == ["jotr": Self.danger])
        #expect(decoded.danger(try park("jotr")) == Self.danger)
        #expect(decoded.danger(try park("deva")) == nil)
        #expect(decoded.checkedParkIDs == ["deva", "jotr"])
    }

    @Test func aParkWhoseDangerDidNotFitIsNotCalledChecked() throws {
        // Larger than the whole context: it cannot travel, so the wrist asks to confirm access instead of saying nothing.
        let huge = String(repeating: "Danger. ", count: WatchContext.byteBudget/4)
        let context = WatchContext.make(savedParkIDs: ["jotr"], homeParkID: "jotr", nightVision: false, forecasts: [:],
                                        checkedParkIDs: ["jotr", "deva"], dangers: ["jotr": huge, "deva": Self.danger], now: now)
        #expect(context.dangers["jotr"] == nil && context.dangers["deva"] == Self.danger)
        #expect(context.checkedParkIDs == ["deva"])
        #expect(context.alertsNote(try park("jotr")) != nil)
    }

    @Test func aContextFromBeforeDangersAndTheSwitchStillDecodes() throws {
        let context = WatchContext.make(savedParkIDs: ["jotr"], homeParkID: "jotr", nightVision: true, forecasts: [:],
                                        dangers: ["jotr": Self.danger], forecastsOff: true, now: now)
        let data = try #require(context.data)
        var object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object.keys.contains("dangers") && object.keys.contains("forecastsOff"))
        object["dangers"] = nil
        object["forecastsOff"] = nil
        let old = try #require(WatchContext(data: try JSONSerialization.data(withJSONObject: object)))
        #expect(old.dangers.isEmpty && !old.forecastsOff && old.homeParkID == "jotr")
    }

    // MARK: The Cloud forecasts switch on the wrist

    @Test func cloudForecastsOffIsNamedNotRefreshed() throws {
        let jotr = try park("jotr")
        let off = WatchContext.make(savedParkIDs: ["jotr"], homeParkID: "jotr", nightVision: false, forecasts: [:], forecastsOff: true, now: now)
        let source = CloudSource.of(context: off, park: jotr, now: now)
        #expect(source == .forecastsOff)
        #expect(!source.isStale && source.explainsItself)
        #expect(source.line(for: jotr) == String(localized: "Cloud forecasts are off in Nyx on iPhone."))
        // An old forecast kept from before the switch went off names it too.
        let hours = (0..<48).map { now.addingTimeInterval(-3*86400).timeIntervalSince1970 + Double($0)*3600 }
        let old = Forecast(updated: now.addingTimeInterval(-3*86400), times: hours, clouds: hours.map { _ in 20 })
        let kept = WatchContext.make(savedParkIDs: ["jotr"], homeParkID: "jotr", nightVision: false, forecasts: ["jotr": old], forecastsOff: true,
                                     now: now.addingTimeInterval(-3*86400))
        try #require(kept.forecasts["jotr"] != nil)
        #expect(CloudSource.of(context: kept, park: jotr, now: now) == .forecastsOff)
        // With the switch on, the same context still asks to refresh.
        let on = WatchContext.make(savedParkIDs: ["jotr"], homeParkID: "jotr", nightVision: false, forecasts: [:], now: now)
        #expect(CloudSource.of(context: on, park: jotr, now: now) == .missing(followed: true))
    }

    @Test func facesNameTheSwitchAndPutNoTrueDarknessFirst() {
        #expect(FaceNote.notes(cloudsOld: true, dataDiffers: false, forecastsOff: true) == [.forecastsOff])
        #expect(FaceNote.notes(cloudsOld: true, dataDiffers: true, noDarkness: true) == [.noDarkness, .versionsDiffer, .oldForecast])
        // The night's own spoken words already say there is no true darkness.
        #expect(!FaceNote.noDarkness.spokenAfterSummary && FaceNote.oldForecast.spokenAfterSummary)
        #expect(FaceNote.forecastsOff.spoken(wrist: true) == String(localized: "Cloud forecasts are off in Nyx on iPhone."))
        // The iPhone's own widgets name the app and Your privacy, not "on iPhone".
        #expect(FaceNote.forecastsOff.spoken(wrist: false) == String(localized: "Cloud forecasts are off in Your privacy."))
        #expect(FaceNote.oldForecast.spoken(wrist: false) == Sentences.join([Sentences.end(FaceNote.oldForecast.short), String(localized: "Open Nyx to refresh.")]))
    }

    /// One list and one order for the iPhone's widgets and the watch's faces (P-R2): a danger alert,
    /// no true darkness, closures not checked, versions that differ, then the forecast.
    @Test func everyFaceNoteHasOnePlaceInOneOrder() {
        let all = FaceNote.notes(cloudsOld: true, dataDiffers: true, forecastsOff: false, noDarkness: true, danger: Self.danger, unchecked: true)
        // A park whose danger alert is known was covered by a park update: never both.
        #expect(all == [.danger(Self.danger), .noDarkness, .versionsDiffer, .oldForecast])
        #expect(FaceNote.notes(cloudsOld: true, dataDiffers: true, noDarkness: true, unchecked: true) == [.noDarkness, .unchecked, .versionsDiffer, .oldForecast])
        #expect(FaceNote.notes(cloudsOld: false, dataDiffers: false, unchecked: true) == [.unchecked])
        // Short lines on a face carry no full stop (D-R8); the sentence VoiceOver says keeps it.
        #expect(FaceNote.unchecked.short == String(localized: "Closures not checked"))
        #expect(FaceNote.unchecked.spoken(wrist: true) == String(localized: "Closures not checked."))
        #expect(FaceNote.allShort.allSatisfy { !$0.hasSuffix(".") })
        // A danger alert is said in the night's own words, right after the score: never again after it.
        #expect(!FaceNote.danger(Self.danger).spokenAfterSummary && FaceNote.unchecked.spokenAfterSummary)
        #expect(FaceNote.danger(Self.danger).spoken(wrist: false) == DangerLine.spoken(Self.danger))
        #expect(FaceNote.danger(Self.danger).symbol == DangerLine.symbol && DangerLine.symbol != ClosureLine.symbol)
    }

    // MARK: Danger alerts said as safety

    @Test func aDangerAlertIsSpokenAsASafetyAlertAndKeepsItsTimesWhole() {
        #expect(DangerLine.spoken(Self.danger) == String(localized: "Safety alert: \(Self.danger)"))
        // A clock time never breaks inside on a narrow face: "10 a.m." travels as one.
        #expect(DangerLine.shown("Avoid hiking after 10 a.m. and before 7:30 PM") == "Avoid hiking after 10\u{00A0}a.m. and before 7:30\u{00A0}PM")
        #expect(DangerLine.shown("Avoid hiking after 10am") == "Avoid hiking after 10am")
        // Only a time: "5 amazing views" and "2 miles" keep their spaces.
        #expect(DangerLine.shown("5 amazing views, 2 miles") == "5 amazing views, 2 miles")
    }

    /// Siri's other answers (true darkness, What's up, the best night) and its cards say a danger alert
    /// first too, never beside a closure, and a blank one is no alert.
    @Test func everySpokenAnswerLeadsWithADangerAlertWhereNoClosureStands() throws {
        let jotr = try park("jotr"), closure = "Keys View Road closed"
        let night = NightPlanner(forecasts: [:]).night(jotr, on: jotr.currentNight(at: now), now: now)
        let safety = Sentences.end(DangerLine.spoken(Self.danger)), closed = Sentences.end(ClosureLine.spoken(closure))
        let whatsUp = WhatsUp(park: jotr, sky: night.sky, isTonight: true), best = BestNightSearch.Answer(nights: [night], count: 7)
        for voiceOnly in [false, true] {
            let answers: [(String?, String?) -> String] = [
                { DarkWindowAnswer.dialog(park: jotr, sky: night.sky, closure: $0, danger: $1, voiceOnly: voiceOnly) },
                { WhatsUpAnswer.dialog(whatsUp, park: jotr, closure: $0, danger: $1, voiceOnly: voiceOnly) },
                { BestNightSearch.dialog(best, voiceOnly: voiceOnly, closure: $0, danger: $1) },
                { DarknessAnswer.dialog(night, closure: $0, danger: $1, voiceOnly: voiceOnly) },
                { DarknessSnippetView.spoken(night, closure: $0, danger: $1) },
            ]
            for answer in answers {
                let plain = answer(nil, nil)
                #expect(answer(nil, Self.danger) == Sentences.join([safety, plain]))
                #expect(answer(nil, "  ") == plain)
                #expect(answer(closure, Self.danger) == answer(closure, nil) && answer(closure, Self.danger).hasPrefix(closed))
            }
        }
    }
    /// A park update's danger alert is read where its closure is, and only where no closure stands; under
    /// the score on Vision Pro the access line then leaves it to its own line, and still says an old update is old.
    @Test func aDangerAlertIsReadFromTheSameUpdateAsTheClosure() throws {
        let jotr = try park("jotr"), code = try #require(jotr.nps)
        let danger = ParkAlert(id: "d1", title: Self.danger, description: "", category: "Danger")
        let closure = ParkAlert(id: "c1", title: "Keys View Road closed", description: "", category: "Park Closure")
        let update = ParkAlertsCache(updated: now, alerts: [code: [danger]]), both = ParkAlertsCache(updated: now, alerts: [code: [danger, closure]])
        let words = danger.displayTitle(park: jotr)
        #expect(update.danger(for: jotr) == words && both.danger(for: jotr) == nil)
        #expect(IntentClosure.danger(jotr, shared: nil, enabled: true, cached: { _ in update }) == words)
        #expect(IntentClosure.danger(jotr, shared: nil, enabled: true, cached: { _ in both }) == nil)
        // A copy an older Nyx shared (no `dangers`) from this same update says nothing of danger: the alerts on disk do.
        var shared = SavedSkySnapshot(parks: [jotr], forecasts: [:], closuresUpdated: now)
        #expect(IntentClosure.danger(jotr, shared: shared, enabled: true, cached: { _ in update }) == words)
        shared.dangers = [:]
        #expect(IntentClosure.danger(jotr, shared: shared, enabled: true, cached: { _ in update }) == nil)
        #expect(ScoreInputs(alerts: update).accessNote(jotr) == nil)
        #expect(ScoreInputs(alerts: update, alertsBusy: true).accessNote(jotr) == MissingInput.stale(refused: nil))
    }

    /// Siri on every device (P-R1): a closure first, else a danger alert, then the score and the rest;
    /// never both, and never dropped by the voice-only answer.
    @Test func siriSaysADangerAlertAfterAClosureAndBeforeTheRest() throws {
        let jotr = try park("jotr")
        let night = NightPlanner(forecasts: [:]).night(jotr, on: jotr.currentNight(at: now), now: now)
        let safety = Sentences.end(DangerLine.spoken(Self.danger))
        for voiceOnly in [false, true] {
            let spoken = TonightAnswer(night: night, danger: Self.danger).dialog(voiceOnly: voiceOnly)
            #expect(spoken.hasPrefix(safety), "\(spoken)")
            let closed = TonightAnswer(night: night, closure: "Keys View Road closed", danger: Self.danger).dialog(voiceOnly: voiceOnly)
            #expect(closed.hasPrefix(Sentences.end(ClosureLine.spoken("Keys View Road closed"))) && !closed.contains(DangerLine.spoken(Self.danger)))
        }
        // The iPhone and Vision Pro read it from the last park update (`ScoreInputs.answer`).
        let alert = ParkAlert(id: "d1", title: Self.danger, description: "", category: "Danger")
        let cache = ParkAlertsCache(updated: now, alerts: ["jotr": [alert]])
        let inputs = ScoreInputs(alerts: cache)
        #expect(inputs.danger(jotr) == alert.displayTitle(park: jotr))
        #expect(inputs.answer(night, closure: nil).dialog().hasPrefix(Sentences.end(DangerLine.spoken(alert.displayTitle(park: jotr)))))
        #expect(!inputs.answer(night, closure: "Keys View Road closed").dialog().contains(DangerLine.spoken(alert.displayTitle(park: jotr))))
        // The widgets and complications say it in the night's own words, where a closure would be.
        let summary = night.widgetSummary(closure: nil, danger: Self.danger)
        #expect(summary.hasPrefix(Sentences.join([String(localized: "\(jotr.shortName), \(night.score.value) out of 100, \(night.score.band.label)."), safety])))
    }

    @Test func aWidgetShowsADangerAlertAsItsFirstNote() throws {
        let jotr = try park("jotr")
        var snapshot = SavedSkySnapshot(parks: [jotr], forecasts: [:])
        snapshot.dangers = ["jotr": Self.danger]
        var builder = TonightTimeline(snapshot: snapshot, large: false)
        let entry = builder.entry(at: now)
        let night = try #require(entry.night)
        #expect(entry.danger == Self.danger)
        #expect(entry.notes(night).first == .danger(Self.danger))
        let spoken = TonightWidgetView.summary(night, entry: entry, family: .accessoryCircular)
        #expect(spoken.components(separatedBy: DangerLine.spoken(Self.danger)).count == 2, "said once: \(spoken)")
        // A closure stands instead, alone; the snapshot round trip keeps the dangers, an older one decodes without them.
        snapshot.closures["jotr"] = "Keys View Road closed"
        var closed = TonightTimeline(snapshot: snapshot, large: false)
        let closedEntry = closed.entry(at: now)
        #expect(closedEntry.danger == nil && !closedEntry.notes(night).contains(.danger(Self.danger)))
        let decoded = try JSONDecoder().decode(SavedSkySnapshot.self, from: try JSONEncoder().encode(snapshot))
        #expect(decoded.dangers == ["jotr": Self.danger] && decoded.version == SavedSkySnapshot.currentVersion)
        var object = try #require(try JSONSerialization.jsonObject(with: try JSONEncoder().encode(snapshot)) as? [String: Any])
        object["dangers"] = nil
        let older = try JSONDecoder().decode(SavedSkySnapshot.self, from: try JSONSerialization.data(withJSONObject: object))
        #expect(older.dangers == nil && older.danger(jotr) == nil)
    }

    /// B-R6: before the app has written any snapshot, a widget set to a national park says its closures
    /// are not checked; a place the Park Service does not run never does.
    @Test func aWidgetWithNoSnapshotCallsAParksClosuresUnchecked() throws {
        let jotr = try park("jotr")
        var builder = TonightTimeline(snapshot: nil, large: false, pinned: jotr)
        let entry = builder.entry(at: now)
        let night = try #require(entry.night)
        #expect(entry.unchecked && entry.notes(night).contains(.unchecked))
        var object = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(jotr)) as? [String: Any])
        object["id"] = Park.spotPrefix+"test"
        object["nps"] = nil; object["apiCode"] = nil // the same code under its older name
        let spot = try JSONDecoder().decode(Park.self, from: JSONSerialization.data(withJSONObject: object))
        var yard = TonightTimeline(snapshot: nil, large: false, pinned: spot)
        let own = yard.entry(at: now)
        #expect(own.night != nil && !own.unchecked)
    }

    /// B-R8: the widget's timeline has an entry at the moment its forecast turns old, as the watch's faces do.
    @Test func aWidgetRedrawsWhenItsForecastTurnsOld() throws {
        let jotr = try park("jotr")
        let issued = now.addingTimeInterval(-30*3600)
        let hours = (0..<240).map { issued.timeIntervalSince1970 + Double($0)*3600 }
        let snapshot = SavedSkySnapshot(parks: [jotr], forecasts: ["jotr": Forecast(updated: issued, times: hours, clouds: hours.map { _ in 10 })])
        var builder = TonightTimeline(snapshot: snapshot, large: false)
        let turns = issued.addingTimeInterval(CloudSource.lifetime)
        #expect(builder.ageMoments(from: now, to: now.addingTimeInterval(86400)) == [turns])
        #expect(builder.ageMoments(from: turns, to: now.addingTimeInterval(86400)).isEmpty)
        let before = builder.entry(at: turns.addingTimeInterval(-1)), after = builder.entry(at: turns)
        #expect(!before.cloudsOld && after.cloudsOld)
    }

    /// The watch's faces say "Closures not checked" as the iPhone's widgets do, from what the iPhone sent.
    @Test func theWristKnowsWhenClosuresWereNotChecked() throws {
        let jotr = try park("jotr"), deva = try park("deva")
        let some = WatchContext.make(savedParkIDs: ["jotr", "deva"], homeParkID: "jotr", nightVision: false, forecasts: [:],
                                     closures: ["deva": "Badwater Road closed"], checkedParkIDs: ["deva"], now: now)
        #expect(some.closuresUnchecked(jotr) && !some.closuresUnchecked(deva))
        let off = WatchContext.make(savedParkIDs: ["jotr"], homeParkID: "jotr", nightVision: false, forecasts: [:], alertsOff: true, now: now)
        #expect(off.closuresUnchecked(jotr))
        // Switched off after an update that covered the park: the widget beside it is silent, so the faces are too.
        let offLater = WatchContext.make(savedParkIDs: ["jotr"], homeParkID: "jotr", nightVision: false, forecasts: [:], alertsOff: true,
                                         checkedParkIDs: ["jotr"], now: now)
        var widget = SavedSkySnapshot(parks: [jotr], forecasts: [:], closuresUpdated: now)
        widget.checkedParkIDs = ["jotr"]
        #expect(!widget.closuresUnchecked(jotr) && offLater.closuresUnchecked(jotr) == widget.closuresUnchecked(jotr))
        #expect(offLater.alertsNote(jotr) == MissingInput.alertsOff)
        // An earlier update's alerts while the Park Service is busy were checked: the app's line says the rest.
        let busy = WatchContext.make(savedParkIDs: ["jotr"], homeParkID: "jotr", nightVision: false, forecasts: [:], checkedParkIDs: ["jotr"],
                                     alertsBusy: true, now: now)
        #expect(busy.alertsNote(jotr) != nil && !busy.closuresUnchecked(jotr))
        // An older iPhone that names no checked parks: nothing is said, as before.
        let older = WatchContext.make(savedParkIDs: ["jotr"], homeParkID: "jotr", nightVision: false, forecasts: [:], now: now)
        #expect(!older.closuresUnchecked(jotr))
    }

    // MARK: What makes the complications reload

    @Test func onlyWhatAFaceReadsReloadsTheComplications() throws {
        let base = WatchContext.make(savedParkIDs: ["jotr"], homeParkID: "jotr", nightVision: false, forecasts: [:],
                                     closures: ["deva": "Badwater Road closed"], tonightParkID: "jotr", tonightNight: "2026-10-04", now: now)
        // Sent again later, or with only what the app reads changed: the same faces.
        let resent = WatchContext.make(savedParkIDs: ["jotr"], homeParkID: "jotr", nightVision: false, forecasts: [:],
                                       closures: ["deva": "Badwater Road closed"], tonightParkID: "jotr", tonightNight: "2026-10-04",
                                       smokeOff: true, alertsBusy: true, now: now.addingTimeInterval(600))
        #expect(base != resent)
        #expect(resent.readsSameOnFaces(as: base))
        // A danger alert, the park alerts switch or the parks an update covered: the faces' notes change.
        func alerted(off: Bool = false, checked: Set<String>? = nil, dangers: [String: String] = [:]) -> WatchContext {
            WatchContext.make(savedParkIDs: ["jotr"], homeParkID: "jotr", nightVision: false, forecasts: [:],
                              closures: ["deva": "Badwater Road closed"], tonightParkID: "jotr", tonightNight: "2026-10-04", alertsOff: off,
                              checkedParkIDs: checked, dangers: dangers, now: now)
        }
        #expect(alerted().readsSameOnFaces(as: base))
        #expect(!alerted(dangers: ["jotr": Self.danger]).readsSameOnFaces(as: base))
        #expect(!alerted(off: true).readsSameOnFaces(as: base))
        #expect(!alerted(checked: ["jotr"]).readsSameOnFaces(as: base))
        // A closure, the night-vision switch, the saved places or the forecasts switch: the faces change.
        let closed = WatchContext.make(savedParkIDs: ["jotr"], homeParkID: "jotr", nightVision: false, forecasts: [:],
                                       closures: ["jotr": "Keys View Road closed"], tonightParkID: "jotr", tonightNight: "2026-10-04", now: now)
        #expect(!closed.readsSameOnFaces(as: base))
        let red = WatchContext.make(savedParkIDs: ["jotr"], homeParkID: "jotr", nightVision: true, forecasts: [:],
                                    closures: ["deva": "Badwater Road closed"], tonightParkID: "jotr", tonightNight: "2026-10-04", now: now)
        #expect(!red.readsSameOnFaces(as: base))
        let off = WatchContext.make(savedParkIDs: ["jotr"], homeParkID: "jotr", nightVision: false, forecasts: [:],
                                    closures: ["deva": "Badwater Road closed"], tonightParkID: "jotr", tonightNight: "2026-10-04", forecastsOff: true, now: now)
        #expect(!off.readsSameOnFaces(as: base))
        let saved = WatchContext.make(savedParkIDs: ["jotr", "deva"], homeParkID: "jotr", nightVision: false, forecasts: [:],
                                      closures: ["deva": "Badwater Road closed"], tonightParkID: "jotr", tonightNight: "2026-10-04", now: now)
        #expect(!saved.readsSameOnFaces(as: base))
    }

    @Test func anOlderIPhonesPickWithoutItsNightReloadsWhenSentAgain() {
        // Without the night, the moment sent stands in for it (`stillPicks`), so the face reads it.
        let first = WatchContext(sent: now, savedParkIDs: ["jotr"], homeParkID: "jotr", nightVision: false, forecasts: [:], tonightParkID: "deva")
        let later = WatchContext(sent: now.addingTimeInterval(86400), savedParkIDs: ["jotr"], homeParkID: "jotr", nightVision: false, forecasts: [:], tonightParkID: "deva")
        #expect(!later.readsSameOnFaces(as: first))
    }

    // MARK: The widgets' notes

    @Test func closuresUncheckedFollowsTheLastParkUpdate() throws {
        let jotr = try park("jotr"), deva = try park("deva")
        var snapshot = SavedSkySnapshot(parks: [jotr, deva], forecasts: [:])
        // No park update at all, from an iPhone that names no checked parks.
        #expect(snapshot.closuresUnchecked(jotr))
        snapshot.closuresUpdated = now
        #expect(!snapshot.closuresUnchecked(jotr))
        // The update covered Death Valley only.
        snapshot.checkedParkIDs = ["deva"]
        #expect(snapshot.closuresUnchecked(jotr) && !snapshot.closuresUnchecked(deva))
        // A closure stands beside the score: it was checked.
        snapshot.closures["jotr"] = "Keys View Road closed"
        #expect(!snapshot.closuresUnchecked(jotr))
        // A round trip keeps both new fields; a snapshot without them still decodes.
        snapshot.forecastsOff = true
        let decoded = try JSONDecoder().decode(SavedSkySnapshot.self, from: try JSONEncoder().encode(snapshot))
        #expect(decoded.checkedParkIDs == ["deva"] && decoded.forecastsOff == true)
    }

    @Test func aWidgetSaysClosuresAreNotChecked() throws {
        let jotr = try park("jotr")
        var builder = TonightTimeline(snapshot: SavedSkySnapshot(parks: [jotr], forecasts: [:]), large: false)
        let entry = builder.entry(at: now)
        let night = try #require(entry.night)
        #expect(entry.unchecked)
        #expect(entry.notes(night) == [.unchecked])
        #expect(TonightWidgetView.summary(night, entry: entry, family: .systemSmall).contains(String(localized: "Closures not checked.")))
        #expect(FaceNote.unchecked.short == String(localized: "Closures not checked"))
        var checked = SavedSkySnapshot(parks: [jotr], forecasts: [:])
        checked.checkedParkIDs = ["jotr"]
        var covered = TonightTimeline(snapshot: checked, large: false)
        #expect(!covered.entry(at: now).unchecked)
    }

    @Test func aWidgetSaysItsForecastIsOld() throws {
        let jotr = try park("jotr")
        let issued = now.addingTimeInterval(-2*86400)
        let hours = (0..<240).map { issued.timeIntervalSince1970 + Double($0)*3600 }
        var snapshot = SavedSkySnapshot(parks: [jotr], forecasts: ["jotr": Forecast(updated: issued, times: hours, clouds: hours.map { _ in 10 })])
        snapshot.checkedParkIDs = ["jotr"]
        var builder = TonightTimeline(snapshot: snapshot, large: false)
        let entry = builder.entry(at: now)
        let night = try #require(entry.night)
        #expect(entry.cloudsOld && entry.notes(night) == [.oldForecast])
        let spoken = TonightWidgetView.summary(night, entry: entry, family: .accessoryCircular)
        #expect(spoken.contains(String(localized: "Open Nyx to refresh.")))
        // With Cloud forecasts off, the switch is named instead.
        snapshot.forecastsOff = true
        var off = TonightTimeline(snapshot: snapshot, large: false)
        let offEntry = off.entry(at: now)
        #expect(offEntry.notes(night) == [.forecastsOff])
        #expect(TonightWidgetView.summary(night, entry: offEntry, family: .accessoryCircular).contains(String(localized: "Cloud forecasts are off in Your privacy.")))
        // A fresh forecast says nothing.
        let fresh = SavedSkySnapshot(parks: [jotr], forecasts: ["jotr": Forecast(updated: now, times: hours, clouds: hours.map { _ in 10 })])
        var current = TonightTimeline(snapshot: fresh, large: false)
        #expect(!current.entry(at: now).cloudsOld)
    }

    @Test func aWidgetNotesNoTrueDarkness() throws {
        let dena = try park("dena")
        let june = try #require(dena.calendar.date(from: DateComponents(year: 2026, month: 6, day: 20, hour: 22)))
        var snapshot = SavedSkySnapshot(parks: [dena], forecasts: [:])
        snapshot.checkedParkIDs = ["dena"]
        var builder = TonightTimeline(snapshot: snapshot, large: false)
        let entry = builder.entry(at: june)
        let night = try #require(entry.night)
        #expect(night.sky.darkHours == 0)
        #expect(entry.notes(night) == [.noDarkness])
        // No true darkness leads, as on the watch's faces, before closures not checked.
        var unchecked = TonightTimeline(snapshot: SavedSkySnapshot(parks: [dena], forecasts: [:]), large: false)
        #expect(unchecked.entry(at: june).notes(night) == [.noDarkness, .unchecked])
        #expect(FaceNote.noDarkness.short == String(localized: "No true darkness"))
        // Spoken by the night's own words (`Night.widgetSummary`), never twice.
        #expect(!FaceNote.noDarkness.spokenAfterSummary)
    }
}
private extension FaceNote {
    /// Every note's short line, a danger alert's with an illustrative headline.
    static var allShort: [String] { [FaceNote.noDarkness, .unchecked, .versionsDiffer, .oldForecast, .forecastsOff].map(\.short) }
}
