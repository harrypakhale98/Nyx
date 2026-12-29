import SwiftUI

/// Nyx's palette on Vision Pro: starlight text, moon-amber for the score, void black behind the
/// sky. Night vision turns everything a dim signal red, in the window and in the immersive sky.
/// Derived from the iPhone's `NyxPalette` and `NightTint` (one copy of every colour, NyxPalette.swift),
/// so Vision Pro can never drift from the red the contrast tests measure.
struct VisionPalette: Equatable {
    var nightVision = false
    var highContrast = false
    /// Reduce Transparency or Increase Contrast, as on the iPhone: panels behind words become nearly opaque.
    var solid = false
    /// Bold Text (`legibilityWeight == .bold`): the sky's words, rendered off screen where the
    /// system's own weight never reaches, are set a step heavier.
    var boldText = false
    /// The iPhone's palette with the same switches. Vision Pro has no "Brighter red" of its own and
    /// no channel to the iPhone's setting, so its red follows Increase Contrast, as the iPhone's does.
    var base: NyxPalette { NyxPalette(nightVision: nightVision, highContrast: highContrast, boldText: boldText) }
    /// Window colours. In night vision the window's red filter does the tinting, so ink stays
    /// white there (as on the iPhone): a red ink filtered again would turn a dim, unreadable red.
    var ink: Color { base.ink }
    var accent: Color { base.accent }
    /// Words in the immersive sky, which no window filter reaches. In night vision always the
    /// brighter red (`NightTint.brighter`), at full strength (`skyOpacity`): over the dark sky, with
    /// no Increase Contrast to ask for it, the standard red reads at only 4.3:1 for protan eyes,
    /// and the brighter one at 5.1:1 (at 0.78 opacity it too would fall to 4.2:1).
    var skyInk: Color { nightVision ? NightTint.brighter.color : NyxPalette.starlight }
    /// A sky label's opacity: as given in starlight, full under Increase Contrast or in night vision.
    func skyOpacity(_ opacity: Double) -> Double { highContrast || nightVision ? 1 : opacity }
    /// Secondary text: the iPhone's rule (`NyxPalette.muted`), over glass too. It does not adapt to the
    /// room as the system's `.secondary` does, so `nightWash` stands behind it everywhere, on the window,
    /// its sheets and its ornaments: what is behind it must be #515151 or darker for 4.5:1. Over bare
    /// glass it fell to 2.7:1 (a sheet's heading), and on the system's selected row to 3.1:1, 2.5:1 under
    /// the eyes. Measured from screenshots in the simulator's bright living room on 2026-12-19 (the blank
    /// background beside each text, the ink worked out over it), it is now 5.6:1 or more on the window, its
    /// chosen row and its ornaments (4.6:1 on another row under the eyes), 7.5:1 or more on a sheet, and
    /// 8:1 or more under Reduce Transparency.
    var muted: Color { base.muted }
    /// Nyx's night over the glass, behind the words of the window, its sheets and its ornaments: deep
    /// indigo fading to void black, calm in a bright room, with a little of the room's light still in it.
    /// Under Reduce Transparency it is nearly opaque, so nothing in the room shows through.
    var nightWash: LinearGradient {
        LinearGradient(colors: [NyxPalette.indigo.opacity(solid ? 0.96 : 0.72), Color.black.opacity(solid ? 0.96 : 0.64)], startPoint: .top, endPoint: .bottom)
    }
    /// A card on the window: a shade darker than the glass around it (a material made it lighter, and the
    /// words in it fainter), a solid panel under Reduce Transparency, and nothing in night vision, where
    /// the window's dark panel shows.
    var cardFill: Color { nightVision ? .clear : solid ? solidPanel : .black.opacity(0.2) }
    /// Behind a form's rows, as behind a card: nil keeps the system's own rows in night vision, where
    /// the red filter dims them over the dark panel.
    var rowFill: Color? { nightVision ? nil : cardFill }
    /// Hairlines, tracks and outlines at 3:1 for graphics, the iPhone's rule (`NyxPalette.line`):
    /// heavier under Increase Contrast and through night vision's red, which dims them.
    var line: Color { base.line }
    /// A card's edge and the rule inside it: the iPhone's half point (`NyxCard`), 1.6 times as heavy under
    /// Increase Contrast or Bold Text (`NyxPalette.stroke`).
    var hairline: CGFloat { 0.5*base.stroke }
    /// The fill of a quiet button: ink, faint. Through night vision's red a word on it must reach 4.5:1 for
    /// protan eyes, so the fill as shown may be no lighter than #280E0A; 6% was too faint to be seen as a button.
    var quietFill: Color { ink.opacity(nightVision ? 0.08 : 0.1) }
    /// The edge of a quiet button, 1 pt, in night vision with Increase Contrast only: its fill alone is 1.07:1
    /// against the panel. 3.6:1 against the panel and 3.4:1 against the fill for protan eyes, measured in the
    /// simulator on 2026-12-20, and dimmer and half as wide as the ring that means "on" (`quietRing`).
    var quietOutline: Color? { nightVision && highContrast ? ink.opacity(0.7) : nil }
    /// The 2 pt ring round a switch that is on: full ink where the others have an outline.
    var quietRing: Color { ink.opacity(nightVision && highContrast ? 1 : 0.8) }
    /// A switch that is on: the iPhone's lifted violet, so amber keeps to the score and light.
    var controlTint: Color { base.controlTint }
    /// Behind the window's content in night vision, where grey glass would read as a bright panel:
    /// the iPhone's night panel.
    var nightPanel: Color { NyxPalette(nightVision: true, highContrast: highContrast).panel }
    /// Behind words under Reduce Transparency, in place of glass: a near-opaque deep indigo.
    var solidPanel: Color { NyxPalette.indigo }
    /// The iPhone's night-vision filter applied to a colour in the sky (`NightTint.filtered`, one
    /// copy): desaturated, then multiplied by this palette's red, so the sky leaks no more green
    /// or blue than the iPhone's screen does.
    /// For a colour that goes to a material as it is (a tint: sRGB display values).
    func sky(_ rgb: SIMD3<Double>) -> SIMD3<Double> {
        nightVision ? base.red.filtered(rgb) : rgb
    }
    /// For a colour in linear light that is encoded to sRGB afterwards (the dome, the Moon's disc,
    /// the clouds, the land): filtered as the screen would show it, in display values, then back to
    /// linear, so the encoded result has the iPhone's red-to-green-to-blue proportions.
    func skyLinear(_ linear: SIMD3<Double>) -> SIMD3<Double> {
        guard nightVision else { return linear }
        let shown = base.red.filtered(SIMD3(SRGB.encoded(linear.x), SRGB.encoded(linear.y), SRGB.encoded(linear.z)))
        return SIMD3(SRGB.linear(shown.x), SRGB.linear(shown.y), SRGB.linear(shown.z))
    }
}
private struct VisionPaletteKey: EnvironmentKey { static let defaultValue = VisionPalette() }
extension EnvironmentValues {
    var visionPalette: VisionPalette { get { self[VisionPaletteKey.self] } set { self[VisionPaletteKey.self] = newValue } }
}
enum VisionMotion {
    /// The app's one spring: the iPhone's own (`NyxMotion.spring`).
    static let spring = NyxMotion.spring
}

