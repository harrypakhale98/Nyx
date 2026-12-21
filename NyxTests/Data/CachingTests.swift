import Foundation
import Testing
import SwiftUI
@testable import Nyx

/// The caches give exactly what the uncached work gives: a kept night equals the
/// planner's, a change of forecast or detail is seen at once, a kept calendar equals a fresh one,
/// the bundled parks read once equal a fresh read, the journal's kept scores equal a fresh scoring,
/// and the resolved star colours equal the mix they replace.
@MainActor @Suite struct CachingTests {
    let engine=AstronomyEngine()
    func named(_ id:String) throws -> Park { try #require(try ParkData.load().first { $0.id==id }) }
    func offline() -> PlanModel {
        PlanModel(weather:WeatherService(transport:RoutedHTTP(),persist:false), parkStore:ParkStore(transport:RoutedHTTP(),persist:false), detail:ForecastDetailService(transport:RoutedHTTP(),persist:false), aurora: Offline.aurora, defaults: isolatedDefaults())
    }
    /// The night as `night(_:on:)` worked it out before it kept anything.
    func uncached(_ model:PlanModel,_ park:Park,_ date:Date) -> Night {
        let evening=park.evening(date)
        return NightPlanner.night(park:park,sky:engine.conditions(for:park,on:evening),forecast:model.forecasts[park.id],detail:model.details[park.id],now:.now,scoring:ScoreEngine())
    }
    func same(_ a:Night,_ b:Night) -> Bool {
        a.id==b.id && a.park==b.park && a.score.value==b.score.value && a.score.moonPoints==b.score.moonPoints && a.score.cloudPoints==b.score.cloudPoints
            && a.score.bortlePoints==b.score.bortlePoints && a.score.lengthPoints==b.score.lengthPoints && a.score.basis==b.score.basis && a.score.cloudUsed==b.score.cloudUsed
            && a.cloudCover==b.cloudCover && a.forecastUpdated==b.forecastUpdated && a.usualCloud==b.usualCloud && a.upperCloudOnly==b.upperCloudOnly
            && a.modelSpread==b.modelSpread && a.aerosol==b.aerosol && a.sky.darkStart==b.sky.darkStart && a.sky.darkEnd==b.sky.darkEnd
    }
    /// Hourly clouds across a night's window, issued now.
    func forecast(_ night:Night,clouds:Double) -> Forecast {
        let window=night.sky.cloudWindow
        let first=(floor(window.start.timeIntervalSince1970/3600)-1)*3600
        let times=(0..<30).map { first+Double($0)*3600 }
        return Forecast(updated:.now,times:times,clouds:times.map { _ in clouds })
    }
    func models(_ night:Night,updated:Date) -> ForecastDetail {
        let times=forecast(night,clouds:0).times
        return ForecastDetail(models:HourlySeries(updated:updated,times:times,values:[
            "cloud_cover_gfs_seamless":times.map { _ in 0 },"cloud_cover_ecmwf_ifs025":times.map { _ in 20 },"cloud_cover_icon_seamless":times.map { _ in 60 }]))
    }

    // MARK: Nights

    @Test func keptNightsEqualThePlanners() throws {
        let model=offline()
        for id in ["jotr","dena","gaar","npsa","hale","acad"] {
            let park=try named(id)
            #expect(model.tonight(park)==park.currentNight(at:model.today))
            for offset in [0,1,3,12,20,40] {
                let date=park.date(model.tonight(park),addingDays:offset)
                let first=model.night(park,on:date), again=model.night(park,on:date)
                #expect(same(first,uncached(model,park,date)))
                #expect(same(again,first))
            }
            // Tonight without a date is the same night as tonight's date.
            #expect(same(model.night(park),model.night(park,on:model.tonight(park))))
        }
    }
    @Test func aChangedForecastOrDetailIsSeenAtOnce() throws {
        let model=offline()
        let park=try named("jotr")
        let date=park.date(model.tonight(park),addingDays:2)
        let before=model.night(park,on:date)
        model.forecasts[park.id]=forecast(before,clouds:0)
        let clear=model.night(park,on:date)
        #expect(same(clear,uncached(model,park,date)))
        #expect(clear.cloudCover==0)
        model.forecasts[park.id]=forecast(before,clouds:100)
        let cloudy=model.night(park,on:date)
        #expect(same(cloudy,uncached(model,park,date)))
        #expect(cloudy.cloudCover==100 && cloudy.score.value<clear.score.value)
        // Recent model spread is described; a spread older than 36 hours is not.
        model.details[park.id]=models(before,updated:.now)
        let spread=model.night(park,on:date)
        #expect(same(spread,uncached(model,park,date)) && spread.modelSpread != nil)
        model.details[park.id]=models(before,updated:Date.now.addingTimeInterval(-40*3600))
        let old=model.night(park,on:date)
        #expect(same(old,uncached(model,park,date)) && old.modelSpread == nil)
        model.details[park.id]=nil
        model.forecasts[park.id]=nil
        #expect(same(model.night(park,on:date),before))
    }
    /// Every new forecast or detail moves the data revision, even for parks that already had one,
    /// so a result kept from them (the trip plan) is worked out again rather than left stale.
    @Test func newForecastsAndDetailMoveTheRevision() throws {
        let model=offline()
        let park=try named("jotr")
        let night=model.night(park,on:park.date(model.tonight(park),addingDays:1))
        model.forecasts[park.id]=forecast(night,clouds:0)
        let first=model.dataRevision
        // Same park, same count of forecasts: still a new revision.
        model.forecasts[park.id]=forecast(night,clouds:80)
        #expect(model.dataRevision>first)
        let second=model.dataRevision
        model.details[park.id]=models(night,updated:.now)
        #expect(model.dataRevision>second)
    }
    /// A park with the same id but a different record is scored as itself, never as the kept one.
    @Test func aDifferentParkRecordIsNotTakenForTheKeptOne() throws {
        let model=offline()
        let park=try named("jotr")
        let date=park.date(model.tonight(park),addingDays:1)
        _=model.night(park,on:date)
        var summit=park; summit.aboveInversion=true
        #expect(model.night(park,on:date).park.aboveInversion == park.aboveInversion)
        #expect(model.night(summit,on:date).park.aboveInversion == true)
    }

    // MARK: Calendar and parks

    @Test func aParksCalendarFollowsItsZoneAndRegion() async throws {
        for park in try ParkData.load() {
            var fresh=Calendar(identifier:.gregorian)
            fresh.timeZone=park.timeZone; fresh.locale = .current; fresh.firstWeekday=Calendar.current.firstWeekday
            let kept=park.calendar  // built per read: a cache cost more than it saved (1.4.1 benchmark)
            #expect(kept==fresh)
            #expect(kept.timeZone==fresh.timeZone && kept.firstWeekday==fresh.firstWeekday && kept.locale==fresh.locale && kept.minimumDaysInFirstWeek==fresh.minimumDaysInFirstWeek)
            #expect(park.calendar==kept)
        }
        // Asked from many threads at once, every answer is the park's own.
        let parks=try ParkData.load()
        let zones=await withTaskGroup(of:[Bool].self) { group in
            for _ in 0..<8 { group.addTask { parks.map { $0.calendar.timeZone.identifier==$0.timeZone.identifier } } }
            var all:[Bool]=[]
            for await answers in group { all+=answers }
            return all
        }
        #expect(zones.allSatisfy { $0 })
    }
    @Test func bundledParksReadOnceEqualAFreshRead() throws {
        let url=try #require(Bundle.main.url(forResource:"parks",withExtension:"json"))
        let fresh=try JSONDecoder().decode([Park].self,from:Data(contentsOf:url))
        let first=try ParkData.load(), second=try ParkData.load()
        #expect(first==fresh && second==fresh && !first.isEmpty)
        // Another bundle is still read from that bundle: this one has no parks file.
        #expect(throws:(any Error).self) { try ParkData.load(bundle:Bundle(for:BundleMarker.self)) }
    }

    // MARK: Journal

    @Test func keptJournalScoresEqualAFreshScoring() throws {
        let model=offline()
        let ids=["nowhere"]+model.parks.map(\.id)
        let entries=(0..<40).map { i in JournalEntry(date:Date.now.addingTimeInterval(-Double(i)*86400*7.3),parkID:ids[i%ids.count]) }
        func fresh(_ entry:JournalEntry) -> Int? { model.parks.first { $0.id==entry.parkID }.map { uncached(model,$0,entry.date).score.value } }
        let first=model.loggedNights(entries), again=model.loggedNights(entries)
        #expect(first==again)
        for (night,entry) in zip(first,entries) {
            #expect(night.id==entry.id && night.date==entry.date && night.parkID==entry.parkID && night.observedBortle==entry.observedBortle && night.notes==entry.notes)
            #expect(night.score==fresh(entry))
        }
        #expect(first.contains { $0.parkID=="nowhere" && $0.score == nil })
        // An edited note or a moved date is read afresh; a new forecast rescores.
        let park=try named("jotr")
        let ahead=JournalEntry(date:park.date(model.tonight(park),addingDays:2),parkID:"jotr")
        let before=try #require(model.loggedNights([ahead]).first?.score)
        ahead.notes="Clear to the south."
        #expect(model.loggedNights([ahead]).first?.notes=="Clear to the south.")
        model.forecasts[park.id]=forecast(model.night(park,on:ahead.date),clouds:100)
        let cloudy=try #require(model.loggedNights([ahead]).first?.score)
        #expect(cloudy==fresh(ahead) && cloudy<before)
        ahead.date=park.date(ahead.date,addingDays:1)
        #expect(model.loggedNights([ahead]).first?.score==fresh(ahead))
    }

    // MARK: Star colours

    /// The tint as RealSky and PanoramaSky each mixed it before (Ballesteros, then 35% starlight).
    func oldTint(_ colorIndex:Double,ink:Color) -> Color {
        let temperature=4600*(1/(0.92*colorIndex+1.7)+1/(0.92*colorIndex+0.62))
        let warmth=max(-1,min(1,(6500-temperature)/3500))
        return warmth>0 ? Color(red:1,green:1-0.18*warmth,blue:1-0.42*warmth).mix(with:ink,by:0.35)
            : Color(red:1+0.25*warmth,green:1+0.1*warmth,blue:1).mix(with:ink,by:0.35)
    }
    func close(_ a:Color,_ b:Color,in environment:EnvironmentValues) -> Bool {
        let x=a.resolve(in:environment), y=b.resolve(in:environment), tolerance:Float=1/255
        return abs(x.red-y.red)<=tolerance && abs(x.green-y.green)<=tolerance && abs(x.blue-y.blue)<=tolerance && abs(x.opacity-y.opacity)<=tolerance
    }
    var inks:[Color] {
        [NyxPalette(nightVision:false,highContrast:false).ink,NyxPalette(nightVision:true,highContrast:false).ink,
         NyxPalette(nightVision:true,highContrast:true).ink,NightTint.standard.color,NyxPalette.starlight]
    }
    var environments:[EnvironmentValues] {
        var dark=EnvironmentValues(); dark.colorScheme = .dark
        return [EnvironmentValues(),dark]
    }
    @Test func resolvedStarTintsEqualTheMix() {
        let indices=stride(from:-0.4,through:2,by:0.15).map { $0 }+[0.6,0.65,1.0]
        for ink in inks {
            let resolved=SkyTint.resolved(indices,ink:ink)
            #expect(resolved.count==indices.count)
            for environment in environments {
                for (index,tint) in zip(indices,resolved) {
                    #expect(close(tint,oldTint(index,ink:ink),in:environment))
                    #expect(close(SkyTint.star(index,ink:ink),oldTint(index,ink:ink),in:environment))
                }
                #expect(close(SkyTint.planet(ink:ink),Color(red:1,green:0.86,blue:0.66).mix(with:ink,by:0.3),in:environment))
            }
        }
    }
    @Test func eachSkysTintsFollowItsStars() throws {
        let park=try named("jotr")
        let night=park.evening(try #require(try? Date("2026-10-09T03:00:00Z",strategy:.iso8601)))
        let sky=SkyProjection.shared.sky(for:park,night:night)
        let environment=EnvironmentValues()
        for ink in inks {
            let tints=SkyProjection.shared.tints(sky,ink:ink)
            #expect(tints.faint.count==sky.faint.count && tints.middle.count==sky.middle.count && tints.bright.count==sky.bright.count)
            for (star,tint) in zip(sky.faint+sky.middle+sky.bright,tints.faint+tints.middle+tints.bright) { #expect(close(tint,oldTint(star.colorIndex,ink:ink),in:environment)) }
        }
        let horizon=HorizonSkies.shared.sky(park:park,night:night,at:night.addingTimeInterval(10*3600))
        for ink in inks {
            let tints=HorizonSkies.shared.tints(horizon,ink:ink)
            #expect(tints.count==horizon.stars.count)
            for (star,tint) in zip(horizon.stars,tints) { #expect(close(tint,oldTint(star.colorIndex,ink:ink),in:environment)) }
        }
    }
}
/// A class in the test bundle, whose bundle has no parks file.
private final class BundleMarker {}

/// A kept forecast belongs to the point it was asked for (`ForecastPoints`).
struct ForecastPointsTests {
    func folder() throws -> URL {
        let url=FileManager.default.temporaryDirectory.appendingPathComponent("nyx-points-\(UUID().uuidString)",isDirectory:true)
        try FileManager.default.createDirectory(at:url,withIntermediateDirectories:true)
        return url
    }
    func keep(_ names:[String],in folder:URL) throws { for name in names { try Data("{}".utf8).write(to:folder.appendingPathComponent("nyx-\(name).json")) } }
    func kept(_ name:String,in folder:URL)->Bool { FileManager.default.fileExists(atPath:folder.appendingPathComponent("nyx-\(name).json").path) }
    /// The park with its first viewing spot moved north by `metres`.
    func moved(_ park:Park,metres:Double) throws -> Park {
        var json=try #require(try JSONSerialization.jsonObject(with:JSONEncoder().encode(park)) as? [String:Any])
        var spots=try #require(json["viewingSpots"] as? [[String:Any]])
        let latitude=try #require(spots[0]["latitude"] as? Double)
        spots[0]["latitude"]=latitude+metres/111_195
        json["viewingSpots"]=spots
        return try JSONDecoder().decode(Park.self,from:JSONSerialization.data(withJSONObject:json))
    }
    @Test func firstRunDropsOnlyTheParksMovedBefore() throws {
        let parks=try ParkData.load(), dir=try folder(), old=try folder()
        try keep(["weather-grba","detail-grba","summit-grba","weather-jotr","weather-grsm","detail-grsm","alerts"],in:dir)
        try keep(["weather-grba"],in:old)
        #expect(ForecastPoints.reconcile(parks:parks,folders:[dir,old]).sorted()==ForecastPoints.movedBeforeLedger.sorted())
        #expect(!kept("weather-grba",in:dir) && !kept("detail-grba",in:dir) && !kept("summit-grba",in:dir) && !kept("weather-grba",in:old))
        // Joshua Tree's spot moved 3.9 km when the spots were re-sourced; Great Smoky's did not move.
        #expect(!kept("weather-jotr",in:dir))
        #expect(kept("weather-grsm",in:dir) && kept("detail-grsm",in:dir) && kept("alerts",in:dir))
        #expect(kept("points",in:dir))
        // Kept points now: Great Basin's new forecasts stay.
        try keep(["weather-grba"],in:dir)
        #expect(ForecastPoints.reconcile(parks:parks,folders:[dir]).isEmpty && kept("weather-grba",in:dir))
    }
    /// Every park whose forecast point is no longer where version 2.16 had it is named in `movedBeforeLedger`:
    /// left out, Siri would score it on that version's forecast for the old point.
    @Test func everyParkMovedSinceTheLastReleaseIsNamed() throws {
        let released=Self.pointsIn216.split(separator:",").map { $0.split(whereSeparator:\.isWhitespace) }
        #expect(released.count==63)
        let parks=Dictionary(uniqueKeysWithValues:try ParkData.load().map { ($0.id,$0.forecastPoint) })
        for row in released {
            let now=try #require(parks[String(row[0])]), latitude=try #require(Double(row[1])), longitude=try #require(Double(row[2]))
            let moved=Park.distance(latitude,longitude,now.latitude,now.longitude)
            #expect(moved<=ForecastPoints.tolerance || ForecastPoints.movedBeforeLedger.contains(String(row[0])),"\(row[0]) moved \(Int(moved)) m")
        }
    }
    /// Each park's forecast point in the released version 2.16 (tag v2.16, `parks.json`), to four decimals.
    static let pointsIn216="""
        acad 44.2390 -68.3040, arch 38.7220 -109.5650, badl 43.7490 -101.9410, bibe 29.4189 -103.1371, bisc 25.4645 -80.3348,
        blca 38.5814 -107.7144, brca 37.6230 -112.1670, cany 38.3123 -109.8577, care 38.2930 -111.2620, cave 32.1751 -104.4426,
        chis 33.9868 -119.9113, cong 33.8297 -80.8234, crla 42.9115 -122.1466, cuva 41.2140 -81.5314, deva 36.4800 -116.8750,
        dena 63.7309 -148.9171, drto 24.6271 -82.8730, ever 25.1412 -80.9240, gaar 67.7596 -153.2918, jeff 38.6250 -90.1866,
        glba 58.8009 -136.8408, glac 48.6953 -113.7180, grca 36.0610 -112.1080, grte 43.6533 -110.7187, grba 39.0087 -114.2182,
        grsa 37.7330 -105.5120, grsm 35.6065 -83.7765, gumo 31.8969 -104.8262, hale 20.7151 -156.2498, havo 19.4239 -155.2846,
        hosp 34.5241 -93.0633, indu 41.6774 -87.0095, isro 48.0115 -88.8278, jotr 33.9540 -116.1630, katm 58.6224 -155.0127,
        kefj 60.1883 -149.6317, kica 36.8870 -118.5550, kova 67.3563 -159.2002, lacl 60.5741 -153.5554, lavo 40.4658 -121.5145,
        maca 37.1870 -86.1012, meve 37.3053 -108.4183, mora 46.7859 -121.7367, npsa -14.2287 -169.8504, neri 38.0700 -81.0784,
        noca 48.7098 -121.0972, olym 47.9691 -123.4990, pefo 35.0845 -109.7881, pinn 36.4957 -121.1425, redw 41.1514 -123.8830,
        romo 40.3298 -105.6014, sagu 32.2545 -111.1973, sequ 36.5441 -118.7651, shen 38.5265 -78.4397, thro 46.9589 -103.5036,
        viis 18.3523 -64.7541, voya 48.5848 -93.1611, whsa 32.8200 -106.2645, wica 43.5665 -103.4925, wrst 61.4182 -142.6028,
        yell 44.6429 -110.8605, yose 37.7280 -119.5740, zion 37.2240 -112.8820
        """
    /// After an update moved a park's point, Siri leaves out the forecast the widgets' copy still holds for
    /// the old one, and keeps it where the point is the same.
    @Test func siriLeavesOutASharedForecastForAnOldPoint() throws {
        let jotr=try #require(try ParkData.load().first { $0.id=="jotr" }), old=try moved(jotr,metres:3900)
        #expect(!ForecastPoints.sharesPoint(jotr,with:old) && ForecastPoints.sharesPoint(jotr,with:jotr) && ForecastPoints.sharesPoint(jotr,with:nil))
        // Newer than anything on disk, so it is the one chosen wherever it may be read at all.
        let forecast=Forecast(updated:Date(timeIntervalSinceNow:3600),times:[0],clouds:[10])
        let stale=SavedSkySnapshot(parks:[old],forecasts:["jotr":forecast]), same=SavedSkySnapshot(parks:[jotr],forecasts:["jotr":forecast])
        #expect(BestNightSearch.forecasts(for:[jotr],shared:same)["jotr"]?.updated==forecast.updated)
        #expect(BestNightSearch.forecasts(for:[jotr],shared:stale)["jotr"]?.updated != forecast.updated)
        // Not saved, so the copy names no point: one written by an earlier version was made for the old one.
        var unnamed=SavedSkySnapshot(parks:[],forecasts:["jotr":forecast])
        #expect(BestNightSearch.forecasts(for:[jotr],shared:unnamed)["jotr"]?.updated==forecast.updated)
        unnamed.version=4
        #expect(BestNightSearch.forecasts(for:[jotr],shared:unnamed)["jotr"]?.updated != forecast.updated)
    }
    /// Forecasts unwritten for 30 days go (a place looked at once abroad, a deleted spot); fresher ones,
    /// and every other kept file, stay.
    @Test func staleForecastsAreSwept() throws {
        let dir=try folder(), now=Date.now
        try keep(["weather-cat-123","detail-cat-123","summit-cat-123","weather-pin-abc","weather-jotr","alerts","points"],in:dir)
        let old=now.addingTimeInterval(-ForecastPoints.stale-3600)
        for name in ["weather-cat-123","detail-cat-123","summit-cat-123","weather-pin-abc","alerts","points"] {
            try FileManager.default.setAttributes([.modificationDate:old],ofItemAtPath:dir.appendingPathComponent("nyx-\(name).json").path)
        }
        let removed=ForecastPoints.sweep(folders:[dir],now:now)
        #expect(Set(removed)==["nyx-weather-cat-123.json","nyx-detail-cat-123.json","nyx-summit-cat-123.json","nyx-weather-pin-abc.json"])
        #expect(kept("weather-jotr",in:dir) && kept("alerts",in:dir) && kept("points",in:dir))
    }
    @Test func aMovedSpotDropsItsParksForecastsOnly() throws {
        let parks=try ParkData.load(), dir=try folder()
        ForecastPoints.reconcile(parks:parks,folders:[dir])
        try keep(["weather-jotr","detail-jotr","weather-zion"],in:dir)
        // A few metres: the same point, kept.
        let nudged=try parks.map { $0.id=="jotr" ? try moved($0,metres:40) : $0 }
        #expect(ForecastPoints.reconcile(parks:nudged,folders:[dir]).isEmpty && kept("weather-jotr",in:dir))
        // Five kilometres: somewhere else, dropped; Zion untouched.
        let shifted=try parks.map { $0.id=="jotr" ? try moved($0,metres:5000) : $0 }
        #expect(ForecastPoints.reconcile(parks:shifted,folders:[dir])==["jotr"])
        #expect(!kept("weather-jotr",in:dir) && !kept("detail-jotr",in:dir) && kept("weather-zion",in:dir))
    }
}
