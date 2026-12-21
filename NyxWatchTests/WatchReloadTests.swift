import Foundation
import Testing
@testable import NyxWatch

/// When a new context from the iPhone reloads the watch's faces (`WatchStore.apply`): only a newer
/// context is applied (`WatchContext.isNewer`), and the complications and Smart Stack reload when
/// something they read changed (`WatchContext.readsSameOnFaces`) or a chooser's pick gave way
/// (`releasesPin`), never for a resend or a change only the app reads. `WatchStore` itself writes to
/// the App Group and WidgetCenter, so its decision is tested through these rules (seam proposed in
/// the report: `WatchContext.reloadsFaces`).
@Suite struct WatchReloadTests {
    static let sent = Date(timeIntervalSince1970: 1_804_998_600) // 2027-03-14 04:30 UTC, 2027-03-13 20:30 in California

    /// Every value a context carries, each set, so the encoded context names every key it can send.
    struct Fields {
        var sent = WatchReloadTests.sent
        var savedParkIDs = ["jotr", "pin:test"]
        var homeParkID = "jotr"
        var nightVision = false
        var brighterRed = false
        var forecasts: [String: CompactForecast] = [:]
        var details: [String: CompactDetail] = [:]
        var closures = ["deva": "Badwater Road closed"]
        var ranges = ["jotr": ["2027-03-13": [70, 82]]]
        var places: [Place] = []
        var usualClouds = ["pin:test": CloudClimate.Months(cloud: Array(repeating: 30, count: 12), clear: Array(repeating: 50, count: 12))]
        var tonightParkID: String? = "jotr"
        var watchParkIDs = ["deva"]
        var droppedParkIDs = ["grba"]
        var dataVersion: String? = "0123abcd"
        var sequence: Int64? = 41
        var aurora: AuroraOutlook? = AuroraOutlook(updated: WatchReloadTests.sent, periods: [.init(start: WatchReloadTests.sent, kp: 4, predicted: true)])
        var tonightNight: String? = "2027-03-13"
        var spotForecastsOff = false
        var dusk: [Double]? = [34.1, -116.2]
        var alertsOff = false
        var smokeOff = false
        var checkedParkIDs: [String]? = ["jotr", "deva"]
        var alertsRefusal: MissingInput.KeyRefusal? = .shared
        var alertsBusy = false
        var dangers = ["jotr": "Flash Flood Warning"]
        var forecastsOff = false

        var context: WatchContext {
            WatchContext(sent: sent, savedParkIDs: savedParkIDs, homeParkID: homeParkID, nightVision: nightVision, brighterRed: brighterRed,
                         forecasts: forecasts, details: details, closures: closures, ranges: ranges, places: places, usualClouds: usualClouds,
                         tonightParkID: tonightParkID, watchParkIDs: watchParkIDs, droppedParkIDs: droppedParkIDs, dataVersion: dataVersion,
                         sequence: sequence, aurora: aurora, tonightNight: tonightNight, spotForecastsOff: spotForecastsOff, dusk: dusk,
                         alertsOff: alertsOff, smokeOff: smokeOff, checkedParkIDs: checkedParkIDs, alertsRefusal: alertsRefusal,
                         alertsBusy: alertsBusy, dangers: dangers, forecastsOff: forecastsOff)
        }
    }

