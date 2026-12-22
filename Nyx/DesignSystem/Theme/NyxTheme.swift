import SwiftUI

private struct MotionOverrideKey: EnvironmentKey { static let defaultValue=false }
private struct PaletteKey: EnvironmentKey { static let defaultValue=NyxPalette(nightVision:false,highContrast:false) }
extension EnvironmentValues {
    var nyxReduceMotion: Bool { get { self[MotionOverrideKey.self] } set { self[MotionOverrideKey.self]=newValue } }
    var nyx: NyxPalette { get { self[PaletteKey.self] } set { self[PaletteKey.self]=newValue } }
}
/// Reduce Motion as every Nyx view reads it: the system setting, or the still override (`nyxReduceMotion`:
/// share cards, previews, DEBUG screenshots). Read where it is used rather than set once at the root,
/// so a sheet hosted outside the root still follows the system setting.
@propertyWrapper struct MotionReduced: DynamicProperty {
    @Environment(\.accessibilityReduceMotion) private var system
    @Environment(\.nyxReduceMotion) private var forced
    var wrappedValue: Bool { system || forced }
}
extension ContentTransition {
    /// A number changing in place: its digits roll (toward `value` when given), or under Reduce
    /// Motion (`MotionReduced`) the old and new numbers simply cross-fade.
    static func counting(_ value: Double?=nil, reduced: Bool) -> ContentTransition {
        reduced ? .opacity : value.map { .numericText(value:$0) } ?? .numericText()
    }
}
/// The accessibility preferences Nyx adapts to beyond the basics (set by `nyxAccessibility()` in the app) each view reads itself (Reduce
/// Motion, Reduce Transparency, Increase Contrast, Dynamic Type). Read once near the root from the
/// system, newest settings behind availability, so every screen asks one question instead of four.
/// DEBUG launch flags force each one for screenshots: `-nyx-differentiate`, `-nyx-reduce-highlighting`,
/// `-nyx-crossfade`, `-nyx-reduced-resources`, `-nyx-reduce-transparency`.
nonisolated struct NyxAccess: Equatable, Sendable {
    /// Differentiate Without Color: meaning carried by colour alone gains a shape or a word.
    var differentiate=false
    /// Reduce Highlighting Effects (iOS 26.4): glows, halos and the shooting star dim or go.
    var reduceHighlighting=false
    /// Prefer Cross-Fade Transitions (iOS 26.4): fades instead of the zoom and the month slide.
    var crossFade=false
    /// The system asks apps to use less (iOS 27): the sky holds still and draws fewer stars.
    var reducedResources=false
    /// Show Borders (Button Shapes): text-only actions gain a hairline outline (`NyxActionStyle`).
    var showBorders=false
    /// Controls that rely on a long, continuous drag (the time river) offer buttons too:
    /// "Prefers action slider alternative" (iOS 26.1) or Switch Control.
    var preferSteps=false
    /// Reduce Transparency: glass and veils over the sky become solid. Widgets and the watch, which
    /// have no reader, take the system value directly (`RealSky`).
    var reduceTransparency=false
    /// How strong a decorative glow may be.
    var glow: Double { reduceHighlighting ? 0.35 : 1 }
}
private struct NyxAccessKey: EnvironmentKey { static let defaultValue=NyxAccess() }
extension EnvironmentValues {
    var nyxAccess: NyxAccess { get { self[NyxAccessKey.self] } set { self[NyxAccessKey.self]=newValue } }
}
/// The page's measures, one copy: corners by what a surface is, a section's inner padding, and a page's margin.
enum NyxMetrics {
    /// A chip, a small field, or the scrim behind one line (a closure under a score).
    static let chipRadius=12.0
    /// The scrim's inner margin either side of a closure under a score (`ClosureLabel`'s hero). Where the
    /// closure stands in a leading column, under a numeral and eyebrow that start on the column's edge,
    /// the scrim hangs out by this much so its glyph starts on that edge too (`hangingScrim`).
    static let chipInset=12.0
    /// A card that stands as a row or a note: a journal field, a working note, a tile.
    static let rowRadius=18.0
    /// A hero's card: the sky window, the map's place card.
    static let heroRadius=24.0
    /// A control that floats in glass over the sky (the park pill, a guide's caption) or a capsule
    /// that wraps to more than one line at accessibility sizes.
    static let controlRadius=22.0
    static let cardPadding=20.0
    static let pagePadding=24.0
    /// Between a wide page's two columns, the same on every tab.
    static let columnGap=36.0
}
/// A content card: solid deep indigo with a hairline, over the real sky. Liquid Glass is kept for
/// the controls that float above content (the park pill, the river's thumb, the field controls,
/// toolbars): on a dozen stacked cards it read as flat indigo anyway, cost compositing, and is the
/// content-layer use of glass the design language reserves for controls.
/// A section of a page, open to the sky: a hairline horizon above it and the content on the night,
/// aligned with the page's own margins. Not a card: boxes are for the drawn instruments (the river,
/// the lights-out sky, the map) and glass for what floats. A dark veil (`SectionVeil`) keeps a star
/// from sitting behind a word.
struct Panel<Content: View>: View {
    @Environment(\.nyx) private var palette
    @Environment(\.nyxAccess) private var access
    /// Off for a page's first section (the navigation bar is its edge) and after a list with its own separators.
    var rule=true
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment:.leading,spacing:0) { content }.padding(.top,rule ? NyxMetrics.cardPadding : 4).padding(.bottom,NyxMetrics.cardPadding*0.6).frame(maxWidth:.infinity,alignment:.leading)
            .background { SectionVeil(opacity:Self.veil(palette,reduceTransparency:access.reduceTransparency),fadesTop:rule) }
            .overlay(alignment:.top) { if rule { Rectangle().fill(palette.rule).frame(height:0.5*palette.stroke).accessibilityHidden(true) } }
    }
    /// The veil's darkness: 0.85 wherever glass gives way to solid (Reduce Transparency, Increase
    /// Contrast, night vision: the same three as `NyxGlass.solid`, which the widgets and Vision Pro that
    /// compile this file do not), as Settings veils its sky; else 0.6.
    nonisolated static func veil(_ palette:NyxPalette,reduceTransparency:Bool)->Double {
        reduceTransparency || palette.nightVision || palette.highContrast ? 0.85 : 0.6
    }
}
/// The veil behind a section: dark across its whole height, so no star sits behind a word, and
/// never past its own top or bottom, so it never dims the section above or below (a blurred veil
/// that spilled over did, and failed the contrast audit). It fades only into the top and bottom padding
/// and sideways into the page margins, where nothing is written, so no edge shows against the stars
/// (on a twilight sky a hard bottom edge read as a stack of black boxes).
struct SectionVeil: View {
    let opacity: Double
    var fadesTop=true
    var body: some View {
        GeometryReader { proxy in
            let h=max(1,proxy.size.height), w=proxy.size.width+48
            let top=fadesTop ? min(0.4,14/h) : 0, bottom=1-min(0.3,NyxMetrics.cardPadding*0.6/h)
            Color.black.opacity(opacity)
                .frame(width:w,height:proxy.size.height)
                .mask(LinearGradient(stops:[.init(color:.clear,location:0),.init(color:.black,location:top),.init(color:.black,location:bottom),.init(color:.clear,location:1)],startPoint:.top,endPoint:.bottom))
                .mask(LinearGradient(stops:[.init(color:.clear,location:0),.init(color:.black,location:24/w),.init(color:.black,location:1-24/w),.init(color:.clear,location:1)],startPoint:.leading,endPoint:.trailing))
                .offset(x:-24)
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}
/// A section's heading, set like a line in a star atlas: serif, sentence case, in starlight. `meta`
/// keeps the small spaced capitals for the one line of facts above a page's title (the state and
/// designation, the day and reach), so each screen has at most one row of capitals.
struct Eyebrow: View {
    @Environment(\.nyx) private var palette
    let text: LocalizedStringKey
    var meta=false
    var body: some View {
        if meta {
            Text(text).eyebrow().fixedSize(horizontal:false,vertical:true).foregroundStyle(palette.muted).accessibilityAddTraits(.isHeader)
        } else {
            Text(text).font(.system(.title3,design:.serif)).fixedSize(horizontal:false,vertical:true).foregroundStyle(palette.ink).accessibilityAddTraits(.isHeader)
        }
    }
}
/// The small spaced capitals of an eyebrow, one setting everywhere: the text style's medium weight,
/// tracked by `tracking` of its size so the spacing grows with Dynamic Type. Capitals and tracking
/// only where they help: not at accessibility sizes, where every word needs its width, nor in
/// Japanese, which has no capitals and is set solid (`Lettering.spaced`).
struct EyebrowLettering: ViewModifier {
    /// A share of the type size (0.12 em): 1.4 points at the caption's default size.
    static let tracking=0.12
    let style: Font.TextStyle
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric private var size: CGFloat
    init(style: Font.TextStyle) {
        self.style=style
        _size=ScaledMetric(wrappedValue:ScoreNumeral.nominalSize(style),relativeTo:style)
    }
    func body(content: Content) -> some View {
        let spaced=Lettering.spaced && !typeSize.isAccessibilitySize
        content.font(.system(style).weight(.medium)).tracking(spaced ? size*Self.tracking : 0).textCase(spaced ? .uppercase : nil)
    }
}
extension View {
    /// A line on a scrim (a closure under a score) in a leading column: hung out into the margin by the
    /// scrim's inner margin (`NyxMetrics.chipInset`), so its glyph starts on the column's edge, with the
    /// numeral and eyebrow above it, and the scrim alone reaches past.
    func hangingScrim() -> some View { padding(.leading, -NyxMetrics.chipInset) }
    /// An eyebrow's lettering (`EyebrowLettering`), at the caption size unless another is named.
    func eyebrow(_ style: Font.TextStyle = .caption) -> some View { modifier(EyebrowLettering(style:style)) }
    /// A card's surface, one rule everywhere: continuous corners at one of `NyxMetrics`' radii, an
    /// optional fill, and the hairline in `line` at half the palette's stroke, so Increase Contrast
    /// and Bold Text thicken every card's edge alike. Card surfaces only, never a chart's or map's lines.
    func nyxCard(radius: Double = NyxMetrics.rowRadius, fill: Color? = nil) -> some View { modifier(NyxCard(radius:radius,fill:fill)) }
}
private struct NyxCard: ViewModifier {
    @Environment(\.nyx) private var palette
    let radius: Double
    let fill: Color?
    func body(content: Content) -> some View {
        let shape=RoundedRectangle(cornerRadius:radius,style:.continuous)
        content.background { if let fill { shape.fill(fill) } }.overlay(shape.stroke(palette.line,lineWidth:0.5*palette.stroke))
    }
}
struct NightBackground: View {
    @Environment(\.skyHome) private var home
    @Environment(\.nyx) private var palette
    var seed: String="nyx"
    /// The night's score, when the screen is about one night; stars twinkle harder as it rises.
    var score: Int?=nil
    /// The park and night whose real sky to show; otherwise the starting park tonight.
    var park: Park?=nil
    var night: Date?=nil
    /// Dims the sky behind long reading, where a star beside a word reads as stray punctuation.
    var veil: Double=0
    var body: some View {
        let twinkle=score.map { pow(Double($0)/100,2) } ?? 0.3
        // Increase Contrast: a calmer sky behind text, veiled by half and no more, so it is still a sky.
        let veil=palette.highContrast ? max(veil,0.5) : veil
        ZStack {
            Color.black
            // No light domes on the wallpaper: with no horizon drawn, a dome's clipped foot reads as a seam.
            // Keyed by the park and night, so a night chosen with an animation (the river's shared
            // spring) cross-fades its sky in rather than cutting; without one it simply changes.
            if let place=park ?? home {
                let shown=night ?? place.currentNight(at:.now)
                RealSky(park:place,night:shown,twinkle:twinkle,domes:false).id(SkyProjection.key(park:place,night:shown)).transition(.opacity)
            }
            else { Starfield(seed:seed,twinkle:twinkle) }
            Color.black.opacity(veil)
            // Night vision: true black behind the navigation bar, so the system's small red title never sits
            // on the sky's glow (the Milky Way, a planet), where its margin over 4.5:1 is thin.
            if palette.nightVision {
                LinearGradient(stops:[.init(color:.black,location:0),.init(color:.black,location:0.6),.init(color:.clear,location:1)],startPoint:.top,endPoint:.bottom)
                    .frame(height:160).frame(maxHeight:.infinity,alignment:.top)
            }
        }.animation(NyxMotion.dissolve,value:palette.highContrast)
        .ignoresSafeArea().accessibilityHidden(true)
        // Nyx is dark by design and Smart Invert leaves it as it is: the system does not invert an
        // app that draws in the dark appearance (checked on iOS 27 with Smart Invert on: Tonight, a
        // park, Plan and a sheet). The opt-out stays on the sky itself, so a night sky can never turn
        // into a white page with black stars; Classic Invert remains for anyone who wants a light screen.
        .accessibilityIgnoresInvertColors()
    }
}
/// A hero object floats on its own plane: as the page scrolls, it lags slightly behind the
/// text around it, so it reads as nearer than the sky and farther than the page.
/// Off under Reduce Motion.
struct DepthParallax: ViewModifier {
    @MotionReduced private var reduceMotion: Bool
    let depth: Double
    func body(content:Content)->some View {
        if reduceMotion { content }
        else {
            content.visualEffect { [depth] view,proxy in
                view.offset(y:min(0,proxy.frame(in:.scrollView).minY)*(-depth))
            }
        }
    }
}
private struct SkyHomeKey: EnvironmentKey { static let defaultValue:Park?=nil }
extension EnvironmentValues {
    /// The starting park, whose sky stands behind screens that are not about one park.
    var skyHome: Park? { get { self[SkyHomeKey.self] } set { self[SkyHomeKey.self]=newValue } }
}
struct CalmState: View {
    @Environment(\.nyx) private var palette
    let symbol: String
    /// A drawn mark in place of `symbol`: a meteor for a shower.
    var mark: AnyView?=nil
    let title: LocalizedStringKey
    let message: LocalizedStringKey
    var body: some View {
        VStack(spacing:20) {
            Group {
                if let mark { mark.frame(width:40,height:40) }
                else { Image(systemName:symbol).font(.system(size:36,weight:.ultraLight)).foregroundStyle(palette.ink) }
            }.padding(26)
                .background(Circle().stroke(palette.line,lineWidth:0.5)).accessibilityHidden(true)
            Text(title).font(.system(.title2,design:.serif)).multilineTextAlignment(.center)
            Text(message).font(.body).foregroundStyle(palette.muted).multilineTextAlignment(.center)
        }.frame(maxWidth:.infinity).padding(.vertical,38).padding(.horizontal,NyxMetrics.pagePadding)
    }
}
#Preview("Empty") { CalmState(symbol:"sparkles",title:"A night to remember",message:"Your observations will live here.").background(.black).preferredColorScheme(.dark) }
#Preview("Error • AX5") { CalmState(symbol:"cloud",title:"The forecast is resting",message:"Moon and darkness calculations still work offline.").dynamicTypeSize(.accessibility5).background(.black).preferredColorScheme(.dark) }

/// A sheet's or a cover's look: starlight words and system controls (the close and done buttons,
/// links, menus); the score inside keeps its amber by name. Toggles and sliders set `controlTint`.
private struct PresentationStyle:ViewModifier {
    @Environment(\.nyx) private var palette
    func body(content:Content)->some View {
        content.foregroundStyle(palette.ink).tint(palette.ink)
            .modifier(NightVisionFilter(enabled:palette.nightVision,red:palette.red)).preferredColorScheme(.dark)
            // Sheets fade under their bars as the tabs do (`RootView`), on iOS 26 and 27 alike.
            .scrollEdgeEffectStyle(.soft,for:.all)
    }
}
extension View {
    func nyxPresentation()->some View { modifier(PresentationStyle()) }
}

extension NyxPalette {
    /// Through night vision it is starlight, like every colour; the glyph's shape still says caution.
    var caution: Color { nightVision ? ink : Self.cautionColor }
}
/// A closure or an alert: the words in starlight, the glyph in `caution`.
struct CautionLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View { CautionLabel(configuration:configuration) }
}
private struct CautionLabel: View {
    @Environment(\.nyx) private var palette
    let configuration: LabelStyleConfiguration
    var body: some View { Label { configuration.title.foregroundStyle(palette.ink) } icon:{ configuration.icon.foregroundStyle(palette.caution) } }
}
extension LabelStyle where Self == CautionLabelStyle { static var caution: CautionLabelStyle { CautionLabelStyle() } }
