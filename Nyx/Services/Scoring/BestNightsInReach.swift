import Foundation

/// Plan's first answer: "where, and on which night, this month?" Every place in reach, its best
/// night of the next 30, and the places ordered by that night, the best first. A closure in a park's
/// last update counts against its nights (`NightPlanner.better(_:_:closures:)`), as wherever a best
/// night is recommended; the scores shown never change. Nights past the forecast rest on each
/// place's usual clouds and say so (`DarknessScore.withBasis`).
nonisolated struct BestNightsInReach: Sendable {
    struct Row: Sendable, Identifiable {
        let best: Night
        var id: String { best.park.id }
    }
    /// Each place's best night, the best first, at most `rowLimit`.
    let rows: [Row]
    /// How many places had nights to rank, and how many were in reach before a shortlist.
    let total: Int
    var inReach = 0
    /// Each ranked park's closure from its last park update, said beside its name.
    var closures: [String: String] = [:]
    static let rowLimit = 10
    var best: Night? { rows.first?.best }
    /// The first place whose night scores higher than one listed above it, where only its closure put it lower:
    /// beside it the list says why (`closureNote`). Nil when the numbers run in order.
    var loweredByClosure: String? {
        rows.indices.dropFirst().first { i in
            let row = rows[i]
            return closures[row.id] != nil && rows[..<i].contains { $0.best.score.value < row.best.score.value && NightPlanner.better(row.best, $0.best, closures: [:]) }
        }.map { rows[$0].id }
    }
    /// Whether Plan calls the night it leads with "The best night". Not at a park that closes to the public
    /// every night, which leads only where nothing in reach is open: the place, the night, the score and
    /// "Park closes at night" stand without the words.
    static func isRecommended(_ night: Night) -> Bool { !night.park.closesAtNight }
    /// Why a place with a closure stands lower than its score.
    static var closureNote: String { String(localized: "A place with a closure in its latest park alert ranks lower. Its score stays the same.") }
    /// `months`: each place's nights from tonight, in the order to keep on a tie.
    static func make(_ months: [[Night]], closures: [String: String] = [:], inReach: Int? = nil, limit: Int = rowLimit) -> BestNightsInReach {
        func better(_ a: Night, _ b: Night) -> Bool { NightPlanner.better(a, b, closures: closures) }
        let bests = months.compactMap { $0.min(by: better) }
        let ordered = bests.enumerated().sorted { a, b in
            if better(a.element, b.element) { return true }
            if better(b.element, a.element) { return false }
            return a.offset < b.offset
        }.map(\.element)
        return BestNightsInReach(rows: ordered.prefix(max(0, limit)).map(Row.init), total: bests.count, inReach: inReach ?? bests.count, closures: closures)
    }
    /// What VoiceOver says for one row, in the row's own words: the place, the night with what it rests on
    /// ("Thu, Nov 5, usual clouds"), the score and band, that its park closes every night, a closure, and why it
    /// stands lower where the row says so, and how to get there where a car does not simply drive in.
    static func spoken(_ night: Night, closure: String?, lowered: Bool = false) -> String {
        var parts = [night.park.shortName, night.score.withBasis(night.park.dayLabel(night.id)), String(localized: "\(night.score.value), \(night.score.band.label)")]
        parts += AccessLine.lines(night.park, closure: closure).map(\.spoken)
        if lowered { parts.append(closureNote) }
        if let note = night.park.accessNote { parts.append(String(localized: "Getting there: \(note)")) }
        // As sentences, so a date that ends in a period ("Sa. 31. Okt.") takes no second one.
        return Phrase.sentences(parts)
    }
}
