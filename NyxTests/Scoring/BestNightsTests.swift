import Foundation
import Testing
@testable import Nyx

/// Plan's best nights in reach: each place's best night of the next 30, the places ordered by it, a
/// closure counted against a park as wherever a best night is recommended.
@MainActor struct BestNightsTests {
    let parks: [Park]
    init() throws { parks = try ParkData.load() }
    private func months(_ ids: [String], from start: Date, count: Int = NightPlanner.horizon) -> [[Night]] {
        let engine = AstronomyEngine(), scoring = ScoreEngine()
        return ids.compactMap { id in parks.first { $0.id == id } }.map { park in
            (0..<count).map { day in
                let sky = engine.conditions(for: park, on: park.evening(park.date(start, addingDays: day)))
                return Night(park: park, sky: sky, score: scoring.score(sky: sky, bortle: park.bortleEstimate, cloudCover: nil), cloudCover: nil, forecastUpdated: nil)
            }
        }
    }
    @Test func placesAreOrderedByTheirBestNight() throws {
        let start = Date(timeIntervalSince1970: 1_792_500_000)
        let input = months(["cuva", "jotr", "grba", "deva", "grca", "bibe", "indu", "acad", "romo", "yell", "zion", "arch"], from: start)
        let ranking = BestNightsInReach.make(input)
        #expect(ranking.rows.count == BestNightsInReach.rowLimit && ranking.total == 12)
        // One row per place, each the place's own best night of the month.
        #expect(Set(ranking.rows.map(\.id)).count == ranking.rows.count)
        for row in ranking.rows {
            let month = try #require(input.first { $0.first?.park.id == row.id })
            #expect(!month.contains { NightPlanner.better($0, row.best) })
        }
        for (a, b) in zip(ranking.rows, ranking.rows.dropFirst()) { #expect(!NightPlanner.better(b.best, a.best)) }
        // The best night overall leads, and nothing in any month beats it.
        let best = try #require(ranking.best)
        #expect(!input.joined().contains { NightPlanner.better($0, best) })
    }
    @Test func aClosureCountsAgainstItsPark() throws {
        let start = Date(timeIntervalSince1970: 1_792_500_000)
        let input = months(["deva", "grba"], from: start)
        let open = BestNightsInReach.make(input)
        let leader = try #require(open.best?.park.id)
        let closed = BestNightsInReach.make(input, closures: [leader: "Main road closed"])
        // Ten points down: the other park leads unless the closed one is still ten points darker.
        let other = try #require(open.rows.first { $0.id != leader })
        let first = try #require(open.best)
        if first.score.value - NightPlanner.closurePenalty < other.best.score.value { #expect(closed.best?.park.id == other.id) }
        else { #expect(closed.best?.park.id == leader) }
        #expect(closed.closures[leader] == "Main road closed")
        // The scores themselves never change.
        #expect(closed.rows.first { $0.id == leader }?.best.score.value == first.score.value)
    }
    @Test func nothingInReachRanksNothing() {
        let none = BestNightsInReach.make([])
        #expect(none.rows.isEmpty && none.total == 0 && none.best == nil)
        #expect(BestNightsInReach.make([[]]).rows.isEmpty)
    }
    @Test func aRowIsSpokenWithWhatItRestsOn() throws {
        let start = Date(timeIntervalSince1970: 1_792_500_000)
        let night = try #require(months(["jotr"], from: start, count: 1).first?.first)
        let spoken = BestNightsInReach.spoken(night, closure: "Keys View Road closed")
        #expect(spoken.hasPrefix(night.park.shortName))
        #expect(spoken.contains(String(localized: "\(night.score.value), \(night.score.band.label)")))
        // No clouds counted at all: said so, so an estimate never sounds like a clear forecast.
        #expect(night.score.cloudPoints == nil && spoken.contains("Moon and darkness only"))
        // In the words the row shows, never another name for the same thing.
        #expect(spoken.contains(night.score.withBasis(night.park.dayLabel(night.id))))
        #expect(!spoken.contains("Cloud forecast unavailable") && !spoken.contains("No cloud forecast yet"))
        #expect(spoken.contains(ClosureLine.spoken("Keys View Road closed")))
        #expect(!spoken.contains(BestNightsInReach.closureNote))
        #expect(BestNightsInReach.spoken(night, closure: "Keys View Road closed", lowered: true).contains(BestNightsInReach.closureNote))
        // The row's note about a boat or a plane is said as well as shown.
        let island = try #require(months(["drto"], from: start, count: 1).first?.first)
        let note = try #require(island.park.boatOrPlaneNote)
        #expect(BestNightsInReach.spoken(island, closure: nil).contains(note))
        #expect(!spoken.contains("Getting there"))
    }
    /// A higher number below a lower one is explained beside it, and only there: in order, nothing is.
    @Test func aPlaceLoweredByItsClosureSaysWhy() throws {
        let start = Date(timeIntervalSince1970: 1_792_500_000)
        let input = months(["jotr", "shen", "cuva"], from: start, count: 30)
        let open = BestNightsInReach.make(input)
        #expect(open.loweredByClosure == nil)
        let leader = try #require(open.best), second = open.rows[1].best
        try #require(leader.score.value > second.score.value)
        let closed = BestNightsInReach.make(input, closures: [leader.park.id: "Main road closed"])
        try #require(closed.best?.park.id != leader.park.id)
        #expect(closed.loweredByClosure == leader.park.id)
        // A closure that moves nothing past a lower number needs no words beside it.
        let last = try #require(open.rows.last)
        #expect(BestNightsInReach.make(input, closures: [last.id: "Main road closed"]).loweredByClosure == nil)
    }
}
