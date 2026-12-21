import Foundation
import Testing
@testable import Nyx

/// NASA night lights and step-free access: every park and spot joins, and the words stay honest.
struct SkyGlowTests {
    let parks=(try? ParkData.load()) ?? []
    let glow=(try? SkyGlow.load()) ?? SkyGlow(parks:[:])
    let access=(try? AccessData.load()) ?? AccessData(spots:[])

    @Test func everyParkAndSpotHasItsSkyGlow() throws {
        #expect(!parks.isEmpty && glow.parks.count==parks.count)
        for park in parks {
            let site=try #require(glow.park(park.id),"\(park.id)")
            #expect(site.glow>0 && site.profile.count==36 && site.trend != nil)
            #expect(site.domes.allSatisfy { (0..<360).contains($0.bearing) && (0...1).contains($0.share) })
            #expect(site.spots?.count==park.viewingSpots.count,"\(park.id)")
            for spot in park.viewingSpots { #expect(glow.spot(spot.name,park:park.id) != nil,"\(park.id) \(spot.name)") }
        }
        // 78: 84 when the spots were re-sourced on 2026-12-15, less six that park pages close at night (each from a nps.gov page that names it for
        // the night sky; Research/notes/viewing-spots.md): three dropped for want of such a page (Great
        // Sand Dunes' Dunes Parking Area, Haleakalā's Hosmer Grove Campground, Rocky Mountain's Upper
        // Beaver Meadows Trailhead) and Petrified Forest's Chinde Point picnic area. A park with no named spot has none, never a stand-in.
        #expect(parks.flatMap(\.viewingSpots).count==78)
        let grsa=try #require(parks.first { $0.id=="grsa" })
        #expect(grsa.viewingSpots.isEmpty && glow.park("grsa")?.spots?.isEmpty != false)
        for (park,gone) in [("grsa","Dunes Parking Area"),("hale","Hosmer Grove Campground"),("romo","Upper Beaver Meadows Trailhead"),("pefo","Chinde Point Picnic Area"),
            // Gone because nobody can be there at night without a permit (DECISIONS 2026-12-19).
            ("pefo","Kachina Point"),("pefo","Hózhó Point Picnic Area"),("bisc","Dante Fascell Visitor Center (Convoy Point)"),("whsa","Dunes Drive Amphitheater (Evening Program Area)"),("gumo","Salt Basin Dunes Trailhead"),
            // Left out because park pages disagree: the hours page closes that area from dusk, the night-sky page names the spot.
            ("cuva","Pine Hollow Trailhead (Quick Road)")] {
            #expect(glow.spot(gone,park:park)==nil && access.access(park:park,spot:gone)==nil,"\(park) \(gone)")
        }
    }
    @Test func everySpotHasAnAccessRecord() throws {
        // One record for each of the 78 spots, and none for a spot that is gone.
        #expect(access.spots.count==parks.flatMap(\.viewingSpots).count && access.spots.count==78)
        for park in parks { for spot in park.viewingSpots {
            let record=try #require(access.access(park:park.id,spot:spot.name),"\(park.id) \(spot.name)")
            // A claim is never made without the official page it rests on.
            if record.stepFree != .unknown { #expect(record.source?.host()=="www.nps.gov" && record.evidence?.isEmpty==false,"\(spot.name)") }
        } }
        let moro=try #require(access.access(park:"sequ",spot:"Moro Rock"))
        #expect(moro.stepFree == .no && moro.summary==String(localized:"Steps or trail") && moro.symbol=="figure.stairs")
        #expect(access.spots.filter { $0.stepFree == .unknown }.allSatisfy { $0.summary==nil })
        let yes=try #require(access.spots.first { $0.stepFree == .yes && !$0.features.isEmpty })
        #expect(yes.summary?.hasPrefix(String(localized:"Step-free")) == true)
    }
    @Test func levelsSpanTheParks() throws {
        // Gateway Arch is the brightest centre, Yellowstone among the darkest.
        let arch=try #require(glow.park("jeff")), yellowstone=try #require(glow.park("yell"))
        #expect(glow.level(arch.glow)==5)
        #expect(glow.level(yellowstone.glow)==1)
        let counts=Dictionary(grouping:parks.map { glow.level(glow.park($0.id)?.glow ?? 0) },by:{ $0 }).mapValues(\.count)
        #expect(counts.keys.sorted()==[1,2,3,4,5])
        #expect(counts.values.allSatisfy { (11...14).contains($0) })
        #expect(SkyGlow.comparison(spot:0.5,park:1)==String(localized:"Darker than the park's center"))
        #expect(SkyGlow.comparison(spot:2,park:1)==String(localized:"Brighter than the park's center"))
        #expect(SkyGlow.comparison(spot:1.1,park:1)==nil)
    }
    @Test func domeWording() {
        #expect(SkyGlow.direction(102)==String(localized:"east"))
        #expect(SkyGlow.direction(359)==String(localized:"north"))
        #expect(SkyGlow.direction(-90)==String(localized:"west"))
        let lines=SkyGlow.domeLines([.init(bearing:102,share:0.452,city:"Las Vegas"),.init(bearing:271,share:0.094,city:nil)])
        #expect(lines.count==2)
        #expect(lines[0].contains("Las Vegas") && lines[0].contains(String(localized:"east")) && lines[0].contains("45"))
        // Says what the number is: a direction's share of the modeled city light, not of the park's light pollution.
        #expect(lines[0].contains("city light around this park"))
        // No listed town near the light: say so plainly instead of guessing a name; its share follows it.
        #expect(lines[1].contains(String(localized:"a town to the \(String(localized:"west"))")) && lines[1].contains("9%"))
        // Three domes still read as two lines: the others in one sentence.
        let three=SkyGlow.domeLines([.init(bearing:102,share:0.45,city:"Las Vegas"),.init(bearing:180,share:0.28,city:"Ridgecrest"),.init(bearing:271,share:0.09,city:"Visalia")])
        #expect(three.count==2)
        #expect(three[1].contains("Ridgecrest") && three[1].contains("28%") && three[1].contains("Visalia") && three[1].contains("9%"))
        #expect((lines+three).allSatisfy { !$0.contains("light pollution") })
        // One town matched to two sectors is named once.
        let acadia=SkyGlow.namedDomes([.init(bearing:132,share:0.35,city:"Bar Harbor"),.init(bearing:100,share:0.22,city:"Bar Harbor"),.init(bearing:263,share:0.2,city:nil)])
        #expect(acadia.count==2 && acadia[0].bearing==132 && acadia[1].city==nil)
        #expect(SkyGlow.domeLines([]).isEmpty)
    }
    @Test func trendIsOnlyARankAndSkipsArtifacts() {
        // Lava, flaring, Alaska and almost-unlit places are never ranked.
        for id in ["havo","cave","gumo","katm","dena","thro","npsa"] { #expect(glow.trendRank(id)==nil,"\(id)") }
        // A tiny base (Great Basin, Big Bend) is left out too.
        #expect(glow.trendRank("grba")==nil && glow.trendRank("bibe")==nil)
        #expect(glow.trendRank("grte") == .faster)
        #expect(glow.trendRank("olym") == .slower)
        let ranked=parks.compactMap { glow.trendRank($0.id) }
        #expect(ranked.filter { $0 == .faster }.count==ranked.filter { $0 == .slower }.count)
        #expect(ranked.count<parks.count*3/4)
        #expect(!SkyGlow.trendSentence(.faster).contains("%"))
    }
    @Test func stepFreeFilter() throws {
        let all=ParkFilter(), stepFree=ParkFilter(stepFreeOnly:true), both=ParkFilter(darkOnly:true,stepFreeOnly:true)
        #expect(parks.filter { all.includes($0,access:access) }.count==parks.count)
        let kept=parks.filter { stepFree.includes($0,access:access) }
        #expect(!kept.isEmpty && kept.count<50)
        #expect(kept.allSatisfy { park in park.viewingSpots.contains { [.yes,.partial].contains(access.access(park:park.id,spot:$0.name)?.stepFree) } })
        // Sequoia's only documented spot is Moro Rock's stairs; parks without spots never pass.
        #expect(!kept.contains { $0.id=="sequ" })
        #expect(!kept.contains { $0.viewingSpots.isEmpty })
        let darkAndStepFree=parks.filter { both.includes($0,access:access) }
        #expect(darkAndStepFree.allSatisfy { $0.darkSkyDesignated })
        let deathValley=try #require(parks.first { $0.id=="deva" })
        #expect(ParkFilter(darkOnly:true).includes(deathValley,access:access))
    }
    @MainActor @Test func domesRiseInTheRealSky() throws {
        let projection=SkyProjection.shared
        let previous=projection.lightSources
        defer { projection.lightSources=previous }
        projection.lightSources=SkyGlow.lightSources
        // Grand Canyon's Tusayan dome is due south, where the sky faces; a summer night is dark.
        let canyon=try #require(parks.first { $0.id=="grca" })
        let f=DateFormatter(); f.dateFormat="yyyy-MM-dd HH:mm"; f.timeZone=canyon.timeZone
        let july=try #require(f.date(from:"2026-07-15 12:00"))
        let sky=projection.sky(for:canyon,night:july)
        let dome=try #require(sky.domes.first)
        // 190° is 10° west of south: just right of centre when facing south, rising above its foot.
        #expect(dome.base.x>0.1 && dome.base.x<0.3)
        #expect(dome.top.y>dome.base.y && dome.intensity>0.5)
        #expect(dome.horizon.count>=12)
        projection.lightSources=SkyProjection.noLight
        #expect(projection.sky(for:canyon,night:july).domes.isEmpty)
    }
}
