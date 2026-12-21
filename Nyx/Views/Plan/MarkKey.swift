import SwiftUI

/// The calendar's key: each mark this month draws, beside a short phrase, and only those. What the rows say is
/// worked out here, apart from the view, so it is tested. The accessibility-size list draws no marks and keeps
/// its own sentences (`CalendarView.listLegend`).
nonisolated struct MarkKey: Equatable, Sendable {
    enum Mark: Hashable, Sendable { case score, full, half, hollow, star, ring, overcast, shower, eclipse }
    struct Row: Equatable, Sendable, Identifiable {
        let mark: Mark, words: String
        var id: String { words }
    }
    let rows: [Row]
    /// Plain sentences under the rows: what a mark alone cannot say.
    let notes: [String]
    /// `ahead`: the month's nights from tonight on (a past one shows its date alone). `events`: the marks drawn beside the
    /// month's dates. `ring`: the stretch ringed in this month, nil when none is. `chosen`: how it was chosen still needs
    /// saying (the panel above has not). `differentiate`: stars, and a line through a past date.
    static func make(_ ahead: [Night], past: Bool, events: Set<WhatsUp.Events.Glyph>, ring: CalendarView.Stretch.Kind?, chosen: Bool, differentiate: Bool) -> MarkKey {
        var rows: [Row] = []
        if !ahead.isEmpty { rows.append(Row(mark: .score, words: String(localized: "Darkness score, 0 to 100. The dot grows with it", comment: "Calendar key, beside dots of growing size: the number under each night."))) }
        if ahead.contains(where: { $0.basis.fill == .full }) { rows.append(Row(mark: .full, words: String(localized: "Full forecast", comment: "Calendar key, beside a solid dot."))) }
        if let early = EarlyLookNote(ahead.filter { $0.basis.isEarlyLook }) {
            let words = switch (early.eased, early.asItStands) {
            case (true, true): String(localized: "Early look · forecast eased toward usual clouds, or counted as it stands", comment: "Calendar key, beside a half-filled dot, where some nights have usual clouds on record and some do not.")
            case (false, true): String(localized: "Early look · forecast counted as it stands")
            default: String(localized: "Early look · forecast eased toward usual clouds")
            }
            rows.append(Row(mark: .half, words: words))
        }
        // One row for each thing a hollow night rests on, in the night's own words.
        for line in ahead.filter({ $0.basis.fill == .hollow }).compactMap(\.basisLine) where !rows.contains(where: { $0.words == line }) { rows.append(Row(mark: .hollow, words: line)) }
        if differentiate, ahead.contains(where: { $0.score.value >= ScoreBand.excellent.minimum }) { rows.append(Row(mark: .star, words: String(localized: "Excellent or Pristine", comment: "Calendar key, beside a star-shaped mark (Differentiate Without Color): a night of either band."))) }
        if let ring { rows.append(Row(mark: .ring, words: ring.title)) }
        if ahead.contains(where: NightCell.overcast) { rows.append(Row(mark: .overcast, words: String(localized: "Overcast", comment: "Calendar key, beside a small cloud."))) }
        if events.contains(.meteors) { rows.append(Row(mark: .shower, words: String(localized: "Meteor shower peak"))) }
        if events.contains(.eclipse) { rows.append(Row(mark: .eclipse, words: String(localized: "Lunar eclipse you can see", comment: "Calendar key, beside a shaded Moon."))) }
        var notes: [String] = []
        if let ring, chosen { notes.append(ring.note) }
        if !events.isEmpty { notes.append(String(localized: "Shower peaks and eclipses do not change the score.")) }
        if past { notes.append(String(localized: "Past nights show their date alone.")) }
        if past, differentiate { notes.append(String(localized: "A line through the date marks a night that has passed.")) }
        return MarkKey(rows: rows, notes: notes)
    }
}