/// A button through night vision. The system's own grey fill left words at 3.9:1 for protan eyes there, and a
/// disabled button's fill stood out more than a live one's, so the system draws the button bare and `quietFill`
/// lies behind it: its size, target, look under the eyes and dimmed mark when disabled stay the system's. Out of
/// night vision the button is left exactly as it is. Goes on the button itself, inside `disabled` and any style
/// of its own, which then holds only out of night vision.
struct QuietNightButton: ViewModifier {
    let palette: VisionPalette
    /// A toolbar's mark alone: a circle, as the system draws it out of night vision (left to itself it came out wider).
    var mark = false
    @Environment(\.isEnabled) private var isEnabled
    func body(content: Content) -> some View {
        if palette.nightVision {
            // Never dim it with `opacity`: a disabled button then leaves the red filter and shows as a grey disc.
            let bare = content.buttonStyle(.borderless).foregroundStyle(palette.ink)
            Group { if mark { bare.buttonBorderShape(.circle) } else { bare } }
                .background(palette.quietFill, in: .capsule)
                .overlay { if isEnabled, let outline = palette.quietOutline { Capsule().strokeBorder(outline, lineWidth: 1).allowsHitTesting(false) } }
        } else { content }
    }
}
extension View {
    /// Night vision's quiet fill on a button (`QuietNightButton`). The palette is handed over, as a toolbar's
    /// items need not see the window's environment.
    func quietAtNight(_ palette: VisionPalette, mark: Bool = false) -> some View { modifier(QuietNightButton(palette: palette, mark: mark)) }
}