    /// The base: a saved spot sent whole, Joshua Tree's clouds with smoke, and every optional field set.
    static func base() throws -> Fields {
        var fields = Fields()
        let jotr = try watchPark("jotr")
        fields.places = [try spot(from: jotr, id: "pin:test")]
        let from = sent.addingTimeInterval(-3600), to = sent.addingTimeInterval(40*3600)
        let forecast = hourlyForecast(updated: sent.addingTimeInterval(-1800), start: from)
        fields.forecasts = ["jotr": try #require(CompactForecast(forecast, from: from, to: to))]
        let air = hourlySeries(updated: sent.addingTimeInterval(-1800), start: from, keys: ["aerosol_optical_depth"])
        fields.details = ["jotr": try #require(CompactDetail(ForecastDetail(air: air), upper: false, from: from, to: to))]
        return fields
    }

    /// One change per key the iPhone sends, and whether a face reads it.
    static func changes() throws -> [(key: String, facesRead: Bool, change: (inout Fields) -> Void)] {
        let from = sent.addingTimeInterval(-3600), to = sent.addingTimeInterval(40*3600)
        let cloudier = try #require(CompactForecast(hourlyForecast(updated: sent, start: from, cloud: 80), from: from, to: to))
        let smokier = try #require(CompactDetail(ForecastDetail(air: hourlySeries(updated: sent, start: from, keys: ["aerosol_optical_depth"], value: 0.9)),
                                                 upper: false, from: from, to: to))
        let moved = try spot(from: try watchPark("deva"), id: "pin:test")
        return [
            // What a face reads: each reloads the complications.
            ("savedParkIDs", true, { $0.savedParkIDs = ["deva"] }),
            ("homeParkID", true, { $0.homeParkID = "deva" }),
            ("nightVision", true, { $0.nightVision = true }),
            ("brighterRed", true, { $0.brighterRed = true }),
            ("forecasts", true, { $0.forecasts["jotr"] = cloudier }),
            ("details", true, { $0.details["jotr"] = smokier }),
            ("closures", true, { $0.closures["jotr"] = "Keys View Road closed" }),
            ("places", true, { $0.places = [moved] }),
            ("usualClouds", true, { $0.usualClouds["pin:test"] = CloudClimate.Months(cloud: Array(repeating: 70, count: 12), clear: Array(repeating: 10, count: 12)) }),
            ("tonightParkID", true, { $0.tonightParkID = "deva" }),
            ("tonightNight", true, { $0.tonightNight = "2027-03-14" }),
            ("dusk", true, { $0.dusk = [36.5, -117.1] }),
            ("dataVersion", true, { $0.dataVersion = "ffff0000" }),
            ("forecastsOff", true, { $0.forecastsOff = true }),
            ("spotForecastsOff", true, { $0.spotForecastsOff = true }),
            ("dangers", true, { $0.dangers = [:] }),
            ("alertsOff", true, { $0.alertsOff = true }),
            ("checkedParkIDs", true, { $0.checkedParkIDs = ["jotr"] }),
            // What only the app reads: none reloads them.
            ("sent", false, { $0.sent = sent.addingTimeInterval(600) }),
            ("sequence", false, { $0.sequence = 42 }),
            ("ranges", false, { $0.ranges = ["jotr": ["2027-03-13": [60, 90]]] }),
            ("watchParkIDs", false, { $0.watchParkIDs = ["deva", "grba"] }),
            ("droppedParkIDs", false, { $0.droppedParkIDs = [] }),
            ("aurora", false, { $0.aurora = nil }),
            ("smokeOff", false, { $0.smokeOff = true }),
            ("alertsRefusal", false, { $0.alertsRefusal = .own }),
            ("alertsBusy", false, { $0.alertsBusy = true }),
        ]
    }

    /// A face reloads for every change to what it shows (a score's clouds, smoke, closure, danger
    /// alert, whether its closures were checked, the red, the place it follows) and for none of what
    /// only the app shows (models' range, aurora, switches the app alone names), so a resend never
    /// costs the wrist a reload.
    @Test func eachSentFieldReloadsTheFacesOnlyWhenAFaceReadsIt() throws {
        let base = try Self.base().context
        for row in try Self.changes() {
            var fields = try Self.base()
            row.change(&fields)
            let changed = fields.context
            // Control: the row really changed what the iPhone sent, so a "same" answer is not a no-op.
            #expect(changed != base, "\(row.key) changed nothing")
            #expect(changed.readsSameOnFaces(as: base) == !row.facesRead, "\(row.key)")
            #expect(base.readsSameOnFaces(as: changed) == !row.facesRead, "\(row.key), compared the other way")
        }
        // The same context sent again reads the same.
        #expect(base.readsSameOnFaces(as: try Self.base().context))
    }

    /// A field added to the context later must be placed on one side or the other: the table above
    /// names every key the iPhone sends (except the shape's version), so a new one fails here until
    /// someone decides whether a face reads it.
    @Test func theTableNamesEveryKeyTheIPhoneSends() throws {
        let data = try #require(try Self.base().context.data)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let sentKeys = Set(object.keys).subtracting(["version"])
        let tableKeys = Set(try Self.changes().map(\.key))
        #expect(sentKeys == tableKeys)
        // Control: a key the table missed is visible to this check.
        #expect(sentKeys != tableKeys.subtracting(["dangers"]))
    }

    /// An iPhone from before Tonight's night was sent: the moment sent stands in for it, so a face
    /// that follows Tonight's pick reloads when the same pick is sent on a later day.
    @Test func anOlderIPhonesPickWithoutItsNightReloadsWhenSentLater() throws {
        var older = try Self.base()
        older.tonightNight = nil
        var later = older
        later.sent = Self.sent.addingTimeInterval(86400)
        #expect(!later.context.readsSameOnFaces(as: older.context))
        // With the night sent, the same move in time is only a resend.
        let dated = try Self.base()
        var datedLater = dated
        datedLater.sent = Self.sent.addingTimeInterval(86400)
        #expect(datedLater.context.readsSameOnFaces(as: dated.context))
    }

