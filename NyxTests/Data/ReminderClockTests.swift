import Foundation
import Testing
@testable import Nyx

// The conformance sits in an extension, as `StubNotifications`' does (ServiceTests.swift): declared on
// the actor itself, Swift's conformance-isolation inference sometimes marked the actor `nonisolated`.
extension ClockedCenter: LocalNotificationCenter {}

/// iOS's notification center run against a clock. Pending reminders fire when the clock reaches
/// them (`advance(to:)`), delivered ones stay listed until the person clears them (`clearShown()`),
/// and every add and removal is recorded with the moment it happened.
private actor ClockedCenter {
    struct Added: Sendable { let id: String; let fireDate: Date; let step: Date }
    struct Removed: Sendable { let id: String; let step: Date }
    /// What iOS holds to fire, by identifier (Nyx's and the going nights' alike).
    private(set) var pending: [String: NightReminder] = [:]
    /// Delivered and still in Notification Center: what `deliveredIDs()` answers until cleared.
    private(set) var shown: [String] = []
    /// Every reminder that ever fired, with when: iOS forgets a cleared one, the test never does.
    private(set) var delivered: [String: Date] = [:]
    private(set) var adds: [Added] = []
    private(set) var removals: [Removed] = []
    /// Adds of an identifier that had already been delivered: a night announced twice.
    private(set) var repeats: [Added] = []
    /// The most reminders ever pending at once.
    private(set) var peak = 0
    private var clock: Date
    init(clock: Date) { self.clock = clock }

    /// Moves the clock on; everything due by then fires, as iOS fires it.
    func advance(to now: Date) {
        clock = now
        for reminder in pending.values.sorted(by: { ($0.fireDate, $0.id) < ($1.fireDate, $1.id) }) where reminder.fireDate <= now {
            pending[reminder.id] = nil
            shown.append(reminder.id)
            delivered[reminder.id] = reminder.fireDate
        }
    }
    /// The person clears Notification Center: iOS forgets those it delivered.
    func clearShown() { shown = [] }
    /// Leave reminders for nights kept as going (`GoingWatch`, prefix "nyx-going-"): not the
    /// scheduler's, but they count against the same 64.
    func seed(going count: Int, fireDate: Date) {
        for index in 0..<count {
            let id = "nyx-going-leave-\(index)"
            pending[id] = NightReminder(id: id, parkID: "jotr", title: "Time to get ready", body: "", fireDate: fireDate, timeZone: .gmt)
        }
        peak = max(peak, pending.count)
    }
    /// Takes back `count` leave reminders, as `GoingWatch` does for a night no longer kept.
    func release(going count: Int) {
        for id in pending.keys.filter({ $0.hasPrefix("nyx-going-") }).sorted().prefix(count) { pending[id] = nil }
    }
    var ours: [String: NightReminder] { pending.filter { $0.key.hasPrefix("nyx-night-") } }
    var goingCount: Int { pending.keys.filter { $0.hasPrefix("nyx-going-") }.count }

    func authorized() async -> Bool { true }
    func request() async -> Bool { true }
    func pendingIDs() async -> [String] { pending.keys.sorted() }
    func pendingReminders() async -> [ScheduledReminder] {
        pending.values.sorted { $0.id < $1.id }.map { ScheduledReminder(id: $0.id, title: $0.title, body: $0.body, fireDate: $0.fireDate) }
    }
    func deliveredIDs() async -> [String] { shown }
    /// Pending requests only, as `removePendingNotificationRequests` does: a delivered one stays delivered.
    func remove(_ ids: [String]) async {
        for id in ids {
            if pending.removeValue(forKey: id) != nil { removals.append(Removed(id: id, step: clock)) }
        }
    }
    func add(_ reminder: NightReminder) async throws {
        let entry = Added(id: reminder.id, fireDate: reminder.fireDate, step: clock)
        if delivered[reminder.id] != nil { repeats.append(entry) }
        adds.append(entry)
        pending[reminder.id] = reminder
        peak = max(peak, pending.count)
    }
}

