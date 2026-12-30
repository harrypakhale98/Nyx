import Foundation
import Testing
@testable import Nyx

/// Going: the nights kept, when a change is worth saying, the better choice, the time to leave,
/// what is saved for offline use and the plan sent to someone. Real computed skies; scores set by hand.
@Suite struct GoingTests {
    let engine = AstronomyEngine()
    func sky(_ park: Park, _ day: String) throws -> SkyConditions {
        engine.conditions(for: park, on: park.evening(try #require(try? Date(day+"T20:00:00Z", strategy: .iso8601))))
    }
    func night(_ park: Park, _ sky: SkyConditions, score: Int, basis: CloudBasis = .forecast, limit: ScoreLimit? = nil) -> Night {
        Night(park: park, sky: sky, score: DarknessScore(value: score, moonPoints: 30, cloudPoints: 20, bortlePoints: 16, lengthPoints: 10, basis: basis, limit: limit),
              cloudCover: 10, forecastUpdated: .now)
    }

    // MARK: The nights kept

    @MainActor @Test func keepsSoonestFourAndLetsOldNightsGo() throws {
        let defaults = isolatedDefaults()
        let store = GoingNights(defaults: defaults), jotr = try park("jotr")
        let days = ["2026-10-24", "2026-10-22", "2026-10-26", "2026-10-23", "2026-10-28"]
        for (index, day) in days.enumerated() { store.go(night(jotr, try sky(jotr, day), score: 70+index)) }
        #expect(store.nights.count == GoingNights.limit)
        // A fifth night is refused, never pushed in by dropping one.
        #expect(!store.go(night(jotr, try sky(jotr, "2026-10-30"), score: 90)))
        #expect(store.nights.map(\.night) == store.nights.map(\.night).sorted())
        let latest = try sky(jotr, "2026-10-28").evening
        #expect(!store.nights.contains { $0.night == latest })
        // Kept on this iPhone, read back as written.
        #expect(GoingNights(defaults: defaults).nights == store.nights)
        // Going twice keeps one; the first score stays the one changes are measured from.
        let first = try #require(store.nights.first)
        store.go(night(jotr, try sky(jotr, "2026-10-22"), score: 20))
        #expect(store.nights.first == first)
        store.prune(now: first.night.addingTimeInterval(37*3600))
        #expect(!store.nights.contains(first))
    }
    @MainActor @Test func driveAndAnnouncedAreKept() throws {
        let store = GoingNights(defaults: isolatedDefaults()), jotr = try park("jotr")
        store.go(night(jotr, try sky(jotr, "2026-10-24"), score: 82))
        let going = try #require(store.nights.first)
        store.setDrive(195, for: going); store.announced(60, for: going)
        #expect(store.nights.first?.driveMinutes == 195 && store.nights.first?.announcedScore == 60)
        store.stop(going)
        #expect(store.nights.isEmpty)
    }

    // MARK: When a change is worth saying

    @Test func fallIsFifteenOrALowerBand() {
        #expect(GoingCheck.fell(chosen: 82, to: 67))
        // Twelve points within one band (Good) is not a fall.
        #expect(!GoingCheck.fell(chosen: 72, to: 60))
        // Into a lower band by more than a few points: Excellent 78 to Good 72.
        #expect(GoingCheck.fell(chosen: 78, to: 72))
        // Across a band edge by two points is not news.
        #expect(!GoingCheck.fell(chosen: 76, to: 74))
    }
    @Test func announcedOnceThenOnlyIfFurther() throws {
        let jotr = try park("jotr"), sky = try sky(jotr, "2026-10-24")
        var going = GoingNight(parkID: "jotr", night: sky.evening, chosenScore: 82, chosenAt: .now)
        #expect(GoingCheck.announces(going, night: night(jotr, sky, score: 60)))
        going.announcedScore = 60
        #expect(!GoingCheck.announces(going, night: night(jotr, sky, score: 55)))
        #expect(GoingCheck.announces(going, night: night(jotr, sky, score: 50)))
        // A month's usual clouds alone never trigger an alert.
        #expect(!GoingCheck.announces(GoingNight(parkID: "jotr", night: sky.evening, chosenScore: 82, chosenAt: .now), night: night(jotr, sky, score: 40, basis: .usual)))
    }
    @Test func statusReadsTheNight() throws {
        let jotr = try park("jotr"), sky = try sky(jotr, "2026-10-24")
        #expect(GoingCheck.status(chosen: 82, night: night(jotr, sky, score: 80), agreement: ModelAgreement(low: 5, high: 10)) == .good)
        #expect(GoingCheck.status(chosen: 82, night: night(jotr, sky, score: 80), agreement: ModelAgreement(low: 0, high: 70)) == .uncertain)
        #expect(GoingCheck.status(chosen: 82, night: night(jotr, sky, score: 80, basis: .usual), agreement: nil) == .uncertain)
        #expect(GoingCheck.status(chosen: 82, night: night(jotr, sky, score: 50), agreement: nil) == .worse)
    }

    // MARK: The better choice

    @Test func alternativeIsClearlyBetterOpenAndNear() throws {
        let jotr = try park("jotr"), deva = try park("deva")
        let friday = try sky(jotr, "2026-10-23"), saturday = try sky(jotr, "2026-10-24")
        let shown = night(jotr, friday, score: 50)
        let same = [night(jotr, saturday, score: 72)]
        let near = [(night: night(deva, try sky(deva, "2026-10-23"), score: 72), meters: 200_000.0, closed: false)]
        // Equal scores: the same place first.
        #expect(GoingCheck.alternative(to: shown, sameplace: same, nearby: near)?.meters == nil)
        // A higher score elsewhere wins; a closed place never does.
        let better = [(night: night(deva, try sky(deva, "2026-10-23"), score: 80), meters: 120_000.0, closed: false)]
        #expect(GoingCheck.alternative(to: shown, sameplace: same, nearby: better)?.night.park.id == "deva")
        let closed = [(night: night(deva, try sky(deva, "2026-10-23"), score: 95), meters: 120_000.0, closed: true)]
        #expect(GoingCheck.alternative(to: shown, sameplace: same, nearby: closed)?.night.park.id == "jotr")
        // Not 10 better, or not Good: nothing.
        #expect(GoingCheck.alternative(to: shown, sameplace: [night(jotr, saturday, score: 58)], nearby: []) == nil)
        #expect(GoingCheck.alternative(to: night(jotr, friday, score: 70), sameplace: [night(jotr, saturday, score: 75)], nearby: []) == nil)
        // A place elsewhere names its distance as straight-line, never as if it were a drive.
        let elsewhere = try #require(GoingCheck.alternative(to: shown, sameplace: same, nearby: better))
        #expect(GoingCheck.sentence(elsewhere).hasSuffix(" away in a straight line."))
    }
    /// A night that counts no clouds is never the clearly better choice for a night whose clouds are
    /// counted, however high it reads; against one that counts none too, it can be.
    @Test func alternativeNeverOffersANightThatCountsNoClouds() throws {
        let jotr = try park("jotr"), deva = try park("deva")
        let friday = try sky(jotr, "2026-10-23"), saturday = try sky(jotr, "2026-10-24")
        func cloudless(_ park: Park, _ sky: SkyConditions, _ score: Int) -> Night {
            Night(park: park, sky: sky, score: DarknessScore(value: score, moonPoints: 40, cloudPoints: nil, bortlePoints: 20, lengthPoints: 15, basis: .usual),
                  cloudCover: nil, forecastUpdated: nil)
        }
        let fallen = night(jotr, friday, score: 50)
        let moonOnly = [(night: cloudless(deva, try sky(deva, "2026-10-23"), 97), meters: 120_000.0, closed: false)]
        // Only the Moon-and-darkness 97: nothing to offer.
        #expect(GoingCheck.alternative(to: fallen, sameplace: [cloudless(jotr, saturday, 96)], nearby: moonOnly) == nil)
        // Beside a night that counts clouds, that night is offered, though it reads lower.
        let counted = [night(jotr, saturday, score: 72)]
        #expect(GoingCheck.alternative(to: fallen, sameplace: counted, nearby: moonOnly)?.night.park.id == "jotr")
        // A kept night that counts no clouds itself can be offered one that counts them first.
        let bare = cloudless(jotr, friday, 50)
        #expect(GoingCheck.alternative(to: bare, sameplace: counted, nearby: moonOnly)?.night.score.value == 72)
        #expect(GoingCheck.alternative(to: bare, sameplace: [], nearby: moonOnly)?.night.park.id == "deva")
    }
    @Test func summarySaysNowThenWhyThenTheChoice() throws {
        let jotr = try park("jotr"), sky = try sky(jotr, "2026-10-23")
        let going = GoingNight(parkID: "jotr", night: sky.evening, chosenScore: 82, chosenAt: .now)
        let fallen = night(jotr, sky, score: 48, limit: .clouds(48))
        let better = GoingCheck.Alternative(night: night(jotr, try self.sky(jotr, "2026-10-24"), score: 86), meters: nil)
        let words = GoingCheck.summary(going, night: fallen, alternative: better)
        #expect(words.hasPrefix("Now 48, Fair, down from 82 when you chose it."))
        #expect(words.contains("Clouds limit this night to 48."))
        #expect(words.hasSuffix("is 86 there."))
    }

    // MARK: Leaving and being ready

    @Test func leaveByWorksBackFromSunset() throws {
        let jotr = try park("jotr"), sky = try sky(jotr, "2026-10-24")
        let sunset = try #require(sky.sunset)
        #expect(LeaveBy.time(sky: sky, driveMinutes: 195) == sunset.addingTimeInterval(-195*60))
        #expect(LeaveBy.time(sky: sky, driveMinutes: nil) == nil)
        let here = try #require(LeaveBy.line(park: jotr, sky: sky, driveMinutes: 195, deviceZone: jotr.timeZone))
        #expect(here.hasPrefix("Leave by ") && here.contains("to arrive before sunset (\(jotr.time(sunset)))."))
        #expect(!here.contains("your time"))
        // From another time zone, the person's own clock too.
        let eastern = try #require(TimeZone(identifier: "America/New_York"))
        let away = try #require(LeaveBy.line(park: jotr, sky: sky, driveMinutes: 195, deviceZone: eastern))
        #expect(away.contains("your time."))
        #expect(LeaveBy.drive(195).contains("3") && LeaveBy.drive(195).contains("15"))
    }
    @Test func offlineLineSaysWhatIsKeptAndHowOld() throws {
        let jotr = try park("jotr"), now = Date()
        let fresh = OfflineReady.line(park: jotr, forecast: now.addingTimeInterval(-3600), alerts: now.addingTimeInterval(-1800), parkServicePlace: true, now: now)
        #expect(fresh.contains("park alerts from") && !fresh.contains("Refresh before"))
        let old = OfflineReady.line(park: jotr, forecast: now.addingTimeInterval(-8*3600), alerts: nil, parkServicePlace: true, now: now)
        #expect(!old.contains("park alerts") && old.hasSuffix("Refresh before you lose signal."))
        #expect(OfflineReady.line(park: jotr, forecast: nil, alerts: nil, parkServicePlace: true, now: now).hasPrefix("No cloud forecast is saved"))
        // Cloud forecasts off: a kept forecast still counts, so its age is said, with no refresh that would ask for nothing.
        let off = OfflineReady.line(park: jotr, forecast: now.addingTimeInterval(-8*3600), alerts: nil, parkServicePlace: true, forecastsOn: false, now: now)
        #expect(off.hasPrefix("Saved on this iPhone") && !off.contains("Refresh before"))
        #expect(OfflineReady.line(park: jotr, forecast: nil, alerts: nil, parkServicePlace: true, forecastsOn: false, now: now).hasPrefix("Cloud forecasts are off"))
        // The same at a saved spot with its own switch off; that switch says nothing about a park.
        let spot = Place(spotID: "pin:00000000-0000-4000-8000-0000000000e1", name: "Pullout", latitude: 34, longitude: -116, timeZoneID: "America/Los_Angeles", countryCode: "US", region: "CA")
        let kept = OfflineReady.line(park: spot, forecast: now.addingTimeInterval(-8*3600), alerts: nil, parkServicePlace: false, spotForecastsOn: false, now: now)
        #expect(kept.hasPrefix("Saved on this iPhone") && !kept.contains("Refresh before"))
        #expect(OfflineReady.line(park: spot, forecast: nil, alerts: nil, parkServicePlace: false, spotForecastsOn: false, now: now).hasPrefix("Clouds at your saved spots is off"))
        #expect(OfflineReady.line(park: jotr, forecast: now.addingTimeInterval(-8*3600), alerts: nil, parkServicePlace: true, spotForecastsOn: false, now: now).hasSuffix("Refresh before you lose signal."))
    }

    /// A leave reminder for a night let go is taken back even while Nyx may not notify: iOS keeps
    /// pending requests while notifications are off and delivers them once they are back on. One for
    /// a night still kept stays; with permission back it is written again.
    @MainActor @Test func leaveReminderGoesWithTheNightWithoutPermission() async throws {
        let defaults = isolatedDefaults()
        defaults.set(true, forKey: "notificationsEnabled")
        let model = PlanModel(weather: WeatherService(transport: StubHTTP([:]), persist: false), parkStore: ParkStore(transport: StubHTTP([:]), persist: false),
                              detail: ForecastDetailService(transport: StubHTTP([:]), persist: false), aurora: Offline.aurora, defaults: isolatedDefaults())
        let store = GoingNights(defaults: isolatedDefaults()), jotr = try park("jotr")
        let sky = try sky(jotr, "2026-10-24")
        // The morning of that day, well before the time to leave.
        let now = sky.evening.addingTimeInterval(-9*3600)
        store.go(night(jotr, sky, score: 82), now: now)
        let kept = try #require(store.nights.first)
        store.setDrive(120, for: kept)
        let center = StubNotifications()
        await GoingWatch.check(model, now: now, center: center, store: store, defaults: defaults)
        let leave = GoingWatch.prefix + "leave-" + kept.id
        #expect(await center.pendingIDs().contains(leave))
        // Notifications off in iOS Settings: the kept night's reminder stays as it was.
        await center.setAllowed(false)
        await GoingWatch.check(model, now: now, center: center, store: store, defaults: defaults)
        #expect(await center.pendingIDs().contains(leave))
        // The night let go while they are off: its reminder goes, and nothing new is added.
        let added = await center.addCount
        store.stop(kept)
        await GoingWatch.check(model, now: now, center: center, store: store, defaults: defaults)
        #expect(await !center.pendingIDs().contains(leave))
        #expect(await center.addCount == added)
        // Nyx's own switch off: the same.
        await center.setAllowed(true)
        store.go(night(jotr, sky, score: 82), now: now)
        let again = try #require(store.nights.first)
        store.setDrive(120, for: again)
        await GoingWatch.check(model, now: now, center: center, store: store, defaults: defaults)
        #expect(await center.pendingIDs().contains(GoingWatch.prefix + "leave-" + again.id))
        defaults.set(false, forKey: "notificationsEnabled")
        store.setDrive(nil, for: again)
        await GoingWatch.check(model, now: now, center: center, store: store, defaults: defaults)
        #expect(await !center.pendingIDs().contains { $0.hasPrefix(GoingWatch.prefix + "leave-") })
    }

    /// Both reminders about a kept night, that it has changed and that it is time to leave, open with the
    /// park's danger alert where no closure stands; a closure always takes its place.
    @MainActor @Test(arguments: [false, true]) func bothRemindersSayADangerAlertWhereNoClosureStands(closed: Bool) async throws {
        let defaults = isolatedDefaults()
        defaults.set(true, forKey: "notificationsEnabled")
        let model = PlanModel(weather: WeatherService(transport: StubHTTP([:]), persist: false), parkStore: ParkStore(transport: StubHTTP([:]), persist: false),
                              detail: ForecastDetailService(transport: StubHTTP([:]), persist: false), aurora: Offline.aurora, defaults: isolatedDefaults())
        let store = GoingNights(defaults: isolatedDefaults()), jotr = try park("jotr"), sky = try sky(jotr, "2026-10-24")
        let now = sky.evening.addingTimeInterval(-9*3600)
        model.presentOverride = now
        // Overcast since it was chosen at 82: the night has changed.
        let hours = (0..<96).map { floor(now.timeIntervalSince1970/3600)*3600-86400+Double($0)*3600 }
        model.forecasts["jotr"] = Forecast(updated: now, times: hours, clouds: hours.map { _ in 100 })
        var alerts = [ParkAlert(id: "d", title: "Extreme heat", description: "", category: "Danger")]
        if closed { alerts.append(ParkAlert(id: "c", title: "Keys View Road closed", description: "", category: "Park Closure")) }
        model.enrichments["jotr"] = ParkEnrichment(updated: now, alerts: alerts, programs: [], description: nil, programsUpdated: nil)
        store.go(night(jotr, sky, score: 82), now: now)
        store.setDrive(120, for: try #require(store.nights.first))
        let center = StubNotifications()
        await GoingWatch.check(model, now: now, center: center, store: store, defaults: defaults)
        let bodies = await center.requests.map(\.body)
        #expect(bodies.count == 2)
        for body in bodies {
            #expect(body.hasPrefix(closed ? "Closure alert: " : "Safety alert: Extreme heat. "), "\(body)")
            #expect(body.contains("Safety alert") != closed, "\(body)")
        }
    }

    // MARK: Telling someone

    @Test func planNamesThePlaceTimesAndHelp() throws {
        let jotr = try park("jotr"), sky = try sky(jotr, "2026-10-24")
        let spot = jotr.viewingSpots.first
        let message = TellSomeone.message(night: night(jotr, sky, score: 80), spot: spot, closure: "Geology tour road temporarily closed")
        #expect(message.contains(spot?.name ?? jotr.shortName))
        #expect(message.contains("https://maps.apple.com/?ll="))
        #expect(message.contains("I expect to be back by sunrise"))
        #expect(message.contains("Closure alert: Geology tour road temporarily closed."))
        #expect(message.contains("call 911"))
        // Where no closure stands, the danger alert; never both.
        let danger = TellSomeone.message(night: night(jotr, sky, score: 80), spot: spot, closure: nil, danger: "Extreme heat")
        #expect(danger.contains("Safety alert: Extreme heat."))
        #expect(TellSomeone.message(night: night(jotr, sky, score: 80), spot: spot, closure: "Geology tour road temporarily closed", danger: "Extreme heat") == message)
        let catalog = try TestData.catalog()
        let abroad = try #require(catalog.first { $0.countryCode != "US" })
        let away = TellSomeone.message(night: night(abroad, try self.sky(abroad, "2026-10-24"), score: 80), spot: nil, closure: nil)
        #expect(away.contains("local emergency number") && !away.contains("911"))
        // A spot saved in a US territory, whose country code is its own: 911 there too.
        let rico = Place(spotID: "pin:3f2a8c1e-5b7d-4e9a-8c6f-1d2e3f4a5b6c", name: "La Parguera", latitude: 17.97, longitude: -67.05,
                         timeZoneID: "America/Puerto_Rico", countryCode: "PR", region: "", grid: SkyGrid(bundle: .main, layers: []))
        let island = TellSomeone.message(night: night(rico, try self.sky(rico, "2026-10-24"), score: 80), spot: nil, closure: nil)
        #expect(island.contains("call 911"))
    }
    @Test func goingPlacesAreFollowed() {
        let ids = SavedSkySync.followedIDs(saved: ["jotr"], home: "chis", tonight: nil, watch: [], widgets: [], going: ["deva", "jotr"])
        #expect(ids.contains("deva"))
        #expect(ids.filter { $0 == "jotr" }.count == 1)
    }
}
