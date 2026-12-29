import SwiftUI

/// A row's answer wherever a row names its band (Best nights, a shower's nights, a trip's stays, Your night, Ask
/// Nyx's records, the Parks map's list): the numeral at the lists' own size with the band word under it, at the
/// row's trailing edge. Only the band stands here: what a score rests on ("Early look") goes on the row's date
/// line. At accessibility sizes the row puts it under the name (`RowScoreLayout`), and it reads from the leading
/// edge. The Parks and Tonight lists show no band (`ParkRow`). Rows speak their own whole sentence.
struct RowScore: View {
    @Environment(\.nyx) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @MotionReduced private var reduceMotion: Bool
    let score: Int
    let band: String
    /// The band in full ink, on a fill where the muted words would lose contrast (a cited record in night vision).
    var inkBand=false
    init(score: Int, band: String, inkBand: Bool = false) { self.score=score; self.band=band; self.inkBand=inkBand }
    init(_ night: Night) { self.init(score:night.score.value,band:night.score.band.label) }
    var body: some View {
        let large=typeSize.isAccessibilitySize
        VStack(alignment:large ? .leading : .trailing,spacing:0) {
            Text("\(score)").scoreNumeral(.title2,accent:palette.accent).contentTransition(.counting(Double(score),reduced:reduceMotion))
            Text(band).bandWord(.footnote,ink:inkBand ? palette.ink : palette.muted)
        }
        // Never wrapped beside a name, which wraps instead; at accessibility sizes the band has the row's width.
        .fixedSize(horizontal:!large,vertical:true)
    }
}
/// A row's words with its score trailing them, or under them at accessibility sizes, where neither a name nor a
/// band is squeezed beside the other.
struct RowScoreLayout<Words: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let score: RowScore
    @ViewBuilder let words: Words
    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment:.leading,spacing:8) { words; score }.frame(maxWidth:.infinity,alignment:.leading)
        } else {
            HStack(alignment:.firstTextBaseline,spacing:12) { words.frame(maxWidth:.infinity,alignment:.leading); score }
        }
    }
}
/// Icons in one column, so lines with marks of different widths start their words together: a night's status, its
/// closure and the drive.
struct IconColumnLabelStyle: LabelStyle {
    @ScaledMetric private var column: CGFloat
    private let spacing: Double
    init(column: CGFloat = 20, spacing: Double = 8) { _column=ScaledMetric(wrappedValue:column,relativeTo:.subheadline); self.spacing=spacing }
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment:.firstTextBaseline,spacing:spacing) { configuration.icon.frame(width:column); configuration.title }
    }
}

@MainActor private func previewRow(_ name: String, score: Int, band: ScoreBand) -> some View {
    RowScoreLayout(score:RowScore(score:score,band:band.label)) {
        VStack(alignment:.leading,spacing:3) { Text(verbatim:name).font(.system(.title3,design:.serif)); Text(verbatim:"Fri, Oct 9 · Early look").font(.subheadline) }
    }
}
@MainActor private var previewRows: some View {
    VStack(alignment:.leading,spacing:18) { previewRow("Joshua Tree",score:94,band:.pristine); previewRow("Black Canyon of the Gunnison",score:100,band:.pristine); previewRow("Arches",score:8,band:.poor) }.padding(24)
}
#Preview("Row score") { previewRows.background(.black).preferredColorScheme(.dark) }
#Preview("Row score • AX5") { ScrollView { previewRows }.background(.black).dynamicTypeSize(.accessibility5).preferredColorScheme(.dark) }
#Preview("Row score • night vision") { previewRows.background(.black).environment(\.nyx,NyxPalette(nightVision:true,highContrast:false)).modifier(NightVisionFilter(enabled:true)).preferredColorScheme(.dark) }
