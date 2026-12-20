import AppIntents
import Foundation
import Testing
@testable import Nyx

extension StubHTTP: HTTPTransport {}
extension StubNotifications: LocalNotificationCenter {}

// The conformances sit in extensions: declared on an actor itself, Swift's conformance-isolation
// inference sometimes marked the actor `nonisolated` (an error) depending on which test files compiled with it.
actor StubHTTP {
    var urls:[URL]=[]
    var fail=false
    var status:Int?
    var responses:[String:Data]
    init(_ responses:[String:String]) { self.responses=responses.mapValues{Data($0.utf8)} }
    func setFailure() { fail=true }
    /// The server answers with this status (429, 503…) instead of data.
    func setStatus(_ code:Int?) { status=code }
    func get(_ url:URL) async throws -> Data {
        urls.append(url)
        if fail { throw URLError(.notConnectedToInternet) }
        if let status { throw HTTPStatusError(status:status) }
        guard let data=responses[url.path] else { throw URLError(.badServerResponse) };return data
    }
}
actor StubNotifications {
    var requests:[NightReminder]=[]
    var ids:[String]
    var delivered:[String]=[]
    init(ids:[String]=[]) { self.ids=ids }
    func deliver(_ id:String) { delivered.append(id) }
    var allowed=true
    func setAllowed(_ value:Bool) { allowed=value }
    func authorized() async -> Bool { allowed }
    func request() async -> Bool { true }
    func pendingIDs() async -> [String] { ids+requests.map(\.id) }
    func pendingReminders() async -> [ScheduledReminder] {
        ids.map { ScheduledReminder(id:$0,title:"",body:"",fireDate:nil) }+requests.map { ScheduledReminder(id:$0.id,title:$0.title,body:$0.body,fireDate:$0.fireDate) }
    }
    /// How many reminders were handed to `add`, replacements included.
    var addCount:Int { added }
    func deliveredIDs() async -> [String] { delivered }
    func remove(_ values:[String]) async { ids.removeAll{values.contains($0)};requests.removeAll{values.contains($0.id)} }
    private var added=0
    private var hook:(@Sendable (Int) async -> Void)?
    func onAdd(_ hook:@escaping @Sendable (Int) async -> Void) { self.hook=hook }
    func add(_ reminder:NightReminder) async throws {
        requests.removeAll{$0.id==reminder.id};requests.append(reminder)
        added+=1
        await hook?(added)
    }
}
struct ServiceTests {
    func park() throws -> Park { try #require(try ParkData.load().first{$0.id=="jotr"}) }
    @Test func noNetworkWithoutConsent() async throws {
        let p=try park(),http=StubHTTP([:])
        let weather=WeatherService(transport:http,persist:false),store=ParkStore(transport:http,persist:false)
        #expect(await weather.forecast(for:p,network:false,force:true)==nil)
        #expect(await store.alerts(for:[p],key:"key",network:false,force:true).cache==nil)
        #expect(await store.alerts(for:[p],key:"",network:true,force:true).cache==nil)
        #expect(await store.programs(for:p,key:"key",network:false,force:true)==nil)
        #expect(await http.urls.isEmpty)
    }
    @Test func cachedForecastSurvivesFailure() async throws {
        let p=try park(),http=StubHTTP(["/v1/forecast":"{\"hourly\":{\"time\":[1700000000,1700003600],\"cloud_cover\":[20,60]}}"])
        let service=WeatherService(transport:http,persist:false)
        let first=await service.forecast(for:p,network:true,force:true)
        #expect(first?.clouds == [20,60])
        await http.setFailure()
        #expect(await service.forecast(for:p,network:true,force:true)?.clouds == first?.clouds)
        #expect(await service.forecast(for:p,network:false,force:true)?.updated == first?.updated)
        #expect(await http.urls.allSatisfy{$0.host=="api.open-meteo.com"})
    }
    /// All parks share one request; each gets its own hours, in request order.
    @Test func manyParksInOneRequest() async throws {
        let parks=Array(try ParkData.load().prefix(3))
        let body="["+(0..<3).map { "{\"hourly\":{\"time\":[1700000000,1700003600],\"cloud_cover\":[\($0*10),\($0*10+5)]}}" }.joined(separator:",")+"]"
        let http=StubHTTP(["/v1/forecast":body])
        let result=await WeatherService(transport:http,persist:false).forecasts(for:parks,network:true,force:true)
        #expect(await http.urls.count==1)
        #expect(result[parks[2].id]?.clouds == [20,25])
        #expect(result[parks[0].id]?.clouds == [0,5])
        let query=try #require(await http.urls.first?.query)
        #expect(query.contains("past_days=1"))
    }
    @Test func closuresSurviveFailureAndEventsFilter() async throws {
        let p=try park()
        // A fixed afternoon at the park (15 Oct 2026, 1 PM in Joshua Tree), so "tomorrow" never depends on the day the tests run.
        let now=Date(timeIntervalSince1970:1_792_094_400), tomorrow="2026-10-16"
        let http=StubHTTP([
            "/api/v1/alerts":"{\"total\":\"1\",\"data\":[{\"id\":\"closed\",\"title\":\"Road closed\",\"description\":\"Storm damage\",\"category\":\"Park Closure\",\"parkCode\":\"jotr\"}]}",
            "/api/v1/events":"{\"total\":\"2\",\"data\":[{\"id\":\"stars\",\"title\":\"Astronomy evening\",\"datestart\":\"\(tomorrow)\",\"description\":\"<p>Bring a red light</p>\"},{\"id\":\"hike\",\"title\":\"Morning hike\",\"datestart\":\"\(tomorrow)\",\"description\":\"Walk\"}]}"
        ])
        let store=ParkStore(transport:http,persist:false,clock:{ now })
        let first=await store.alerts(for:[p],key:"test",network:true,force:true)
        #expect(first.cache?.alerts["jotr"]?.first?.title == "Road closed")
        let programs=await store.programs(for:p,key:"test",network:true,force:true)
        #expect(programs?.programs.count==1);#expect(programs?.programs.first?.description == "Bring a red light")
        await http.setFailure()
        #expect(await store.alerts(for:[p],key:"test",network:true,force:true).cache?.alerts["jotr"]?.count==1)
    }
    /// A slow events endpoint must never hide a new closure.
    @Test func closuresArriveWhenEventsFail() async throws {
        let p=try park()
        let http=StubHTTP(["/api/v1/alerts":"{\"data\":[{\"id\":\"closed\",\"title\":\"Road closed\",\"description\":\"Storm damage\",\"category\":\"Park Closure\",\"parkCode\":\"jotr\"}]}"])
        let store=ParkStore(transport:http,persist:false)
        let result=await store.alerts(for:[p],key:"test",network:true,force:true)
        #expect(result.cache?.alerts["jotr"]?.first?.title == "Road closed")
        #expect(await store.programs(for:p,key:"test",network:true,force:true) == nil)
    }
    /// The shared NPS key is spent carefully: one alerts request however many screens ask, no
    /// repeat within ten minutes even when forced, and programs only when a park's page asks.
    @Test func parkUpdatesAreThrottledAndShared() async throws {
        let p=try park()
        let http=StubHTTP(["/api/v1/alerts":"{\"data\":[]}","/api/v1/events":"{\"total\":\"0\",\"data\":[]}"])
        let store=ParkStore(transport:http,persist:false)
        async let first=store.alerts(for:[p],key:"test",network:true,force:true)
        async let second=store.alerts(for:[p],key:"test",network:true,force:true)
        _=await (first,second)
        #expect(await http.urls.map(\.path)==["/api/v1/alerts"])
        // Opening the park's page a moment later asks for its programs, and only for them.
        let programs=await store.programs(for:p,key:"test",network:true,force:true)
        #expect(programs != nil)
        #expect(await http.urls.map(\.path)==["/api/v1/alerts","/api/v1/events"])
        // Both parts are now fresh: nothing more within ten minutes, forced or not.
        _=await store.alerts(for:[p],key:"test",network:true,force:true)
        _=await store.programs(for:p,key:"test",network:true,force:true)
        #expect(await http.urls.count==2)
    }
    /// NPS caps a page of events at 50 whatever pageSize asks for, so pages are counted in fifties.
    @Test func eventsArePagedInFifties() async throws {
        let p=try park()
        // A fixed afternoon at the park, so "tomorrow" never depends on the day the tests run.
        let now=Date(timeIntervalSince1970:1_792_094_400), tomorrow="2026-10-16"
        let event={ (id:String,title:String) in "{\"id\":\"\(id)\",\"title\":\"\(title)\",\"datestart\":\"\(tomorrow)\",\"description\":\"\"}" }
        let page=(0..<50).map { event("e\($0)","Morning hike") }.joined(separator:",")
        let http=StubHTTP(["/api/v1/alerts":"{\"data\":[]}","/api/v1/events":"{\"total\":\"51\",\"data\":[\(page)]}"])
        _=await ParkStore(transport:http,persist:false,clock:{ now }).programs(for:p,key:"test",network:true,force:true)
        let events=await http.urls.filter { $0.path=="/api/v1/events" }
        #expect(events.count==2)
        #expect(events.allSatisfy { $0.query?.contains("pageSize=50") == true })
        #expect(events.last?.query?.contains("pageNumber=2") == true)
    }
    /// After the server refuses a request (the shared key's quota spent), nobody asks again for a
    /// while, even by pulling to refresh; being offline never waits.
    @Test func refusedRequestsBackOff() async throws {
        let p=try park()
        let http=StubHTTP(["/api/v1/alerts":"{\"data\":[]}"])
        let store=ParkStore(transport:http,persist:false)
        await http.setStatus(429)
        let refused=await store.alerts(for:[p],key:"test",network:true,force:true)
        #expect(refused.cache == nil && refused.busy)
        await http.setStatus(nil)
        let later=await store.alerts(for:[p],key:"test",network:true,force:true)
        #expect(later.cache == nil && later.busy)
        #expect(await http.urls.count==1)
        #expect(Backoff.delay(after:HTTPStatusError(status:429))==3600)
        #expect(Backoff.delay(after:HTTPStatusError(status:503))==900)
        #expect(Backoff.delay(after:URLError(.notConnectedToInternet))==nil)
        let weather=StubHTTP([:])
        await weather.setStatus(503)
        let service=WeatherService(transport:weather,persist:false)
        _=await service.forecasts(for:[p],network:true,force:true)
        _=await service.forecasts(for:[p],network:true,force:true)
        #expect(await weather.urls.count==1)
    }
    @Test func nightSkyProgramsAreRecognised() {
        #expect(ParkStore.isNightSky(title:"Space Explorations with NASA's James Webb Space Telescope",tags:[]))
        #expect(ParkStore.isNightSky(title:"Astronomical Society Star Party",tags:[]))
        #expect(ParkStore.isNightSky(title:"Evening program",tags:["Night Sky"]))
        #expect(!ParkStore.isNightSky(title:"Morning bird walk",tags:["birding"]))
    }
    /// Forecasts are always requested for every park, so the request never reflects where someone is.
    @MainActor @Test func forecastsAreRequestedForEveryPark() async throws {
        let http=StubHTTP([:])
        let model=PlanModel(weather:WeatherService(transport:http,persist:false), parkStore:ParkStore(transport:http,persist:false), detail:ForecastDetailService(transport:http,persist:false), aurora: Offline.aurora, defaults:isolatedDefaults())
        model.weatherEnabled=true
        model.smokeEnabled=true
        let nearby=Array(model.parks.prefix(2))
        // A park page (programs) is what makes forecast detail wanted in a session.
        await model.refresh(nearby,parkUpdates:false,programs:true)
        // Clouds, model agreement, layers and smoke: each request kind covers every park.
        var counts:[String:Int]=[:]
        for url in await http.urls {
            let items=URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems ?? []
            let kind=(url.host ?? "")+(items.first { $0.name=="hourly" }?.value ?? "")+(items.first { $0.name=="models" }?.value ?? "")
            counts[kind,default:0]+=items.first { $0.name=="latitude" }?.value?.split(separator:",").count ?? 0
        }
        #expect(counts.count==4)
        #expect(counts.values.allSatisfy { $0==model.parks.count })
    }
    /// Switching reminders off while a reschedule is still running must not leave its cancelled
    /// reminders recorded as delivered, or those nights could never be announced again.
    @Test func remindersCancelledMidRescheduleStayPlannable() async throws {
        let all=try ParkData.load(), now=Date(timeIntervalSince1970:1790899200), engine=AstronomyEngine()
        // Two parks, so two reminders are added one after the other.
        let nights=try ["jotr","deva"].map { id in
            let p=try #require(all.first { $0.id==id })
            return Night(park:p,sky:engine.conditions(for:p,on:p.date(now,addingDays:1)),score:DarknessScore(value:94,moonPoints:39,cloudPoints:24,bortlePoints:18,lengthPoints:13),cloudCover:4,forecastUpdated:now)
        }
        let center=StubNotifications(),ledger=ReminderLedger(suite:"nyx-ledger-test-\(UUID().uuidString)")
        let scheduler=NotificationScheduler(center:center,ledger:ledger)
        // Reminders are switched off just after the first one is added.
        await center.onAdd { count in if count==1 { await scheduler.remove() } }
        await scheduler.reschedule(nights:nights,now:now)
        // The reminder cancelled by the switch was never seen, so it stays plannable.
        let cancelled=Set(nights.map { NotificationScheduler.identifier(park:$0.park,night:$0.id) }).subtracting(await center.requests.map(\.id))
        #expect(cancelled.count==1)
        #expect(cancelled.isDisjoint(with:ledger.ids))
    }
    /// With notifications off in Settings nothing new is added, but a reminder for a night that
    /// no longer qualifies is still cancelled, so it cannot fire when they are turned back on.
    @Test func remindersAreCancelledWithoutPermission() async throws {
        let p=try park(),now=Date(timeIntervalSince1970:1790899200),engine=AstronomyEngine()
        let night=Night(park:p,sky:engine.conditions(for:p,on:p.date(now,addingDays:2)),score:DarknessScore(value:94,moonPoints:39,cloudPoints:24,bortlePoints:18,lengthPoints:13),cloudCover:4,forecastUpdated:now)
        let center=StubNotifications(),ledger=ReminderLedger(suite:"nyx-ledger-test-\(UUID().uuidString)")
        let scheduler=NotificationScheduler(center:center,ledger:ledger)
        await scheduler.reschedule(nights:[night],now:now)
        #expect(await center.pendingIDs().count==1)
        await center.setAllowed(false)
        await scheduler.reschedule(nights:[],now:now)
        #expect(await center.pendingIDs().isEmpty)
        await scheduler.reschedule(nights:[night],now:now)
        #expect(await center.pendingIDs().isEmpty)
    }
    @Test func rejectsOtherHosts() async {
        guard let url=URL(string:"https://example.com/forecast") else { Issue.record("Bad fixture URL");return }
        await #expect(throws:URLError.self) { try await SafeHTTP().get(url) }
    }
    /// The 64-request budget holds with every park saved; nights without a forecast never qualify.
    @Test func reminderLimitAndForecastRequirement() async throws {
        let now=Date(timeIntervalSince1970:1790899200),engine=AstronomyEngine()
        var nights:[Night]=[]
        for p in try ParkData.load() {
            let sky=engine.conditions(for:p,on:p.date(p.currentNight(at:now),addingDays:1))
            guard sky.darkHours>0 else { continue }
            nights.append(Night(park:p,sky:sky,score:DarknessScore(value:94,moonPoints:39,cloudPoints:24,bortlePoints:18,lengthPoints:13),cloudCover:4,forecastUpdated:now))
        }
        #expect(nights.count>54)
        let center=StubNotifications(ids:(0..<10).map{"unrelated-\($0)"}+["nyx-night-old"])
        let scheduler=NotificationScheduler(center:center,ledger:ReminderLedger(suite:"nyx-ledger-test-\(UUID().uuidString)"))
        await scheduler.reschedule(nights:nights+nights,now:now)
        #expect(await center.requests.count==54)
        #expect(Set(await center.requests.map(\.id)).count==54)
        #expect(await center.ids.count==10)
        let noCloud=Night(park:nights[0].park,sky:nights[0].sky,score:DarknessScore(value:94,moonPoints:53,cloudPoints:nil,bortlePoints:24,lengthPoints:17),cloudCover:nil,forecastUpdated:nil)
        #expect(scheduler.plans(nights:[noCloud],now:now).isEmpty)
    }
    @Test func tonightStillGetsAReminderOnce() async throws {
        let p=try park(),engine=AstronomyEngine()
        let evening=p.evening(Date(timeIntervalSince1970:1790899200))
        let sky=engine.conditions(for:p,on:evening)
        let night=Night(park:p,sky:sky,score:DarknessScore(value:94,moonPoints:39,cloudPoints:24,bortlePoints:18,lengthPoints:13),cloudCover:4,forecastUpdated:evening)
        let afternoon=evening.addingTimeInterval(2*3600)
        let center=StubNotifications(),scheduler=NotificationScheduler(center:center,ledger:ReminderLedger(suite:"nyx-ledger-test-\(UUID().uuidString)"))
        let plan=try #require(scheduler.plans(nights:[night],now:afternoon).first)
        #expect(plan.fireDate==afternoon.addingTimeInterval(60))
        let dark=try #require(sky.darkStart)
        #expect(scheduler.plans(nights:[night],now:dark).isEmpty)
        await center.deliver(plan.id)
        await scheduler.reschedule(nights:[night],now:afternoon)
        #expect(await center.requests.isEmpty)
    }
    /// A pending "94 out of 100" that the plan now scores 91 is written again under the same
    /// identifier, so it says 91; an unchanged plan adds nothing, and a replacement never grows the count.
    @Test func pendingReminderFollowsANewScore() async throws {
        let p=try park(),now=Date(timeIntervalSince1970:1790899200),engine=AstronomyEngine()
        let sky=engine.conditions(for:p,on:p.date(now,addingDays:2))
        func night(_ value:Int)->Night {
            Night(park:p,sky:sky,score:DarknessScore(value:value,moonPoints:39,cloudPoints:24,bortlePoints:18,lengthPoints:13),cloudCover:4,forecastUpdated:now)
        }
        let center=StubNotifications(ids:(0..<3).map { "unrelated-\($0)" }),ledger=ReminderLedger(suite:"nyx-ledger-test-\(UUID().uuidString)")
        let scheduler=NotificationScheduler(center:center,ledger:ledger)
        await scheduler.reschedule(nights:[night(94)],now:now)
        let first=try #require(await center.requests.first)
        #expect(first.body.hasPrefix("94 out of 100"))
        // Opened again with nothing new: nothing is touched.
        await scheduler.reschedule(nights:[night(94)],now:now.addingTimeInterval(600))
        #expect(await center.addCount==1)
        // The plan now says 91: the pending reminder says so too, at the same moment, under the same identifier.
        await scheduler.reschedule(nights:[night(91)],now:now.addingTimeInterval(1200))
        let second=try #require(await center.requests.first)
        #expect(await center.addCount==2)
        #expect(await center.requests.count==1)
        #expect(second.id==first.id && second.fireDate==first.fireDate && second.body.hasPrefix("91 out of 100"))
        #expect(await center.pendingIDs().count==4)
        #expect(ledger.ids.contains(first.id))
    }
    @Test func rewriteOnlyWhenTheReminderSaysSomethingElse() {
        let now=Date(timeIntervalSince1970:1790899200), evening=now.addingTimeInterval(6*3600)
        let plan=NightReminder(id:"nyx-night-jotr-1",parkID:"jotr",title:"Pristine night",body:"94 out of 100.",fireDate:evening,timeZone:.gmt)
        let same=ScheduledReminder(id:plan.id,title:plan.title,body:plan.body,fireDate:evening)
        #expect(!NotificationScheduler.needsRewrite(same,to:plan,now:now))
        #expect(NotificationScheduler.needsRewrite(ScheduledReminder(id:plan.id,title:plan.title,body:"91 out of 100.",fireDate:evening),to:plan,now:now))
        #expect(NotificationScheduler.needsRewrite(ScheduledReminder(id:plan.id,title:"Excellent night",body:plan.body,fireDate:evening),to:plan,now:now))
        #expect(NotificationScheduler.needsRewrite(ScheduledReminder(id:plan.id,title:plan.title,body:plan.body,fireDate:evening.addingTimeInterval(3600)),to:plan,now:now))
        // Due in a minute: a later run's "in a minute" never pushes it back.
        let soon=NightReminder(id:plan.id,parkID:"jotr",title:plan.title,body:plan.body,fireDate:now.addingTimeInterval(60),timeZone:.gmt)
        #expect(!NotificationScheduler.needsRewrite(ScheduledReminder(id:plan.id,title:plan.title,body:plan.body,fireDate:now.addingTimeInterval(30)),to:soon,now:now))
    }
    /// iOS forgets a notification once it is tapped or cleared; the ledger must still remember it.
    @Test func tappedReminderNeverReturns() async throws {
        let p=try park(),engine=AstronomyEngine()
        let evening=p.evening(Date(timeIntervalSince1970:1790899200))
        let sky=engine.conditions(for:p,on:evening)
        let night=Night(park:p,sky:sky,score:DarknessScore(value:94,moonPoints:39,cloudPoints:24,bortlePoints:18,lengthPoints:13),cloudCover:4,forecastUpdated:evening)
        let afternoon=evening.addingTimeInterval(2*3600)
        let center=StubNotifications(),scheduler=NotificationScheduler(center:center,ledger:ReminderLedger(suite:"nyx-ledger-test-\(UUID().uuidString)"))
        await scheduler.reschedule(nights:[night],now:afternoon)
        let first=try #require(await center.requests.first)
        // Opening Nyx again a moment later keeps the same fire time.
        await scheduler.reschedule(nights:[night],now:afternoon.addingTimeInterval(30))
        #expect(await center.requests.map(\.fireDate)==[first.fireDate])
        // Delivered and tapped: no longer pending, no longer delivered. It must not come back.
        await center.remove([first.id])
        await scheduler.reschedule(nights:[night],now:afternoon.addingTimeInterval(120))
        #expect(await center.requests.isEmpty)
    }
    /// A closure in the last park update: the reminder says it first, in the park page's words, and
    /// a pending reminder is written again when the closure appears and when it clears.
    @Test func reminderNamesTheClosureAndFollowsIt() async throws {
        let zion=try #require(try ParkData.load().first { $0.id=="zion" }),now=Date(timeIntervalSince1970:1790899200),engine=AstronomyEngine()
        let night=Night(park:zion,sky:engine.conditions(for:zion,on:zion.date(now,addingDays:2)),score:DarknessScore(value:94,moonPoints:39,cloudPoints:24,bortlePoints:18,lengthPoints:13),cloudCover:4,forecastUpdated:now)
        let closed=["zion":"Kolob Canyons Road closed"]
        let center=StubNotifications(),scheduler=NotificationScheduler(center:center,ledger:ReminderLedger(suite:"nyx-ledger-test-\(UUID().uuidString)"))
        await scheduler.reschedule(nights:[night],now:now)
        let open=try #require(await center.requests.first)
        #expect(open.body.hasSuffix("Check park alerts before you go.") && !open.body.contains("Closure"))
        await scheduler.reschedule(nights:[night],now:now.addingTimeInterval(600),closures:closed)
        let shut=try #require(await center.requests.first)
        #expect(await center.addCount==2)
        #expect(await center.requests.count==1)
        #expect(shut.id==open.id && shut.fireDate==open.fireDate && shut.title==open.title)
        #expect(shut.body.hasPrefix(ClosureLine.spoken("Kolob Canyons Road closed")+". 94 out of 100."))
        #expect(shut.body==ClosureLine.first(String(localized:"\(94) out of 100. \(NotificationScheduler.reason(night))."),closure:closed["zion"]))
        #expect(!shut.body.contains("Check park alerts"))
        // Unchanged: untouched. Cleared: the plain words again.
        await scheduler.reschedule(nights:[night],now:now.addingTimeInterval(900),closures:closed)
        #expect(await center.addCount==2)
        await scheduler.reschedule(nights:[night],now:now.addingTimeInterval(1200))
        #expect(await center.addCount==3)
        #expect(await center.requests.first?.body==open.body)
    }
    /// Where no closure stands the reminder opens with the danger alert, in place of "Check park alerts";
    /// a closure replaces it, and a danger never moves a park's place in the ranking.
    @Test func reminderNamesADangerAlertWhereNoClosureStands() async throws {
        let parks=try ParkData.load(), zion=try #require(parks.first { $0.id=="zion" }), arch=try #require(parks.first { $0.id=="arch" })
        let now=Date(timeIntervalSince1970:1790899200),engine=AstronomyEngine(),heat=["zion":"Extreme heat"]
        func night(_ park:Park,_ score:Int)->Night {
            Night(park:park,sky:engine.conditions(for:park,on:park.date(now,addingDays:2)),score:DarknessScore(value:score,moonPoints:39,cloudPoints:24,bortlePoints:18,lengthPoints:13),cloudCover:4,forecastUpdated:now)
        }
        let center=StubNotifications(),scheduler=NotificationScheduler(center:center,ledger:ReminderLedger(suite:"nyx-ledger-test-\(UUID().uuidString)"))
        await scheduler.reschedule(nights:[night(zion,94)],now:now,dangers:heat)
        let danger=try #require(await center.requests.first)
        #expect(danger.body.hasPrefix("Safety alert: Extreme heat. 94 out of 100.") && !danger.body.contains("Check park alerts"))
        await scheduler.reschedule(nights:[night(zion,94)],now:now.addingTimeInterval(600),closures:["zion":"Kolob Canyons Road closed"],dangers:heat)
        let shut=try #require(await center.requests.first)
        #expect(shut.body.hasPrefix("Closure alert: Kolob Canyons Road closed. 94 out of 100.") && !shut.body.contains("Safety alert"))
        let both=[night(zion,94),night(arch,91)]
        #expect(scheduler.plans(nights:both,now:now,dangers:heat).map(\.parkID)==scheduler.plans(nights:both,now:now).map(\.parkID))
    }
    /// Two nights at one park scoring 94: the later one rests on more (a darker Moon held at the
    /// cap). A reminder, the trip planner, Siri's best night, the calendar's chart and the river's
    /// "Best night" all name the same night, with or without a closure at the park.
    @Test func everyBestNightPickerAgreesOnATie() throws {
        let zion=try #require(try ParkData.load().first { $0.id=="zion" }),engine=AstronomyEngine()
        let now=Date(timeIntervalSince1970:1790899200-6*3600), tonight=zion.currentNight(at:now)
        func night(_ offset:Int,moon:Double)->Night {
            Night(park:zion,sky:engine.conditions(for:zion,on:zion.date(tonight,addingDays:offset)),
                  score:DarknessScore(value:94,moonPoints:moon,cloudPoints:24,bortlePoints:18,lengthPoints:13),cloudCover:4,forecastUpdated:now)
        }
        let earlier=night(1,moon:39), later=night(2,moon:45), nights=[earlier,later]
        #expect(NightPlanner.better(later,earlier))
        for closures in [[:],["zion":"Kolob Canyons Road closed"]] {
            let scheduler=NotificationScheduler(center:StubNotifications(),ledger:ReminderLedger(suite:"nyx-ledger-test-\(UUID().uuidString)"))
            let reminders=scheduler.plans(nights:nights,now:now,closures:closures)
            #expect(reminders.map(\.night)==[zion.isoDay(later.id)])
            let trip=TripPlanner.plan(days:nights.map { TripDay($0.id) },grid:nights.map { [$0] },closures:closures,maxHopMeters:.infinity)
            #expect(trip.best?.night.id==later.id)
            let siri=BestNightSearch.Answer(nights:NightPlanner.ranked(nights,closures:closures),count:2)
            #expect(siri.best.id==later.id)
        }
        #expect(NightPlanner.best(nights)?.id==later.id)
        #expect(NightChart.summary(nights).hasPrefix(later.spokenSummary(.chartBest)))
        #expect(TimeRiver.peakOrder(nights).first==1)
    }
    /// One night, two candidates scoring alike (the same park twice, so the measured glow ties): the
    /// trip planner takes the one `NightPlanner.better` takes (more beneath the cap), not the longer darkness.
    @Test func tripPlannerBreaksATieAsEveryBestNight() throws {
        let zion=try #require(try ParkData.load().first { $0.id=="zion" }),engine=AstronomyEngine()
        let tonight=zion.currentNight(at:Date(timeIntervalSince1970:1790899200))
        let short=Night(park:zion,sky:engine.conditions(for:zion,on:zion.date(tonight,addingDays:1)),
                        score:DarknessScore(value:94,moonPoints:45,cloudPoints:24,bortlePoints:18,lengthPoints:13),cloudCover:4,forecastUpdated:nil)
        let long=Night(park:zion,sky:engine.conditions(for:zion,on:zion.date(tonight,addingDays:3)),
                       score:DarknessScore(value:94,moonPoints:39,cloudPoints:24,bortlePoints:18,lengthPoints:13),cloudCover:4,forecastUpdated:nil)
        #expect(long.sky.darkHours>short.sky.darkHours && NightPlanner.better(short,long))
        for grid in [[short,long],[long,short]] {
            let plan=TripPlanner.plan(days:[TripDay(short.id)],grid:[grid],closures:[:],maxHopMeters:.infinity)
            #expect(plan.stops.first?.night.score.moonPoints==45)
        }
    }
}
