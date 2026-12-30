import Foundation
import Testing
import simd
@testable import Nyx

/// The radiant Vision Pro marks in the immersive sky, and the meteors it draws from it (`ShowerRadiant`, `MeteorSky`).
/// Expected values: the radiants, drifts and peaks the IMO's 2026 and 2027 calendars print for the Geminids and
/// Perseids, as `sky-events.json` keeps them; the geometry by hand.
@Suite struct ShowerRadiantTests {
    private let rad = Double.pi/180
    private func shown(_ id: String, _ evening: String) throws -> (park: Park, sky: SkyConditions, radiant: ShowerRadiant?) {
        let park = try park(id), sky = AstronomyEngine().conditions(for: park, on: park.currentNight(at: try date(evening)))
        return (park, sky, ShowerRadiant(WhatsUp.Events(park: park, sky: sky).shower, sky: sky))
    }

    /// The mark stands where the rate was worked out from: at the best moment its height is the one `showers` gives.
    @Test func theRadiantStandsWhereTheRateIsCounted() throws {
        for (id, evening) in [("bibe", "2026-12-14T02:00:00Z"), ("jotr", "2026-12-13T02:00:00Z"), ("acad", "2026-08-13T02:00:00Z"), ("jotr", "2026-08-10T05:00:00Z"), ("npsa", "2026-12-14T09:00:00Z")] {
            let (park, _, found) = try shown(id, evening)
            let radiant = try #require(found, "\(id) \(evening)"), best = try #require(radiant.shower.best)
            #expect(abs(radiant.place(at: best, park: park).altitude-radiant.shower.radiantAltitude) < 1e-6, "\(id) \(evening)")
        }
    }
    /// A week before their peak the Perseids' radiant is a week's drift west of the published place.
    @Test func theRadiantDrifts() throws {
        let perseids = try #require(SkyEvents.shared.meteorShowers.first { $0.code == "PER" })
        let drift = try #require(perseids.driftRA)
        #expect(perseids.radiant(daysAfterPeak: 0).ra == perseids.radiantRA*rad)
        #expect(abs(perseids.radiant(daysAfterPeak: -7).ra-(perseids.radiantRA-7*drift)*rad) < 1e-12)
        #expect(drift > 1)
    }
    /// Marked on a shower's nights only: none on a night with no shower, and none in Denali's June with no darkness.
    @Test func noMarkWithoutAShower() throws {
        #expect(try shown("jotr", "2027-02-21T04:00:00Z").radiant == nil)
        #expect(try shown("dena", "2026-06-21T08:00:00Z").radiant == nil)
        #expect(try shown("bibe", "2026-12-14T02:00:00Z").radiant?.shower.shower.code == "GEM")
    }
    /// Choosing the next meteor shower's row must open a sky with that very shower's radiant in it, every year's return.
    @Test func thePlannersShowerIsTheOneMarked() throws {
        let parks = try ["jotr", "bibe", "acad", "havo", "npsa", "dena"].map { try park($0) }
        for start in ["2026-12-21T12:00:00Z", "2027-12-21T12:00:00Z"] {
            for coming in ShowerPlanner.returns(at: try date(start)) {
                let plan = try #require(NightPlanner(forecasts: [:]).nextShower(among: parks, now: coming.peak.addingTimeInterval(-5*86400), only: coming.shower.code))
                for row in plan.rows {
                    let radiant = ShowerRadiant(WhatsUp.Events(park: row.park, sky: row.night.sky).shower, sky: row.night.sky)
                    #expect(radiant?.shower == row.shower, "\(coming.shower.code) at \(row.id)")
                    // The iPhone's arc over the row's night marks it in the same place, drift and all.
                    let drawn = RadiantTrack(row)
                    if let radiant { #expect(drawn.ra == radiant.ra && drawn.dec == radiant.dec, "\(coming.shower.code) at \(row.id)") }
                }
            }
        }
    }
    /// White Sands closes every night: its rate is said, and no best moment is named.
    @Test func aParkThatClosesAtNightNamesNoMoment() throws {
        let open = try shown("bibe", "2026-12-14T02:00:00Z"), closed = try shown("whsa", "2026-12-14T02:00:00Z")
        #expect(try #require(open.radiant).words(spoken: true, sky: open.sky, park: open.park).count == 2)
        #expect(try #require(closed.radiant).words(spoken: true, sky: closed.sky, park: closed.park).count == 1)
    }
    /// Never more than the best moment's rate, that rate at the best moment, half of it at half the sine, none once set.
    @Test func fewerFallWhileTheRadiantIsLow() throws {
        let radiant = try #require(try shown("bibe", "2026-12-14T02:00:00Z").radiant), best = radiant.shower.radiantAltitude, rate = Double(radiant.shower.hourlyRate)
        #expect(abs(radiant.drawnRate(altitude: best)-rate) < 1e-9)
        #expect(radiant.drawnRate(altitude: 90) <= rate)
        #expect(abs(radiant.drawnRate(altitude: asin(sin(best*rad)/2)/rad)-rate/2) < 1e-9)
        #expect(radiant.drawnRate(altitude: -3) == 0)
    }

    // MARK: The meteors

    private let high = SkyDome.direction(altitude: 60, azimuth: 120, facing: 180)
    /// An hour of the shower in six minutes: as many begin in those minutes as the rate says.
    @Test(arguments: [20.0, 130]) func anHourFallsInSixMinutes(rate: Double) throws {
        let sky = MeteorSky(seed: "bibe-GEM", rate: rate), minutes = 60/MeteorSky.pace
        #expect(minutes == 6)
        let begun = (0..<Int(rate*2)).compactMap { sky.meteor($0, from: high) }.filter { $0.begins < minutes*60 }
        #expect(Double(begun.count) == rate)
        // Never a storm: no moment has more than three in the whole sky.
        #expect(stride(from: 0.0, to: minutes*60, by: 0.1).allSatisfy { sky.falling(at: $0, from: high).count <= 3 })
    }
    /// Every path runs away from the radiant on the great circle through it, above the horizon, 5 to 15° long.
    @Test(arguments: [3.0, 35, 88]) func meteorsComeFromTheRadiant(altitude: Double) throws {
        let radiant = SkyDome.direction(altitude: altitude, azimuth: 70, facing: 180), sky = MeteorSky(seed: "jotr-PER", rate: 60)
        let meteors = (0..<200).compactMap { sky.meteor($0, from: radiant) }
        #expect(meteors.count == 200)
        for meteor in meteors {
            let path = meteor.path, plane = simd_normalize(simd_cross(path.tail, path.head))
            #expect(abs(simd_dot(plane, radiant)) < 1e-9)
            #expect(simd_dot(path.head, radiant) < simd_dot(path.tail, radiant))
            #expect(asin(min(path.tail.y, path.head.y))/rad > MeteorSky.floor-1e-9)
            let length = acos(min(1, simd_dot(path.tail, path.head)))/rad
            #expect(length > 5 && length <= 15)
        }
    }
    /// A streak draws out of its first point and closes on its last, and is the same one each time.
    @Test func aStreakRunsItsPathOnce() throws {
        let sky = MeteorSky(seed: "bibe-GEM", rate: 60), meteor = try #require(sky.meteor(7, from: high))
        #expect(meteor == sky.meteor(7, from: high))
        #expect(simd_distance(meteor.streak(at: 0).head, meteor.path.tail) < 1e-9)
        #expect(simd_distance(meteor.streak(at: 0).tail, meteor.path.tail) < 1e-9)
        #expect(simd_distance(meteor.streak(at: 1).tail, meteor.path.head) < 1e-9)
        #expect(simd_distance(meteor.streak(at: 1).head, meteor.path.head) < 1e-9)
    }
    /// The still sky holds ten minutes of the shower: 22 at 130 an hour, one at 5, none below one an hour.
    @Test func theStillSkyHoldsTenMinutes() {
        #expect(MeteorSky(seed: "s", rate: 130).still(from: high).count == 22)
        #expect(MeteorSky(seed: "s", rate: 5).still(from: high).count == 1)
        #expect(MeteorSky(seed: "s", rate: 0.5).still(from: high).isEmpty)
        #expect(MeteorSky(seed: "s", rate: 0.5).falling(at: 100, from: high).isEmpty)
    }
}
