import Foundation
import Testing
@testable import Nyx

/// What shows in "What's up", in what order and words, and when a shower earns a reminder.
/// Real computed nights from the bundled table; no mocked rates except where a rule is isolated.
@Suite struct WhatsUpTests {
    let engine = AstronomyEngine()
    func sky(_ park: Park, _ day: String) throws -> SkyConditions {
        engine.conditions(for: park, on: park.evening(try #require(try? Date(day+"T20:00:00Z", strategy: .iso8601))))
    }
    func night(_ park: Park, _ day: String, clouds: Double? = 5) throws -> Night {
        let sky = try sky(park, day)
        return Night(park: park, sky: sky, score: DarknessScore(value: 80, moonPoints: 30, cloudPoints: clouds.map { _ in 24 }, bortlePoints: 16, lengthPoints: 10), cloudCover: clouds, forecastUpdated: clouds == nil ? nil : .now)
    }

    @Test func bundledTableLoadsWithParsedPeaks() throws {
        let events = SkyEvents.shared
        // NASA's Five Millennium Catalog, every lunar eclipse from 2026 to 2040 (35; the table ran to
        // 2032, 17, until 2026-12-15), in date order, each greatest eclipse inside its penumbral contacts.
        #expect(events.meteorShowers.count == 13 && events.lunarEclipses.count == 35)
        #expect(events.lunarEclipses.first?.date == "2026-03-03" && events.lunarEclipses.last?.date == "2040-11-18")
        #expect(events.lunarEclipses.map(\.date) == events.lunarEclipses.map(\.date).sorted())
        for eclipse in events.lunarEclipses {
            let first = try #require(eclipse.p1, "\(eclipse.date)"), last = try #require(eclipse.p4, "\(eclipse.date)")
            #expect(first < eclipse.greatest && eclipse.greatest < last, "\(eclipse.date)")
        }
        let geminids = try #require(events.meteorShowers.first { $0.code == "GEM" })
        #expect(geminids.publishedPeaks?[2026] == (try? Date("2026-12-14T14:00:00Z", strategy: .iso8601)))
        #expect(events.lunarEclipses.first { $0.date == "2027-07-18" }?.penumbralMagnitude == 0.0014)
    }
    /// Timed core on a July night at Joshua Tree: a range in the figure, the same range spoken.
    @Test func coreIsTimedInSummer() throws {
        let jotr = try park("jotr")
        let up = WhatsUp(park: jotr, sky: try sky(jotr, "2027-07-10"), isTonight: true)
        #expect(up.core.timed && up.core.value?.contains("–") == true)
        #expect(up.core.spoken.contains("up in true darkness from"))
        #expect(up.core.detail.contains("south") && up.core.detail.contains("Moon-free from"))
    }
    /// Alaska keeps the seasonal guidance's words; no time is invented.
    @Test func coreNeverRisesInAlaska() throws {
        let dena = try park("dena"), sky = try sky(dena, "2027-01-15")
        let core = WhatsUp(park: dena, sky: sky, isTonight: true).core
        #expect(!core.timed && core.value == "Below the horizon")
        #expect(core.detail == engine.milkyWayGuidance(for: sky, park: dena))
    }
    @Test func coreOutOfSeasonIsSaidPlainly() throws {
        let jotr = try park("jotr")
        #expect(WhatsUp(park: jotr, sky: try sky(jotr, "2026-12-13"), isTonight: true).core.value == "Out of the night sky")
    }
    @Test func planetsBrightestFirstInWords() throws {
        let jotr = try park("jotr")
        let up = WhatsUp(park: jotr, sky: try sky(jotr, "2026-12-13"), isTonight: true)
        #expect(up.planets.first?.title == "Venus")
        #expect(up.planets.allSatisfy { ["very bright", "bright", "faint"].contains($0.note ?? "") })
        #expect(WhatsUp.brightness(-4) == "very bright" && WhatsUp.brightness(0.5) == "bright" && WhatsUp.brightness(1.6) == "faint" && WhatsUp.brightness(1.5) == "bright")
        // Ranked as the screens rank it: the core leads, then the Geminids' row, then the planets.
        let kinds=up.items.map(\.kind)
        #expect(kinds.first == .core && kinds.dropFirst().first == .meteors)
        #expect((kinds.firstIndex(of: .meteors) ?? .max) < (kinds.firstIndex(of: .planet) ?? -1))
    }
    /// Geminids 2026 from Joshua Tree: a glyph, a reminder, a rounded rate and the published ZHR beside it.
    @Test func geminidPeakAtJoshuaTree() throws {
        let jotr = try park("jotr")
        let up = WhatsUp(park: jotr, sky: try sky(jotr, "2026-12-13"), isTonight: true)
        #expect(up.events.glyph == .meteors && up.events.reminderShower?.shower.code == "GEM")
        let item = try #require(up.shower)
        #expect(item.note == "peak tonight" && item.value == "70–130 an hour")
        #expect(item.detail.contains("Moon down") && item.footnote?.contains("150 an hour") == true)
        #expect(up.events.headline(park: jotr) == "Geminids peak")
    }
    /// Quadrantids 2027: a sharp peak in early evening with the radiant low, said plainly; no reminder.
    @Test func poorPeakSaysWhy() throws {
        let jotr = try park("jotr")
        let up = WhatsUp(park: jotr, sky: try sky(jotr, "2027-01-03"), isTonight: true)
        let item = try #require(up.shower)
        #expect(item.detail.contains("radiant is low"))
        #expect(up.events.reminderShower == nil && up.events.glyph == .meteors)
    }
    @Test func peakNoteCountsFromTheNightShown() throws {
        let jotr = try park("jotr")
        let item = try #require(WhatsUp(park: jotr, sky: try sky(jotr, "2026-12-10"), isTonight: false).shower)
        #expect(item.note == "peak in 3 nights")
    }
    @Test func showerSelectionRules() throws {
        let jotr = try park("jotr"), sky = try sky(jotr, "2026-12-13"), now = Date.now
        func shower(_ code: String, zhr: Double) -> SkyAlmanac.MeteorShower {
            SkyAlmanac.MeteorShower(code: code, name: code, start: "12-01", end: "12-31", peakSolarLongitude: 262, radiantRA: 112, radiantDec: 33, zhr: zhr)
        }
        func night(_ s: SkyAlmanac.MeteorShower, rate: Int, peak: Bool) -> SkyAlmanac.ShowerNight {
            SkyAlmanac.ShowerNight(shower: s, peak: now, isPeakNight: peak, activity: 1, best: sky.darkStart, radiantAltitude: 40, moonDownAtBest: true, hourlyRate: rate)
        }
        // Under two an hour is hidden unless it is a notable shower's peak night.
        #expect(WhatsUp.Events.featured([night(shower("A", zhr: 5), rate: 1, peak: true)]) == nil)
        #expect(WhatsUp.Events.featured([night(shower("B", zhr: 80), rate: 1, peak: true)])?.shower.code == "B")
        #expect(WhatsUp.Events.featured([night(shower("C", zhr: 80), rate: 1, peak: false)]) == nil)
        #expect(WhatsUp.Events.featured([night(shower("D", zhr: 20), rate: 9, peak: false), night(shower("E", zhr: 150), rate: 40, peak: false)])?.shower.code == "E")
        // Reminders need a major shower's peak night, 20 an hour and the Moon down.
        #expect(WhatsUp.Events(shower: night(shower("F", zhr: 60), rate: 20, peak: true), eclipse: nil).reminderShower != nil)
        #expect(WhatsUp.Events(shower: night(shower("G", zhr: 20), rate: 25, peak: true), eclipse: nil).reminderShower == nil)
        #expect(WhatsUp.Events(shower: night(shower("H", zhr: 60), rate: 19, peak: true), eclipse: nil).reminderShower == nil)
        #expect(WhatsUp.rounded(rate: 137) == 140 && WhatsUp.rounded(rate: 23) == 25 && WhatsUp.rounded(rate: 7) == 7)
        #expect(WhatsUp.rateText(0) == "fewer than 1 an hour")
    }
    /// 2029-06-26 total eclipse: seen from Everglades with the Moon up; the eclipse outranks any shower.
    @Test func eclipseSeenAndUnseen() throws {
        let ever = try park("ever")
        let up = WhatsUp(park: ever, sky: try sky(ever, "2029-06-25"), isTonight: true)
        #expect(up.events.glyph == .eclipse && up.items.first?.kind == .eclipse)
        #expect(up.eclipse?.title == "Total lunar eclipse" && up.eclipse?.spoken.contains("Totality from") == true)
        // 2028-12-31 at 16:52 UTC (8:52 am in California, the night of Dec 30): Moon set, so no mark and an honest line.
        let jotr = try park("jotr")
        let hidden = WhatsUp(park: jotr, sky: try sky(jotr, "2028-12-30"), isTonight: true)
        #expect(hidden.events.glyph == nil)
        #expect(hidden.eclipse?.detail == "Not visible from this park: the Moon is below the horizon.")
        // Past 2032, where the table now reaches: 2036-08-07, total from 02:03 to 03:38 UT, is the
        // evening of August 6 at Acadia (10:03 to 11:38 PM EDT) with the Moon up.
        let acad = try park("acad")
        let later = WhatsUp(park: acad, sky: try sky(acad, "2036-08-06"), isTonight: true)
        #expect(later.events.glyph == .eclipse && later.eclipse?.title == "Total lunar eclipse" && later.eclipse?.spoken.contains("Totality from") == true)
        // The faintest penumbral eclipses are never shown.
        let faint = try #require(SkyEvents.shared.lunarEclipses.first { $0.date == "2027-07-18" })
        #expect(!WhatsUp.Events.worthShowing(faint))
    }
    /// The one line that explains an eclipse's word is the same on every device, and only where the park can see it.
    @Test func eclipseWordsAreExplainedWhereSeen() throws {
        let ever = try park("ever"), jotr = try park("jotr")
        let total = WhatsUp(park: ever, sky: try sky(ever, "2029-06-25"), isTonight: true), partial = WhatsUp(park: jotr, sky: try sky(jotr, "2026-08-27"), isTonight: true)
        let seen = try #require(total.eclipse), part = try #require(partial.eclipse)
        #expect(total.gloss(seen) == "Totality: the whole Moon in Earth's shadow, often a deep red.")
        #expect(partial.gloss(part) == "Partial: part of the Moon in Earth's darkest shadow.")
        #expect(total.spoken(seen) == seen.spoken+" Totality: the whole Moon in Earth's shadow, often a deep red.")
        #expect(total.gloss(total.core) == nil && total.spoken(total.core) == total.core.spoken)
        let hidden = WhatsUp(park: jotr, sky: try sky(jotr, "2028-12-30"), isTonight: true)
        let unseen = try #require(hidden.eclipse)
        #expect(hidden.gloss(unseen) == nil)
    }
    @Test func showerRemindersOnePerNight() throws {
        let jotr = try park("jotr"), deva = try park("deva")
        let peak = try night(jotr, "2026-12-13"), other = try night(deva, "2026-12-13")
        let scheduler = NotificationScheduler(center: StubNotifications(), ledger: ReminderLedger(suite: "nyx-ledger-test-\(UUID().uuidString)"))
        let morning = try #require(try? Date("2026-12-13T15:00:00Z", strategy: .iso8601))
        let plans = scheduler.plans(nights: [peak, other], now: morning, showers: true)
        let meteors = plans.filter { $0.id.contains("-meteors-") }
        #expect(meteors.count == 1)
        let plan = try #require(meteors.first)
        // Equally clear, Death Valley's darker sky scores higher, and the score picks the place (`ShowerReminderTests`).
        #expect(NightPlanner.better(other, peak) && plan.title == "Geminids at Death Valley tonight")
        #expect(plan.userInfo["night"] == "2026-12-13" && plan.userInfo["whatsUp"] == "1")
        // The rate is the same honest range What's up shows ("60–130 an hour"), never a single ceiling.
        #expect(plan.body.contains("–") && plan.body.contains(" an hour") && plan.body.contains("Moon down") && plan.body.hasSuffix("Check clouds and closures before you go."))
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = plan.timeZone
        #expect(calendar.component(.hour, from: plan.fireDate) == 16)
        // Off, overcast, or already issued: nothing.
        #expect(scheduler.plans(nights: [peak], now: morning, showers: false).isEmpty)
        #expect(scheduler.plans(nights: [try night(jotr, "2026-12-13", clouds: 90)], now: morning, showers: true).isEmpty)
        #expect(scheduler.plans(nights: [peak], now: morning, delivered: [NotificationScheduler.showerIdentifier(park: jotr, night: peak.id)], showers: true).isEmpty)
    }
    /// A shower reminder keeps its own title, shares the 64 budget and the ledger.
    @Test func showerReminderIsScheduledOnce() async throws {
        let jotr = try park("jotr"), peak = try night(jotr, "2026-12-13")
        let morning = try #require(try? Date("2026-12-13T15:00:00Z", strategy: .iso8601))
        let center = StubNotifications(ids: (0..<64).map { "unrelated-\($0)" })
        let ledger = ReminderLedger(suite: "nyx-ledger-test-\(UUID().uuidString)")
        let full = NotificationScheduler(center: center, ledger: ledger)
        await full.reschedule(nights: [peak], now: morning, showers: true)
        #expect(await center.requests.isEmpty)
        let open = StubNotifications(), scheduler = NotificationScheduler(center: open, ledger: ledger)
        await scheduler.reschedule(nights: [peak], now: morning, showers: true)
        #expect(await open.requests.map(\.title) == ["Geminids at Joshua Tree tonight"])
        let id = try #require(await open.requests.first?.id)
        await open.remove([id])
        // Gone once its afternoon has come (16:00 there): it fired and was cleared. Before then it was only cancelled.
        await scheduler.reschedule(nights: [peak], now: morning.addingTimeInterval(10 * 3600), showers: true)
        #expect(await open.requests.isEmpty)
    }
}
