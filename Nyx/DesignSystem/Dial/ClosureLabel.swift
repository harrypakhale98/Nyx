import SwiftUI

/// A park's closure, said one way on every screen: the filled warning glyph in the caution colour,
/// the words in ink, and VoiceOver's "Closure alert: …" (`ClosureLine.spoken`) whatever is shown.
/// Its lines grow at every text size and never clip. Under a score (`hero`) it sits directly under
/// the dial or numeral on a dark scrim, so no bright stretch of the Milky Way behind it costs it
/// contrast (solid, with the card hairline, under Reduce Transparency, Increase Contrast and night vision),
/// centred until accessibility sizes read it from the leading edge; in a row it is one line
/// among the others.
struct ClosureLabel: View {
    enum Prominence { case hero, row }
    @Environment(\.nyx) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.nyxAccess) private var access
    let closure: String
    var prominence: Prominence = .row
    /// Centred, as under a centred answer (every hero, and a row's line under one); leading otherwise.
    var centered: Bool
    /// "Closure alert: …" in words on screen too, where the glyph alone may not be enough (Assistive
    /// Access, a share card).
    var named=false
    /// A park page's closure is the way to its other alerts: a chevron says so, but not at
    /// accessibility sizes, where the words need the whole width.
    var opens=false
    /// The size where a screen sets all its type larger (Assistive Access); else the prominence's own.
    var font: Font?
    init(_ closure: String, prominence: Prominence = .row, centered: Bool? = nil, named: Bool = false, opens: Bool = false, font: Font? = nil) {
        self.closure=closure; self.prominence=prominence; self.centered=centered ?? (prominence == .hero)
        self.named=named; self.opens=opens; self.font=font
    }
    var body: some View {
        let large=typeSize.isAccessibilitySize
        let label=HStack(alignment:.firstTextBaseline,spacing:6) {
            // The glyph filled, drawn here rather than through `CautionLabelStyle`, whose icon came out as the outline.
            // The alignment on the words themselves: set on the label, its style put them back at the leading edge.
            Label { words.multilineTextAlignment(centered && !large ? .center : .leading).foregroundStyle(palette.ink) }
                icon:{ Image(systemName:"exclamationmark.triangle").symbolVariant(.fill).foregroundStyle(palette.caution) }
                .fixedSize(horizontal:false,vertical:true)
            if opens && !large { Image(systemName:"chevron.forward").font(.caption.weight(.semibold)).foregroundStyle(palette.muted) }
        }
        .font(font ?? (prominence == .hero ? .subheadline : .footnote))
        Group {
            if prominence == .hero {
                let shape=RoundedRectangle(cornerRadius:NyxMetrics.chipRadius,style:.continuous)
                // Solid black with the card hairline wherever glass gives way to a solid panel (Reduce
                // Transparency, Increase Contrast, night vision: `NyxGlass.solid`), so no star shows through.
                let solid=NyxGlass<RoundedRectangle>.solid(palette,reduceTransparency:access.reduceTransparency)
                label.padding(.horizontal,NyxMetrics.chipInset).padding(.vertical,6).frame(minHeight:opens ? 44 : nil)
                    .background(Color.black.opacity(solid ? 1 : 0.6),in:shape)
                    .overlay { if solid { shape.strokeBorder(palette.line,lineWidth:0.5*palette.stroke).accessibilityHidden(true) } }
            } else { label }
        }
        // One element in its own words, and text, as a label is: an element without the trait reads as
        // a control, held to a control's tap target.
        .accessibilityElement(children:.ignore)
        .accessibilityLabel(ClosureLine.spoken(closure))
        .accessibilityAddTraits(.isStaticText)
    }
    /// The closure in its own words, or after "Closure alert". Under a score the heading is a line of its
    /// own, held whole, so a narrow column never breaks it inside a word ("Sper-" in German) and leaves only
    /// that on the first screen: on one line at its size or at three quarters of it, else on two lines broken
    /// at a space at three quarters (two lines at full size would leave the second under an iPhone SE's tab
    /// bar at the largest size), and only a single word too long for that is made smaller still.
    @ViewBuilder private var words: some View {
        if named && prominence == .hero {
            let alignment:HorizontalAlignment=centered && !typeSize.isAccessibilitySize ? .center : .leading
            let heading=String(localized:"Closure alert")
            VStack(alignment:alignment,spacing:2) {
                ViewThatFits(in:.horizontal) {
                    Text(heading).lineLimit(1)
                    Text(heading).font(.system(size:headingSize*0.75,weight:.semibold)).lineLimit(1)
                    if let lines=Self.headingLines(heading) {
                        VStack(alignment:alignment,spacing:0) { Text(lines.0).lineLimit(1); Text(lines.1).lineLimit(1) }.font(.system(size:headingSize*0.75,weight:.semibold))
                    }
                    Text(heading).lineLimit(1).minimumScaleFactor(0.5).allowsTightening(true)
                }.fontWeight(.semibold)
                Text(alert:closure)
            }
        } else if named { Text("Closure alert: \(Text(alert:closure))") } else { Text(alert:closure) }
    }
    /// The hero's text size (the subheadline style's 15 pt, scaled), for a heading set smaller than it.
    @ScaledMetric(relativeTo:.subheadline) private var headingSize=15.0
    /// A heading of more than one word as two lines broken at the space that best balances them, the first
    /// line the longer on a tie; nil for a single word.
    nonisolated static func headingLines(_ heading:String)->(String,String)? {
        let words=heading.split(separator:" ").map(String.init)
        guard words.count>1 else { return nil }
        let splits=(1..<words.count).map { (words[..<$0].joined(separator:" "),words[$0...].joined(separator:" ")) }
        return splits.min { max($0.0.count,$0.1.count)<max($1.0.count,$1.1.count) || max($0.0.count,$0.1.count)==max($1.0.count,$1.1.count) && $0.0.count>$1.0.count }
    }
}

