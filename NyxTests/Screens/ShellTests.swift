import Foundation
import Testing
@testable import Nyx

/// Starting places, the four tabs, the calendar's stretch, stays in a trip, Ask Nyx's records and
/// the review prompt's rules.
@MainActor struct ShellTests {
    let parks=(try? ParkData.load()) ?? []

    // MARK: Starting places

    @Test func placesAreBundledAndSearchable() throws {
        let places=StartingPlaces.all
        #expect(places.count>=1000)
        // Every state capital, so a person in any state finds a city they know.
        for (state,capital) in [("IL","Springfield"),("SD","Pierre"),("VT","Montpelier"),("AK","Juneau"),("HI","Honolulu"),("MN","Saint Paul")] {
            #expect(places.contains { $0.state==state && $0.name==capital },"missing \(capital), \(state)")
        }
        #expect(StartingPlaces.search("Chicago").first?.label=="Chicago, IL")
        #expect(StartingPlaces.search("chicago il").first?.label=="Chicago, IL")
        #expect(StartingPlaces.search("Springfield, Illinois").first?.label=="Springfield, IL")
        #expect(StartingPlaces.search("St. Paul").first?.label=="Saint Paul, MN")
        // Largest first among equal matches: Columbus, Ohio before Columbus, Georgia.
        #expect(StartingPlaces.search("Columbus").first?.label=="Columbus, OH")
        #expect(StartingPlaces.search("").isEmpty && StartingPlaces.search("zzqx").isEmpty)
        #expect(StartingPlaces.named("Denver")?.label=="Denver, CO")
        #expect(StartingPlaces.named("Denver, CO")?.label=="Denver, CO")
        #expect(StartingPlaces.named("") == nil && StartingPlaces.named("Brigadoon") == nil)
    }
    @Test func aPlaceStartsFromItsNearestPark() throws {
        let chicago=try #require(StartingPlaces.named("Chicago, IL"))
        #expect(PlanModel.nearestPark(to:chicago,in:parks)?.id=="indu")
        let near=parks.filter { chicago.distanceMeters(to:$0)<=200*1609.344 }.map(\.id)
        #expect(near.contains("indu") && !near.contains("jotr"))
    }
    @Test func askNyxStartsFromACity() throws {
        let lookup=NightLookup(parks:parks,forecasts:[:],now:Date(timeIntervalSince1970:1791403200))
        let denver=lookup.parksNear(park:"Denver",radius:100,system:.miles)
        #expect(!denver.isEmpty && denver.allSatisfy { $0.contains("from Denver, CO") })
        #expect(denver.contains { $0.hasPrefix("Rocky Mountain") })
        // A park's own name still wins: Mesa Verde is a park, not Mesa, Arizona.
        #expect(lookup.origin(named:"Mesa Verde")?.label=="Mesa Verde")
        #expect(lookup.parksNear(park:"Brigadoon",radius:300,system:.miles).first?.hasPrefix("No park, dark-sky place or town matched") == true)
    }
    /// Ask Nyx's tools know the world catalogue: a place abroad by name, places near a town abroad,
    /// never a place found only by its country, and from a US town the national parks exactly as before.
    @Test func askNyxKnowsTheWorld() throws {
        let catalog=ParkLibrary.catalog()
        try #require(catalog.count>3000)
        let lookup=NightLookup(parks:parks,forecasts:[:],now:Date(timeIntervalSince1970:1791403200),others:catalog)
        #expect(lookup.park(named:"Kruger")?.id=="wd:Q24451")
        #expect(lookup.park(named:"Eifel National Park")?.id=="wd:Q705097")
        #expect(lookup.park(named:"Glacier")?.id=="glac")
        #expect(lookup.park(named:"Germany") == nil)
        let namibia=lookup.parksNear(park:"Windhoek",radius:400,system:.kilometers)
        #expect(!namibia.isEmpty && namibia.allSatisfy { $0.contains("km straight-line from Windhoek") && $0.contains("Namibia") })
        let denver=lookup.parksNear(park:"Denver",radius:100,system:.miles)
        #expect(denver.contains { $0.hasPrefix("Rocky Mountain") } && denver.allSatisfy { line in parks.contains { line.hasPrefix($0.shortName+",") } })
        #expect(lookup.bestNights(park:"Atlantis",from:"tonight",nights:3).first == "No park or dark-sky place matched \"Atlantis\".")
    }