    /// Each send arrives twice and activation hands the stored one over again: only a newer context
    /// is applied, by the iPhone's count when both carry one (a clock set back never holds a new one
    /// out), else by when it was sent. The first context is always applied.
    @Test func onlyANewerContextIsApplied() throws {
        let held = try Self.base().context
        var resent = try Self.base(); resent.sent = Self.sent.addingTimeInterval(60)
        var counted = try Self.base(); counted.sent = Self.sent.addingTimeInterval(-3600); counted.sequence = 42
        var late = try Self.base(); late.sequence = 40; late.sent = Self.sent.addingTimeInterval(3600)
        var uncounted = try Self.base(); uncounted.sequence = nil
        var uncountedLater = uncounted; uncountedLater.sent = Self.sent.addingTimeInterval(1)
        #expect(WatchContext.isNewer(held, than: nil))
        #expect(!WatchContext.isNewer(held, than: held))
        #expect(!WatchContext.isNewer(resent.context, than: held), "same count, later clock: a resend")
        #expect(WatchContext.isNewer(counted.context, than: held), "higher count, iPhone clock set back")
        #expect(!WatchContext.isNewer(late.context, than: held), "a late queued transfer")
        #expect(WatchContext.isNewer(uncountedLater.context, than: uncounted.context))
        #expect(!WatchContext.isNewer(uncounted.context, than: uncountedLater.context))
    }

    /// A watch app from before danger alerts kept the rest of a hand-over without them. After it updates,
    /// activation hands over the same data again, with the same number: it is taken once, so the alert shows,
    /// and never again after that, nor for a resend or a late transfer.
    @Test func theSameHandOverReadMoreFullyIsApplied() throws {
        let whole = try Self.base().context
        let data = try #require(whole.data)
        var fields = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(fields.removeValue(forKey: "dangers") != nil)
        let held = try JSONDecoder().decode(WatchContext.self, from: JSONSerialization.data(withJSONObject: fields))
        #expect(held.dangers.isEmpty)
        #expect(!WatchContext.isNewer(whole, than: held))
        #expect(WatchContext.completes(whole, held: held))
        #expect(!whole.readsSameOnFaces(as: held), "the faces reload for the alert")
        #expect(!WatchContext.completes(whole, held: whole))
        #expect(!WatchContext.completes(whole, held: nil))
        var resent = try Self.base(); resent.sent = Self.sent.addingTimeInterval(60)
        var late = try Self.base(); late.sequence = 40
        var uncounted = try Self.base(); uncounted.sequence = nil
        #expect(!WatchContext.completes(resent.context, held: held))
        #expect(!WatchContext.completes(late.context, held: held))
        #expect(!WatchContext.completes(uncounted.context, held: held))
    }

    /// A place picked in the first-launch chooser gives way (and the faces reload) once the iPhone
    /// names Tonight's places; a place kept from its own page stays, and a context naming nothing
    /// releases nothing.
    @Test func aChoosersPickGivesWayToTheIPhonesAnswer() throws {
        let answers = try Self.base().context
        var silent = try Self.base(); silent.savedParkIDs = []; silent.tonightParkID = nil
        #expect(answers.releasesPin("deva", provisional: true))
        #expect(!answers.releasesPin("deva", provisional: false))
        #expect(!answers.releasesPin(nil, provisional: true))
        #expect(!silent.context.releasesPin("deva", provisional: true))
    }

    /// The Moon pictures (`WatchStore.apply(_:now:)`): a set made later replaces the held one, a
    /// late one never does, and nights that ended two days before `now` are dropped so the file never grows.
    @Test func moonsReplaceOnlyWhenNewerAndDropPastNights() throws {
        let now = Self.sent, png = Data(repeating: 7, count: 32)
        let nights = [-3, -1, 0, 2].map { now.addingTimeInterval(Double($0)*86400) }
        let moons = WatchMoons(sent: now, images: Dictionary(uniqueKeysWithValues: nights.map { (WatchMoons.key(park: "jotr", night: $0), png) }))
        let older = WatchMoons(sent: now.addingTimeInterval(-60), images: [:])
        #expect(WatchMoons.isNewer(moons, than: nil))
        #expect(WatchMoons.isNewer(moons, than: older))
        #expect(!WatchMoons.isNewer(older, than: moons))
        #expect(!WatchMoons.isNewer(moons, than: moons))
        // The cutoff `apply` uses: two days before now.
        let kept = moons.pruned(before: now.addingTimeInterval(-2*86400))
        #expect(Set(kept.images.keys) == Set(nights.dropFirst().map { WatchMoons.key(park: "jotr", night: $0) }))
        #expect(kept.sent == moons.sent)
    }
}
