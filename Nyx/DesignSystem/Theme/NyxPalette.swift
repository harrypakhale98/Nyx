import SwiftUI

// Nyx's colours, its night-vision red, its lettering rule, the sRGB curve and its one spring: plain
// values, with nothing from the app around them, so every target draws from this one copy (the
// iPhone and iPad app, the widgets, Apple Watch and Apple Vision Pro). Views, environment keys and
// the sky stay in NyxTheme.swift; night vision outside the app's windows is in NightLook.swift.

nonisolated struct NyxPalette: Equatable, Sendable {
    let nightVision: Bool
    let highContrast: Bool
    /// The person chose the brighter red (Settings › In the dark, or field mode's options).
    var brighterRed=false
    /// Bold Text is on (`legibilityWeight == .bold`). Defaults to off so the widget, watch and
    /// preview call sites keep building unchanged.
    var boldText=false
    /// How heavy drawn outlines and hairlines are: the honesty marks' rings, the week strip's and
    /// the calendar's outlines, the river's and the sky arc's hairlines, the gauge's track and ticks.
    /// 1.6× under Increase Contrast or Bold Text, as text grows heavier; 1 otherwise, so the default
    /// drawing is unchanged.
    var stroke: Double { highContrast || boldText ? 1.6 : 1.0 }
    /// Night vision's red is lifted further under Increase Contrast or by choice (`NightTint`).
    var red: NightTint { highContrast || brighterRed ? .brighter : .standard }
    /// Starlight and moon-amber, gamma-encoded sRGB: the one copy the app's palette and `NightLook`
    /// (widgets, the Live Activity, Siri's cards) both draw from.
    static let starlightRGB=SIMD3<Double>(0.961,0.945,0.902), amberRGB=SIMD3<Double>(1,0.706,0.329)
    static let starlight=Color(red:starlightRGB.x,green:starlightRGB.y,blue:starlightRGB.z), amber=Color(red:amberRGB.x,green:amberRGB.y,blue:amberRGB.z)
    /// Deep indigo (#0B1026, the panels) and nebula violet (#2A1B4E, the watch's dark toolbar
    /// buttons, the glow behind Vision Pro's Moon).
    static let indigo=Color(red:0.043,green:0.063,blue:0.149), nebula=Color(red:0.165,green:0.106,blue:0.306)
    /// The warning glyph's warm red (`caution`): 8:1 on the panel, apart from amber, so amber keeps
    /// one job (the score and light) and a closure never reads as a link.
    static let cautionColor=Color(red:1,green:0.48,blue:0.38)
    /// Each planet's own tint for `PlanetGlyph`, as it looks in a small telescope.
    static let venus=Color(red:0.98,green:0.95,blue:0.86), jupiter=Color(red:0.93,green:0.84,blue:0.7), saturn=Color(red:0.92,green:0.82,blue:0.58)
    static let mars=Color(red:0.9,green:0.47,blue:0.32), mercury=Color(red:0.76,green:0.74,blue:0.71), jupiterBelt=Color(red:0.62,green:0.44,blue:0.32)
    var ink: Color { nightVision ? .white : Self.starlight }
    var accent: Color { nightVision ? ink : Self.amber }
    /// A switch that is on, a confirm button: nebula violet lifted until it reads as "on" against the
    /// off track and stays distinct from the white thumb (about 4:1), so amber keeps to the score and
    /// light. Through night vision a dark grey, which the red filter keeps apart from the thumb.
    var controlTint:Color { nightVision ? Color(white:0.22) : Color(red:0.42,green:0.36,blue:0.66) }
    /// The iPad sidebar's selected row: "now" is amber, as the selected tab is on iPhone, deepened so
    /// its starlight label keeps its contrast on the fill. Through night vision a dark grey.
    var selectionTint:Color { nightVision ? Color(white:0.22) : Color(red:0.65,green:0.35,blue:0.10) }
    /// Secondary text's opacity over its ink, the one rule for every surface (the app, `NightLook`'s
    /// widgets, Live Activity and Siri cards): starlight at 72%, 90% under Increase Contrast; night
    /// vision's red, already dim, at 96% (4.5:1 for protan eyes too) and in full
    /// under Increase Contrast.
    static func mutedOpacity(nightVision: Bool, highContrast: Bool) -> Double {
        nightVision ? (highContrast ? 1 : 0.96) : highContrast ? 0.9 : 0.72
    }
    /// A quieter level than muted, for starlight only (a footnote under a line, a passed moment): in
    /// red, or under Increase Contrast, it is muted, since nothing dimmer would still read.
    static func faintOpacity(nightVision: Bool, highContrast: Bool) -> Double {
        nightVision || highContrast ? mutedOpacity(nightVision: nightVision, highContrast: highContrast) : 0.62
    }
    var muted: Color { ink.opacity(Self.mutedOpacity(nightVision: nightVision, highContrast: highContrast)) }
    var panel: Color { nightVision ? Color(red:0.07,green:0.008,blue:0.005) : Self.indigo }
    /// Graphics that carry meaning (tracks, marks, outlines of controls, a chart's lines) reach 3:1
    /// against black and the panel (WCAG 1.4.11 for graphical objects): starlight at 40%, and at 80%
    /// through night vision's red, which dims it (70% measured 2.88:1 for protan eyes in the standard
    /// red, 2026-12-15). Decorative separators take `rule`.
    var line: Color { ink.opacity(Self.lineOpacity(nightVision:nightVision,highContrast:highContrast)) }
    /// `line`'s opacity over its ink.
    static func lineOpacity(nightVision:Bool,highContrast:Bool)->Double { nightVision ? 0.8 : highContrast ? 0.6 : 0.4 }
    /// Separators that only part one thing from the next (a list's dividers, a section's or the
    /// inspector's hairline): decoration, which WCAG 1.4.11 does not cover, so through night vision's
    /// red they stay a step under `line` (70%), more light kept from night-adapted eyes and the words
    /// still brighter than the rules between them. Starlight and Increase Contrast as `line`.
    var rule: Color { ink.opacity(nightVision ? 0.7 : Self.lineOpacity(nightVision:false,highContrast:highContrast)) }
    /// A meaningful mark that sets its own strength to rank it among others (the sky arc's Sun, core
    /// and darkness bar, the river's hover ring, field mode's horizon and reticle): its own opacity,
    /// raised through night vision's red to `line`'s at least, so no mark that means something falls
    /// under 3:1 for any eye there.
    func legible(_ opacity:Double)->Double {
        nightVision ? max(opacity,Self.lineOpacity(nightVision:true,highContrast:highContrast)) : opacity
    }
    /// Siri's cards: black at the top to the panel, under every snippet Nyx draws.
    var snippetGradient: Gradient { Gradient(colors:[.black,panel]) }
    var snippetBackground: LinearGradient { LinearGradient(gradient:snippetGradient,startPoint:.top,endPoint:.bottom) }
    /// A night's filled mark grows fuller with its score (45% at 0 to 95% at 100); its size says the score too.
    static func markRamp(score:Int)->Double { 0.45+Double(min(100,max(0,score)))/200 }
    /// The ramp held at 3:1 against black and the panel (WCAG 1.4.11), as `line` is: amber from 50%, and
    /// from 80% through night vision's red, which dims it. A poor night's mark stays smaller, never fainter
    /// than a graphic may be.
    func markOpacity(score:Int)->Double { max(nightVision ? 0.8 : 0.5,Self.markRamp(score:score)) }
}
/// Night vision's red: everything drawn in grey, then multiplied by one red. Protan eyes barely see
/// long-wavelength red, so the red carries enough green for them to read it, and blue in step so it
/// stays red rather than orange (hue about 8°): the standard red keeps every word at 4.5:1 or better
/// for typical, protan and deutan eyes (6.9, 5.1 and 8.0:1 on black). The brighter one (6.1:1 for
/// protan eyes) is chosen under Increase Contrast or by hand.
nonisolated enum NightTint: String, Sendable, CaseIterable {
    case standard, brighter
    /// The multiplier, gamma-encoded sRGB (both are measured for contrast). The default must pass
    /// for everyone: Vision Pro has no setting of its own.
    var rgb: SIMD3<Double> { self == .standard ? SIMD3(1,0.36,0.25) : SIMD3(1,0.45,0.32) }
    var color: Color { Color(red:rgb.x,green:rgb.y,blue:rgb.z) }
    /// What `NightVisionFilter` does to a colour (`saturation(0)` then `colorMultiply(color)`): its
    /// Rec. 709 luminance times the multiplier. For the places no view filter reaches, such as
    /// Vision Pro's immersive sky, so they leak exactly as little green and blue as the iPhone.
    func filtered(_ rgb: SIMD3<Double>) -> SIMD3<Double> {
        let luminance = 0.2126*rgb.x + 0.7152*rgb.y + 0.0722*rgb.z
        return luminance*self.rgb
    }
    /// The setting's key in the shared defaults (the widgets and Control Center read the same suite).
    static let key="brighterRed"
}
/// Night vision on a view: everything drawn in grey, then multiplied by one red (`NightTint`). The
/// one filter on every device, the iPhone's windows and Siri's cards, and Vision Pro's window and sheets.
struct NightVisionFilter: ViewModifier {
    let enabled:Bool
    var red:NightTint = .standard
    @ViewBuilder func body(content:Content)->some View {
        content.saturation(enabled ? 0 : 1).colorMultiply(enabled ? red.color : .white)
    }
}
/// Letter-spaced capitals are a Latin-script convention: Japanese kana and kanji spread apart read
/// as broken words, so spaced labels set solid when Nyx speaks Japanese.
nonisolated enum Lettering {
    static let spaced = !(Bundle.main.preferredLocalizations.first ?? "en").hasPrefix("ja")
    /// A Park Service alert's own words (a closure, a danger alert) are its English in every language Nyx speaks:
    /// set as English, so German or French line breaking never hyphenates them ("clo- / sed").
    static let alertLanguage = Locale.Language(identifier: "en")
}
extension Text {
    /// A Park Service alert's own words, set as English (`Lettering.alertLanguage`) on every surface that draws
    /// them: the iPhone and iPad, the widgets and Live Activity, Siri's cards, the watch and its faces, Vision Pro.
    /// Only those words: a heading, a mark or Nyx's own words beside them keep the reader's language.
    init(alert words: String) {
        self = Text(verbatim: words).typesettingLanguage(Lettering.alertLanguage)
    }
    /// A line about getting in (`AccessLine`) as drawn beside its mark: a closure's or danger alert's words set as
    /// English, Nyx's own lines ("Park closes at night", "Closures not checked") in the reader's language.
    init(access line: AccessLine) {
        switch line {
        case .closure, .danger: self.init(alert: line.text)
        case .closesAtNight, .unchecked: self.init(verbatim: line.text)
        }
    }
}
/// Words never broken inside a word on a face: a place's name, its band, what its score rests on. `WholeWords`
/// marks them, so a check can find them among the lines a face draws.
nonisolated struct WholeWordsMark: TextAttribute { let words: String }
/// Words set whole (a place's name, a band, what a score rests on). Each piece is joined inside (`joined`), so no line
/// breaks or hyphenates it (German and French faces hyphenated "Gunni-son"). Where `refuses`, a layout too narrow for the
/// widest piece reports itself taller than any face, so a `ViewThatFits` passes it by for one that keeps every word whole
/// ("Joshu / a Tree" is never drawn). A face's last layout, which is drawn whatever its height, leaves `refuses` off; there,
/// with `shrinks`, words whose widest piece is wider than the face at the reader's text size ("Hidakasanmyaku-",
/// "Wolkenvorhersage") are set at the largest text size, down to extra small, where it fits on its line.
/// `face` styles the words (the font, the ink), the same for the words and for each piece measured beside them.
struct WholeWords<Face: View>: View {
    private let words: String
    private let refuses: Bool
    private let shrinks: Bool
    private let face: (Text) -> Face
    init(_ words: String, refuses: Bool = true, shrinks: Bool = true, @ViewBuilder face: @escaping (Text) -> Face) {
        (self.words, self.refuses, self.shrinks, self.face) = (words, refuses, shrinks, face)
    }
    private static var sizes: [DynamicTypeSize] { [.accessibility5, .xxxLarge, .xLarge, .large, .medium, .small, .xSmall] }
    var body: some View {
        let joined = WholeWordsLayout.joined(words)
        let marked = Text(verbatim: joined).customAttribute(WholeWordsMark(words: joined))
        if refuses {
            measured(marked, measures: false)
        } else if shrinks {
            ViewThatFits(in: .horizontal) {
                ForEach(Self.sizes, id: \.self) { size in measured(marked, measures: true).dynamicTypeSize(...size) }
                face(marked)
            }
        } else {
            face(marked)
        }
    }
    private func measured(_ marked: Text, measures: Bool) -> some View {
        WholeWordsLayout(measures: measures) {
            face(marked)
            // Each piece the line may not break inside, measured on one line and never drawn.
            ForEach(Array(WholeWordsLayout.pieces(words).enumerated()), id: \.offset) { piece in
                face(Text(verbatim: WholeWordsLayout.joined(piece.element))).lineLimit(1).fixedSize().hidden().accessibilityHidden(true)
            }
        }
    }
}
/// The first subview is the words; the others, each piece they may not break inside, on one line. Offered less width
/// than the widest piece, it answers with a height no face has (`refused`). `measures`: asked for its ideal width, it
/// answers with its widest piece's, so a `ViewThatFits(in: .horizontal)` takes the first text size whose widest piece fits.
nonisolated struct WholeWordsLayout: Layout {
    static let refused = 100_000.0
    var measures = false
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let words = subviews.first else { return .zero }
        let widest = subviews.dropFirst().map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        if measures {
            guard proposal.width == nil else { return words.sizeThatFits(proposal) }
            return CGSize(width: widest, height: words.sizeThatFits(ProposedViewSize(width: widest, height: proposal.height)).height)
        }
        let size = words.sizeThatFits(proposal)
        guard let width = proposal.width, width.isFinite else { return size }
        return width + 0.01 < widest ? CGSize(width: width, height: Self.refused) : size
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
        for piece in subviews.dropFirst() { piece.place(at: bounds.origin, proposal: .zero) }
    }
    /// The pieces a line may break between, by Unicode's line-breaking rules ("Joshua", "Tree"; "Wrangell-", "St.",
    /// "Elias"; each kanji and kana on its own), without their spaces. The rules alone, in every language: Japanese
    /// dictionary breaking kept "Mounts-Palay-Palay-Mataas-Na-Gulod" one piece, where the text itself broke it anywhere.
    static func pieces(_ words: String) -> [String] {
        let pieces = ranges(words).map { (words as NSString).substring(with: $0).trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        return pieces.isEmpty ? [words] : pieces
    }
    /// The word joiner (U+2060): no line breaks or hyphenates beside it, and it draws and says nothing.
    static let joiner = "\u{2060}"
    /// `words` with a word joiner between each two letters of a piece (`pieces`), so a line breaks only where the reader's
    /// language breaks lines, never inside a word, hyphenated or not; spaces and the breaks between pieces stay as they are.
    static func joined(_ words: String) -> String {
        let text = words as NSString
        var out = "", at = 0
        for range in ranges(words) {
            if range.location > at { out += text.substring(with: NSRange(location: at, length: range.location - at)) }
            var last: Character?
            for character in text.substring(with: range) {
                if let last, !last.isWhitespace, !character.isWhitespace { out += joiner }
                out.append(character)
                last = character
            }
            at = range.location + range.length
        }
        if at < text.length { out += text.substring(from: at) }
        return out
    }
    private static func ranges(_ words: String) -> [NSRange] {
        let length = (words as NSString).length
        let tokenizer = CFStringTokenizerCreate(nil, words as CFString, CFRange(location: 0, length: length), kCFStringTokenizerUnitLineBreak, Locale(identifier: "en_US_POSIX") as CFLocale)
        var ranges: [NSRange] = []
        while CFStringTokenizerAdvanceToNextToken(tokenizer).rawValue != 0 {
            let range = CFStringTokenizerGetCurrentTokenRange(tokenizer)
            ranges.append(NSRange(location: range.location, length: range.length))
        }
        return ranges
    }
}
/// The Darkness Score's numeral, set one way on every surface (the dial, the river, widgets,
/// complications, the watch and Vision Pro): New York at one weight, tracked by a share of its size
/// so a 40-point widget and the dial read as one face, with tabular digits so a count-up or a column
/// of scores never shifts sideways. Each surface keeps its own size.
nonisolated enum ScoreNumeral {
    /// Regular, New York's lightest (its weight axis starts at 400, so `.light` drew the same numeral).
    /// Named as it is drawn: a text style asked for `.light` stayed as it was under Bold Text, while a
    /// fixed size grew heavier. Now both do.
    static let weight=Font.Weight.regular
    /// 2% tight, the iPhone dial's proportion.
    static let tracking = -0.02
    /// A text style's size at the default Dynamic Type size (iOS's; the watch's differ by a point
    /// or two, a few hundredths of a point of tracking), which `ScaledMetric` then scales.
    static func nominalSize(_ style:Font.TextStyle)->CGFloat {
        switch style {
        case .largeTitle: 34
        case .title: 28
        case .title2: 22
        case .title3: 20
        case .headline,.body: 17
        case .callout: 16
        case .subheadline: 15
        case .footnote: 13
        case .caption: 12
        case .caption2: 11
        default: 17
        }
    }
}
extension View {
    /// The score's numeral at a fixed size (the dials, the widgets' heroes), in the surface's accent:
    /// the palette's amber, or ink where night vision or a tinted face turns the accent to ink.
    func scoreNumeral(size:CGFloat,accent:Color)->some View {
        font(.system(size:size,weight:ScoreNumeral.weight,design:.serif)).tracking(size*ScoreNumeral.tracking).monospacedDigit().foregroundStyle(accent)
    }
    /// The score's numeral at a text style, so it grows with Dynamic Type and its tracking with it.
    func scoreNumeral(_ style:Font.TextStyle,accent:Color)->some View { modifier(ScoreNumeralStyle(style:style,accent:accent)) }
    /// The band word beside or under a score ("Excellent"): serif, in ink, a step quieter than the
    /// numeral, as on the iPhone dial. What the score rests on ("Early look") goes on a line of its own.
    func bandWord(_ style:Font.TextStyle,ink:Color)->some View { font(.system(style,design:.serif)).foregroundStyle(ink) }
}
private struct ScoreNumeralStyle: ViewModifier {
    let style:Font.TextStyle
    let accent:Color
    @ScaledMetric private var size:CGFloat
    init(style:Font.TextStyle,accent:Color) {
        self.style=style; self.accent=accent
        _size=ScaledMetric(wrappedValue:ScoreNumeral.nominalSize(style),relativeTo:style)
    }
    func body(content:Content)->some View {
        content.font(.system(style,design:.serif).weight(ScoreNumeral.weight)).tracking(size*ScoreNumeral.tracking).monospacedDigit().foregroundStyle(accent)
    }
}
/// The sRGB transfer function, one copy: gamma-encoded display values to linear light and back.
nonisolated enum SRGB {
    static func linear(_ encoded: Double) -> Double { encoded <= 0.04045 ? encoded/12.92 : pow((encoded+0.055)/1.055, 2.4) }
    /// Clamped to 0…1 first.
    static func encoded(_ linear: Double) -> Double {
        let c = min(1, max(0, linear))
        return c <= 0.0031308 ? 12.92*c : 1.055*pow(c, 1/2.4)-0.055
    }
}
enum NyxMotion {
    /// The shared spring's constants, for the few places that need the spring itself (a fling
    /// that coasts with the finger's velocity, or reading where a turn has got to).
    nonisolated static let response=0.65, dampingFraction=0.82
    nonisolated static let model=Spring(response:response,dampingRatio:dampingFraction)
    static let spring=Animation.spring(response:response,dampingFraction:dampingFraction)
    /// Under a finger: the same kind of spring, quick enough that what a scrub moves (the river's
    /// loupe, its hairline and Moon) stays under the finger rather than trailing it. Released, the
    /// shared spring takes over.
    nonisolated static let trackingResponse=0.15, trackingDamping=0.86
    static let tracking=Animation.spring(response:trackingResponse,dampingFraction:trackingDamping)
    /// A short settle, for an answer already seen (the dial's 0.35 s landing, its band word).
    nonisolated static let settleDuration=0.35
    static let settle=Animation.spring(duration:settleDuration)
    /// The cold launch: the app settling in over the launch screen's stars, slower and calmer than a change on a screen.
    static let launch=Animation.spring(response:0.9,dampingFraction:0.9)
    /// When the launch spring is about nine tenths of the way in (0.55 s): the moment the held
    /// score is let go, so its count overlaps the arrival instead of waiting out the spring's tail.
    nonisolated static let launchSettle=0.55
    /// A line drawing itself or words arriving: critically damped, so a pen never overshoots its star.
    static let trace=Animation.spring(response:1.4,dampingFraction:1)
    static let arrival=Animation.spring(response:1.6,dampingFraction:1)
    /// Reduce Motion's change: nothing travels or scales, the new state cross-fades in. Apple's
    /// guidance is to replace motion with a dissolve, not to remove it, so a page never just cuts.
    static let fade=Animation.easeInOut(duration:0.25)
    /// A layer of the sky leaving or returning (Increase Contrast's faint stars, the high-contrast
    /// palette): slower than a change on the page, and only ever opacity, so Reduce Motion keeps it.
    static let dissolve=Animation.easeInOut(duration:0.6)
    /// The shared spring, or the cross-fade under Reduce Motion. Only for changes whose Reduce
    /// Motion form is already opacity (an `.opacity` transition, a numeral's `.contentTransition`).
    static func spring(reduced:Bool)->Animation { reduced ? fade : spring }
}