/// Reminders hold their promises over weeks of real use, not only in one run: never more than iOS's
/// 64 pending with the going nights' leave reminders counted, each before true darkness, one per park
/// in a week, never a night announced twice (even after Notification Center is cleared), nothing the
/// budget held back left out once there is room, a night that falls loses its reminder, and a new
/// language rewrites every reminder at the same moment.
struct ReminderClockTests {
    /// Three openings a day for twenty days, 17 January to 6 February 2027 (UTC): 15:00 (morning in
    /// every park), 00:30 (evening in the lower 48) and 05:00 (night there; evening in Hawaii and Alaska,
    /// afternoon in American Samoa). No meteor shower is active and no eclipse falls on any night the
    /// runs read (`sky-events.json`), so What's up stays cheap; `showers` is on all the same.
    static let steps: [Date] = (0..<20).flatMap { day in
        [15*3600, 24*3600+1800, 29*3600].map { Date(timeIntervalSince1970: 1_800_144_000+Double(day*86400+$0)) }
    }
    /// A Pristine score counted with a full cloud forecast (`NotificationScheduler.worthAReminder`).
    static let pristine = DarknessScore(value: 94, moonPoints: 39, cloudPoints: 24, bortlePoints: 18, lengthPoints: 13)
    /// Far past every step: leave reminders that never fire within the test.
    static let farAhead = Date(timeIntervalSince1970: 1_830_254_400) // 2027-12-31 12:00 UTC
    /// Every bundled park's skies for 35 nights from 16 January 2027, worked out once for the suite.
    static let skies: [String: [SkyConditions]] = {
        let engine = AstronomyEngine(), from = Date(timeIntervalSince1970: 1_800_129_600) // 2027-01-16 20:00 UTC
        return Dictionary(TestData.parks.map { park -> (String, [SkyConditions]) in
            let first = park.evening(from)
            return (park.id, (0..<35).map { engine.conditions(for: park, on: park.date(first, addingDays: $0)) })
        }, uniquingKeysWith: { first, _ in first })
    }()

    private static func sky(_ parkID: String, _ night: Date) -> SkyConditions? {
        skies[parkID]?.first { abs($0.evening.timeIntervalSince(night)) < 1 }
    }
    /// The fourteen nights the app hands the scheduler (`SavedSkySync.remind`), from the night each
    /// park is in at `step`, every one Pristine with a forecast fetched at `step`.
    private static func nights(_ parks: [Park], at step: Date) -> [Night] {
        parks.flatMap { park -> [Night] in
            let tonight = park.currentNight(at: step)
            guard let all = skies[park.id], let first = all.firstIndex(where: { abs($0.evening.timeIntervalSince(tonight)) < 1 }) else { return [] }
            return all[first..<min(all.count, first+14)].map { Night(park: park, sky: $0, score: pristine, cloudCover: 4, forecastUpdated: step) }
        }
    }
    /// The place and night a Nyx night reminder names, a score's or a shower's.
    private static func named(_ id: String) -> (park: String, night: Date)? {
        if let score = NotificationScheduler.scoreReminder(id) { return (score.parkID, score.night) }
        let prefix = "nyx-night-"
        guard id.hasPrefix(prefix), let marker = id.range(of: "-meteors-"), let stamp = Double(id[marker.upperBound...]) else { return nil }
        return (String(id[id.index(id.startIndex, offsetBy: prefix.count)..<marker.lowerBound]), Date(timeIntervalSince1970: stamp))
    }
    private static func text(_ date: Date) -> String { date.formatted(.iso8601) }
    /// What is wrong with one add: a moment already past when it was added, one before the earliest
    /// its night allows (`earliestFire`: 18:00 the evening before for a score), or one at or after
    /// the night's true darkness began.
    private static func problems(_ add: ClockedCenter.Added) -> [String] {
        let step = text(add.step), when = text(add.fireDate)
        var found: [String] = []
        if add.fireDate <= add.step { found.append("\(step): \(add.id) was added to fire at \(when), already past") }
        if let earliest = NotificationScheduler.earliestFire(add.id), add.fireDate < earliest {
            found.append("\(step): \(add.id) fires at \(when), before \(text(earliest)), the earliest its night allows")
        }
        guard let (park, night) = named(add.id), let sky = sky(park, night) else { return found+["\(step): \(add.id) names no night the fixture holds"] }
        guard let dark = sky.darkStart else { return found+["\(step): \(add.id) is for a night with no true darkness"] }
        if add.fireDate >= dark { found.append("\(step): \(add.id) fires at \(when), after true darkness began at \(text(dark))") }
        return found
    }
    /// Pairs of one park's score reminders closer than the scheduler's spacing window (`spacing`
    /// nights less 12 hours, as `scorePlans` keeps it).
    private static func crowded(_ ids: some Sequence<String>) -> [String] {
        let window = Double(NotificationScheduler.spacing)*86400-12*3600
        var byPark: [String: [(night: Date, id: String)]] = [:]
        for id in ids {
            if let (park, night) = NotificationScheduler.scoreReminder(id) { byPark[park, default: []].append((night, id)) }
        }
        return byPark.values.flatMap { list -> [String] in
            let sorted = list.sorted { $0.night < $1.night }
            return zip(sorted, sorted.dropFirst()).compactMap { a, b in
                b.night.timeIntervalSince(a.night)<window ? "\(a.id) and \(b.id), \(Int(b.night.timeIntervalSince(a.night)/3600)) h apart" : nil
            }
        }.sorted()
    }