/// A Park Service danger alert where no closure stands (`AlertRanking.danger`), said one way on every
/// screen (`DangerLine`): the outline warning glyph and the words both in ink, where a closure has the
/// filled glyph in the caution colour, so the two differ by shape as well as colour and neither reads as
/// a footnote; VoiceOver's "Safety alert: …" whatever is shown. Its lines grow at every text size and never
/// clip, a clock time held whole (`DangerLine.shown`); centred under a centred answer until accessibility
/// sizes read it from the leading edge. The Park Service's words are set as English (`Text(alert:)`), as on
/// every surface. Watch: `WristAccessLine` and the faces' `WatchComplicationView`; widgets: `TonightWidgetView`.
struct DangerLabel: View {
    let danger: String
    var centered: Bool
    /// The way to the park's alerts (a park page): a chevron says so, but not at accessibility sizes.
    var opens: Bool
    /// "Safety alert: …" in words on screen too, as `ClosureLabel.named` (Assistive Access).
    var named: Bool
    var font: Font?
    init(_ danger: String, centered: Bool = false, opens: Bool = false, named: Bool = false, font: Font? = nil) {
        self.danger=danger; self.centered=centered; self.opens=opens; self.named=named; self.font=font
    }
    var body: some View {
        let words=Text(alert:DangerLine.shown(danger))
        AccessInkLabel(words:named ? Text("Safety alert: \(words)",comment:"Said before a Park Service danger alert's own headline (English, from the Park Service) by VoiceOver and Siri. Keep the colon form of your language.") : words,
                       symbol:DangerLine.symbol,spoken:DangerLine.spoken(danger),centered:centered,opens:opens,font:font)
    }
}
/// A line about getting in that is not a closure: its mark and its words both in ink, growing at every text
/// size and never clipped. A danger alert, a park that closes every night, closures not checked.
private struct AccessInkLabel: View {
    @Environment(\.nyx) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Its words: a danger alert's in English (`Text(alert:)`), Nyx's own in the reader's language.
    let words: Text
    let symbol: String
    let spoken: String
    var centered=false
    var opens=false
    var font: Font?
    var body: some View {
        let large=typeSize.isAccessibilitySize
        HStack(alignment:.firstTextBaseline,spacing:6) {
            Label { words.multilineTextAlignment(centered && !large ? .center : .leading) } icon:{ Image(systemName:symbol) }
                .foregroundStyle(palette.ink)
                .fixedSize(horizontal:false,vertical:true)
            if opens && !large { Image(systemName:"chevron.forward").font(.caption.weight(.semibold)).foregroundStyle(palette.muted) }
        }
        .font(font ?? .footnote.weight(.medium))
        .frame(minHeight:opens ? 44 : nil)
        // One element in its own words, and text, as a label is (`ClosureLabel`).
        .accessibilityElement(children:.ignore)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(.isStaticText)
    }
}
/// One of the lines beside a place's score (`AccessLine`): a closure as `ClosureLabel`, the others in ink.
struct AccessLabel: View {
    let line: AccessLine
    var prominence: ClosureLabel.Prominence = .row
    var centered: Bool?
    var named=false
    /// For every line, and for the lines in ink where a screen sets those alone.
    var font: Font?
    var inkFont: Font?
    var body: some View {
        switch line {
        case .closure(let closure): ClosureLabel(closure,prominence:prominence,centered:centered,named:named,font:font)
        case .danger(let danger): DangerLabel(danger,centered:centered ?? (prominence == .hero),named:named,font:inkFont ?? font)
        case .closesAtNight, .unchecked: AccessInkLabel(words:Text(access:line),symbol:line.symbol,spoken:line.spoken,centered:centered ?? (prominence == .hero),font:inkFont ?? font)
        }
    }
}
/// Every line that stands beside a place's score, in the one order every device keeps (`AccessLine.lines`).
/// No screen orders them, or chooses one of them, itself. Nothing where none stands.
struct AccessLabels: View {
    @Environment(\.nyx) private var palette
    @Environment(\.nyxAccess) private var access
    @Environment(\.dynamicTypeSize) private var typeSize
    let lines: [AccessLine]
    var prominence: ClosureLabel.Prominence = .row
    var centered: Bool?
    var named=false
    /// On a page read from its leading edge, a closure's scrim hangs into the margin, so every mark starts
    /// on the column the headings start on. Where the scrim is solid with an outline (night
    /// vision, Increase Contrast, Reduce Transparency), its outline is what shows, so that stands on the column.
    var hangs=false
    var font: Font?
    var inkFont: Font?
    var body: some View {
        if !lines.isEmpty {
            let scrimHangs=hangs && !NyxGlass<RoundedRectangle>.solid(palette,reduceTransparency:access.reduceTransparency)
            let middle=(centered ?? (prominence == .hero)) && !typeSize.isAccessibilitySize
            VStack(alignment:middle ? .center : .leading,spacing:prominence == .hero ? 8 : 4) {
                ForEach(lines,id:\.self) { line in
                    AccessLabel(line:line,prominence:prominence,centered:centered,named:named,font:font,inkFont:inkFont)
                        .padding(.leading,scrimHangs && line.isClosure ? -NyxMetrics.chipInset : 0)
                }
            }
        }
    }
}
nonisolated extension AccessLine {
    var isClosure: Bool { if case .closure=self { true } else { false } }
    var isDanger: Bool { if case .danger=self { true } else { false } }
}
nonisolated extension [AccessLine] {
    /// Tonight and a park's page say a danger alert among the park's alerts, right under the night's lines, and
    /// every other line straight under the score. Together the two are all of them, in order.
    var underScore: [AccessLine] { filter { !$0.isDanger } }
    var amongAlerts: [AccessLine] { filter(\.isDanger) }
}