/// Every slider in Nyx on Vision Pro: starlight short of full strength and a step smaller, so the brightest thing in
/// view stays the score (amber is the score's and light's). The empty part of the system's track is as dark as the
/// panel, so an outline shows how far there is still to go.
private struct QuietSlider: ViewModifier {
    let palette: VisionPalette
    /// The height of the system's small slider track, for its outline (measured on visionOS 26).
    private static let track: CGFloat = 16
    /// The slider's fill and outline: 3:1 or more on the ornament, under the score's full strength.
    private var strength: Color { palette.ink.opacity(palette.nightVision ? 0.8 : 0.6) }
    func body(content: Content) -> some View {
        content.tint(strength).controlSize(.small)
            .overlay { Capsule().strokeBorder(strength, lineWidth: 2.5).frame(height: Self.track).allowsHitTesting(false).accessibilityHidden(true) }
    }
}
extension View {
    /// Nyx's slider on Vision Pro (`QuietSlider`). Goes on the slider itself, inside any frame.
    func quietSlider(_ palette: VisionPalette) -> some View { modifier(QuietSlider(palette: palette)) }
}

#Preview("Sliders: starlight, Increase Contrast, night vision") {
    VStack(spacing: 20) {
        ForEach(0..<3, id: \.self) { index in
            let palette = [VisionPalette(), VisionPalette(highContrast: true, solid: true), VisionPalette(nightVision: true)][index]
            Slider(value: .constant(0.4)) { Text("Night") }.quietSlider(palette).frame(width: 320)
                .padding(24).background(palette.nightVision ? palette.nightPanel : palette.solidPanel)
                .modifier(NightVisionFilter(enabled: palette.nightVision, red: palette.base.red))
        }
    }
}

#Preview("Buttons in night vision: live and disabled, then with Increase Contrast") {
    VStack(spacing: 20) {
        ForEach([false, true], id: \.self) { contrast in
            let palette = VisionPalette(nightVision: true, highContrast: contrast)
            HStack(spacing: 16) {
                ForEach([false, true], id: \.self) { off in
                    Button {} label: { Label("Middle of true darkness", systemImage: "moon.stars") }.quietAtNight(palette).disabled(off)
                    Button {} label: { Image(systemName: "chevron.forward") }.quietAtNight(palette).buttonBorderShape(.circle).disabled(off)
                        .accessibilityLabel(Text("Next night"))
                    Toggle(isOn: .constant(!off)) { Label("Night vision", systemImage: "flashlight.off.circle") }.toggleStyle(QuietToggle(palette: palette))
                }
            }
            .padding(30).background(palette.nightPanel).modifier(NightVisionFilter(enabled: true, red: palette.base.red))
        }
    }
}

