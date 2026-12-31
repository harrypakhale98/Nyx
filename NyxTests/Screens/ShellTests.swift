import Foundation
import SwiftUI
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
    /// "Best" never stands on a Poor night (Kenai Fjords, 2026-12-19: the best five in a row were 61, 53, 10,
    /// 13 and 14). The ring is two to five nights in a row, none under 40, with the highest total; the longer
    /// run, then the earlier, on a tie. Where two nights in a row are Good or better, only such nights are ringed.
    struct Ringing:Sendable { let scores:[Int], ringed:[Int] }
    nonisolated static let ringings:[Ringing]=[
        Ringing(scores:[61,53,10,13,14,12,11,10,9,8],ringed:[0,1]),
        // A Poor night between two fine ones ends the run: it is never ringed, nor is either night alone.
        Ringing(scores:[85,20,82,10,41,42,12,11,10,9],ringed:[4,5]),
        Ringing(scores:[60,60,10,60,60,60,12,11,10,9],ringed:[3,4,5]),
        Ringing(scores:[40,40,39,39,40,40,39,39,39,39],ringed:[0,1]),
        // No Poor night near the best five: the five, as before.
        Ringing(scores:[50,60,70,80,90,80,70,60,50,45],ringed:[2,3,4,5,6]),
        // A forecast with fewer than five nights left still names its own.
        Ringing(scores:[90,90,90,90],ringed:[0,1,2,3]),
        Ringing(scores:[70,80],ringed:[0,1]),
        // Two Good nights in a row: a Fair night at an end is left out, though it would raise the total.
        Ringing(scores:[45,53,61,68,67],ringed:[2,3,4]),
        Ringing(scores:[59,60,60,59],ringed:[1,2]),
        // And they come before a longer run of Fair nights that totals more.
        Ringing(scores:[58,58,58,58,58,20,61,60],ringed:[6,7]),
        // A lone fine night beside Fair ones does not make a run of Good nights, so the Good pair carries the ring.
        Ringing(scores:[42,89,43,20,25,37,36,61,60,51],ringed:[7,8]),
        // With one Good night and no second beside it, the highest total with no Poor night, as before.
        Ringing(scores:[45,50,72,50,45,41,30,20,10,9],ringed:[0,1,2,3,4]),
    ]
    @Test(arguments:ringings) func theBestStretchHoldsNoPoorNight(_ example:Ringing) throws {
        let kefj=try park("kefj"), first=TripDay(year:2026,month:12,day:1)
        let nights=example.scores.enumerated().map { i,score in night(kefj,first.adding(i),score:score,illumination:0.6,forecast:true) }
        let stretch=CalendarView.stretch(nights,month:nights,after:nights[0].id)
        #expect(stretch.kind == .best && stretch.inMonth)
        #expect(stretch.nights.map(\.id)==example.ringed.map { nights[$0].id })
    }
    /// Two thousand made-up forecasts against the rule written out plainly: two to five nights in a row, never
    /// Poor, no night below Good where two Good nights come in a row, and no such run totals more.
    @Test func theBestStretchHoldsOnlyGoodNightsWhereTwoComeInARow() throws {
        let kefj=try park("kefj"), first=TripDay(year:2026,month:12,day:1)
        let base=(0..<10).map { night(kefj,first.adding($0),score:0,illumination:0.6,forecast:true) }
        var seed:UInt64=20_261_219
        func next()->Int { seed=seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return Int(seed>>33)%100 }
        var good=0, fair=0, none=0
        for _ in 0..<2_000 {
            let scores=(0..<10).map { _ in next() }
            let nights=zip(base,scores).map { Night(park:kefj,sky:$0.sky,score:DarknessScore(value:$1,moonPoints:40,cloudPoints:25,bortlePoints:20,lengthPoints:15),cloudCover:10,forecastUpdated:$0.id) }
            func most(_ floor:Int)->Int? {
                var top:Int?
                for start in 0..<10 { for end in (start+1)..<min(10,start+5) where end>start {
                    let run=scores[start...end]
                    if run.allSatisfy({ $0>=floor }) { top=max(top ?? 0,run.reduce(0,+)) }
                } }
                return top
            }
            let ring=CalendarView.stretch(nights,month:nights,after:nights[0].id).nights.map(\.score.value)
            let expected=most(60) ?? most(40)
            #expect(ring.reduce(0,+)==(expected ?? 0),"\(scores)")
            #expect(expected==nil ? ring.isEmpty : (2...5).contains(ring.count),"\(scores)")
            #expect(ring.allSatisfy { $0>=(most(60)==nil ? 40 : 60) },"\(scores)")
            if most(60) != nil { good+=1 } else if expected != nil { fair+=1 } else { none+=1 }
        }
        #expect(good>100 && fair>100 && none>10,"\(good) \(fair) \(none)")
    }
    /// The run keeps at least one night in the month shown, however fine the nights beyond it are.
    @Test func theBestStretchTouchesTheMonth() throws {
        let kefj=try park("kefj"), first=TripDay(year:2026,month:12,day:28)
        let nights=[50,50,20,20,90,90,90].enumerated().map { i,score in night(kefj,first.adding(i),score:score,illumination:0.6,forecast:true) }
        let stretch=CalendarView.stretch(nights,month:Array(nights[0..<4]),after:nights[0].id)
        #expect(stretch.nights.map(\.id)==nights[0..<2].map(\.id))
    }
    /// Forecasts reach the month and no two nights in a row are better than Poor: no ring, told apart from a
    /// month whose nights have passed, and no note that describes a ring. Past the forecasts the Moon's own
    /// stretch may still be ringed, and never on a night a forecast already calls Poor.
    @Test func withNothingButPoorNightsForecastNoBestStretchIsNamed() throws {
        let kefj=try park("kefj"), first=TripDay(year:2026,month:12,day:1)
        let poor=(0..<10).map { night(kefj,first.adding($0),score:$0==4 ? 80 : 12,illumination:0.03,forecast:true) }
        let none=CalendarView.stretch(poor,month:poor,after:poor[0].id)
        #expect(none.kind == .best && none.nights.isEmpty)
        #expect(CalendarView.stretchNote(none)==nil && CalendarView.apart(best:poor[4],from:none)==nil)
        let past=CalendarView.stretch(poor,month:poor,after:first.adding(20).evening(in:kefj))
        #expect(past.kind == .moon && past.nights.isEmpty)
        let beyond=poor+(10..<24).map { night(kefj,first.adding($0),score:70,illumination:(14...18).contains($0) ? 0.03 : 0.6,forecast:false) }
        let moon=CalendarView.stretch(beyond,month:beyond,after:beyond[0].id)
        #expect(moon.kind == .moon && moon.inMonth)
        #expect(moon.nights.map(\.id)==beyond[14...18].map(\.id))
    }
    /// A forecast six days old reaches four more nights. Fine, they carry the ring; Poor, at the new Moon,
    /// none of them is ever in the Moon's, which says its nights' clouds are not known yet.
    @Test func anOldForecastsLastNightsAreStillForecastNights() throws {
        let jotr=try park("jotr"), first=TripDay(year:2026,month:12,day:5)
        func month(_ score:Int)->[Night] { (0..<20).map { night(jotr,first.adding($0),score:$0<4 ? score : 70,illumination:(0...8).contains($0) ? 0.03 : 0.6,forecast:$0<4) } }
        let fine=month(90), ringed=CalendarView.stretch(fine,month:fine,after:fine[0].id)
        #expect(ringed.kind == .best && ringed.nights.map(\.id)==fine[0..<4].map(\.id))
        let poor=month(12), moon=CalendarView.stretch(poor,month:poor,after:poor[0].id)
        #expect(moon.kind == .moon && moon.nights.map(\.id)==poor[4..<9].map(\.id))
    }
    /// "One night alone scores higher" is said only where one does: not of a night that equals the stretch's best.
    @Test func aBestNightOutsideTheRingScoresHigherOrSaysNothing() throws {
        let kefj=try park("kefj"), first=TripDay(year:2026,month:12,day:1)
        func month(_ scores:[Int])->[Night] { scores.enumerated().map { night(kefj,first.adding($0),score:$1,illumination:0.6,forecast:true) } }
        let tied=month([85,20,85,85,85,85,85]), ring=CalendarView.stretch(tied,month:tied,after:tied[0].id)
        #expect(ring.nights.map(\.id)==tied[2...6].map(\.id))
        #expect(CalendarView.apart(best:tied[0],from:ring)==nil)
        let higher=month([90,20,85,85,85,85,85])
        #expect(CalendarView.apart(best:higher[0],from:CalendarView.stretch(higher,month:higher,after:higher[0].id)) != nil)
        // A lone 89 beside Fair nights, left out for two modest Good ones, gets its reason too.
        let alone="The stretch is the best run of nights; one night alone scores higher."
        let lone=month([42,89,43,20,25,37,36,61,60,51]), pair=CalendarView.stretch(lone,month:lone,after:lone[0].id)
        let best=try #require(NightPlanner.best(lone))
        #expect(best.id==lone[1].id && pair.nights.map(\.score.value)==[61,60])
        #expect(CalendarView.apart(best:best,from:pair,monthEnd:lone[9].id)==alone)
        // At the month's end a finer run can sit just past it: the stretch is then only this month's best.
        let end=month([61,60,45,90,90,90]), ours=CalendarView.stretch(end,month:Array(end[0..<3]),after:end[0].id)
        #expect(ours.nights.map(\.score.value)==[61,60])
        #expect(CalendarView.apart(best:end[3],from:ours,monthEnd:end[2].id)=="The stretch is this month's best run of nights; the best night is in the next month.")
        #expect(CalendarView.apart(best:end[3],from:ours,monthEnd:end[5].id)==alone)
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
    /// A moon stretch belongs to the month only if its new Moon does (DECISIONS 2026-12-15). Mid-December
    /// 2026 at Joshua Tree, past the forecasts and with December's own new Moon behind tonight, no December
    /// night under 12% lit is left: the month rings nothing and names the next stretch, around the January
    /// new Moon (January 7), which the engine puts on the 4th to the 8th: the least moonlight the score
    /// counts, no more than the 5th to the 9th that the round-1 audit estimated by phase. The old rule rang
    /// Dec 31 to Jan 4, which touched December. January's own page rings the same five nights as its own.
    @Test func theMonthRingsOnlyAStretchWhoseNewMoonItHolds() throws {
        let jotr=try park("jotr"), engine=AstronomyEngine()
        let tonight=TripDay(year:2026,month:12,day:15).evening(in:jotr)
        func page(_ month:TripDay,days:Int)->(nights:[Night],month:[Night]) {
            // As the page asks for them: four nights before the month to 38 past its first, with no forecast.
            let nights=(-4..<(days+38)).map { i in
                NightPlanner.night(park:jotr,sky:engine.conditions(for:jotr,on:month.adding(i).evening(in:jotr)),forecast:nil,detail:nil,now:tonight)
            }
            return (nights,Array(nights[4..<(4+days)]))
        }
        func days(_ stretch:CalendarView.Stretch)->[String] { stretch.nights.map { jotr.isoDay($0.id) } }
        let december=page(TripDay(year:2026,month:12,day:1),days:31)
        let next=CalendarView.stretch(december.nights,month:december.month,after:tonight)
        #expect(next.kind == .moon && !next.inMonth)
        #expect(days(next)==["2027-01-04","2027-01-05","2027-01-06","2027-01-07","2027-01-08"])
        #expect(!days(next).contains("2026-12-31"))
        // Darkest by the moonlight the score counts: no more than the five nights a day later.
        func moonlight(_ from:String)->Double {
            guard let i=december.nights.firstIndex(where:{ jotr.isoDay($0.id)==from }) else { return .infinity }
            return december.nights[i..<(i+5)].reduce(0) { $0+$1.sky.scoredMoonlight }
        }
        #expect(moonlight("2027-01-04")<=moonlight("2027-01-05"))
        // Its new Moon lies past December, and no December night ahead is under 12% lit.
        #expect(next.nights.contains { $0.sky.moon.illumination<0.12 && $0.id>december.month.last!.id })
        #expect(!december.month.contains { $0.id>=tonight && $0.sky.moon.illumination<0.12 })
        // The panel names it with its dates in the reader's language, outside the grid.
        let span=CalendarView.span(next.nights.first!.id,next.nights.last!.id,park:jotr,weekday:true,locale:Locale(identifier:"en_US"))
        #expect(span.hasPrefix("Mon, Jan 4") && span.hasSuffix("Fri, Jan 8") && span.contains("–"),"\(span)")
        let january=page(TripDay(year:2027,month:1,day:1),days:31)
        let own=CalendarView.stretch(january.nights,month:january.month,after:tonight)
        #expect(own.kind == .moon && own.inMonth && days(own)==days(next))
        // The next stretch's dates turn the page to January, the month that holds its new Moon and rings it
        // (design-critic, round 1: "Next darkest stretch" pointed nowhere); a stretch in the month turns nothing.
        let turn=try #require(CalendarView.stretchMonthNight(next,after:december.month.last?.id))
        #expect(CalendarView.monthOffset(jotr,tonight:tonight,to:turn)==1)
        #expect(january.month.contains { $0.id==turn })
        #expect(CalendarView.stretchMonthNight(own,after:january.month.last?.id)==nil)
    }
    /// Three layout rules from round 1: a section's veil is as dark as Settings' wherever glass turns solid;
    /// on iPad at accessibility sizes the designation stays with the park's name; and the Parks list puts
    /// its resting row back only for a real change of width at rest (never for a change of height or inset,
    /// which its own scroll can cause: answering those fed back into itself and hung the iPad audit).
    @Test func layoutRulesForVeilsDesignationAndTheRestingRow() {
        let plain=NyxPalette(nightVision:false,highContrast:false)
        #expect(Panel<EmptyView>.veil(plain,reduceTransparency:false)==0.6)
        #expect(Panel<EmptyView>.veil(plain,reduceTransparency:true)==0.85)
        #expect(Panel<EmptyView>.veil(NyxPalette(nightVision:false,highContrast:true),reduceTransparency:false)==0.85)
        #expect(Panel<EmptyView>.veil(NyxPalette(nightVision:true,highContrast:false),reduceTransparency:false)==0.85)
        #expect(ParkDetailView.designationUnderName(large:false,regularWidth:false,regularHeight:true))
        #expect(ParkDetailView.designationUnderName(large:true,regularWidth:true,regularHeight:true))
        #expect(!ParkDetailView.designationUnderName(large:true,regularWidth:false,regularHeight:true))
        #expect(!ParkDetailView.designationUnderName(large:true,regularWidth:true,regularHeight:false))
        #expect(ParksView.keepsRow(oldWidth:834,newWidth:1194,settled:true,refreshing:false))
        #expect(!ParksView.keepsRow(oldWidth:834,newWidth:834,settled:true,refreshing:false))
        #expect(!ParksView.keepsRow(oldWidth:834,newWidth:834.2,settled:true,refreshing:false))
        #expect(!ParksView.keepsRow(oldWidth:0,newWidth:834,settled:true,refreshing:false))
        #expect(!ParksView.keepsRow(oldWidth:834,newWidth:1194,settled:false,refreshing:false))
        #expect(!ParksView.keepsRow(oldWidth:834,newWidth:1194,settled:true,refreshing:true))
    }
    /// A row all but hidden behind the search field is not the one put back after a turn.
    @Test func theRowPutBackIsTheOneBeingRead() {
        let frames=["above":CGRect(x:0,y:0,width:342,height:120),"read":CGRect(x:0,y:120,width:342,height:120),"next":CGRect(x:0,y:240,width:342,height:120)]
        let showing=["next","above","read"]
        // Six points of the row above still show below the bar.
        #expect(ParksView.rowToKeep("above",showing:showing,frames:frames,edge:114)=="read")
        // Most of it shows: SwiftUI's pick stands.
        #expect(ParksView.rowToKeep("above",showing:showing,frames:frames,edge:40)=="above")
        #expect(ParksView.rowToKeep("read",showing:showing,frames:frames,edge:122)=="read")
        // Nothing known about where rows sit: the pick stands.
        #expect(ParksView.rowToKeep("above",showing:showing,frames:[:],edge:114)=="above")
        #expect(ParksView.rowToKeep("above",showing:[],frames:frames,edge:114)=="above")
    }
    /// A best night outside the ring always says why, for either kind of stretch, in words true of
    /// what its score rests on; one inside the ring needs no reason.
    @Test func aBestNightOutsideTheRingSaysWhy() throws {
        let jotr=try park("jotr"), first=TripDay(year:2026,month:11,day:1)
        let nights=(0..<30).map { i in night(jotr,first.adding(i),score:i==20 ? 80 : 70,illumination:(5...9).contains(i) ? 0.03 : 0.6,forecast:false) }
        let moon=CalendarView.stretch(nights,month:nights,after:nights[0].id)
        #expect(moon.kind == .moon)
        #expect(CalendarView.apart(best:nights[6],from:moon)==nil)
        #expect(CalendarView.apart(best:nights[20],from:moon)=="Past the forecasts, this stretch has the least moonlight near the new moon; the score also counts usual clouds and the hours of true darkness.")
        let bare=nights[20], noClouds=Night(park:jotr,sky:bare.sky,score:DarknessScore(value:80,moonPoints:40,cloudPoints:nil,bortlePoints:20,lengthPoints:15,basis:.usual),cloudCover:nil,forecastUpdated:nil)
        #expect(CalendarView.apart(best:noClouds,from:moon)=="Past the forecasts, this stretch has the least moonlight near the new moon; the score also counts the hours of true darkness.")
        let forecast=night(jotr,first.adding(1),score:90,illumination:0.6,forecast:true)
        #expect(CalendarView.apart(best:forecast,from:moon)=="Past the forecasts, this stretch has the least moonlight near the new moon; the best night is one a forecast reaches.")
        #expect(CalendarView.apart(best:forecast,from:CalendarView.Stretch(kind:.moon,nights:[],inMonth:false))==nil)
        let best=CalendarView.Stretch(kind:.best,nights:nights[0..<5],inMonth:true)
        #expect(CalendarView.apart(best:nights[20],from:best)=="The stretch keeps to forecast nights; the best night lies beyond.")
        #expect(CalendarView.apart(best:forecast,from:best)==nil)
        #expect(CalendarView.apart(best:night(jotr,first.adding(12),score:90,illumination:0.6,forecast:true),from:best)=="The stretch is the best run of nights; one night alone scores higher.")
    }
    /// The accessibility-size list draws no ring, dots, fills or streaks, so its key and stretch lines
    /// never describe them.
    @Test func theListKeyDescribesOnlyWhatTheListShows() throws {
        let jotr=try park("jotr"), first=TripDay(year:2026,month:11,day:1)
        let nights=(0..<30).map { i in night(jotr,first.adding(i),score:70,illumination:(5...9).contains(i) ? 0.03 : 0.6,forecast:false) }
        let stretches=[CalendarView.stretch(nights,month:nights,after:nights[0].id),CalendarView.Stretch(kind:.best,nights:nights[0..<5],inMonth:true)]
        let words=[CalendarView.listLegend(stretch:true),CalendarView.listLegend(stretch:false)]+stretches.compactMap { CalendarView.stretchNote($0) }
        #expect(words.count==4)
        for line in words { for mark in ["ring","dot","streak","Half-filled","Hollow","Solid","shaded"] { #expect(!line.contains(mark),"\(line)") } }
    }
    /// The drawn key shows the marks the month draws and no others, each once, with what the marks cannot say under them.
    @Test func theKeyDrawsOnlyTheMonthsOwnMarks() throws {
        let jotr=try park("jotr"), first=TripDay(year:2026,month:11,day:1)
        let clear=night(jotr,first,score:80,illumination:0.1,forecast:true), hollow=night(jotr,first.adding(20),score:40,illumination:0.6,forecast:false)
        let overcast=Night(park:jotr,sky:clear.sky,score:clear.score,cloudCover:76,forecastUpdated:clear.forecastUpdated)
        func marks(_ key:MarkKey)->[MarkKey.Mark] { key.rows.map(\.mark) }
        let plain=MarkKey.make([clear],past:false,events:[],ring:nil,chosen:true,differentiate:false)
        #expect(marks(plain)==[.score,.full] && plain.notes.isEmpty)
        let all=MarkKey.make([clear,overcast,hollow,hollow],past:true,events:[.meteors,.eclipse],ring:.best,chosen:true,differentiate:true)
        #expect(marks(all)==[.score,.full,.hollow,.star,.ring,.overcast,.shower,.eclipse])
        #expect(all.rows.first { $0.mark == .ring }?.words==CalendarView.Stretch.Kind.best.title)
        // How the stretch was chosen, in the list's words too; the list leaves it out where its panel says the stretch lies beyond the month.
        #expect(all.notes.first==CalendarView.stretchNote(CalendarView.Stretch(kind:.best,nights:[clear],inMonth:true)))
        #expect(CalendarView.stretchNote(CalendarView.Stretch(kind:.moon,nights:[clear],inMonth:false))==nil)
        #expect(all.notes.count==4 && all.notes.contains("Past nights show their date alone."))
        // How the ring was chosen is not said twice: the panel above may have said it.
        #expect(MarkKey.make([clear],past:false,events:[],ring:.best,chosen:false,differentiate:false).notes.isEmpty)
        // A month already past draws no marks of its own.
        #expect(MarkKey.make([],past:true,events:[],ring:nil,chosen:true,differentiate:false)==MarkKey(rows:[],notes:["Past nights show their date alone."]))
    }
    /// With no stretch in the month no night says so, and the list's key does not send anyone looking for one.
    @Test func theListKeyNamesAStretchOnlyWhenThereIsOne() throws {
        let with=CalendarView.listLegend(stretch:true), without=CalendarView.listLegend(stretch:false)
        #expect(with.contains("Nights in the stretch above say so."))
        #expect(!without.contains("stretch"))
        // Nothing else of the key goes with it.
        #expect(without==with.replacingOccurrences(of:"Nights in the stretch above say so. ",with:""))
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
        // A stay's one event says the park's danger alert once, where no closure stands.
        #expect(CalendarDraft(stay:stays[0],danger:"Extreme heat")?.notes.components(separatedBy:"The last park update listed a safety alert: Extreme heat").count==2)
        #expect(CalendarDraft(stay:[stops[3]],danger:"Extreme heat")?.notes.contains("The last park update listed a safety alert: Extreme heat") == true)
        #expect(CalendarDraft(stay:[stops[3]])==CalendarDraft(stop:stops[3]))
        #expect(TripStay(stays[0])?.best?.isBest == true)
        // The row says why closures are not known; a closure from an update takes that line's place.
        #expect(TripStay(stays[0])?.access(unchecked:"Closures not checked.") == [.unchecked("Closures not checked.")])
        #expect(TripStay(stays[0])?.access(unchecked:nil) == [])
        let closed=TripStop(day:friday,night:stops[0].night,closure:"Scenic drive closed",hopMeters:nil)
        #expect(TripStay([closed])?.access(unchecked:"Closures not checked.") == [.closure("Scenic drive closed")])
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
    /// Japanese words that contain a numeral character (一番 "best", 十分 "enough") are words, not
    /// numbers: an answer using them is not thrown away as misquoting (bug-auditor, round 1). Digits
    /// are counted after NFKC, so a full-width number is still checked and a full-width "！" still fails.
    @Test func kanjiNumeralsAreWordsAndFullWidthDigitsAreNumbers() {
        let facts=["Arches; Fri, Oct 9 (2026-10-09); score 94/100 Pristine"]
        #expect(OnDeviceGuide.grounded("10月9日のアーチーズが一番暗く、94点です。",facts:facts))
        #expect(OnDeviceGuide.grounded("アーチーズの空は十分に暗いです。",facts:facts))
        #expect(OnDeviceGuide.grounded("アーチーズは９４点です。",facts:facts))
        #expect(!OnDeviceGuide.grounded("アーチーズは９７点です。",facts:facts))
        #expect(!OnDeviceGuide.grounded("アーチーズは最高です！",facts:facts))
    }
    /// A score in kanji is a number: misquoted, it fails as one in digits does (bug-auditor, round 2:
    /// "九十七点" against a fact of 94 passed once kanji were read as words). Kanji that state a score or
    /// a share are read; the words beside them (一番, 十分, 三日月, 一点の雲) stay words.
    @Test func kanjiScoresAreCheckedAgainstTheFacts() {
        let facts=["Arches; Fri, Oct 9 (2026-10-09); score 94/100 Pristine; 3% cloud"]
        #expect(!OnDeviceGuide.grounded("アーチーズは九十七点です。",facts:facts))
        #expect(OnDeviceGuide.grounded("アーチーズは九十四点です。",facts:facts))
        #expect(OnDeviceGuide.grounded("アーチーズは百点中九十四点です。",facts:facts))
        #expect(!OnDeviceGuide.grounded("アーチーズは九七点です。",facts:facts))
        #expect(OnDeviceGuide.grounded("雲は三パーセントです。",facts:facts))
        #expect(!OnDeviceGuide.grounded("雲は三十％です。",facts:facts))
        #expect(OnDeviceGuide.grounded("一番暗い夜は三日月で、一点の雲もなく、十分に暗いです。",facts:facts))
        #expect(OnDeviceGuide.kanjiQuantities("九十七点、百二十点、九七点、十点、二〇%") == ["97","120","97","10","20"])
        // While it streams, a kanji number still arriving is held back until what follows it shows what it is.
        #expect(OnDeviceGuide.heldBack("アーチーズは九十") == "アーチーズは")
        #expect(OnDeviceGuide.partial("アーチーズは九十七点",ids:[0],valid:[0],facts:facts) == nil)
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