private let previewClosure="Keys View Road closed at night for repairs through the end of the month"
private let previewDanger="Extreme heat. Carry water and avoid hiking after 10 a.m."
#Preview("Closure • hero") { ClosureLabel(previewClosure,prominence:.hero).padding(24).background(.black).preferredColorScheme(.dark) }
#Preview("Closure • hero, opens the alerts") { ClosureLabel(previewClosure,prominence:.hero,opens:true).padding(24).background(.black).preferredColorScheme(.dark) }
#Preview("Closure • row") { ClosureLabel(previewClosure).padding(24).background(.black).preferredColorScheme(.dark) }
#Preview("Closure • named") { ClosureLabel(previewClosure,named:true,font:.title3.weight(.semibold)).padding(24).background(.black).preferredColorScheme(.dark) }
#Preview("Closure • hero, named, AX5") { ClosureLabel(previewClosure,prominence:.hero,named:true).dynamicTypeSize(.accessibility5).frame(width:300).padding(24).background(.black).preferredColorScheme(.dark) }
#Preview("Closure • hero AX5") { ClosureLabel(previewClosure,prominence:.hero,opens:true).dynamicTypeSize(.accessibility5).padding(24).background(.black).preferredColorScheme(.dark) }
#Preview("Closure • Increase Contrast") { ClosureLabel(previewClosure,prominence:.hero).environment(\.nyx,NyxPalette(nightVision:false,highContrast:true)).padding(24).background(.black).preferredColorScheme(.dark) }
#Preview("Closure • Reduce Transparency") { ClosureLabel(previewClosure,prominence:.hero).environment(\.nyxAccess,NyxAccess(reduceTransparency:true)).padding(24).background(.black).preferredColorScheme(.dark) }
#Preview("Closure • night vision") {
    ClosureLabel(previewClosure,prominence:.hero).environment(\.nyx,NyxPalette(nightVision:true,highContrast:false)).padding(24).background(.black)
        .modifier(NightVisionFilter(enabled:true)).preferredColorScheme(.dark)
}
/// "Listed last", over the parks that close every night at the end of a list sorted by score
/// (`NightPlanner.partedAtNight`): a heading for VoiceOver, quieter than the list's own.
struct ListedLastHeading: View {
    @Environment(\.nyx) private var palette
    var body: some View {
        Text("Listed last",comment:"Small heading in a list of parks sorted by score, over the parks that close every night, which always stand at the end").font(.subheadline.weight(.medium)).foregroundStyle(palette.ink).fixedSize(horizontal:false,vertical:true)
            .frame(maxWidth:.infinity,alignment:.leading).padding(.top,20).padding(.bottom,4).accessibilityAddTraits(.isHeader)
    }
}
#Preview("Listed last") { ListedLastHeading().padding(24).background(.black).preferredColorScheme(.dark) }
#Preview("Listed last • AX5, night vision") {
    ListedLastHeading().environment(\.nyx,NyxPalette(nightVision:true,highContrast:false)).dynamicTypeSize(.accessibility5).padding(24).background(.black)
        .modifier(NightVisionFilter(enabled:true)).preferredColorScheme(.dark)
}
#Preview("Danger • centred") { DangerLabel(previewDanger,centered:true).frame(width:300).padding(24).background(.black).preferredColorScheme(.dark) }
#Preview("Danger • opens the alerts") { DangerLabel(previewDanger,centered:true,opens:true).frame(width:300).padding(24).background(.black).preferredColorScheme(.dark) }
#Preview("Danger • leading, AX5") { DangerLabel(previewDanger,centered:true,opens:true).dynamicTypeSize(.accessibility5).frame(width:320).padding(24).background(.black).preferredColorScheme(.dark) }
#Preview("Danger • Increase Contrast") { DangerLabel(previewDanger,centered:true).environment(\.nyx,NyxPalette(nightVision:false,highContrast:true)).frame(width:300).padding(24).background(.black).preferredColorScheme(.dark) }
#Preview("Danger • night vision") {
    DangerLabel(previewDanger,centered:true).environment(\.nyx,NyxPalette(nightVision:true,highContrast:false)).frame(width:300).padding(24).background(.black)
        .modifier(NightVisionFilter(enabled:true)).preferredColorScheme(.dark)
}
#Preview("Closure beside a danger's look") {
    VStack(spacing:16) { ClosureLabel(previewClosure); DangerLabel(previewDanger) }.frame(width:320).padding(24).background(.black).preferredColorScheme(.dark)
}
#Preview("Closes every night • alone, and with a closure") {
    VStack(spacing:28) {
        AccessLabels(lines:AccessLine.lines(closesAtNight:true,closure:nil),prominence:.hero)
        AccessLabels(lines:AccessLine.lines(closesAtNight:true,closure:previewClosure),prominence:.hero)
        AccessLabels(lines:AccessLine.lines(closesAtNight:true,closure:nil,danger:previewDanger),prominence:.hero)
        AccessLabels(lines:AccessLine.lines(closesAtNight:true,closure:previewClosure))
    }.frame(width:320).padding(24).background(.black).preferredColorScheme(.dark)
}
#Preview("Closes every night • leading page") { AccessLabels(lines:AccessLine.lines(closesAtNight:true,closure:previewClosure),prominence:.hero,centered:false,hangs:true).frame(width:320,alignment:.leading).padding(24).background(.black).preferredColorScheme(.dark) }
#Preview("Leading page • night vision, outline on the column") {
    AccessLabels(lines:AccessLine.lines(closesAtNight:true,closure:previewClosure),prominence:.hero,centered:false,hangs:true).environment(\.nyx,NyxPalette(nightVision:true,highContrast:false)).frame(width:320,alignment:.leading).padding(24).background(.black)
        .modifier(NightVisionFilter(enabled:true)).preferredColorScheme(.dark)
}
#Preview("Closes every night • AX5") { ScrollView { AccessLabels(lines:AccessLine.lines(closesAtNight:true,closure:previewClosure),prominence:.hero).padding(24) }.dynamicTypeSize(.accessibility5).background(.black).preferredColorScheme(.dark) }
#Preview("Closes every night • night vision") {
    AccessLabels(lines:AccessLine.lines(closesAtNight:true,closure:previewClosure),prominence:.hero).environment(\.nyx,NyxPalette(nightVision:true,highContrast:false)).frame(width:320).padding(24).background(.black)
        .modifier(NightVisionFilter(enabled:true)).preferredColorScheme(.dark)
}
