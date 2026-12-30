import Foundation
import SwiftUI
import Testing
@testable import Nyx

/// Counts said from the catalogue rather than a literal 63, and the park row's
/// "More content" with room for everything a row can say.
@MainActor @Suite struct CountsAndRowsTests {
    let engine=AstronomyEngine()
    func parks() throws -> [Park] { try ParkData.load() }
    func night(_ park:Park,_ day:String) throws -> Night {
        let at=try #require(try? Date(day+"T20:00:00Z",strategy:.iso8601))
        let sky=engine.conditions(for:park,on:park.evening(at))
        return Night(park:park,sky:sky,score:ScoreEngine().score(sky:sky,bortle:park.bortleEstimate,cloudCover:5),cloudCover:5,forecastUpdated:.now)
    }

    // MARK: Counts from the catalogue

    @Test func parksEyebrowSaysTheCatalogueCount() throws {
        let count=try parks().count
        #expect(count>12)
        func line(_ parks:Int,_ places:Int=0,of allParks:Int,spots:Int=0,world:Bool=false,narrowed:Bool)->String {
            ParksView.countLine(parks:parks,places:places,allParks:allParks,allPlaces:900,allSpots:spots,world:world,narrowed:narrowed)
        }
        #expect(line(count,of:count,narrowed:false)=="\(count) places to look up")
        #expect(line(12,of:count,narrowed:true)=="12 of \(count) parks")
        #expect(line(1,of:count,narrowed:true)=="1 of \(count) parks")
        // A larger catalogue is said as it is, never as a fixed number.
        #expect(line(70,of:70,narrowed:false)=="70 places to look up")
        #expect(line(5,of:70,narrowed:true)=="5 of 70 parks")
        // Under "Saved places only" from a US start, a place abroad and a spot count: never "0 of 63 parks" over a row.
        #expect(line(0,1,of:count,narrowed:true)=="1 of 900 places")
        #expect(line(2,2,of:count,spots:3,narrowed:true)=="4 of 903 places")
        // The world's list says places, whatever it is narrowed to; a spot is nothing to look up.
        #expect(line(0,159,of:count,world:true,narrowed:true)=="159 of 900 places")
        #expect(line(2,of:count,world:true,narrowed:true)=="2 of 900 places")
        #expect(line(0,of:count,spots:3,world:true,narrowed:false)=="900 places to look up")
    }

    /// The lower 48's map draws the national parks there and says so, with no count it cannot keep;
    /// any other map names the parks and dark-sky places around.
    @Test func emptyConstellationNamesWhatItDraws() throws {
        let all=try parks()
        let empty=ConstellationLayout(nights:[],parks:all)
        #expect(empty.summary()=="Your constellation. A map of the national parks in the lower 48 states, drawn as faint stars. Your first night will be your first star.")
        #expect(empty.summary(unavailable:true).hasSuffix("Your journal could not be opened, so your nights are not shown."))
        let paris=ConstellationLayout(nights:[],parks:all,empty:SkyMap.frame(.around,origin:GeoPoint(latitude:48.85,longitude:2.35),radiusMeters:400_000))
        #expect(paris.summary()=="Your constellation. A map of the parks and dark-sky places near you, drawn as faint stars. Your first night will be your first star.")
    }

    // MARK: Park row "More content"

    /// The fullest row (closure, clouds, the Little Dipper, a week, step-free, no road, state) fits the modifier's slots,
    /// so nothing a row says is dropped.
    @Test func fullestRowFitsTheCustomContentSlots() throws {
        let isro=try park("isro")
        #expect(!isro.drivable)
        let days=["2026-10-05","2026-10-06","2026-10-07","2026-10-08","2026-10-09","2026-10-10","2026-10-11"]
        let week=try days.map { try night(isro,$0) }
        let more=ParkRow.moreContent(night:week[0],closure:"Ferry not running",week:week,stepFree:true)
        #expect(more.map(\.label)==["Closure alert","Clouds","Little Dipper","This week","Step-free viewing","Getting there","State"])
        #expect(more.count==ParkRowContent.slots)
        #expect(more.map(\.high)==[true,false,false,false,false,false,false])
        // The quietest row: clouds, the Little Dipper and state only.
        let zion=try park("zion")
        let plain=ParkRow.moreContent(night:try night(zion,"2026-10-05"),closure:nil,week:[],stepFree:false)
        #expect(plain.map(\.label)==["Clouds","Little Dipper","State"])
        #expect(plain.count<=ParkRowContent.slots)
    }

    /// "Saved places only" with nothing saved says how to save a park; any other empty list keeps the search's words.
    @Test func anEmptySavedListSaysHowToSave() {
        #expect(ParksView.empty(savedOnly:true,nothingSaved:true) == .noneSaved)
        #expect(ParksView.empty(savedOnly:true,nothingSaved:false) == .search)
        #expect(ParksView.empty(savedOnly:false,nothingSaved:true) == .search)
    }
    /// The list holds places of every country: only a list of national parks alone is called parks.
    @Test func parksAreNamedOnlyWhereTheListIsParks() {
        #expect(ParksView.heading(savedAbroad:false) == "US national parks" && ParksView.heading(savedAbroad:true) == "Saved for later")
        #expect(ParksView.emptyTitle(stepFreeOnly:true) == "No parks in this sky" && ParksView.emptyTitle(stepFreeOnly:false) == "No places in this sky")
    }
}