/// A section's heading, as the iPhone's `Eyebrow`: serif sentence case in ink, so it outranks its rows.
/// `meta` keeps small spaced capitals for the one line of facts above a title (set solid in Japanese,
/// `Lettering`, and at accessibility sizes).
struct VisionEyebrow: View {
    @Environment(\.visionPalette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    let text: Text
    var meta = false
    init(text: LocalizedStringKey, meta: Bool = false) { self.text = Text(text); self.meta = meta }
    /// A heading already in the reader's language (the credits' sections, `Credits.Section.title`).
    init(verbatim: String, meta: Bool = false) { self.text = Text(verbatim: verbatim); self.meta = meta }
    /// A heading whose words carry a comment for their translators.
    init(_ text: Text) { self.text = text }
    var body: some View {
        if meta {
            let spaced = Lettering.spaced && !typeSize.isAccessibilitySize
            text.font(.footnote.weight(.semibold)).kerning(spaced ? 1.6 : 0)
                .textCase(spaced ? .uppercase : nil).foregroundStyle(palette.muted)
                .accessibilityAddTraits(.isHeader)
        } else {
            text.font(.system(.title3, design: .serif)).fixedSize(horizontal: false, vertical: true).foregroundStyle(palette.ink)
                .accessibilityAddTraits(.isHeader)
        }
    }
}

/// One line about getting in (`AccessLine`): its mark pinned to the first line with a tight gap, and the
/// words in ink, as on the iPhone (amber is the score's). Only a closure's mark is in the caution red; that
/// the park closes at night, a danger alert and closures not checked are marked in ink. VoiceOver hears the
/// line's own sentence. A plain `Label` in a list row gets a centred icon column.
struct VisionCaution: View {
    @Environment(\.visionPalette) private var palette
    let line: AccessLine
    /// Shorter words where the line's own stand above ("Closure alert" on a night's card).
    var short: Text?
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            // Every mark in the width of the widest, at any type size, so the words of two lines start together.
            ZStack(alignment: .centerFirstTextBaseline) {
                ForEach([AccessLine.closesAtNight, .closure(""), .danger(""), .unchecked("")], id: \.self) { Image(systemName: $0.symbol).hidden() }
                Image(systemName: line.symbol).foregroundStyle(mark)
            }
            .accessibilityHidden(true)
            (short ?? Text(access: line)).foregroundStyle(palette.ink).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: line.spoken))
    }
    private var mark: Color {
        if case .closure = line, !palette.nightVision { NyxPalette.cautionColor } else { palette.ink }
    }
}
extension ScoreInputs {
    /// What VoiceOver says about getting in on a park's row or a night's card: the lines drawn there, in
    /// `AccessLine`'s order, each said once. No danger alert: a ranked list draws none and says none (summer
    /// heat alerts would stand on most rows); the night itself does both. Nor that closures are not checked:
    /// the list's notes and the night always draw that (`listNote`, `accessNote`). That smoke is not counted
    /// is said here only where no drawn words say it (`smokeDrawn`): a park, or a night, without a smoke
    /// forecast among others that have one.
    func spokenAccess(_ park: Park, night: Night?, smokeDrawn: Bool) -> [String] {
        let lines = AccessLine.lines(park, closure: closure(park)).map(\.spoken)
        // `spoken` says smoke last, so its words stay in one place.
        return smokeDrawn || smokeNote(park, night: night) == nil ? lines : lines+spoken(park, night: night).suffix(1)
    }
    /// Whether a drawn note says that smoke is not counted.
    static func saysSmoke(_ note: String?) -> Bool {
        guard let note else { return false }
        return [MissingInput.smokeOff, MissingInput.noSmokeYet, MissingInput.smokeShort].contains { note.contains($0) }
    }
}

#Preview("Getting in: every line, in order") {
    let palette = VisionPalette()
    return VStack(alignment: .leading, spacing: 12) {
        ForEach(AccessLine.lines(closesAtNight: true, closure: "Dunes Drive closed for missile testing", danger: "Extreme heat. Carry water."), id: \.self) { VisionCaution(line: $0) }
        VisionCaution(line: .unchecked("Access not checked. Confirm closures with the park."))
    }
    .font(.headline).frame(width: 340).padding(30).environment(\.visionPalette, palette).glassBackgroundEffect()
}

#Preview("Getting in, night vision, largest accessibility size") {
    let palette = VisionPalette(nightVision: true)
    return VStack(alignment: .leading, spacing: 12) {
        ForEach(AccessLine.lines(closesAtNight: true, closure: "Dunes Drive closed for missile testing"), id: \.self) { VisionCaution(line: $0) }
    }
    .font(.headline).frame(width: 420).padding(30).background(palette.nightPanel).environment(\.visionPalette, palette)
    .dynamicTypeSize(.accessibility5).modifier(NightVisionFilter(enabled: true, red: palette.base.red))
}

