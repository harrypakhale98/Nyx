import SwiftUI

extension Park {
    /// The name the watch gives a bundled park whose short name is too long for a 40 mm title even
    /// at 60% (`NyxTitle`) or a rectangular complication's headline (`WristParkName`): the form
    /// rangers and visitors say. Every other place, and every watch the whole name fits, keeps `shortName`.
    var wristName: String? { localShortName == nil ? Self.wristNames[id] : nil }
    private static let wristNames: [String: String] = [
        "blca": "Black Canyon", "grsm": "Great Smokies", "gumo": "Guadalupe", "thro": "T. Roosevelt",
        "gaar": "Gates", "wrst": "Wrangell", "havo": "Volcanoes", "grsa": "Sand Dunes", "cave": "Carlsbad",
        "npsa": "Am. Samoa", "cuva": "Cuyahoga", "neri": "New River", "romo": "Rocky Mtn", "lavo": "Lassen",
        "chis": "Channel Isl.", "noca": "N. Cascades", "pefo": "Petrified", "maca": "Mammoth",
    ]
}
/// A park's name as a complication's headline: the whole short name where it fits, else the name as
/// said on a small wrist (`Park.wristName`), shrunk a little if it must be. "Black Canyon of the
/// Gunnison" was cut to "Black Canyon of t…" on every case size. VoiceOver hears the complication's summary.
struct WristParkName: View {
    let park: Park?
    var body: some View {
        let whole=park?.shortName ?? "Nyx"
        ViewThatFits(in: .horizontal) {
            Text(whole)
            Text(park?.wristName ?? whole).minimumScaleFactor(0.8)
        }
        .lineLimit(1)
    }
}

/// One line that may shrink to `scale` and no further, measured so: `ViewThatFits` asks a text for its
/// full width, so a step that only fits shrunk is passed over. This asks for a little more than the width
/// at `scale`, since small type is set wider for its size and would still be cut there.
struct FitsFrom<Line: View>: View {
    let scale: CGFloat
    let line: Line
    init(_ scale: CGFloat, @ViewBuilder line: () -> Line) { self.scale = scale; self.line = line() }
    var body: some View { ScaledIdeal(scale: scale) { line.lineLimit(1).minimumScaleFactor(scale) } }
}
private struct ScaledIdeal: Layout {
    let scale: CGFloat
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let line = subviews.first else { return .zero }
        let full = line.sizeThatFits(.unspecified)
        guard let width = proposal.width else { return CGSize(width: (full.width*min(1, scale+0.07)).rounded(.up), height: full.height) }
        return CGSize(width: min(full.width, width), height: full.height)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading, proposal: ProposedViewSize(bounds.size))
    }
}
