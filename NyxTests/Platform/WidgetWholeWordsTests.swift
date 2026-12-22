import Foundation
import SwiftUI
import Testing
import WidgetKit
@testable import Nyx

/// What a widget draws whole: a closure on the large faces, the longest park name, and the week's best with its score.
/// A cut line draws the same picture whatever its last letters are, so two texts that differ only there must draw two
/// pictures. Holds in every language.
@MainActor @Suite struct WidgetWholeWordsTests {
    private let now = Date(timeIntervalSince1970: 1_791_158_400) // 2026-10-05 00:00 UTC
    private static let sizes: [DynamicTypeSize] = [.small, .medium, .large, .xLarge, .xxxLarge]
    /// The large widget inside its margins: iPhone 12, the smallest iPhone, and the widest.
    private static let large = [CGSize(width: 306, height: 322), CGSize(width: 289, height: 292), CGSize(width: 332, height: 350)]

    private func park(_ id: String) throws -> Park { try #require(try ParkData.load().first { $0.id == id }) }
    private func entry(_ park: Park, large: Bool = true, closure: String? = nil, at date: Date? = nil) -> TonightEntry {
        var snapshot = SavedSkySnapshot(parks: [park], forecasts: [:])
        snapshot.checkedParkIDs = [park.id]
        var builder = TonightTimeline(snapshot: snapshot, large: large)
        var entry = builder.entry(at: date ?? now)
        entry.closure = closure
        return entry
    }
    /// A new renderer for every picture: one given each face in turn kept layouts of the face before.
    private func picture(_ entry: TonightEntry, _ family: WidgetFamily, _ size: CGSize, _ type: DynamicTypeSize) throws -> Data {
        let renderer = ImageRenderer(content: TonightWidgetView(previewFamily: family, entry: entry).environment(\.dynamicTypeSize, type).frame(width: size.width, height: size.height))
        renderer.scale = 2
        return try #require(renderer.cgImage?.dataProvider?.data) as Data
    }

    @Test func aClosureIsWholeOnTheLargeFaces() throws {
        let words = "Hurricane Ridge Road closed to all vehicles until further notic"
        // The extra-large widget inside its margins, on the smallest iPads and on a larger one.
        let extra = [CGSize(width: 602, height: 273), CGSize(width: 684, height: 322)]
        for id in ["jotr", "whsa"] {
            let place = try park(id)
            for (family, sizes) in [(WidgetFamily.systemLarge, Self.large), (.systemExtraLarge, extra)] { for size in sizes {
                // Under "Park closes at night" on the smallest iPhone there is no room for its second line: cut, and spoken whole.
                if place.closesAtNight && size.width == 289 { continue }
                for type in Self.sizes {
                    let one = try picture(entry(place, closure: words+"e"), family, size, type)
                    let two = try picture(entry(place, closure: words+"d"), family, size, type)
                    #expect(one != two, "\(id) \(family) \(size) at \(type): the closure is cut")
                }
            } }
        }
    }

    @Test func theLongestParkNameIsWholeOnTheLargeWidget() throws {
        let place = try park("grsm")
        let json = try #require(String(data: try JSONEncoder().encode(place), encoding: .utf8))
        let other = try JSONDecoder().decode(Park.self, from: Data(json.replacingOccurrences(of: "Smoky Mountains", with: "Smoky Mountaind").utf8))
        #expect(place.shortName != other.shortName)
        // A waning crescent, and the longest name a Moon has: a waning gibbous ("Gibbeuse décroissante"), 2026-12-27.
        for date in [now, Date(timeIntervalSince1970: 1_798_329_600)] { for size in Self.large {
            for type in Self.sizes {
                let one = try picture(entry(place, at: date), .systemLarge, size, type), two = try picture(entry(other, at: date), .systemLarge, size, type)
                #expect(one != two, "\(size) at \(type) on \(date): \(place.shortName) is cut")
            }
        } }
    }

    /// Under "Park closes at night" no widget calls a night the best, drawn or spoken; elsewhere they still do.
    @Test func noNightIsCalledBestWhereTheParkClosesAtNight() throws {
        for id in ["whsa", "pefo", "jotr"] {
            let place = try park(id), found = entry(place), night = try #require(found.night), week = try #require(WeekBest.label(found.week))
            let medium = TonightWidgetView.summary(night, entry: found, family: .systemMedium)
            #expect(medium.contains(Sentences.end(week)) == !place.closesAtNight, "\(medium)")
            // The week's nights are still read, each with its score.
            #expect(medium.hasSuffix(try #require(TonightWidgetView.weekSpoken(found.week))))
            let month = try #require(found.month), best = try #require(month.nights.compactMap { $0 }.first { $0.id == month.best })
            let nights = month.nights.compactMap { $0 }.count
            let said = [String(localized: "Tonight is the best of the coming nights."),
                        String(localized: "Best of the next \(nights) nights: \(best.park.dayLabel(best.id)), darkness score \(best.score.value).")]
            let whole = TonightWidgetView.summary(night, entry: found, family: .systemLarge)
            #expect(said.contains { whole.contains($0) } == !place.closesAtNight, "\(whole)")
        }
    }

    /// The short form names the same night and score as the long one.
    @Test func theWeeksBestHasAShortForm() throws {
        let week = entry(try park("jotr"), large: false).week, best = try #require(NightPlanner.best(week))
        let short = try #require(WeekBest.short(week)), long = try #require(WeekBest.label(week))
        #expect(short.count < long.count, "\(short) / \(long)")
        if best.id != week.first?.id, WeekBest.ringed(week) != nil { #expect(short.contains("\(best.score.value)") && short.contains(best.id.formatted(best.park.nightStyle().weekday(.abbreviated)))) }
        #expect(WeekBest.short([]) == nil)
    }
}
