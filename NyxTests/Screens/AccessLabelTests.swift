import SwiftUI
import Testing
@testable import Nyx

/// The lines beside a score on the iPhone's screens: none is lost between the dial and the park's alerts, and the
/// words that travel with a night say that its park closes.
@MainActor struct AccessLabelTests {
    let parks: [Park]
    init() throws { parks = try ParkData.load() }
    private func night(_ id: String) throws -> Night {
        let park = try #require(parks.first { $0.id == id })
        let sky = AstronomyEngine().conditions(for: park, on: park.evening(Date(timeIntervalSince1970: 1_799_269_200)))
        return Night(park: park, sky: sky, score: ScoreEngine().score(sky: sky, bortle: park.bortleEstimate, cloudCover: 5), cloudCover: 5, forecastUpdated: nil)
    }
    @Test func everyLineStandsOnceUnderTheScoreOrAmongTheAlerts() {
        for gate in [true, false] {
            for (closure, danger) in [(nil, nil), ("Road closed", nil), (nil, "Extreme heat"), ("Road closed", "Extreme heat")] as [(String?, String?)] {
                let lines = AccessLine.lines(closesAtNight: gate, closure: closure, danger: danger)
                #expect(lines.underScore+lines.amongAlerts == lines)
            }
        }
    }
    /// The card grows by the line, and an open park's is as it was.
    @Test func theLabelsDrawOnlyWhatStands() {
        func height(_ lines: [AccessLine]) -> Double {
            UIHostingController(rootView: AccessLabels(lines: lines, prominence: .hero)).sizeThatFits(in: CGSize(width: 320, height: 2000)).height
        }
        let gate = height(AccessLine.lines(closesAtNight: true, closure: nil)), closure = height(AccessLine.lines(closesAtNight: false, closure: "Road closed"))
        #expect(height([]) == 0 && gate > 0)
        #expect(height(AccessLine.lines(closesAtNight: true, closure: "Road closed")) == gate+closure+8)
    }
    /// An open park with no alert keeps its page exactly: nothing drawn leaves no gap either.
    @Test func withNothingToSayThePageDoesNotMove() {
        func height(_ view: some View) -> Double { UIHostingController(rootView: view).sizeThatFits(in: CGSize(width: 320, height: 2000)).height }
        let without = height(VStack(spacing: 12) { Text("a"); Text("b") })
        #expect(height(VStack(spacing: 12) { Text("a"); AccessLabels(lines: [], prominence: .hero).padding(.vertical, 4); Text("b") }) == without)
    }
    /// "Best this week: tonight" never stands above "Park closes at night" in a row.
    @Test func aClosingParksLinesStandAboveItsWeek() throws {
        #expect(ParkRow.below(try night("pefo").park) == [.access, .week])
        #expect(ParkRow.below(try night("jotr").park) == [.access])
    }
    /// Tonight's week grid says in words that a park closes every night; an alert keeps its mark.
    @Test func theWeekGridSaysThatAParkCloses() {
        let both = WeekAcrossParks.beside(AccessLine.lines(closesAtNight: true, closure: "Road closed"))
        #expect(both.words == [.closesAtNight] && both.marks == [.closure("Road closed")])
        let open = WeekAcrossParks.beside(AccessLine.lines(closesAtNight: false, closure: "Road closed"))
        #expect(open.words.isEmpty && open.marks == [.closure("Road closed")])
    }
    @Test func theWordsThatTravelSayThatTheParkCloses() throws {
        let closing = try night("pefo"), open = try night("jotr")
        #expect(ShareCard(night: closing).summary.hasPrefix(AccessLine.closesAtNight.spoken))
        #expect(!ShareCard(night: open).summary.contains(NightGate.line))
        #expect(WeekAcrossParks.spoken(closing, isBest: false, closure: "Road closed").contains(NightGate.line))
        #expect(!WeekAcrossParks.spoken(open, isBest: false).contains(NightGate.line))
    }
}
