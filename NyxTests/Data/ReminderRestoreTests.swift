import Foundation
import Testing
@testable import Nyx

/// Reminders after a restored backup, a switch turned off mid-run, and saved spots with no journal store.
@MainActor struct ReminderRestoreTests {
    let now = Date(timeIntervalSince1970: 1_790_899_200)
    func night(_ id: String, daysAhead: Int, engine: AstronomyEngine = AstronomyEngine()) throws -> Night {
        let all = try ParkData.load()
        let p = try #require(all.first { $0.id == id })
        return Night(park: p, sky: engine.conditions(for: p, on: p.date(now, addingDays: daysAhead)),
                     score: DarknessScore(value: 94, moonPoints: 39, cloudPoints: 24, bortlePoints: 18, lengthPoints: 13), cloudCover: 4, forecastUpdated: now)
    }

    /// A backup restored to a new iPhone keeps the ledger, not iOS's pending reminders: a night whose
    /// evening has not come was never announced, so it is planned again.
    @Test func aRestoredLedgerDoesNotHoldANightThatNeverFired() async throws {
        let future = try night("jotr", daysAhead: 2)
        let id = NotificationScheduler.identifier(park: future.park, night: future.id)
        let center = StubNotifications(), ledger = ReminderLedger(suite: "nyx-ledger-test-\(UUID().uuidString)")
        ledger.record([id], now: now)
        await NotificationScheduler(center: center, ledger: ledger).reschedule(nights: [future], now: now)
        #expect(await center.pendingIDs() == [id])
    }
    /// One whose evening has passed and is neither pending nor delivered fired and was cleared: it counts.
    @Test func aNightWhoseEveningPassedStillCountsAsAnnounced() async throws {
        let tonight = try night("jotr", daysAhead: 1)
        let id = NotificationScheduler.identifier(park: tonight.park, night: tonight.id)
        let center = StubNotifications(), ledger = ReminderLedger(suite: "nyx-ledger-test-\(UUID().uuidString)")
        // Planned a day later than the fixture's evening: 18:00 the evening before is past.
        let later = tonight.id.addingTimeInterval(-3600)
        ledger.record([id], now: later)
        await NotificationScheduler(center: center, ledger: ledger).reschedule(nights: [tonight], now: later)
        #expect(await center.pendingIDs().isEmpty)
    }
    /// A clock set back well behind the ledger's last write cannot make a reminder already seen look unfired.
    @Test func aClockSetBackDoesNotRepeatAReminder() async throws {
        let future = try night("jotr", daysAhead: 2)
        let id = NotificationScheduler.identifier(park: future.park, night: future.id)
        let center = StubNotifications(), ledger = ReminderLedger(suite: "nyx-ledger-test-\(UUID().uuidString)")
        ledger.record([id], now: future.id.addingTimeInterval(86400))
        await NotificationScheduler(center: center, ledger: ledger).reschedule(nights: [future], now: now)
        #expect(await center.pendingIDs().isEmpty)
    }
    @Test func earliestFireReadsBothKindsOfIdentifier() {
        let stamp = 1_791_000_000.0
        #expect(NotificationScheduler.earliestFire("nyx-night-jotr-\(Int(stamp))") == Date(timeIntervalSince1970: stamp - 19 * 3600))
        #expect(NotificationScheduler.earliestFire("nyx-night-pin:ab-cd-meteors-\(Int(stamp))") == Date(timeIntervalSince1970: stamp + 3 * 3600))
        #expect(NotificationScheduler.earliestFire("nyx-going-leave-x") == nil)
    }
    /// A reminder that lands after the switch's own cancel is taken back when the run ends.
    @Test func aReminderAddedWhileSwitchedOffIsTakenBack() async throws {
        let future = try night("jotr", daysAhead: 2)
        let suite = "nyx-ledger-test-\(UUID().uuidString)"
        let center = StubNotifications(), ledger = ReminderLedger(suite: suite)
        UserDefaults(suiteName: suite)?.set(true, forKey: "notificationsEnabled")
        await center.onAdd { _ in UserDefaults(suiteName: suite)?.set(false, forKey: "notificationsEnabled") }
        await NotificationScheduler(center: center, ledger: ledger).reschedule(nights: [future], now: now)
        #expect(await center.pendingIDs().isEmpty)
        #expect(ledger.ids.isEmpty)
    }

    func model() -> PlanModel {
        PlanModel(weather: WeatherService(transport: StubHTTP([:]), persist: false), parkStore: ParkStore(transport: StubHTTP([:]), persist: false),
                  detail: ForecastDetailService(transport: StubHTTP([:]), persist: false), aurora: Offline.aurora, defaults: isolatedDefaults())
    }
    /// With the journal store unopened, the empty stand-in's spots never replace the ones held.
    @Test func savedSpotsSurviveAnEmptyStandInStore() {
        let model = model()
        let spot = Place(spotID: "pin:00000000-0000-4000-8000-000000000001", name: "Pullout", latitude: 34, longitude: -116,
                         timeZoneID: "America/Los_Angeles", countryCode: "US", region: "CA")
        model.journalUnavailable = true
        model.setSpots(places: [spot])
        model.setSpots([])
        #expect(model.park(spot.id) != nil)
        model.journalUnavailable = false
        model.setSpots([])
        #expect(model.park(spot.id) == nil)
    }
}