/// The Moon from the iPhone's shader (`Moon.metal`): NASA's lunar map on a lit sphere with the
/// real phase, tilt, libration and earthshine. Night vision is the window's filter (or, in the
/// sky, the material's tint), so the disc itself is always drawn in natural colour.
///
/// The iPhone's two sizes of map (`MoonShading`): from 120 pt, as the night panel's Moon is, it
/// draws on `MoonAtlas`, the 4096×2048 colour map with LOLA's relief casting crater shadows along
/// the terminator (fading toward the limb and toward full Moon, in the shader). Smaller Moons, and
/// the immersive sky's disc (`atlas: false`, 256 pixels, where the relief would not show), keep
/// `MoonMap`: the atlas decodes to about 48 MB, the small map to about 2 MB.
struct VisionMoon: View {
    let geometry: MoonGeometry
    var label: String?
    /// False keeps the small map at any size (the immersive sky's 256-pixel disc).
    var atlas = true
    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            Rectangle().fill(.black).frame(width: side, height: side)
                .colorEffect(shader(side: side))
                .position(x: proxy.size.width/2, y: proxy.size.height/2)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label ?? VisionMoon.describe(geometry))
        .accessibilityIgnoresInvertColors()
    }
    private func shader(side: Double) -> Shader {
        let sun = MoonShading.sunDirection(geometry)
        let earthshine = 0.09*(1-cos(geometry.phaseAngle))/2
        let size = Shader.Argument.float2(CGSize(width: side, height: side))
        let lighting = Shader.Argument.float4(sun.x, sun.y, sun.z, earthshine)
        let frame = Shader.Argument.float4(cos(geometry.north), sin(geometry.north), geometry.librationLongitude, geometry.librationLatitude)
        if atlas && MoonShading.usesAtlas(side: side) {
            return ShaderLibrary.nyxMoonRelief(size, lighting, frame, .float(MoonShading.reliefStrength), .image(Image("MoonAtlas")))
        }
        return ShaderLibrary.nyxMoon(size, lighting, frame, .image(Image("MoonMap")))
    }
    /// The phase the geometry shows, named as on the iPhone (`MoonGeometry.phase`); a geometry built
    /// without its direction (previews, the offscreen renderer) is read as waxing.
    static func phase(_ geometry: MoonGeometry) -> MoonPhase {
        geometry.phase ?? MoonPhase(fraction: (1-geometry.phaseAngle/Double.pi)/2)
    }
    /// The phase as VoiceOver says it on every device (`MoonPhase.spoken`).
    static func describe(_ geometry: MoonGeometry) -> String { VisionMoon.phase(geometry).spoken }
}

#Preview("Eyebrow and Moon") {
    VStack(alignment: .leading, spacing: 24) {
        VisionEyebrow(text: "What's up tonight")
        VisionEyebrow(text: "What's up tonight").environment(\.visionPalette, VisionPalette(highContrast: true))
        HStack(spacing: 24) {
            ForEach([0.0, 1.6, 2.6], id: \.self) { angle in
                VisionMoon(geometry: MoonGeometry(phaseAngle: angle, brightLimb: 1.2, north: 0.3, librationLongitude: 0, librationLatitude: 0)).frame(width: 140, height: 140)
            }
        }
    }
    .padding(40).glassBackgroundEffect()
}

/// The night panel's size (190 pt) on the atlas with relief, beside a 110 pt Moon on the small map.
#Preview("Moon with relief, and a small Moon") {
    HStack(alignment: .bottom, spacing: 32) {
        ForEach([1.45, 1.75], id: \.self) { angle in
            VisionMoon(geometry: MoonGeometry(phaseAngle: angle, brightLimb: 4.5, north: 0.2, librationLongitude: 0.05, librationLatitude: -0.04)).frame(width: 190, height: 190)
        }
        VisionMoon(geometry: MoonGeometry(phaseAngle: 1.6, brightLimb: 4.5, north: 0.2, librationLongitude: 0, librationLatitude: 0)).frame(width: 110, height: 110)
    }
    .padding(40).background(.black)
}
