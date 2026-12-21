import AppIntents
import Foundation
import SwiftData
import UIKit
import Testing
import UniformTypeIdentifiers
@testable import Nyx

private func alert(_ id: String, _ title: String, _ category: String, _ code: String) -> String {
    "{\"id\":\"\(id)\",\"title\":\"\(title)\",\"description\":\"<p>Details</p>\",\"category\":\"\(category)\",\"parkCode\":\"\(code)\",\"url\":\"\"}"
}
/// A small real JPEG, as the journal stores photos.
private func jpeg(_ color: UIColor) throws -> Data {
    try #require(UIGraphicsImageRenderer(size: CGSize(width: 40, height: 30)).image { context in
        color.setFill(); context.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
    }.jpegData(compressionQuality: 0.8))
}
/// An import's result as [added, skipped].
private func counts(_ result: (added: Int, skipped: Int)) -> [Int] { [result.added, result.skipped] }
private func query(_ url: URL, _ name: String) -> String? { URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == name }?.value }

struct DataIntegrityTests {
    let parks: [Park]
    init() throws { parks=try ParkData.load() }

    // MARK: NPS alerts: one request for every park

    /// Every screen shares one alerts request naming all 63 parks; the key travels in the header,
    /// never in the URL; one response becomes each park's own list.
    @MainActor @Test func oneAlertsRequestServesEveryPark() async throws {
        let body="{\"total\":\"4\",\"limit\":\"500\",\"start\":\"0\",\"data\":["+[
            alert("a1","Gas Pumps at Panamint Springs Resort are Closed at Night","Information","deva"),
            alert("a2","Oasis of Mara Trail Partial Closure","Caution","jotr"),
            alert("a3","Generals Highway Closed","Park Closure","seki"),
            alert("a4","Shared Notice","Information","acad,ever"),
        ].joined(separator:",")+"]}"
        let http=HeaderHTTP(["/api/v1/alerts":[body]])
        let store=ParkStore(transport: http, persist: false)
        let update=await store.alerts(for: parks, key: "TESTKEY", network: true, force: false)
        let calls=await http.calls
        #expect(calls.count == 1)
        let call=try #require(calls.first)
        #expect(call.headers["X-Api-Key"] == "TESTKEY")
        #expect(!(call.url.absoluteString.contains("TESTKEY")) && query(call.url, "api_key") == nil)
        #expect(query(call.url, "limit") == "500")
        let codes=Set(query(call.url, "parkCode")?.split(separator: ",").map(String.init) ?? [])
        #expect(codes == Set(parks.compactMap(\.nps)))
        let cache=try #require(update.cache)
        #expect(cache.alerts["deva"]?.map(\.id) == ["a1"])
        #expect(cache.alerts["acad"]?.map(\.id) == ["a4"] && cache.alerts["ever"]?.map(\.id) == ["a4"])
        // Checked and clear: present with no alerts.
        #expect(cache.alerts["grba"] == [])
        // Sequoia and Kings Canyon share one NPS code and so share its alerts.
        let model=PlanModel(weather: WeatherService(transport: http, persist: false), parkStore: store, detail: ForecastDetailService(transport: http, persist: false), aurora: Offline.aurora, defaults: isolatedDefaults())
        model.npsEnabled=true
        let revision=model.dataRevision
        await model.refreshParkUpdates([])
        // New closures move the data revision, so a kept trip plan is worked out again.
        #expect(model.dataRevision>revision)
        #expect(model.enrichments["kica"]?.alerts.first?.id == "a3" && model.enrichments["sequ"]?.alerts.first?.id == "a3")
        #expect(model.enrichments["deva"]?.programs.isEmpty == true)
        // Asking again from another screen within six hours costs nothing.
        _=await store.alerts(for: parks, key: "TESTKEY", network: true, force: false)
        #expect(await http.calls.count == 1)
    }
    /// More alerts than one page holds are fetched with `start`; a page that fails keeps the old set.
    @Test func alertsArePaged() async throws {
        let first="{\"total\":\"3\",\"data\":["+alert("a","Road Closed","Park Closure","jotr")+","+alert("b","Trail Closed","Park Closure","jotr")+"]}"
        let second="{\"total\":\"3\",\"data\":["+alert("c","Campground Closed","Park Closure","deva")+"]}"
        let http=HeaderHTTP(["/api/v1/alerts":[first,second]])
        let update=await ParkStore(transport: http, persist: false).alerts(for: parks, key: "k", network: true, force: false)
        let starts=await http.calls.map { query($0.url, "start") }
        #expect(starts == ["0","2"])
        #expect(update.cache?.alerts["jotr"]?.count == 2 && update.cache?.alerts["deva"]?.count == 1)
    }
    /// A refusal is remembered on disk: a relaunch (a new store reading the same file) neither asks
    /// again nor forgets to say NPS is busy.
    @Test func backoffSurvivesRelaunch() async throws {
        let file=FileManager.default.temporaryDirectory.appendingPathComponent("nyx-backoff-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let http=HeaderHTTP(["/api/v1/alerts":["{\"data\":[]}"]])
        await http.set(status: 429)
        let refused=await ParkStore(transport: http, persist: false, backoff: HostBackoff(file: file)).alerts(for: parks, key: "k", network: true, force: true)
        #expect(refused.busy)
        await http.set(status: nil)
        let relaunched=ParkStore(transport: http, persist: false, backoff: HostBackoff(file: file))
        let later=await relaunched.alerts(for: parks, key: "k", network: true, force: true)
        #expect(later.busy && later.cache == nil)
        #expect(await http.calls.count == 1)
        #expect(HostBackoff(file: file).retryAfter(ParkStore.host) != nil)
        // An hour on, the host is asked again.
        let clock=Date.now.addingTimeInterval(3601)
        let afterwards=ParkStore(transport: http, persist: false, backoff: HostBackoff(file: file), clock: { clock })
        #expect(await afterwards.alerts(for: parks, key: "k", network: true, force: true).busy == false)
        #expect(await http.calls.count == 2)
    }
    /// A campground Wi-Fi sign-in page answers with a redirect: that is being offline, not the
    /// service refusing, so the next request goes out at once. Only 429 and 5xx wait.
    @Test func captivePortalRedirectIsNotABlackout() async throws {
        #expect(Backoff.delay(after: HTTPStatusError(status: 302)) == nil)
        #expect(Backoff.delay(after: HTTPStatusError(status: 307)) == nil)
        #expect(Backoff.delay(after: HTTPStatusError(status: 404)) == nil)
        #expect(Backoff.delay(after: HTTPStatusError(status: 500)) == 900)
        let http=HeaderHTTP(["/v1/forecast":["{\"hourly\":{\"time\":[1700000000,1700003600],\"cloud_cover\":[10,20]}}"]])
        await http.set(status: 302)
        let service=WeatherService(transport: http, persist: false)
        #expect(await service.forecasts(for: [try park("jotr")], network: true, force: true).isEmpty)
        await http.set(status: nil)
        #expect(await service.forecasts(for: [try park("jotr")], network: true, force: true)["jotr"]?.clouds == [10,20])
        #expect(await http.calls.count == 2)
    }
    /// A park page opened while Tonight's alerts request is still on its way still gets its programs,
    /// and the alerts request is never repeated by the waiter.
    @Test func waitersDecideAgainAfterTheRequestEnds() async throws {
        // A fixed afternoon at the park (15 Oct 2026, 1 PM in Joshua Tree), so "tomorrow" never depends on the day the tests run.
        let now=Date(timeIntervalSince1970: 1_792_094_400), tomorrow="2026-10-16"
        let http=HeaderHTTP(["/api/v1/alerts":["{\"data\":[]}"],
                             "/api/v1/events":["{\"total\":\"1\",\"data\":[{\"id\":\"s\",\"title\":\"Star party\",\"datestart\":\"\(tomorrow)\",\"description\":\"\"}]}"]])
        await http.set(delay: .milliseconds(200))
        let store=ParkStore(transport: http, persist: false, clock: { now }), jotr=try park("jotr")
        async let tonight=store.alerts(for: parks, key: "k", network: true, force: false)
        try await Task.sleep(for: .milliseconds(50))
        async let detail=store.alerts(for: parks, key: "k", network: true, force: false)
        async let programs=store.programs(for: jotr, key: "k", network: true, force: false)
        let (a, b, p)=await (tonight, detail, programs)
        #expect(a.cache != nil && b.cache != nil)
        #expect(p?.programs.map(\.title) == ["Star party"])
        let paths=await http.calls.map(\.url.path)
        #expect(paths.filter { $0 == "/api/v1/alerts" }.count == 1)
        #expect(paths.filter { $0 == "/api/v1/events" }.count == 1)
    }

    // MARK: Alert meaning and wording

    /// Real NPS headlines (2026-10-07): closures of places stand beside the score; amenity notices never do.
    @Test func alertsAreClassified() {
        func kind(_ title: String, _ category: String) -> AlertKind { ParkAlert(id: "x", title: title, description: "", category: category).kind }
        #expect(kind("Gas Pumps at Panamint Springs Resort are Closed at Night", "Information") == .notice)
        #expect(kind("No Water or Bathrooms at Kīpahulu", "Park Closure") == .notice)
        #expect(kind("Elevator for Accessible Tour Out of Service", "Park Closure") == .notice)
        #expect(kind("EV charging station unavailable", "Information") == .notice)
        #expect(kind("Phones are Down in Rincon Mountain District", "Information") == .notice)
        #expect(kind("Overnight Lodging Suspended and Parkwide Stage 4 Water Restrictions", "Caution") == .caution)
        #expect(kind("Road Open To: Mile 30 (Teklanika River)", "Information") == .notice)
        #expect(kind("Glacier Point Road is temporarily closed due to the Dome Fire", "Park Closure") == .closure)
        #expect(kind("Sulphur Banks Bridge Closed; Boardwalk is Open", "Information") == .closure)
        #expect(kind("Oasis of Mara Trail Partial Closure", "Caution") == .closure)
        #expect(kind("Loop Drive closed in Tucson Mountain District due to storms.", "Danger") == .closure)
        #expect(kind("Juniper Lake Campground Closed", "Information") == .closure)
        #expect(kind("Green River Ferry Temporarily Out of Service", "Park Closure") == .closure)
        #expect(kind("Javelina Wash near Red Hills Visitor Center closed for safety", "Park Closure") == .closure)
        // NPS calls it a closure and it is not about an amenity: trusted, even without the word.
        #expect(kind("Dunes Drive Safety Corridor", "Park Closure") == .closure)
        #expect(kind("Crews Responding to Mount Tom Creek Fire", "Danger") == .danger)
        // The hero takes the closure even when a notice comes first; the list ranks closures first.
        let alerts=[ParkAlert(id: "1", title: "Gas Pumps at Panamint Springs Resort are Closed at Night", description: "", category: "Information"),
                    ParkAlert(id: "2", title: "Heat Danger", description: "", category: "Danger"),
                    ParkAlert(id: "3", title: "Badwater Road Closed", description: "", category: "Park Closure")]
        #expect(AlertRanking.closure(alerts)?.id == "3")
        #expect(AlertRanking.ranked(alerts).map(\.id) == ["3","2","1"])
        #expect(AlertRanking.closure(Array(alerts.prefix(2))) == nil)
    }
    @Test func headlinesReadAsSentences() throws {
        func sentence(_ title: String, _ id: String) throws -> String { ParkAlert(id: "x", title: title, description: "", category: "").displayTitle(park: try park(id)) }
        #expect(try sentence("Gas Pumps at Panamint Springs Resort are Closed at Night", "deva") == "Gas pumps at Panamint Springs Resort are closed at night")
        #expect(try sentence("Notch Trail Closure for Repairs", "badl") == "Notch Trail closure for repairs")
        #expect(try sentence("Keanakākoʻi Side of Kīlauea Volcano Closed Due to Volcanic Unrest", "havo") == "Keanakākoʻi side of Kīlauea Volcano closed due to volcanic unrest")
        #expect(try sentence("Mauna Loa Road Closed Past Second Cattle Guard for Tree Removal", "havo") == "Mauna Loa Road closed past second cattle guard for tree removal")
        #expect(try sentence("Eastern Section of Beech Mountain Loop Trail Closed for Repairs", "acad") == "Eastern section of Beech Mountain Loop Trail closed for repairs")
        #expect(try sentence("Highway 101 Closed at Hoh River Bridge", "olym") == "Highway 101 closed at Hoh River Bridge")
        #expect(try sentence("Shenandoah National Park Moved to Fully Cashless Fee Collection", "shen") == "Shenandoah National Park moved to fully cashless fee collection")
        #expect(try sentence("Road Open To: Mile 30 (Teklanika River)", "dena") == "Road open to: Mile 30 (Teklanika River)")
        #expect(try sentence("No Water or Bathrooms at Kīpahulu", "hale") == "No water or bathrooms at Kīpahulu")
        // A joining word before a number is no name ("After 10"); "avoid" and "hiking" were taken for one.
        #expect(try sentence("Carry Water and Avoid Hiking After 10 a.m.", "grca") == "Carry water and avoid hiking after 10 a.m.")
        // Already a sentence, or all capitals: left exactly as NPS wrote it.
        #expect(try sentence("Glacier Point Road is temporarily closed due to the Dome Fire", "yose") == "Glacier Point Road is temporarily closed due to the Dome Fire")
        #expect(try sentence("INNER CANYON TRAIL CLOSURES", "grca") == "INNER CANYON TRAIL CLOSURES")
    }
    /// Real NPS headlines (2026-12-19). A word Nyx does not know is a name only where a name stands;
    /// anywhere else the whole headline is left as NPS wrote it, never half in capitals.
    @Test func headlinesAreNeverHalfLowered() throws {
        func sentence(_ title: String, _ id: String) throws -> String { ParkAlert(id: "x", title: title, description: "", category: "").displayTitle(park: try park(id)) }
        // Where a name stands: leading the headline, ending in a place word, after a direction, after "at".
        #expect(try sentence("Gifford House Closed for the Season", "care") == "Gifford House closed for the season")
        #expect(try sentence("White Sands National Park Closed on Friday December 25 for Christmas", "whsa") == "White Sands National Park closed on Friday December 25 for Christmas")
        #expect(try sentence("Cascade River Road Closed for the Winter Season", "noca") == "Cascade River Road closed for the winter season")
        #expect(try sentence("Current East Rim Trail Status: Closed", "cuva") == "Current East Rim Trail status: Closed")
        #expect(try sentence("Road to Lava Point and West Rim Trailhead closed", "zion") == "Road to Lava Point and West Rim Trailhead closed")
        #expect(try sentence("Stehekin is Open, Services Limited at Stehekin Landing", "noca") == "Stehekin is open, services limited at Stehekin Landing")
        // Unfamiliar words nothing marks as names: as NPS wrote it ("wildfire Recovery", "on lake Manly" before).
        for (title, id) in [("Parts of Santa Rosa Island Closed During Wildfire Recovery", "chis"), ("No Boating on Lake Manly (Badwater Basin)", "deva"),
                            ("Power Outages May Affect Some Facilities and Services", "deva"), ("Trail Closure Due to Recent Weather", "brca"),
                            ("Bajada Loop Drive Traffic Pattern Change", "sagu"), ("Visitors to Rialto, Ruby Beach & Coastal Areas Cautioned Due to High Tides", "olym")] {
            #expect(try sentence(title, id) == title)
        }
    }
    /// Capitals that carry meaning: the month May, never the verb, and the letter of a loop or a lot.
    @Test func headlinesKeepTheMonthMayAndALettersCapital() throws {
        func sentence(_ title: String, _ id: String) throws -> String { ParkAlert(id: "x", title: title, description: "", category: "").displayTitle(park: try park(id)) }
        for (title, shown) in [("Road Closed Through May Due to Snow", "Road closed through May due to snow"),
                               ("Campground Closed May Through September", "Campground closed May through September"),
                               ("Road Closed From 5 May for Repairs", "Road closed from 5 May for repairs"),
                               ("Road Closed on May 5 for Repairs", "Road closed on May 5 for repairs"),
                               ("Trail to May Lake Closed Due to Snow", "Trail to May Lake closed due to snow"),
                               // The verb, after a numbered road too.
                               ("Heavy Snow May Close Roads", "Heavy snow may close roads"), ("Highway 101 May Close Due to Snow", "Highway 101 may close due to snow"),
                               ("Route 9 May Close Due to Snow", "Route 9 may close due to snow"),
                               ("Loop A Closed for the Season", "Loop A closed for the season"), ("Campground Loop B Closed for Repairs", "Campground loop B closed for repairs"),
                               ("Parking Lot A Closed for Repairs", "Parking lot A closed for repairs"),
                               // The article is still lowered.
                               ("Expect A Long Wait at Entrance Station", "Expect a long wait at entrance station")] {
            #expect(try sentence(title, "yose") == shown)
        }
    }

    // MARK: Reminders

    func night(_ id: String, daysAhead: Int, from now: Date, score: Int=94, updated: Date?) throws -> Night {
        let p=try park(id), sky=AstronomyEngine().conditions(for: p, on: p.date(p.currentNight(at: now), addingDays: daysAhead))
        return Night(park: p, sky: sky, score: DarknessScore(value: score, moonPoints: 39, cloudPoints: 24, bortlePoints: 18, lengthPoints: 13), cloudCover: 4, forecastUpdated: updated)
    }
    /// A reminder fires only on a forecast it would still trust (at most 36 hours old when it
    /// fires), and only for a night at most five days ahead.
    @Test func reminderLeadTimeFollowsForecastAge() throws {
        let now=Date(timeIntervalSince1970: 1790899200) // 2026-10-02 00:00 UTC, the evening of Oct 1 in California
        let scheduler=NotificationScheduler(center: StubNotifications(), ledger: ReminderLedger(suite: "nyx-ledger-test-\(UUID().uuidString)"))
        // Tomorrow, on a forecast from now: fires tomorrow evening's eve, about a day on. Planned.
        #expect(scheduler.plans(nights: [try night("jotr", daysAhead: 1, from: now, updated: now)], now: now).count == 1)
        // Three nights out on today's forecast: it would be about three days old when it fires. Waits.
        #expect(scheduler.plans(nights: [try night("jotr", daysAhead: 3, from: now, updated: now)], now: now).isEmpty)
        // The same night once a background refresh has a forecast from two days on: planned.
        #expect(scheduler.plans(nights: [try night("jotr", daysAhead: 3, from: now, updated: now.addingTimeInterval(2*86400))], now: now).count == 1)
        // Beyond five nights, never, however fresh.
        #expect(scheduler.plans(nights: [try night("jotr", daysAhead: 6, from: now, updated: now.addingTimeInterval(5*86400))], now: now).isEmpty)
    }
    /// One score reminder per park in seven nights: the best of a run, a tie broken as every best
    /// night is (`NightPlanner.better`: here the longer darkness); and a night already announced holds the park.
    @Test func oneReminderPerParkPerWeek() throws {
        let now=Date(timeIntervalSince1970: 1790899200)
        let scheduler=NotificationScheduler(center: StubNotifications(), ledger: ReminderLedger(suite: "nyx-ledger-test-\(UUID().uuidString)"))
        let fresh={ (days: Int) in now.addingTimeInterval(Double(days)*86400) }
        let run=[try night("jotr", daysAhead: 1, from: now, score: 92, updated: fresh(0)),
                 try night("jotr", daysAhead: 2, from: now, score: 96, updated: fresh(1)),
                 try night("jotr", daysAhead: 3, from: now, score: 96, updated: fresh(2)),
                 try night("deva", daysAhead: 1, from: now, score: 91, updated: fresh(0))]
        let plans=scheduler.plans(nights: run, now: now)
        #expect(plans.count == 2)
        let jotr=try #require(plans.first { $0.parkID == "jotr" })
        let tied=NightPlanner.better(run[1], run[2]) ? run[1] : run[2]
        #expect(run[2].sky.darkHours > run[1].sky.darkHours && tied.id == run[2].id)
        #expect(jotr.id == NotificationScheduler.identifier(park: tied.park, night: tied.id))
        // Tuesday's reminder was already seen: nothing else for Joshua Tree within the week.
        let seen=NotificationScheduler.identifier(park: run[0].park, night: run[0].id)
        #expect(scheduler.plans(nights: Array(run.dropFirst()), now: now, delivered: [seen]).map(\.parkID) == ["deva"])
    }
    /// The reminder names the night, its band and score in words, and a true reason; tapping it
    /// opens that night.
    @Test func reminderCopyAndRoute() throws {
        let now=Date(timeIntervalSince1970: 1790899200)
        let scheduler=NotificationScheduler(center: StubNotifications(), ledger: ReminderLedger(suite: "nyx-ledger-test-\(UUID().uuidString)"))
        let tonight=try night("jotr", daysAhead: 1, from: now, updated: now)
        let plan=try #require(scheduler.plans(nights: [tonight], now: now).first)
        var weekday=Date.FormatStyle.dateTime.weekday(.wide); weekday.timeZone=tonight.park.timeZone
        #expect(plan.title == "Pristine night at Joshua Tree, \(tonight.id.formatted(weekday))")
        #expect(plan.body.hasPrefix("94 out of 100. ") && plan.body.hasSuffix(". Check park alerts before you go."))
        #expect(!plan.body.contains("/"))
        #expect(plan.body.contains(NotificationScheduler.reason(tonight)))
        #expect(plan.userInfo["night"] == tonight.park.isoDay(tonight.id))
        let route=try #require(ReminderRoute(userInfo: plan.userInfo))
        #expect(route.parkID == "jotr" && !route.whatsUp)
        #expect(route.day?.evening(in: tonight.park) == tonight.id)
        // Reminders from 1.1 (7) carried only the park: they still open it.
        #expect(ReminderRoute(userInfo: ["parkID": "deva"]) == ReminderRoute(parkID: "deva"))
        #expect(ReminderRoute(userInfo: [:]) == nil)
    }
    /// A place the Park Service does not run has no park alerts: its reminder says to check
    /// closures and access instead.
    @Test func reminderForAPlaceAbroadDoesNotPointToParkAlerts() throws {
        let now=Date(timeIntervalSince1970: 1790899200)
        let jotr=try night("jotr", daysAhead: 1, from: now, updated: now)
        let abroad=Park(id: "wd:Q1", nps: nil, name: "Somewhere", countryCode: "AU", region: "", kind: .darkSkyPark, curated: false,
                        latitude: jotr.park.latitude, longitude: jotr.park.longitude, timeZoneID: "America/Los_Angeles", darkSkyDesignated: false,
                        bortleEstimate: 2, description: "", sourceURL: "", sourceNote: "", viewingSpots: [])
        let there=Night(park: abroad, sky: jotr.sky, score: jotr.score, cloudCover: 4, forecastUpdated: now)
        let body=NotificationScheduler.body(there)
        #expect(body.hasPrefix("94 out of 100. ") && body.hasSuffix(". Check closures and access before you go."))
        #expect(!body.contains("park alerts"))
    }
    /// A reason that ends in a time from a region whose times end in "p.m." (US Spanish, Latin American
    /// English) closes its own sentence: never "p.m..".
    @Test func reminderReasonEndingInATimeTakesNoSecondPeriod() throws {
        let jotr=try park("jotr"), set=try date("2026-10-31 23:40", park: jotr)
        var time=Date.FormatStyle(date: .omitted, time: .shortened, locale: Locale(identifier: "es_US")); time.timeZone=jotr.timeZone
        let late=set.formatted(time)
        try #require(late.hasSuffix("."))
        let why="Moon down at \(late)"
        let body=NotificationScheduler.body(score: 94, why: why, closure: nil, parkService: true)
        #expect(body == "94 out of 100. \(why) Check park alerts before you go.")
        #expect(!NotificationScheduler.body(score: 94, why: why, closure: nil, parkService: false).contains(".."))
        let closed=NotificationScheduler.body(score: 94, why: why, closure: "Keys View Road closed at night", parkService: true)
        #expect(closed == "Closure alert: Keys View Road closed at night. 94 out of 100. \(why)")
        // A reason without a time is closed once.
        #expect(NotificationScheduler.body(score: 94, why: "Moon down", closure: nil, parkService: true) == "94 out of 100. Moon down. Check park alerts before you go.")
    }

    // MARK: Widget snapshot and watch context across versions

    @Test func snapshotDecodesAcrossVersions() throws {
        let jotr=try park("jotr")
        // As 1.1 (7) wrote it: no version, no closures.
        let old=try JSONEncoder().encode(["parks": [jotr]])
        let decodedOld=try JSONDecoder().decode(SavedSkySnapshot.self, from: old)
        #expect(decodedOld.version == 1 && decodedOld.parks.map(\.id) == ["jotr"] && decodedOld.closures.isEmpty && decodedOld.forecasts.isEmpty)
        // Current: round trip with closures.
        let now=SavedSkySnapshot(parks: [jotr], forecasts: [:], closures: ["jotr": "Oasis of Mara Trail partial closure"])
        let decoded=try JSONDecoder().decode(SavedSkySnapshot.self, from: try JSONEncoder().encode(now))
        #expect(decoded.version == SavedSkySnapshot.currentVersion && decoded.closures["jotr"] == "Oasis of Mara Trail partial closure")
        // A park that no longer decodes (a field a later version requires) costs that park only.
        var parksJSON=try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode([jotr, try park("deva")])) as? [[String: Any]])
        parksJSON[1].removeValue(forKey: "latitude")
        let mixed=try JSONSerialization.data(withJSONObject: ["version": 3, "parks": parksJSON, "future": true])
        #expect(try JSONDecoder().decode(SavedSkySnapshot.self, from: mixed).parks.map(\.id) == ["jotr"])
    }
    /// A watch on 1.1 reads a newer phone's context, and a phone's v1 context still reads.
    @Test func contextDecodesAcrossVersions() throws {
        let v1="{\"version\":1,\"sent\":0,\"savedParkIDs\":[\"jotr\"],\"homeParkID\":\"jotr\",\"nightVision\":true,\"forecasts\":{\"jotr\":{\"updated\":0,\"start\":1791158400,\"clouds\":[10,null,30]}}}"
        let context=try #require(WatchContext(data: Data(v1.utf8)))
        #expect(context.savedParkIDs == ["jotr"] && context.nightVision && context.cloudForecasts["jotr"]?.clouds.count == 3)
        let newer="{\"version\":2,\"sent\":0,\"homeParkID\":\"deva\",\"fieldPark\":\"deva\",\"forecasts\":{\"jotr\":{\"shape\":\"new\"}}}"
        let read=try #require(WatchContext(data: Data(newer.utf8)))
        #expect(read.homeParkID == "deva" && read.savedParkIDs.isEmpty && !read.nightVision && read.forecasts.isEmpty)
    }

    // MARK: Journal store

    /// A store written by 1.1 (7), on disk, opens through the migration plan with every photo moved.
    @MainActor @Test func versionZeroStoreMigratesWithPhotos() throws {
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent("nyx-store-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url=folder.appendingPathComponent("default.store")
        let photos=[Data([1,2,3]), Data(repeating: 7, count: 200_000)]
        var id=UUID()
        do {
            // Unversioned, exactly as build 7 opened it.
            let old=try ModelContainer(for: NyxSchemaV0.SavedPark.self, NyxSchemaV0.JournalEntry.self, configurations: ModelConfiguration(url: url))
            let context=ModelContext(old)
            let entry=NyxSchemaV0.JournalEntry(date: .now, parkID: "jotr", observedBortle: 2, notes: "Clear and still.", photos: photos)
            id=entry.id
            context.insert(entry); context.insert(NyxSchemaV0.SavedPark(parkID: "deva"))
            context.insert(NyxSchemaV0.JournalEntry(date: .now, parkID: "deva", notes: "No photos."))
            try context.save()
        }
        // The stash in this test's own folder, never the app's.
        let stash=folder.appendingPathComponent("JournalMigration", isDirectory: true)
        let opened=JournalMigration.$folderOverride.withValue(stash) { JournalStore.open(inMemory: false, url: url) }
        #expect(!opened.failed)
        let container=try #require(opened.container)
        let context=ModelContext(container)
        let entries=try context.fetch(FetchDescriptor<JournalEntry>())
        #expect(entries.count == 2)
        let moved=try #require(entries.first { $0.id == id })
        #expect(moved.photos == photos && moved.notes == "Clear and still." && moved.observedBortle == 2)
        #expect(entries.first { $0.id != id }?.photos.isEmpty == true)
        #expect(try context.fetch(FetchDescriptor<SavedPark>()).map(\.parkID) == ["deva"])
        #expect(!FileManager.default.fileExists(atPath: stash.path))
    }
    /// A store that cannot be opened leaves the file untouched and the planner working.
    @MainActor @Test func unreadableStoreKeepsThePlannerWorking() throws {
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent("nyx-bad-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url=folder.appendingPathComponent("default.store")
        let junk=Data("not a database".utf8)
        try junk.write(to: url)
        let opened=JournalStore.open(inMemory: false, url: url)
        #expect(opened.failed && opened.container != nil)
        #expect(try Data(contentsOf: url) == junk)
        let model=PlanModel(weather: WeatherService(transport: StubHTTP([:]), persist: false), parkStore: ParkStore(transport: StubHTTP([:]), persist: false), detail: ForecastDetailService(transport: StubHTTP([:]), persist: false), aurora: Offline.aurora, defaults: isolatedDefaults())
        model.journalUnavailable=opened.failed
        let home=try #require(model.home)
        #expect(model.night(home).score.value>0)
    }
    /// Export, then import into another device's journal: everything arrives once, and importing
    /// again adds nothing.
    @MainActor @Test func journalRoundTrips() async throws {
        let schema=Schema(versionedSchema: NyxSchemaV3.self)
        let phone=ModelContext(try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)))
        let entry=JournalEntry(date: Date(timeIntervalSince1970: 1790899200), parkID: "jotr", observedBortle: 2, notes: "Saturn's rings.")
        phone.insert(entry); try phone.save()
        let photos=[try jpeg(.orange), try jpeg(.blue)]
        entry.photos=photos
        entry.orderedPhotos.first?.altText="The Milky Way over Joshua trees."
        phone.insert(JournalEntry(date: Date(timeIntervalSince1970: 1790999200), parkID: "deva", notes: "Windy."))
        try phone.save()
        let archive=JournalArchive.make(from: try phone.fetch(FetchDescriptor<JournalEntry>()))
        let reread=try JournalArchive(wrapper: archive.fileWrapper())
        #expect(reread == archive)
        let ipad=ModelContext(try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)))
        ipad.insert(JournalEntry(date: Date(timeIntervalSince1970: 1790999200+3600), parkID: "deva", notes: "Same night, written here."))
        try ipad.save()
        // A different entry from the same night at Death Valley is written on each device: both are kept.
        let result=try await JournalImport(reread).merge(into: ipad, batch: JournalImport.mergeBatch)
        #expect(counts(result) == [2, 0])
        let imported=try #require(try ipad.fetch(FetchDescriptor<JournalEntry>()).first { $0.id == entry.id })
        // Each photo arrives re-encoded as the editor's JPEG (no metadata of the original file).
        #expect(imported.photos.count == photos.count && imported.photos.allSatisfy(PhotoScaling.isImage) && imported.notes == "Saturn's rings.")
        #expect(imported.orderedPhotos.first?.altText == "The Milky Way over Joshua trees.")
        let again=try await JournalImport(reread).merge(into: ipad, batch: JournalImport.mergeBatch)
        #expect(counts(again) == [0, 2])
        #expect(try ipad.fetch(FetchDescriptor<JournalEntry>()).count == 3)
    }
    /// Two different entries from one night in one archive both arrive; importing the archive again
    /// adds nothing, and an entry already here under another id (same park, moment and words) is not doubled.
    @MainActor @Test func importKeepsEveryEntryOfANight() async throws {
        let schema=Schema(versionedSchema: NyxSchemaV3.self)
        let night=Date(timeIntervalSince1970: 1790899200)
        let archive=JournalArchive(manifest: .init(format: 1, exported: night, entries: [
            .init(id: UUID(), date: night, parkID: "jotr", observedBortle: 2, notes: "Saturn first.", photos: []),
            .init(id: UUID(), date: night+5400, parkID: "jotr", observedBortle: 2, notes: "Then the core.", photos: [])]), photos: [:])
        let context=ModelContext(try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)))
        // The same words at the same second, saved here before (a fraction of a second later) under its own id.
        context.insert(JournalEntry(date: night+5400.4, parkID: "jotr", notes: "Then the core."))
        try context.save()
        let merged1=try await JournalImport(archive).merge(into: context, batch: JournalImport.mergeBatch)
        #expect(counts(merged1) == [1, 1])
        let merged2=try await JournalImport(archive).merge(into: context, batch: JournalImport.mergeBatch)
        #expect(counts(merged2) == [0, 2])
        let notes=try context.fetch(FetchDescriptor<JournalEntry>()).map(\.notes).sorted()
        #expect(notes == ["Saturn first.", "Then the core."])
        let empty=ModelContext(try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)))
        let merged3=try await JournalImport(archive).merge(into: empty, batch: JournalImport.mergeBatch)
        #expect(counts(merged3) == [2, 0])
    }
    /// A damaged or unknown archive is refused before anything is inserted, and a photo that is
    /// missing or is not an image is left out of an otherwise sound entry.
    @MainActor @Test func malformedArchivesInsertNothing() async throws {
        let schema=Schema(versionedSchema: NyxSchemaV3.self)
        let context=ModelContext(try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)))
        func package(_ json: String, photos: [String: Data] = [:]) -> FileWrapper {
            let folder=FileWrapper(directoryWithFileWrappers: [:])
            folder.addRegularFile(withContents: Data(json.utf8), preferredFilename: "entries.json")
            let pictures=FileWrapper(directoryWithFileWrappers: photos.mapValues { FileWrapper(regularFileWithContents: $0) })
            pictures.preferredFilename="Photos"
            folder.addFileWrapper(pictures)
            return folder
        }
        let id=UUID().uuidString
        let entry="{\"id\":\"\(id)\",\"date\":\"2026-10-01T04:00:00Z\",\"parkID\":\"jotr\",\"observedBortle\":2,\"notes\":\"Clear.\",\"photos\":[{\"file\":\"a.jpg\"},{\"file\":\"b.jpg\"},{\"file\":\"gone.jpg\"}]}"
        #expect(throws: JournalArchive.ArchiveError.newerFormat) { try JournalArchive(wrapper: package("{\"format\":3,\"exported\":\"2026-10-01T04:00:00Z\",\"entries\":[\(entry)]}")) }
        #expect(throws: JournalArchive.ArchiveError.unreadable) { try JournalArchive(wrapper: package("{\"format\":0,\"exported\":\"2026-10-01T04:00:00Z\",\"entries\":[\(entry)]}")) }
        #expect(throws: (any Error).self) { try JournalArchive(wrapper: package("{\"format\":1,\"entries\":[\(entry)")) }
        #expect(throws: JournalArchive.ArchiveError.unreadable) { try JournalArchive(wrapper: FileWrapper(regularFileWithContents: Data())) }
        #expect(try context.fetch(FetchDescriptor<JournalEntry>()).isEmpty)
        // a.jpg is a photo, b.jpg is not an image, gone.jpg is missing: the entry keeps a.jpg alone.
        let photo=try jpeg(.orange)
        let sound=try JournalArchive(wrapper: package("{\"format\":1,\"exported\":\"2026-10-01T04:00:00Z\",\"entries\":[\(entry)]}",
                                                      photos: ["a.jpg": photo, "b.jpg": Data("not a photo".utf8)]))
        let merged4=try await JournalImport(sound).merge(into: context, batch: JournalImport.mergeBatch)
        #expect(counts(merged4) == [1, 0])
        let kept=try #require(try context.fetch(FetchDescriptor<JournalEntry>()).first)
        #expect(kept.photos.count == 1 && kept.cover != nil && kept.legacyThumbnail == nil)
        #expect(try context.fetch(FetchDescriptor<JournalPhoto>()).count == 1)
    }
    /// A journal another app opened in Nyx is a copy in Documents/Inbox: removed once handled, and
    /// cleared when Nyx leaves the screen unless still waiting; a file outside the Inbox is never touched.
    @Test func openedJournalsDoNotPileUpInTheInbox() throws {
        let manager=FileManager.default
        let root=manager.temporaryDirectory.appendingPathComponent("nyx-inbox-\(UUID().uuidString)", isDirectory: true)
        defer { try? manager.removeItem(at: root) }
        let inbox=root.appendingPathComponent("Inbox", isDirectory: true)
        try manager.createDirectory(at: inbox, withIntermediateDirectories: true)
        func journal(_ folder: URL, _ name: String) throws -> URL {
            let url=folder.appendingPathComponent(name+".nyxjournal", isDirectory: true)
            try manager.createDirectory(at: url, withIntermediateDirectories: true)
            try Data("{}".utf8).write(to: url.appendingPathComponent("entries.json"))
            return url
        }
        let opened=try journal(inbox, "Opened"), picked=try journal(root, "Picked")
        #expect(JournalInbox.contains(opened, folder: inbox) && !JournalInbox.contains(picked, folder: inbox))
        JournalInbox.remove(picked, folder: inbox)
        JournalInbox.remove(opened, folder: inbox)
        #expect(manager.fileExists(atPath: picked.path) && !manager.fileExists(atPath: opened.path))
        let waiting=try journal(inbox, "Waiting"), importing=try journal(inbox, "Importing"), left=try journal(inbox, "Left")
        JournalInbox.sweep(folder: inbox, keeping: [waiting, importing])
        #expect(manager.fileExists(atPath: waiting.path) && manager.fileExists(atPath: importing.path) && !manager.fileExists(atPath: left.path))
        JournalInbox.sweep(folder: inbox)
        #expect(!manager.fileExists(atPath: waiting.path) && !manager.fileExists(atPath: importing.path))
    }
    /// When the store on disk could not open, Siri and Shortcuts refuse plainly: nothing is written
    /// to the stand-in in memory, which would be gone on the next launch.
    @MainActor @Test func failedStoreRefusesJournalIntents() async throws {
        let schema=Schema(versionedSchema: NyxSchemaV3.self)
        let standIn=try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        // JournalAccess is shared: the tests that set it take turns (`JournalAccessTurn`), which puts it back.
        try await JournalAccessTurn.run {
            JournalAccess.configure(container: standIn, unavailable: true)
            JournalAccess.unlocked={ true }
            await #expect(throws: NyxIntentError.journalUnavailable) {
                _=try await JournalAccess.add(title: nil, message: "Clear and still.", date: .now, location: nil, files: [])
            }
            await #expect(throws: NyxIntentError.journalUnavailable) { _=try await JournalAccess.entities(FetchDescriptor<JournalEntry>()) }
            #expect(try standIn.mainContext.fetch(FetchDescriptor<JournalEntry>()).isEmpty)
            // The same store, opened: the entry is saved and found again by its words.
            JournalAccess.configure(container: standIn, unavailable: false)
            let added=try await JournalAccess.add(title: nil, message: "Clear and still.", date: .now, location: nil,
                                                  files: [IntentFile(data: Data("text".utf8), filename: "note.txt", type: .plainText)])
            #expect(added.mediaItems.isEmpty)
            #expect(try await JournalAccess.entities(matching: "clear").map(\.id) == [added.id])
        }
    }
    /// The size of a store on disk counts its external photo records, and a device with room is told so.
    @Test func migrationChecksForRoomFirst() throws {
        let manager=FileManager.default
        let folder=manager.temporaryDirectory.appendingPathComponent("nyx-room-\(UUID().uuidString)", isDirectory: true)
        defer { try? manager.removeItem(at: folder) }
        let external=folder.appendingPathComponent(".default_SUPPORT/_EXTERNAL_DATA", isDirectory: true)
        try manager.createDirectory(at: external, withIntermediateDirectories: true)
        let store=folder.appendingPathComponent("default.store")
        try Data(count: 1000).write(to: store)
        try Data(count: 5000).write(to: external.appendingPathComponent("photo"))
        #expect(JournalMigration.footprint(ofStoreAt: store) == 6000)
        #expect(JournalMigration.hasRoom(forStoreAt: store))
    }
    /// The journal's export is gathered on a background context and an import's thumbnails are
    /// drawn as each batch of photos is re-encoded, as the Journal tab does off the main thread: same archive, same cards.
    @MainActor @Test func journalArchiveWorkHappensOffTheMainThread() async throws {
        let schema=Schema(versionedSchema: NyxSchemaV3.self)
        let container=try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        let photo=try #require(UIGraphicsImageRenderer(size: CGSize(width: 40, height: 30)).image { context in
            UIColor.orange.setFill(); context.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
        }.jpegData(compressionQuality: 0.8))
        let entry=JournalEntry(date: Date(timeIntervalSince1970: 1790899200), parkID: "jotr", notes: "Orange glow.")
        container.mainContext.insert(entry); try container.mainContext.save()
        entry.photos=[photo]; try container.mainContext.save()
        let archive=await Task.detached { () -> JournalArchive? in
            (try? ModelContext(container).fetch(FetchDescriptor<JournalEntry>())).map { JournalArchive.make(from: $0) }
        }.value
        let made=try #require(archive)
        #expect(made.manifest.entries.map(\.id) == [entry.id] && made.photos.values.first == photo)
        let prepared=try await Task.detached { try JournalImport(made) }.value
        // Drawn from the re-encoded photo during the merge, off the main thread.
        let thumbnail=try #require(PhotoScaling.keepsake(photo).flatMap { PhotoScaling.jpeg($0, maxPixels: 900) })
        let other=ModelContext(try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)))
        #expect(try await prepared.merge(into: other, batch: 1).added == 1)
        #expect(try other.fetch(FetchDescriptor<JournalEntry>()).first?.cover?.data == thumbnail)
    }

    // MARK: Forecasts

    /// Clouds are asked for where people stand under the sky (Haleakalā's summit, not the park's
    /// centre), sixteen days of hours in all, and forecast detail never uses Low Data Mode.
    @Test func forecastsUseViewingSpotsAndDetailAvoidsLowData() async throws {
        let hale=try park("hale")
        #expect(hale.forecastPoint.latitude == hale.viewingSpots[0].latitude && hale.forecastPoint.longitude == hale.viewingSpots[0].longitude)
        let http=HeaderHTTP(["/v1/forecast":["{\"hourly\":{\"time\":[1700000000],\"cloud_cover\":[5]}}"]])
        _=await WeatherService(transport: http, persist: false).forecasts(for: [hale], network: true, force: true)
        let call=try #require(await http.calls.first)
        #expect(query(call.url, "latitude") == String(hale.viewingSpots[0].latitude) && query(call.url, "forecast_days") == "15" && query(call.url, "past_days") == "1")
        #expect(call.constrained)
        let detail=HeaderHTTP([:])
        await detail.set(error: URLError(.notConnectedToInternet, userInfo: [NSURLErrorNetworkUnavailableReasonKey: URLError.NetworkUnavailableReason.constrained.rawValue]))
        let service=ForecastDetailService(transport: detail, persist: false)
        _=await service.details(for: [hale], weather: true, smoke: true, force: true)
        #expect(await detail.calls.allSatisfy { !$0.constrained })
        #expect(await service.pausedForLowData())
        // Held back by Low Data Mode is not a refusal: nothing waits.
        _=await service.details(for: [hale], weather: true, smoke: true, force: true)
        #expect(await detail.calls.count == 6)
    }

    // MARK: Field mode and diagnostics

    @MainActor @Test func fieldModeLetsTheScreenLockAfterTenQuietMinutes() {
        let touch=Date(timeIntervalSince1970: 1_790_000_000)
        #expect(!FieldSession.autoLockReturns(lastTouch: touch, now: touch.addingTimeInterval(599)))
        #expect(FieldSession.autoLockReturns(lastTouch: touch, now: touch.addingTimeInterval(600)))
    }
    @Test func diagnosticsKeepTheLastFive() throws {
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent("nyx-diag-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for day in 0..<7 {
            DiagnosticsStore.save(DiagnosticRecord(id: "r\(day)", kind: day.isMultiple(of: 2) ? .crash : .hang, received: Date(timeIntervalSince1970: Double(day)*86400), json: "{}"), in: folder)
        }
        let kept=DiagnosticsStore.load(from: folder)
        #expect(kept.map(\.id) == ["r6","r5","r4","r3","r2"])
        let report=DiagnosticsStore.report(kept)
        #expect(report.hasPrefix("Nyx ") && report.contains("--- crash"))
    }
    @Test func ownKeysAreCleanedBeforeUse() {
        #expect(NPSKeyStore.clean(" abcDEF123 \n") == "abcDEF123")
        #expect(NPSKeyStore.plausible(String(repeating: "a1", count: 20)))
        #expect(!NPSKeyStore.plausible("short"))
    }
}
