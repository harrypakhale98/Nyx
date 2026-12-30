import Foundation
import Synchronization
import SwiftUI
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

    @Test func facesNameTheSwitch() {
        #expect(FaceNote.notes(cloudsOld: true, dataDiffers: false, forecastsOff: true) == [.forecastsOff])
        #expect(FaceNote.notes(cloudsOld: true, dataDiffers: true) == [.versionsDiffer, .oldForecast])
        #expect(FaceNote.oldForecast.spokenAfterSummary)
        #expect(FaceNote.forecastsOff.spoken(wrist: true) == String(localized: "Cloud forecasts are off in Nyx on iPhone."))
        // The iPhone's own widgets name the app and Your privacy, not "on iPhone".
        #expect(FaceNote.forecastsOff.spoken(wrist: false) == String(localized: "Cloud forecasts are off in Your privacy."))
        #expect(FaceNote.oldForecast.spoken(wrist: false) == Sentences.join([Sentences.end(FaceNote.oldForecast.short), String(localized: "Open Nyx to refresh.")]))
    }

    /// One list and one order for the iPhone's widgets and the watch's faces (P-R2, R5): a danger alert,
    /// closures not checked, versions that differ, then the forecast.
    @Test func everyFaceNoteHasOnePlaceInOneOrder() {
        let all = FaceNote.notes(cloudsOld: true, dataDiffers: true, forecastsOff: false, danger: Self.danger, unchecked: true)
        // A park whose danger alert is known was covered by a park update: never both.
        #expect(all == [.danger(Self.danger), .versionsDiffer, .oldForecast])
        #expect(FaceNote.notes(cloudsOld: true, dataDiffers: true, unchecked: true) == [.unchecked, .versionsDiffer, .oldForecast])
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
        #expect(entry.notes.first == .danger(Self.danger))
        let spoken = TonightWidgetView.summary(night, entry: entry, family: .accessoryCircular)
        #expect(spoken.components(separatedBy: DangerLine.spoken(Self.danger)).count == 2, "said once: \(spoken)")
        // A closure stands instead, alone; the snapshot round trip keeps the dangers, an older one decodes without them.
        snapshot.closures["jotr"] = "Keys View Road closed"
        var closed = TonightTimeline(snapshot: snapshot, large: false)
        let closedEntry = closed.entry(at: now)
        #expect(closedEntry.danger == nil && !closedEntry.notes.contains(.danger(Self.danger)))
        let decoded = try JSONDecoder().decode(SavedSkySnapshot.self, from: try JSONEncoder().encode(snapshot))
        #expect(decoded.dangers == ["jotr": Self.danger] && decoded.version == SavedSkySnapshot.currentVersion)
        var object = try #require(try JSONSerialization.jsonObject(with: try JSONEncoder().encode(snapshot)) as? [String: Any])
        object["dangers"] = nil
        let older = try JSONDecoder().decode(SavedSkySnapshot.self, from: try JSONSerialization.data(withJSONObject: object))
        #expect(older.dangers == nil && older.danger(jotr) == nil)
    }

    /// A widget takes its lines about getting in from the one order (`AccessLine`), and the notes go on after them
    /// without saying any of them again; VoiceOver hears every line once, in that order.
    @Test func aWidgetSaysAParkClosesAtNightFirst() throws {
        let whsa = try park("whsa"), jotr = try park("jotr"), closure = "Dunes Drive closed"
        func entry(_ park: Park, _ closures: [String: String] = [:], _ dangers: [String: String]? = nil) -> TonightEntry {
            var snapshot = SavedSkySnapshot(parks: [park], forecasts: [:], closures: closures)
            snapshot.dangers = dangers
            var builder = TonightTimeline(snapshot: snapshot, large: false)
            return builder.entry(at: now)
        }
        for (entry, access, notes) in [(entry(whsa), [AccessLine.closesAtNight], [FaceNote.unchecked]),
                                       (entry(whsa, ["whsa": closure]), [.closesAtNight, .closure(closure)], []),
                                       (entry(whsa, [:], ["whsa": Self.danger]), [.closesAtNight, .danger(Self.danger)], []),
                                       (entry(jotr, ["jotr": closure]), [.closure(closure)], []), (entry(jotr), [], [.unchecked])] {
            let night = try #require(entry.night)
            #expect(entry.access == access && entry.notes.filter { $0.danger == nil } == notes)
            // With the notes after them, the whole order is the shared one.
            #expect(entry.access+notes.map { AccessLine.unchecked($0.short) } == AccessLine.lines(night.park, closure: entry.closure, danger: entry.shownDanger, unchecked: entry.unchecked ? FaceNote.unchecked.short : nil))
            for family in [WidgetFamily.accessoryInline, .accessoryCircular, .systemSmall] {
                let spoken = TonightWidgetView.summary(night, entry: entry, family: family)
                var rest = spoken[...]
                for line in access {
                    let found = try #require(rest.range(of: line.spoken), "\(line.spoken) in \(spoken)")
                    rest = rest[found.upperBound...]
                    #expect(!rest.contains(line.spoken), "said once: \(spoken)")
                }
            }
        }
    }

    /// The large widget's content stays inside its margins with two lines about getting in above the month, on an
    /// iPhone 12 and on the smallest iPhone: no ink in the 16 pt around it, but for the Moon's glow at the side.
    @Test func theLargeWidgetKeepsItsMargins() throws {
        var snapshot = SavedSkySnapshot(parks: [try park("whsa")], forecasts: [:], closures: ["whsa": "Dunes Drive closed for missile testing"])
        for checked in [["whsa"], []] {
            snapshot.checkedParkIDs = checked
            if checked.isEmpty { snapshot.closures = [:] }
            var builder = TonightTimeline(snapshot: snapshot, large: true)
            let entry = builder.entry(at: now)
            #expect(entry.access.count == (checked.isEmpty ? 1 : 2) && entry.month != nil)
            for size in [CGSize(width: 338, height: 354), CGSize(width: 321, height: 324)] {
                let renderer = ImageRenderer(content: TonightWidgetView(previewFamily: .systemLarge, entry: entry).frame(width: size.width-32, height: size.height-32)
                    .padding(16).frame(width: size.width, height: size.height))
                renderer.scale = 2
                let alpha = try MoonGlyphTests.Alpha(try #require(renderer.cgImage)), margin = 30 // a point of grace: 15 of the 16, at 2x
                let spilt = (0..<alpha.width).filter { x in (0..<margin).contains { alpha(x, $0) > 0.1 || alpha(x, alpha.height-1-$0) > 0.1 } }
                #expect(alpha.width == Int(size.width)*2 && spilt.isEmpty, "\(size), \(entry.access.count) lines: \(spilt.count) columns")
            }
        }
    }

    /// "Closures not checked" is drawn, not only spoken, on the smallest widgets (also with a name on two lines, and
    /// beside a reason that takes two: with smoke in English, alone in German) and on a Lock Screen rectangle whose
    /// band needs two lines (narrow here, as German, Spanish and French are at full width): a face that left it
    /// out would draw the same picture as one whose closures were checked. Not at a park that closes every night:
    /// there the score and "Estimate" are drawn as if closures were checked, and the note is spoken.
    /// It names no English words, so it also holds run in another language.
    @Test func closuresNotCheckedIsNeverLeftOutForTheBasis() throws {
        let issued = now.addingTimeInterval(-14*86400), hours = (-24..<240).map { now.timeIntervalSince1970+Double($0)*3600 }
        let aged = Forecast(updated: issued, times: (0..<240).map { issued.timeIntervalSince1970+Double($0)*3600 }, clouds: Array(repeating: 10, count: 240))
        let smoke = ForecastDetail(air: HourlySeries(updated: now, times: hours, values: ["aerosol_optical_depth": hours.map { _ in 1.5 }]))
        let recent = Forecast(updated: now, times: hours, clouds: hours.map { _ in 5 })
        for id in ["jotr", "blca", "grsm", "whsa"] {
            for (old, smoky, fresh) in [(false, false, false), (true, false, false), (true, true, false), (false, true, true)] {
                func picture(checked: Bool, _ family: WidgetFamily, _ size: CGSize, closure: String? = nil, danger: String? = nil) throws -> Data {
                    var snapshot = SavedSkySnapshot(parks: [try park(id)], forecasts: old ? [id: aged] : fresh ? [id: recent] : [:], closures: closure.map { [id: $0] } ?? [:])
                    snapshot.dangers = danger.map { [id: $0] }
                    if smoky { snapshot.details = [id: smoke] }
                    if checked { snapshot.checkedParkIDs = [id] }
                    var builder = TonightTimeline(snapshot: snapshot, large: false)
                    let entry = builder.entry(at: now), night = try #require(entry.night)
                    // Smoke caps a score at 59 and no lower, so it is not what holds the Smokies' usual clouds down.
                    #expect((night.smokeLabel != nil) == (smoky && (id != "grsm" || fresh)), "\(id) \(night.score.value)")
                    // Where the face has no room left for a word, the summary still says it whole, and always what stops someone.
                    let spoken = TonightWidgetView.summary(night, entry: entry, family: family)
                    for line in [closure.map { AccessLine.closure($0) }, danger.map { AccessLine.danger($0) }].compactMap({ $0 }) { #expect(spoken.contains(line.spoken), "\(spoken)") }
                    // A closure takes the notes' place on every face, so it is not asked about them.
                    if closure == nil {
                        // A danger alert came from a park update, so beside one closures were checked.
                        #expect(entry.unchecked != checked && spoken.contains(FaceNote.unchecked.spoken(wrist: false)) == (!checked && danger == nil), "\(spoken)")
                        #expect((night.cloudReason(entry.notes) != nil) == old && spoken.contains(FaceNote.oldForecast.spoken(wrist: false)) == old, "\(spoken)")
                        if fresh { #expect(night.basis == .forecast) } else { #expect(spoken.contains(try #require(night.basisCaption(opening: !old))), "\(spoken)") }
                    }
                    let renderer = ImageRenderer(content: TonightWidgetView(previewFamily: family, entry: entry).frame(width: size.width, height: size.height))
                    return try #require(renderer.cgImage?.dataProvider?.data) as Data
                }
                for (family, size) in [(WidgetFamily.systemSmall, CGSize(width: 126, height: 126)), (.systemSmall, CGSize(width: 116, height: 116)),
                                       (.accessoryRectangular, CGSize(width: 160, height: 72)), (.accessoryRectangular, CGSize(width: 130, height: 72))] {
                    let same = try picture(checked: true, family, size) == picture(checked: true, family, size)
                    let told = try picture(checked: true, family, size) != picture(checked: false, family, size)
                    #expect(same && told == (id != "whsa"), "\(id) \(family) \(size.width) old \(old) smoky \(smoky)")
                    // What really stops someone is always drawn, there too.
                    let plain = try picture(checked: false, family, size)
                    #expect(try picture(checked: false, family, size, closure: "Dunes Drive closed") != plain)
                    #expect(try picture(checked: false, family, size, danger: Self.danger) != plain)
                }
            }
        }
    }

    /// The short word for what a score rests on is never the band's own word, which stands just above it, and names the
    /// smoke that holds the score down: on a full forecast and on an early look. Nil with neither.
    @Test func theShortBasisNamesTheSmokeAndNeverTheBand() throws {
        let hours = (-24..<240).map { now.timeIntervalSince1970+Double($0)*3600 }
        func week(_ optical: Double) throws -> [Night] {
            var snapshot = SavedSkySnapshot(parks: [try park("yose")], forecasts: ["yose": Forecast(updated: now, times: hours, clouds: hours.map { _ in 5 })])
            snapshot.details = ["yose": ForecastDetail(air: HourlySeries(updated: now, times: hours, values: ["aerosol_optical_depth": hours.map { _ in optical }]))]
            var builder = TonightTimeline(snapshot: snapshot, large: false)
            return builder.entry(at: now).week
        }
        let smoky = try week(1.5), clear = try week(0.05)
        #expect(smoky.contains { $0.basis == .forecast } && smoky.contains { $0.basis.isEarlyLook })
        for night in smoky {
            let smoke = try #require(night.smokeLabel), short = try #require(night.faceShortBasis)
            #expect(short.contains(smoke) && short != night.score.band.label, "\(short)")
        }
        for night in clear { #expect(night.faceShortBasis != night.score.band.label && (night.faceShortBasis == nil) == (night.basis == .forecast)) }
    }

    /// "Closures not checked" never costs anyone at an accessibility text size their text size: where the widget keeps
    /// their size with closures checked (its picture differs from the one at the largest ordinary size), it keeps it without.
    @Test func theNoteNeverShrinksAccessibilityText() throws {
        for id in ["jotr", "blca", "grsm"] { for side in [116.0, 126, 138] {
            func picture(_ size: DynamicTypeSize, checked: Bool) throws -> Data {
                var snapshot = SavedSkySnapshot(parks: [try park(id)], forecasts: [:])
                if checked { snapshot.checkedParkIDs = [id] }
                var builder = TonightTimeline(snapshot: snapshot, large: false)
                let view = TonightWidgetView(previewFamily: .systemSmall, entry: builder.entry(at: now)).environment(\.dynamicTypeSize, size)
                return try #require(ImageRenderer(content: view.frame(width: side, height: side)).cgImage?.dataProvider?.data) as Data
            }
            for size in [DynamicTypeSize.accessibility1, .accessibility2, .accessibility3] where try picture(size, checked: true) != picture(.xxxLarge, checked: true) {
                #expect(try picture(size, checked: false) != picture(.xxxLarge, checked: false), "\(id) \(side) \(size)")
            }
        } }
    }

    /// "Closes at night" stands only where the whole line does not fit under the park's name on the small widget, never on
    /// the Lock Screen's inline face, which names no park, nor on a wide widget; the summary always says the whole line.
    /// Two different short forms draw two different faces only where it is drawn. It is translated in every language.
    @Test func theShortClosingLineStandsOnlyWhereTheWholeDoesNotFit() throws {
        func shortened(_ family: WidgetFamily, _ size: CGSize, closure: String? = nil) throws -> Bool {
            var builder = TonightTimeline(snapshot: SavedSkySnapshot(parks: [try park("whsa")], forecasts: [:], closures: closure.map { ["whsa": $0] } ?? [:]), large: false)
            let entry = builder.entry(at: now), night = try #require(entry.night)
            #expect(TonightWidgetView.summary(night, entry: entry, family: family).contains(AccessLine.closesAtNight.spoken))
            func picture(_ words: String) throws -> Data {
                let view = TonightWidgetView(previewFamily: family, entry: entry, closingShort: words)
                return try #require(ImageRenderer(content: view.frame(width: size.width, height: size.height)).cgImage?.dataProvider?.data) as Data
            }
            return try picture("Lllll") != picture("Wwwww")
        }
        #expect(try shortened(.systemSmall, CGSize(width: 90, height: 116), closure: "Dunes Drive closed"))
        #expect(try !shortened(.systemMedium, CGSize(width: 306, height: 126)) && !shortened(.systemSmall, CGSize(width: 220, height: 160), closure: "Dunes Drive closed"))
        for width in [60.0, 160, 240] { #expect(try !shortened(.accessoryInline, CGSize(width: width, height: 20))) }
        let english = "Closes at night"
        for language in ["es", "de", "fr", "ja"] {
            let path = try #require(Bundle.main.path(forResource: language, ofType: "lproj")), bundle = try #require(Bundle(path: path))
            let words = bundle.localizedString(forKey: english, value: nil, table: nil)
            #expect(words != english && !words.isEmpty, "\(language)")
        }
    }

    /// The closing line never shrinks to keep the Moon beside it, at any size of widget or text: on one line beside the
    /// Moon it is as wide as its words, the whole ones or the short ones, at full size.
    @Test func theClosingLineNeverShrinksForTheMoon() throws {
        // Where ink starts and ends in some rows, split at gaps wider than a space between words: the mark, the words, the Moon.
        func runs(_ ink: MoonGlyphTests.Alpha, _ rows: Range<Int>) -> [Range<Int>] {
            var out: [Range<Int>] = []
            for x in 0..<ink.width where rows.contains(where: { ink(x, $0) > 0.3 }) {
                if let last = out.last, x-last.upperBound < 12 { out[out.count-1] = last.lowerBound..<x+1 } else { out.append(x..<x+1) }
            }
            return out
        }
        func drawn(_ view: some View, _ size: DynamicTypeSize) throws -> MoonGlyphTests.Alpha {
            let renderer = ImageRenderer(content: view.environment(\.dynamicTypeSize, size)); renderer.scale = 2
            return try MoonGlyphTests.Alpha(try #require(renderer.cgImage))
        }
        // With and without a forecast: with one, the basis takes one line and the Moon has room beside the closing line.
        let hours = (0..<240).map { now.timeIntervalSince1970+Double($0)*3600 }
        let entries = try [[:], ["whsa": Forecast(updated: now, times: hours, clouds: hours.map { _ in 5 })]].map { forecasts in
            var builder = TonightTimeline(snapshot: SavedSkySnapshot(parks: [try park("whsa")], forecasts: forecasts), large: false); return builder.entry(at: now)
        }
        var beside = 0
        for entry in entries { for size in [DynamicTypeSize.large, .xLarge, .xxLarge, .xxxLarge] {
            let full = try [AccessLine.closesAtNight.text, NightGate.shortLine].map { words in
                let line = try drawn(Text(words).font(.caption2.weight(.medium)).fixedSize(), size)
                let words = runs(line, 0..<line.height)
                return (words.last?.upperBound ?? 0)-(words.first?.lowerBound ?? 0)
            }
            for side in [116.0, 126, 138, 150] {
                let ink = try drawn(TonightWidgetView(previewFamily: .systemSmall, entry: entry).frame(width: side, height: side), size)
                // The first row of ink under the words: one row of text, or two.
                guard let top = (0..<ink.height).first(where: { y in (40..<140).contains { ink($0, y) > 0.3 } }),
                      let end = (top..<ink.height).first(where: { y in !(40..<140).contains { ink($0, y) > 0.3 } }),
                      let next = (end..<ink.height).first(where: { y in (40..<140).contains { ink($0, y) > 0.3 } }),
                      let after = (next..<ink.height).first(where: { y in !(40..<140).contains { ink($0, y) > 0.3 } }), Double(after-next) > 1.6*Double(end-top) else { continue }
                let line = runs(ink, top..<end)
                // The Moon: a disc of its own at the far edge (18 pt, so about 36 px), never the last word reaching that edge.
                guard line.count >= 3, let moon = line.last, moon.upperBound >= ink.width-8, (24...52).contains(moon.count) else { continue }
                beside += 1
                let words = line[line.count-2].upperBound-line[1].lowerBound
                #expect(full.contains { abs($0-words) <= 4 }, "\(size) \(side): \(words) of \(full)")
            }
        } }
        #expect(beside > 0)
    }

    /// Where a closure stands, the small widget draws it at every text size and screen scale, under "Park closes at
    /// night" where the park closes at night: no face is cut at its top.
    @Test func anAlertIsDrawnAtEveryTextSize() throws {
        let sizes: [DynamicTypeSize] = [.large, .xLarge, .xxLarge, .xxxLarge, .accessibility1, .accessibility2, .accessibility3, .accessibility4, .accessibility5]
        for id in ["whsa", "blca", "jotr"] { for size in sizes { for side in [116.0, 126, 138] { for scale in [2.0, 3] {
            func drawn(_ closure: String) throws -> MoonGlyphTests.Alpha {
                var builder = TonightTimeline(snapshot: SavedSkySnapshot(parks: [try park(id)], forecasts: [:], closures: [id: closure]), large: false)
                // Inside 20 pt of room, so a face that only fits exactly is told from one that spills over its frame.
                let renderer = ImageRenderer(content: TonightWidgetView(previewFamily: .systemSmall, entry: builder.entry(at: now)).environment(\.dynamicTypeSize, size).frame(width: side, height: side).padding(20))
                renderer.scale = scale
                return try MoonGlyphTests.Alpha(try #require(renderer.cgImage))
            }
            let a = try drawn("Dunes Drive closed"), b = try drawn("Dunes Loop closed"), place = "\(id) \(size) \(side) @\(Int(scale))x"
            func inked(_ y: Int) -> Bool { (0..<a.width).contains { a($0, y) > 0.3 } }
            // The closure is drawn where the two pictures differ (two closures of nearly the same length, so nothing
            // else moves); its line starts at the clear row above that.
            guard let first = (0..<a.height).first(where: { y in (0..<a.width).contains { abs(a($0, y)-b($0, y)) > 0.3 } }) else {
                Issue.record("\(place): the closure is not drawn"); continue
            }
            var top = first; while top > 0, inked(top-1) { top -= 1 }
            let edge = Int(20*scale)
            #expect(top >= edge, "\(place): the closure is cut at the top")
            // "Park closes at night" stands above it: ink inside the frame above the closure's first line (a few rows
            // above where the two differ, for the closure's own capitals).
            if id == "whsa" { #expect((edge..<max(edge, first-Int(3*scale))).contains { inked($0) }, "\(place): no closing line above the closure") }
        } } } }
    }

    /// A closure that fits in two lines is never cut short to keep "Estimate", which is still spoken: two closures that
    /// differ only in their last word draw two faces, at every size of the small widget.
    @Test func aClosureOfTwoLinesIsNeverCut() throws {
        for id in ["whsa", "jotr", "blca"] { for side in [116.0, 126, 138] { for size in [DynamicTypeSize.large, .xLarge, .xxLarge, .xxxLarge] {
            func picture(_ closure: String) throws -> Data {
                var builder = TonightTimeline(snapshot: SavedSkySnapshot(parks: [try park(id)], forecasts: [:], closures: [id: closure]), large: false)
                let renderer = ImageRenderer(content: TonightWidgetView(previewFamily: .systemSmall, entry: builder.entry(at: now)).environment(\.dynamicTypeSize, size).frame(width: side, height: side))
                renderer.scale = 2
                return try #require(renderer.cgImage?.dataProvider?.data) as Data
            }
            #expect(try picture("Dunes Drive closed for missile testing") != picture("Dunes Drive closed for missile work"), "\(id) \(side) at \(size)")
        } } }
        // The medium face too, beside "Park closes at night" (White Sands) or alone, at every ordinary text size, down
        // to the smaller iPads' 109 pt inside the margins: the week's scores and the larger text give way first.
        for id in ["whsa", "jotr", "blca"] { for size in [DynamicTypeSize.large, .xLarge, .xxLarge, .xxxLarge] { for (width, height) in [(273.5, 109.0), (289, 116), (306, 126)] {
            func picture(_ closure: String) throws -> Data {
                var builder = TonightTimeline(snapshot: SavedSkySnapshot(parks: [try park(id)], forecasts: [:], closures: [id: closure]), large: false)
                let renderer = ImageRenderer(content: TonightWidgetView(previewFamily: .systemMedium, entry: builder.entry(at: now)).environment(\.dynamicTypeSize, size).frame(width: width, height: height))
                renderer.scale = 2
                return try #require(renderer.cgImage?.dataProvider?.data) as Data
            }
            #expect(try picture("Dunes Drive closed for missile testing") != picture("Dunes Drive closed for missile work"), "medium \(id) \(size) \(width) by \(height)")
        } } }
    }

    /// The same under a clear-air forecast, where no basis line takes the room: at White Sands the closure is the second
    /// line about getting in, under "Park closes at night", and is never cut to one line to keep the notes under the
    /// park's name. Two closures that differ only in their last word draw two faces, at every size of the small widget
    /// and every ordinary text size.
    @Test func aClosureUnderTheClosingLineIsNeverCutBesideAForecast() throws {
        let hours = (0..<240).map { now.timeIntervalSince1970+Double($0)*3600 }
        let forecasts = ["whsa": Forecast(updated: now, times: hours, clouds: hours.map { _ in 5 })]
        for side in [116.0, 126, 138] { for size in [DynamicTypeSize.small, .medium, .large, .xLarge, .xxLarge, .xxxLarge] {
            func picture(_ closure: String) throws -> Data {
                var builder = TonightTimeline(snapshot: SavedSkySnapshot(parks: [try park("whsa")], forecasts: forecasts, closures: ["whsa": closure]), large: false)
                let entry = builder.entry(at: now)
                #expect(entry.night?.basis == .forecast, "the forecast is read")
                let renderer = ImageRenderer(content: TonightWidgetView(previewFamily: .systemSmall, entry: entry).environment(\.dynamicTypeSize, size).frame(width: side, height: side))
                renderer.scale = 2
                return try #require(renderer.cgImage?.dataProvider?.data) as Data
            }
            #expect(try picture("Dunes Drive closed for missile testing") != picture("Dunes Drive closed for missile work"), "whsa \(side) at \(size)")
        } }
    }

    /// No closure or danger alert is drawn under 9 pt on the small or medium face, at any text size, down to the
    /// smallest each is drawn at. Measured where it is drawn: two alerts that differ in one letter, "d" for "b" (the same
    /// width, so the face lays out alike), differ over that letter's height, which must reach its height at 9 pt.
    @Test func anAlertIsNeverDrawnUnderNinePoints() throws {
        func image(_ view: some View) throws -> CGImage { let renderer = ImageRenderer(content: view); renderer.scale = 3; return try #require(renderer.cgImage) }
        /// The rows of the first run where the two pictures differ.
        func rows(_ a: CGImage, _ b: CGImage) throws -> Int {
            let one = try MoonGlyphTests.Alpha(a), two = try MoonGlyphTests.Alpha(b)
            guard one.width == two.width, one.height == two.height else { return -1 }
            var run = 0
            for y in 0..<one.height {
                if (0..<one.width).contains(where: { abs(one($0, y)-two($0, y)) > 0.3 }) { run += 1 } else if run > 0 { break }
            }
            return run
        }
        func word(_ text: String) throws -> CGImage { try image(Text(text).font(.system(size: 9, weight: .medium)).fixedSize()) }
        let nine = try rows(word("Floob"), word("Flood"))
        try #require(nine > 0, "b and d set to different widths")
        // The closing line's floor: caption 2, its smallest style, is 11 pt at the smallest text size.
        #expect(11*TonightWidgetView.leastAccessScale >= 9)
        var caption2: CGFloat = 0
        _ = try image(Caption2Size { caption2 = $0 }.environment(\.dynamicTypeSize, .xSmall))
        #expect(caption2 >= 11)
        let faces: [(WidgetFamily, [(Double, Double)])] = [(.systemSmall, [(116, 116), (126, 126), (138, 138)]), (.systemMedium, [(273.5, 109), (289, 116), (306, 126)])]
        for id in ["whsa", "jotr"] { for (family, sides) in faces { for (width, height) in sides {
            for size in [DynamicTypeSize.large, .xLarge, .xxLarge, .xxxLarge, .accessibility3] {
                for (kind, one, two) in [("closure", "Dunes Drive closed for missile testing", "Dunes Drive closeb for missile testing"),
                                         ("danger", "Flash Flood Warning until 9 p.m.", "Flash Floob Warning until 9 p.m.")] {
                    func face(_ line: String) throws -> CGImage {
                        var builder = TonightTimeline(snapshot: SavedSkySnapshot(parks: [try park(id)], forecasts: [:]), large: false)
                        var entry = builder.entry(at: now)
                        if kind == "closure" { entry.closure = line } else { entry.danger = line }
                        return try image(TonightWidgetView(previewFamily: family, entry: entry).environment(\.dynamicTypeSize, size).frame(width: width, height: height))
                    }
                    let drawn = try rows(face(one), face(two))
                    #expect(drawn >= nine-1, "\(id) \(kind) \(family) \(width) by \(height) at \(size): \(drawn) rows, 9 pt is \(nine)")
                }
            }
        } } }
    }

    /// The medium widget stays inside its frame down to the smallest it is drawn at (305.5 by 141 pt on the smaller
    /// iPads, 109 pt high inside the margins): no ink on its top or bottom row, at every ordinary text size.
    @Test func theMediumWidgetStaysInsideItsFrame() throws {
        for id in ["whsa", "jotr", "blca"] { for closure in [nil, "Dunes Drive closed for missile testing"] {
            for size in [DynamicTypeSize.large, .xLarge, .xxLarge, .xxxLarge] { for (width, height) in [(273.5, 109.0), (289, 116), (306, 126)] {
                var builder = TonightTimeline(snapshot: SavedSkySnapshot(parks: [try park(id)], forecasts: [:], closures: closure.map { [id: $0] } ?? [:]), large: false)
                let renderer = ImageRenderer(content: TonightWidgetView(previewFamily: .systemMedium, entry: builder.entry(at: now)).environment(\.dynamicTypeSize, size).frame(width: width, height: height).padding(20))
                renderer.scale = 2
                let ink = try MoonGlyphTests.Alpha(try #require(renderer.cgImage))
                // Inside 20 pt of room: a face that fits exactly touches its frame, one that spills over draws outside it.
                let edge = 40
                let outside = (Array(0..<edge) + Array(ink.height-edge..<ink.height)).first { y in (0..<ink.width).contains { ink($0, y) > 0.3 } }
                #expect(outside == nil, "\(id) \(closure ?? "open") \(size) \(width) by \(height): ink on row \(outside ?? 0), outside the frame")
            } }
        } }
        // At the default text size the basis line stands at every size: the same score on usual clouds and on an early look
        // draws two faces.
        let plain = try #require({ var b = TonightTimeline(snapshot: SavedSkySnapshot(parks: [try park("whsa")], forecasts: [:]), large: false); return b.entry(at: now) }())
        let night = try #require(plain.night)
        for (width, height) in [(273.5, 109.0), (289, 116), (306, 126)] {
            func picture(_ basis: CloudBasis) throws -> Data {
                let score = DarknessScore(value: 56, moonPoints: 20, cloudPoints: 12, bortlePoints: 14, lengthPoints: 10, basis: basis)
                let entry = TonightEntry(date: plain.date, night: Night(park: night.park, sky: night.sky, score: score, cloudCover: nil, forecastUpdated: nil), nightVision: false, week: plain.week)
                let renderer = ImageRenderer(content: TonightWidgetView(previewFamily: .systemMedium, entry: entry).frame(width: width, height: height)); renderer.scale = 2
                return try #require(renderer.cgImage?.dataProvider?.data) as Data
            }
            #expect(try picture(.usual) != picture(.blended(weight: 0.5, leadDays: 6)), "\(width) by \(height)")
        }
    }

    /// The small widget of a park that closes at night says what its score rests on at every size, in two wordings drawn
    /// as two faces, with no alert and with a short one.
    @Test func theClosingLineKeepsWhatTheScoreRestsOn() throws {
        func picture(_ basis: CloudBasis, _ side: Double, _ closure: String?) throws -> Data {
            var builder = TonightTimeline(snapshot: SavedSkySnapshot(parks: [try park("whsa")], forecasts: [:], closures: closure.map { ["whsa": $0] } ?? [:]), large: false)
            let entry = builder.entry(at: now), plain = try #require(entry.night)
            let score = DarknessScore(value: 56, moonPoints: 20, cloudPoints: 12, bortlePoints: 14, lengthPoints: 10, basis: basis)
            let other = TonightEntry(date: entry.date, night: Night(park: plain.park, sky: plain.sky, score: score, cloudCover: nil, forecastUpdated: nil), nightVision: false, closure: closure)
            return try #require(ImageRenderer(content: TonightWidgetView(previewFamily: .systemSmall, entry: other).frame(width: side, height: side)).cgImage?.dataProvider?.data) as Data
        }
        // Beside a closure on the smallest widget the basis gives way to it (and is still spoken).
        for side in [116.0, 126, 138] { for closure in [nil, "Road closed"] where closure == nil || side > 116 {
            #expect(try picture(.usual, side, closure) != picture(.blended(weight: 0.5, leadDays: 6), side, closure), "\(side) \(closure ?? "")")
        } }
    }

    /// B-R6: before the app has written any snapshot, a widget set to a national park says its closures
    /// are not checked; a place the Park Service does not run never does.
    @Test func aWidgetWithNoSnapshotCallsAParksClosuresUnchecked() throws {
        let jotr = try park("jotr")
        var builder = TonightTimeline(snapshot: nil, large: false, pinned: jotr)
        let entry = builder.entry(at: now)
        #expect(entry.night != nil && entry.unchecked && entry.notes.contains(.unchecked))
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
        #expect(entry.notes == [.unchecked])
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
        #expect(entry.cloudsOld && entry.notes == [.oldForecast])
        let spoken = TonightWidgetView.summary(night, entry: entry, family: .accessoryCircular)
        #expect(spoken.contains(String(localized: "Open Nyx to refresh.")))
        // With Cloud forecasts off, the switch is named instead.
        snapshot.forecastsOff = true
        var off = TonightTimeline(snapshot: snapshot, large: false)
        let offEntry = off.entry(at: now)
        #expect(offEntry.notes == [.forecastsOff])
        #expect(TonightWidgetView.summary(night, entry: offEntry, family: .accessoryCircular).contains(String(localized: "Cloud forecasts are off in Your privacy.")))
        // A fresh forecast says nothing.
        let fresh = SavedSkySnapshot(parks: [jotr], forecasts: ["jotr": Forecast(updated: now, times: hours, clouds: hours.map { _ in 10 })])
        var current = TonightTimeline(snapshot: fresh, large: false)
        #expect(!current.entry(at: now).cloudsOld)
    }

    /// B4-6: a saved spot's old forecast while "Clouds at your saved spots" is off asks for nothing, since
    /// opening Nyx fetches none; a park's still does, and so does the spot's with the switch on.
    @Test func aSpotsOldForecastAsksForNothingWhileItsSwitchIsOff() throws {
        let jotr = try park("jotr"), refresh = String(localized: "Open Nyx to refresh.")
        var object = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(jotr)) as? [String: Any])
        object["id"] = Park.spotPrefix+"test"
        object["nps"] = nil; object["apiCode"] = nil // the same code under its older name
        let spot = try JSONDecoder().decode(Park.self, from: JSONSerialization.data(withJSONObject: object))
        let issued = now.addingTimeInterval(-2*86400)
        let hours = (0..<240).map { issued.timeIntervalSince1970 + Double($0)*3600 }
        let old = Forecast(updated: issued, times: hours, clouds: hours.map { _ in 10 })
        func spoken(_ place: Park, off: Bool?) throws -> (notes: [FaceNote], words: String) {
            var snapshot = SavedSkySnapshot(parks: [place], forecasts: [place.id: old])
            snapshot.checkedParkIDs = [place.id]
            snapshot.spotForecastsOff = off
            // As the widget reads it, from disk.
            snapshot = try JSONDecoder().decode(SavedSkySnapshot.self, from: JSONEncoder().encode(snapshot))
            var builder = TonightTimeline(snapshot: snapshot, large: false)
            let entry = builder.entry(at: now), night = try #require(entry.night)
            return (entry.notes, TonightWidgetView.summary(night, entry: entry, family: .accessoryCircular))
        }
        let off = try spoken(spot, off: true)
        #expect(off.notes == [.oldSpotForecast])
        #expect(off.words.contains(Sentences.end(String(localized: "No recent forecast"))) && !off.words.contains(refresh), "\(off.words)")
        for other in [try spoken(spot, off: nil), try spoken(spot, off: false), try spoken(jotr, off: true)] {
            #expect(other.notes == [.oldForecast] && other.words.contains(refresh), "\(other.words)")
        }
        // The wrist's own words, the same way; the short line is the same with the switch on or off.
        #expect(FaceNote.oldSpotForecast.spoken(wrist: true) == FaceNote.oldSpotForecast.spoken(wrist: false))
        #expect(FaceNote.oldSpotForecast.short == FaceNote.oldForecast.short)
        // Cloud forecasts off is said first: it holds for every place.
        #expect(FaceNote.notes(cloudsOld: true, dataDiffers: false, forecastsOff: true, spotCloudsOff: true) == [.forecastsOff])
    }

    /// Why there is no cloud forecast is said once: "Cloud forecasts off" or "No recent forecast" in the place of
    /// "Cloud forecast unavailable", on the face and in VoiceOver; the other notes keep their lines.
    @Test func theReasonTakesThePlaceOfForecastUnavailable() throws {
        let jotr = try park("jotr"), unavailable = String(localized: "Cloud forecast unavailable")
        let issued = now.addingTimeInterval(-20*86400), hours = (0..<240).map { issued.timeIntervalSince1970+Double($0)*3600 }
        var snapshot = SavedSkySnapshot(parks: [jotr], forecasts: ["jotr": Forecast(updated: issued, times: hours, clouds: hours.map { _ in 10 })])
        for off in [false, true] {
            snapshot.forecastsOff = off
            var builder = TonightTimeline(snapshot: snapshot, large: false)
            let entry = builder.entry(at: now), night = try #require(entry.night), reason: FaceNote = off ? .forecastsOff : .oldForecast
            #expect(night.basisLabel == unavailable && entry.notes == [.unchecked, reason])
            #expect(night.faceBasis(entry.notes).line == reason.short && night.faceBasis(entry.notes).notes == [.unchecked])
            let spoken = TonightWidgetView.summary(night, entry: entry, family: .systemSmall), caption = try #require(night.basisCaption(opening: false))
            #expect(!spoken.contains(unavailable) && spoken.contains(reason.spoken(wrist: false)) && spoken.contains(caption), "\(spoken)")
            // With no such note the line and the sentence stay.
            #expect(night.faceBasis([.unchecked]).line == unavailable && night.widgetSummary(closure: nil).contains(unavailable))
        }
        // An early look or a full forecast keeps its own words beside an old forecast's note.
        let recent = now.addingTimeInterval(-2*86400), soon = (0..<240).map { recent.timeIntervalSince1970+Double($0)*3600 }
        snapshot = SavedSkySnapshot(parks: [jotr], forecasts: ["jotr": Forecast(updated: recent, times: soon, clouds: soon.map { _ in 10 })])
        var builder = TonightTimeline(snapshot: snapshot, large: false)
        let entry = builder.entry(at: now), night = try #require(entry.night)
        #expect(night.basis != .usual && night.faceBasis(entry.notes).line == night.basisNote && night.faceBasis(entry.notes).notes == entry.notes)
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
        // With the score, where the basis stands on other nights, so no note can push it off the face (P6).
        let reason = String(localized: "No true darkness")
        #expect(night.faceShortBand == reason && night.faceBasisNote == reason && entry.notes.isEmpty)
        #expect(night.faceBand.hasPrefix(night.score.band.label) && night.faceBand.localizedCaseInsensitiveContains(reason))
        var unchecked = TonightTimeline(snapshot: SavedSkySnapshot(parks: [dena], forecasts: [:]), large: false)
        let face = unchecked.entry(at: june)
        #expect(face.notes == [.unchecked] && face.night?.faceShortBand == reason)
        // Any other night keeps its basis.
        let december = try #require(dena.calendar.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 22)))
        let dark = try #require(builder.entry(at: december).night)
        #expect(dark.faceBand == dark.bandWithBasis && dark.faceShortBand == dark.compactBandLabel && dark.faceBasisNote == dark.basisNote)
    }

    // MARK: Edit 26: what the faces cut, and what VoiceOver hears of the week

    /// An ordinary park's danger alert is never cut to one line beside the Moon below the default text size, where a later
    /// layout keeps it whole: "Red Flag Warning" and "Red Flag Warnung" draw two faces on every small widget, with the
    /// notes that push a face to that layout ("Closures not checked", an old forecast) and without them.
    @Test func aDangerAlertIsNotCutBesideTheMoon() throws {
        for id in ["jotr", "blca", "grsm"] { for side in [116.0, 126, 138] { for size in [DynamicTypeSize.xSmall, .small, .medium, .large] { for (unchecked, old) in [(false, false), (true, false), (true, true)] {
            func picture(_ danger: String) throws -> Data {
                var snapshot = SavedSkySnapshot(parks: [try park(id)], forecasts: [:])
                snapshot.dangers = [id: danger]
                var builder = TonightTimeline(snapshot: snapshot, large: false)
                var entry = builder.entry(at: now)
                (entry.unchecked, entry.cloudsOld) = (unchecked, old)
                #expect(entry.access == [.danger(danger)])
                let renderer = ImageRenderer(content: TonightWidgetView(previewFamily: .systemSmall, entry: entry).environment(\.dynamicTypeSize, size).frame(width: side, height: side))
                renderer.scale = 2
                return try #require(renderer.cgImage?.dataProvider?.data) as Data
            }
            #expect(try picture("Red Flag Warning") != picture("Red Flag Warnung"), "\(id) \(side) at \(size), unchecked \(unchecked), old forecast \(old)")
        } } } }
    }

    /// At accessibility sizes the medium widget sets its words beside the score, on the width a single column left empty:
    /// ink in its trailing half, and a closure whole (two that differ in their last word draw two faces).
    @Test func theMediumWidgetUsesItsWidthAtAccessibilitySizes() throws {
        for id in ["whsa", "jotr", "blca"] { for size in [DynamicTypeSize.accessibility1, .accessibility3, .accessibility5] { for (width, height) in [(273.5, 109.0), (289, 116), (306, 126)] {
            func face(_ closure: String?) throws -> CGImage {
                var builder = TonightTimeline(snapshot: SavedSkySnapshot(parks: [try park(id)], forecasts: [:], closures: closure.map { [id: $0] } ?? [:]), large: false)
                let renderer = ImageRenderer(content: TonightWidgetView(previewFamily: .systemMedium, entry: builder.entry(at: now)).environment(\.dynamicTypeSize, size).frame(width: width, height: height))
                renderer.scale = 2
                return try #require(renderer.cgImage)
            }
            for closure in [nil, "Dunes Drive closed for missile testing"] {
                let ink = try MoonGlyphTests.Alpha(try face(closure))
                let trailing = (ink.width/2..<ink.width).contains { x in (0..<ink.height).contains { ink(x, $0) > 0.3 } }
                #expect(trailing, "\(id) \(closure ?? "open") \(size) \(width) by \(height): nothing in the trailing half")
            }
            let one = try #require(try face("Dunes Drive closed for missile testing").dataProvider?.data) as Data
            let two = try #require(try face("Dunes Drive closed for missile work").dataProvider?.data) as Data
            #expect(one != two, "\(id) \(size) \(width) by \(height): the closure is cut")
        } } }
    }

    /// No word of a place's name, its band or what its score rests on is broken inside the word on the medium widget at
    /// accessibility sizes ("Joshu / a Tree"): every park and the catalogue's longest names, AX1 to AX5, at the three medium
    /// sizes. Read from the lines each text is drawn on (`WordAudit`), so a hyphen or a cut mid-word counts, whichever layout
    /// drew it.
    @Test func noWordIsBrokenOnTheMediumWidget() throws {
        let log = WordAudit.Log()
        for place in try Self.namedPlaces() {
            var builder = TonightTimeline(snapshot: SavedSkySnapshot(parks: [place], forecasts: [:]), large: false)
            let entry = builder.entry(at: now)
            for size in [DynamicTypeSize.accessibility1, .accessibility2, .accessibility3, .accessibility4, .accessibility5] { for (width, height) in [(273.5, 109.0), (289, 116), (306, 126)] {
                WordAudit.draw(TonightWidgetView(previewFamily: .systemMedium, entry: entry).environment(\.dynamicTypeSize, size).frame(width: width, height: height), log: log, label: "\(place.id) \(size) \(width)")
            } }
        }
        let (seen, broken) = log.read()
        #expect(seen.count > 60, "the faces drew too few marked words: \(seen.count)")
        #expect(broken.isEmpty, "\(broken.count) broken inside a word: \(broken.prefix(40).joined(separator: "; "))")
    }

    /// The same on the small and large widgets, at every text size from the default up: the small at its two
    /// sizes, the large at one.
    @Test func noWordIsBrokenOnTheSmallOrLargeWidget() throws {
        let log = WordAudit.Log()
        for place in try Self.namedPlaces() {
            var small = TonightTimeline(snapshot: SavedSkySnapshot(parks: [place], forecasts: [:]), large: false)
            var large = TonightTimeline(snapshot: SavedSkySnapshot(parks: [place], forecasts: [:]), large: true)
            let (one, two) = (small.entry(at: now), large.entry(at: now))
            for size in [DynamicTypeSize.large, .xxxLarge, .accessibility1, .accessibility3, .accessibility5] {
                for side in [126.0, 158] {
                    WordAudit.draw(TonightWidgetView(previewFamily: .systemSmall, entry: one).environment(\.dynamicTypeSize, size).frame(width: side, height: side), log: log, label: "small \(place.id) \(size) \(side)")
                }
                WordAudit.draw(TonightWidgetView(previewFamily: .systemLarge, entry: two).environment(\.dynamicTypeSize, size).frame(width: 289, height: 306), log: log, label: "large \(place.id) \(size)")
            }
        }
        let (seen, broken) = log.read()
        #expect(seen.count > 60, "the faces drew too few marked words: \(seen.count)")
        #expect(broken.isEmpty, "\(broken.count) broken inside a word: \(broken.prefix(40).joined(separator: "; "))")
    }

    /// In the next meteor shower's peak week the large widget's line under the month names it (`ShowerPlan.Row.sentence`, as
    /// Tonight's capsule says it) instead of the month's best night, among the saved places, or the one place the widget is set
    /// to; the spoken summary says it whole, its rate in words, and which places were weighed. Outside that week, the best night.
    @Test func theLargeWidgetNamesTheShowerInItsPeakWeek() throws {
        let saved = try ["bibe", "jotr", "acad"].map(park)
        let week = try date("2026-12-10T20:00:00Z"), later = try date("2027-02-20T20:00:00Z")
        let plan = try #require(NightPlanner(forecasts: [:]).nextShower(among: saved, now: week))
        let best = try #require(plan.recommended)
        // Closures checked at every place, so no "Closures not checked" takes the line.
        var checked = SavedSkySnapshot(parks: saved, forecasts: [:])
        checked.checkedParkIDs = saved.map(\.id)
        var builder = TonightTimeline(snapshot: checked, large: true)
        let entry = builder.entry(at: week)
        let row = try #require(entry.shower)
        #expect(row.id == best.id && row.night.id == best.night.id)
        let night = try #require(entry.night)
        let spoken = TonightWidgetView.summary(night, entry: entry, family: .systemLarge)
        #expect(spoken.contains(row.spokenSentence) && spoken.contains(ShowerPlan.amongSaved) && !spoken.contains("Best of the next"), "\(spoken)")
        #expect(!TonightWidgetView.summary(night, entry: entry, family: .systemExtraLarge).contains(row.spokenSentence))
        // The face draws the line: without it the same entry draws another face.
        func face(_ entry: TonightEntry) throws -> Data {
            let renderer = ImageRenderer(content: TonightWidgetView(previewFamily: .systemLarge, entry: entry).frame(width: 338, height: 354))
            renderer.scale = 2
            return try #require(renderer.cgImage?.dataProvider?.data) as Data
        }
        var plain = entry
        plain.shower = nil
        #expect(try face(entry) != face(plain))
        // Set to one place, that place alone.
        let other = try #require(saved.first { $0.id != best.id })
        var one = TonightTimeline(snapshot: SavedSkySnapshot(parks: saved, forecasts: [:]), large: true, pinned: other)
        let alone = one.entry(at: week)
        #expect(alone.shower.map { $0.id == other.id } ?? true)
        if alone.shower != nil, let shown = alone.night { #expect(!TonightWidgetView.summary(shown, entry: alone, family: .systemLarge).contains(ShowerPlan.amongSaved)) }
        // Out of the peak week: no line, and the best night is said.
        var quiet = TonightTimeline(snapshot: SavedSkySnapshot(parks: saved, forecasts: [:]), large: true)
        let february = quiet.entry(at: later)
        #expect(february.shower == nil)
        // The small and medium widgets work no plan out.
        var small = TonightTimeline(snapshot: SavedSkySnapshot(parks: saved, forecasts: [:]), large: false)
        #expect(small.entry(at: week).shower == nil)
    }

    /// A night stops counting for a shower as its true darkness ends, before the place's night turns over at sunrise: the large
    /// widget's line moves on then, at an entry of its own (`TonightTimeline.showerMoments`), to what the planner answers everywhere else.
    @Test func theShowerLineMovesOnAsTrueDarknessEnds() throws {
        let jotr = try park("jotr"), start = try date("2026-12-13T20:00:00Z"), quiet = try date("2027-02-20T20:00:00Z")
        let over = try #require(AstronomyEngine().conditions(for: jotr, on: jotr.evening(start)).darkEnd)
        let snapshot = SavedSkySnapshot(parks: [jotr], forecasts: [:])
        var builder = TonightTimeline(snapshot: snapshot, large: true), small = TonightTimeline(snapshot: snapshot, large: false)
        #expect(builder.showerMoments(from: start, to: start.addingTimeInterval(86400)) == [over])
        let before = try #require(builder.entry(at: over.addingTimeInterval(-60)).shower)
        #expect(before.isTonight && before.shower.isPeakNight)
        for moment in [over, over.addingTimeInterval(1800)] {
            #expect(jotr.currentNight(at: moment) == jotr.evening(start))
            let row = try #require(builder.entry(at: moment).shower)
            let best = try #require(NightPlanner(forecasts: [:]).nextShower(among: [jotr], now: moment)?.recommended)
            #expect(!row.isTonight && row.night.id == best.night.id && row.sentence == best.sentence, "\(row.sentence)")
        }
        // No extra entry away from a peak, nor on a widget with no shower line.
        #expect(builder.showerMoments(from: quiet, to: quiet.addingTimeInterval(86400)).isEmpty)
        #expect(small.showerMoments(from: start, to: start.addingTimeInterval(86400)).isEmpty)
    }

    /// The shower line never sends anyone past a closure it has no room to say: a recommended place other than the one on the
    /// face, with a closure, takes no line.
    @Test func theShowerLineStandsAsideForAClosureElsewhere() throws {
        let saved = try ["bibe", "jotr", "acad"].map(park)
        let week = try date("2026-12-10T20:00:00Z")
        let plan = try #require(NightPlanner(forecasts: [:]).nextShower(among: saved, now: week))
        let best = try #require(plan.recommended)
        // Every place closed: the recommended one still leads, with its closure.
        let closures = Dictionary(uniqueKeysWithValues: saved.map { ($0.id, "Main road closed") })
        var builder = TonightTimeline(snapshot: SavedSkySnapshot(parks: saved, forecasts: [:], closures: closures), large: true)
        let entry = builder.entry(at: week)
        if let shown = entry.night, shown.park.id != best.id { #expect(entry.shower.map { $0.park.id == shown.park.id } ?? true) }
    }

    /// The 63 parks, and the catalogue's ten names with the longest word and ten longest names.
    private static func namedPlaces() throws -> [Park] {
        let catalog = try TestData.catalog()
        func widest(_ place: Park) -> Int { place.shortName.split(whereSeparator: \.isWhitespace).map(\.count).max() ?? 0 }
        let byWord = catalog.sorted { widest($0) > widest($1) }.prefix(10)
        let byLength = catalog.sorted { $0.shortName.count > $1.shortName.count }.prefix(10)
        var seen = Set<String>()
        return (TestData.parks + byWord + byLength).filter { seen.insert($0.id).inserted }
    }

    /// The small widget keeps every line inside its frame at every text size, the catalogue's longest names included: drawn with
    /// 20 pt of room around it, nothing is inked in that room.
    @Test(arguments: [DynamicTypeSize.large, .xLarge, .xxLarge, .xxxLarge, .accessibility1, .accessibility3, .accessibility5])
    func noNameRunsPastTheSmallWidget(_ size: DynamicTypeSize) throws {
        let catalog = try TestData.catalog().sorted { $0.shortName.count > $1.shortName.count }
        for place in try catalog.prefix(8)+[park("jotr"), park("grsm")] {
            var builder = TonightTimeline(snapshot: SavedSkySnapshot(parks: [place], forecasts: [:]), large: false)
            let entry = builder.entry(at: now)
            for side in [116.0, 126, 138, 158] {
                let renderer = ImageRenderer(content: TonightWidgetView(previewFamily: .systemSmall, entry: entry).environment(\.dynamicTypeSize, size).frame(width: side, height: side).padding(20))
                renderer.scale = 1
                let ink = try MoonGlyphTests.Alpha(try #require(renderer.cgImage))
                let rows = (0..<ink.height).filter { y in (0..<ink.width).contains { ink($0, y) > 0.3 } }
                let first = try #require(rows.first), last = try #require(rows.last)
                #expect(first >= 19 && last <= ink.height-20, "\(place.id) \(size) \(side): drawn from \(first) to \(last) of \(ink.height)")
            }
        }
    }

    /// A star just after a word reads as a full stop: on the Home Screen faces the stars fade to a fifth or less within
    /// 3 pt of every word and mark (`shadesSky`), in both palettes, and stay whole 28 pt from any (a line of text is
    /// taller and wider than its letters, and the shade follows the line, 7 pt out with a soft edge). Measured as the sky would show through: the same face
    /// over white and over black differs only where the sky is seen, and the face drawn with no shade says where its
    /// own ink is, the Moon's dark side included.
    @Test func theStarsFadeUnderTheWords() throws {
        let scale = 2.0
        for (family, size) in [(WidgetFamily.systemSmall, CGSize(width: 126, height: 126)), (.systemMedium, CGSize(width: 289, height: 116)), (.systemLarge, CGSize(width: 289, height: 306))] {
            for id in ["whsa", "jotr"] { for nightVision in [false, true] {
                var builder = TonightTimeline(snapshot: SavedSkySnapshot(parks: [try park(id)], forecasts: [:], closures: id == "whsa" ? [id: "Dunes Drive closed"] : [:]), large: family == .systemLarge)
                let built = builder.entry(at: now)
                let entry = TonightEntry(date: built.date, night: built.night, nightVision: nightVision, week: built.week, month: built.month, closure: built.closure)
                func face(_ sky: Color, shaded: Bool) throws -> MoonGlyphTests.Alpha {
                    let renderer = ImageRenderer(content: TonightWidgetView(previewFamily: family, entry: entry, shadesStars: shaded).frame(width: size.width, height: size.height).background(sky))
                    renderer.scale = scale
                    return try MoonGlyphTests.Alpha(try #require(renderer.cgImage))
                }
                func seen(_ light: MoonGlyphTests.Alpha, _ dark: MoonGlyphTests.Alpha, _ i: Int) -> Int {
                    (0..<3).map { Int(light.pixels[i*4+$0])-Int(dark.pixels[i*4+$0]) }.max() ?? 0
                }
                let bareLight = try face(.white, shaded: false), bareDark = try face(.black, shaded: false)
                let light = try face(.white, shaded: true), dark = try face(.black, shaded: true)
                let w = dark.width, h = dark.height
                // Ink: wherever the unshaded face covers more than a twentieth of the sky.
                let ink = (0..<w*h).map { seen(bareLight, bareDark, $0) < 242 }
                let near = Self.within(ink, w, h, Int(3*scale)), far = Self.within(ink, w, h, Int(28*scale))
                var worst = (0, 0), open = (255, 0)
                for i in 0..<w*h where !ink[i] {
                    let through = seen(light, dark, i)
                    if near[i] { if through > worst.0 { worst = (through, i) } } else if !far[i], through < open.0 { open = (through, i) }
                }
                let label = "\(family) \(id) \(nightVision ? "night vision" : "full colour")"
                #expect(worst.0 <= 51, "\(label): \(worst.0) of 255 of the sky shows beside a word, at \(Double(worst.1%w)/scale), \(Double(worst.1/w)/scale)")
                #expect(open.0 >= 250, "\(label): \(open.0) of 255 of the sky shows away from the words, at \(Double(open.1%w)/scale), \(Double(open.1/w)/scale)")
            } }
        }
    }
    /// Whether any set pixel lies within `r` pixels (a square around each), from a summed table.
    private static func within(_ mask: [Bool], _ w: Int, _ h: Int, _ r: Int) -> [Bool] {
        var sum = [Int](repeating: 0, count: (w+1)*(h+1))
        for y in 0..<h {
            var row = 0
            for x in 0..<w { row += mask[y*w+x] ? 1 : 0; sum[(y+1)*(w+1)+x+1] = sum[y*(w+1)+x+1]+row }
        }
        return (0..<w*h).map { i in
            let x = i%w, y = i/w, x0 = max(0, x-r), x1 = min(w, x+r+1), y0 = max(0, y-r), y1 = min(h, y+r+1)
            return sum[y1*(w+1)+x1]-sum[y0*(w+1)+x1]-sum[y1*(w+1)+x0]+sum[y0*(w+1)+x0] > 0
        }
    }

    /// VoiceOver hears every night the medium and large widgets mark, each day with its score, in one short sentence: after
    /// the week's best on the medium, last on the large. A day's name stands before every score, so no two numbers are
    /// read back to back.
    @Test func theWeekIsSpokenNightByNight() throws {
        for (family, large) in [(WidgetFamily.systemMedium, false), (.systemLarge, true)] {
            var builder = TonightTimeline(snapshot: SavedSkySnapshot(parks: [try park("jotr")], forecasts: [:]), large: large)
            let entry = builder.entry(at: now)
            let night = try #require(entry.night)
            try #require(entry.week.count == 7)
            let spoken = TonightWidgetView.summary(night, entry: entry, family: family)
            let days = entry.week.enumerated().map { index, day in
                String(localized: "\(index == 0 ? String(localized: "tonight") : day.id.formatted(day.park.nightStyle().weekday(.wide))) \(day.score.value)")
            }
            let sentence = Sentences.end(String(localized: "\(String(localized: "Next 7 nights")): \(days.formatted(.list(type: .and)))"))
            #expect(spoken.hasSuffix(sentence), "\(family): \(spoken)")
            if family == .systemMedium, let best = WeekBest.label(entry.week) {
                let said = try #require(spoken.range(of: Sentences.end(best))), week = try #require(spoken.range(of: sentence))
                #expect(said.upperBound <= week.lowerBound)
            }
            let words = (family == .systemMedium ? spoken : sentence).components(separatedBy: CharacterSet.whitespaces.union(.punctuationCharacters)).filter { !$0.isEmpty }
            for (one, two) in zip(words, words.dropFirst()) { #expect(Int(one) == nil || Int(two) == nil, "\(family): \(one) \(two) read back to back in \(spoken)") }
        }
    }
}
private extension FaceNote {
    /// Every note's short line, a danger alert's with an illustrative headline.
    static var allShort: [String] { [FaceNote.unchecked, .versionsDiffer, .oldForecast, .oldSpotForecast, .forecastsOff].map(\.short) }
}

/// The size caption 2 is drawn at, as SwiftUI resolves it here.
private struct Caption2Size: View {
    @Environment(\.fontResolutionContext) private var context
    let found: (CGFloat) -> Void
    var body: some View { let _ = found(Font.caption2.resolve(in: context).pointSize); Color.black.frame(width: 4, height: 4) }
}

/// Draws each text as it stands and notes every line that starts inside a word of a text marked whole
/// (`WholeWordsMark`: a place's name, a band, what a score rests on). A line may start after a space, after a
/// hyphen or a slash, or beside a Japanese or Chinese character, as those lines break anywhere.
nonisolated struct WordAudit: TextRenderer {
    final class Log: Sendable {
        private let state = Mutex<(seen: Set<String>, broken: [String])>(([], []))
        func saw(_ words: String) { state.withLock { _ = $0.seen.insert(words) } }
        func broke(_ note: String) { state.withLock { $0.broken.append(note) } }
        func read() -> (seen: Set<String>, broken: [String]) { state.withLock { $0 } }
    }
    let log: Log
    let label: String
    func draw(layout: Text.Layout, in ctx: inout GraphicsContext) {
        var words: String?
        var firsts: [Text.Layout.CharacterIndex] = []
        for line in layout {
            ctx.draw(line)
            if let first = line.flatMap(\.characterIndices).min() { firsts.append(first) }
            for run in line where words == nil { words = run[WholeWordsMark.self]?.words }
        }
        guard let words, let origin = firsts.min() else { return }
        // Counted from the text's first character, the first line's.
        let starts = firsts.map { origin.distance(to: $0) }
        log.saw(words)
        let text = words as NSString
        for start in starts.dropFirst() where start > 0 && start < text.length {
            let (before, after) = (text.character(at: start - 1), text.character(at: start))
            if Self.mayBreak(before, after) { continue }
            let shown = { (part: String) in part.replacingOccurrences(of: WholeWordsLayout.joiner, with: "") }
            log.broke("\(label): \"\(shown(text.substring(to: start)))|\(shown(text.substring(from: start)))\"")
        }
    }
    private static func mayBreak(_ before: unichar, _ after: unichar) -> Bool {
        guard let b = Unicode.Scalar(before), let a = Unicode.Scalar(after) else { return true }
        let spaces = CharacterSet.whitespacesAndNewlines
        if spaces.contains(b) || spaces.contains(a) || "-‐–—/".unicodeScalars.contains(b) { return true }
        func cjk(_ s: Unicode.Scalar) -> Bool { (0x3000...0x30FF).contains(s.value) || (0x3400...0x9FFF).contains(s.value) || (0xFF00...0xFFEF).contains(s.value) }
        return cjk(b) || cjk(a)
    }
    /// Draws `view` once with every text read by the audit.
    @MainActor static func draw(_ view: some View, log: Log, label: String) {
        let renderer = ImageRenderer(content: view.textRenderer(WordAudit(log: log, label: label)))
        renderer.scale = 1
        _ = renderer.cgImage
    }
}