    /// Nyx's own reminders stop at 56, so a full trip (four nights kept as going, each with its leave reminder
    /// and the fall alert `GoingWatch` may add) always fits under iOS's 64 (bug-auditor, round 2: 60 + 4 + 4
    /// reached 68, and iOS drops the latest-firing). The twenty-day run below checks the cap binds in `reschedule`.
    @Test func nightRemindersLeaveRoomForAFullTrip() async throws {
        #expect(NotificationScheduler.nightLimit+2*GoingNights.limit == 64)
        // Every park saved, every night Pristine, nothing else pending: more is wanted than the cap allows.
        let now = Self.steps[0], nights = Self.nights(TestData.parks, at: now), center = ClockedCenter(clock: now)
        let suite = "nyx-ledger-test-\(UUID().uuidString)"
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        let scheduler = NotificationScheduler(center: center, ledger: ReminderLedger(suite: suite))
        try #require(scheduler.plans(nights: nights, now: now, limit: 64, showers: true).count > 56, "the cap would go untested")
        await scheduler.reschedule(nights: nights, now: now, showers: true, language: "en")
        #expect(await center.ours.count == 56)
    }

    /// Twenty days of Nyx opening morning, evening and night with every park saved and every night
    /// Pristine, ten leave reminders already pending (five taken back halfway), and Notification
    /// Center cleared each morning. At every step: at most 64 pending; each new reminder in the future,
    /// no earlier than its night allows and before its true darkness; one per park within a week of
    /// nights, delivered ones included; nothing delivered ever added again; and exactly the plan's
    /// earliest-firing reminders the budget has room for are pending, so whatever the budget held back
    /// is planned as soon as there is room.
    @Test func remindersKeepTheirPromisesOverTwentyDaysWithEveryParkSaved() async throws {
        let parks = TestData.parks
        try #require(parks.count >= 60, "every bundled park is saved")
        // Enough leave reminders that Nyx's share is less than one reminder per park.
        let goingAtStart = max(10, 73-parks.count)
        let center = ClockedCenter(clock: Self.steps[0])
        await center.seed(going: goingAtStart, fireDate: Self.farAhead)
        let suite = "nyx-ledger-test-\(UUID().uuidString)"
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        let scheduler = NotificationScheduler(center: center, ledger: ReminderLedger(suite: suite))

        // Detector controls: each check flags a known fault.
        let stamp = 1_800_000_000
        #expect(!Self.crowded(["nyx-night-jotr-\(stamp)", "nyx-night-jotr-\(stamp+3*86400)"]).isEmpty)
        #expect(Self.crowded(["nyx-night-jotr-\(stamp)", "nyx-night-jotr-\(stamp+7*86400)", "nyx-night-deva-\(stamp+86400)"]).isEmpty)
        let jotrNight = try #require(Self.skies["jotr"]?[5])
        let jotrDark = try #require(jotrNight.darkStart)
        let lateID = "nyx-night-jotr-\(Int(jotrNight.evening.timeIntervalSince1970))"
        #expect(!Self.problems(.init(id: lateID, fireDate: jotrDark.addingTimeInterval(60), step: jotrDark)).isEmpty)
        #expect(!Self.problems(.init(id: lateID, fireDate: jotrDark.addingTimeInterval(-7200), step: jotrDark.addingTimeInterval(-3600))).isEmpty)
        #expect(Self.problems(.init(id: lateID, fireDate: jotrDark.addingTimeInterval(-7200), step: jotrDark.addingTimeInterval(-7*3600))).isEmpty)

        var binding: [Bool] = []
        var heldBack: [(park: String, step: Int)] = []
        var addedAt: [String: [Int]] = [:]
        var savedByLedger = 0, repeatsSeen = 0
        for (index, step) in Self.steps.enumerated() {
            let label = Self.text(step)
            await center.advance(to: step)
            // Each morning the person has cleared Notification Center: only the ledger remembers.
            if index%3 == 0 { await center.clearShown() }
            // Halfway, five nights kept as going are dropped and their leave reminders taken back.
            if index == 30 { await center.release(going: 5) }
            let nights = Self.nights(parks, at: step)
            try #require(nights.count == parks.count*14, "\(label): every saved park has its fourteen nights")
            let before = Set(await center.ours.keys), delivered = Set(await center.delivered.keys), shown = Set(await center.shown)
            let addsBefore = await center.adds.count

            await scheduler.reschedule(nights: nights, now: step, showers: true, language: "en")

            let pending = await center.pending, ours = await center.ours, going = await center.goingCount
            // 64 at most, the leave reminders counted, now and at every add during the run.
            #expect(pending.count <= 64, "\(label): \(pending.count) pending, \(ours.count) of them Nyx's, \(going) leave reminders")
            let peak = await center.peak
            #expect(peak <= 64, "\(label): \(peak) were pending at once during a run")
            // Each reminder added: in the future, no earlier than its night allows, before true darkness.
            let adds = Array(await center.adds.dropFirst(addsBefore))
            for add in adds {
                for problem in Self.problems(add) { Issue.record(Comment(rawValue: problem)) }
                if let park = Self.named(add.id)?.park { addedAt[park, default: []].append(index) }
            }
            // One per park within a week of nights, pending and delivered alike.
            for pair in Self.crowded(Set(ours.keys).union(delivered)) { Issue.record("\(label): one park holds \(pair)") }
            // Nothing delivered is added again, even after it was cleared.
            let repeats = await center.repeats, firedAt = await center.delivered
            for again in repeats.dropFirst(repeatsSeen) {
                Issue.record("\(label): \(again.id), delivered at \(Self.text(firedAt[again.id] ?? .distantPast)), was added again to fire at \(Self.text(again.fireDate))")
            }
            repeatsSeen = repeats.count
            // Exactly the plan's earliest-firing reminders the budget has room for are pending: the cap
            // drops only what fires last, and a reminder it held back is planned once there is room.
            let wanted = scheduler.plans(nights: nights, now: step, limit: 64, delivered: delivered, pending: before, showers: true)
            // Nyx's own cap (56, room for four leave reminders and four fall alerts), and 64 with the leave reminders counted.
            let room = min(NotificationScheduler.nightLimit, 64-going)
            let expected = Set(wanted.prefix(room).map(\.id))
            let missing = expected.subtracting(ours.keys).sorted(), extra = Set(ours.keys).subtracting(expected).sorted()
            #expect(missing.isEmpty, "\(label): with room for \(room), not pending: \(missing.prefix(8).joined(separator: ", "))")
            #expect(extra.isEmpty, "\(label): pending beyond the plan or the budget: \(extra.prefix(8).joined(separator: ", "))")
            binding.append(wanted.count>room)
            heldBack += wanted.dropFirst(room).compactMap { Self.named($0.id)?.park }.map { (park: $0, step: index) }
            // What iOS's own memory alone would let through again: the ledger is what holds these back.
            let forgetful = scheduler.plans(nights: nights, now: step, limit: 64, delivered: shown, pending: before)
            savedByLedger += forgetful.filter { delivered.contains($0.id) && !shown.contains($0.id) }.count
        }
        // A park the budget held back has its reminder by the first later step with room to spare.
        var recoveries = 0
        for (park, held) in heldBack {
            guard let roomy = binding.indices.first(where: { $0>held && !binding[$0] }) else { continue }
            recoveries += 1
            #expect(addedAt[park, default: []].contains { $0>held && $0<=roomy },
                    "\(Self.text(Self.steps[held])): \(park)'s reminder was held back by the budget, and by \(Self.text(Self.steps[roomy])), with room, none was planned")
        }
        // Controls: the run exercised the cap, the recovery and the ledger, so the checks above could fail.
        #expect(binding.contains(true), "the budget never bound: the cap went untested")
        #expect(recoveries>0, "no held-back park was checked at a later step with room")
        #expect(savedByLedger>0, "no cleared reminder was still plannable: the ledger went untested")
        #expect(await center.delivered.count>parks.count, "too few reminders fired for twenty days")
    }

    /// Nyx's own reminders leave room for the whole trip (B-R4, bug-auditor 2026-12-15; DECISIONS.md
    /// "Reminder budget leaves room for the trip"). `GoingWatch` runs after the scheduler
    /// (`SavedSkySync`) and may add, for each of the `GoingNights.limit` nights kept as going, a leave
    /// reminder and a fall alert ("nyx-going-fall-…", firing in five seconds but pending when added).
    /// With every park saved and every night Pristine, the scheduler fills its whole share; then those
    /// eight arrive. At no moment may more than 64 be pending: a cap of 60 leaves room for four of them.
    /// Run twice: with none of the trip's reminders pending when the scheduler runs (the worst case,
    /// its share is then the cap alone) and with the four leave reminders already pending.
    @Test(arguments: [false, true]) @MainActor
    func theBudgetLeavesRoomForEveryLeaveReminderAndFallAlert(leavesAlreadyPending: Bool) async throws {
        let parks = TestData.parks
        try #require(parks.count >= 60, "every bundled park is saved")
        let trip = GoingNights.limit, leavePending = leavesAlreadyPending ? trip : 0
        let step = Self.steps[0]
        let center = ClockedCenter(clock: step)
        let suite = "nyx-ledger-test-\(UUID().uuidString)"
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        let scheduler = NotificationScheduler(center: center, ledger: ReminderLedger(suite: suite))
        await center.seed(going: leavePending, fireDate: Self.farAhead)

        let nights = Self.nights(parks, at: step)
        await scheduler.reschedule(nights: nights, now: step, showers: true, language: "en")
        let ours = await center.ours.count
        // Control: the plan holds more than the share left beside a full trip, so the scheduler's cap is
        // what keeps the peak down, not the plan running out.
        let wanted = scheduler.plans(nights: nights, now: step, limit: 64, showers: true)
        try #require(wanted.count > 64 - 2*trip, "\(Self.text(step)): only \(wanted.count) reminders planned: the cap went untested")
        #expect(ours == 64 - 2*trip, "\(Self.text(step)): the scheduler kept \(ours) of \(wanted.count), not its whole share of \(64-2*trip)")

        // GoingWatch's run: what is not yet pending of the leave reminders, and a fall alert for every kept night.
        for index in leavePending..<trip {
            try await center.add(NightReminder(id: "nyx-going-leave-\(index)", parkID: "jotr", title: "Time to get ready", body: "",
                                               fireDate: Self.farAhead, timeZone: .gmt))
        }
        for index in 0..<trip {
            try await center.add(NightReminder(id: "nyx-going-fall-\(index)-70", parkID: "jotr", title: "Tonight at Joshua Tree has changed", body: "",
                                               fireDate: step.addingTimeInterval(5), timeZone: .gmt))
        }
        let peak = await center.peak, going = await center.goingCount
        #expect(going == 2*trip, "\(Self.text(step)): \(going) of the trip's reminders pending, expected \(2*trip)")
        #expect(peak <= 64, "\(Self.text(step)): \(peak) pending at once: Nyx's \(ours) and the trip's \(2*trip) (\(leavePending) leave reminders pending before the scheduler ran)")
    }

    /// A night planned at 94 that falls to 70 before its reminder fires loses that reminder at the
    /// next run, and only that one; taken back unseen, it is planned again if the night recovers.
    @Test func aNightThatFallsBelowPristineLosesItsPendingReminder() async throws {
        let now = Date(timeIntervalSince1970: 1_801_580_400) // 2027-02-02 15:00 UTC, morning in all three parks
        let parks = try ["jotr", "deva", "grca"].map { try park($0) }
        let engine = AstronomyEngine()
        let skies = parks.map { engine.conditions(for: $0, on: $0.date($0.evening(now), addingDays: 1)) }
        func nights(jotr score: Int, at step: Date) -> [Night] {
            zip(parks, skies).map { park, sky -> Night in
                let value = park.id == "jotr" ? score : 94
                return Night(park: park, sky: sky, score: DarknessScore(value: value, moonPoints: 39, cloudPoints: 24, bortlePoints: 18, lengthPoints: 13),
                             cloudCover: 4, forecastUpdated: step)
            }
        }
        let center = ClockedCenter(clock: now)
        let suite = "nyx-ledger-test-\(UUID().uuidString)"
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        let ledger = ReminderLedger(suite: suite), scheduler = NotificationScheduler(center: center, ledger: ledger)
        let jotrID = NotificationScheduler.identifier(park: parks[0], night: skies[0].evening)

        await scheduler.reschedule(nights: nights(jotr: 94, at: now), now: now, showers: true, language: "en")
        let planned = await center.ours
        #expect(planned.count == 3, "\(Self.text(now)): one reminder per park, got \(planned.keys.sorted())")
        let jotrFire = try #require(planned[jotrID]?.fireDate, "\(Self.text(now)): \(jotrID) is pending")

        // Three hours later, still before it fires, the night scores 70.
        let fallen = now.addingTimeInterval(3*3600)
        #expect(fallen<jotrFire, "\(Self.text(fallen)): \(jotrID) has not fired yet (\(Self.text(jotrFire)))")
        await center.advance(to: fallen)
        let addsBefore = await center.adds.count
        await scheduler.reschedule(nights: nights(jotr: 70, at: fallen), now: fallen, showers: true, language: "en")
        let afterFall = await center.ours
        #expect(afterFall[jotrID] == nil, "\(Self.text(fallen)): \(jotrID) is still pending for a night that scores 70")
        #expect(await center.removals.contains { $0.id == jotrID && $0.step == fallen }, "\(Self.text(fallen)): \(jotrID) was not taken back")
        #expect(await center.removals.allSatisfy { $0.id == jotrID }, "\(Self.text(fallen)): another park's reminder was taken back")
        #expect(await center.adds.count == addsBefore, "\(Self.text(fallen)): the other parks' reminders were written again")
        for (id, reminder) in planned where id != jotrID {
            #expect(afterFall[id]?.fireDate == reminder.fireDate, "\(Self.text(fallen)): \(id) moved or went")
        }
        #expect(!ledger.ids.contains(jotrID), "\(Self.text(fallen)): \(jotrID), taken back unseen, is recorded as issued")

        // An hour on, still 70: it stays out.
        let still = fallen.addingTimeInterval(3600)
        await center.advance(to: still)
        await scheduler.reschedule(nights: nights(jotr: 70, at: still), now: still, showers: true, language: "en")
        #expect(await center.ours[jotrID] == nil, "\(Self.text(still)): \(jotrID) came back while the night scores 70")

        // Control: Pristine again before the evening, it is planned again at the same moment.
        let recovered = still.addingTimeInterval(3600)
        await center.advance(to: recovered)
        await scheduler.reschedule(nights: nights(jotr: 94, at: recovered), now: recovered, showers: true, language: "en")
        #expect(await center.ours[jotrID]?.fireDate == jotrFire, "\(Self.text(recovered)): \(jotrID) was not planned again at \(Self.text(jotrFire))")

        // The evening comes: each park's reminder fires once.
        await center.advance(to: now.addingTimeInterval(12*3600))
        #expect(Set(await center.delivered.keys) == Set(planned.keys), "each park's reminder fires once")
        #expect(await center.repeats.isEmpty, "a delivered reminder was added again")
    }

    /// After the app's language changes, every pending Nyx reminder is taken back and planned again
    /// at the same moment, none counted as delivered; the going nights' leave reminders are left alone,
    /// and a run in the same language touches nothing. Acadia's reminder is the sharp case: the change
    /// comes after 17:00 there, past the earliest moment its night allows (`earliestFire`), so a
    /// reminder taken back but left in the ledger would read as fired and never come back.
    @Test func aNewLanguageRewritesEveryReminderAtTheSameMoment() async throws {
        let now = Date(timeIntervalSince1970: 1_801_606_200) // 2027-02-02 22:10 UTC: 17:10 at Acadia, afternoon in the West
        let parks = try ["acad", "jotr", "deva", "grca", "arch"].map { try park($0) }
        let engine = AstronomyEngine()
        func nights(at step: Date) -> [Night] {
            parks.map { park in
                Night(park: park, sky: engine.conditions(for: park, on: park.date(park.evening(now), addingDays: 1)), score: Self.pristine,
                      cloudCover: 4, forecastUpdated: step)
            }
        }
        let center = ClockedCenter(clock: now)
        await center.seed(going: 2, fireDate: Self.farAhead)
        let suite = "nyx-ledger-test-\(UUID().uuidString)"
        defer { UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite) }
        let ledger = ReminderLedger(suite: suite), scheduler = NotificationScheduler(center: center, ledger: ledger)

        await scheduler.reschedule(nights: nights(at: now), now: now, showers: true, language: "en")
        let english = await center.ours
        #expect(english.count == parks.count, "\(Self.text(now)): one reminder per park, got \(english.keys.sorted())")
        // Each set for its evening (18:00), still ahead after every run below: a replan works the same moment out again.
        for (id, reminder) in english {
            #expect(reminder.fireDate>now.addingTimeInterval(1200), "\(Self.text(now)): \(id) fires at \(Self.text(reminder.fireDate)), not at its evening")
        }
        let acadID = NotificationScheduler.identifier(park: parks[0], night: parks[0].date(parks[0].evening(now), addingDays: 1))
        #expect(english[acadID] != nil, "\(Self.text(now)): \(acadID) is pending")
        let acadEarliest = try #require(NotificationScheduler.earliestFire(acadID))

        // Control: opened again in English, nothing is taken back or written again.
        let again = now.addingTimeInterval(300)
        await center.advance(to: again)
        let addsBefore = await center.adds.count, removalsBefore = await center.removals.count
        await scheduler.reschedule(nights: nights(at: now), now: again, showers: true, language: "en")
        #expect(await center.adds.count == addsBefore, "\(Self.text(again)): a run in the same language wrote reminders again")
        #expect(await center.removals.count == removalsBefore, "\(Self.text(again)): a run in the same language took reminders back")

        // In Spanish: every one taken back and planned again, at the same moment.
        let spanish = now.addingTimeInterval(600)
        #expect(acadEarliest<=spanish, "\(Self.text(spanish)): the change should come after \(acadID)'s earliest moment, \(Self.text(acadEarliest))")
        await center.advance(to: spanish)
        await scheduler.reschedule(nights: nights(at: now), now: spanish, showers: true, language: "es")
        let removed = Set(await center.removals.dropFirst(removalsBefore).map(\.id))
        let rewritten = Array(await center.adds.dropFirst(addsBefore))
        #expect(removed == Set(english.keys), "\(Self.text(spanish)): taken back \(removed.sorted()), pending were \(english.keys.sorted())")
        #expect(Set(rewritten.map(\.id)) == Set(english.keys), "\(Self.text(spanish)): planned again \(rewritten.map(\.id).sorted())")
        let after = await center.ours
        for (id, reminder) in english {
            #expect(after[id]?.fireDate == reminder.fireDate, "\(Self.text(spanish)): \(id) moved from \(Self.text(reminder.fireDate)) to \(after[id].map { Self.text($0.fireDate) } ?? "nothing")")
        }
        #expect(await center.goingCount == 2, "\(Self.text(spanish)): a leave reminder was taken back with the language")
        // None counted as delivered: all issued and pending, and the ledger now speaks Spanish.
        #expect(ledger.ids == Set(english.keys), "\(Self.text(spanish)): the ledger holds \(ledger.ids.sorted())")
        #expect(ledger.language == "es")
        #expect(await center.delivered.isEmpty)

        // Opened again in Spanish: nothing more.
        let later = now.addingTimeInterval(900)
        await center.advance(to: later)
        let settled = await center.adds.count
        await scheduler.reschedule(nights: nights(at: now), now: later, showers: true, language: "es")
        #expect(await center.adds.count == settled, "\(Self.text(later)): a second run in Spanish wrote reminders again")

        // The evening comes: each fires once, never twice.
        await center.advance(to: now.addingTimeInterval(14*3600))
        #expect(Set(await center.delivered.keys) == Set(english.keys), "each park's reminder fires once")
        #expect(await center.repeats.isEmpty, "a delivered reminder was added again")
    }
}