    // MARK: Tabs and links

    @Test func fourTabsAndTheirRoutes() {
        #expect(AppTab.allCases.map(\.rawValue)==[0,1,2,3])
        #expect(AppTab(route:"tonight") == .tonight && AppTab(route:"parks") == .parks && AppTab(route:"journal") == .journal)
        // The map is a mode of Parks; the accessibility audit opens it by this route.
        #expect(AppTab(route:"parks-map") == .parks)
        // Screenshot scripts still say "calendar"; it is Plan's month.
        #expect(AppTab(route:"calendar") == .plan && AppTab(route:"plan") == .plan)
        // Learn is no longer a tab: its route opens the index on its own.
        #expect(AppTab(route:"learn") == nil)
    }

    // MARK: The calendar's stretch

    func night(_ park:Park,_ day:TripDay,score:Int,illumination:Double,forecast:Bool)->Night {
        let evening=day.evening(in:park)
        let fraction=acos(1-2*illumination)/(2*Double.pi)
        let sky=SkyConditions(evening:evening,end:evening+86400,sunset:evening+6*3600,sunrise:evening+18*3600,civilDusk:nil,nauticalDusk:nil,
                              darkStart:evening+8*3600,darkEnd:evening+16*3600,state:.normal,moon:MoonPhase(fraction:fraction),moonrise:nil,moonset:nil,moonBelowFraction:0,darkHours:8)
        return Night(park:park,sky:sky,score:DarknessScore(value:score,moonPoints:40,cloudPoints:25,bortlePoints:20,lengthPoints:15,basis:forecast ? .forecast : .usual),cloudCover:forecast ? 10 : nil,forecastUpdated:forecast ? evening : nil)
    }
    @Test func theRingFollowsTheScoresWhileForecastsExist() throws {
        let jotr=try park("jotr"), first=TripDay(year:2026,month:10,day:1)
        // Forecast nights 7–20: the moon is darkest on 8–12, but 13–17 score higher.
        let nights=(0..<31).map { i in
            let day=first.adding(i), d=i+1
            let score=(13...17).contains(d) ? 95 : 80
            return night(jotr,day,score:score,illumination:(8...12).contains(d) ? 0.02 : 0.5,forecast:(7...20).contains(d))
        }
        let stretch=CalendarView.stretch(nights,month:nights,after:nights[6].id)
        #expect(stretch.kind == .best && stretch.inMonth)
        #expect(stretch.nights.map { jotr.calendar.component(.day,from:$0.id) }==[13,14,15,16,17])
        // Past nights never carry the ring.
        #expect(stretch.nights.allSatisfy { $0.id>=nights[6].id })
    }
    @Test func beyondTheForecastTheRingMarksTheDarkestMoon() throws {
        let jotr=try park("jotr"), first=TripDay(year:2026,month:11,day:1)
        let nights=(0..<30).map { i in night(jotr,first.adding(i),score:70,illumination:(5...9).contains(i) ? 0.03 : 0.6,forecast:false) }
        let stretch=CalendarView.stretch(nights,month:nights,after:nights[0].id)
        #expect(stretch.kind == .moon && stretch.inMonth)
        #expect(stretch.nights.first?.id==nights[5].id && stretch.nights.count==5)
        #expect(CalendarView.Stretch.Kind.best.title != CalendarView.Stretch.Kind.moon.title)
    }
    /// Past the forecasts, real months: the ring counts the moonlight the score counts, not the phase
    /// alone. At Death Valley in November 2026 the Moon rises in true darkness before dawn on the 6th
    /// and stays out of it on the 7th to the 11th, so the ring moves to the 7th–11th and holds the best
    /// night, the 11th; Joshua Tree's stays on the 6th–10th.
    @Test(arguments:[("deva",7,11),("jotr",6,nil)]) func theMoonRingCountsTheScoredMoonlight(id:String,start:Int,bestDay:Int?) throws {
        let place=try park(id), first=TripDay(year:2026,month:11,day:1), tonight=first.evening(in:place)
        let engine=AstronomyEngine()
        // As the page asks for them: four nights before the month to a week past it, with no forecast.
        let nights=(-4..<34).map { i in
            NightPlanner.night(park:place,sky:engine.conditions(for:place,on:first.adding(i).evening(in:place)),forecast:nil,detail:nil,now:tonight)
        }
        let stretch=CalendarView.stretch(nights,month:Array(nights[4..<34]),after:tonight)
        #expect(stretch.kind == .moon && stretch.inMonth)
        #expect(stretch.nights.map { place.calendar.component(.day,from:$0.id) }==Array(start..<(start+5)))
        if let bestDay {
            let best=try #require(NightPlanner.best(Array(nights[4..<(4+NightPlanner.horizon)])))
            #expect(place.calendar.component(.day,from:best.id)==bestDay)
            #expect(CalendarView.apart(best:best,from:stretch)==nil)
        }
    }
    /// A best night outside the ring always says why, for either kind of stretch, in words true of
    /// what its score rests on; one inside the ring needs no reason.
    @Test func aBestNightOutsideTheRingSaysWhy() throws {
        let jotr=try park("jotr"), first=TripDay(year:2026,month:11,day:1)
        let nights=(0..<30).map { i in night(jotr,first.adding(i),score:i==20 ? 80 : 70,illumination:(5...9).contains(i) ? 0.03 : 0.6,forecast:false) }
        let moon=CalendarView.stretch(nights,month:nights,after:nights[0].id)
        #expect(moon.kind == .moon)
        #expect(CalendarView.apart(best:nights[6],from:moon)==nil)
        #expect(CalendarView.apart(best:nights[20],from:moon)=="This stretch has the least moonlight; the score also counts usual clouds and the hours of true darkness.")
        let bare=nights[20], noClouds=Night(park:jotr,sky:bare.sky,score:DarknessScore(value:80,moonPoints:40,cloudPoints:nil,bortlePoints:20,lengthPoints:15,basis:.usual),cloudCover:nil,forecastUpdated:nil)
        #expect(CalendarView.apart(best:noClouds,from:moon)=="This stretch has the least moonlight; the score also counts the hours of true darkness.")
        let forecast=night(jotr,first.adding(1),score:90,illumination:0.6,forecast:true)
        #expect(CalendarView.apart(best:forecast,from:moon)=="This stretch has the least moonlight past the forecasts; the best night is one a forecast reaches.")
        #expect(CalendarView.apart(best:forecast,from:CalendarView.Stretch(kind:.moon,nights:[],inMonth:false))==nil)
        let best=CalendarView.Stretch(kind:.best,nights:nights[0..<5],inMonth:true)
        #expect(CalendarView.apart(best:nights[20],from:best)=="The stretch keeps to forecast nights; the best night lies beyond.")
        #expect(CalendarView.apart(best:forecast,from:best)==nil)
        #expect(CalendarView.apart(best:night(jotr,first.adding(12),score:90,illumination:0.6,forecast:true),from:best)=="The stretch is the best five nights in a row; one night alone scores higher.")
    }
    /// The accessibility-size list draws no ring, dots, fills or streaks, so its key and stretch lines
    /// never describe them; the grid's key still does.
    @Test func theListKeyDescribesOnlyWhatTheListShows() throws {
        let jotr=try park("jotr"), first=TripDay(year:2026,month:11,day:1)
        let nights=(0..<30).map { i in night(jotr,first.adding(i),score:70,illumination:(5...9).contains(i) ? 0.03 : 0.6,forecast:false) }
        let stretches=[CalendarView.stretch(nights,month:nights,after:nights[0].id),CalendarView.Stretch(kind:.best,nights:nights[0..<5],inMonth:true)]
        let words=[CalendarView.legend(nights,list:true)]+stretches.compactMap { CalendarView.stretchNote($0,list:true) }
        #expect(words.count==3)
        for line in words { for mark in ["ring","dot","streak","Half-filled","Hollow","Solid","shaded"] { #expect(!line.contains(mark),"\(line)") } }
        #expect(stretches.compactMap { CalendarView.stretchNote($0) }.allSatisfy { $0.contains("the ring marks") || $0.hasPrefix("The ring marks") })
        #expect(CalendarView.legend(nights).contains("the dot grows with it"))
    }
    /// At accessibility sizes the month is a list: a basis caption is said in full on the first night that
    /// says it, and the nights after that would repeat it word for word give its short label instead.
    @Test func theListSaysEachCaptionOnce() throws {
        let jotr=try park("jotr"), first=TripDay(year:2026,month:11,day:1)
        let nights=[night(jotr,first.adding(0),score:80,illumination:0.6,forecast:true)]+(1..<6).map { i in night(jotr,first.adding(i),score:70,illumination:0.6,forecast:false) }
        let captions=CalendarView.listCaptions(nights)
        #expect(captions[nights[0].id]==nil)
        let full=try #require(captions[nights[1].id])
        #expect(full==nights[1].basisCaption(typical:true))
        // Five usual-cloud nights in one month read the same new moon's clouds: the sentence once, then the short label.
        #expect(nights[1...].compactMap { captions[$0.id] }.filter { $0==full }.count==1)
        for night in nights[2...] { #expect(captions[night.id]==night.basisLabel) }
    }

    // MARK: Trip stays

    @Test func theLastNightStaysInsideWhatThePlannerOffers() {
        // In UTC, where every calendar day is 86,400 seconds (the change of clocks: `NightEdgesTests`).
        let first=Date(timeIntervalSince1970:1_791_000_000), day=86400.0
        var utc=Calendar(identifier:.gregorian)
        utc.timeZone = .gmt
        #expect(TripPlanner.latestLast(first:first,weekendsOnly:false,calendar:utc)==first.addingTimeInterval(13*day))
        #expect(TripPlanner.latestLast(first:first,weekendsOnly:true,calendar:utc)==first.addingTimeInterval(69*day))
        // Weekends only turned off: seven weeks out comes back to two weeks.
        #expect(TripPlanner.clampedLast(first.addingTimeInterval(49*day),first:first,weekendsOnly:false,calendar:utc)==first.addingTimeInterval(13*day))
        #expect(TripPlanner.clampedLast(first.addingTimeInterval(49*day),first:first,weekendsOnly:true,calendar:utc)==first.addingTimeInterval(49*day))
        // Never before the first night; a week inside the range is left alone.
        #expect(TripPlanner.clampedLast(first.addingTimeInterval(-day),first:first,weekendsOnly:false,calendar:utc)==first)
        #expect(TripPlanner.clampedLast(first.addingTimeInterval(6*day),first:first,weekendsOnly:false,calendar:utc)==first.addingTimeInterval(6*day))
    }
    @Test func backToBackNightsAtOneParkAreOneStay() throws {
        let deva=try park("deva"), jotr=try park("jotr"), friday=TripDay(year:2026,month:10,day:9)
        func stop(_ park:Park,_ offset:Int,best:Bool=false)->TripStop {
            var s=TripStop(day:friday.adding(offset),night:night(park,friday.adding(offset),score:90+offset,illumination:0.01,forecast:true),closure:nil,hopMeters:nil)
            s.isBest=best; return s
        }
        let stops=[stop(deva,0),stop(deva,1,best:true),stop(deva,2),stop(jotr,3),stop(jotr,5)]
        let stays=TripPlanner.stays(stops)
        #expect(stays.map(\.count)==[3,1,1])
        let draft=try #require(CalendarDraft(stay:stays[0]))
        #expect(draft.title.contains("Death Valley"))
        #expect(draft.start==CalendarDraft(stop:stops[0]).start && draft.end==CalendarDraft(stop:stops[2]).end)
        #expect(draft.notes.components(separatedBy:"\n").filter { $0.contains(" out of 100 ") }.count==3)
        #expect(CalendarDraft(stay:[]) == nil)
        #expect(CalendarDraft(stay:[stops[3]])==CalendarDraft(stop:stops[3]))
        #expect(TripStay(stays[0])?.best?.isBest == true)
    }

    // MARK: Ask Nyx

    @Test func recordsReadBackAsRows() throws {
        let arch=try park("arch")
        let record=GuideRecord("Arches; Fri, Oct 9 (2026-10-09); score 94/100 Pristine; cloud forecast included, 3% cloud; New moon 1% lit; 9.4 hours of true darkness",parks:parks) { _ in .now }
        #expect(record.park?.id=="arch" && record.score==94 && record.band=="Pristine")
        #expect(record.night==TripDay(year:2026,month:10,day:9).evening(in:arch))
        #expect(!record.line.contains("/100") && !record.line.hasPrefix("Arches") && record.line.contains("3% cloud"))
        #expect(record.chip(number:2).hasPrefix("2 · Arches"))
        let near=GuideRecord("Arches, UT; 220 miles straight-line from Denver, CO; tonight 88/100 Excellent",parks:parks) { _ in TripDay(year:2026,month:10,day:7).evening(in:arch) }
        #expect(near.park?.id=="arch" && near.score==88 && near.night != nil && near.line.hasPrefix("220 miles"))
        let start=GuideRecord("Starting point: Chicago, IL. Distances are straight-line estimates.",parks:parks) { _ in .now }
        #expect(start.park==nil && start.score==nil && start.line.hasPrefix("Starting point"))
        // The longest name wins.
        #expect(GuideRecord("Sequoia; tonight",parks:parks) { _ in .now }.park?.id=="sequ")
    }
    @Test func answersMayNotMisquoteTheRecords() {
        let facts=["Arches; Fri, Oct 9 (2026-10-09); score 94/100 Pristine"]
        #expect(OnDeviceGuide.grounded("Arches on Oct 9 scores 94.",facts:facts))
        #expect(!OnDeviceGuide.grounded("Arches on Oct 9 scores 97.",facts:facts))
        #expect(!OnDeviceGuide.grounded("Arches is Pristine!",facts:facts))
    }

    // MARK: Review prompt

    @Test func theReviewPromptAsksOncePerVersionAndNeverInTheDark() {
        #expect(ReviewPrompt.shouldAsk(askedVersion:nil,version:"1.1",nightVision:false,inField:false))
        #expect(!ReviewPrompt.shouldAsk(askedVersion:"1.1",version:"1.1",nightVision:false,inField:false))
        #expect(ReviewPrompt.shouldAsk(askedVersion:"1.0",version:"1.1",nightVision:false,inField:false))
        #expect(!ReviewPrompt.shouldAsk(askedVersion:nil,version:"1.1",nightVision:true,inField:false))
        #expect(!ReviewPrompt.shouldAsk(askedVersion:nil,version:"1.1",nightVision:false,inField:true))
        #expect(!ReviewPrompt.shouldAsk(askedVersion:nil,version:"",nightVision:false,inField:false))
    }
    @Test func greatNightsCountTowardTheThird() throws {
        let defaults=try #require(UserDefaults(suiteName:"nyx-shell-tests"))
        defaults.removePersistentDomain(forName:"nyx-shell-tests")
        let key=ReviewPrompt.greatNightsKey(version:"1.1")
        ReviewPrompt.noteNightViewed(score:60,defaults:defaults,version:"1.1") { _ in }
        #expect(defaults.integer(forKey:key)==0)
        ReviewPrompt.noteNightViewed(score:75,defaults:defaults,version:"1.1") { _ in }; ReviewPrompt.noteNightViewed(score:94,defaults:defaults,version:"1.1") { _ in }
        #expect(defaults.integer(forKey:key)==2)
        defaults.removePersistentDomain(forName:"nyx-shell-tests")
    }
    @Test func supportLinksStayOnTheirHosts() {
        #expect(SupportLink.privacyPolicy?.host()=="get-nyx.com" && SupportLink.privacyPolicy?.path()=="/privacy")
        #expect(SupportLink.support?.host()=="get-nyx.com" && SupportLink.support?.path()=="/support")
        #expect(SupportLink.email?.scheme=="mailto" && SupportLink.email?.path=="support@get-nyx.com")
        // Live on the App Store: Rate opens the write-review page; share cards carry the product page.
        #expect(AppStoreLink.appID == "6818817800")
        #expect(SupportLink.review?.absoluteString == "https://apps.apple.com/app/id6818817800?action=write-review")
        #expect(SupportLink.storePage?.absoluteString == "https://apps.apple.com/app/id6818817800")
    }
}
