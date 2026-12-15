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