/// The key as drawn: the calendar's own marks, by the same code that draws its nights.
struct MarkKeyView: View {
    @Environment(\.nyx) private var palette
    @Environment(\.nyxAccess) private var access
    let key: MarkKey
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(key.rows) { row in
                HStack(alignment: .center, spacing: 12) {
                    MarkSample(mark: row.mark).frame(width: 44, height: 28).accessibilityHidden(true)
                    Text(verbatim: row.words).font(.footnote).foregroundStyle(palette.ink).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .ignore).accessibilityLabel(row.words).accessibilityAddTraits(.isStaticText)
            }
            ForEach(key.notes, id: \.self) { Text(verbatim: $0).font(.caption).foregroundStyle(palette.muted).fixedSize(horizontal: false, vertical: true) }
        }
    }
}
/// One mark as a night draws it, at a score that shows it well.
private struct MarkSample: View {
    @Environment(\.nyx) private var palette
    let mark: MarkKey.Mark
    var body: some View {
        switch mark {
        case .score: dots([40, 65, 90], fill: .full)
        case .full: dots([75], fill: .full)
        case .half: dots([75], fill: .half)
        case .hollow: dots([75], fill: .hollow)
        case .star: dots([90], fill: .full, star: true)
        case .ring: dots([75], fill: .full).background { StretchRing() }
        case .overcast: Image(systemName: "cloud.fill").imageScale(.small).font(.footnote).foregroundStyle(palette.muted)
        case .shower: SkyGlyph(.meteors, color: palette.ink).frame(width: 16, height: 16)
        case .eclipse: SkyGlyph(.eclipse, color: palette.ink).frame(width: 16, height: 16)
        }
    }
    private func dots(_ scores: [Int], fill: NightFill, star: Bool = false) -> some View {
        Canvas { context, size in
            // Side by side with the same gap between them, so the largest is drawn whole.
            let radii = scores.map { NightCell.radius(score: $0) }, gap = 4.0
            var x = (size.width-2*radii.reduce(0, +)-gap*Double(scores.count-1))/2
            for (score, radius) in zip(scores, radii) {
                defer { x += 2*radius+gap }
                let mark: NightMark = star ? .star(filled: true) : .dot(filled: fill == .full)
                mark.draw(in: &context, center: CGPoint(x: x+radius, y: size.height/2), radius: radius, fill: fill, color: palette.accent, fillOpacity: palette.markOpacity(score: score), stroke: palette.stroke)
            }
        }
    }
}
private struct MarkKeyPreview: View {
    var differentiate = false
    private var key: MarkKey {
        var rows: [MarkKey.Row] = [.init(mark: .score, words: "Darkness score, 0 to 100. The dot grows with it"), .init(mark: .full, words: "Full forecast"),
                                   .init(mark: .half, words: "Early look · forecast eased toward usual clouds"), .init(mark: .hollow, words: "No cloud forecast yet · usual clouds")]
        if differentiate { rows.append(.init(mark: .star, words: "Excellent or Pristine")) }
        rows += [.init(mark: .ring, words: "Best stretch"), .init(mark: .overcast, words: "Overcast"), .init(mark: .shower, words: "Meteor shower peak"), .init(mark: .eclipse, words: "Lunar eclipse you can see")]
        return MarkKey(rows: rows, notes: ["Shower peaks and eclipses do not change the score.", "Past nights show their date alone."])
    }
    var body: some View { MarkKeyView(key: key).padding(24).frame(maxWidth: .infinity, alignment: .leading).background(.black).preferredColorScheme(.dark) }
}
#Preview("Calendar key") { MarkKeyPreview() }
#Preview("Calendar key • largest standard text, stars") { MarkKeyPreview(differentiate: true).dynamicTypeSize(.xxxLarge) }
#Preview("Calendar key • night vision") { MarkKeyPreview().environment(\.nyx, NyxPalette(nightVision: true, highContrast: false)).modifier(NightVisionFilter(enabled: true)) }
#Preview("Calendar key • nothing ahead") { MarkKeyView(key: MarkKey(rows: [], notes: ["Past nights show their date alone."])).padding(24).background(.black).preferredColorScheme(.dark) }
